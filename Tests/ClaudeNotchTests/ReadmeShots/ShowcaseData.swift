import Foundation
@testable import ClaudeNotch

enum ShowcaseData {
    static func snapshots(now: Date) throws -> [UsageProviderID: ProviderUsageSnapshot] {
        [
            .claude: claude(now: now),
            .codex: try codex(now: now),
            .antigravity: try antigravity(now: now),
            .deepseek: deepseek(now: now),
            .opencodeGo: try opencodeGo(now: now),
        ]
    }

    static func claude(now: Date) -> ProviderUsageSnapshot {
        let weekReset = now.addingTimeInterval(3 * 86_400 + 6 * 3_600 + 1_200)
        let costs = [21.30, 34.85, 12.60, 27.75, 40.20, 15.10, 18.40]
        return ProviderUsageSnapshot(
            provider: .claude,
            limits: [
                UsageLimitMetric(id: "claude-session", label: "5-Hour", usedFraction: 0.34,
                                 resetsAt: now.addingTimeInterval(2 * 3_600 + 14 * 60 + 30)),
                UsageLimitMetric(id: "claude-weekly", label: "7-Day", usedFraction: 0.58, resetsAt: weekReset),
                UsageLimitMetric(id: "claude-fable", label: "Fable", usedFraction: 0.22, resetsAt: weekReset),
            ],
            stats: [
                UsageStatMetric(id: "cost-today", label: "cost today · local", value: "$18.40",
                                subtitle: "~$31.20 by tonight"),
                UsageStatMetric(id: "credits", label: "credits", value: "$42.00", subtitle: "$7.60 of $50.00/mo"),
                UsageStatMetric(id: "top-model", label: "top model · local", value: "Opus 5.5",
                                subtitle: "64% of spend, 7 days"),
                UsageStatMetric(id: "all-time", label: "all-time · local", value: "$4,960.40", subtitle: "2.4B"),
            ],
            todayCost: 18.40,
            todayTokens: 9_240_000,
            lifetimeCost: 4_960.40,
            lifetimeTokens: 2_380_000_000,
            dailySeries: pastActivity(now: now, recent: costs, base: 26, seed: 7).map { day, cost in
                DailyUsagePoint(date: day, tokens: Int(cost * 480_000), cost: cost)
            },
            chartSource: "local",
            chartOnDetailPage: true,
            sessionsTitle: "active sessions",
            sessions: [
                UsageSessionMetric(id: "atlas-web", name: "atlas-web", cost: 8.10, tokens: 3_900_000,
                                   last: now.addingTimeInterval(-120),
                                   cache: PromptCacheStatus(expiresAt: now.addingTimeInterval(2_470), rebuildCost: 0.84)),
                UsageSessionMetric(id: "billing-api", name: "billing-api", cost: 6.05, tokens: 2_700_000,
                                   last: now.addingTimeInterval(-840),
                                   cache: PromptCacheStatus(expiresAt: now.addingTimeInterval(1_390), rebuildCost: 0.52)),
                UsageSessionMetric(id: "design-system", name: "design-system", cost: 4.25, tokens: 1_800_000,
                                   last: now.addingTimeInterval(-2_460)),
            ],
            alternateSessionsTitle: "all-time · top projects",
            alternateSessions: [
                UsageSessionMetric(id: "p-atlas", name: "atlas-web", cost: 812.40, tokens: 498_000_000, last: now),
                UsageSessionMetric(id: "p-billing", name: "billing-api", cost: 655.10, tokens: 401_000_000, last: now),
                UsageSessionMetric(id: "p-design", name: "design-system", cost: 391.85, tokens: 236_000_000, last: now),
            ],
            planName: "Claude Max",
            source: "Claude Code status line",
            fetchedAt: now
        )
    }

