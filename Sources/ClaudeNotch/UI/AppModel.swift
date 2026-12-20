import Foundation
import SwiftUI

@MainActor @Observable
final class AppModel {
    private(set) var snapshot: UsageSnapshot = .empty
    private(set) var codexSnapshot: ProviderUsageSnapshot = .unavailable(.codex)
    private(set) var antigravitySnapshot: ProviderUsageSnapshot = .unavailable(.antigravity)
    private(set) var deepseekSnapshot: ProviderUsageSnapshot = .unavailable(.deepseek)
    private(set) var opencodeGoSnapshot: ProviderUsageSnapshot = .unavailable(.opencodeGo)
    /// The stored choice, or Claude. Note this is the *saved* preference: `start()` may show a
    /// different provider when the saved one isn't installed, without overwriting this, so the
    /// choice comes back if the tool is reinstalled.
    private(set) var selectedProvider: UsageProviderID = {
        UsageProviderID(
            rawValue: UserDefaults.standard.string(forKey: "selectedProvider") ?? ""
        ) ?? .claude
    }()
    /// Active visual style for the notch island surface.
    private(set) var glassAppearance = GlassAppearance(
        persisted: UserDefaults.standard.string(forKey: "glassAppearance")
    )
    /// Whether meters show remaining (`% left`, default) or used percent.
    private(set) var usageDisplayMode = UsageDisplayMode(
        persisted: UserDefaults.standard.string(forKey: "usageDisplayMode")
    )
    private(set) var refreshStatus: RefreshStatus?
    private(set) var glassTransparency: Double =
        (UserDefaults.standard.object(forKey: "glassTransparency") as? Double) ?? IslandTint.defaultTransparency
    var isShowingSettings = false
    private(set) var claudeFetchError: ClaudeFetchError?
    private(set) var statusFeedProblem: String?
    private var statusFeed: ClaudeStatusFeed?
    private var apiLimits: ClaudeLimits?
    private var lastClaudeAPIAttempt: Date?
    static let claudeAPIIntervalWithFeed: TimeInterval = 600
    static let feedCountsAsRefresh: TimeInterval = 90
    private var refreshTask: Task<Void, Never>?
    static let minimumRefreshSpin: Duration = .milliseconds(650)
    static let refreshResultHold: Duration = .milliseconds(2400)
    /// Projects worked in today with their spend (from the logs), most-recently-active first.
    var sessionsToday: [ProjectUsage] { snapshot.projectsToday }
    var isExpanded = false {
        // Rotation holds still while the card is open, and the provider on screen gets a full
        // interval once it closes rather than switching the instant it does.
        didSet {
            guard oldValue, !isExpanded else { return }
            restartRotation()
        }
    }
    /// Seconds between automatic provider switches; 0 = off. Persisted; default off.
    private(set) var rotationInterval: Int = UserDefaults.standard.integer(forKey: "rotationInterval")
    static let rotationChoices = [0, 10, 30, 60]
    var isPaused = false
    var claudeRunning = false
    var avatarStyle: AvatarStyle = AvatarStyle.selected
    /// Whether the icon (Clawd / Spark) animates. Persisted; default on.
    var animateIcon: Bool = (UserDefaults.standard.object(forKey: "animateIcon") as? Bool) ?? true
    /// Hide the island while a fullscreen app is frontmost (menu bar hidden). Persisted; default off.
    var hideInFullscreen: Bool = UserDefaults.standard.bool(forKey: "hideInFullscreen")
    /// The closed pill swaps its % for the prompt-cache countdown in the last minutes before it
    /// lapses. Persisted; default on. The sessions list shows the countdown either way.
    var cacheCountdownInPill: Bool =
        (UserDefaults.standard.object(forKey: "cacheCountdownInPill") as? Bool) ?? true
    /// Notch geometry of the screen the island lives on (updated on display changes).
    var notchWidth: CGFloat = 190
    var topInset: CGFloat = 32

    /// Live account limits from claude.ai (authoritative, matches Claude Desktop).
    private(set) var limits: ClaudeLimits?
    /// Context window remaining, 0…1, from the terminal statusline feed (nil if unknown).
    private(set) var contextRemaining: Double?
    /// Friendly plan name, e.g. "Claude Ultra" (from ~/.claude.json).
    private(set) var planName: String?
    private var statuslineUsage: Double?
    private var weeklyResetFromConfig: Date?
    private var claudeConfigModifiedAt: Date?
    private var claudeDays: ClaudeDayLedger?
    private var claudeDaysProblem: String?
    /// Recent (time, session %) samples for the burn-rate ETA.
    private var pctHistory: [(t: Date, pct: Double)] = []

    /// Lifetime tokens + cost across every log (scanned off-main, refreshed periodically).
    private(set) var lifetime: LifetimeScanner.Totals = .init()
    /// Local per-day activity for the week chart (scanner data, today overridden live).
    /// Recomputed on each refresh() tick rather than per render.
    private(set) var claudeDailySeries: [DailyUsagePoint] = []

    private let store = UsageStore()
    private let loader = LogLoader()
    private let claudeAPI = ClaudeAPIService()
    private let codexProvider = CodexUsageProvider()
    private let antigravityProvider = AntigravityUsageProvider()
    private let opencodeGoProvider = OpencodeGoUsageProvider()
    private let deepseekProvider = DeepSeekUsageProvider()
    private let lifetimeScanner = LifetimeScanner()
    private var watcher: LogWatcher?
    private var ticker: Timer?
    private var limitsTimer: Timer?
    private var providerTimer: Timer?
    private var lifetimeTimer: Timer?
    private var rotationTimer: Timer?
    private var snapshotSaveTask: Task<Void, Never>?
    /// mtime of each log file the last time we parsed it, so the periodic sweep re-reads only
    /// files that actually grew and skips the rest.
    private var parsedMTimes: [URL: Date] = [:]
    /// Byte offset consumed so far per file, so we tail-parse only newly-appended bytes.
    private var parsedOffsets: [URL: UInt64] = [:]
    /// Conversation titles (sessionId → sidebar name), accumulated as logs are parsed.
    private var titlesBySession: [String: String] = [:]
    private var lastReingest = Date.distantPast

