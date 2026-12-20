import SwiftUI

enum CodexIconStyle: String, CaseIterable, Identifiable, Sendable {
    case random
    case spin
    case hello

    var id: String { rawValue }

    init(persisted raw: String?) {
        self = raw.flatMap(Self.init(rawValue:)) ?? .random
    }

    var shortName: String {
        switch self {
        case .random: "Random"
        case .spin: "Spin"
        case .hello: "Hello"
        }
    }
}

enum CodexMarkAnimation: CaseIterable, Sendable {
    case spin
    case hello
}

enum CodexMarkGeometry {
    static let lobeRadius: CGFloat = 6.105 / 24
    static let lobeCount = 6
    static let firstLobeAngle: Double = -105
    static let lineWidth: CGFloat = 0.072
    static let compCenter: Double = 250
    static let compScale: Double = 1.165 / 500
    static let chevron: [CGPoint] = [
        CGPoint(x: 6.5455 / 24, y: 8.728 / 24),
        CGPoint(x: 8.38 / 24, y: 12.12 / 24),
        CGPoint(x: 6.545 / 24, y: 15.394 / 24),
    ]
    static let cursor: [CGPoint] = [
        CGPoint(x: 12.728 / 24, y: 15.395 / 24),
        CGPoint(x: 17.576 / 24, y: 15.395 / 24),
    ]
    static let caret: [CGPoint] = [CGPoint(x: 49, y: 14), CGPoint(x: 1, y: -14), CGPoint(x: -49, y: 14)]
    static let bar: [CGPoint] = [CGPoint(x: 34, y: 0), CGPoint(x: -34, y: 0)]
}

struct CodexGlyph: Equatable, Sendable {
    enum Kind: Sendable {
        case caret
        case bar
    }

    let kind: Kind
    let x: Double
    let y: Double
    let rotation: Double
    let flipped: Bool

    var points: [CGPoint] {
        let radians = rotation * .pi / 180
        let base = kind == .caret ? CodexMarkGeometry.caret : CodexMarkGeometry.bar
        return base.map { point in
            let px = Double(point.x)
            let py = flipped ? -Double(point.y) : Double(point.y)
            let cx = x + px * cos(radians) - py * sin(radians)
            let cy = y + px * sin(radians) + py * cos(radians)
            return CGPoint(x: 0.5 + (cx - CodexMarkGeometry.compCenter) * CodexMarkGeometry.compScale,
                           y: 0.5 + (cy - CodexMarkGeometry.compCenter) * CodexMarkGeometry.compScale)
        }
    }
}

struct CodexGlyphStep: Sendable {
    let start: Double
    let end: Double
    let symbols: [CodexGlyph]
}

struct CodexRotationKey: Sendable {
    let frame: Double
    let degrees: Double
    let outTangent: UnitPoint?
    let inTangent: UnitPoint?
}

enum CodexGlyphState: Equatable, Sendable {
    case prompt(cursorVisible: Bool)
    case symbols([CodexGlyph])
}

