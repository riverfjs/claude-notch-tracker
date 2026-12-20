import AppKit
import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct RefreshFeedbackTests {
    private let started = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func freshReadingCountsAsUpdated() {
        let fetched = started.addingTimeInterval(0.4)
        #expect(RefreshPhase.outcome(fetchedAt: fetched, startedAt: started, failure: nil) == .updated(fetched))
    }

    @Test func readingFromBeforeTheClickIsAFailure() {
        let stale = started.addingTimeInterval(-90)
        #expect(RefreshPhase.outcome(fetchedAt: stale, startedAt: started, failure: "CLI timed out")
            == .failed(RefreshFailure(caption: "Failed", detail: "CLI timed out")))
    }

    @Test func missingReadingWithoutMessageSaysSo() {
        #expect(RefreshPhase.outcome(fetchedAt: nil, startedAt: started, failure: nil)
            == .failed(RefreshFailure(caption: "Failed", detail: "No new reading")))
    }

    @Test func claudeRateLimitShowsItsOwnCaption() {
        let until = started.addingTimeInterval(180)
        let phase = RefreshPhase.claudeOutcome(.failure(.rateLimited(until: until)), startedAt: started)
        guard case .failed(let failure) = phase else {
            Issue.record("expected a failure, got \(phase)")
            return
        }
        #expect(failure.caption == "Rate limited")
        #expect(failure.detail.hasPrefix("Anthropic is rate-limiting usage checks"))
    }

    @Test func badgeFollowsThePhase() {
        #expect(RefreshCopy.badge(for: .idle) == nil)
        #expect(RefreshCopy.badge(for: .refreshing) == nil)
        #expect(RefreshCopy.badge(for: .updated(started))?.text == "Updated")
        #expect(RefreshCopy.badge(for: .updated(started))?.tint == .ok)
        let failure = RefreshFailure(caption: "Offline", detail: "Couldn't reach Claude: timed out")
        #expect(RefreshCopy.badge(for: .failed(failure)) == RefreshCopy.Badge(text: "Offline", tint: .warn, detail: failure.detail))
    }

    @Test func helpExplainsFailureAndShortcut() {
        let failure = RefreshFailure(caption: "Sign in", detail: "No Claude sign-in found")
        #expect(RefreshCopy.help(for: .failed(failure), providerName: "Claude", lastUpdated: nil, attention: nil) == "No Claude sign-in found")
        #expect(RefreshCopy.help(for: .idle, providerName: "Codex", lastUpdated: nil, attention: nil) == "Refresh now (⌘R)")
        #expect(RefreshCopy.help(for: .refreshing, providerName: "Codex", lastUpdated: nil, attention: nil) == "Updating Codex…")
    }

    @Test func idleHelpLeadsWithTheProblem() {
        #expect(RefreshCopy.help(for: .idle, providerName: "DeepSeek", lastUpdated: started, attention: "DeepSeek unreachable")
            == "DeepSeek unreachable · Click to try again (⌘R)")
    }

    @Test func providerSwitchStaysQuietOnSuccess() {
        let failure = RefreshFailure(caption: "Offline", detail: "DeepSeek unreachable")
        #expect(!RefreshTrigger.providerSwitch.reports(.updated(started)))
        #expect(RefreshTrigger.providerSwitch.reports(.failed(failure)))
        #expect(RefreshTrigger.manual.reports(.updated(started)))
        #expect(RefreshTrigger.manual.reports(.failed(failure)))
    }

    @Test func onlyAManualRefreshForcesTheFetch() {
        #expect(RefreshTrigger.manual.forcesFetch)
        #expect(!RefreshTrigger.providerSwitch.forcesFetch)
    }

    @Test(arguments: [
        (NSEvent.ModifierFlags.command.rawValue, "r", true),
        (NSEvent.ModifierFlags.command.rawValue, "R", true),
        (NSEvent.ModifierFlags([.command, .shift]).rawValue, "r", false),
        (UInt(0), "r", false),
        (NSEvent.ModifierFlags.command.rawValue, "w", false),
    ])
    func refreshShortcutIsCommandR(flags: UInt, key: String, expected: Bool) throws {
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: flags), timestamp: 0, windowNumber: 0,
            context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 15
        ))
        #expect(NotchPanel.isRefreshShortcut(event) == expected)
    }
}