    // MARK: display values (prefer live limits, then terminal feed, then estimate)

    private var claudeSessionUsage: Double? {
        // Live limits are authoritative even about absence: when claude.ai reports no 5-hour
        // limit, a terminal feed or a local block estimate would be a number for a limit that
        // isn't being enforced.
        if let l = limits { return l.sessionPct }
        return statuslineUsage ?? snapshot.blockUsageEstimate
    }
    /// False only when live limits arrived without a 5-hour limit (claude.ai suspended it); the
    /// card is then hidden so 7-Day leads, and it comes back by itself once the API reports it.
    private var claudeHasSessionLimit: Bool { limits == nil || limits?.sessionPct != nil }
    var pillLimits: [UsageLimitMetric] { activeProviderSnapshot.pillLimits }
    var weeklyUsage: Double? { limits?.weeklyPct }
    var fableUsage: Double? { limits?.fablePct }          // Fable's own weekly limit (if provided)
    var fableResetsAt: Date? { limits?.fableResetsAt }
    var sessionResetsAt: Date? { limits?.sessionResetsAt }
    var weeklyResetsAt: Date? { limits?.weeklyResetsAt ?? weeklyResetFromConfig }
    var lastFetch: Date? { limits?.fetchedAt }
    private var claudeUsageSource: String {
        if let l = limits { return l.source ?? "claude.ai" }
        if statuslineUsage != nil { return "terminal" }
        return "estimate"
    }
    /// True when live limits exist but haven't refreshed recently (fetches failing) — the UI
    /// dims the numbers so a frozen value is never shown as if it were current.
    var isStale: Bool {
        activeProviderSnapshot.isStale(after: staleAfter)
    }

    var dimsStaleData: Bool { isStale && activeRefreshPhase != .refreshing }

    var activeAttention: String? {
        let snapshot = activeProviderSnapshot
        if let problem = snapshot.problem { return problem }
        guard snapshot.isStale(after: staleAfter), let fetchedAt = snapshot.fetchedAt else { return nil }
        return "Last reading \(Fmt.ago(fetchedAt)) ago"
    }
    private let staleAfter: TimeInterval = 150   // ~2–3 missed 60s fetches

    /// Estimated time until the 5-hour limit at the current pace (nil if usage isn't trending
    /// up, or if the block resets first). Uses the slope of session % — no token cap needed.
    var etaToLimit: TimeInterval? {
        guard selectedProvider == .claude else { return nil }
        guard let cur = limits?.sessionPct, cur < 0.999, pctHistory.count >= 2 else { return nil }
        let recent = Array(pctHistory.suffix(8))
        guard let first = recent.first, let last = recent.last else { return nil }
        let dt = last.t.timeIntervalSince(first.t)
        let dpct = last.pct - first.pct
        guard dt > 60, dpct > 0.005 else { return nil }
        let eta = (1.0 - cur) / (dpct / dt)
        if let reset = limits?.sessionResetsAt, eta >= reset.timeIntervalSinceNow { return nil }
        return (eta > 0 && eta < 6 * 3600) ? eta : nil
    }

    /// How urgent the icon should look (0…1) — drives Clawd's walk speed.
    ///
    /// Claude deliberately uses only the 5-hour and 7-day limits, as before multi-provider: the
    /// Fable weekly limit is a per-model cap, and a maxed Fable would otherwise freeze Clawd at
    /// "out of budget" while the account still has plenty of session/weekly headroom.
    var iconUrgency: Double {
        switch selectedProvider {
        case .claude: max(claudeSessionUsage ?? 0, weeklyUsage ?? 0)
        case .codex: codexSnapshot.maximumUsage
        case .antigravity: antigravitySnapshot.maximumUsage
        // No limit to run into: peak hours, which bill double, are what quicken the icon.
        case .deepseek: deepseekSnapshot.pill?.tint == .warn ? 0.6 : 0
        case .opencodeGo: opencodeGoSnapshot.maximumUsage
        }
    }

    /// A limit (5-hour or 7-day) is used up — there's nothing left to spend, so Clawd stops
    /// walking and stands still rather than sprinting at max speed.
    var isAtLimit: Bool {
        selectedProvider == .deepseek ? deepseekSnapshot.pill?.tint == .critical : iconUrgency >= 0.999
    }

    /// Projected end-of-day cost if today keeps up its average spend rate so far. nil before any
    /// spend, or too early in the day for the extrapolation to mean anything.
    var projectedCostToday: Double? {
        let cost = snapshot.costToday
        guard cost > 0 else { return nil }
        let dayFraction = Date().timeIntervalSince(Calendar.current.startOfDay(for: Date())) / 86_400
        guard dayFraction > 0.1 else { return nil }   // before ~2:24am it's just noise
        return cost / dayFraction
    }

