import AppKit
import SwiftUI
import Testing
@testable import ClaudeNotch

enum ReadmeShotsOutput {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["README_SHOTS_DIR"].map { URL(fileURLWithPath: $0) }
    }
}

@MainActor
@Suite(.serialized, .enabled(if: ReadmeShotsOutput.directory != nil))
struct ReadmeShots {
    private var output: URL { ReadmeShotsOutput.directory! }
    private let notchWidth: CGFloat = 185
    private let topInset: CGFloat = 32

    @Test func stills() async throws {
        let model = try stagedModel()
        model.isExpanded = true
        let cardSize = CGSize(width: 408, height: 440)
        let card = SceneRecorder(size: cardSize, scale: 2,
                                 content: ShowcaseScene(model: model, size: cardSize, showsMenuBar: false))
        for provider in UsageProviderID.allCases {
            model.stageShowcase(provider: provider)
            try await pause(0.9)
            try card.still(to: output.appendingPathComponent("shot-\(provider.rawValue.lowercased()).png"))
        }
        model.stageShowcase(provider: .claude)
        model.setActivityChartMode(.heatmap)
        try await pause(0.9)
        try card.still(to: output.appendingPathComponent("shot-heatmap.png"))
        model.setActivityChartMode(.week)
        card.close()

        model.stageShowcase(provider: .claude)
        model.isShowingSettings = true
        let settingsSize = CGSize(width: 408, height: 660)
        let settings = SceneRecorder(size: settingsSize, scale: 2,
                                     content: ShowcaseScene(model: model, size: settingsSize, showsMenuBar: false))
        try await pause(0.9)
        try settings.still(to: output.appendingPathComponent("shot-settings.png"))
        settings.close()
        ProviderAvailability.stageForShowcase(nil)
    }

    @Test func tour() async throws {
        let model = try stagedModel()
        let size = CGSize(width: 800, height: 640)
        let island = points(canvasWidth: size.width)
        let rest = CGPoint(x: 610, y: 430)
        try await warmUpSettings(model)
        try await record("tour", model: model, size: size, scale: 1, showsMenuBar: true, cursorAt: rest) { cursor in
            try await pause(0.5)
            try await move(cursor, to: island.ring, over: 0.9)
            try await click(cursor) { withAnimation(IslandMotion.expand) { model.isExpanded = true } }
            try await pause(1.6)
            try await move(cursor, to: island.refresh, over: 0.6)
            try await click(cursor) { model.stageShowcase(provider: .claude, refresh: .refreshing) }
            try await move(cursor, to: CGPoint(x: island.refresh.x + 26, y: island.refresh.y + 46), over: 0.3)
            try await pause(0.5)
            model.stageShowcase(provider: .claude, refresh: .updated(Date()))
            try await pause(1.4)
            model.stageShowcase(provider: .claude)
            try await move(cursor, to: island.settings, over: 0.5)
            try await click(cursor) { model.toggleSettings() }
            try await pause(2.2)
            try await click(cursor) { model.toggleSettings() }
            try await pause(1.2)
            try await move(cursor, to: island.ring, over: 0.6)
            try await click(cursor) { withAnimation(IslandMotion.collapse) { model.isExpanded = false } }
            try await pause(1.0)
            try await move(cursor, to: rest, over: 0.8)
            try await pause(0.4)
        }
        ProviderAvailability.stageForShowcase(nil)
    }

    @Test func providerCycle() async throws {
        let model = try stagedModel()
        model.isExpanded = true
        let size = CGSize(width: 520, height: 440)
        let island = points(canvasWidth: size.width)
        let order: [UsageProviderID] = [.codex, .antigravity, .deepseek, .opencodeGo, .claude]
        for provider in order {
            model.stageShowcase(provider: provider)
            try await pause(0.3)
        }
        try await record("providers", model: model, size: size, scale: 640 / size.width, showsMenuBar: false,
                         cursorAt: CGPoint(x: island.icon.x - 40, y: 150)) { cursor in
            try await pause(0.6)
            try await move(cursor, to: island.icon, over: 0.6)
            try await pause(0.5)
            for provider in order {
                try await click(cursor) { model.stageShowcase(provider: provider) }
                try await pause(1.6)
            }
        }
        ProviderAvailability.stageForShowcase(nil)
    }

