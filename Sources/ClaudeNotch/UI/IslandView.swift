import SwiftUI
import AppKit

/// Shared geometry & single-page vertical layout calculator used by both `IslandView` and
/// `IslandWindow` so the panel frame always matches the rendered pill down to the point.
enum IslandLayout {
    static let topRadius: CGFloat = 5
    static let interiorMargin: CGFloat = 6
    static let edgeInset: CGFloat = topRadius + interiorMargin   // 11pt
    static let wing: CGFloat = 23                                // 5pt flare + 23pt ear = 28pt/side
    static let iconSize: CGFloat = 16
    static let dropTopPadding: CGFloat = 5
    static let bottomPadding: CGFloat = 7
    static let sectionSpacing: CGFloat = 5

    static let headerRowHeight: CGFloat = 24
    static let headerButtonSize: CGFloat = 22
    static let limitRowHeight: CGFloat = 26
    static let limitRowSpacing: CGFloat = 6
    static let limitCardVerticalPadding: CGFloat = 14            // 7pt top + 7pt bottom
    static let statTileHeight: CGFloat = 44                      // only for 0-limit providers
    static let metricsStripHeight: CGFloat = 36
    static let chartHeight: CGFloat = 78
    static let sessionHeaderHeight: CGFloat = 16
    static let sessionRowHeight: CGFloat = 17
    static let sessionRowSpacing: CGFloat = 2.5
    static let noticeLineHeight: CGFloat = 14
    static let placeholderHeight: CGFloat = 92

    static func settingsDropHeight(providerCount: Int, showsTransparency: Bool, provider: UsageProviderID) -> CGFloat {
        dropTopPadding + headerRowHeight + sectionSpacing
            + SettingsLayout.contentHeight(providerCount: providerCount, showsTransparency: showsTransparency, provider: provider)
            + bottomPadding
    }

    static func islandWidth(notchWidth: CGFloat) -> CGFloat {
        ceil((topRadius + wing) * 2 + notchWidth)
    }

    static func contentWidth(notchWidth: CGFloat) -> CGFloat {
        islandWidth(notchWidth: notchWidth) - edgeInset * 2
    }

    static func closedHeight(topInset: CGFloat) -> CGFloat {
        max(topInset, 30)
    }

    static func outerBottomRadius(expanded: Bool, closedH: CGFloat, isGlass: Bool) -> CGFloat {
        expanded ? (isGlass ? 18 : 16) : max(10, closedH * 0.40)
    }

    /// Exact concentric inner corner radius: `outerBottomRadius - interiorMargin`.
    static func innerCardRadius(isGlass: Bool) -> CGFloat {
        outerBottomRadius(expanded: true, closedH: 32, isGlass: isGlass) - interiorMargin
    }

    /// Concise plan badge shown in the dropdown header; strips redundant provider name prefix.
    static func headerPlanLabel(for snapshot: ProviderUsageSnapshot) -> String? {
        guard let raw = snapshot.planName?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        let prefix = snapshot.provider.displayName + " "
        if raw.lowercased().hasPrefix(prefix.lowercased()) {
            let trimmed = String(raw.dropFirst(prefix.count))
            return trimmed.isEmpty ? raw : trimmed
        }
        return raw
    }

    struct StripItem: Identifiable {
        let id: String
        let label: String
        let value: String
        let tint: UsageTint?
        let expands: Bool
    }

    struct Plan {
        let isPlaceholder: Bool
        let headerPlan: String?
        let limitItems: [UsageLimitMetric]
        let limitsCardHeight: CGFloat
        let statGridItems: [UsageStatMetric]
        let statGridHeight: CGFloat
        let stripItems: [StripItem]
        let showChart: Bool
        let sessionRowCount: Int
        let sessionsCardHeight: CGFloat
        let notice: String?
        let dropHeight: CGFloat
    }

