import SwiftUI

struct Ring: View {
    var fraction: Double            // 0...1 elapsed
    var state: RingState
    var lineWidth: CGFloat = 4
    var centerSymbol: String? = nil
    var showTrackTint: Bool = true

    @Environment(\.colorScheme) private var colorScheme

    private var color: Color {
        state.tint.color(isDark: colorScheme == .dark)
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

extension RingState {
    var tint: UsageTint {
        switch self {
        case .ok: .ok
        case .warn: .warn
        case .critical: .critical
        }
    }
}

struct PillRingGeometry: Equatable {
    let diameter: CGFloat
    let lineWidth: CGFloat
    let gap: CGFloat

    init(count: Int) {
        precondition((1...PillRings.maxRings).contains(count), "no ring geometry for \(count) rings")
        switch count {
        case 1: (diameter, lineWidth, gap) = (16, 2.4, 0)
        default: (diameter, lineWidth, gap) = (18, 2.3, 1.1)
        }
    }

    func diameter(ofRing index: Int) -> CGFloat {
        diameter - 2 * CGFloat(index) * (lineWidth + gap)
    }
}

struct PillRings: View {
    nonisolated static let maxRings = 2

    let limits: [UsageLimitMetric]
    let mode: UsageDisplayMode

    nonisolated static func windows(from limits: [UsageLimitMetric]) -> [UsageLimitMetric] {
        guard let lead = limits.first else { return [] }
        return [lead] + (tightest(Array(limits.dropFirst())).map { [$0] } ?? [])
    }

    nonisolated static func tightest(_ limits: [UsageLimitMetric]) -> UsageLimitMetric? {
        let read = limits.filter { $0.usedFraction != nil }
        guard let first = read.first else { return limits.first }
        return read.dropFirst().reduce(first) { best, next in
            (next.usedFraction ?? 0) > (best.usedFraction ?? 0) ? next : best
        }
    }

    var body: some View {
        let windows = Self.windows(from: limits)
        let geometry = PillRingGeometry(count: max(1, windows.count))
        ZStack {
            if windows.isEmpty {
                Ring(fraction: 0, state: .ok, lineWidth: geometry.lineWidth, showTrackTint: false)
            }
            ForEach(Array(windows.enumerated()), id: \.element.id) { index, window in
                ring(for: window, lineWidth: geometry.lineWidth)
                    .frame(width: geometry.diameter(ofRing: index), height: geometry.diameter(ofRing: index))
            }
        }
        .frame(width: geometry.diameter, height: geometry.diameter)
        .animation(.easeInOut(duration: 0.3), value: windows)
    }

    @ViewBuilder private func ring(for window: UsageLimitMetric, lineWidth: CGFloat) -> some View {
        if let used = window.usedFraction {
            Ring(fraction: displayFraction(forUsed: used, mode: mode),
                 state: ringState(forUsed: used, mode: mode),
                 lineWidth: lineWidth)
        } else {
            Ring(fraction: 0, state: .ok, lineWidth: lineWidth, showTrackTint: false)
        }
    }
}
