import SwiftUI

enum Fmt {
    static func hm(_ t: TimeInterval) -> String {
        let m = Int(t) / 60
        return m >= 60 ? "\(m / 60)h \(String(format: "%02d", m % 60))m" : "\(m)m"
    }
    static func pct(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }
    /// Meter readout for the chosen mode: "32% left" (remaining) or "68%" (used).
    static func meterPct(used: Double, mode: UsageDisplayMode) -> String {
        switch mode {
        case .remaining:
            return "\(leftPercent(forUsed: used))% left"
        case .used:
            return pct(used)
        }
    }
    static func pillReadings(_ limits: [UsageLimitMetric], mode: UsageDisplayMode) -> [String] {
        limits.map { limit in
            "\(limit.label): \(limit.usedFraction.map { meterPct(used: $0, mode: mode) } ?? "—")"
        }
    }
    /// "40m" / "1h 10m" / "4d 17h" — time remaining. Under an hour it drops the hours entirely:
    /// a limit tile showing "resets in 0h 40m" wastes its width on a zero.
    static func until(_ date: Date) -> String {
        let s = max(0, Int(date.timeIntervalSinceNow))
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60
        if d > 0 { return "\(d)d \(h)h" }
        if h > 0 { return "\(h)h \(String(format: "%02d", m))m" }
        return "\(m)m"
    }
    /// "35m" / "1h 05m" — a duration.
    static func dur(_ t: TimeInterval) -> String {
        let m = max(0, Int(t) / 60)
        return m >= 60 ? "\(m / 60)h \(String(format: "%02d", m % 60))m" : "\(m)m"
    }
    /// "4s" / "2m" / "1h" / "2d" — compact age of a timestamp.
    static func ago(_ date: Date) -> String {
        let s = max(0, Int(-date.timeIntervalSinceNow))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        return "\(s / 86_400)d"
    }
    static func readingAge(_ date: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(date)))
        if s < 60 { return "now" }
        if s < 3600 { return "\(s / 60)m ago" }
        if s < 86_400 { return "\(s / 3600)h ago" }
        return "\(s / 86_400)d ago"
    }
    /// "42m" / "<1m" — an estimate, so it never claims second-level precision.
    static func cacheLeft(_ t: TimeInterval) -> String {
        t < 60 ? "<1m" : dur(t)
    }
    static func tokens(_ n: Int) -> String {
        switch n {
        case 1_000_000_000...: return String(format: "%.1fB", Double(n) / 1_000_000_000)
        case 1_000_000...:     return String(format: "%.1fM", Double(n) / 1_000_000)
        case 1_000...:         return String(format: "%.0fK", Double(n) / 1_000)
        default:               return "\(n)"
        }
    }
    static func usd(_ v: Double) -> String { String(format: "$%.2f", v) }

    /// A Claude model id as people say it: "claude-opus-4-8" → "Opus 4.8",
    /// "claude-sonnet-5-5-20261001" → "Sonnet 5.5", "claude-3-5-sonnet-20241022" → "Sonnet 3.5".
    static func claudeModel(_ id: String) -> String {
        let parts = id.split(separator: "-").map(String.init)
            .filter { $0 != "claude" && !($0.count == 8 && $0.allSatisfy(\.isNumber)) }  // date stamp
        let names = parts.filter { !$0.allSatisfy(\.isNumber) }.map { $0.prefix(1).uppercased() + $0.dropFirst() }
        let version = parts.filter { $0.allSatisfy(\.isNumber) }.joined(separator: ".")
        return (names + (version.isEmpty ? [] : [version])).joined(separator: " ")
    }

    /// Money in a snapshot's own currency; nil is USD, which is what every pre-DeepSeek figure is.
    static func money(_ v: Double, currency: String?) -> String {
        guard let currency, currency != "USD" else { return usd(v) }
        return symbol(currency) + String(format: "%.2f", v)
    }

    /// Fits the closed pill's wing: whole units from 100 up, one decimal place below that.
    static func compactMoney(_ v: Double, currency: String?) -> String {
        let s = symbol(currency ?? "USD")
        if v >= 100 { return s + String(Int(v.rounded())) }
        return s + String(format: "%.1f", v)
    }

    static func earMoney(_ v: Double, currency: String?) -> String {
        let s = symbol(currency ?? "USD")
        if (v * 10).rounded() < 100 { return s + String(format: "%.1f", v) }
        let whole = Int(v.rounded())
        if whole < 1000 { return s + String(whole) }
        let thousands = v / 1000
        if (thousands * 10).rounded() < 100 { return s + String(format: "%.1fk", thousands) }
        return s + String(Int(thousands.rounded())) + "k"
    }

    private static func symbol(_ currency: String) -> String {
        switch currency {
        case "USD": "$"
        case "CNY": "¥"
        default: currency + " "
        }
    }

    /// Money from API minor units + ISO currency code, e.g. (4251, "EUR") -> "€42.51".
    /// Assumes 2 decimal places, which matches every currency claude.ai bills in.
    static func money(minor: Int, currency: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.currencyCode = currency
        f.locale = Locale(identifier: "en_US")   // stable symbol-first formatting: €42.51, $42.51
        return f.string(from: NSNumber(value: Double(minor) / 100)) ?? String(format: "%.2f %@", Double(minor) / 100, currency)
    }

    /// Maps legacy internal tier IDs to current official Claude plan names (Oct 2026 rename:
    /// Max 20x → Ultra, Max 5x → Max).
    static func planLabel(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let s = lower.replacingOccurrences(of: "default_", with: "")
                     .replacingOccurrences(of: "claude_", with: "")
        switch s {
        case "max_20x", "ultra":
            return "Claude Ultra"
        case "max_5x", "max":
            return "Claude Max"
        default:
            if s.hasPrefix("max_") {
                let suffix = String(s.dropFirst(4))
                return "Claude Max \(suffix)"
            }
            return "Claude " + s.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    /// Prefers `oauthAccount.planDisplayName` (e.g. "Ultra") over legacy `organizationRateLimitTier`.
    static func claudePlanName(displayName: String?, tier: String?) -> String? {
        if let raw = displayName?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return raw.lowercased().hasPrefix("claude ") ? raw : "Claude \(raw)"
        }
        if let tier = tier?.trimmingCharacters(in: .whitespacesAndNewlines), !tier.isEmpty {
            return planLabel(tier)
        }
        return nil
    }
}

