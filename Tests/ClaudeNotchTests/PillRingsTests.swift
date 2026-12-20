import CoreGraphics
import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct PillRingsTests {
    private func limit(_ id: String, used: Double? = 0.5, group: String? = nil) -> UsageLimitMetric {
        UsageLimitMetric(id: id, label: id, usedFraction: used, resetsAt: nil, group: group)
    }

    private func snapshot(_ limits: [UsageLimitMetric]) -> ProviderUsageSnapshot {
        ProviderUsageSnapshot(provider: .claude, limits: limits)
    }

    @Test func pillReadsEveryWindowOfAProviderWithOneGroup() {
        let limits = [limit("5-Hour"), limit("7-Day"), limit("Fable"), limit("Monthly")]
        #expect(snapshot(limits).pillLimits.map(\.id) == ["5-Hour", "7-Day", "Fable", "Monthly"])
    }

    @Test func pillStopsAtTheFirstLimitOfAnotherGroup() {
        let limits = [
            limit("main-5h", group: "codex"), limit("main-7d", group: "codex"),
            limit("mini-5h", group: "codex-mini"), limit("late-5h", group: "codex"),
        ]
        #expect(snapshot(limits).pillLimits.map(\.id) == ["main-5h", "main-7d"])
    }

    @Test func noLimitsNoRings() {
        #expect(snapshot([]).pillLimits.isEmpty)
        #expect(PillRings.windows(from: []).isEmpty)
    }

    @Test func ringsShowTheLeadAndTheTightestOtherWindow() {
        let weekTight = [limit("5-Hour", used: 0.2), limit("7-Day", used: 0.78), limit("Fable", used: 0.3)]
        #expect(PillRings.windows(from: weekTight).map(\.id) == ["5-Hour", "7-Day"])
        let fableTight = [limit("5-Hour", used: 0.3), limit("7-Day", used: 0.4), limit("Fable", used: 0.85)]
        #expect(PillRings.windows(from: fableTight).map(\.id) == ["5-Hour", "Fable"])
    }

    @Test func ringsKeepTheEarlierWindowOnATie() {
        let tie = [limit("5-Hour", used: 0.9), limit("7-Day", used: 0.5), limit("Fable", used: 0.5)]
        #expect(PillRings.windows(from: tie).map(\.id) == ["5-Hour", "7-Day"])
    }

    @Test func ringsKeepAnUnreadSecondWindowInItsPlace() {
        let unread = [limit("5-Hour"), limit("7-Day", used: nil), limit("Fable", used: nil)]
        #expect(PillRings.windows(from: unread).map(\.id) == ["5-Hour", "7-Day"])
        let partly = [limit("5-Hour"), limit("7-Day", used: nil), limit("Fable", used: 0.1)]
        #expect(PillRings.windows(from: partly).map(\.id) == ["5-Hour", "Fable"])
    }

    @Test func aSingleWindowIsOneRing() {
        #expect(PillRings.windows(from: [limit("30-Day")]).map(\.id) == ["30-Day"])
    }

    @Test func ringsNestInsideTheEarWithoutTouching() {
        for count in 1...PillRings.maxRings {
            let geometry = PillRingGeometry(count: count)
            #expect(geometry.diameter <= IslandLayout.wing)
            let innermost = geometry.diameter(ofRing: count - 1)
            #expect(innermost / 2 - geometry.lineWidth > 1)
            if count > 1 {
                #expect(geometry.gap > 0)
                let step = geometry.diameter(ofRing: 0) - geometry.diameter(ofRing: 1)
                #expect(abs(step - 2 * (geometry.lineWidth + geometry.gap)) < 0.0001)
            }
        }
    }

    @Test func readingsNameEachWindow() {
        let limits = [limit("5-Hour", used: 0.34), limit("7-Day", used: nil), limit("Fable", used: 0.22)]
        #expect(Fmt.pillReadings(limits, mode: .remaining) == ["5-Hour: 66% left", "7-Day: —", "Fable: 78% left"])
        #expect(Fmt.pillReadings(limits, mode: .used) == ["5-Hour: 34%", "7-Day: —", "Fable: 22%"])
    }
}
