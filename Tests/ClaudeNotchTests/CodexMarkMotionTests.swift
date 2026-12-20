import SwiftUI
import Testing
@testable import ClaudeNotch

@Suite struct CodexMarkMotionTests {
    @Test func spinEndsEveryHalfTurnOnAMultipleOf180Degrees() {
        for segment in 0..<4 {
            let degrees = CodexMarkMotion.rotation(.spin, frame: Double(segment) * 180).degrees
            #expect(abs(degrees.truncatingRemainder(dividingBy: 180)) < 0.0001)
        }
        #expect(abs(CodexMarkMotion.rotation(.spin, frame: 90).degrees + 90) < 0.5)
        let early = CodexMarkMotion.rotation(.spin, frame: 18).degrees
        #expect(early < 0 && early > -18)
    }

    @Test func spinBlinksTheCursorEveryTwentyFrames() {
        #expect(CodexMarkMotion.glyphs(.spin, frame: 5) == .prompt(cursorVisible: true))
        #expect(CodexMarkMotion.glyphs(.spin, frame: 25) == .prompt(cursorVisible: false))
        #expect(CodexMarkMotion.glyphs(.spin, frame: 45) == .prompt(cursorVisible: true))
    }

    @Test func helloTurnsAQuarterAtATimeWithANudge() {
        #expect(abs(CodexMarkMotion.rotation(.hello, frame: 179.999).degrees + 88) < 0.01)
        #expect(abs(CodexMarkMotion.rotation(.hello, frame: 349.997).degrees + 178) < 0.01)
        #expect(abs(CodexMarkMotion.rotation(.hello, frame: 704.995).degrees + 360) < 0.01)
        let start = CodexMarkMotion.rotation(.hello, frame: 0).degrees
        let end = CodexMarkMotion.rotation(.hello, frame: 719.99).degrees + 360
        #expect(abs(start - end) < 1)
    }

    @Test func helloTypesSymbolsBetweenPrompts() {
        guard case .symbols(let first) = CodexMarkMotion.glyphs(.hello, frame: 85) else {
            Issue.record("expected symbols at frame 85")
            return
        }
        #expect(first.count == 3)
        #expect(CodexMarkMotion.glyphs(.hello, frame: 125) == .prompt(cursorVisible: true))
        #expect(CodexMarkMotion.glyphs(.hello, frame: 145) == .prompt(cursorVisible: false))
        #expect(CodexMarkMotion.glyphs(.hello, frame: 635) == .prompt(cursorVisible: false))
        #expect(CodexMarkMotion.glyphs(.hello, frame: 645) == .prompt(cursorVisible: true))
        for frame in stride(from: 0.0, to: 720, by: 0.5) {
            _ = CodexMarkMotion.glyphs(.hello, frame: frame)
        }
    }

    @Test func everySymbolStaysInsideTheMark() {
        for step in CodexMarkMotion.helloSteps {
            for symbol in step.symbols {
                for point in symbol.points {
                    #expect(point.x > 0.1 && point.x < 0.9 && point.y > 0.1 && point.y < 0.9)
                }
            }
        }
    }

    @Test func randomMixesBothAndFixedStylesStayPut() {
        let picks = Set((0..<64).map { CodexMarkMotion.animation(forCycle: $0, style: .random) })
        #expect(picks == [.spin, .hello])
        #expect(CodexMarkMotion.animation(forCycle: 7, style: .random) == CodexMarkMotion.animation(forCycle: 7, style: .random))
        #expect((0..<16).allSatisfy { CodexMarkMotion.animation(forCycle: $0, style: .spin) == .spin })
        #expect((0..<16).allSatisfy { CodexMarkMotion.animation(forCycle: $0, style: .hello) == .hello })
    }

    @Test func urgencyRunsTheTimelineFaster() {
        #expect(CodexMarkMotion.speed(urgency: 0) == 1)
        #expect(CodexMarkMotion.speed(urgency: 1) == 2.2)
        #expect(CodexMarkMotion.speed(urgency: 3) == 2.2)
        let calm = CodexMarkMotion.position(at: 13, urgency: 0)
        #expect(calm.cycle == 1 && abs(calm.frame - 60) < 0.001)
        let urgent = CodexMarkMotion.position(at: 13, urgency: 1)
        #expect(urgent.cycle == 2)
    }

    @Test func styleSurvivesARoundTrip() {
        for style in CodexIconStyle.allCases {
            #expect(CodexIconStyle(persisted: style.rawValue) == style)
        }
        #expect(CodexIconStyle(persisted: nil) == .random)
        #expect(CodexIconStyle(persisted: "nonsense") == .random)
    }

    @Test func blossomStaysInsideItsFrame() {
        let rect = CGRect(x: 0, y: 0, width: 160, height: 160)
        let width = rect.width * CodexMarkGeometry.lineWidth
        let bounds = CodexBlossom(strokeWidth: width).path(in: rect).boundingRect.insetBy(dx: -width / 2, dy: -width / 2)
        #expect(bounds.minX >= -0.5 && bounds.minY >= -0.5)
        #expect(bounds.maxX <= rect.maxX + 0.5 && bounds.maxY <= rect.maxY + 0.5)
        #expect(bounds.height > rect.height * 0.95)
    }
}
