import SwiftUI
import Testing
@testable import ClaudeNotch

@Suite struct CodexLoaderMotionTests {
    @Test func everyHalfTurnEndsOnAMultipleOf180Degrees() {
        for segment in 0..<4 {
            let time = Double(segment) * CodexLoaderMotion.halfTurn
            let degrees = CodexLoaderMotion.rotation(at: time, urgency: 0).degrees
            #expect(abs(degrees.truncatingRemainder(dividingBy: 180)) < 0.0001)
        }
    }

    @Test func turnsCounterClockwiseAndIsHalfwayAtTheMiddleOfAHalfTurn() {
        let middle = CodexLoaderMotion.rotation(at: CodexLoaderMotion.halfTurn / 2, urgency: 0).degrees
        #expect(abs(middle + 90) < 0.5)
        let early = CodexLoaderMotion.rotation(at: CodexLoaderMotion.halfTurn * 0.1, urgency: 0).degrees
        #expect(early < 0)
        #expect(early > -18)
    }

    @Test func urgencyShortensTheHalfTurn() {
        #expect(CodexLoaderMotion.speed(urgency: 0) == 1)
        #expect(CodexLoaderMotion.speed(urgency: 1) == 2.2)
        #expect(CodexLoaderMotion.speed(urgency: 5) == 2.2)
        let fast = CodexLoaderMotion.rotation(at: CodexLoaderMotion.halfTurn / 2 / 2.2, urgency: 1).degrees
        #expect(abs(fast + 90) < 0.5)
    }

    @Test func cursorBlinksEveryThirdOfASecond() {
        #expect(CodexLoaderMotion.cursorVisible(at: 0))
        #expect(CodexLoaderMotion.cursorVisible(at: 0.3))
        #expect(!CodexLoaderMotion.cursorVisible(at: 0.4))
        #expect(!CodexLoaderMotion.cursorVisible(at: 0.65))
        #expect(CodexLoaderMotion.cursorVisible(at: 0.7))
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