    /// Credits tile: the purchased usage-credit balance when known (what claude.ai settings calls
    /// "Current balance"), else the monthly spend, else "none".
    private var creditsValue: String {
        if let minor = limits?.creditsBalanceMinor, let currency = limits?.creditsCurrency {
            return Fmt.money(minor: minor, currency: currency)
        }
        if let spend = monthlySpendLabel { return spend }
        return limits?.creditsPct.map { Fmt.pct($0) + " used" } ?? "none"
    }
    /// Subline under the balance: this month's extra-usage spend in absolute money against the
    /// monthly cap. A bare percent read as "percent of my credits" — but it tracks the CAP, so an
    /// emptied balance could sit at "90% used" and look like headroom that isn't there.
    private var creditsSubtitle: String? {
        guard limits?.creditsBalanceMinor != nil else { return nil }
        return monthlySpendLabel.map { $0 + "/mo" }
            ?? limits?.creditsPct.map { Fmt.pct($0) + " of cap" }
    }
    /// "€45.21 of €50.00" from the spend block, when the API provides the amounts.
    private var monthlySpendLabel: String? {
        guard let used = limits?.spendUsedMinor, let cap = limits?.spendCapMinor, cap > 0,
              let currency = limits?.spendCurrency else { return nil }
        return "\(Fmt.money(minor: used, currency: currency)) of \(Fmt.money(minor: cap, currency: currency))"
    }

    private(set) var showcaseSnapshots: [UsageProviderID: ProviderUsageSnapshot] = [:]

    func stageShowcase(_ snapshots: [UsageProviderID: ProviderUsageSnapshot]) {
        showcaseSnapshots = snapshots
    }

    func stageShowcase(provider: UsageProviderID, refresh: RefreshPhase = .idle) {
        precondition(showcaseSnapshots[provider] != nil, "no showcase snapshot for \(provider)")
        selectedProvider = provider
        refreshStatus = refresh == .idle ? nil : RefreshStatus(provider: provider, phase: refresh)
    }

    var activeProviderSnapshot: ProviderUsageSnapshot {
        let snapshot = selectedProviderSnapshot
        return selectedProvider.hasUnitChoice ? snapshot.counting(usageUnit(for: selectedProvider)) : snapshot
    }

    private var selectedProviderSnapshot: ProviderUsageSnapshot {
        if let showcase = showcaseSnapshots[selectedProvider] { return showcase }
        var snapshot: ProviderUsageSnapshot
        switch selectedProvider {
        case .claude: snapshot = claudeProviderSnapshot
        case .codex: snapshot = codexSnapshot
        case .antigravity: snapshot = antigravitySnapshot
        case .deepseek: snapshot = deepseekSnapshot
        case .opencodeGo: snapshot = opencodeGoSnapshot
        }
        // Picking a provider that isn't installed is a setup state, not a failure: say what to do
        // instead of showing the raw "executable not found" in warning amber.
        if !ProviderAvailability.isAvailable(selectedProvider), snapshot.limits.isEmpty {
            snapshot.notice = selectedProvider.setupHint
            snapshot.problem = nil
        }
        return snapshot
    }

    private var claudeProviderSnapshot: ProviderUsageSnapshot {
        var usageLimits: [UsageLimitMetric] = []
        if claudeHasSessionLimit {
            usageLimits.append(UsageLimitMetric(id: "claude-session", label: "5-Hour",
                                                usedFraction: claudeSessionUsage, resetsAt: sessionResetsAt))
        }
        usageLimits.append(UsageLimitMetric(id: "claude-weekly", label: "7-Day",
                                            usedFraction: weeklyUsage, resetsAt: weeklyResetsAt))
        if fableUsage != nil {
            usageLimits.append(UsageLimitMetric(id: "claude-fable", label: "Fable",
                                                usedFraction: fableUsage, resetsAt: fableResetsAt))
        }

        var stats = [
            UsageStatMetric(id: "cost-today", label: "cost today · local",
                            value: snapshot.isEmpty ? "—" : Fmt.usd(snapshot.costToday),
                            subtitle: projectedCostToday.map { "~\(Fmt.usd($0)) by tonight" }),
            UsageStatMetric(id: "credits", label: "credits",
                            value: creditsValue, subtitle: creditsSubtitle),
        ]
        // claude.ai reports no per-model usage, so the model comes from this Mac's Claude Code
        // logs, and the tile shows only when they have a week of spend to rank.
        if let top = lifetime.topWeekModel {
            stats.append(UsageStatMetric(id: "top-model", label: "top model · local",
                                         value: Fmt.claudeModel(top.model),
                                         subtitle: "\(Fmt.pct(top.share)) of spend, 7 days"))
        }
        stats += [
            // All-time lives here now; the detail page belongs to the week chart + sessions,
            // and "tokens today" is redundant with the chart's highlighted today bar.
            UsageStatMetric(id: "all-time", label: "all-time · local",
                            value: claudeAllTimeTokens == 0 ? "—" : Fmt.usd(claudeAllTimeCost),
                            subtitle: claudeAllTimeTokens == 0 ? nil : Fmt.tokens(claudeAllTimeTokens)),
        ]
        if fableUsage == nil {
            stats.insert(
                UsageStatMetric(id: "fable-tokens", label: "Fable",
                                value: lifetime.fableTokens == 0 ? "—" : Fmt.tokens(lifetime.fableTokens),
                                subtitle: "all-time"),
                at: 0
            )
        }

        var currentSessions = sessionsToday.map {
            UsageSessionMetric(id: $0.id, name: $0.name, cost: $0.cost,
                               tokens: $0.tokens, last: $0.last, cache: $0.cache)
        }
        if currentSessions.isEmpty, !snapshot.isEmpty {
            currentSessions.append(UsageSessionMetric(
                id: "claude-active-session",
                name: "this session",
                cost: snapshot.activeSessionCost,
                tokens: snapshot.activeSessionTokens,
                last: Date()
            ))
        }

        return ProviderUsageSnapshot(
            provider: .claude,
            limits: usageLimits,
            stats: stats,
            todayCost: snapshot.isEmpty ? nil : snapshot.costToday,
            todayTokens: snapshot.isEmpty ? nil : snapshot.tokensToday,
            lifetimeCost: claudeAllTimeTokens == 0 ? nil : claudeAllTimeCost,
            lifetimeTokens: claudeAllTimeTokens == 0 ? nil : claudeAllTimeTokens,
            dailySeries: claudeDailySeries,
            chartSource: "local",
            chartOnDetailPage: true,
            sessionsTitle: "active sessions",
            sessions: currentSessions,
            alternateSessionsTitle: "all-time · top projects",
            alternateSessions: lifetime.projects.map {
                UsageSessionMetric(id: $0.id, name: $0.name, cost: $0.cost,
                                   tokens: $0.tokens, last: $0.last)
            },
            planName: planName,
            source: claudeUsageSource,
            fetchedAt: limits?.fetchedAt,
            problem: claudeProblem
        )
    }

