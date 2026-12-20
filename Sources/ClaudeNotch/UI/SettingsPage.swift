import AppKit
import SwiftUI

enum SettingsLayout {
    static let rowHeight: CGFloat = 22
    static let rowSpacing: CGFloat = 2
    static let titleHeight: CGFloat = 14
    static let cardVerticalPadding: CGFloat = 6
    static let cardHorizontalPadding: CGFloat = 9
    static let footerHeight: CGFloat = 12
    static let controlWidth: CGFloat = 124
    static let sliderWidth: CGFloat = 104
    static let behaviorRows = 6
    static let actionRows = 2

    static func cardHeight(rows: Int) -> CGFloat {
        cardVerticalPadding * 2 + titleHeight + CGFloat(rows) * (rowSpacing + rowHeight)
    }

    static func lookRows(showsTransparency: Bool, provider: UsageProviderID) -> Int {
        2 + (showsTransparency ? 1 : 0) + (provider.hasIconChoice ? 1 : 0) + (provider.hasUnitChoice ? 1 : 0)
    }

    static func contentHeight(providerCount: Int, showsTransparency: Bool, provider: UsageProviderID) -> CGFloat {
        let cards = [
            cardHeight(rows: providerCount),
            cardHeight(rows: lookRows(showsTransparency: showsTransparency, provider: provider)),
            cardHeight(rows: behaviorRows),
            cardHeight(rows: actionRows),
        ]
        return cards.reduce(0, +) + footerHeight + CGFloat(cards.count) * IslandLayout.sectionSpacing
    }
}

struct SettingsPage: View {
    let model: AppModel
    let cardRadius: CGFloat
    @State private var launchAtLogin = LoginItem.isEnabled

    private var showsTransparency: Bool { model.glassAppearance == .liquidGlass }

