import Foundation

struct AntigravityServer: Equatable, Sendable {
    let pid: Int32
    let httpPort: Int
    let csrfToken: String
}

enum AntigravityUserStatusError: LocalizedError {
    case serverDidNotStart
    case badResponse(Int)
    case noPlanName

    var errorDescription: String? {
        switch self {
        case .serverDidNotStart: "Antigravity server did not start"
        case .badResponse(let status): "Antigravity user status answered HTTP \(status)"
        case .noPlanName: "Antigravity user status has no plan name"
        }
    }
}

enum AntigravityUserStatus {
    static let path = "/exa.language_server_pb.LanguageServerService/GetUserStatus"
    static let requestTimeout: TimeInterval = 10
    static let startWait: TimeInterval = 8

    private struct EndpointFile: Decodable {
        let pid: Int32
        let httpPort: Int
        let csrfToken: String
    }

    private struct Response: Decodable {
        struct UserStatus: Decodable {
            struct PlanStatus: Decodable {
                struct PlanInfo: Decodable {
                    let planName: String?
                }
                let planInfo: PlanInfo?
            }
            let planStatus: PlanStatus?
        }
        let userStatus: UserStatus?
    }

    static func endpointFiles() -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let sources: [(directory: String, prefix: String)] = [
            (".gemini/antigravity/daemon", "ls_"),
            (".gemini/antigravity-cli/daemon", "cli_"),
        ]
        return sources.flatMap { source -> [URL] in
            let directory = home.appendingPathComponent(source.directory)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
            return names
                .filter { $0.hasPrefix(source.prefix) && $0.hasSuffix(".json") }
                .map { directory.appendingPathComponent($0) }
        }
    }

    static func server(in file: URL) -> AntigravityServer? {
        guard let data = try? Data(contentsOf: file),
              let endpoint = try? JSONDecoder().decode(EndpointFile.self, from: data),
              kill(endpoint.pid, 0) == 0 else { return nil }
        return AntigravityServer(pid: endpoint.pid, httpPort: endpoint.httpPort, csrfToken: endpoint.csrfToken)
    }

    static func runningServer() -> AntigravityServer? {
        endpointFiles().lazy.compactMap(server(in:)).first
    }

    static func startSharedServer(executable: URL) throws -> AntigravityServer {
        _ = try AntigravityCLI.capture(executable: executable, arguments: ["server", "start"],
                                       timeout: AntigravityCLI.timeout)
        let deadline = Date().addingTimeInterval(startWait)
        while Date() < deadline {
            if let server = runningServer() { return server }
            usleep(200_000)
        }
        throw AntigravityUserStatusError.serverDidNotStart
    }

    static func stopSharedServer(executable: URL) throws {
        _ = try AntigravityCLI.capture(executable: executable, arguments: ["server", "stop"],
                                       timeout: AntigravityCLI.timeout)
    }

    static func request(for server: AntigravityServer) -> URLRequest {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(server.httpPort)\(path)")!)
        request.httpMethod = "POST"
        request.timeoutInterval = requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue(server.csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")
        request.httpBody = Data(#"{"metadata":{"ideName":"antigravity","locale":"en"}}"#.utf8)
        return request
    }

    static func planName(from data: Data) throws -> String {
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let name = response.userStatus?.planStatus?.planInfo?.planName?
            .trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            throw AntigravityUserStatusError.noPlanName
        }
        return name
    }

    static func planName(from server: AntigravityServer) async throws -> String {
        let (data, response) = try await URLSession.shared.data(for: request(for: server))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AntigravityUserStatusError.badResponse(status) }
        return try planName(from: data)
    }
}
