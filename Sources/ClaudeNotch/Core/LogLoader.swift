import Foundation

/// Parses log files off the main actor. Results are Sendable, so they cross back to the caller's
/// actor safely.
actor LogLoader {
    struct Result: Sendable {
        let url: URL
        let events: [UsageEvent]
        let titles: [String: String]
        let newOffset: UInt64
        let reset: Bool
    }

    /// Tail-parse each file from its last-known byte offset (0 = never read). Runs up to 4 files
    /// concurrently with per-file `autoreleasepool` scoping so multi-hundred-MB logs stay bounded
    /// in memory while saturating SSD I/O cleanly.
    func parse(_ requests: [(url: URL, offset: UInt64)]) async -> [Result] {
        guard !requests.isEmpty else { return [] }
        if requests.count == 1 {
            let req = requests[0]
            return [autoreleasepool { Self.parseOne(url: req.url, offset: req.offset) }]
        }
        let maxConcurrency = 4
        return await withTaskGroup(of: (Int, Result).self, returning: [Result].self) { group in
            var results = [Result?](repeating: nil, count: requests.count)
            var nextIndex = 0
            let initial = min(maxConcurrency, requests.count)
            while nextIndex < initial {
                let idx = nextIndex
                let req = requests[idx]
                group.addTask {
                    let result = autoreleasepool { Self.parseOne(url: req.url, offset: req.offset) }
                    return (idx, result)
                }
                nextIndex += 1
            }
            for await (idx, result) in group {
                results[idx] = result
                if nextIndex < requests.count {
                    let next = nextIndex
                    let req = requests[next]
                    group.addTask {
                        let result = autoreleasepool { Self.parseOne(url: req.url, offset: req.offset) }
                        return (next, result)
                    }
                    nextIndex += 1
                }
            }
            return results.compactMap { $0 }
        }
    }

    private static func parseOne(url: URL, offset: UInt64) -> Result {
        let inc = LogParser.parseIncremental(fileURL: url, from: offset)
        return Result(
            url: url,
            events: inc.events,
            titles: inc.titles,
            newOffset: inc.newOffset,
            reset: inc.reset
        )
    }
}
