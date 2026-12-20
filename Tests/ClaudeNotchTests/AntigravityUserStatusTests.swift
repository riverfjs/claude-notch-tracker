import Foundation
import Testing
@testable import ClaudeNotch

@Suite struct AntigravityUserStatusTests {
    private func scratch() throws -> URL {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/test-scratch/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func readsThePlanNameFromUserStatus() throws {
        let body = #"{"userStatus":{"planStatus":{"planInfo":{"teamsTier":"TEAMS_TIER_PRO","planName":"Pro","monthlyPromptCredits":50000},"availablePromptCredits":500}}}"#
        #expect(try AntigravityUserStatus.planName(from: Data(body.utf8)) == "Pro")
    }

    @Test func userStatusWithoutAPlanNameFails() {
        let bodies = [#"{"userStatus":{"planStatus":{}}}"#, #"{"userStatus":{"planStatus":{"planInfo":{"planName":"  "}}}}"#]
        for body in bodies {
            #expect(throws: AntigravityUserStatusError.self) {
                try AntigravityUserStatus.planName(from: Data(body.utf8))
            }
        }
    }

    @Test func aServerCountsOnlyWhileItsProcessLives() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let live = dir.appendingPathComponent("cli_1.json")
        try Data(#"{"pid":\#(getpid()),"httpPort":61234,"httpsPort":61235,"csrfToken":"secret","lsVersion":"1.6.1"}"#.utf8).write(to: live)
        #expect(AntigravityUserStatus.server(in: live) == AntigravityServer(pid: getpid(), httpPort: 61234, csrfToken: "secret"))
        let dead = dir.appendingPathComponent("cli_2.json")
        try Data(#"{"pid":2147483000,"httpPort":61236,"csrfToken":"secret"}"#.utf8).write(to: dead)
        #expect(AntigravityUserStatus.server(in: dead) == nil)
        let broken = dir.appendingPathComponent("cli_3.json")
        try Data("{".utf8).write(to: broken)
        #expect(AntigravityUserStatus.server(in: broken) == nil)
    }

    @Test func requestGoesToTheLocalServerWithItsToken() throws {
        let request = AntigravityUserStatus.request(for: AntigravityServer(pid: 1, httpPort: 61234, csrfToken: "secret"))
        #expect(request.url?.absoluteString == "http://127.0.0.1:61234/exa.language_server_pb.LanguageServerService/GetUserStatus")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-Codeium-Csrf-Token") == "secret")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try #require(request.httpBody)
        #expect(try JSONSerialization.jsonObject(with: body) is [String: Any])
    }
}
