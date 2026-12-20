import Darwin
import Foundation

enum LogParser {
    private struct Line: Decodable {
        let type: String?
        let timestamp: Date?
        let sessionId: String?
        let requestId: String?
        let cwd: String?
        let isSidechain: Bool?
        let message: Message?
    }
    private struct Message: Decodable {
        let id: String?
        let model: String?
        let usage: Usage?
    }
    private struct Usage: Decodable {
        let input_tokens: Int?
        let output_tokens: Int?
        let cache_creation_input_tokens: Int?
        let cache_read_input_tokens: Int?
        /// Present on newer logs: the same write total split by cache TTL.
        let cache_creation: CacheCreation?
    }
    private struct CacheCreation: Decodable {
        let ephemeral_1h_input_tokens: Int?
    }
    /// The "custom-title" line carries the conversation name shown in the Claude sidebar.
    private struct TitleLine: Decodable {
        let type: String?
        let sessionId: String?
        let customTitle: String?
    }

    private static let fractionalISO8601 = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let plainISO8601 = Date.ISO8601FormatStyle(includingFractionalSeconds: false)

    /// A fresh decoder per batch: parsing runs from several actors concurrently (live loader,
    /// lifetime scanner), and neither JSONDecoder nor a shared date-strategy closure is documented
    /// concurrency-safe. Costs nothing at batch granularity.
    private static func makeDecoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let date = (try? Self.fractionalISO8601.parse(s))
                ?? (try? Self.plainISO8601.parse(s)) {
                return date
            }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath,
                debugDescription: "bad date \(s)"))
        }
        return d
    }

    /// A parsed batch of log bytes: usage events plus any conversation titles (sessionId → name).
    struct Batch: Sendable {
        let events: [UsageEvent]
        let titles: [String: String]
    }

    /// Result of an incremental (tail) parse: the events + titles found in the newly-read bytes, the
    /// byte offset to resume from next time, and whether this was a fresh/full read (so the caller
    /// should replace the file's events rather than append).
    struct Incremental: Sendable {
        let events: [UsageEvent]
        let titles: [String: String]
        let newOffset: UInt64
        let reset: Bool
    }

    /// Full parse of a whole file (used by `LifetimeScanner` and tests). Streams in 4 MB chunks
    /// instead of `mmap` so concurrent log truncation can never raise `SIGBUS` and RSS stays bounded
    /// even on multi-hundred-MB `.jsonl` logs.
    static func parse(fileURL: URL) throws -> [UsageEvent] {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            throw CocoaError(.fileReadUnknown)
        }
        defer { try? handle.close() }
        return streamParse(handle: handle, startOffset: 0, includeTrailingPartial: true).batch.events
    }

    private static let usageBytes: [UInt8] = Array("\"usage\"".utf8)
    private static let assistantBytes: [UInt8] = Array("\"assistant\"".utf8)
    private static let titleBytes: [UInt8] = Array("custom-title".utf8)
    private static let streamChunkBytes = 4 * 1_024 * 1_024

    /// Parse only the bytes after `offset`. Streams via `FileHandle.read(upToCount:)` in bounded
    /// 4 MB chunks (zero `SIGBUS` risk on concurrent truncation, bounded RSS on 660 MB logs) and
    /// consumes strictly through the last complete newline so partial writes wait for the next call.
    static func parseIncremental(fileURL: URL, from offset: UInt64) -> Incremental {
        var st = stat()
        let statOK = fileURL.withUnsafeFileSystemRepresentation { ptr -> Bool in
            guard let ptr else { return false }
            return stat(ptr, &st) == 0 && st.st_size >= 0
        }
        guard statOK else {
            return Incremental(events: [], titles: [:], newOffset: offset, reset: false)
        }
        let size = UInt64(st.st_size)
        let start: UInt64 = offset > size ? 0 : offset   // shrank → re-read from the top
        let reset = start == 0
        guard start < size else {
            return Incremental(events: [], titles: [:], newOffset: min(offset, size), reset: reset)
        }

        guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
            return Incremental(events: [], titles: [:], newOffset: offset, reset: false)
        }
        defer { try? handle.close() }
        if start > 0 {
            guard (try? handle.seek(toOffset: start)) != nil else {
                return Incremental(events: [], titles: [:], newOffset: offset, reset: false)
            }
        }

        let streamed = streamParse(handle: handle, startOffset: start, includeTrailingPartial: false)
        return Incremental(
            events: streamed.batch.events,
            titles: streamed.batch.titles,
            newOffset: streamed.newOffset,
            reset: reset
        )
    }

    private static func streamParse(
        handle: FileHandle,
        startOffset: UInt64,
        includeTrailingPartial: Bool
    ) -> (batch: Batch, newOffset: UInt64) {
        var events: [UsageEvent] = []
        var titles: [String: String] = [:]
        let decoder = makeDecoder()
        var carry = Data()
        var consumed: UInt64 = 0

        usageBytes.withUnsafeBytes { usageBuf in
            assistantBytes.withUnsafeBytes { assistantBuf in
                titleBytes.withUnsafeBytes { titleBuf in
                    guard let usageBase = usageBuf.baseAddress,
                          let assistantBase = assistantBuf.baseAddress,
                          let titleBase = titleBuf.baseAddress else { return }
                    let needles = Needles(
                        usageBase: usageBase, usageLen: usageBuf.count,
                        assistantBase: assistantBase, assistantLen: assistantBuf.count,
                        titleBase: titleBase, titleLen: titleBuf.count
                    )

                    while let chunk = autoreleasepool(invoking: { try? handle.read(upToCount: streamChunkBytes) }),
                          !chunk.isEmpty {
                        autoreleasepool {
                            if carry.isEmpty {
                                chunk.withUnsafeBytes { raw in
                                    guard let base = raw.baseAddress, raw.count > 0 else { return }
                                    if let lastNL = lastNewlineIndex(in: raw) {
                                        let completeCount = lastNL + 1
                                        let complete = UnsafeRawBufferPointer(start: base, count: completeCount)
                                        parseLines(in: complete, needles: needles, decoder: decoder, events: &events, titles: &titles)
                                        consumed += UInt64(completeCount)
                                        if completeCount < raw.count {
                                            carry.append(contentsOf: raw[completeCount...])
                                        }
                                    } else {
                                        carry.append(chunk)
                                    }
                                }
                            } else {
                                chunk.withUnsafeBytes { raw in
                                    guard raw.baseAddress != nil, raw.count > 0 else { return }
                                    if let lastNL = lastNewlineIndex(in: raw) {
                                        let completeCount = lastNL + 1
                                        carry.append(contentsOf: raw[0..<completeCount])
                                        carry.withUnsafeBytes { full in
                                            parseLines(in: full, needles: needles, decoder: decoder, events: &events, titles: &titles)
                                        }
                                        consumed += UInt64(carry.count)
                                        carry.removeAll(keepingCapacity: true)
                                        if completeCount < raw.count {
                                            carry.append(contentsOf: raw[completeCount...])
                                        }
                                    } else {
                                        carry.append(chunk)
                                    }
                                }
                            }
                        }
                    }

                    if includeTrailingPartial, !carry.isEmpty {
                        carry.withUnsafeBytes { full in
                            parseLines(in: full, needles: needles, decoder: decoder, events: &events, titles: &titles)
                        }
                        consumed += UInt64(carry.count)
                        carry.removeAll(keepingCapacity: false)
                    }
                }
            }
        }
        return (Batch(events: events, titles: titles), startOffset + consumed)
    }

    private struct Needles {
        let usageBase: UnsafeRawPointer
        let usageLen: Int
        let assistantBase: UnsafeRawPointer
        let assistantLen: Int
        let titleBase: UnsafeRawPointer
        let titleLen: Int
    }

    static func parse(data: Data) -> [UsageEvent] { parseBatch(data: data).events }

    /// Parse newline-delimited JSON out of a Data buffer into events + titles. Malformed lines are
    /// skipped, so one bad (or partially-written) line never sinks the batch.
    static func parseBatch(data: Data) -> Batch {
        data.withUnsafeBytes { parseBatch(buffer: $0) }
    }

    /// Zero-copy line walker using `Darwin.memchr` + `Darwin.memmem` to pre-filter raw UTF-8 bytes
    /// before allocating `Data` or invoking `JSONDecoder`. Multi-MB `user`/`tool_result` lines are
    /// skipped entirely in native byte scans.
    private static func parseBatch(buffer: UnsafeRawBufferPointer) -> Batch {
        guard buffer.baseAddress != nil, buffer.count > 0 else {
            return Batch(events: [], titles: [:])
        }
        var events: [UsageEvent] = []
        var titles: [String: String] = [:]
        let decoder = makeDecoder()

        usageBytes.withUnsafeBytes { usageBuf in
            assistantBytes.withUnsafeBytes { assistantBuf in
                titleBytes.withUnsafeBytes { titleBuf in
                    guard let usageBase = usageBuf.baseAddress,
                          let assistantBase = assistantBuf.baseAddress,
                          let titleBase = titleBuf.baseAddress else { return }
                    let needles = Needles(
                        usageBase: usageBase, usageLen: usageBuf.count,
                        assistantBase: assistantBase, assistantLen: assistantBuf.count,
                        titleBase: titleBase, titleLen: titleBuf.count
                    )
                    parseLines(in: buffer, needles: needles, decoder: decoder, events: &events, titles: &titles)
                }
            }
        }
        return Batch(events: events, titles: titles)
    }

    private static func parseLines(
        in buffer: UnsafeRawBufferPointer,
        needles: Needles,
        decoder: JSONDecoder,
        events: inout [UsageEvent],
        titles: inout [String: String]
    ) {
        guard let base = buffer.baseAddress, buffer.count > 0 else { return }
        var offset = 0
        let total = buffer.count
        while offset < total {
            let linePtr = base.advanced(by: offset)
            let remaining = total - offset
            let nlPtr = Darwin.memchr(linePtr, 0x0A, remaining)
            let lineLen = nlPtr.map { linePtr.distance(to: UnsafeRawPointer($0)) } ?? remaining
            offset += lineLen + (nlPtr != nil ? 1 : 0)
            guard lineLen > 0 else { continue }

            let hasUsage = lineLen >= needles.usageLen
                && Darwin.memmem(linePtr, lineLen, needles.usageBase, needles.usageLen) != nil
                && lineLen >= needles.assistantLen
                && Darwin.memmem(linePtr, lineLen, needles.assistantBase, needles.assistantLen) != nil
            if hasUsage {
                let d = Data(bytes: linePtr, count: lineLen)
                if let e = parseLine(d, decoder: decoder) {
                    events.append(e)
                    continue
                }
                if lineLen >= needles.titleLen,
                   Darwin.memmem(linePtr, lineLen, needles.titleBase, needles.titleLen) != nil,
                   let t = try? decoder.decode(TitleLine.self, from: d),
                   t.type == "custom-title", let sid = t.sessionId, let title = t.customTitle {
                    titles[sid] = title
                }
                continue
            }
            if lineLen >= needles.titleLen,
               Darwin.memmem(linePtr, lineLen, needles.titleBase, needles.titleLen) != nil {
                let d = Data(bytes: linePtr, count: lineLen)
                if let t = try? decoder.decode(TitleLine.self, from: d),
                   t.type == "custom-title", let sid = t.sessionId, let title = t.customTitle {
                    titles[sid] = title
                }
            }
        }
    }

    private static func lastNewlineIndex(in buffer: UnsafeRawBufferPointer) -> Int? {
        var i = buffer.count - 1
        while i >= 0 {
            if buffer.load(fromByteOffset: i, as: UInt8.self) == 0x0A { return i }
            i -= 1
        }
        return nil
    }

    private static func parseLine(_ data: Data, decoder: JSONDecoder) -> UsageEvent? {
        guard let line = try? decoder.decode(Line.self, from: data),
              line.type == "assistant",
              let msg = line.message,
              let usage = msg.usage,
              let model = msg.model, model != "<synthetic>",
              let ts = line.timestamp,
              let sid = line.sessionId
        else { return nil }
        return UsageEvent(
            timestamp: ts,
            sessionId: sid,
            requestId: line.requestId,
            messageId: msg.id,
            model: model,
            cwd: line.cwd ?? "",
            inputTokens: usage.input_tokens ?? 0,
            outputTokens: usage.output_tokens ?? 0,
            cacheCreationTokens: usage.cache_creation_input_tokens ?? 0,
            cacheReadTokens: usage.cache_read_input_tokens ?? 0,
            cacheCreation1hTokens: usage.cache_creation?.ephemeral_1h_input_tokens ?? 0,
            isSidechain: line.isSidechain ?? false)
    }
}
