import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct UsageUnitTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var snapshot: ProviderUsageSnapshot {
        ProviderUsageSnapshot(
            provider: .claude,
            todayCost: 18.4, todayTokens: 9_200_000,
            lifetimeCost: 4_960.4, lifetimeTokens: 2_380_000_000,
            dailySeries: [DailyUsagePoint(date: now, tokens: 9_200_000, cost: 18.4)]
        )
    }

    @Test func tokensDropEveryMoneyFigure() {
        let tokens = snapshot.counting(.tokens)
        #expect(tokens.todayCost == nil)
        #expect(tokens.lifetimeCost == nil)
        #expect(tokens.todayTokens == 9_200_000)
        #expect(tokens.lifetimeTokens == 2_380_000_000)
        #expect(tokens.dailySeries == [DailyUsagePoint(date: now, tokens: 9_200_000)])
    }

    @Test func costLeavesTheSnapshotAlone() {
        #expect(snapshot.counting(.cost) == snapshot)
    }

    @Test func onlyProvidersWithBothUnitsOfferTheChoice() {
        #expect(UsageProviderID.allCases.filter(\.hasUnitChoice) == [.claude, .opencodeGo])
        #expect(UsageUnit(persisted: nil) == .cost)
        #expect(UsageUnit(persisted: "tokens") == .tokens)
    }

    @Test func heatmapLevelsSplitTheActiveDaysIntoQuarters() {
        let values: [Double] = [0, 1, 2, 3, 4, 5, 6, 7, 8]
        #expect(HeatmapGeometry.level(of: 0, among: values) == 0)
        #expect(HeatmapGeometry.level(of: 1, among: values) == 1)
        #expect(HeatmapGeometry.level(of: 3, among: values) == 2)
        #expect(HeatmapGeometry.level(of: 5, among: values) == 3)
        #expect(HeatmapGeometry.level(of: 8, among: values) == 4)
    }

    @Test func heatmapColumnsEndOnTodayAndStartOnTheFirstWeekday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 20))!
        let columns = HeatmapGeometry.columns(weeks: 32, endingAt: today, calendar: calendar)
        #expect(columns.count == 32)
        #expect(columns.allSatisfy { $0.count == 7 })
        let first = columns[0][0]!
        #expect(calendar.component(.weekday, from: first) == 2)
        #expect(columns.last!.compactMap { $0 }.last == today)
        #expect(columns.last![6] == today)
        #expect(HeatmapGeometry.weeks(fitting: 201) == 32)
        #expect(HeatmapGeometry.weeks(fitting: 100) < 32)
    }
}
