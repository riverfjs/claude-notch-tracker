import CoreGraphics
import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct IslandLayoutTests {
    @Test func fixedWidthClearsExpandedMenuBarGapInBothStates() {
        let screenMidX: CGFloat = 864 // 1728pt display
        let notchWidth: CGFloat = 185
        let realGap: CGFloat = 258
        let halfFreeSpace = (realGap - notchWidth) / 2 // 36.5pt per side

        let width = IslandLayout.islandWidth(notchWidth: notchWidth)
        let content = IslandLayout.contentWidth(notchWidth: notchWidth)
        let overhangPerSide = (width - notchWidth) / 2
        let originX = round(screenMidX - width / 2)

        #expect(width == 241)
        #expect(content == 219)
        #expect(overhangPerSide == 28)
        #expect(overhangPerSide <= halfFreeSpace)
        #expect(halfFreeSpace - overhangPerSide >= 8)
        #expect(originX == 744)
        #expect(originX + width == 985)
    }

    @Test func innerCardRadiusRemainsConcentric() {
        let glassOuter = IslandLayout.outerBottomRadius(expanded: true, closedH: 32, isGlass: true)
        let classicOuter = IslandLayout.outerBottomRadius(expanded: true, closedH: 32, isGlass: false)

        #expect(glassOuter == 18)
        #expect(classicOuter == 16)
        #expect(IslandLayout.innerCardRadius(isGlass: true) == glassOuter - IslandLayout.interiorMargin)
        #expect(IslandLayout.innerCardRadius(isGlass: false) == classicOuter - IslandLayout.interiorMargin)
        #expect(IslandLayout.innerCardRadius(isGlass: true) == 12)
        #expect(IslandLayout.innerCardRadius(isGlass: false) == 10)
    }

    private func snapshot(_ provider: UsageProviderID, stats: [UsageStatMetric],
                          todayCost: Double? = nil, yesterday: Bool = false) -> ProviderUsageSnapshot {
        var s = ProviderUsageSnapshot.unavailable(provider)
        s.limits = [UsageLimitMetric(id: "l", label: "5h", usedFraction: 0.3, resetsAt: nil)]
        s.stats = stats
        s.todayCost = todayCost
        return s
    }

    @Test func topModelBeatsPlaceholderCreditsAndCodexKeepsCredits() {
        let claude = snapshot(.claude, stats: [
            UsageStatMetric(id: "credits", label: "credits", value: "none", subtitle: nil),
            UsageStatMetric(id: "top-model", label: "top model", value: "Opus 5.5", subtitle: nil),
        ], todayCost: 1.5)
        let claudePlan = IslandLayout.plan(for: claude)
        #expect(claudePlan.stripItems.map(\.id).prefix(2) == ["today", "top-model"])
        #expect(claudePlan.stripItems[1].value == "Opus 5.5")

        let codex = snapshot(.codex, stats: [
            UsageStatMetric(id: "tokens-yesterday", label: "yesterday", value: "1.2M", subtitle: nil),
            UsageStatMetric(id: "credits", label: "credits", value: "473.49", subtitle: nil),
        ])
        let codexPlan = IslandLayout.plan(for: codex)
        #expect(codexPlan.stripItems.map(\.id).prefix(2) == ["yesterday", "credits"])
        #expect(codexPlan.stripItems[1].value == "473.49")
    }

    @Test func onlyAnAccountNoticeAddsALine() {
        let base = snapshot(.codex, stats: [])
        var failing = base
        failing.problem = "Codex app-server timed out"
        failing.fetchedAt = Date(timeIntervalSince1970: 0)
        var noticed = base
        noticed.notice = "Spend limit reached"

        let baseHeight = IslandLayout.plan(for: base).dropHeight
        #expect(IslandLayout.plan(for: failing).dropHeight == baseHeight)
        #expect(IslandLayout.plan(for: failing).notice == nil)
        #expect(IslandLayout.plan(for: noticed).notice == "Spend limit reached")
        #expect(IslandLayout.plan(for: noticed).dropHeight
            == baseHeight + IslandLayout.noticeLineHeight + IslandLayout.sectionSpacing)
    }
}
