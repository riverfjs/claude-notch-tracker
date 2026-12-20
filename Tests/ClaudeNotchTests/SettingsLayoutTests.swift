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
            showsIcon: model.selectedProvider == .claude
        )
        #expect(host.fittingSize.height == expected)
    }

    @Test func dropHeightWrapsTheSettingsContent() {
        let content = SettingsLayout.contentHeight(providerCount: 5, showsTransparency: true, showsIcon: true)
        let drop = IslandLayout.settingsDropHeight(providerCount: 5, showsTransparency: true, showsIcon: true)
        #expect(drop == content + IslandLayout.dropTopPadding + IslandLayout.headerRowHeight
            + IslandLayout.sectionSpacing + IslandLayout.bottomPadding)
    }
}
