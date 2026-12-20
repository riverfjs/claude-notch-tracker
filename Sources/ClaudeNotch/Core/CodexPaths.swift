import Foundation

/// Where the Codex CLI lives. Shared so provider detection and the app-server transport agree on
/// what "installed" means, rather than each keeping its own copy of the candidate list.
enum CodexPaths {
    /// The `codex` executable, most likely locations first. Cheap: file existence only, no launch.
    ///
    /// Only ever run with fixed arguments and never through a shell; as with the environment
    /// override, point `CODEX_NOTCH_BINARY` at a trusted binary only.
    static func executable() -> URL? {
        executable(
            environment: ProcessInfo.processInfo.environment,
            home: FileManager.default.homeDirectoryForCurrentUser,
            isExecutable: FileManager.default.isExecutableFile(atPath:),
            daemonExecutables: daemonReleaseExecutables(home: FileManager.default.homeDirectoryForCurrentUser)
        )
    }

    static func executable(
        environment: [String: String],
        home: URL,
        isExecutable: (String) -> Bool,
        daemonExecutables: [String]? = nil
    ) -> URL? {
        let candidates = candidates(
            environment: environment,
            home: home,
            daemonExecutables: daemonExecutables ?? daemonReleaseExecutables(home: home)
        )
        return candidates
            .first(where: isExecutable)
            .map { URL(fileURLWithPath: $0) }
    }

    static func candidates(
        environment: [String: String],
        home: URL,
        daemonExecutables: [String] = []
    ) -> [String] {
        var result: [String] = []
        if let configured = environment["CODEX_NOTCH_BINARY"], !configured.isEmpty {
            result.append(configured)
        }
        result += [
            // Current ChatGPT.app / Codex.app layouts bundle codex-cli under Resources/codex-cli.
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/Applications/ChatGPT.app/Contents/Resources/codex",
            "/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex",
            "/Applications/Codex.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/Applications/Codex.app/Contents/Resources/codex",
            home.appendingPathComponent("Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex").path,
            home.appendingPathComponent("Applications/Codex.app/Contents/Resources/codex-cli/bin/codex").path,
            // GUI app bundles do not inherit ~/.local/bin in PATH.
            home.appendingPathComponent(".local/bin/codex").path,
            "/opt/homebrew/bin/codex",
            "/usr/local/bin/codex",
        ]
        result += daemonExecutables
        if let path = environment["PATH"] {
            result += path.split(separator: ":").map { "\($0)/codex" }
        }
        return result
    }

    /// Daemon releases installed under `~/.codex/packages/app-server-daemon/releases/*`,
    /// sorted newest modification date first.
    static func daemonReleaseExecutables(home: URL) -> [String] {
        let releasesDir = home.appendingPathComponent(".codex/packages/app-server-daemon/releases")
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: releasesDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let sorted = entries.sorted { lhs, rhs in
            let lDate = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            let rDate = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return lDate > rDate
        }
        return sorted.flatMap { release in
            [
                release.appendingPathComponent("bin/codex").path,
                release.appendingPathComponent("CodexCLI.app/Contents/MacOS/codex").path,
            ]
        }
    }
}
