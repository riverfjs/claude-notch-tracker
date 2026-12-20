import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct ClaudeStatusFeedTests {
    private let written = """
    {"five_hour": {"used_percentage": 20, "resets_at": 1797720000}, \
    "seven_day": {"used_percentage": 57, "resets_at": 1798000000}, \
    "model_scoped": [{"display_name": "Fable", "utilization": 48, "resets_at": "2026-12-23T07:00:00.000Z"}], \
    "rate_remaining": 80, "ctx_remaining": 59, "updated_at": 1797707259}
    """

    private func feed(_ json: String, modifiedAt: Date = Date(timeIntervalSince1970: 0)) throws -> ClaudeStatusFeed {
        try ClaudeStatusFeed.decode(Data(json.utf8), modifiedAt: modifiedAt)
    }

    @Test func readsWhatTheStatusLineWrites() throws {
        let f = try feed(written)
        #expect(f.updatedAt == Date(timeIntervalSince1970: 1_797_707_259))
        #expect(f.fiveHour == .init(usedFraction: 0.2, resetsAt: Date(timeIntervalSince1970: 1_797_720_000)))
        #expect(f.sevenDay?.usedFraction == 0.57)
        #expect(f.fable?.usedFraction == 0.48)
        #expect(f.fable?.resetsAt == ISO8601DateFormatter().date(from: "2026-12-23T07:00:00Z"))
        #expect(f.sessionRemainingFraction == 0.8)
        #expect(f.contextRemainingFraction == 0.59)
        #expect(f.hasLimits)
    }

    @Test func freshnessIsThreeMinutes() throws {
        let f = try feed(written)
        #expect(f.isFresh(at: f.updatedAt.addingTimeInterval(179)))
        #expect(!f.isFresh(at: f.updatedAt.addingTimeInterval(181)))
    }

    @Test func limitsKeepExtrasFromTheLastAPIReading() throws {
        let f = try feed(written)
        let api = ClaudeLimits(sessionPct: 0.1, weeklyPct: 0.5, creditsPct: 0.3, creditsBalanceMinor: 4251,
                               creditsCurrency: "EUR", fablePct: 0.9, source: "Claude Code",
                               fetchedAt: Date(timeIntervalSince1970: 1_797_700_000))
        let merged = f.limits(extrasFrom: api)
        #expect(merged.sessionPct == 0.2)
        #expect(merged.weeklyPct == 0.57)
        #expect(merged.fablePct == 0.48)
        #expect(merged.creditsPct == 0.3)
        #expect(merged.creditsBalanceMinor == 4251)
        #expect(merged.source == ClaudeStatusFeed.source)
        #expect(merged.fetchedAt == f.updatedAt)
    }

    @Test func fableFallsBackToTheAPIWhenTheFeedHasNoModelWindow() throws {
        let f = try feed(#"{"five_hour": {"used_percentage": 5, "resets_at": null}, "updated_at": 1797707259}"#)
        let api = ClaudeLimits(fablePct: 0.4, fableResetsAt: Date(timeIntervalSince1970: 1_798_000_000),
                               fetchedAt: Date(timeIntervalSince1970: 1_797_700_000))
        let merged = f.limits(extrasFrom: api)
        #expect(merged.fablePct == 0.4)
        #expect(merged.fableResetsAt == Date(timeIntervalSince1970: 1_798_000_000))
    }

    @Test func legacyFeedWithoutTimestampUsesTheFileDateAndCarriesNoLimits() throws {
        let modified = Date(timeIntervalSince1970: 1_797_000_000)
        let f = try feed(#"{"rate_remaining": 64, "ctx_remaining": 30}"#, modifiedAt: modified)
        #expect(f.updatedAt == modified)
        #expect(!f.hasLimits)
        #expect(f.sessionRemainingFraction == 0.64)
    }

    @Test func missingFileIsNoFeedAndBrokenFileThrows() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/test-scratch/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(try ClaudeStatusFeed.load(from: dir.appendingPathComponent("missing.json")) == nil)
        let broken = dir.appendingPathComponent("broken.json")
        try Data("{not json".utf8).write(to: broken)
        #expect(throws: DecodingError.self) { try ClaudeStatusFeed.load(from: broken) }
    }
}
