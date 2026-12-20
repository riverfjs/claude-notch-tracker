import Foundation
import SQLite3

/// Token totals read out of Antigravity's local conversation stores.
///
/// The quota feed reports how much allowance is *left*; nothing in it says what was actually
/// spent, on which model, or in which project. These are the numbers that fill the chart, the
/// stat tiles, and the sessions list — and being local, they survive an offline or signed-out
/// `agy`, which the quota call does not.
struct AntigravityLocalStats: Sendable, Equatable {
    /// startOfDay → input + output tokens.
    var tokensByDay: [Date: Int] = [:]
    var totalTokens = 0
    var totalTurns = 0
    var thinkingTokens = 0
    /// Model name → turns served by it.
    var turnsByModel: [String: Int] = [:]
    /// Human-readable model label from the most recent turn (e.g. "Gemini Neon (High)").
    var latestModel: String?
    var latestModelDate: Date = .distantPast
    var conversations: [Conversation] = []

    struct Conversation: Sendable, Equatable {
        let id: String
        var tokens: Int
        var turns: Int
        var last: Date
        /// Local folder the conversation ran against, when the store records one.
        var workspace: String?
    }

    var isEmpty: Bool { totalTurns == 0 }

    /// The model that served the most turns.
    var topModel: String? {
        turnsByModel.max { lhs, rhs in
            lhs.value == rhs.value ? lhs.key < rhs.key : lhs.value < rhs.value
        }?.key
    }

    func tokens(on day: Date) -> Int {
        tokensByDay[Calendar.current.startOfDay(for: day)] ?? 0
    }
}

/// Scans the conversation stores, caching each one by modification date so a poll re-reads only
/// what actually changed.
///
/// Not an actor by design: every method blocks on file and SQLite I/O, and actors run on the
/// cooperative pool where blocking starves unrelated tasks. The owning provider confines all
/// calls to its own utility queue instead.
final class AntigravityLocalStore: @unchecked Sendable {
    /// Captures both the main database and its SQLite WAL so active desktop conversations
    /// invalidate the cache as soon as new turns append to `.db-wal`.
    private struct FileFingerprint: Equatable {
        let dbMtime: Date
        let dbSize: Int64
        let walMtime: Date?
        let walSize: Int64?

        static func of(_ url: URL) -> FileFingerprint {
            let dbValues = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            let walURL = URL(fileURLWithPath: url.path + "-wal")
            let walValues = try? walURL.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            return FileFingerprint(
                dbMtime: dbValues?.contentModificationDate ?? .distantPast,
                dbSize: Int64(dbValues?.fileSize ?? 0),
                walMtime: walValues?.contentModificationDate,
                walSize: walValues?.fileSize.map(Int64.init)
            )
        }

        var latestModified: Date {
            if let walMtime, walMtime > dbMtime { return walMtime }
            return dbMtime
        }
    }

    /// A single store's contribution, kept so an unchanged file costs stat() and no parsing.
    private struct CachedStore {
        let fingerprint: FileFingerprint
        let stats: AntigravityLocalStats
    }

    private var cache: [URL: CachedStore] = [:]
    private let locateStores: @Sendable () -> [URL]

    /// `locateStores` is injectable so tests can point the reader at a fixture directory —
    /// `FileManager.homeDirectoryForCurrentUser` ignores `$HOME`, so there is no way to redirect
    /// the real lookup from a test without it.
    init(locateStores: @escaping @Sendable () -> [URL] = { AntigravityPaths.conversationStores() }) {
        self.locateStores = locateStores
    }

    func scan() -> AntigravityLocalStats {
        let stores = locateStores()
        var merged = AntigravityLocalStats()
        var seen: Set<URL> = []

        for url in stores {
            seen.insert(url)
            let fingerprint = FileFingerprint.of(url)

            let stats: AntigravityLocalStats
            if let cached = cache[url], cached.fingerprint == fingerprint {
                stats = cached.stats
            } else {
                stats = Self.read(store: url, fallbackModified: fingerprint.latestModified)
                cache[url] = CachedStore(fingerprint: fingerprint, stats: stats)
            }
            merged.merge(stats)
        }

        // Drop stores that have since been deleted, so the cache tracks the directory rather
        // than growing for the life of the process.
        cache = cache.filter { seen.contains($0.key) }
        merged.conversations.sort { $0.last > $1.last }
        return merged
    }

    /// Whether a store can be opened at all — used by the integration test to tell an empty
    /// history apart from stores that silently failed to open.
    static func canRead(_ url: URL) -> Bool {
        guard let handle = open(url) else { return false }
        sqlite3_close(handle)
        return true
    }

    // MARK: reading one store