/// Whether meters show what's left (matches the Codex / Antigravity desktop apps) or what's used.
enum UsageDisplayMode: String, CaseIterable, Identifiable, Sendable {
    case remaining
    case used
    var id: String { rawValue }
    init(persisted raw: String?) {
        self = raw == "used" ? .used : .remaining
    }
    var displayName: String {
        switch self {
        case .remaining: "Remaining %"
        case .used: "Used %"
        }
    }
}

enum UsageUnit: String, CaseIterable, Identifiable, Sendable {
    case cost
    case tokens
    var id: String { rawValue }
    init(persisted raw: String?) {
        self = raw == UsageUnit.tokens.rawValue ? .tokens : .cost
    }
    var shortName: String {
        switch self {
        case .cost: "Cost"
        case .tokens: "Tokens"
        }
    }
}

/// The 0...1 fraction a ring / bar should fill for the given mode.
func displayFraction(forUsed used: Double, mode: UsageDisplayMode) -> Double {
    let clamped = max(0, min(1, used))
    return mode == .remaining ? 1 - clamped : clamped
}

/// Rounded whole-percent remaining. The epsilon keeps exact halves (0.895 used → 10.5 left, which
/// binary floating point stores as 10.4999…) rounding half-up to 11 instead of down to 10.
func leftPercent(forUsed used: Double) -> Int {
    Int((displayFraction(forUsed: used, mode: .remaining) * 100 + 1e-9).rounded())
}

func shownPercent(forUsed used: Double, mode: UsageDisplayMode) -> Int {
    switch mode {
    case .remaining: leftPercent(forUsed: used)
    case .used: Int((max(0, min(1, used)) * 100).rounded())
    }
}

func ringState(forUsed used: Double, mode: UsageDisplayMode) -> RingState {
    let percent = shownPercent(forUsed: used, mode: mode)
    switch mode {
    case .remaining:
        switch percent {
        case 31...: return .ok
        case 10...30: return .warn
        default: return .critical
        }
    case .used:
        switch percent {
        case ..<66: return .ok
        case ..<85: return .warn
        default: return .critical
        }
    }
}

func ringState(for used: Double) -> RingState {
    ringState(forUsed: used, mode: .used)
}
