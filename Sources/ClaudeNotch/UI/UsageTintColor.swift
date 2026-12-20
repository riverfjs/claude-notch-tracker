import SwiftUI

extension UsageTint {
    func color(isDark: Bool) -> Color {
        switch self {
        case .ok: isDark ? Color(red: 0.36, green: 0.80, blue: 0.48) : Color(red: 0.14, green: 0.58, blue: 0.30)
        case .warn: isDark ? Color(red: 0.96, green: 0.70, blue: 0.20) : Color(red: 0.82, green: 0.50, blue: 0.04)
        case .critical: isDark ? Color(red: 0.92, green: 0.34, blue: 0.34) : Color(red: 0.85, green: 0.22, blue: 0.22)
        }
    }
}
