import AppKit
import SwiftUI
@testable import ClaudeNotch

struct ShowcaseScene: View {
    let model: AppModel
    let size: CGSize
    let showsMenuBar: Bool

    var body: some View {
        ZStack(alignment: .top) {
            ShowcaseBackdrop(model: model, size: size, showsMenuBar: showsMenuBar)
            ShowcaseForeground(model: model, height: size.height)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
    }
}

struct ShowcaseBackdrop: View {
    let model: AppModel
    let size: CGSize
    let showsMenuBar: Bool

    var body: some View {
        ZStack(alignment: .top) {
            ShowcaseWallpaper()
            if showsMenuBar {
                ShowcaseMenuBar(notchWidth: model.notchWidth, height: model.topInset)
            }
            UnevenRoundedRectangle(bottomLeadingRadius: 9, bottomTrailingRadius: 9, style: .continuous)
                .fill(Color.black)
                .frame(width: model.notchWidth, height: model.topInset)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
    }
}

struct ShowcaseForeground: View {
    static let sideRoom: CGFloat = 10

    let model: AppModel
    let height: CGFloat

    static func width(for model: AppModel) -> CGFloat {
        IslandLayout.islandWidth(notchWidth: model.notchWidth) + sideRoom * 2
    }

    var body: some View {
        IslandView(model: model, notchWidth: model.notchWidth, topInset: model.topInset)
            .environment(\.islandRendering, .snapshot)
            .frame(width: Self.width(for: model), height: height, alignment: .top)
    }
}

struct ShowcaseWallpaper: View {
    var body: some View {
        GeometryReader { geo in
            let reach = max(geo.size.width, geo.size.height)
            ZStack {
                LinearGradient(colors: [Color(red: 0.07, green: 0.06, blue: 0.14), Color(red: 0.16, green: 0.08, blue: 0.19)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Color(red: 0.85, green: 0.47, blue: 0.34).opacity(0.95), .clear],
                               center: UnitPoint(x: 0.5, y: 1.05), startRadius: 0, endRadius: reach * 0.62)
                RadialGradient(colors: [Color(red: 0.42, green: 0.29, blue: 0.84).opacity(0.75), .clear],
                               center: UnitPoint(x: 0.95, y: 0.35), startRadius: 0, endRadius: reach * 0.5)
                RadialGradient(colors: [Color(red: 0.12, green: 0.32, blue: 0.62).opacity(0.7), .clear],
                               center: UnitPoint(x: 0.02, y: 0.25), startRadius: 0, endRadius: reach * 0.45)
                RadialGradient(colors: [Color(red: 0.95, green: 0.72, blue: 0.45).opacity(0.45), .clear],
                               center: UnitPoint(x: 0.3, y: 0.7), startRadius: 0, endRadius: reach * 0.3)
            }
        }
    }
}

struct ShowcaseMenuBar: View {
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 18) {
                Image(systemName: "apple.logo").font(.system(size: 14, weight: .medium))
                Text("Finder").font(.system(size: 13, weight: .bold))
                ForEach(["File", "Edit", "View"], id: \.self) { title in
                    Text(title).font(.system(size: 13, weight: .regular))
                }
            }
            Spacer(minLength: notchWidth)
            HStack(spacing: 17) {
                Image(systemName: "battery.75percent").font(.system(size: 14, weight: .regular))
                Image(systemName: "wifi").font(.system(size: 13, weight: .semibold))
                Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold))
                Image(systemName: "switch.2").font(.system(size: 13, weight: .semibold))
                Text("Sun Dec 20  9:41").font(.system(size: 13, weight: .regular)).monospacedDigit()
            }
        }
        .foregroundStyle(Color.white)
        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
        .padding(.horizontal, 18)
        .frame(height: height)
    }
}

struct ShowcaseCursor: View {
    static let canvas = CGSize(width: 32, height: 36)
    static let tip = CGPoint(x: 8, y: 6)

    let pressed: Bool

    var body: some View {
        ShowcaseArrow()
            .fill(Color.black)
            .overlay(ShowcaseArrow().stroke(Color.white, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round)))
            .frame(width: 13, height: 21)
            .scaleEffect(pressed ? 0.82 : 1, anchor: .topLeading)
            .shadow(color: .black.opacity(0.4), radius: 2, y: 1)
            .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: .topLeading)
            .offset(x: Self.tip.x, y: Self.tip.y)
            .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: .topLeading)
    }
}

struct ShowcaseArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 13
        let sy = rect.height / 21
        let points: [CGPoint] = [
            CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 17.5), CGPoint(x: 4.2, y: 13.6),
            CGPoint(x: 7, y: 20.2), CGPoint(x: 9.6, y: 19.1), CGPoint(x: 6.9, y: 12.6), CGPoint(x: 12.6, y: 12.6),
        ]
        var path = Path()
        path.addLines(points.map { CGPoint(x: rect.minX + $0.x * sx, y: rect.minY + $0.y * sy) })
        path.closeSubpath()
        return path
    }
}

struct ShowcaseChip: View {
    static let size: CGFloat = 60

    let provider: UsageProviderID

    var body: some View {
        icon
            .frame(width: 28, height: 28)
            .frame(width: Self.size, height: Self.size)
            .background(UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous)
                .fill(Color.black))
            .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var icon: some View {
        switch provider {
        case .claude: AvatarView(style: .clawd, active: false)
        case .codex: CodexMarkFrame(animation: .spin, frame: 0, active: false)
        default: ProviderGlyph(provider: provider, size: 28).foregroundStyle(Color.white)
        }
    }
}

struct ShowcaseCodexPair: View {
    static let size = CGSize(width: 360, height: 190)

    let frame: Double

    var body: some View {
        HStack(spacing: 72) {
            mark(.spin, title: "Spin")
            mark(.hello, title: "Hello")
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.black))
        .environment(\.colorScheme, .dark)
    }

    private func mark(_ animation: CodexMarkAnimation, title: String) -> some View {
        VStack(spacing: 18) {
            CodexMarkFrame(animation: animation, frame: frame)
                .frame(width: 84, height: 84)
                .foregroundStyle(Color.white)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.6))
        }
    }
}
