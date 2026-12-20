import SwiftUI
import Testing
@testable import ClaudeNotch

@Suite struct GlassAppearanceTests {
    @Test(arguments: [
        ("liquidGlass", GlassAppearance.liquidGlass),
        ("lightGlass", GlassAppearance.lightGlass),
        ("classicBlack", GlassAppearance.classicBlack),
        ("liquidClear", GlassAppearance.liquidGlass),
        ("liquidDark", GlassAppearance.liquidGlass),
    ])
    func persistedValuesMapToCurrentStyles(raw: String, expected: GlassAppearance) {
        #expect(GlassAppearance(persisted: raw) == expected)
    }

    @Test func missingValueDefaultsToTheGlassIsland() {
        #expect(GlassAppearance(persisted: nil) == .liquidGlass)
    }

    @Test func glassIslandAndBlackUseLightContent() {
        #expect(GlassAppearance.liquidGlass.forcedColorScheme == .dark)
        #expect(GlassAppearance.classicBlack.forcedColorScheme == .dark)
        #expect(GlassAppearance.lightGlass.forcedColorScheme == nil)
    }

    @available(macOS 26.0, *)
    @Test func collapsedIslandHasNoGlassAndExpandedPicksTheVariant() {
        for appearance in GlassAppearance.allCases {
            #expect(appearance.glass(expanded: false) == .identity)
        }
        #expect(GlassAppearance.liquidGlass.glass(expanded: true) == .clear)
        #expect(GlassAppearance.lightGlass.glass(expanded: true) == .regular)
        #expect(GlassAppearance.classicBlack.glass(expanded: true) == .identity)
    }

    @Test func transparencyMapsToTheTintFloor() {
        #expect(IslandTint.floorOpacity(transparency: 0) == 0.85)
        #expect(IslandTint.floorOpacity(transparency: 1) == 0.25)
        #expect(abs(IslandTint.floorOpacity(transparency: 0.5) - 0.55) < 1e-9)
        #expect(IslandTint.floorOpacity(transparency: 7) == 0.25)
    }

    @Test func tintIsSolidBlackAcrossTheNeckAndEndsAtTheFloor() {
        let stops = IslandTint.stops(neckFraction: 0.1, floor: 0.4)
        #expect(stops.first?.location == 0)
        #expect(stops[1].location == 0.1)
        #expect(stops.last?.location == 1)
        #expect(stops.map(\.location) == stops.map(\.location).sorted())
    }
}
