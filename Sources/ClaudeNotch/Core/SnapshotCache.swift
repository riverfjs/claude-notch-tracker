import Foundation

/// Lightweight stale-while-revalidate snapshot cache stored in `~/Library/Caches/ClaudeNotch/`.
/// Stores only display snapshots and usage limits — never cookies, tokens, or API keys.
enum SnapshotCache {
    struct Payload: Codable, Sendable {
        static let currentSchemaVersion = 1

        var schemaVersion: Int = currentSchemaVersion
        var claudeLimits: ClaudeLimits?
        var codex: ProviderUsageSnapshot?
        var antigravity: ProviderUsageSnapshot?
        var deepseek: ProviderUsageSnapshot?
        var opencodeGo: ProviderUsageSnapshot?
    }

    static func defaultURL() -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ClaudeNotch/snapshots-v1.json")
    }

    /// Reads the cached payload synchronously at launch. Degrades cleanly to `nil` on missing,
    /// corrupt, or schema-mismatched files.
    static func load(from url: URL? = defaultURL()) -> Payload? {
        guard let url,
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              payload.schemaVersion == Payload.currentSchemaVersion
        else { return nil }
        return payload
    }

    private static let writeQueue = DispatchQueue(label: "snapshot-cache-writer", qos: .utility)

    /// Writes the payload atomically, creating parent directories if missing.
    static func save(_ payload: Payload, to url: URL? = defaultURL()) {
        guard let url else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var stamped = payload
        stamped.schemaVersion = Payload.currentSchemaVersion
        guard let data = try? JSONEncoder().encode(stamped) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Serializes background atomic writes on a dedicated utility queue so overlapping updates
    /// never commit out of order (e.g. a stale write resurrecting cleared credentials state).
    static func enqueueSave(_ payload: Payload, to url: URL? = defaultURL()) {
        writeQueue.async {
            save(payload, to: url)
        }
    }
}
