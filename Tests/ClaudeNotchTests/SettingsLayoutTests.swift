import AppKit
import SwiftUI
import Testing
@testable import ClaudeNotch

@MainActor
@Suite struct SettingsLayoutTests {
    @Test func renderedSettingsPageMatchesTheReservedHeight() {
        let model = AppModel()
        let host = NSHostingView(rootView: SettingsPage(model: model, cardRadius: 12).frame(width: 219))
        let expected = SettingsLayout.contentHeight(
            providerCount: UsageProviderID.allCases.count,
            showsTransparency: model.glassAppearance == .liquidGlass,
            provider: model.selectedProvider
        )
        #expect(host.fittingSize.height == expected)
    }

    @Test func dropHeightWrapsTheSettingsContent() {
        let content = SettingsLayout.contentHeight(providerCount: 5, showsTransparency: true, provider: .claude)
        let drop = IslandLayout.settingsDropHeight(providerCount: 5, showsTransparency: true, provider: .claude)
        #expect(drop == content + IslandLayout.dropTopPadding + IslandLayout.headerRowHeight
            + IslandLayout.sectionSpacing + IslandLayout.bottomPadding)
    }

    @Test func lookCardCountsTheRowsEachProviderShows() {
        #expect(SettingsLayout.lookRows(showsTransparency: true, provider: .claude) == 5)
        #expect(SettingsLayout.lookRows(showsTransparency: true, provider: .codex) == 4)
        #expect(SettingsLayout.lookRows(showsTransparency: false, provider: .opencodeGo) == 3)
        #expect(SettingsLayout.lookRows(showsTransparency: false, provider: .deepseek) == 2)
    }
}
