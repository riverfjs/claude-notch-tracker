import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct SnapshotCacheTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("claude-notch-snapshot-cache-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func roundTripsClaudeLimitsAndFullProviderSnapshot() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = dir.appendingPathComponent("nested/snapshots-v1.json")
        let baseDate = Date(timeIntervalSince1970: 1_790_000_000)

        let limits = ClaudeLimits(
            sessionPct: 0.42,
            sessionResetsAt: baseDate.addingTimeInterval(3600),
            weeklyPct: 0.56,
            weeklyResetsAt: baseDate.addingTimeInterval(86_400 * 3),
            creditsPct: 0.25,
            creditsBalanceMinor: 4251,
            creditsCurrency: "EUR",
            spendUsedMinor: 1250,
            spendCapMinor: 5000,
            spendCurrency: "EUR",
            fablePct: 0.18,
            fableResetsAt: baseDate.addingTimeInterval(86_400 * 2),
            source: "Brave",
            fetchedAt: baseDate
        )

        let codex = ProviderUsageSnapshot(
            provider: .codex,
            limits: [UsageLimitMetric(id: "codex-weekly", label: "7-Day", usedFraction: 0.65, resetsAt: baseDate.addingTimeInterval(7200))],
            stats: [UsageStatMetric(id: "credits", label: "credits", value: "$12.00", subtitle: "left", tint: .ok)],
            todayCost: 1.25,
            todayTokens: 12_500,
            lifetimeCost: 45.0,
            lifetimeTokens: 420_000,
            dailySeries: [
                DailyUsagePoint(date: baseDate.addingTimeInterval(-86_400), tokens: 8_000, cost: nil),
                DailyUsagePoint(date: baseDate, tokens: 12_500, cost: 1.25),
            ],
            chartSource: "local",
            chartOnDetailPage: false,
            sessionsTitle: "active sessions",
            sessions: [
                UsageSessionMetric(
                    id: "s1",
                    name: "claude-notch",
                    cost: 0.85,
                    tokens: 9_000,
                    last: baseDate,
                    cache: PromptCacheStatus(expiresAt: baseDate.addingTimeInterval(240), rebuildCost: 0.12)
                ),
            ],
            alternateSessionsTitle: "all-time · top projects",
            alternateSessions: [
                UsageSessionMetric(id: "p1", name: "claude-notch", cost: 45.0, tokens: 420_000, last: baseDate),
            ],
            planName: "Codex Pro",
            renewsAt: baseDate.addingTimeInterval(86_400 * 14),
            source: "codex CLI",
            fetchedAt: baseDate,
            notice: "Spend limit reached",
            problem: "Codex app-server timed out",
            pill: UsagePill(text: "$12", shortText: "$12", tint: .warn),
            currency: "USD",
            spendObservedAt: baseDate
        )

        let payload = SnapshotCache.Payload(
            claudeLimits: limits,
            codex: codex,
            antigravity: nil,
            deepseek: nil,
            opencodeGo: nil
        )
        SnapshotCache.save(payload, to: url)

        let loaded = try #require(SnapshotCache.load(from: url))
        #expect(loaded.schemaVersion == SnapshotCache.Payload.currentSchemaVersion)
        #expect(loaded.codex == codex)

        let loadedLimits = try #require(loaded.claudeLimits)
        #expect(loadedLimits.sessionPct == limits.sessionPct)
        #expect(loadedLimits.weeklyPct == limits.weeklyPct)
        #expect(loadedLimits.creditsBalanceMinor == 4251)
        #expect(loadedLimits.creditsCurrency == "EUR")
        #expect(loadedLimits.spendUsedMinor == 1250)
        #expect(loadedLimits.spendCapMinor == 5000)
        #expect(loadedLimits.spendCurrency == "EUR")
        #expect(loadedLimits.fablePct == 0.18)
        #expect(loadedLimits.source == "Brave")
        #expect(loadedLimits.fetchedAt == baseDate)
        #expect(loaded.antigravity == nil)
    }

    @Test func missingCorruptAndWrongSchemaReturnNil() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let missing = dir.appendingPathComponent("does-not-exist.json")
        #expect(SnapshotCache.load(from: missing) == nil)

        let corrupt = dir.appendingPathComponent("corrupt.json")
        try Data("{broken json".utf8).write(to: corrupt)
        #expect(SnapshotCache.load(from: corrupt) == nil)

        let wrongSchema = dir.appendingPathComponent("wrong-schema.json")
        try Data(#"{"schemaVersion":999}"#.utf8).write(to: wrongSchema)
        #expect(SnapshotCache.load(from: wrongSchema) == nil)
    }
}
