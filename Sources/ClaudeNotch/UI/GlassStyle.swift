import SwiftUI

enum GlassAppearance: String, CaseIterable, Identifiable, Sendable {
    case liquidGlass
    case lightGlass
    case classicBlack

    var id: String { rawValue }

    init(persisted raw: String?) {
        switch raw {
        case "lightGlass": self = .lightGlass
        case "classicBlack": self = .classicBlack
        default: self = .liquidGlass
        }
    }

    var displayName: String {
        switch self {
        case .liquidGlass: "Glass"
        case .lightGlass: "Light"
        case .classicBlack: "Black"
        }
    }

    var isGlass: Bool { self != .classicBlack }

    var forcedColorScheme: ColorScheme? {
        switch self {
        case .lightGlass: nil
        case .liquidGlass, .classicBlack: .dark
        }
    }

    @available(macOS 26.0, *)
    func glass(expanded: Bool) -> Glass {
        guard expanded else { return .identity }
        switch self {
        case .liquidGlass: return .clear
        case .lightGlass: return .regular
        case .classicBlack: return .identity
        }
    }
}

enum IslandTint {
    static let defaultTransparency = 0.5
    static let floorRange: ClosedRange<Double> = 0.25...0.85

    static func floorOpacity(transparency: Double) -> Double {
        let t = min(1, max(0, transparency))
        return floorRange.upperBound - (floorRange.upperBound - floorRange.lowerBound) * t
    }

    static func stops(neckFraction: Double, floor: Double) -> [Gradient.Stop] {
        let neck = min(0.9, max(0, neckFraction))
        let shoulder = min(1, neck + 0.24)
        return [
            .init(color: Color.black, location: 0),
            .init(color: Color.black.opacity(0.97), location: neck),
            .init(color: Color.black.opacity(floor + (1 - floor) * 0.35), location: shoulder),
            .init(color: Color.black.opacity(floor), location: 1),
        ]
    }
}

enum IslandRendering: Sendable {
    case live
    case snapshot
}

extension EnvironmentValues {
    @Entry var islandRendering: IslandRendering = .live
}

struct IslandGlassSurfaceModifier: ViewModifier {
    let shape: NotchShape
    let appearance: GlassAppearance
    let expanded: Bool
    let neckHeight: CGFloat
    let transparency: Double
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.islandRendering) private var rendering

    @ViewBuilder
    func body(content: Content) -> some View {
        if appearance == .classicBlack {
            content.background(shape.fill(Color.black))
        } else if reduceTransparency {
            content.background(shape.fill(opaqueFill.opacity(expanded ? 1 : 0)))
        } else if rendering == .snapshot {
            content
                .background { islandTint.opacity(expanded ? 1 : 0) }
                .background { snapshotGlass.opacity(expanded ? 1 : 0) }
        } else if #available(macOS 26.0, *) {
            content
                .background { islandTint.opacity(expanded ? 1 : 0) }
                .glassEffect(appearance.glass(expanded: expanded), in: shape)
        } else {
            content
                .background { islandTint.opacity(expanded ? 1 : 0) }
                .background(shape.fill(.ultraThinMaterial).opacity(expanded ? 1 : 0))
        }
    }

    @ViewBuilder private var islandTint: some View {
        if appearance == .liquidGlass {
            GeometryReader { geo in
                let floor = IslandTint.floorOpacity(transparency: transparency)
                shape.fill(LinearGradient(
                    stops: IslandTint.stops(neckFraction: neckHeight / max(geo.size.height, 1), floor: floor),
                    startPoint: .top,
                    endPoint: .bottom
                ))
            }
            .allowsHitTesting(false)
        }
    }

    private var snapshotGlass: some View {
        ZStack {
            if appearance == .lightGlass {
                shape.fill(colorScheme == .dark ? Color(white: 0.16).opacity(0.74) : Color(white: 0.97).opacity(0.8))
            }
            shape.stroke(
                LinearGradient(
                    colors: [Color.white.opacity(0.55), Color.white.opacity(0.1), Color.white.opacity(0.32)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1.2
            )
        }
        .allowsHitTesting(false)
    }

    private var opaqueFill: Color {
        appearance == .liquidGlass || colorScheme == .dark ? Color(white: 0.08) : Color(white: 0.94)
    }
}

struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 14
    var appearance: GlassAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if colorScheme == .dark {
            content
                .background(shape.fill(Color(white: 0.12).opacity(reduceTransparency ? 1 : 0.58)))
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.16), Color.white.opacity(0.03)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
                )
                .clipShape(shape)
        } else {
            content
                .background(shape.fill(Color.primary.opacity(reduceTransparency ? 0.07 : 0.05)))
                .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
                .clipShape(shape)
        }
    }
}

struct GlassPillModifier: ViewModifier {
    var appearance: GlassAppearance
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        content
            .background(Capsule().fill(isDark ? Color.white.opacity(0.10) : Color.primary.opacity(0.07)))
            .overlay(
                Capsule().strokeBorder(
                    isDark ? Color.white.opacity(0.16) : Color.primary.opacity(0.10),
                    lineWidth: 0.5
                )
            )
            .clipShape(Capsule())
    }
}

struct GlassControlModifier: ViewModifier {
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.islandRendering) private var rendering

    @ViewBuilder
    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        if !reduceTransparency, rendering == .snapshot {
            content
                .background(Circle().fill(Color.white.opacity(isDark ? 0.09 : 0.4)))
                .overlay(Circle().strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(isDark ? 0.32 : 0.8), Color.white.opacity(isDark ? 0.06 : 0.3)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.6
                ))
        } else if !reduceTransparency, #available(macOS 26.0, *) {
            content.glassEffect(
                Glass.clear.tint(Color.white.opacity(isDark ? 0.05 : 0.22)).interactive(interactive),
                in: Circle()
            )
        } else {
            content.background(Circle().fill(isDark ? Color.white.opacity(0.10) : Color.primary.opacity(0.07)))
        }
    }
}

struct GlassControlGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    @Environment(\.islandRendering) private var rendering

    var body: some View {
        if rendering == .live, #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                HStack(spacing: spacing, content: content)
            }
        } else {
            HStack(spacing: spacing, content: content)
        }
    }
}

extension View {
    func islandGlassSurface(
        shape: NotchShape,
        appearance: GlassAppearance,
        expanded: Bool,
        neckHeight: CGFloat,
        transparency: Double
    ) -> some View {
        modifier(IslandGlassSurfaceModifier(
            shape: shape,
            appearance: appearance,
            expanded: expanded,
            neckHeight: neckHeight,
            transparency: transparency
        ))
    }

    func glassCard(cornerRadius: CGFloat = 14, appearance: GlassAppearance) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, appearance: appearance))
    }

    func glassPill(appearance: GlassAppearance) -> some View {
        modifier(GlassPillModifier(appearance: appearance))
    }

    func glassControl(interactive: Bool) -> some View {
        modifier(GlassControlModifier(interactive: interactive))
    }
}