    static func codex(now: Date) throws -> ProviderUsageSnapshot {
        let epoch = { (offset: TimeInterval) in Int(now.addingTimeInterval(offset).timeIntervalSince1970) }
        let daily = [4_100_000, 6_800_000, 2_200_000, 9_400_000, 5_600_000, 7_900_000, 3_300_000]
        let buckets = pastActivity(now: now, recent: daily.map(Double.init), base: 6_200_000, seed: 11)
            .filter { $0.value > 0 }
            .map { day, tokens in #"{"startDate": "\#(isoDay(day))", "tokens": \#(Int(tokens))}"# }
            .joined(separator: ",")
        return CodexSnapshotMapper.make(
            account: try decode(#"{"account": {"type": "chatgpt", "email": "demo@example.com", "planType": "pro"}, "requiresOpenaiAuth": true}"#),
            rateLimits: try decode("""
            {"rateLimits": {
              "credits": {"balance": "120.00", "hasCredits": true, "unlimited": false},
              "limitId": "codex", "limitName": "Codex", "planType": "pro",
              "primary": {"usedPercent": 27, "windowDurationMins": 300, "resetsAt": \(epoch(6_480))},
              "secondary": {"usedPercent": 52, "windowDurationMins": 10080, "resetsAt": \(epoch(352_800))}
            }, "rateLimitsByLimitId": null}
            """),
            usage: try decode(#"{"summary": {"lifetimeTokens": 1286300000}, "dailyUsageBuckets": [\#(buckets)]}"#),
            threads: try decode("""
            {"data": [
              {"id": "t1", "cwd": "/Users/demo/Projects/atlas-web", "name": "Refactor checkout flow", "preview": "", "updatedAt": \(epoch(-360))},
              {"id": "t2", "cwd": "/Users/demo/Projects/billing-api", "name": "Fix flaky upload test", "preview": "", "updatedAt": \(epoch(-2_880))},
              {"id": "t3", "cwd": "/Users/demo/Projects/atlas-web", "name": "Add CSV export", "preview": "", "updatedAt": \(epoch(-10_800))}
            ]}
            """),
            now: now
        )
    }

    static func antigravity(now: Date) throws -> ProviderUsageSnapshot {
        let iso = ISO8601DateFormatter()
        let reset = { (offset: TimeInterval) in iso.string(from: now.addingTimeInterval(offset)) }
        let quota = try AntigravityCLI.validate(Data("""
        {"conversation_id": "", "status": "SUCCESS", "response": "", "num_turns": 0,
         "usage": {"input_tokens": 0, "output_tokens": 0, "total_tokens": 0},
         "command": {"name": "usage", "data": {"groups": [
           {"name": "Gemini Models", "description": "Models within this group: Gemini Flash, Gemini Pro",
            "buckets": [
              {"id": "gemini-weekly", "name": "Weekly Limit Remaining", "window": "weekly",
               "remaining_fraction": 0.74, "reset_time": "\(reset(4 * 86_400 + 9 * 3_600))"},
              {"id": "gemini-5h", "name": "Five Hour Limit Remaining", "window": "5h",
               "remaining_fraction": 0.41, "reset_time": "\(reset(3 * 3_600 + 5 * 60))"}]},
           {"name": "Claude and GPT models", "description": "Models within this group: Claude Opus",
            "buckets": [
              {"id": "3p-weekly", "name": "Weekly Limit Remaining", "window": "weekly",
               "remaining_fraction": 0.9, "reset_time": "\(reset(4 * 86_400 + 9 * 3_600))"},
              {"id": "3p-5h", "name": "Five Hour Limit Remaining", "window": "5h",
               "remaining_fraction": 0.83, "reset_time": "\(reset(3 * 3_600 + 5 * 60))"}]}]}}}
        """.utf8))
        var stats = AntigravityLocalStats()
        let daily = [11_200_000, 18_400_000, 6_900_000, 22_100_000, 14_700_000, 9_300_000, 12_800_000]
        for (day, tokens) in pastActivity(now: now, recent: daily.map(Double.init), base: 14_000_000, seed: 23) {
            stats.tokensByDay[day] = Int(tokens)
        }
        stats.totalTokens = 2_412_400_000
        stats.totalTurns = 4_120
        stats.thinkingTokens = 41_800_000
        stats.turnsByModel = ["gemini-3.7-pro": 2_900, "gemini-3.7-flash": 1_220]
        stats.conversations = [
            .init(id: "c1", tokens: 2_400_000, turns: 38, last: now.addingTimeInterval(-300), workspace: "atlas-web"),
            .init(id: "c2", tokens: 1_150_000, turns: 21, last: now.addingTimeInterval(-3_900), workspace: "mobile-app"),
            .init(id: "c3", tokens: 860_000, turns: 14, last: now.addingTimeInterval(-15_000), workspace: "billing-api"),
        ]
        var snapshot = AntigravitySnapshotMapper.make(quota: quota, quotaError: nil, stats: stats,
                                                      activeModel: "Gemini 3.7 Pro (High)", now: now)
        snapshot.planName = "Pro"
        return snapshot
    }

    static func deepseek(now: Date) -> ProviderUsageSnapshot {
        var beijing = Calendar(identifier: .gregorian)
        beijing.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        let saturday = beijing.nextDate(after: now, matching: DateComponents(hour: 15, minute: 20, weekday: 7),
                                        matchingPolicy: .nextTime, direction: .backward)!
        var ledger = DeepSeekSpendLedger()
        let balances = [64.20, 59.55, 109.55, 105.10, 100.62, 96.40, 89.52, 86.40]
        for (index, balance) in balances.enumerated() {
            let day = beijing.date(byAdding: .day, value: index - 7, to: saturday)!
            ledger.record(balance: balance, currency: "CNY",
                          at: index == balances.count - 1 ? saturday : day, calendar: beijing)
        }
        var snapshot = DeepSeekSnapshotMapper.make(
            balance: DeepSeekBalance(currency: "CNY", total: 86.40, granted: 6.40, toppedUp: 80, isAvailable: true),
            ledger: ledger, holidays: .empty, now: saturday, calendar: beijing)
        snapshot.fetchedAt = now
        return snapshot
    }

    static func opencodeGo(now: Date) throws -> ProviderUsageSnapshot {
        let iso = ISO8601DateFormatter()
        let at = { (offset: TimeInterval) in iso.string(from: now.addingTimeInterval(offset)) }
        var snapshot = try OpencodeGoAPI.parseConsoleGoStatus(text: """
        {"access": {"endsAt": "\(at(19 * 86_400 + 4 * 3_600))", "meters": {
          "fiveHour": {"usagePercent": 31, "resetsAt": "\(at(2 * 3_600 + 40 * 60))"},
          "week": {"usagePercent": 46, "resetsAt": "\(at(3 * 86_400 + 2 * 3_600))"},
          "month": {"usagePercent": 18}}}}
        """, now: now)
        snapshot.stats.append(UsageStatMetric(id: "zen-balance", label: "zen balance", value: Fmt.usd(23.40), subtitle: nil))
        if let top = OpencodeGoAPI.parseTopModel(text: #"{"models": [{"model": "kimi-k2.5", "totalRequests": "1840"}, {"model": "glm-5", "totalRequests": "960"}]}"#) {
            snapshot.stats.append(top)
        }
        let costs = [1.85, 3.40, 0.95, 4.10, 2.60, 3.05, 1.70]
        return OpencodeGoUsageProvider.attachingSeries(
            pastActivity(now: now, recent: costs, base: 2.6, seed: 31)
                .map { DailyUsagePoint(date: $0, tokens: Int($1 * 900_000), cost: $1) },
            to: snapshot)
    }

    private static func pastActivity(now: Date, recent: [Double], base: Double, seed: UInt64) -> [(date: Date, value: Double)] {
        let calendar = Calendar.current
        var state = seed
        let random = { () -> Double in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(UInt64(1) << 53)
        }
        let days = DailyUsagePoint.history(endingAt: now, calendar: calendar) { DailyUsagePoint(date: $0, tokens: 0) }
        return days.enumerated().map { index, point in
            let fromEnd = days.count - 1 - index
            if fromEnd < recent.count { return (point.date, recent[recent.count - 1 - fromEnd]) }
            let roll = random()
            let weekday = calendar.component(.weekday, from: point.date)
            let weekend = weekday == 1 || weekday == 7
            let ramp = 0.45 + 0.55 * Double(index) / Double(days.count - 1)
            let value = roll < 0.2 ? 0 : base * (0.3 + random() * 1.4) * (weekend ? 0.4 : 1) * ramp
            return (point.date, value)
        }
    }

    private static func week(now: Date) -> [Date] {
        let today = Calendar.current.startOfDay(for: now)
        return (0..<7).map { Calendar.current.date(byAdding: .day, value: $0 - 6, to: today)! }
    }

    private static func isoDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }
}
