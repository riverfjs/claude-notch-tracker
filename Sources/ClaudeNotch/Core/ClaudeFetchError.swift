import Foundation

enum ClaudeFetchError: Error, Equatable, Sendable {
    case rateLimited(until: Date)
    case offline(String)
    case noSession
    case cliTokenExpired
    case rejected(status: Int)

    func caption() -> String {
        switch self {
        case .rateLimited: "Rate limited"
        case .offline: "Offline"
        case .noSession, .cliTokenExpired: "Sign in"
        case .rejected: "Failed"
        }
    }

    func detail(now: Date = Date()) -> String {
        switch self {
        case .rateLimited(let until):
            let wait = until.timeIntervalSince(now)
            let next = wait < 60 ? "in under a minute" : "in \(Fmt.dur(wait))"
            return "Anthropic is rate-limiting usage checks. Next try \(next)"
        case .offline(let reason):
            return "Couldn't reach Claude: \(reason)"
        case .noSession:
            return "No Claude sign-in found in Claude Desktop, a browser or Claude Code"
        case .cliTokenExpired:
            return "The Claude Code login has expired. Open Claude Code once to renew it"
        case .rejected(let status):
            return "Claude refused the usage request (HTTP \(status))"
        }
    }
}

struct RateLimitBackoff: Equatable, Sendable {
    static let base: TimeInterval = 60
    static let cap: TimeInterval = 600
    private(set) var step = 0

    mutating func next(retryAfter: TimeInterval?) -> TimeInterval {
        let wait = min(Self.cap, Self.base * pow(2, Double(step)))
        step += 1
        return max(wait, retryAfter ?? 0)
    }

    mutating func reset() {
        step = 0
    }
}
