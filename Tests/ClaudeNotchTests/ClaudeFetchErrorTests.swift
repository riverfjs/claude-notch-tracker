import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct ClaudeFetchErrorTests {
    @Test func rateLimitBackoffDoublesUpToTenMinutes() {
        var backoff = RateLimitBackoff()
        let waits = (0..<6).map { _ in backoff.next(retryAfter: nil) }
        #expect(waits == [60, 120, 240, 480, 600, 600])
    }

    @Test func serverRetryAfterWinsWhenLonger() {
        var backoff = RateLimitBackoff()
        #expect(backoff.next(retryAfter: 900) == 900)
        #expect(backoff.next(retryAfter: 0) == 120)
    }

    @Test func successResetsTheBackoff() {
        var backoff = RateLimitBackoff()
        _ = backoff.next(retryAfter: nil)
        _ = backoff.next(retryAfter: nil)
        backoff.reset()
        #expect(backoff.next(retryAfter: nil) == 60)
    }

    @Test func detailsSayWhatHappened() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ClaudeFetchError.rateLimited(until: now.addingTimeInterval(30)).detail(now: now)
            == "Anthropic is rate-limiting usage checks. Next try in under a minute")
        #expect(ClaudeFetchError.rateLimited(until: now.addingTimeInterval(240)).detail(now: now)
            == "Anthropic is rate-limiting usage checks. Next try in 4m")
        #expect(ClaudeFetchError.rejected(status: 403).detail(now: now) == "Claude refused the usage request (HTTP 403)")
        #expect(ClaudeFetchError.cliTokenExpired.caption() == "Sign in")
        #expect(ClaudeFetchError.offline("timed out").caption() == "Offline")
    }
}