    /// Field numbers inside a `gen_metadata` blob.
    ///
    /// Antigravity ships no schema for these, so the layout below was read off the wire format
    /// and checked against a full local history: `output == thinking + text` held for every one
    /// of 2,638 turns, which is what pins fields 3, 9 and 10 to their meanings. Anything that
    /// fails to decode is skipped, so a schema change costs accuracy, never a crash.
    ///
    /// The tree is nested here because a number means different things at different depths:
    /// field 9 is the thinking count inside `usage`, and the timing submessage inside the record.
    private enum Field {
        /// The turn record wrapping everything below.
        static let record = 1
        /// Packed varint indices into the `steps` table (current desktop + CLI layout).
        static let stepIndices = 2

        enum Record {
            static let usage = 4        // token counts for this turn
            static let timing = 9       // wall-clock timing for the turn (legacy layout)
            static let model = 19       // e.g. "gemini-3.7-flash"
            static let displayModel = 21 // e.g. "Gemini Neon (High)"
        }

        enum Usage {
            static let input = 2        // prompt tokens sent
            static let output = 3       // thinking + text
            static let thinking = 9     // reasoning portion of the output
        }

        enum Timing {
            static let startedAt = 4    // a google.protobuf.Timestamp
        }

        enum Timestamp {
            static let seconds = 1      // unix seconds
        }

        enum Trajectory {
            static let workspaceNested = 1 // nested message whose field 1 is file:// URI
            static let createdAt = 2       // a google.protobuf.Timestamp
            static let workspace = 7       // "file:///path/to/project"
        }

        enum StepMetadata {
            static let createdAt = 1    // a google.protobuf.Timestamp
        }
    }

    private struct TrajectoryInfo {
        var workspace: String?
        var createdAt: Date?
    }

    /// Guards against a misparse turning one corrupt row into billions of tokens.
    private static let maximumPlausibleTokens = 100_000_000

    private static func read(store url: URL, fallbackModified: Date) -> AntigravityLocalStats {
        var stats = AntigravityLocalStats()
        guard let handle = open(url) else { return stats }
        defer { sqlite3_close(handle) }

        let id = url.deletingPathExtension().lastPathComponent
        let info = trajectoryInfo(in: handle)
        let stepTimestamps = self.stepTimestamps(in: handle)
        var tokens = 0
        var turns = 0
        var last = Date.distantPast
        let calendar = Calendar.current
        let fileDate: Date? = fallbackModified > .distantPast ? fallbackModified : nil

        query(handle, "SELECT data FROM gen_metadata") { statement in
            guard let pointer = sqlite3_column_blob(statement, 0) else { return }
            let count = Int(sqlite3_column_bytes(statement, 0))
            guard count > 0 else { return }
            let blob = Data(bytes: pointer, count: count)

            let root = ProtobufMessage(blob)
            guard let record = root.message(Field.record),
                  let usage = record.message(Field.Record.usage) else { return }

            let input = Int(usage.varint(Field.Usage.input) ?? 0)
            let output = Int(usage.varint(Field.Usage.output) ?? 0)
            let thinking = Int(usage.varint(Field.Usage.thinking) ?? 0)
            guard input >= 0, output >= 0,
                  input < maximumPlausibleTokens, output < maximumPlausibleTokens else { return }

            let total = input + output
            tokens += total
            turns += 1
            stats.thinkingTokens += max(0, min(thinking, output))

            let rawModel = record.string(Field.Record.model)
            if let model = rawModel, !model.isEmpty {
                stats.turnsByModel[model, default: 0] += 1
            }

            let turnDate = resolveTurnDate(
                root: root,
                record: record,
                stepTimestamps: stepTimestamps,
                trajectoryCreatedAt: info.createdAt,
                fileFallback: fileDate
            )
            if let turnDate {
                stats.tokensByDay[calendar.startOfDay(for: turnDate), default: 0] += total
                if turnDate > last { last = turnDate }
            }

            let displayLabel: String? = {
                if let explicit = record.string(Field.Record.displayModel), !explicit.isEmpty {
                    return explicit
                }
                if let rawModel, !rawModel.isEmpty {
                    return rawModel
                        .split(separator: "-")
                        .map { $0.first?.isNumber == true ? String($0) : $0.capitalized }
                        .joined(separator: " ")
                }
                return nil
            }()
            if let displayLabel {
                let candidateDate = turnDate ?? .distantPast
                if stats.latestModel == nil || candidateDate >= stats.latestModelDate {
                    stats.latestModel = displayLabel
                    stats.latestModelDate = candidateDate
                }
            }
        }

        guard turns > 0 else { return stats }
        stats.totalTokens = tokens
        stats.totalTurns = turns
        stats.conversations = [
            .init(id: id, tokens: tokens, turns: turns,
                  last: last,
                  workspace: info.workspace)
        ]
        return stats
    }