    static func plan(for snapshot: ProviderUsageSnapshot) -> Plan {
        let headerPlan = headerPlanLabel(for: snapshot)
        let hasAnything = !snapshot.limits.isEmpty
            || !snapshot.stats.isEmpty
            || !snapshot.dailySeries.isEmpty
            || !snapshot.sessions.isEmpty

        guard hasAnything else {
            return Plan(
                isPlaceholder: true,
                headerPlan: headerPlan,
                limitItems: [],
                limitsCardHeight: 0,
                statGridItems: [],
                statGridHeight: 0,
                stripItems: [],
                showChart: false,
                sessionRowCount: 0,
                sessionsCardHeight: 0,
                notice: nil,
                dropHeight: dropTopPadding + headerRowHeight + sectionSpacing + placeholderHeight + bottomPadding
            )
        }

        // 1. Limits in ONE unified full-width card (stacked horizontal rows).
        //    For 0-limit providers (e.g., DeepSeek), surface up to 4 stats in a 2-column grid.
        var usedStatIDs = Set<String>()
        if headerPlan != nil { usedStatIDs.insert("plan") }

        let limitItems: [UsageLimitMetric]
        let limitsCardHeight: CGFloat
        let statGridItems: [UsageStatMetric]
        let statGridHeight: CGFloat

        if !snapshot.limits.isEmpty {
            limitItems = Array(snapshot.limits.prefix(6))
            limitsCardHeight = limitCardVerticalPadding
                + CGFloat(limitItems.count) * limitRowHeight
                + CGFloat(max(0, limitItems.count - 1)) * limitRowSpacing
            statGridItems = []
            statGridHeight = 0
        } else {
            limitItems = []
            limitsCardHeight = 0
            statGridItems = Array(snapshot.stats.prefix(4))
            for stat in statGridItems { usedStatIDs.insert(stat.id) }
            let rows = (statGridItems.count + 1) / 2
            statGridHeight = rows > 0
                ? CGFloat(rows) * statTileHeight + CGFloat(rows - 1) * sectionSpacing
                : 0
        }

        // 2. Compact key metrics strip (up to 3 crisp, deduplicated items).
        var stripItems: [StripItem] = []
        var usedLabels = Set<String>()

        func appendStrip(id: String, label: String, value: String, tint: UsageTint? = nil, expands: Bool = false) {
            guard stripItems.count < 3 else { return }
            let key = label.lowercased()
            guard !value.isEmpty, usedLabels.insert(key).inserted else { return }
            stripItems.append(StripItem(id: id, label: label, value: value, tint: tint, expands: expands))
        }

        // Slot A: Today (or week / yesterday fallback)
        if let todayCost = snapshot.todayCost, !usedStatIDs.contains("cost-today") {
            appendStrip(id: "today", label: "today", value: Fmt.money(todayCost, currency: snapshot.currency))
            usedStatIDs.insert("cost-today")
            usedStatIDs.insert("tokens-today")
        } else if let todayTokens = snapshot.todayTokens, todayTokens > 0, !usedStatIDs.contains("tokens-today") {
            appendStrip(id: "today", label: "today", value: Fmt.tokens(todayTokens))
            usedStatIDs.insert("tokens-today")
        } else if let yesterday = snapshot.stats.first(where: { $0.id == "tokens-yesterday" }),
                  !usedStatIDs.contains(yesterday.id) {
            appendStrip(id: "yesterday", label: "yesterday", value: yesterday.value)
            usedStatIDs.insert(yesterday.id)
        } else if let weekTokens = snapshot.weekTokens, weekTokens > 0 {
            appendStrip(id: "week", label: "this week", value: Fmt.tokens(weekTokens))
        } else if let todayTokens = snapshot.todayTokens, !usedStatIDs.contains("tokens-today") {
            appendStrip(id: "today", label: "today", value: Fmt.tokens(todayTokens))
            usedStatIDs.insert("tokens-today")
        }

        // Slot B: Contextual highlight (active model / credits / top model / plan)
        for id in ["top-model", "model", "credits", "plan"] where stripItems.count < 2 {
            if let stat = snapshot.stats.first(where: { $0.id == id }), !usedStatIDs.contains(id) {
                let v = stat.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !v.isEmpty, v != "none", v != "—" else { continue }
                let compactLabel: String = {
                    switch id {
                    case "top-model": "top model"
                    default: stat.label.components(separatedBy: " · ").first ?? stat.label
                    }
                }()
                appendStrip(
                    id: id,
                    label: compactLabel,
                    value: stat.value,
                    tint: stat.tint,
                    expands: id == "model" || id == "top-model" || id == "plan"
                )
                usedStatIDs.insert(id)
            }
        }

        // Slot C: All-time (or peak day / thinking fallback)
        if let lifetimeCost = snapshot.lifetimeCost, !usedStatIDs.contains("all-time") {
            appendStrip(id: "all-time", label: "all-time",
                        value: Fmt.money(lifetimeCost, currency: snapshot.currency))
            usedStatIDs.insert("all-time")
            usedStatIDs.insert("tokens-lifetime")
        } else if let lifetimeTokens = snapshot.lifetimeTokens, !usedStatIDs.contains("tokens-lifetime") {
            appendStrip(id: "all-time", label: "all-time", value: Fmt.tokens(lifetimeTokens))
            usedStatIDs.insert("tokens-lifetime")
        } else if let peak = snapshot.stats.first(where: { $0.id == "peak-day" }),
                  !usedStatIDs.contains(peak.id) {
            appendStrip(id: "peak-day", label: "peak day", value: peak.value)
            usedStatIDs.insert(peak.id)
        } else if let thinking = snapshot.stats.first(where: { $0.id == "thinking" }),
                  !usedStatIDs.contains(thinking.id) {
            appendStrip(id: "thinking", label: "thinking", value: thinking.value)
            usedStatIDs.insert(thinking.id)
        }

        // Fill any remaining strip slots from unused stats (skipping redundant summary ids).
        let skipFallback: Set<String> = [
            "cost-today", "tokens-today", "tokens-lifetime", "all-time", "tokens-yesterday", "spent-today", "spent-week"
        ]
        for stat in snapshot.stats where stripItems.count < 3 {
            guard !usedStatIDs.contains(stat.id), !skipFallback.contains(stat.id) else { continue }
            let compactLabel = stat.label.components(separatedBy: " · ").first ?? stat.label
            appendStrip(id: stat.id, label: compactLabel, value: stat.value, tint: stat.tint)
            usedStatIDs.insert(stat.id)
        }

        let showChart = !snapshot.dailySeries.isEmpty
        let sessionRowCount = max(1, min(3, max(snapshot.sessions.count, snapshot.alternateSessions.count)))
        let sessionsCardHeight: CGFloat = 10 + sessionHeaderHeight + 3
            + CGFloat(sessionRowCount) * sessionRowHeight
            + CGFloat(max(0, sessionRowCount - 1)) * sessionRowSpacing


        var sectionHeights: [CGFloat] = [headerRowHeight]
        if limitsCardHeight > 0 { sectionHeights.append(limitsCardHeight) }
        if statGridHeight > 0 { sectionHeights.append(statGridHeight) }
        if !stripItems.isEmpty { sectionHeights.append(metricsStripHeight) }
        if showChart { sectionHeights.append(chartHeight) }
        sectionHeights.append(sessionsCardHeight)
        if snapshot.notice != nil { sectionHeights.append(noticeLineHeight) }

        let contentHeight = sectionHeights.reduce(0, +)
            + CGFloat(max(0, sectionHeights.count - 1)) * sectionSpacing
        let dropHeight = dropTopPadding + contentHeight + bottomPadding

        return Plan(
            isPlaceholder: false,
            headerPlan: headerPlan,
            limitItems: limitItems,
            limitsCardHeight: limitsCardHeight,
            statGridItems: statGridItems,
            statGridHeight: statGridHeight,
            stripItems: stripItems,
            showChart: showChart,
            sessionRowCount: sessionRowCount,
            sessionsCardHeight: sessionsCardHeight,
            notice: snapshot.notice,
            dropHeight: dropHeight
        )
    }
}

