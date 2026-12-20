import Foundation

struct ClaudeDayLedger: Codable, Equatable, Sendable {
    private(set) var days: [String: LifetimeScanner.DayTotal] = [:]

    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Claude Notch/claude-days.json")
    }

    var totalTokens: Int { days.values.reduce(0) { $0 + $1.tokens } }
    var totalCost: Double { days.values.reduce(0) { $0 + $1.cost } }

    mutating func merge(_ incoming: [String: LifetimeScanner.DayTotal]) -> Bool {
        var changed = false
        for (key, day) in incoming {
            let current = days[key] ?? LifetimeScanner.DayTotal()
            let merged = LifetimeScanner.DayTotal(tokens: max(current.tokens, day.tokens),
                                                  cost: max(current.cost, day.cost))
            if merged != current {
                days[key] = merged
                changed = true
            }
        }
        return changed
    }

    static func load(from url: URL) throws -> ClaudeDayLedger? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(ClaudeDayLedger.self, from: Data(contentsOf: url))
    }

    func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
