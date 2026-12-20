import Darwin
import Foundation

/// Scans *every* Claude Code log (not just the recent window the live store holds) to total
/// lifetime tokens and cost. Caches per-file summaries on disk keyed by exact `(mtimeSec, mtimeNsec, size)`
/// so unchanged logs are never re-read across launches or periodic refreshes.
actor LifetimeScanner {
    struct DayTotal: Codable, Sendable, Equatable {
        var tokens: Int = 0
        var cost: Double = 0
    }

    struct ProjectSummary: Codable, Sendable, Equatable {
        var tokens: Int
        var cost: Double
        var last: Date
    }

    struct CachedFile: Codable, Sendable {
        var mtimeSec: Int64
        var mtimeNsec: Int64
        var size: UInt64
        var tokens: Int
        var cost: Double
        var fableTokens: Int
        var fableCost: Double
        var projects: [String: ProjectSummary]
        var days: [String: DayTotal]
        var claudeModelCostByDay: [String: [String: Double]]
    }

    struct CacheEnvelope: Codable, Sendable {
        static let currentSchemaVersion = 2
        var schemaVersion: Int
        var files: [String: CachedFile]
    }

    struct Totals: Sendable, Equatable {
        var tokens: Int = 0
        var cost: Double = 0
        var fableTokens: Int = 0     // Fable is a separate model line, tracked on its own
        var fableCost: Double = 0
        var projects: [ProjectUsage] = []   // biggest-spending projects of all time, cost-desc
        /// Per-day totals for the last ~7 days, keyed by local "yyyy-MM-dd" — feeds the week chart.
        var recentDays: [String: DayTotal] = [:]
        /// Spend per Claude model over the last 7 days. Cost, not tokens: it tracks what draws down
        /// the plan limits, where raw tokens are mostly cheap cache reads.
        var weekModelCost: [String: Double] = [:]

        /// The week's top model by spend and its share of that spend (0…1); nil without any.
        var topWeekModel: (model: String, share: Double)? {
            let total = weekModelCost.values.reduce(0, +)
            guard total > 0, let top = weekModelCost.max(by: { $0.value < $1.value }) else { return nil }
            return (top.key, top.value / total)
        }
    }

    private let cacheURL: URL?
    private let locateFiles: @Sendable () -> [URL]
    private let parseFile: @Sendable (URL) throws -> [UsageEvent]
    private var cacheLoaded = false
    private var cache: [String: CachedFile] = [:]

    nonisolated static func defaultCacheURL() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ClaudeNotch/lifetime-cache-v1.json")
    }

    init(
        cacheURL: URL? = LifetimeScanner.defaultCacheURL(),
        locateFiles: @escaping @Sendable () -> [URL] = { ClaudePaths.allLogFiles() },
        parseFile: @escaping @Sendable (URL) throws -> [UsageEvent] = { try LogParser.parse(fileURL: $0) }
    ) {
        self.cacheURL = cacheURL
        self.locateFiles = locateFiles
        self.parseFile = parseFile
    }

    /// Returns merged totals from the on-disk/in-memory cache without touching any log files.
    func cachedTotals(now: Date = Date()) -> Totals {
        loadCacheIfNeeded()
        return mergeCache(now: now, formatter: Self.makeDayFormatter())
    }

    /// Re-scans only files whose `(mtime, size)` changed since the cached entry (up to 4 misses
    /// parsed concurrently with per-file `autoreleasepool` scoping), prunes deleted files, persists
    /// the updated cache atomically when dirty, and returns merged totals for `now`.
    func scan(now: Date = Date()) async -> Totals {
        loadCacheIfNeeded()
        let dayFormatter = Self.makeDayFormatter()
        let urls = locateFiles()
        var presentPaths = Set<String>()
        presentPaths.reserveCapacity(urls.count)
        var misses: [(path: String, url: URL, mtimeSec: Int64, mtimeNsec: Int64, size: UInt64)] = []
        var dirty = false

        for url in urls {
            let path = url.path
            presentPaths.insert(path)
            guard let meta = Self.fileMetadata(url: url) else { continue }
            if let existing = cache[path],
               existing.mtimeSec == meta.mtimeSec,
               existing.mtimeNsec == meta.mtimeNsec,
               existing.size == meta.size {
                continue
            }
            misses.append((path: path, url: url, mtimeSec: meta.mtimeSec, mtimeNsec: meta.mtimeNsec, size: meta.size))
        }

        if misses.count == 1 {
            let miss = misses[0]
            let summary: CachedFile? = autoreleasepool {
                guard let events = try? parseFile(miss.url) else { return nil }
                return Self.summarize(
                    events: events,
                    mtimeSec: miss.mtimeSec,
                    mtimeNsec: miss.mtimeNsec,
                    size: miss.size,
                    dayFormatter: dayFormatter
                )
            }
            if let summary {
                cache[miss.path] = summary
                dirty = true
            }
        } else if !misses.isEmpty {
            let parseFile = self.parseFile
            let maxConcurrency = 4
            let parsed = await withTaskGroup(of: (String, CachedFile?).self) { group -> [(String, CachedFile?)] in
                var out: [(String, CachedFile?)] = []
                out.reserveCapacity(misses.count)
                var nextIndex = 0
                let initial = min(maxConcurrency, misses.count)
                while nextIndex < initial {
                    let miss = misses[nextIndex]
                    group.addTask {
                        let summary: CachedFile? = autoreleasepool {
                            guard let events = try? parseFile(miss.url) else { return nil }
                            let localFormatter = Self.makeDayFormatter()
                            return Self.summarize(
                                events: events,
                                mtimeSec: miss.mtimeSec,
                                mtimeNsec: miss.mtimeNsec,
                                size: miss.size,
                                dayFormatter: localFormatter
                            )
                        }
                        return (miss.path, summary)
                    }
                    nextIndex += 1
                }
                for await pair in group {
                    out.append(pair)
                    if nextIndex < misses.count {
                        let miss = misses[nextIndex]
                        group.addTask {
                            let summary: CachedFile? = autoreleasepool {
                                guard let events = try? parseFile(miss.url) else { return nil }
                                let localFormatter = Self.makeDayFormatter()
                                return Self.summarize(
                                    events: events,
                                    mtimeSec: miss.mtimeSec,
                                    mtimeNsec: miss.mtimeNsec,
                                    size: miss.size,
                                    dayFormatter: localFormatter
                                )
                            }
                            return (miss.path, summary)
                        }
                        nextIndex += 1
                    }
                }
                return out
            }
            for (path, summary) in parsed {
                if let summary {
                    cache[path] = summary
                    dirty = true
                }
            }
        }

        let beforeCount = cache.count
        cache = cache.filter { presentPaths.contains($0.key) }
        if cache.count != beforeCount {
            dirty = true
        }

        if dirty {
            persistCache()
        }

        return mergeCache(now: now, formatter: dayFormatter)
    }

    private func loadCacheIfNeeded() {
        guard !cacheLoaded else { return }
        cacheLoaded = true
        guard let cacheURL,
              let data = try? Data(contentsOf: cacheURL),
              let envelope = try? JSONDecoder().decode(CacheEnvelope.self, from: data),
              envelope.schemaVersion == CacheEnvelope.currentSchemaVersion
        else { return }
        cache = envelope.files
    }

    private func persistCache() {
        guard let cacheURL else { return }
        let dir = cacheURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let envelope = CacheEnvelope(schemaVersion: CacheEnvelope.currentSchemaVersion, files: cache)
        guard let data = try? JSONEncoder().encode(envelope) else { return }
        try? data.write(to: cacheURL, options: .atomic)
    }

    private func mergeCache(now: Date, formatter: DateFormatter) -> Totals {
        var totals = Totals()
        var byProject: [String: ProjectSummary] = [:]
        let recentDayKeys = Self.dayKeys(endingAt: now, count: 8, formatter: formatter)
        let weekDayKeys = Self.dayKeys(endingAt: now, count: 7, formatter: formatter)

        for entry in cache.values {
            totals.tokens += entry.tokens
            totals.cost += entry.cost
            totals.fableTokens += entry.fableTokens
            totals.fableCost += entry.fableCost

            for (dayKey, dayTotal) in entry.days where recentDayKeys.contains(dayKey) {
                var day = totals.recentDays[dayKey] ?? DayTotal()
                day.tokens += dayTotal.tokens
                day.cost += dayTotal.cost
                totals.recentDays[dayKey] = day
            }
            for (dayKey, modelCosts) in entry.claudeModelCostByDay where weekDayKeys.contains(dayKey) {
                for (model, cost) in modelCosts {
                    totals.weekModelCost[model, default: 0] += cost
                }
            }
            for (name, summary) in entry.projects {
                var p = byProject[name] ?? ProjectSummary(tokens: 0, cost: 0, last: .distantPast)
                p.tokens += summary.tokens
                p.cost += summary.cost
                if summary.last > p.last { p.last = summary.last }
                byProject[name] = p
            }
        }

        totals.projects = byProject
            .map { ProjectUsage(id: $0.key, name: $0.key, cost: $0.value.cost, tokens: $0.value.tokens, last: $0.value.last) }
            .sorted { $0.cost > $1.cost }
        return totals
    }

    private static func summarize(
        events: [UsageEvent],
        mtimeSec: Int64,
        mtimeNsec: Int64,
        size: UInt64,
        dayFormatter: DateFormatter
    ) -> CachedFile {
        var tokens = 0
        var totalCost = 0.0
        var fableTokens = 0
        var fableCost = 0.0
        var projects: [String: ProjectSummary] = [:]
        var days: [String: DayTotal] = [:]
        var claudeModelCostByDay: [String: [String: Double]] = [:]

        var seen = Set<String>()                 // dedup streaming duplicates within a session
        for e in events where seen.insert(e.dedupeKey).inserted {
            let cost = PricingTable.cost(for: e)
            tokens += e.totalTokens
            totalCost += cost
            if e.model.contains("fable") {
                fableTokens += e.totalTokens
                fableCost += cost
            }
            let dayKey = dayFormatter.string(from: e.timestamp)
            var day = days[dayKey] ?? DayTotal()
            day.tokens += e.totalTokens
            day.cost += cost
            days[dayKey] = day
            // Other backends and Claude Code's "<synthetic>" rows aren't Claude models.
            if e.model.hasPrefix("claude-") {
                claudeModelCostByDay[dayKey, default: [:]][e.model, default: 0] += cost
            }
            let name = e.cwd.isEmpty ? "unknown" : (e.cwd as NSString).lastPathComponent
            var p = projects[name] ?? ProjectSummary(tokens: 0, cost: 0, last: .distantPast)
            p.tokens += e.totalTokens
            p.cost += cost
            if e.timestamp > p.last { p.last = e.timestamp }
            projects[name] = p
        }

        return CachedFile(
            mtimeSec: mtimeSec,
            mtimeNsec: mtimeNsec,
            size: size,
            tokens: tokens,
            cost: totalCost,
            fableTokens: fableTokens,
            fableCost: fableCost,
            projects: projects,
            days: days,
            claudeModelCostByDay: claudeModelCostByDay
        )
    }

    private static func makeDayFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    private static func dayKeys(endingAt now: Date, count: Int, formatter: DateFormatter) -> Set<String> {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        var keys = Set<String>()
        keys.reserveCapacity(count)
        for back in 0..<count {
            if let day = calendar.date(byAdding: .day, value: -back, to: today) {
                keys.insert(formatter.string(from: day))
            }
        }
        return keys
    }

    private static func fileMetadata(url: URL) -> (mtimeSec: Int64, mtimeNsec: Int64, size: UInt64)? {
        var st = stat()
        let ok = url.withUnsafeFileSystemRepresentation { ptr -> Bool in
            guard let ptr else { return false }
            return stat(ptr, &st) == 0 && st.st_size >= 0
        }
        guard ok else { return nil }
        return (Int64(st.st_mtimespec.tv_sec), Int64(st.st_mtimespec.tv_nsec), UInt64(st.st_size))
    }
}
