import Foundation

struct RefreshFailure: Equatable, Sendable {
    let caption: String
    let detail: String
}

enum RefreshPhase: Equatable, Sendable {
    case idle
    case refreshing
    case updated(Date)
    case failed(RefreshFailure)

    static func outcome(fetchedAt: Date?, startedAt: Date, failure: String?) -> RefreshPhase {
        if let fetchedAt, fetchedAt >= startedAt { return .updated(fetchedAt) }
        return .failed(RefreshFailure(caption: "Failed", detail: failure ?? "No new reading"))
    }

    static func claudeOutcome(_ result: Result<ClaudeLimits, ClaudeFetchError>, startedAt: Date) -> RefreshPhase {
        switch result {
        case .success(let limits) where limits.hasAnyLimit:
            return .outcome(fetchedAt: limits.fetchedAt, startedAt: startedAt, failure: nil)
        case .success:
            return .failed(RefreshFailure(caption: "Failed", detail: "Claude answered without any limits"))
        case .failure(let error):
            return .failed(RefreshFailure(caption: error.caption(), detail: error.detail()))
        }
    }
}

enum RefreshTrigger: Sendable {
    case manual
    case providerSwitch

    var forcesFetch: Bool { self == .manual }

    func reports(_ outcome: RefreshPhase) -> Bool {
        switch (self, outcome) {
        case (.providerSwitch, .updated): false
        default: true
        }
    }
}

struct RefreshStatus: Equatable, Sendable {
    let provider: UsageProviderID
    let phase: RefreshPhase
}
