import Foundation

struct ClaudeStatusFeed: Equatable, Sendable {
    struct Window: Equatable, Sendable {
        let usedFraction: Double?
        let resetsAt: Date?
    }

    static let freshness: TimeInterval = 180
    static let source = "Claude Code status line"

    let updatedAt: Date
    let fiveHour: Window?
    let sevenDay: Window?
    let fable: Window?
    let sessionRemainingFraction: Double?
    let contextRemainingFraction: Double?

    var hasLimits: Bool {
        fiveHour?.usedFraction != nil || sevenDay?.usedFraction != nil || fable?.usedFraction != nil
    }

    func age(at now: Date) -> TimeInterval {
        now.timeIntervalSince(updatedAt)
    }

    func isFresh(at now: Date) -> Bool {
        age(at: now) <= Self.freshness
    }

    func limits(extrasFrom api: ClaudeLimits?) -> ClaudeLimits {
        ClaudeLimits(
            sessionPct: fiveHour?.usedFraction,
            sessionResetsAt: fiveHour?.resetsAt,
            weeklyPct: sevenDay?.usedFraction,
            weeklyResetsAt: sevenDay?.resetsAt,
            creditsPct: api?.creditsPct,
            creditsBalanceMinor: api?.creditsBalanceMinor,
            creditsCurrency: api?.creditsCurrency,
            spendUsedMinor: api?.spendUsedMinor,
            spendCapMinor: api?.spendCapMinor,
            spendCurrency: api?.spendCurrency,
            fablePct: fable?.usedFraction ?? api?.fablePct,
            fableResetsAt: fable == nil ? api?.fableResetsAt : fable?.resetsAt,
            source: Self.source,
            fetchedAt: updatedAt
        )
    }

    static func load(from url: URL) throws -> ClaudeStatusFeed? {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        let modified = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return try decode(data, modifiedAt: modified ?? Date())
    }

    static func decode(_ data: Data, modifiedAt: Date) throws -> ClaudeStatusFeed {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let payload = try decoder.decode(Payload.self, from: data)
        let fable = payload.modelScoped?.first { ($0.displayName ?? "").lowercased().contains("fable") }
        return ClaudeStatusFeed(
            updatedAt: payload.updatedAt.map { Date(timeIntervalSince1970: $0) } ?? modifiedAt,
            fiveHour: payload.fiveHour.map(window),
            sevenDay: payload.sevenDay.map(window),
            fable: fable.map { Window(usedFraction: fraction($0.utilization), resetsAt: isoDate($0.resetsAt)) },
            sessionRemainingFraction: fraction(payload.rateRemaining),
            contextRemainingFraction: fraction(payload.ctxRemaining)
        )
    }

    private static func window(_ raw: Payload.RawWindow) -> Window {
        Window(usedFraction: fraction(raw.usedPercentage), resetsAt: raw.resetsAt.map { Date(timeIntervalSince1970: $0) })
    }

    private static func fraction(_ percent: Double?) -> Double? {
        percent.map { min(1, max(0, $0 / 100)) }
    }

    private static func isoDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: value) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value)
    }

    private struct Payload: Decodable {
        struct RawWindow: Decodable {
            let usedPercentage: Double?
            let resetsAt: Double?
        }

        struct RawScoped: Decodable {
            let displayName: String?
            let utilization: Double?
            let resetsAt: String?
        }

        let updatedAt: Double?
        let fiveHour: RawWindow?
        let sevenDay: RawWindow?
        let modelScoped: [RawScoped]?
        let rateRemaining: Double?
        let ctxRemaining: Double?
    }
}
