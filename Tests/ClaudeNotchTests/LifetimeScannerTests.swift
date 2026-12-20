import Foundation
import os
import Testing
@testable import ClaudeNotch

private final class ParseRecorder: Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: [String]())

    func record(_ url: URL) {
        lock.withLock { $0.append(url.lastPathComponent) }
    }

    func reset() {
        lock.withLock { $0.removeAll() }
    }

    var recorded: [String] {
        lock.withLock { $0 }
    }
}

private final class FileListBox: Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: [URL]())

    init(_ urls: [URL] = []) {
        lock.withLock { $0 = urls }
    }

    func set(_ urls: [URL]) {
        lock.withLock { $0 = urls }
    }

    func get() -> [URL] {
        lock.withLock { $0 }
    }
}

@Suite struct LifetimeScannerTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("claude-notch-lifetime-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeLog(
        at url: URL,
        contents: String,
        mtime: Date = Date(timeIntervalSince1970: 1_790_000_000)
    ) throws {
        try Data(contents.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: mtime], ofItemAtPath: url.path)
    }

    private func isoString(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: false))
    }

    private func assistantLine(
        timestamp: Date,
        sessionId: String = "s1",
        requestId: String,
        messageId: String,
        model: String = "claude-opus-4-8",
        cwd: String = "/Users/me/code/proj",
        input: Int = 100,
        output: Int = 50
    ) -> String {
        """
        {"type":"assistant","timestamp":"\(isoString(timestamp))","sessionId":"\(sessionId)","requestId":"\(requestId)","cwd":"\(cwd)","message":{"id":"\(messageId)","model":"\(model)","usage":{"input_tokens":\(input),"output_tokens":\(output)}}}
        """
    }

    private func localDayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func localNoon(year: Int, month: Int, day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    @Test func cacheHitSkipsReparsingAndMatchesTotals() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = localNoon(year: 2026, month: 12, day: 20)
        let logA = dir.appendingPathComponent("a.jsonl")
        let cacheURL = dir.appendingPathComponent("cache/lifetime-cache-v1.json")
        try writeLog(
            at: logA,
            contents: assistantLine(timestamp: now, requestId: "r1", messageId: "m1", input: 100, output: 50) + "\n"
        )

        let recorder = ParseRecorder()
        let scanner = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { [logA] },
            parseFile: { url in
                recorder.record(url)
                return try LogParser.parse(fileURL: url)
            }
        )

        let first = await scanner.scan(now: now)
        #expect(first.tokens == 150)
        #expect(recorder.recorded == ["a.jsonl"])

        recorder.reset()
        let second = await scanner.scan(now: now)
        #expect(recorder.recorded.isEmpty)
        #expect(second == first)
    }

    @Test func incrementalInvalidationReparsesOnlyModifiedFile() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = localNoon(year: 2026, month: 12, day: 20)
        let logA = dir.appendingPathComponent("a.jsonl")
        let logB = dir.appendingPathComponent("b.jsonl")
        let cacheURL = dir.appendingPathComponent("lifetime-cache-v1.json")

        let baseMtime = Date(timeIntervalSince1970: 1_790_000_000)
        try writeLog(
            at: logA,
            contents: assistantLine(timestamp: now, requestId: "r1", messageId: "m1", cwd: "/w/alpha", input: 100, output: 50) + "\n",
            mtime: baseMtime
        )
        try writeLog(
            at: logB,
            contents: assistantLine(timestamp: now, requestId: "r2", messageId: "m2", cwd: "/w/beta", input: 200, output: 100) + "\n",
            mtime: baseMtime
        )

        let recorder = ParseRecorder()
        let scanner = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { [logA, logB] },
            parseFile: { url in
                recorder.record(url)
                return try LogParser.parse(fileURL: url)
            }
        )

        let first = await scanner.scan(now: now)
        #expect(first.tokens == 450)
        #expect(Set(recorder.recorded) == Set(["a.jsonl", "b.jsonl"]))

        // Modify only b.jsonl (both content length and mtime change).
        let updated = assistantLine(timestamp: now, requestId: "r2", messageId: "m2", cwd: "/w/beta", input: 200, output: 100)
            + "\n"
            + assistantLine(timestamp: now, requestId: "r3", messageId: "m3", cwd: "/w/beta", input: 300, output: 50)
            + "\n"
        try writeLog(at: logB, contents: updated, mtime: baseMtime.addingTimeInterval(60))

        recorder.reset()
        let second = await scanner.scan(now: now)
        #expect(recorder.recorded == ["b.jsonl"])
        #expect(second.tokens == 800)
        #expect(second.projects.map(\.name) == ["beta", "alpha"])
    }

    @Test func deletionPrunesRemovedFileFromTotals() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = localNoon(year: 2026, month: 12, day: 20)
        let logA = dir.appendingPathComponent("a.jsonl")
        let logB = dir.appendingPathComponent("b.jsonl")
        let cacheURL = dir.appendingPathComponent("lifetime-cache-v1.json")

        try writeLog(
            at: logA,
            contents: assistantLine(timestamp: now, requestId: "r1", messageId: "m1", cwd: "/w/alpha", input: 100, output: 50) + "\n"
        )
        try writeLog(
            at: logB,
            contents: assistantLine(timestamp: now, requestId: "r2", messageId: "m2", cwd: "/w/beta", input: 400, output: 100) + "\n"
        )

        let files = FileListBox([logA, logB])
        let recorder = ParseRecorder()
        let scanner = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { files.get() },
            parseFile: { url in
                recorder.record(url)
                return try LogParser.parse(fileURL: url)
            }
        )

        let first = await scanner.scan(now: now)
        #expect(first.tokens == 650)

        try FileManager.default.removeItem(at: logB)
        files.set([logA])
        recorder.reset()

        let afterDelete = await scanner.scan(now: now)
        #expect(recorder.recorded.isEmpty)
        #expect(afterDelete.tokens == 150)
        #expect(afterDelete.projects.map(\.name) == ["alpha"])

        // Confirm pruning persisted to disk across relaunch.
        let relaunched = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { [logA] },
            parseFile: { url in
                recorder.record(url)
                return try LogParser.parse(fileURL: url)
            }
        )
        let cached = await relaunched.cachedTotals(now: now)
        #expect(cached.tokens == 150)
        #expect(cached.projects.map(\.name) == ["alpha"])
    }

    @Test func relaunchLoadsCacheImmediatelyWithZeroReparsing() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = localNoon(year: 2026, month: 12, day: 20)
        let logA = dir.appendingPathComponent("a.jsonl")
        let cacheURL = dir.appendingPathComponent("nested/lifetime-cache-v1.json")
        try writeLog(
            at: logA,
            contents: assistantLine(timestamp: now, requestId: "r1", messageId: "m1", model: "claude-fable-5-1", input: 1000, output: 200) + "\n"
        )

        let firstScanner = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { [logA] },
            parseFile: { try LogParser.parse(fileURL: $0) }
        )
        let initial = await firstScanner.scan(now: now)
        #expect(initial.tokens == 1200)
        #expect(initial.fableTokens == 1200)

        let recorder = ParseRecorder()
        let relaunched = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { [logA] },
            parseFile: { url in
                recorder.record(url)
                return try LogParser.parse(fileURL: url)
            }
        )

        let hydrated = await relaunched.cachedTotals(now: now)
        #expect(hydrated == initial)
        #expect(recorder.recorded.isEmpty)

        let rescanned = await relaunched.scan(now: now)
        #expect(rescanned == initial)
        #expect(recorder.recorded.isEmpty)
    }

    @Test func dayRolloverFiltersRecentDaysAndWeekModelCostWithoutReparsing() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let eventDate = localNoon(year: 2026, month: 12, day: 20)
        let eventKey = localDayString(eventDate)
        let logA = dir.appendingPathComponent("a.jsonl")
        let cacheURL = dir.appendingPathComponent("lifetime-cache-v1.json")
        try writeLog(
            at: logA,
            contents: assistantLine(timestamp: eventDate, requestId: "r1", messageId: "m1", model: "claude-opus-4-8", input: 500, output: 100) + "\n"
        )

        let recorder = ParseRecorder()
        let scanner = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { [logA] },
            parseFile: { url in
                recorder.record(url)
                return try LogParser.parse(fileURL: url)
            }
        )

        let day0 = await scanner.scan(now: eventDate)
        #expect(day0.recentDays[eventKey]?.tokens == 600)
        #expect((day0.weekModelCost["claude-opus-4-8"] ?? 0) > 0)
        #expect(recorder.recorded == ["a.jsonl"])

        recorder.reset()

        // 7 calendar days later: still within 8-day recentDays, dropped from 7-day weekModelCost.
        let day7 = Calendar.current.date(byAdding: .day, value: 7, to: eventDate)!
        let totalsDay7 = await scanner.cachedTotals(now: day7)
        #expect(totalsDay7.tokens == 600)
        #expect(totalsDay7.recentDays[eventKey]?.tokens == 600)
        #expect(totalsDay7.weekModelCost.isEmpty)

        // 8 calendar days later: dropped from both recentDays and weekModelCost, lifetime intact.
        let day8 = Calendar.current.date(byAdding: .day, value: 8, to: eventDate)!
        let totalsDay8 = await scanner.scan(now: day8)
        #expect(recorder.recorded.isEmpty)
        #expect(totalsDay8.tokens == 600)
        #expect(totalsDay8.recentDays.isEmpty)
        #expect(totalsDay8.weekModelCost.isEmpty)
    }

    @Test func corruptAndMismatchedSchemaCacheFallBackCleanly() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = localNoon(year: 2026, month: 12, day: 20)
        let logA = dir.appendingPathComponent("a.jsonl")
        let cacheURL = dir.appendingPathComponent("lifetime-cache-v1.json")
        try writeLog(
            at: logA,
            contents: assistantLine(timestamp: now, requestId: "r1", messageId: "m1", input: 120, output: 30) + "\n"
        )

        // Invalid JSON
        try Data("{not-json".utf8).write(to: cacheURL)
        let recorder = ParseRecorder()
        let scanner = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { [logA] },
            parseFile: { url in
                recorder.record(url)
                return try LogParser.parse(fileURL: url)
            }
        )

        let emptyFromCorrupt = await scanner.cachedTotals(now: now)
        #expect(emptyFromCorrupt.tokens == 0)

        let recovered = await scanner.scan(now: now)
        #expect(recovered.tokens == 150)
        #expect(recorder.recorded == ["a.jsonl"])

        // Wrong schema version
        try Data(#"{"schemaVersion":999,"files":{}}"#.utf8).write(to: cacheURL)
        let wrongSchemaRecorder = ParseRecorder()
        let wrongSchemaScanner = LifetimeScanner(
            cacheURL: cacheURL,
            locateFiles: { [logA] },
            parseFile: { url in
                wrongSchemaRecorder.record(url)
                return try LogParser.parse(fileURL: url)
            }
        )

        let recoveredFromSchema = await wrongSchemaScanner.scan(now: now)
        #expect(recoveredFromSchema.tokens == 150)
        #expect(wrongSchemaRecorder.recorded == ["a.jsonl"])
    }

    @Test func logParserHandlesFractionalAndPlainISO8601AndPrefilterEdgeCases() {
        let raw = """
        {"type":"user","timestamp":"2026-07-03T19:31:30Z","sessionId":"s1","message":{"role":"user","content":"\(String(repeating: "A", count: 1024))"}}

        {"type":"assistant","timestamp":"2026-07-03T19:31:34.147Z","sessionId":"s1","requestId":"r1","message":{"id":"m1","model":"claude-opus-4-8","usage":{"input_tokens":10,"output_tokens":5}}}
        {"type":"assistant","timestamp":"2026-07-03T19:31:34Z","sessionId":"s1","requestId":"r2","message":{"id":"m2","model":"claude-opus-4-8","usage":{"input_tokens":20,"output_tokens":10}}}
        {"type":"custom-title","sessionId":"s1","customTitle":"Fix \\"usage\\" in \\"assistant\\""}
        """
        let batch = LogParser.parseBatch(data: Data(raw.utf8))
        #expect(batch.events.count == 2)
        #expect(abs(batch.events[0].timestamp.timeIntervalSince1970 - 1_783_107_094.147) < 0.001)
        #expect(abs(batch.events[1].timestamp.timeIntervalSince1970 - 1_783_107_094.0) < 0.001)
        #expect(batch.titles["s1"] == #"Fix "usage" in "assistant""#)
    }
}