    @Test func chips() throws {
        for provider in UsageProviderID.allCases {
            let renderer = ImageRenderer(content: ShowcaseChip(provider: provider))
            renderer.scale = 2
            guard let image = renderer.cgImage else { preconditionFailure("chip for \(provider) did not render") }
            try writePNG(FrameImage(image: image), to: output.appendingPathComponent("chip-\(provider.rawValue.lowercased()).png"))
        }
    }

    @Test func codexMark() throws {
        let dir = output.appendingPathComponent("codex-mark")
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let framesPerSecond = 25.0
        let count = Int(CodexMarkMotion.cycleFrames / CodexMarkMotion.framesPerSecond * framesPerSecond)
        var list = "ffconcat version 1.0\n"
        for index in 0..<count {
            let frame = Double(index) * CodexMarkMotion.framesPerSecond / framesPerSecond
            let renderer = ImageRenderer(content: ShowcaseCodexPair(frame: frame))
            renderer.scale = 2
            guard let image = renderer.cgImage else { preconditionFailure("codex frame \(index) did not render") }
            let name = String(format: "f%05d.png", index)
            try writePNG(FrameImage(image: image), to: dir.appendingPathComponent(name))
            list += "file '\(name)'\nduration \(1 / framesPerSecond)\n"
        }
        list += "file '" + String(format: "f%05d.png", count - 1) + "'\n"
        try list.write(to: dir.appendingPathComponent("frames.ffconcat"), atomically: true, encoding: .utf8)
    }

    @Test func transparency() async throws {
        let model = try stagedModel()
        model.isExpanded = true
        model.isShowingSettings = true
        let size = CGSize(width: 420, height: 660)
        let slider = transparencySlider(canvasWidth: size.width, providerCount: UsageProviderID.allCases.count)
        let start = model.glassTransparency
        try await record("transparency", model: model, size: size, scale: 630 / size.width, showsMenuBar: false,
                         cursorAt: CGPoint(x: slider.knob(start).x + 70, y: slider.knob(start).y + 150)) { cursor in
            try await pause(0.5)
            try await move(cursor, to: slider.knob(start), over: 0.7)
            cursor.pressed = true
            try await pause(0.15)
            try await drag(model, cursor, slider, from: start, to: 0, over: 1.2)
            try await pause(0.5)
            try await drag(model, cursor, slider, from: 0, to: 1, over: 2.0)
            try await pause(0.5)
            try await drag(model, cursor, slider, from: 1, to: start, over: 1.0)
            cursor.pressed = false
            try await pause(0.9)
        }
        ProviderAvailability.stageForShowcase(nil)
    }

    private struct SliderTrack {
        let left: CGFloat
        let right: CGFloat
        let y: CGFloat
        let knobRadius: CGFloat = 7

        func knob(_ value: Double) -> CGPoint {
            CGPoint(x: left + knobRadius + CGFloat(value) * (right - left - knobRadius * 2), y: y)
        }
    }

    private func transparencySlider(canvasWidth: CGFloat, providerCount: Int) -> SliderTrack {
        let contentLeft = (canvasWidth - IslandLayout.islandWidth(notchWidth: notchWidth)) / 2 + IslandLayout.edgeInset
        let right = contentLeft + IslandLayout.contentWidth(notchWidth: notchWidth) - SettingsLayout.cardHorizontalPadding
        let lookTop = IslandLayout.closedHeight(topInset: topInset) + IslandLayout.dropTopPadding
            + IslandLayout.headerRowHeight + IslandLayout.sectionSpacing
            + SettingsLayout.cardHeight(rows: providerCount) + IslandLayout.sectionSpacing
        let rowTop = lookTop + SettingsLayout.cardVerticalPadding + SettingsLayout.titleHeight
            + SettingsLayout.rowSpacing + SettingsLayout.rowHeight + SettingsLayout.rowSpacing
        return SliderTrack(left: right - SettingsLayout.sliderWidth, right: right, y: rowTop + SettingsLayout.rowHeight / 2)
    }

    private func drag(_ model: AppModel, _ cursor: CursorTrack, _ slider: SliderTrack,
                      from: Double, to: Double, over seconds: Double) async throws {
        let began = ProcessInfo.processInfo.systemUptime
        while true {
            let progress = min(1, (ProcessInfo.processInfo.systemUptime - began) / seconds)
            let value = from + (to - from) * CursorTrack.easeInOut(progress)
            model.setGlassTransparency(value)
            cursor.move(to: slider.knob(value), over: 0)
            if progress >= 1 { return }
            try await pause(0.016)
        }
    }