    var body: some View {
        VStack(spacing: IslandLayout.sectionSpacing) {
            card("Provider") {
                ForEach(UsageProviderID.allCases) { provider in
                    ProviderChoiceRow(
                        provider: provider,
                        isSelected: model.selectedProvider == provider,
                        isInstalled: ProviderAvailability.isAvailable(provider),
                        action: { model.selectProvider(provider) }
                    )
                }
            }
            card("Look") {
                row("Island") {
                    segmented(GlassAppearance.allCases, selection: model.glassAppearance, label: \.displayName) {
                        model.setGlassAppearance($0)
                    }
                }
                if showsTransparency {
                    row("Transparency") {
                        Slider(value: Binding(get: { model.glassTransparency }, set: { model.setGlassTransparency($0) }), in: 0...1)
                            .controlSize(.mini)
                            .frame(width: SettingsLayout.sliderWidth)
                    }
                }
                row("Meters show") {
                    segmented(UsageDisplayMode.allCases, selection: model.usageDisplayMode, label: \.shortName) {
                        model.setUsageDisplayMode($0)
                    }
                }
                if model.selectedProvider.hasUnitChoice {
                    row("Usage") {
                        segmented(UsageUnit.allCases, selection: model.usageUnit(for: model.selectedProvider), label: \.shortName) {
                            model.setUsageUnit($0, for: model.selectedProvider)
                        }
                    }
                }
                if model.selectedProvider == .claude {
                    row("Claude icon") {
                        segmented(AvatarStyle.allCases, selection: model.avatarStyle, label: \.shortName) {
                            model.setAvatar($0)
                        }
                    }
                } else if model.selectedProvider == .codex {
                    row("Codex icon") {
                        segmented(CodexIconStyle.allCases, selection: model.codexIconStyle, label: \.shortName) {
                            model.setCodexIconStyle($0)
                        }
                    }
                }
            }
            card("Behavior") {
                row("Rotate") {
                    segmented(AppModel.rotationChoices, selection: model.rotationInterval, label: Self.rotationLabel) {
                        model.setRotationInterval($0)
                    }
                }
                toggle("Animate icon", isOn: model.animateIcon) { _ in model.toggleAnimateIcon() }
                toggle("Cache countdown in pill", isOn: model.cacheCountdownInPill) { _ in model.toggleCacheCountdownInPill() }
                toggle("Hide in full screen", isOn: model.hideInFullscreen) { _ in model.toggleHideInFullscreen() }
                toggle("Launch at login", isOn: launchAtLogin) { _ in
                    LoginItem.toggle()
                    launchAtLogin = LoginItem.isEnabled
                }
                toggle("Pause tracking", isOn: model.isPaused) { _ in model.togglePause() }
            }
            card("More") {
                HStack(spacing: 6) {
                    actionButton(DeepSeekCredentials.isConfigured ? "DeepSeek key ✓" : "DeepSeek key…") {
                        DeepSeekKeyPrompt.run { model.deepSeekCredentialsChanged() }
                    }
                    actionButton("Check for updates") { Updater.shared.checkForUpdates() }
                }
                .frame(height: SettingsLayout.rowHeight)
                HStack(spacing: 6) {
                    actionButton("GitHub") { NSWorkspace.shared.open(AppInfo.repository) }
                    actionButton("Quit", role: .destructive) { NSApp.terminate(nil) }
                }
                .frame(height: SettingsLayout.rowHeight)
            }
            Text("Claude Notch \(AppInfo.version) · \(AppInfo.tagline)")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.38))
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: SettingsLayout.footerHeight)
        }
        .tint(model.selectedProvider.accent ?? Color.accentColor)
    }

    private static func rotationLabel(_ seconds: Int) -> String {
        switch seconds {
        case 0: "Off"
        case ..<60: "\(seconds)s"
        default: "\(seconds / 60)m"
        }
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: SettingsLayout.rowSpacing) {
            Text(title.uppercased())
                .font(.system(size: 8.5, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(Color.primary.opacity(0.42))
                .frame(height: SettingsLayout.titleHeight, alignment: .leading)
            content()
        }
        .padding(.vertical, SettingsLayout.cardVerticalPadding)
        .padding(.horizontal, SettingsLayout.cardHorizontalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: cardRadius, appearance: model.glassAppearance)
    }

    private func row<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.82))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            control()
        }
        .frame(height: SettingsLayout.rowHeight)
    }

    private func toggle(_ label: String, isOn: Bool, set: @escaping @MainActor (Bool) -> Void) -> some View {
        row(label) {
            Toggle("", isOn: Binding(get: { isOn }, set: set))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }

    private func segmented<Value: Hashable>(
        _ values: [Value],
        selection: Value,
        label: @escaping (Value) -> String,
        set: @escaping @MainActor (Value) -> Void
    ) -> some View {
        Picker("", selection: Binding(get: { selection }, set: set)) {
            ForEach(values, id: \.self) { value in
                Text(label(value)).tag(value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.mini)
        .frame(width: SettingsLayout.controlWidth)
    }

    private func actionButton(_ title: String, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) -> some View {
        Button(role: role, action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: SettingsLayout.rowHeight - 2)
                .contentShape(Capsule())
        }
        .buttonStyle(SettingsActionButtonStyle(destructive: role == .destructive))
    }
}

struct ProviderChoiceRow: View {
    let provider: UsageProviderID
    let isSelected: Bool
    let isInstalled: Bool
    let action: @MainActor () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ProviderGlyph(provider: provider, size: 13)
                    .opacity(isInstalled ? 1 : 0.45)
                Text(provider.displayName)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(Color.primary.opacity(isInstalled ? 0.9 : 0.45))
                if !isInstalled {
                    Text("not installed")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.primary.opacity(0.35))
                }
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.tint)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 5)
            .frame(height: SettingsLayout.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(isSelected ? 0.08 : hovering ? 0.05 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SettingsActionButtonStyle: ButtonStyle {
    let destructive: Bool
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(destructive
                ? UsageTint.critical.color(isDark: true).opacity(hovering ? 1 : 0.85)
                : Color.primary.opacity(hovering ? 0.95 : 0.75))
            .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.11 : 0.07)))
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
    }
}

extension UsageDisplayMode {
    var shortName: String {
        switch self {
        case .remaining: "Left"
        case .used: "Used"
        }
    }
}

extension AvatarStyle {
    var shortName: String {
        switch self {
        case .clawd: "Clawd"
        case .clawdWhite: "Mono"
        case .spark: "Spark"
        }
    }
}