enum CodexMarkMotion {
    static let framesPerSecond: Double = 60
    static let cycleFrames: Double = 720
    static let blinkFrames: Double = 20
    static let halfTurnFrames: Double = 180
    static let spinEasing = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.75, y: 0),
                                             endControlPoint: UnitPoint(x: 0.25, y: 1))
    static let helloPrompts: [(start: Double, end: Double, blinkOrigin: Double)] = [
        (0, 80, 0), (121, 251, 121), (292, 420, 292), (461, 591, 461), (632, 720, 600),
    ]

    static func speed(urgency: Double) -> Double {
        1 + min(1, max(0, urgency)) * 1.2
    }

    static func position(at time: TimeInterval, urgency: Double) -> (cycle: Int, frame: Double) {
        let frames = time * speed(urgency: urgency) * framesPerSecond
        let cycle = (frames / cycleFrames).rounded(.down)
        return (Int(cycle), frames - cycle * cycleFrames)
    }

    static func animation(forCycle cycle: Int, style: CodexIconStyle) -> CodexMarkAnimation {
        switch style {
        case .spin: return .spin
        case .hello: return .hello
        case .random:
            var mixed = UInt64(bitPattern: Int64(cycle)) &* 0x9E37_79B9_7F4A_7C15
            mixed ^= mixed >> 29
            mixed = mixed &* 0xBF58_476D_1CE4_E5B9
            mixed ^= mixed >> 32
            return mixed & 1 == 0 ? .spin : .hello
        }
    }

    static func rotation(_ animation: CodexMarkAnimation, frame: Double) -> Angle {
        switch animation {
        case .spin:
            let turns = frame / halfTurnFrames
            let segment = turns.rounded(.down)
            return .degrees(-(segment + spinEasing.value(at: turns - segment)) * 180)
        case .hello:
            return .degrees(helloRotation(frame: frame))
        }
    }

    static func glyphs(_ animation: CodexMarkAnimation, frame: Double) -> CodexGlyphState {
        switch animation {
        case .spin:
            return .prompt(cursorVisible: blinkOn(frame))
        case .hello:
            if let step = helloSteps.first(where: { frame >= $0.start && frame < $0.end }) {
                return .symbols(step.symbols)
            }
            guard let prompt = helloPrompts.first(where: { frame >= $0.start && frame < $0.end }) else {
                preconditionFailure("hello frame \(frame) falls outside every step")
            }
            return .prompt(cursorVisible: blinkOn(frame - prompt.blinkOrigin))
        }
    }

    private static func blinkOn(_ elapsed: Double) -> Bool {
        Int((elapsed / blinkFrames).rounded(.down)) % 2 == 0
    }

    private static func helloRotation(frame: Double) -> Double {
        guard let index = helloRotationKeys.lastIndex(where: { $0.frame <= frame }),
              index + 1 < helloRotationKeys.count else {
            return helloRotationKeys[helloRotationKeys.count - 1].degrees
        }
        let from = helloRotationKeys[index]
        let to = helloRotationKeys[index + 1]
        guard let outTangent = from.outTangent, let inTangent = from.inTangent else {
            preconditionFailure("hello rotation key at \(from.frame) has no easing")
        }
        let progress = (frame - from.frame) / (to.frame - from.frame)
        let eased = UnitCurve.bezier(startControlPoint: outTangent, endControlPoint: inTangent).value(at: progress)
        return from.degrees + (to.degrees - from.degrees) * eased
    }

    static let helloRotationKeys: [CodexRotationKey] = [
        CodexRotationKey(frame: -15, degrees: 0, outTangent: UnitPoint(x: 0.02, y: 0), inTangent: UnitPoint(x: 0.71, y: 0.687)),
        CodexRotationKey(frame: 15, degrees: -2, outTangent: UnitPoint(x: 0.757, y: 0.115), inTangent: UnitPoint(x: 0.291, y: 0.832)),
        CodexRotationKey(frame: 179.999, degrees: -88, outTangent: UnitPoint(x: 0.176, y: 0.163), inTangent: UnitPoint(x: 0.824, y: 0.884)),
        CodexRotationKey(frame: 209.998, degrees: -92, outTangent: UnitPoint(x: 0.745, y: 0.107), inTangent: UnitPoint(x: 0.292, y: 0.822)),
        CodexRotationKey(frame: 349.997, degrees: -178, outTangent: UnitPoint(x: 0.171, y: 0.184), inTangent: UnitPoint(x: 0.842, y: 0.85)),
        CodexRotationKey(frame: 379.997, degrees: -182, outTangent: UnitPoint(x: 0.756, y: 0.123), inTangent: UnitPoint(x: 0.292, y: 0.896)),
        CodexRotationKey(frame: 519.996, degrees: -268, outTangent: UnitPoint(x: 0.189, y: 0.18), inTangent: UnitPoint(x: 0.832, y: 0.83)),
        CodexRotationKey(frame: 549.996, degrees: -272, outTangent: UnitPoint(x: 0.747, y: 0.158), inTangent: UnitPoint(x: 0.291, y: 0.936)),
        CodexRotationKey(frame: 704.995, degrees: -360, outTangent: UnitPoint(x: 0.15, y: 0.217), inTangent: UnitPoint(x: 0.603, y: 0.811)),
        CodexRotationKey(frame: 719.994, degrees: -360.7, outTangent: nil, inTangent: nil),
    ]

    static let helloSteps: [CodexGlyphStep] = [
        CodexGlyphStep(start: 80, end: 89, symbols: [
            CodexGlyph(kind: .bar, x: 200.422, y: 275.768, rotation: 180, flipped: false),
            CodexGlyph(kind: .bar, x: 200.422, y: 235.768, rotation: 180, flipped: false),
            CodexGlyph(kind: .caret, x: 307.52, y: 250.557, rotation: 90, flipped: true),
        ]),
        CodexGlyphStep(start: 89, end: 97, symbols: [
            CodexGlyph(kind: .bar, x: 184.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .caret, x: 307.52, y: 250.557, rotation: -90, flipped: false),
        ]),
        CodexGlyphStep(start: 97, end: 103, symbols: [
            CodexGlyph(kind: .caret, x: 207.52, y: 250.557, rotation: 0, flipped: false),
            CodexGlyph(kind: .bar, x: 336.422, y: 251.768, rotation: 90, flipped: false),
        ]),
        CodexGlyphStep(start: 103, end: 109, symbols: [
            CodexGlyph(kind: .bar, x: 192.422, y: 291.768, rotation: 0, flipped: false),
            CodexGlyph(kind: .caret, x: 303.52, y: 234.557, rotation: 180, flipped: false),
        ]),
        CodexGlyphStep(start: 109, end: 115, symbols: [
            CodexGlyph(kind: .bar, x: 172.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .caret, x: 303.52, y: 246.557, rotation: 0, flipped: false),
        ]),
        CodexGlyphStep(start: 115, end: 121, symbols: [
            CodexGlyph(kind: .bar, x: 200.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .bar, x: 200.422, y: 251.768, rotation: 0, flipped: false),
            CodexGlyph(kind: .bar, x: 324.422, y: 251.768, rotation: 90, flipped: false),
        ]),
        CodexGlyphStep(start: 251, end: 260, symbols: [
            CodexGlyph(kind: .caret, x: 199.52, y: 226.557, rotation: 0, flipped: false),
            CodexGlyph(kind: .bar, x: 316.422, y: 283.768, rotation: 180, flipped: false),
        ]),
        CodexGlyphStep(start: 260, end: 268, symbols: [
            CodexGlyph(kind: .bar, x: 184.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .caret, x: 307.52, y: 250.557, rotation: -90, flipped: false),
        ]),
        CodexGlyphStep(start: 268, end: 274, symbols: [
            CodexGlyph(kind: .bar, x: 184.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .bar, x: 326.422, y: 251.768, rotation: 90, flipped: false),
        ]),
        CodexGlyphStep(start: 274, end: 280, symbols: [
            CodexGlyph(kind: .caret, x: 207.52, y: 250.557, rotation: -90, flipped: true),
            CodexGlyph(kind: .bar, x: 312.422, y: 275.768, rotation: 180, flipped: false),
            CodexGlyph(kind: .bar, x: 312.422, y: 235.768, rotation: 180, flipped: false),
        ]),
        CodexGlyphStep(start: 280, end: 286, symbols: [
            CodexGlyph(kind: .caret, x: 179.52, y: 250.557, rotation: 90, flipped: true),
            CodexGlyph(kind: .bar, x: 252.422, y: 249.768, rotation: -65, flipped: false),
            CodexGlyph(kind: .caret, x: 323.52, y: 250.557, rotation: 90, flipped: false),
        ]),
        CodexGlyphStep(start: 286, end: 292, symbols: [
            CodexGlyph(kind: .bar, x: 172.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .caret, x: 303.52, y: 246.557, rotation: 0, flipped: false),
        ]),
        CodexGlyphStep(start: 420, end: 429, symbols: [
            CodexGlyph(kind: .bar, x: 172.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .bar, x: 296.422, y: 299.768, rotation: 0, flipped: false),
            CodexGlyph(kind: .bar, x: 296.422, y: 251.768, rotation: 0, flipped: false),
        ]),
        CodexGlyphStep(start: 429, end: 437, symbols: [
            CodexGlyph(kind: .caret, x: 191.52, y: 250.557, rotation: 90, flipped: false),
            CodexGlyph(kind: .bar, x: 326.422, y: 251.768, rotation: 90, flipped: false),
        ]),
        CodexGlyphStep(start: 437, end: 443, symbols: [
            CodexGlyph(kind: .bar, x: 252.422, y: 275.768, rotation: 180, flipped: false),
            CodexGlyph(kind: .bar, x: 252.422, y: 235.768, rotation: 180, flipped: false),
        ]),
        CodexGlyphStep(start: 443, end: 449, symbols: [
            CodexGlyph(kind: .caret, x: 191.52, y: 250.557, rotation: 90, flipped: false),
            CodexGlyph(kind: .caret, x: 315.52, y: 250.557, rotation: 90, flipped: true),
        ]),
        CodexGlyphStep(start: 449, end: 455, symbols: [
            CodexGlyph(kind: .caret, x: 179.52, y: 250.557, rotation: 90, flipped: true),
            CodexGlyph(kind: .bar, x: 252.422, y: 249.768, rotation: -65, flipped: false),
            CodexGlyph(kind: .caret, x: 323.52, y: 250.557, rotation: 90, flipped: false),
        ]),
        CodexGlyphStep(start: 455, end: 461, symbols: [
            CodexGlyph(kind: .bar, x: 192.422, y: 291.768, rotation: 0, flipped: false),
            CodexGlyph(kind: .caret, x: 303.52, y: 234.557, rotation: 180, flipped: false),
        ]),
        CodexGlyphStep(start: 591, end: 600, symbols: [
            CodexGlyph(kind: .caret, x: 199.52, y: 226.557, rotation: 0, flipped: false),
            CodexGlyph(kind: .bar, x: 316.422, y: 283.768, rotation: 180, flipped: false),
        ]),
        CodexGlyphStep(start: 600, end: 608, symbols: [
            CodexGlyph(kind: .bar, x: 184.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .caret, x: 307.52, y: 250.557, rotation: -90, flipped: false),
        ]),
        CodexGlyphStep(start: 608, end: 614, symbols: [
            CodexGlyph(kind: .bar, x: 184.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .bar, x: 326.422, y: 251.768, rotation: 90, flipped: false),
        ]),
        CodexGlyphStep(start: 614, end: 620, symbols: [
            CodexGlyph(kind: .caret, x: 207.52, y: 250.557, rotation: -90, flipped: true),
            CodexGlyph(kind: .bar, x: 312.422, y: 275.768, rotation: 180, flipped: false),
            CodexGlyph(kind: .bar, x: 312.422, y: 235.768, rotation: 180, flipped: false),
        ]),
        CodexGlyphStep(start: 620, end: 626, symbols: [
            CodexGlyph(kind: .caret, x: 179.52, y: 250.557, rotation: 90, flipped: true),
            CodexGlyph(kind: .caret, x: 323.52, y: 250.557, rotation: 90, flipped: false),
        ]),
        CodexGlyphStep(start: 626, end: 632, symbols: [
            CodexGlyph(kind: .bar, x: 172.422, y: 251.768, rotation: 90, flipped: false),
            CodexGlyph(kind: .caret, x: 311.52, y: 250.557, rotation: -90, flipped: false),
        ]),
    ]
}