    private var claudeProblem: String? {
        if let statusFeedProblem { return statusFeedProblem }
        if let claudeDaysProblem { return claudeDaysProblem }
        guard let claudeFetchError else { return nil }
        let fetchedAt = limits?.fetchedAt ?? .distantPast
        guard Date().timeIntervalSince(fetchedAt) > staleAfter else { return nil }
        return claudeFetchError.detail()
    }

    private var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private var usageFileURL: URL { home.appendingPathComponent(".claude/notch-usage.json") }
    private var configURL: URL { home.appendingPathComponent(".claude.json") }

    func start() {
        // Never open on a provider this Mac can't show anything for; the preference is left
        // alone so reinstalling the tool restores the user's choice.
        if !ProviderAvailability.isAvailable(selectedProvider),
           let fallback = ProviderAvailability.available().first {
            selectedProvider = fallback
        }
        // Stale-while-revalidate: paint the last good snapshots immediately on frame 1 while
        // live refreshes run in parallel in the background.
        hydrateSnapshotCache()
        loadClaudeDays()
        readClaudeConfigIfChanged()
        watcher = LogWatcher { [weak self] urls in
            guard let self, !self.isPaused else { return }
            Task { await self.ingest(urls) }
        }
        watcher?.start()
        ticker = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        limitsTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.fetchLimits() }
        }
        // Each fetch is a no-op unless its provider is the selected one, so only the visible
        // provider is ever polled after the one-shot startup warm prefetch.
        providerTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.fetchCodexUsage()
                self?.fetchAntigravityUsage()
                self?.fetchDeepSeekUsage()
                self?.fetchOpencodeGoUsage()
            }
        }
        Task.detached(priority: .utility) { [weak self] in
            let files = ClaudePaths.recentLogFiles(within: 2)   // recursive walk stays off-main
            await self?.ingest(files)
        }
        Task { [lifetimeScanner] in
            let cached = await lifetimeScanner.cachedTotals()
            if self.lifetime.tokens == 0, cached.tokens > 0 {
                self.lifetime = cached
                self.recordClaudeDays()
                self.refresh()
            }
        }
        if antigravitySnapshot.limits.isEmpty,
           antigravitySnapshot.dailySeries.isEmpty,
           ProviderAvailability.isAvailable(.antigravity) {
            Task { [antigravityProvider] in
                let local = await antigravityProvider.quickLocalSnapshot()
                if self.antigravitySnapshot.limits.isEmpty {
                    self.applyAntigravitySnapshot(local)
                }
            }
        }
        fetchAllInstalledOnce()
        scanLifetime()
        restartRotation()
        lifetimeTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scanLifetime() }
        }
    }

    /// Total all-time tokens + cost, scanned off-main so the (potentially many-GB) sweep never
    /// blocks the UI.
    private func scanLifetime() {
        Task { [lifetimeScanner] in
            let totals = await lifetimeScanner.scan()
            self.lifetime = totals
            self.recordClaudeDays()
            self.refresh()
        }
    }

    var activeRefreshPhase: RefreshPhase {
        guard let refreshStatus, refreshStatus.provider == selectedProvider else { return .idle }
        return refreshStatus.phase
    }

    func refreshNow() {
        startRefresh(selectedProvider, trigger: .manual)
    }

    private func startRefresh(_ provider: UsageProviderID, trigger: RefreshTrigger) {
        guard refreshStatus != RefreshStatus(provider: provider, phase: .refreshing) else { return }
        if trigger == .manual {
            ProviderAvailability.invalidate()
            refresh()
        }
        refreshTask?.cancel()
        refreshStatus = RefreshStatus(provider: provider, phase: .refreshing)
        refreshTask = Task { [weak self] in
            guard let self else { return }
            let clock = ContinuousClock()
            let spinEnds = clock.now + Self.minimumRefreshSpin
            let outcome = await self.reload(provider, startedAt: Date(), force: trigger.forcesFetch)
            do {
                try await clock.sleep(until: spinEnds)
            } catch {
                return
            }
            guard trigger.reports(outcome) else {
                self.refreshStatus = nil
                return
            }
            self.refreshStatus = RefreshStatus(provider: provider, phase: outcome)
            do {
                try await Task.sleep(for: Self.refreshResultHold)
            } catch {
                return
            }
            guard self.refreshStatus == RefreshStatus(provider: provider, phase: outcome) else { return }
            self.refreshStatus = nil
        }
    }

    private func reload(_ provider: UsageProviderID, startedAt: Date, force: Bool) async -> RefreshPhase {
        guard !isPaused else { return .failed(RefreshFailure(caption: "Paused", detail: "Tracking is paused")) }
        switch provider {
        case .claude:
            readStatusFeed()
            if let statusFeed, statusFeed.hasLimits, statusFeed.age(at: Date()) <= Self.feedCountsAsRefresh {
                return .updated(statusFeed.updatedAt)
            }
            lastClaudeAPIAttempt = Date()
            let result = await claudeAPI.fetch(force: force)
            applyClaudeResult(result)
            return .claudeOutcome(result, startedAt: startedAt)
        case .codex:
            let incoming = await codexProvider.fetch()
            applyCodexSnapshot(incoming)
            return .outcome(fetchedAt: incoming.fetchedAt, startedAt: startedAt, failure: incoming.problem)
        case .antigravity:
            let incoming = await antigravityProvider.fetch(force: force)
            applyAntigravitySnapshot(incoming)
            return .outcome(fetchedAt: incoming.fetchedAt, startedAt: startedAt, failure: incoming.problem)
        case .deepseek:
            let generation = deepSeekGeneration
            let incoming = await deepseekProvider.fetch()
            guard deepSeekGeneration == generation else {
                return .failed(RefreshFailure(caption: "Failed", detail: "The DeepSeek key changed during the refresh"))
            }
            applyDeepSeekSnapshot(incoming)
            return .outcome(fetchedAt: incoming.fetchedAt, startedAt: startedAt, failure: incoming.problem)
        case .opencodeGo:
            let incoming = await opencodeGoProvider.fetch()
            applyOpencodeGoSnapshot(incoming)
            return .outcome(fetchedAt: incoming.fetchedAt, startedAt: startedAt, failure: incoming.problem)
        }
    }

    func setGlassAppearance(_ appearance: GlassAppearance) {
        glassAppearance = appearance
        UserDefaults.standard.set(appearance.rawValue, forKey: "glassAppearance")
    }

    func setGlassTransparency(_ value: Double) {
        glassTransparency = min(1, max(0, value))
        UserDefaults.standard.set(glassTransparency, forKey: "glassTransparency")
    }

    func toggleSettings() {
        isShowingSettings.toggle()
    }

    func setUsageDisplayMode(_ mode: UsageDisplayMode) {
        usageDisplayMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "usageDisplayMode")
    }

    func togglePause() {
        isPaused.toggle()
        if !isPaused {
            refresh()
            fetchLimits()
            fetchCodexUsage()
            fetchAntigravityUsage()
            fetchDeepSeekUsage()
            fetchOpencodeGoUsage()
        }
    }
    func selectProvider(_ provider: UsageProviderID) {
        UserDefaults.standard.set(provider.rawValue, forKey: "selectedProvider")
        show(provider, syncsStaleData: true)
        restartRotation()   // a choice made by hand gets a full interval on screen
    }

    /// Puts a provider on screen without saving it as the choice — what rotation does, so the
    /// saved provider is still the one the user picked.
    private func show(_ provider: UsageProviderID, syncsStaleData: Bool) {
        selectedProvider = provider
        if syncsStaleData, !isPaused, activeAttention != nil {
            startRefresh(provider, trigger: .providerSwitch)
            return
        }
        guard !isRotating else { return }
        switch provider {
        case .claude: fetchLimits()
        case .codex: fetchCodexUsage()
        case .antigravity: fetchAntigravityUsage()
        case .deepseek: fetchDeepSeekUsage()
        case .opencodeGo: fetchOpencodeGoUsage()
        }
    }

    // MARK: rotation

    /// Rotation is on and there is something to rotate between.
    var isRotating: Bool { rotationInterval > 0 && ProviderAvailability.available().count > 1 }

    func setRotationInterval(_ seconds: Int) {
        rotationInterval = seconds
        UserDefaults.standard.set(seconds, forKey: "rotationInterval")
        restartRotation()
        // Bring every rotating provider up to date now, rather than one poll after it appears.
        if isRotating {
            fetchLimits()
            fetchCodexUsage()
            fetchAntigravityUsage()
            fetchDeepSeekUsage()
            fetchOpencodeGoUsage()
        }
    }

    private func restartRotation() {
        rotationTimer?.invalidate()
        rotationTimer = nil
        guard rotationInterval > 0 else { return }
        rotationTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(rotationInterval),
                                             repeats: true) { [weak self] _ in
            Task { @MainActor in self?.rotate() }
        }
    }

    private func rotate() {
        guard isRotating, !isExpanded, !isPaused,
              let next = Self.provider(after: selectedProvider,
                                       in: ProviderAvailability.available()) else { return }
        show(next, syncsStaleData: false)
    }

    /// The one after `current`, wrapping; the first when `current` isn't among them; nil when
    /// there is nothing else to switch to.
    nonisolated static func provider(after current: UsageProviderID,
                                     in providers: [UsageProviderID]) -> UsageProviderID? {
        guard providers.count > 1 else { return nil }
        guard let index = providers.firstIndex(of: current) else { return providers.first }
        return providers[(index + 1) % providers.count]
    }

    /// Whether a provider is fetched: the one on screen, plus every rotating one so a switch never
    /// lands on a stale or empty card. Everything else stays unpolled, as before rotation.
    private func isPolled(_ provider: UsageProviderID) -> Bool {
        selectedProvider == provider
            || (isRotating && ProviderAvailability.isAvailable(provider))
    }
    /// Icon click. Cycles the providers this Mac actually has, so the click can't land on a tool
    /// that isn't installed. With only one such provider there is nothing to switch between, so
    /// the click returns to its original meaning and cycles Clawd's look instead.
    func cycleProvider() {
        guard let next = Self.provider(after: selectedProvider,
                                       in: ProviderAvailability.available()) else {
            if selectedProvider == .claude { cycleAvatar() }
            return
        }
        selectProvider(next)
    }

    /// What the icon click will do, for the tooltip and the accessibility hint.
    var iconClickSwitchesProvider: Bool { ProviderAvailability.available().count > 1 }
    func cycleAvatar() { setAvatar(avatarStyle.next) }
    func setAvatar(_ s: AvatarStyle) { avatarStyle = s; AvatarStyle.selected = s }
    private(set) var codexIconStyle = CodexIconStyle(persisted: UserDefaults.standard.string(forKey: "codexIconStyle"))
    func setCodexIconStyle(_ style: CodexIconStyle) {
        codexIconStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: "codexIconStyle")
    }
    private(set) var activityChartMode = ActivityChartMode(persisted: UserDefaults.standard.string(forKey: "activityChart"))
    func toggleActivityChart() {
        setActivityChartMode(activityChartMode.toggled)
    }
    func setActivityChartMode(_ mode: ActivityChartMode) {
        activityChartMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: "activityChart")
    }
    private(set) var usageUnits: [UsageProviderID: UsageUnit] = Dictionary(uniqueKeysWithValues: UsageProviderID.allCases.map {
        ($0, UsageUnit(persisted: UserDefaults.standard.string(forKey: "usageUnit.\($0.rawValue)")))
    })
    func usageUnit(for provider: UsageProviderID) -> UsageUnit { usageUnits[provider]! }
    func setUsageUnit(_ unit: UsageUnit, for provider: UsageProviderID) {
        usageUnits[provider] = unit
        UserDefaults.standard.set(unit.rawValue, forKey: "usageUnit.\(provider.rawValue)")
    }
    func toggleAnimateIcon() {
        animateIcon.toggle()
        UserDefaults.standard.set(animateIcon, forKey: "animateIcon")
    }
    func toggleHideInFullscreen() {
        hideInFullscreen.toggle()
        UserDefaults.standard.set(hideInFullscreen, forKey: "hideInFullscreen")
    }
    func toggleCacheCountdownInPill() {
        cacheCountdownInPill.toggle()
        UserDefaults.standard.set(cacheCountdownInPill, forKey: "cacheCountdownInPill")
    }

    /// Fetch live claude.ai limits off-main (Keychain prompt appears on first run).
    /// Only replaces the last-known-good limits with a response that actually carries a limit,
    /// so a partial/failed read can never clobber correct data. Any limit counts, not just the
    /// session one: claude.ai can suspend the 5-hour limit while the weekly ones keep running.
    func fetchLimits(force: Bool = false) {
        guard !isPaused, isPolled(.claude) else { return }
        if !force, statusFeedIsFresh, let last = lastClaudeAPIAttempt,
           Date().timeIntervalSince(last) < Self.claudeAPIIntervalWithFeed {
            return
        }
        lastClaudeAPIAttempt = Date()
        Task { [claudeAPI] in
            self.applyClaudeResult(await claudeAPI.fetch(force: force))
        }
    }

    /// Warm-prefetch every installed provider once in parallel on launch so switching tabs hits
    /// live data immediately. Recurring 60s polls stay gated by `isPolled` to keep idle cost low.
    private func fetchAllInstalledOnce() {
        guard !isPaused else { return }
        if ProviderAvailability.isAvailable(.claude) {
            lastClaudeAPIAttempt = Date()
            Task { [claudeAPI] in
                self.applyClaudeResult(await claudeAPI.fetch())
            }
        }
        if ProviderAvailability.isAvailable(.codex) {
            Task { [codexProvider] in
                self.applyCodexSnapshot(await codexProvider.fetch())
            }
        }
        if ProviderAvailability.isAvailable(.antigravity) {
            Task { [antigravityProvider] in
                self.applyAntigravitySnapshot(await antigravityProvider.fetch())
            }
        }
        if ProviderAvailability.isAvailable(.deepseek) {
            Task { [deepseekProvider] in
                self.applyDeepSeekSnapshot(await deepseekProvider.fetch())
            }
        }
        if ProviderAvailability.isAvailable(.opencodeGo) {
            Task { [opencodeGoProvider] in
                self.applyOpencodeGoSnapshot(await opencodeGoProvider.fetch())
            }
        }
    }

    func fetchCodexUsage() {
        guard !isPaused, isPolled(.codex) else { return }
        Task { [codexProvider] in
            self.applyCodexSnapshot(await codexProvider.fetch())
        }
    }

    func fetchAntigravityUsage(force: Bool = false) {
        guard !isPaused, isPolled(.antigravity) else { return }
        Task { [antigravityProvider] in
            self.applyAntigravitySnapshot(await antigravityProvider.fetch(force: force))
        }
    }

    func fetchDeepSeekUsage() {
        guard !isPaused, isPolled(.deepseek) else { return }
        let gen = deepSeekGeneration
        Task { [deepseekProvider] in
            let incoming = await deepseekProvider.fetch()
            guard self.deepSeekGeneration == gen else { return }
            self.applyDeepSeekSnapshot(incoming)
        }
    }

    func fetchOpencodeGoUsage() {
        guard !isPaused, isPolled(.opencodeGo) else { return }
        Task { [opencodeGoProvider] in
            self.applyOpencodeGoSnapshot(await opencodeGoProvider.fetch())
        }
    }

    private var deepSeekGeneration = 0

    private func hasSnapshotContent(_ s: ProviderUsageSnapshot) -> Bool {
        !s.limits.isEmpty || !s.stats.isEmpty || !s.dailySeries.isEmpty || !s.sessions.isEmpty || s.pill != nil
    }

    private func shouldAcceptSnapshot(incoming: ProviderUsageSnapshot, current: ProviderUsageSnapshot) -> Bool {
        hasSnapshotContent(incoming) || !hasSnapshotContent(current)
    }

    /// Preserves cached quota limits/fetchedAt when a hybrid provider (e.g. Antigravity offline)
    /// returns fresh local stats with empty limits so transient CLI failures never erase quota rings.
    private func mergingPreservedLimits(
        incoming: ProviderUsageSnapshot,
        current: ProviderUsageSnapshot
    ) -> ProviderUsageSnapshot {
        guard incoming.limits.isEmpty, !current.limits.isEmpty else { return incoming }
        var merged = incoming
        merged.limits = current.limits
        merged.fetchedAt = current.fetchedAt
        merged.notice = incoming.notice ?? current.notice
        merged.problem = incoming.problem ?? current.problem
        return merged
    }

    private func applyCodexSnapshot(_ incoming: ProviderUsageSnapshot) {
        guard shouldAcceptSnapshot(incoming: incoming, current: codexSnapshot) else { return }
        codexSnapshot = mergingPreservedLimits(incoming: incoming, current: codexSnapshot)
        scheduleSnapshotCacheSave()
    }

    private func applyAntigravitySnapshot(_ incoming: ProviderUsageSnapshot) {
        guard shouldAcceptSnapshot(incoming: incoming, current: antigravitySnapshot) else { return }
        var merged = mergingPreservedLimits(incoming: incoming, current: antigravitySnapshot)
        if merged.planName == nil { merged.planName = antigravitySnapshot.planName }
        antigravitySnapshot = merged
        scheduleSnapshotCacheSave()
    }

    private func applyDeepSeekSnapshot(_ incoming: ProviderUsageSnapshot) {
        guard shouldAcceptSnapshot(incoming: incoming, current: deepseekSnapshot) else { return }
        deepseekSnapshot = incoming
        scheduleSnapshotCacheSave()
    }

    private func applyOpencodeGoSnapshot(_ incoming: ProviderUsageSnapshot) {
        guard shouldAcceptSnapshot(incoming: incoming, current: opencodeGoSnapshot) else { return }
        opencodeGoSnapshot = mergingPreservedLimits(incoming: incoming, current: opencodeGoSnapshot)
        scheduleSnapshotCacheSave()
    }

    private func hydrateSnapshotCache() {
        guard let payload = SnapshotCache.load() else { return }
        if let cachedLimits = payload.claudeLimits, cachedLimits.hasAnyLimit {
            limits = cachedLimits
        }
        if let cached = payload.codex, hasSnapshotContent(cached) {
            codexSnapshot = cached
        }
        if let cached = payload.antigravity, hasSnapshotContent(cached) {
            antigravitySnapshot = cached
        }
        if let cached = payload.deepseek, hasSnapshotContent(cached) {
            deepseekSnapshot = cached
        }
        if let cached = payload.opencodeGo, hasSnapshotContent(cached) {
            opencodeGoSnapshot = cached
        }
    }

    private func currentSnapshotPayload() -> SnapshotCache.Payload {
        SnapshotCache.Payload(
            claudeLimits: limits,
            codex: hasSnapshotContent(codexSnapshot) ? codexSnapshot : nil,
            antigravity: hasSnapshotContent(antigravitySnapshot) ? antigravitySnapshot : nil,
            deepseek: hasSnapshotContent(deepseekSnapshot) ? deepseekSnapshot : nil,
            opencodeGo: hasSnapshotContent(opencodeGoSnapshot) ? opencodeGoSnapshot : nil
        )
    }

    private func scheduleSnapshotCacheSave() {
        snapshotSaveTask?.cancel()
        snapshotSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, let self else { return }
            SnapshotCache.enqueueSave(self.currentSnapshotPayload())
        }
    }

    private func saveSnapshotCacheImmediately() {
        snapshotSaveTask?.cancel()
        SnapshotCache.enqueueSave(currentSnapshotPayload())
    }

    /// After the key is set or removed from the menu: re-detect, re-read the key, refetch.
    func deepSeekCredentialsChanged() {
        ProviderAvailability.invalidate()
        deepSeekGeneration += 1
        Task { [deepseekProvider] in
            await deepseekProvider.resetCredentials()
            if DeepSeekCredentials.isConfigured {
                self.selectProvider(.deepseek)
            } else {
                self.deepseekSnapshot = .unavailable(.deepseek)
                self.saveSnapshotCacheImmediately()
                if self.selectedProvider == .deepseek, let first = ProviderAvailability.available().first {
                    self.selectProvider(first)
                }
            }
        }
    }

    private func applyClaudeResult(_ result: Result<ClaudeLimits, ClaudeFetchError>) {
        switch result {
        case .success(let limits):
            claudeFetchError = nil
            guard limits.hasAnyLimit else { return }
            apiLimits = limits
            applyLimits(limits)
        case .failure(let error):
            claudeFetchError = error
        }
    }

    /// Store new limits and track the % trend for the burn-rate ETA.
    private func applyLimits(_ l: ClaudeLimits) {
        // A new block (reset time jumped later) → clear the ETA trend.
        if let prev = limits?.sessionResetsAt, let now = l.sessionResetsAt,
           now > prev.addingTimeInterval(60) {
            pctHistory.removeAll()
        }
        limits = l
        if let p = l.sessionPct {
            pctHistory.append((Date(), p))
            if pctHistory.count > 20 { pctHistory.removeFirst(pctHistory.count - 20) }
        }
        scheduleSnapshotCacheSave()
    }

    private func ingest(_ files: [URL]) async {
        let requests = files.map { (url: $0, offset: parsedOffsets[$0] ?? 0) }
        let results = await loader.parse(requests)
        for r in results {
            // A fresh/full read (first time, or after truncation) replaces; a tail read appends.
            if r.reset { store.ingest(fileURL: r.url, events: r.events) }
            else { store.append(fileURL: r.url, events: r.events) }
            parsedOffsets[r.url] = r.newOffset
            for (sid, title) in r.titles { titlesBySession[sid] = title }
        }
        for url in files { parsedMTimes[url] = Self.mtime(url) }
        refresh()
    }

    /// Fires every 5s: re-read any grown log files (freshness safety net that doesn't depend on
    /// the FSEvents watcher), then recompute the snapshot.
    private func tick() {
        reingestChangedFiles()
        refresh()
    }

    /// Re-parse recent log files whose mtime advanced since we last read them. This makes local
    /// token/cost stay fresh even if the FSEvents watcher misses an append (e.g. after a launch
    /// with no prior same-day activity). Throttled and mtime-gated so unchanged files are skipped.
    private func reingestChangedFiles() {
        guard !isPaused, Date().timeIntervalSince(lastReingest) >= 10 else { return }
        lastReingest = Date()   // stamped up-front so overlapping sweeps can't stack
        let known = parsedMTimes
        Task.detached(priority: .utility) { [weak self] in
            // The recursive directory walk and the per-file stats run off the MainActor; only
            // the resulting ingest hops back. Large log histories no longer stall the UI.
            let changed = ClaudePaths.recentLogFiles(within: 2)
                .filter { Self.mtime($0) > (known[$0] ?? .distantPast) }
            guard !changed.isEmpty else { return }
            await self?.ingest(changed)
        }
    }

    nonisolated private static func mtime(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .distantPast
    }

    func refresh() {
        snapshot = store.snapshot(now: Date(), titles: titlesBySession)
        readStatusFeed()
        readClaudeConfigIfChanged()
        claudeDailySeries = buildClaudeDailySeries()
    }

    private static let isoDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// The scanner aggregates whole days every ten minutes; today's bar is overridden with the
    /// live figures so it never lags. Empty until either source has something to show.
    private func buildClaudeDailySeries() -> [DailyUsagePoint] {
        let days = claudeDays?.days ?? lifetime.days
        guard !days.isEmpty || !snapshot.isEmpty else { return [] }
        let calendar = Calendar.current
        let f = Self.isoDayFormatter
        let now = Date()
        return DailyUsagePoint.history(endingAt: now, calendar: calendar) { day in
            let key = f.string(from: day)
            var tokens = days[key]?.tokens ?? 0
            var cost = days[key]?.cost ?? 0
            if calendar.isDate(day, inSameDayAs: now) {
                tokens = max(tokens, snapshot.tokensToday)
                cost = max(cost, snapshot.costToday)
            }
            return DailyUsagePoint(date: day, tokens: tokens, cost: cost)
        }
    }

    private var claudeAllTimeTokens: Int { max(lifetime.tokens, claudeDays?.totalTokens ?? 0) }
    private var claudeAllTimeCost: Double { max(lifetime.cost, claudeDays?.totalCost ?? 0) }

    private func loadClaudeDays() {
        do {
            claudeDays = try ClaudeDayLedger.load(from: ClaudeDayLedger.defaultURL) ?? ClaudeDayLedger()
            claudeDaysProblem = nil
        } catch {
            claudeDays = nil
            claudeDaysProblem = "Daily history unreadable: \(error.localizedDescription)"
        }
    }

    private func recordClaudeDays() {
        guard var ledger = claudeDays, ledger.merge(lifetime.days) else { return }
        claudeDays = ledger
        do {
            try ledger.save(to: ClaudeDayLedger.defaultURL)
            claudeDaysProblem = nil
        } catch {
            claudeDaysProblem = "Daily history not saved: \(error.localizedDescription)"
        }
    }

    /// Exact fixed island pill width shared by `IslandView` and `IslandWindow`.
    var islandWidth: CGFloat {
        IslandLayout.islandWidth(notchWidth: notchWidth)
    }

    /// Exact expanded drop-down height for the active provider's unified single-page layout.
    /// Read by `IslandView`, `IslandWindow`, and `AppDelegate.observeExpansion()`.
    var expandedDropHeight: CGFloat {
        guard isShowingSettings else {
            return IslandLayout.plan(for: activeProviderSnapshot).dropHeight
        }
        return IslandLayout.settingsDropHeight(
            providerCount: UsageProviderID.allCases.count,
            showsTransparency: glassAppearance == .liquidGlass,
            provider: selectedProvider
        )
    }

    private func readStatusFeed() {
        let feed: ClaudeStatusFeed?
        do {
            feed = try ClaudeStatusFeed.load(from: usageFileURL)
            statusFeedProblem = nil
        } catch {
            statusFeedProblem = "Status line feed unreadable: \(error.localizedDescription)"
            return
        }
        statusFeed = feed
        guard let feed else { return }
        if let remaining = feed.sessionRemainingFraction { statuslineUsage = 1 - remaining }
        if let context = feed.contextRemainingFraction { contextRemaining = context }
        guard feed.hasLimits, feed.isFresh(at: Date()),
              feed.updatedAt > (limits?.fetchedAt ?? .distantPast) else { return }
        applyLimits(feed.limits(extrasFrom: apiLimits))
    }

    private var statusFeedIsFresh: Bool {
        guard let statusFeed else { return false }
        return statusFeed.hasLimits && statusFeed.isFresh(at: Date())
    }

    private func readClaudeConfigIfChanged() {
        let modified = Self.mtime(configURL)
        guard modified != claudeConfigModifiedAt else { return }
        claudeConfigModifiedAt = modified
        readPlanLimits()
    }

    /// Weekly reset fallback from ~/.claude.json (used only until the live fetch lands).
    private func readPlanLimits() {
        guard let data = try? Data(contentsOf: configURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return }
        if let gb = root["cachedGrowthBookFeatures"] as? [String: Any],
           let lattice = gb["tengu_saffron_lattice"] as? [String: Any],
           let iso = lattice["planLimitsEndDate"] as? String {
            weeklyResetFromConfig = ISO8601DateFormatter().date(from: iso)
        }
        if let oauth = root["oauthAccount"] as? [String: Any] {
            let displayName = oauth["planDisplayName"] as? String
            let tier = oauth["organizationRateLimitTier"] as? String
            planName = Fmt.claudePlanName(displayName: displayName, tier: tier)
        }
    }
}