    private static func resolveTurnDate(
        root: ProtobufMessage,
        record: ProtobufMessage,
        stepTimestamps: [Int: Date],
        trajectoryCreatedAt: Date?,
        fileFallback: Date?
    ) -> Date? {
        // 1. Legacy gen_metadata.record.timing.startedAt.seconds
        if let seconds = record.message(Field.Record.timing)?
            .message(Field.Timing.startedAt)?
            .varint(Field.Timestamp.seconds), seconds > 0 {
            return Date(timeIntervalSince1970: TimeInterval(seconds))
        }
        // 2. Current layout: gen_metadata.step_indices (field 2) -> steps.metadata.createdAt
        for rawIndex in root.packedVarints(Field.stepIndices) {
            if let index = Int(exactly: rawIndex), let date = stepTimestamps[index] {
                return date
            }
        }
        // 3. Conversation creation timestamp from trajectory_metadata_blob
        if let trajectoryCreatedAt {
            return trajectoryCreatedAt
        }
        // 4. Store / WAL modification timestamp fallback
        return fileFallback
    }

    /// Maps `steps.idx` to its creation timestamp (`metadata.f1.f1`).
    private static func stepTimestamps(in handle: OpaquePointer) -> [Int: Date] {
        var result: [Int: Date] = [:]
        query(handle, "SELECT idx, metadata FROM steps WHERE metadata IS NOT NULL") { statement in
            let idx = Int(sqlite3_column_int64(statement, 0))
            guard let pointer = sqlite3_column_blob(statement, 1) else { return }
            let count = Int(sqlite3_column_bytes(statement, 1))
            guard count > 0 else { return }
            let blob = Data(bytes: pointer, count: count)
            if let seconds = ProtobufMessage(blob)
                .message(Field.StepMetadata.createdAt)?
                .varint(Field.Timestamp.seconds), seconds > 0 {
                result[idx] = Date(timeIntervalSince1970: TimeInterval(seconds))
            }
        }
        return result
    }

    /// The project folder and creation time a conversation ran with, if the store recorded them.
    private static func trajectoryInfo(in handle: OpaquePointer) -> TrajectoryInfo {
        var info = TrajectoryInfo()
        var uri: String?
        query(handle, "SELECT data FROM trajectory_metadata_blob LIMIT 1") { statement in
            guard let pointer = sqlite3_column_blob(statement, 0) else { return }
            let count = Int(sqlite3_column_bytes(statement, 0))
            guard count > 0 else { return }
            let message = ProtobufMessage(Data(bytes: pointer, count: count))
            uri = message.string(Field.Trajectory.workspace)
                ?? message.message(Field.Trajectory.workspaceNested)?.string(1)
            if let seconds = message.message(Field.Trajectory.createdAt)?
                .varint(Field.Timestamp.seconds), seconds > 0 {
                info.createdAt = Date(timeIntervalSince1970: TimeInterval(seconds))
            }
        }
        if let uri, !uri.isEmpty {
            // Stored as a file:// URL; the display name only ever wants the folder.
            let path = URL(string: uri)?.path ?? uri
            let folder = (path as NSString).lastPathComponent
            if !folder.isEmpty { info.workspace = folder }
        }
        return info
    }

    // MARK: sqlite

    /// Opens read-only, and never writes: the app must not disturb a store the CLI owns.
    private static func open(_ url: URL) -> OpaquePointer? {
        var handle: OpaquePointer?
        if sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
           let openHandle = handle,
           canPrepare(openHandle) {
            return openHandle
        }
        sqlite3_close(handle)
        handle = nil

        // A store in WAL mode without a writable -shm file (or being written right now) can pass
        // `sqlite3_open_v2` lazily and then fail its first `sqlite3_prepare_v2` with
        // `SQLITE_CANTOPEN`. `immutable=1` reads the main database without touching -shm/-wal.
        guard let encoded = url.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              sqlite3_open_v2("file:\(encoded)?immutable=1", &handle,
                              SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              let immutableHandle = handle,
              canPrepare(immutableHandle) else {
            sqlite3_close(handle)
            return nil
        }
        return immutableHandle
    }

    private static func canPrepare(_ handle: OpaquePointer) -> Bool {
        var statement: OpaquePointer?
        let status = sqlite3_prepare_v2(handle, "SELECT 1 FROM sqlite_master LIMIT 1", -1, &statement, nil)
        sqlite3_finalize(statement)
        return status == SQLITE_OK
    }

    private static func query(_ handle: OpaquePointer, _ sql: String,
                              row: (OpaquePointer) -> Void) {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else {
            sqlite3_finalize(statement)
            return
        }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW {
            row(statement)
        }
    }
}

private extension AntigravityLocalStats {
    mutating func merge(_ other: AntigravityLocalStats) {
        totalTokens += other.totalTokens
        totalTurns += other.totalTurns
        thinkingTokens += other.thinkingTokens
        tokensByDay.merge(other.tokensByDay, uniquingKeysWith: +)
        turnsByModel.merge(other.turnsByModel, uniquingKeysWith: +)
        if let otherModel = other.latestModel {
            if latestModel == nil || other.latestModelDate > latestModelDate {
                latestModel = otherModel
                latestModelDate = other.latestModelDate
            }
        }
        conversations.append(contentsOf: other.conversations)
    }
}
