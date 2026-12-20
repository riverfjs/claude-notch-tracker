import SwiftUI

struct Ring: View {
    var fraction: Double            // 0...1 elapsed
    var state: RingState
    var lineWidth: CGFloat = 4
    var centerSymbol: String? = nil
    var showTrackTint: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    private var color: Color {
        let isDark = colorScheme == .dark
        switch state {
        case .ok: return isDark ? Color(red: 0.36, green: 0.80, blue: 0.48) : Color(red: 0.14, green: 0.58, blue: 0.30)
        case .warn: return isDark ? Color(red: 0.96, green: 0.70, blue: 0.20) : Color(red: 0.82, green: 0.50, blue: 0.04)
        case .critical: return isDark ? Color(red: 0.92, green: 0.34, blue: 0.34) : Color(red: 0.85, green: 0.22, blue: 0.22)
        }
    }

    var body: some View {
        let clamped = max(0.001, min(1, fraction))
        let trackColor = showTrackTint
            ? color.opacity(colorScheme == .dark ? 0.26 : 0.29)
            : Color.primary.opacity(0.18)
        ZStack {
            Circle()
                .strokeBorder(trackColor, lineWidth: lineWidth)
            if fraction > 0.001 {
                Circle()
                    .inset(by: lineWidth / 2)
                    .trim(from: 0, to: clamped)
                    .stroke(color, style: .init(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.5), value: fraction)
            }
            if let centerSymbol {
                GeometryReader { geo in
                    let diameter = min(geo.size.width, geo.size.height)
                    Image(systemName: centerSymbol)
                        .font(.system(size: diameter * 0.48, weight: .bold))
                        .foregroundStyle(color)
                        .frame(width: geo.size.width, height: geo.size.height)
                }
            }
        }
    }
}
