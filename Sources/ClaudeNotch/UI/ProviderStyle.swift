import AppKit
import SwiftUI

extension UsageProviderID {
    var accent: Color? {
        switch self {
        case .claude: Color(red: 0.85, green: 0.47, blue: 0.34)
        case .antigravity: Color(red: 0.36, green: 0.56, blue: 1.0)
        case .deepseek: Color(red: 0.30, green: 0.42, blue: 0.99)
        case .codex, .opencodeGo: nil
        }
    }

    var usesTemplateMark: Bool {
        self == .codex || self == .opencodeGo
    }

    var hasIconChoice: Bool {
        self == .claude || self == .codex
    }

    var hasUnitChoice: Bool {
        self == .claude || self == .opencodeGo
    }
}

@MainActor
enum ProviderMarks {
    private static let codex: NSImage? = load("codex")
    private static let antigravity: NSImage? = load("antigravity")
    private static let deepseek: NSImage? = load("deepseek")
    private static let opencodeGo: NSImage? = load("opencodego")

    static func image(for provider: UsageProviderID) -> NSImage? {
        switch provider {
        case .claude: nil
        case .codex: codex
        case .antigravity: antigravity
        case .deepseek: deepseek
        case .opencodeGo: opencodeGo
        }
    }

    private static func load(_ name: String) -> NSImage? {
        if let resourcesURL = Bundle.main.resourceURL,
           let packaged = Bundle(url: resourcesURL.appendingPathComponent("ClaudeNotch_ClaudeNotch.bundle")),
           let url = packaged.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        guard let url = Bundle.module.url(forResource: name, withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }
}

struct ProviderGlyph: View {
    let provider: UsageProviderID
    let size: CGFloat

    var body: some View {
        Group {
            if let image = ProviderMarks.image(for: provider) {
                Image(nsImage: image)
                    .resizable()
                    .renderingMode(provider.usesTemplateMark ? .template : .original)
                    .scaledToFit()
            } else {
                Image(systemName: provider == .claude ? "asterisk" : provider.systemImage)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.bold)
                    .foregroundStyle(provider.accent ?? Color.primary)
            }
        }
        .frame(width: size, height: size)
    }
}
