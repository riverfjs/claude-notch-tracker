import Testing
import Foundation
@testable import ClaudeNotch

@Suite struct FmtTests {
    /// Regression: under an hour these used to render a dead "0h" prefix, e.g. "0h 40m".
    @Test func shortDurationsDropTheZeroHour() {
        #expect(Fmt.until(Date().addingTimeInterval(2430)) == "40m")     // 40.5 min
        #expect(Fmt.hm(2430) == "40m")
        #expect(Fmt.dur(2430) == "40m")
    }

    @Test func longerDurationsKeepHoursAndDays() {
        #expect(Fmt.until(Date().addingTimeInterval(4230)) == "1h 10m")  // 1h 10.5m
        #expect(Fmt.until(Date().addingTimeInterval(5 * 86_400 + 3 * 3600 + 1800)) == "5d 3h")
        #expect(Fmt.hm(4200) == "1h 10m")
    }

    @Test(arguments: [
        ("claude-opus-4-8", "Opus 4.8"),
        ("claude-sonnet-5-5-20261001", "Sonnet 5.5"),
        ("claude-3-5-sonnet-20241022", "Sonnet 3.5"),
        ("claude-fable-5-1", "Fable 5.1"),
    ])
    func claudeModelIdsReadAsSpoken(id: String, name: String) {
        #expect(Fmt.claudeModel(id) == name)
    }

    @Test func pastDatesClampToZero() {
        #expect(Fmt.until(Date().addingTimeInterval(-500)) == "0m")
    }

    @Test func tokensFormatBillionsMillionsAndThousands() {
        #expect(Fmt.tokens(42_358_500_000) == "42.4B")
        #expect(Fmt.tokens(1_541_300_000) == "1.5B")
        #expect(Fmt.tokens(5_500_000) == "5.5M")
        #expect(Fmt.tokens(161_000) == "161K")
        #expect(Fmt.tokens(420) == "420")
    }

    @Test(arguments: [
        ("default_claude_max_20x", "Claude Ultra"),
        ("default_claude_max_5x", "Claude Max"),
        ("default_claude_ultra", "Claude Ultra"),
        ("default_claude_pro", "Claude Pro"),
    ])
    func legacyPlanTiersMapToCurrentNames(tier: String, expected: String) {
        #expect(Fmt.planLabel(tier) == expected)
    }

    @Test func claudePlanNamePrefersDisplayNameAndAvoidsDoublePrefix() {
        #expect(Fmt.claudePlanName(displayName: "Ultra", tier: "default_claude_max_20x") == "Claude Ultra")
        #expect(Fmt.claudePlanName(displayName: "Claude Ultra", tier: "default_claude_max_20x") == "Claude Ultra")
        #expect(Fmt.claudePlanName(displayName: "  ", tier: "default_claude_max_20x") == "Claude Ultra")
        #expect(Fmt.claudePlanName(displayName: nil, tier: "default_claude_max_5x") == "Claude Max")
        #expect(Fmt.claudePlanName(displayName: nil, tier: nil) == nil)
    }

    @Test func ringStateMatchesRoundedPercentThresholds() {
        #expect(ringState(for: 0.654) == .ok)       // displays 65%
        #expect(ringState(for: 0.656) == .warn)     // displays 66%
        #expect(ringState(for: 0.844) == .warn)     // displays 84%
        #expect(ringState(for: 0.846) == .critical) // displays 85%
    }

    @Test(arguments: [
        (0.677, "32% left", RingState.ok),
        (0.895, "11% left", .warn),
        (0.91, "9% left", .critical),
        (1.0, "0% left", .critical),
        (0.70, "30% left", .warn),
        (0.69, "31% left", .ok),
        (0.0, "100% left", .ok),
    ])
    func remainingModeLabelsAndStates(used: Double, label: String, state: RingState) {
        #expect(Fmt.meterPct(used: used, mode: .remaining) == label)
        #expect(ringState(forUsed: used, mode: .remaining) == state)
    }

    @Test func usedModeKeepsLegacyReadoutAndThresholds() {
        #expect(Fmt.meterPct(used: 0.89, mode: .used) == "89%")
        #expect(Fmt.meterPct(used: 1.0, mode: .used) == "100%")
        #expect(ringState(forUsed: 0.846, mode: .used) == .critical)
        #expect(ringState(forUsed: 0.654, mode: .used) == .ok)
        #expect(displayFraction(forUsed: 1.4, mode: .remaining) == 0)
        #expect(displayFraction(forUsed: 0.25, mode: .used) == 0.25)
        #expect(UsageDisplayMode(persisted: nil) == .remaining)
        #expect(UsageDisplayMode(persisted: "used") == .used)
    }

    @Test func readingAgeRoundsDownToTheMinuteHourOrDay() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let age = { (seconds: TimeInterval) in Fmt.readingAge(now.addingTimeInterval(-seconds), now: now) }
        #expect(age(0) == "now")
        #expect(age(59) == "now")
        #expect(age(60) == "1m ago")
        #expect(age(3599) == "59m ago")
        #expect(age(3600) == "1h ago")
        #expect(age(86_399) == "23h ago")
        #expect(age(2 * 86_400) == "2d ago")
        #expect(age(-30) == "now")
    }
}
