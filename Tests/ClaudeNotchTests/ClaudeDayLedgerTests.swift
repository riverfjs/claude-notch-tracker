import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct ClaudeDayLedgerTests {
    private func scratch() throws -> URL {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/test-scratch/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func keepsTheLargerReadingOfEachDay() {
        var ledger = ClaudeDayLedger()
        let first = ledger.merge(["2026-11-01": .init(tokens: 100, cost: 2), "2026-11-02": .init(tokens: 50, cost: 1)])
        let grew = ledger.merge(["2026-11-02": .init(tokens: 80, cost: 0.5)])
        let smaller = ledger.merge(["2026-11-01": .init(tokens: 10, cost: 1)])
        let empty = ledger.merge([:])
        #expect(first && grew && !smaller && !empty)
        #expect(ledger.days["2026-11-02"] == .init(tokens: 80, cost: 1))
        #expect(ledger.totalTokens == 180)
        #expect(ledger.totalCost == 3)
    }

    @Test func aDayStaysAfterItsLogIsGone() {
        var ledger = ClaudeDayLedger()
        _ = ledger.merge(["2026-10-01": .init(tokens: 900, cost: 9), "2026-12-20": .init(tokens: 10, cost: 0.1)])
        _ = ledger.merge(["2026-12-20": .init(tokens: 20, cost: 0.2)])
        #expect(ledger.days["2026-10-01"] == .init(tokens: 900, cost: 9))
        #expect(ledger.totalTokens == 920)
    }

    @Test func savesAndLoadsAndRefusesABrokenFile() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("nested/claude-days.json")
        #expect(try ClaudeDayLedger.load(from: url) == nil)
        var ledger = ClaudeDayLedger()
        _ = ledger.merge(["2026-12-01": .init(tokens: 42, cost: 4.2)])
        try ledger.save(to: url)
        #expect(try ClaudeDayLedger.load(from: url) == ledger)
        try Data("{".utf8).write(to: url)
        #expect(throws: DecodingError.self) { try ClaudeDayLedger.load(from: url) }
    }

    @Test func historyEndsTodayOldestFirst() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let calendar = Calendar.current
        let days = DailyUsagePoint.history(endingAt: now, calendar: calendar) { DailyUsagePoint(date: $0, tokens: 1) }
        #expect(days.count == DailyUsagePoint.historyDays)
        #expect(days.last?.date == calendar.startOfDay(for: now))
        #expect(zip(days, days.dropFirst()).allSatisfy { calendar.dateComponents([.day], from: $0.date, to: $1.date).day == 1 })
    }
}
