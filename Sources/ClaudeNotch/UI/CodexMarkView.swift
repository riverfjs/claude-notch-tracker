import SwiftUI

enum CodexMarkGeometry {
    static let lobeRadius: CGFloat = 6.105 / 24
    static let lobeCount = 6
    static let firstLobeAngle: Double = -105
    static let lineWidth: CGFloat = 0.072
    static let chevron: [CGPoint] = [
        CGPoint(x: 6.5455 / 24, y: 8.728 / 24),
        CGPoint(x: 8.38 / 24, y: 12.12 / 24),
        CGPoint(x: 6.545 / 24, y: 15.394 / 24),
    ]
    static let cursor: [CGPoint] = [
        CGPoint(x: 12.728 / 24, y: 15.395 / 24),
        CGPoint(x: 17.576 / 24, y: 15.395 / 24),
    ]
}

enum CodexLoaderMotion {
    static let halfTurn: TimeInterval = 3
    static let blinkPeriod: TimeInterval = 2.0 / 3
    static let easing = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.75, y: 0),
                                         endControlPoint: UnitPoint(x: 0.25, y: 1))

    static func speed(urgency: Double) -> Double {
        1 + min(1, max(0, urgency)) * 1.2
    }

    static func rotation(at time: TimeInterval, urgency: Double) -> Angle {
        let turns = time * speed(urgency: urgency) / halfTurn
        let segment = turns.rounded(.down)
        let eased = easing.value(at: turns - segment)
        return .degrees(-((segment + eased) * 180).truncatingRemainder(dividingBy: 360))
    }

    static func cursorVisible(at time: TimeInterval) -> Bool {
        time.truncatingRemainder(dividingBy: blinkPeriod) < blinkPeriod / 2
    }
}

struct CodexBlossom: Shape {
    var strokeWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let ring = size * CodexMarkGeometry.lobeRadius
        let radius = ring - strokeWidth / 2
        let step = 360 / Double(CodexMarkGeometry.lobeCount)
        let reach = ring * cos(.pi / Double(CodexMarkGeometry.lobeCount))
            + sqrt(radius * radius - pow(ring * sin(.pi / Double(CodexMarkGeometry.lobeCount)), 2))
        func junction(_ degrees: Double) -> CGPoint {
            let a = degrees * .pi / 180
            return CGPoint(x: center.x + reach * cos(a), y: center.y + reach * sin(a))
        }
        var path = Path()
        for index in 0..<CodexMarkGeometry.lobeCount {
            let lobe = CodexMarkGeometry.firstLobeAngle + Double(index) * step
            let a = lobe * .pi / 180
            let lobeCenter = CGPoint(x: center.x + ring * cos(a), y: center.y + ring * sin(a))
            let start = junction(lobe - step / 2)
            let end = junction(lobe + step / 2)
            let from = atan2(start.y - lobeCenter.y, start.x - lobeCenter.x)
            var to = atan2(end.y - lobeCenter.y, end.x - lobeCenter.x)
            if to <= from { to += 2 * .pi }
            if index == 0 { path.move(to: start) }
            path.addArc(center: lobeCenter, radius: radius, startAngle: .radians(from), endAngle: .radians(to),
                        clockwise: false)
        }
        path.closeSubpath()
        return path
    }
}

struct CodexStroke: Shape {
    let points: [CGPoint]

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - size / 2, y: rect.midY - size / 2)
        var path = Path()
        path.addLines(points.map { CGPoint(x: origin.x + $0.x * size, y: origin.y + $0.y * size) })
        return path
    }
}

struct CodexMarkView: View {
    var active: Bool
    var urgency: Double

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, geo.size.height) * CodexMarkGeometry.lineWidth
            let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { timeline in
                let time = timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    CodexBlossom(strokeWidth: width)
                        .stroke(Color.primary, style: style)
                        .rotationEffect(active ? CodexLoaderMotion.rotation(at: time, urgency: urgency) : .zero)
                    CodexStroke(points: CodexMarkGeometry.chevron)
                        .stroke(Color.primary, style: style)
                    CodexStroke(points: CodexMarkGeometry.cursor)
                        .stroke(Color.primary, style: style)
                        .opacity(!active || CodexLoaderMotion.cursorVisible(at: time) ? 1 : 0)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