struct CodexBlossom: Shape {
    var strokeWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let ring = size * CodexMarkGeometry.lobeRadius
        let radius = ring - strokeWidth / 2
        let step = 360 / Double(CodexMarkGeometry.lobeCount)
        let half = Double.pi / Double(CodexMarkGeometry.lobeCount)
        let reach = ring * cos(half) + sqrt(radius * radius - pow(ring * sin(half), 2))
        func junction(_ degrees: Double) -> CGPoint {
            let angle = degrees * .pi / 180
            return CGPoint(x: center.x + reach * cos(angle), y: center.y + reach * sin(angle))
        }
        var path = Path()
        for index in 0..<CodexMarkGeometry.lobeCount {
            let lobe = CodexMarkGeometry.firstLobeAngle + Double(index) * step
            let angle = lobe * .pi / 180
            let lobeCenter = CGPoint(x: center.x + ring * cos(angle), y: center.y + ring * sin(angle))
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

struct CodexStrokes: Shape {
    let lines: [[CGPoint]]

    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let origin = CGPoint(x: rect.midX - size / 2, y: rect.midY - size / 2)
        var path = Path()
        for line in lines {
            path.addLines(line.map { CGPoint(x: origin.x + $0.x * size, y: origin.y + $0.y * size) })
        }
        return path
    }
}

struct CodexMarkView: View {
    var active: Bool
    var urgency: Double
    var style: CodexIconStyle

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !active)) { timeline in
            let position = CodexMarkMotion.position(at: timeline.date.timeIntervalSinceReferenceDate, urgency: urgency)
            CodexMarkFrame(animation: CodexMarkMotion.animation(forCycle: position.cycle, style: style),
                           frame: position.frame, active: active)
        }
    }

}

struct CodexMarkFrame: View {
    let animation: CodexMarkAnimation
    let frame: Double
    var active = true

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width, geo.size.height) * CodexMarkGeometry.lineWidth
            let stroke = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
            let state = active ? CodexMarkMotion.glyphs(animation, frame: frame) : .prompt(cursorVisible: true)
            ZStack {
                CodexBlossom(strokeWidth: width)
                    .stroke(Color.primary, style: stroke)
                    .rotationEffect(active ? CodexMarkMotion.rotation(animation, frame: frame) : .zero)
                CodexStrokes(lines: Self.lines(for: state))
                    .stroke(Color.primary, style: stroke)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    static func lines(for state: CodexGlyphState) -> [[CGPoint]] {
        switch state {
        case .prompt(let cursorVisible):
            cursorVisible ? [CodexMarkGeometry.chevron, CodexMarkGeometry.cursor] : [CodexMarkGeometry.chevron]
        case .symbols(let symbols):
            symbols.map(\.points)
        }
    }
}