/// Top-anchors the pill inside the compact dynamic panel window.
struct IslandRootView: View {
    let model: AppModel

    var body: some View {
        IslandView(model: model, notchWidth: model.notchWidth, topInset: model.topInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The notch-fused island. Fixed `241pt` width in both collapsed & expanded states so adjacent
/// menu-bar icons (`LuLu`, `»`) never overlap or shift. Collapsed: provider icon + Apple-style
/// circular progress ring. Expanded: drops straight down into a cohesive `219pt`-content card.
struct IslandView: View {
    let model: AppModel
    let notchWidth: CGFloat
    let topInset: CGFloat

    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// 5-Hour tile: false = show burn-rate ETA when available, true = always show reset.
    @State private var prefReset = false
    /// The sessions block flips between primary and alternate lists (e.g., recent ↔ all-time).
    @State private var showAllTime = false

    private var appearance: GlassAppearance { model.glassAppearance }
    private var effectiveColorScheme: ColorScheme { appearance.forcedColorScheme ?? systemColorScheme }
    private var isDark: Bool { effectiveColorScheme == .dark }

    private var iconSize: CGFloat { IslandLayout.iconSize }
    private var edgeInset: CGFloat { IslandLayout.edgeInset }
    private var closedH: CGFloat { IslandLayout.closedHeight(topInset: topInset) }
    private var pillWidth: CGFloat { IslandLayout.islandWidth(notchWidth: notchWidth) }
    private var contentWidth: CGFloat { IslandLayout.contentWidth(notchWidth: notchWidth) }
    private var innerCardRadius: CGFloat { IslandLayout.innerCardRadius(isGlass: appearance.isGlass) }

    private var provider: ProviderUsageSnapshot { model.activeProviderSnapshot }
    private var layout: IslandLayout.Plan { IslandLayout.plan(for: provider) }
    private var dropHeight: CGFloat { model.expandedDropHeight }
    private var expanded: Bool { model.isExpanded }

    var body: some View {
        let shape = NotchShape(
            topRadius: IslandLayout.topRadius,
            bottomRadius: IslandLayout.outerBottomRadius(
                expanded: expanded,
                closedH: closedH,
                isGlass: appearance.isGlass
            ),
            flaresIntoMenuBar: !appearance.isGlass
        )
        VStack(spacing: 0) {
            notchRow.frame(width: pillWidth, height: closedH)
            dropDown
                .frame(width: pillWidth, height: dropHeight, alignment: .top)
                .opacity(expanded ? 1 : 0)
                .allowsHitTesting(expanded)
        }
        .frame(width: pillWidth,
               height: expanded ? closedH + dropHeight : closedH,
               alignment: .top)
        .animation(IslandMotion.resize, value: dropHeight)
        .clipShape(shape)
        .islandGlassSurface(
            shape: shape,
            appearance: appearance,
            expanded: expanded,
            neckHeight: closedH,
            transparency: model.glassTransparency
        )
        .contentShape(shape)
        .environment(\.colorScheme, effectiveColorScheme)
        .onChange(of: model.selectedProvider) { _, _ in
            showAllTime = false
        }
        .animation(expanded ? IslandMotion.expand : IslandMotion.collapse, value: expanded)
        .animation(.easeInOut(duration: 0.3), value: model.pillLimits)
        .animation(IslandMotion.content, value: model.selectedProvider)
        .animation(IslandMotion.content, value: model.dimsStaleData)
        .animation(.easeInOut(duration: 0.25), value: model.glassAppearance)
    }

    // MARK: closed row

    /// Menu-bar neck row: strictly `collapsedWidth` (`241pt`) in BOTH collapsed and expanded states
    /// so adjacent menu bar controls (`LuLu`, `»`) never overlap or shift.
    private var notchRow: some View {
        HStack(spacing: 0) {
            providerIconButton(width: IslandLayout.wing)
            Color.clear.frame(width: notchWidth, height: closedH)
            compactUsageRingButton
        }
        .environment(\.colorScheme, notchRowColorScheme)
        .shadow(color: Color.black.opacity(notchRowFloatsOnMenuBar ? 0.35 : 0), radius: 1.2, y: 0.5)
    }

    private var notchRowFloatsOnMenuBar: Bool { appearance.isGlass && !expanded && !reduceTransparency }

    private var notchRowColorScheme: ColorScheme {
        notchRowFloatsOnMenuBar ? .dark : effectiveColorScheme
    }

    private func providerIconButton(width: CGFloat) -> some View {
        providerIcon
            .id(model.selectedProvider)          // cross-fades on a provider switch
            .transition(.opacity)
            .frame(width: iconSize, height: iconSize)
            .modifier(WhaleSpoutTrigger(
                observedAt: model.selectedProvider == .deepseek ? provider.spendObservedAt : nil,
                active: model.animateIcon && !model.isPaused,
                iconSize: iconSize))
            .allowsHitTesting(false)
            .frame(width: width, height: closedH, alignment: .center)
            .padding(.leading, IslandLayout.topRadius)
            .background(Color.black.opacity(0.005))
            .contentShape(Rectangle())
            .help((model.iconClickSwitchesProvider
                   ? "Click to switch provider"
                   : "Click to change the icon")
                  + (model.selectedProvider == .deepseek ? " · spouts when your balance drops" : ""))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(model.iconClickSwitchesProvider ? "Switch provider" : "Change icon")
            .accessibilityValue(model.selectedProvider.displayName)
            .accessibilityHint(model.iconClickSwitchesProvider
                               ? "Cycles the providers installed on this Mac"
                               : "Cycles Clawd, mono and Spark")
            .accessibilityAddTraits(.isButton)
            .accessibilityInputLabels(["Switch provider", model.selectedProvider.displayName])
    }

    private var compactUsageRingButton: some View {
        let readings = Fmt.pillReadings(model.pillLimits, mode: model.usageDisplayMode)
        let tooltip: String = {
            if let pill = provider.pill {
                return "\(model.selectedProvider.displayName): \(pill.text)"
            }
            let now = Date()
            if model.cacheCountdownInPill,
               let cache = provider.sessions.first?.cache,
               cache.isExpiringSoon(at: now) {
                return cacheHelp(cache, at: now)
            }
            if readings.isEmpty { return "\(model.selectedProvider.displayName): —" }
            return ([model.selectedProvider.displayName] + readings).joined(separator: "\n")
        }()

        return ZStack {
            if let pill = provider.pill {
                Text(pill.shortText)
                    .font(.system(size: 11, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(pill.tint == .critical ? color(.critical) : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 1)
            } else {
                TimelineView(.periodic(from: .now, by: 15)) { timeline in
                    let showingCache = model.cacheCountdownInPill
                        && (provider.sessions.first?.cache?.isExpiringSoon(at: timeline.date) == true)
                    if showingCache {
                        Ring(
                            fraction: model.pillLimits.first?.usedFraction
                                .map { displayFraction(forUsed: $0, mode: model.usageDisplayMode) } ?? 0,
                            state: .warn,
                            lineWidth: 2.0,
                            centerSymbol: "timer"
                        )
                        .frame(width: 16, height: 16)
                    } else {
                        PillRings(limits: model.pillLimits, mode: model.usageDisplayMode)
                    }
                }
            }
        }
        .id(model.selectedProvider)
        .transition(.opacity)
        .allowsHitTesting(false)
        .frame(width: IslandLayout.wing, height: closedH, alignment: .center)
        .padding(.trailing, IslandLayout.topRadius)
        .opacity(model.dimsStaleData ? 0.5 : 1)
        .modifier(RefreshPulse(active: model.activeRefreshPhase == .refreshing))
        .background(Color.black.opacity(0.005))
        .contentShape(Rectangle())
        .help(tooltip)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.selectedProvider.displayName) usage")
        .accessibilityValue(provider.pill?.text ?? (readings.isEmpty ? "unknown" : readings.joined(separator: ", ")))
        .accessibilityHint(model.isExpanded ? "Collapses the usage card" : "Expands the usage card")
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private var providerIcon: some View {
        if model.selectedProvider == .claude {
            AvatarView(style: model.avatarStyle,
                       active: model.animateIcon && !model.isPaused && !model.isAtLimit,
                       urgency: model.iconUrgency)
        } else if model.selectedProvider == .codex {
            CodexMarkView(
                active: model.animateIcon && !model.isPaused && !model.isAtLimit,
                urgency: model.iconUrgency,
                style: model.codexIconStyle
            )
            .opacity(model.isPaused ? 0.45 : 0.92)
        } else if let icon = ProviderMarks.image(for: model.selectedProvider) {
            ProviderMarkView(
                image: icon,
                active: model.animateIcon && !model.isPaused && !model.isAtLimit,
                urgency: model.iconUrgency,
                isTemplate: model.selectedProvider.usesTemplateMark
            )
            .opacity(model.isPaused ? 0.45 : 0.92)
        } else if let symbol = NSImage(
            systemSymbolName: model.selectedProvider.systemImage,
            accessibilityDescription: model.selectedProvider.displayName
        ) {
            Image(nsImage: symbol)
                .resizable()
                .scaledToFit()
                .foregroundStyle(.primary.opacity(model.isPaused ? 0.45 : 0.9))
        } else {
            Text("C")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.primary.opacity(model.isPaused ? 0.45 : 0.9))
        }
    }

    private func headerRow(planLabel: String?, hasLimits: Bool) -> some View {
        let badge = RefreshCopy.badge(for: model.activeRefreshPhase)
        return HStack(alignment: .center, spacing: 6) {
            Text(model.isShowingSettings ? "Settings" : provider.provider.displayName)
                .font(.system(size: 13, weight: .semibold, design: .serif))
                .foregroundStyle(Color.primary.opacity(0.92))
                .lineLimit(1)
                .contentTransition(.opacity)
            if !model.isShowingSettings {
                ZStack(alignment: .leading) {
                    if let badge {
                        RefreshBadge(text: badge.text, tint: badge.tint, detail: badge.detail)
                            .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading)))
                    } else if let planLabel {
                        Text(planLabel)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.5))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.22), value: badge)
            }
            Spacer(minLength: 4)
            if !model.isShowingSettings {
                headerStatus(hasLimits: hasLimits)
                if let fetchedAt = provider.fetchedAt {
                    ReadingAge(fetchedAt: fetchedAt, isStale: model.dimsStaleData)
                        .transition(.opacity)
                }
            }
            GlassControlGroup(spacing: 6) {
                if !model.isShowingSettings {
                    RefreshButton(
                        phase: model.activeRefreshPhase,
                        providerName: provider.provider.displayName,
                        lastUpdated: provider.fetchedAt,
                        attention: model.activeAttention,
                        action: { model.refreshNow() }
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
                SettingsButton(isShowingSettings: model.isShowingSettings) {
                    model.toggleSettings()
                }
            }
        }
        .padding(.leading, 4)
        .frame(width: contentWidth, height: IslandLayout.headerRowHeight)
    }

    @ViewBuilder private func headerStatus(hasLimits: Bool) -> some View {
        if let pill = provider.pill, !hasLimits {
            HStack(spacing: 3.5) {
                Text(pill.text)
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(color(pill.tint))
                    .lineLimit(1)
                Circle().fill(color(pill.tint)).frame(width: 5.5, height: 5.5)
            }
        } else if model.cacheCountdownInPill, let cache = provider.sessions.first?.cache {
            TimelineView(.periodic(from: .now, by: 15)) { timeline in
                if cache.isExpiringSoon(at: timeline.date) {
                    HStack(spacing: 2.5) {
                        Image(systemName: "timer").font(.system(size: 8.5, weight: .semibold))
                        Text(Fmt.cacheLeft(cache.expiresAt.timeIntervalSince(timeline.date)))
                            .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .lineLimit(1).fixedSize()
                    }
                    .foregroundStyle(color(.warn))
                    .help(cacheHelp(cache, at: timeline.date))
                }
            }
        }
    }

    private var dropDown: some View {
        let plan = layout
        let snapshot = provider
        return VStack(spacing: IslandLayout.sectionSpacing) {
            headerRow(planLabel: plan.headerPlan, hasLimits: !plan.limitItems.isEmpty)
            ZStack(alignment: .top) {
                if model.isShowingSettings {
                    SettingsPage(model: model, cardRadius: innerCardRadius)
                        .frame(width: contentWidth)
                        .transition(IslandMotion.page)
                } else {
                    providerContent(plan: plan, snapshot: snapshot)
                        .id(model.selectedProvider)
                        .transition(IslandMotion.page)
                }
            }
            .frame(width: contentWidth, alignment: .top)
        }
        .padding(.horizontal, edgeInset)
        .padding(.top, IslandLayout.dropTopPadding)
        .padding(.bottom, IslandLayout.bottomPadding)
        .animation(IslandMotion.resize, value: model.isShowingSettings)
        .animation(IslandMotion.content, value: model.selectedProvider)
    }

    @ViewBuilder private func providerContent(plan: IslandLayout.Plan, snapshot: ProviderUsageSnapshot) -> some View {
        VStack(spacing: IslandLayout.sectionSpacing) {
            if plan.isPlaceholder {
                providerPlaceholder
                    .frame(width: contentWidth, height: IslandLayout.placeholderHeight)
            } else {
                if !plan.limitItems.isEmpty {
                    unifiedLimitsCard(plan.limitItems)
                        .frame(width: contentWidth, height: plan.limitsCardHeight, alignment: .top)
                        .opacity(model.dimsStaleData ? 0.55 : 1)
                }

                if !plan.statGridItems.isEmpty {
                    LazyVGrid(
                        columns: [
                            .init(.flexible(), spacing: IslandLayout.sectionSpacing),
                            .init(.flexible(), spacing: IslandLayout.sectionSpacing),
                        ],
                        spacing: IslandLayout.sectionSpacing
                    ) {
                        ForEach(plan.statGridItems) { stat in
                            compactStatTile(stat, height: IslandLayout.statTileHeight)
                        }
                    }
                    .frame(width: contentWidth, height: plan.statGridHeight, alignment: .top)
                    .opacity(model.dimsStaleData ? 0.55 : 1)
                }

                if !plan.stripItems.isEmpty {
                    metricsStrip(plan.stripItems)
                        .frame(width: contentWidth, height: IslandLayout.metricsStripHeight)
                        .opacity(model.dimsStaleData ? 0.72 : 1)
                }

                if plan.showChart {
                    ActivityCard(
                        series: snapshot.dailySeries,
                        source: snapshot.chartSource,
                        currency: snapshot.currency,
                        mode: model.activityChartMode,
                        width: contentWidth,
                        appearance: appearance,
                        cornerRadius: innerCardRadius,
                        toggle: { model.toggleActivityChart() }
                    )
                    .frame(width: contentWidth, height: IslandLayout.chartHeight)
                    .opacity(model.dimsStaleData ? 0.58 : 1)
                }

                sessionsBlock(rowCount: plan.sessionRowCount)
                    .frame(width: contentWidth, height: plan.sessionsCardHeight, alignment: .top)

                if let notice = plan.notice {
                    noticeLine(notice)
                }
            }
        }
    }

    private func noticeLine(_ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "info.circle")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(color(.warn))
            Text(text)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.primary.opacity(0.62))
                .lineLimit(1).truncationMode(.tail)
        }
        .padding(.leading, 4)
        .frame(width: contentWidth, height: IslandLayout.noticeLineHeight, alignment: .leading)
        .help(text)
    }

    // Section 1: unified full-width card containing stacked horizontal limit rows (199pt inner).
    private func unifiedLimitsCard(_ limits: [UsageLimitMetric]) -> some View {
        VStack(spacing: IslandLayout.limitRowSpacing) {
            ForEach(limits) { metric in
                providerLimitRow(metric)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, IslandLayout.limitCardVerticalPadding / 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .glassCard(cornerRadius: innerCardRadius, appearance: appearance)
    }

    @ViewBuilder private func providerLimitRow(_ metric: UsageLimitMetric) -> some View {
        let isClaudeSession = metric.id == "claude-session"
        limitRow(
            compactLimitLabel(metric.label),
            metric.usedFraction,
            resets: metric.resetsAt,
            eta: isClaudeSession && !prefReset ? model.etaToLimit : nil
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if isClaudeSession, model.etaToLimit != nil { prefReset.toggle() }
        }
    }

    private func limitRow(_ label: String, _ value: Double?, resets: Date?,
                          eta: TimeInterval? = nil) -> some View {
        let clamped = max(0, min(1, value ?? 0))
        let mode = model.usageDisplayMode
        let accent = barColor(forUsed: clamped)
        let fillFraction = displayFraction(forUsed: clamped, mode: mode)
        return VStack(alignment: .leading, spacing: 3.5) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(label)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.76))
                    .lineLimit(1).minimumScaleFactor(0.78).truncationMode(.tail)
                Spacer(minLength: 4)
                if let eta {
                    Text("~\(Fmt.dur(eta))")
                        .font(.system(size: 8.5, weight: .medium)).monospacedDigit()
                        .foregroundStyle(color(.warn))
                        .lineLimit(1).fixedSize()
                } else if let resets {
                    Text("in \(Fmt.until(resets))")
                        .font(.system(size: 8.5)).monospacedDigit()
                        .foregroundStyle(.primary.opacity(0.46))
                        .lineLimit(1).fixedSize()
                }
                Text(value.map { Fmt.meterPct(used: $0, mode: mode) } ?? "—")
                    .font(.system(size: mode == .remaining ? 10.5 : 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(value == nil ? .primary.opacity(0.45) : accent)
                    .lineLimit(1).fixedSize()
                    .frame(minWidth: mode == .remaining ? 44 : 30, alignment: .trailing)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(isDark ? 0.12 : 0.09))
                    if fillFraction > 0.001 {
                        Capsule()
                            .fill(accent)
                            .frame(width: max(3, geo.size.width * fillFraction))
                    }
                }
            }
            .frame(height: 3)
        }
        .frame(height: IslandLayout.limitRowHeight)
    }

    /// Nothing to render at all: a provider that isn't set up yet, or one whose first fetch
    /// hasn't landed. Centered and calm, because this is a setup state rather than a failure.
    private var providerPlaceholder: some View {
        VStack(spacing: 4) {
            Spacer(minLength: 0)
            Text(provider.provider.displayName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.85))
            Text(provider.notice ?? provider.problem ?? "Waiting for the first reading")
                .font(.system(size: 11))
                .foregroundStyle(.primary.opacity(0.55))
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 12)
        .glassCard(cornerRadius: innerCardRadius, appearance: appearance)
    }

    // Section 2: compact horizontal strip of 2–3 key summary metrics separated by hairline dividers.
    private func metricsStrip(_ items: [IslandLayout.StripItem]) -> some View {
        let hasExpandingItem = items.contains(where: \.expands)
        return HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(Color.primary.opacity(isDark ? 0.12 : 0.10))
                        .frame(width: 0.5, height: 20)
                }
                let cell = VStack(alignment: .leading, spacing: 1) {
                    Text(item.label)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.52))
                        .lineLimit(1)
                    Text(item.value)
                        .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(item.tint.map(color) ?? .primary)
                        .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.tail)
                }
                .padding(.horizontal, 7)

                if hasExpandingItem && !item.expands {
                    cell.fixedSize(horizontal: true, vertical: false)
                } else {
                    cell.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassCard(cornerRadius: innerCardRadius, appearance: appearance)
    }

    // Section 4: tap to flip between the provider's primary and alternate session lists when both exist.
    private func sessionsBlock(rowCount: Int) -> some View {
        let snapshot = provider
        let hasAlternate = snapshot.alternateSessionsTitle != nil
        let showingAlternate = showAllTime && hasAlternate
        let title = showingAlternate ? snapshot.alternateSessionsTitle! : snapshot.sessionsTitle
        let sessions = showingAlternate ? snapshot.alternateSessions : snapshot.sessions
        let visible = Array(sessions.prefix(rowCount))
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.55))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if hasAlternate {
                    HStack(spacing: 2.5) {
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 7, weight: .semibold))
                        Text(compactToggleTitle(showingAlternate ? snapshot.sessionsTitle : snapshot.alternateSessionsTitle!))
                            .font(.system(size: 8, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(.primary.opacity(0.68))
                    .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                    .glassPill(appearance: appearance)
                }
            }
            .frame(height: IslandLayout.sessionHeaderHeight)

            VStack(alignment: .leading, spacing: IslandLayout.sessionRowSpacing) {
                if visible.isEmpty {
                    sessionRow("No recent activity", cost: nil, tokens: nil, last: nil,
                               cache: nil, muted: true)
                } else {
                    ForEach(visible) { session in
                        sessionRow(session.name, cost: session.cost, tokens: session.tokens,
                                   last: session.last, cache: session.cache, muted: false)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .glassCard(cornerRadius: innerCardRadius, appearance: appearance)
        .contentShape(Rectangle())
        .onTapGesture { if hasAlternate { showAllTime.toggle() } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityHint(hasAlternate
            ? "Switches to \(showingAlternate ? snapshot.sessionsTitle : (snapshot.alternateSessionsTitle ?? ""))"
            : "")
        .accessibilityAddTraits(hasAlternate ? .isButton : [])
        .help(hasAlternate ? "Click to switch session views" : "Recent provider activity")
    }

    private func cacheHelp(_ cache: PromptCacheStatus, at now: Date) -> String {
        let cost = Fmt.usd(cache.rebuildCost)
        return cache.isExpired(at: now)
            ? "Prompt cache likely expired: the next turn costs about \(cost) more to rebuild it"
            : "Prompt cache expires in about \(Fmt.cacheLeft(cache.expiresAt.timeIntervalSince(now))). "
                + "After that, the next turn costs about \(cost) more"
    }

    /// Ticks on its own because a countdown changes while the snapshot, and so the row, does not.
    private func cacheCountdown(_ cache: PromptCacheStatus) -> some View {
        TimelineView(.periodic(from: .now, by: 15)) { timeline in
            let now = timeline.date
            let expired = cache.isExpired(at: now)
            Text(expired ? "cold" : Fmt.cacheLeft(cache.expiresAt.timeIntervalSince(now)))
                .font(.system(size: 9.5, weight: .medium)).monospacedDigit().lineLimit(1)
                .foregroundStyle(cache.isExpiringSoon(at: now)
                                 ? color(.warn) : Color.primary.opacity(expired ? 0.35 : 0.6))
                .help(cacheHelp(cache, at: now))
                .accessibilityLabel(cacheHelp(cache, at: now))
        }
        .fixedSize()
    }

    private func sessionRow(_ project: String, cost: Double?, tokens: Int?, last: Date?,
                            cache: PromptCacheStatus?, muted: Bool) -> some View {
        HStack(spacing: 5) {
            Text(project)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.primary.opacity(muted ? 0.48 : 0.88))
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if let cache { cacheCountdown(cache) }
            if let cost, let tokens {
                (Text(Fmt.money(cost, currency: provider.currency)).foregroundStyle(.primary)
                    + Text(" · \(Fmt.tokens(tokens))").foregroundStyle(.primary.opacity(0.48)))
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.75)
            } else if let tokens, let last {
                (Text(Fmt.tokens(tokens)).foregroundStyle(.primary)
                    + Text(" · \(Fmt.ago(last))").foregroundStyle(.primary.opacity(0.48)))
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.8)
            } else if let tokens {
                Text(Fmt.tokens(tokens))
                    .foregroundStyle(.primary)
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    .lineLimit(1)
            } else if let cost {
                Text(Fmt.money(cost, currency: provider.currency))
                    .foregroundStyle(.primary)
                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                    .lineLimit(1)
            } else if let last {
                Text(Fmt.ago(last))
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.52)).monospacedDigit()
                    .lineLimit(1)
            } else {
                Text("—")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.38))
            }
        }
        .frame(height: IslandLayout.sessionRowHeight)
    }

    private func compactLimitLabel(_ label: String) -> String {
        guard label.contains(" · ") else { return label }
        return label
            .replacingOccurrences(of: " · 5-Hour", with: " · 5h")
            .replacingOccurrences(of: " · Weekly", with: " · 7d")
            .replacingOccurrences(of: " · 7-Day", with: " · 7d")
    }

    private func compactToggleTitle(_ title: String) -> String {
        let lower = title.lowercased()
        if lower.hasPrefix("all-time") { return "top projects" }
        if lower.hasPrefix("recent") { return "recent" }
        if lower.hasPrefix("active") { return "active" }
        return title.components(separatedBy: " · ").last ?? title
    }

    // Fallback stat tile for 0-limit providers (e.g., DeepSeek) inside a 2-column grid.
    private func compactStatTile(_ metric: UsageStatMetric, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(metric.label.components(separatedBy: " · ").first ?? metric.label)
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.55))
                .lineLimit(1).minimumScaleFactor(0.8)
            Text(metric.value)
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                .foregroundStyle(metric.tint.map(color) ?? .primary)
                .lineLimit(1).minimumScaleFactor(0.72).truncationMode(.tail)
            if let sub = metric.subtitle {
                Text(sub)
                    .font(.system(size: 8)).monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.48))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .frame(height: height)
        .glassCard(cornerRadius: innerCardRadius, appearance: appearance)
    }

    private func barColor(forUsed used: Double) -> Color {
        switch ringState(forUsed: used, mode: model.usageDisplayMode) {
        case .ok: return color(.ok)
        case .warn: return color(.warn)
        case .critical: return color(.critical)
        }
    }

    private func color(_ tint: UsageTint) -> Color {
        tint.color(isDark: isDark)
    }
}