    private func record(_ name: String, model: AppModel, size: CGSize, scale: CGFloat, showsMenuBar: Bool,
                        cursorAt start: CGPoint, script: (CursorTrack) async throws -> Void) async throws {
        let backdrop = SceneRecorder(size: size, scale: scale,
                                     content: ShowcaseBackdrop(model: model, size: size, showsMenuBar: showsMenuBar))
        let normal = SceneRecorder(size: ShowcaseCursor.canvas, scale: scale, content: ShowcaseCursor(pressed: false))
        let pressed = SceneRecorder(size: ShowcaseCursor.canvas, scale: scale, content: ShowcaseCursor(pressed: true))
        try await pause(0.3)
        let foregroundWidth = ShowcaseForeground.width(for: model)
        let composition = Composition(
            backdrop: backdrop.capture(),
            foregroundOrigin: CGPoint(x: (size.width - foregroundWidth) / 2, y: 0),
            sprites: CursorSprites(normal: normal.capture(), pressed: pressed.capture(), tip: ShowcaseCursor.tip),
            scale: scale
        )
        backdrop.close()
        normal.close()
        pressed.close()

        let recorder = SceneRecorder(size: CGSize(width: foregroundWidth, height: size.height), scale: scale,
                                     content: ShowcaseForeground(model: model, height: size.height))
        try await pause(0.7)
        let cursor = CursorTrack(at: start)
        try recorder.startRecording(into: output.appendingPathComponent(name), composition: composition, cursor: cursor)
        try await script(cursor)
        try recorder.stopRecording()
        recorder.close()
    }

    private func warmUpSettings(_ model: AppModel) async throws {
        let warm = SceneRecorder(size: CGSize(width: 300, height: 660), scale: 1,
                                 content: ShowcaseForeground(model: model, height: 660))
        model.isExpanded = true
        try await pause(0.4)
        model.isShowingSettings = true
        try await pause(0.6)
        _ = warm.capture()
        model.isShowingSettings = false
        model.isExpanded = false
        try await pause(0.6)
        warm.close()
    }

    private struct IslandPoints {
        let icon: CGPoint
        let ring: CGPoint
        let refresh: CGPoint
        let settings: CGPoint
    }

    private func points(canvasWidth: CGFloat) -> IslandPoints {
        let width = IslandLayout.islandWidth(notchWidth: notchWidth)
        let left = (canvasWidth - width) / 2
        let closedH = IslandLayout.closedHeight(topInset: topInset)
        let neck = closedH / 2
        let header = closedH + IslandLayout.dropTopPadding + IslandLayout.headerRowHeight / 2
        let settingsX = left + width - IslandLayout.edgeInset - IslandLayout.headerButtonSize / 2
        return IslandPoints(
            icon: CGPoint(x: left + IslandLayout.topRadius + IslandLayout.wing / 2, y: neck),
            ring: CGPoint(x: left + width - IslandLayout.topRadius - IslandLayout.wing / 2, y: neck),
            refresh: CGPoint(x: settingsX - IslandLayout.headerButtonSize - 6, y: header),
            settings: CGPoint(x: settingsX, y: header)
        )
    }

    private func stagedModel() throws -> AppModel {
        ProviderAvailability.stageForShowcase(Set(UsageProviderID.allCases))
        let model = AppModel()
        model.notchWidth = notchWidth
        model.topInset = topInset
        model.setGlassAppearance(.liquidGlass)
        model.setGlassTransparency(IslandTint.defaultTransparency)
        model.setUsageDisplayMode(.remaining)
        model.setAvatar(.clawd)
        model.setCodexIconStyle(.spin)
        model.setActivityChartMode(.week)
        model.stageShowcase(try ShowcaseData.snapshots(now: Date()))
        model.stageShowcase(provider: .claude)
        return model
    }

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
    }

    private func move(_ cursor: CursorTrack, to point: CGPoint, over seconds: Double) async throws {
        cursor.move(to: point, over: seconds)
        try await pause(seconds + 0.1)
    }

    private func click(_ cursor: CursorTrack, _ action: () -> Void) async throws {
        cursor.pressed = true
        try await pause(0.12)
        cursor.pressed = false
        action()
    }
}
