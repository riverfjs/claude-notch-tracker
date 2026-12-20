import SwiftUI

struct GlassIconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.primary.opacity(hovering && isEnabled ? 0.95 : 0.74))
            .glassControl(interactive: isEnabled)
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
    }
}

struct RefreshButton: View {
    let phase: RefreshPhase
    let providerName: String
    let lastUpdated: Date?
    let attention: String?
    let action: @MainActor () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.islandRendering) private var rendering

    var body: some View {
        Button(action: action) {
            ZStack {
                switch phase {
                case .idle:
                    idleArrow
                        .transition(.opacity.combined(with: .scale(scale: 0.6)))
                case .refreshing:
                    spinner
                        .transition(.opacity)
                case .updated:
                    Image(systemName: "checkmark")
                        .foregroundStyle(UsageTint.ok.color(isDark: colorScheme == .dark))
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                case .failed:
                    Image(systemName: "exclamationmark")
                        .foregroundStyle(UsageTint.warn.color(isDark: colorScheme == .dark))
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .font(.system(size: 10, weight: .bold))
            .frame(width: IslandLayout.headerButtonSize, height: IslandLayout.headerButtonSize)
            .contentShape(Circle())
        }
        .buttonStyle(GlassIconButtonStyle())
        .disabled(phase == .refreshing)
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: phase)
        .animation(.easeInOut(duration: 0.25), value: attention)
        .help(RefreshCopy.help(for: phase, providerName: providerName, lastUpdated: lastUpdated, attention: attention))
        .accessibilityLabel("Refresh \(providerName)")
        .accessibilityValue(RefreshCopy.badge(for: phase)?.text ?? attention ?? "")
    }

    @ViewBuilder private var spinner: some View {
        if rendering == .snapshot {
            SnapshotSpinner()
        } else {
            ProgressView()
                .controlSize(.mini)
                .scaleEffect(0.78)
        }
    }

    @ViewBuilder private var idleArrow: some View {
        if attention != nil {
            Image(systemName: "arrow.clockwise")
                .foregroundStyle(UsageTint.warn.color(isDark: colorScheme == .dark))
        } else {
            Image(systemName: "arrow.clockwise")
        }
    }
}

struct SnapshotSpinner: View {
    private let spokes = 8

    var body: some View {
        TimelineView(.animation) { timeline in
            let head = Int(timeline.date.timeIntervalSinceReferenceDate * 12) % spokes
            ZStack {
                ForEach(0..<spokes, id: \.self) { index in
                    Capsule()
                        .frame(width: 1.5, height: 3.2)
                        .offset(y: -3.4)
                        .rotationEffect(.degrees(Double(index) * 360 / Double(spokes)))
                        .opacity(1 - 0.8 * Double((head - index + spokes) % spokes) / Double(spokes))
                }
            }
            .frame(width: 10, height: 10)
        }
    }
}

struct SettingsButton: View {
    let isShowingSettings: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isShowingSettings ? "xmark" : "gearshape")
                .font(.system(size: isShowingSettings ? 9.5 : 10.5, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: IslandLayout.headerButtonSize, height: IslandLayout.headerButtonSize)
                .contentShape(Circle())
        }
        .buttonStyle(GlassIconButtonStyle())
        .help(isShowingSettings ? "Close settings" : "Settings")
        .accessibilityLabel(isShowingSettings ? "Close settings" : "Settings")
    }
}

struct RefreshBadge: View {
    let text: String
    let tint: UsageTint
    let detail: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(tint.color(isDark: colorScheme == .dark))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(tint.color(isDark: colorScheme == .dark).opacity(0.16)))
            .help(detail)
    }
}

enum RefreshCopy {
    struct Badge: Equatable {
        let text: String
        let tint: UsageTint
        let detail: String
    }

    static func badge(for phase: RefreshPhase) -> Badge? {
        switch phase {
        case .idle, .refreshing:
            nil
        case .updated(let at):
            Badge(text: "Updated", tint: .ok, detail: "Updated at \(at.formatted(date: .omitted, time: .standard))")
        case .failed(let failure):
            Badge(text: failure.caption, tint: .warn, detail: failure.detail)
        }
    }

    static func help(for phase: RefreshPhase, providerName: String, lastUpdated: Date?, attention: String?) -> String {
        switch phase {
        case .idle:
            if let attention { return "\(attention) · Click to try again (⌘R)" }
            let updated = lastUpdated.map { " · updated \(Fmt.ago($0)) ago" } ?? ""
            return "Refresh now (⌘R)" + updated
        case .refreshing:
            return "Updating \(providerName)…"
        case .updated(let at):
            return "Updated at \(at.formatted(date: .omitted, time: .standard))"
        case .failed(let failure):
            return failure.detail
        }
    }
}

struct RefreshPulse: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.phaseAnimator([1.0, 0.4]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.55)
            }
        } else {
            content
        }
    }
}

struct ReadingAge: View {
    let fetchedAt: Date
    let isStale: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            Text(Fmt.readingAge(fetchedAt, now: timeline.date))
                .font(.system(size: 9.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(isStale ? UsageTint.warn.color(isDark: colorScheme == .dark) : Color.primary.opacity(0.45))
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText())
                .animation(.easeInOut(duration: 0.25), value: Fmt.readingAge(fetchedAt, now: timeline.date))
        }
        .help("Last reading at \(fetchedAt.formatted(date: .omitted, time: .standard))")
        .accessibilityLabel("Last reading")
        .accessibilityValue(Fmt.readingAge(fetchedAt, now: Date()))
    }
}
