import SwiftUI

struct NotchShape: Shape {
    static let overshoot: CGFloat = 24

    var topRadius: CGFloat
    var bottomRadius: CGFloat
    var flaresIntoMenuBar = true

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = max(0, min(topRadius, r.height / 2))
        let b = max(0, min(bottomRadius, r.width / 2 - t, r.height - t))
        var p = Path()
        if flaresIntoMenuBar {
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t),
                           control: CGPoint(x: r.minX + t, y: r.minY))
        } else {
            p.move(to: CGPoint(x: r.minX + t, y: r.minY - Self.overshoot))
        }
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY),
                       control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b),
                       control: CGPoint(x: r.maxX - t, y: r.maxY))
        if flaresIntoMenuBar {
            p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY),
                           control: CGPoint(x: r.maxX - t, y: r.minY))
        } else {
            p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY - Self.overshoot))
        }
        p.closeSubpath()
        return p
    }
}

enum IslandMotion {
    static let expand = Animation.spring(response: 0.42, dampingFraction: 0.86)
    static let collapse = Animation.spring(response: 0.34, dampingFraction: 0.94)
    static let resize = Animation.spring(response: 0.38, dampingFraction: 0.9)
    static let content = Animation.easeInOut(duration: 0.22)
    static let pageOut = Animation.easeIn(duration: 0.12)
    static let pageIn = Animation.easeOut(duration: 0.26).delay(0.08)
    static var page: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 6)).animation(pageIn),
            removal: .opacity.animation(pageOut)
        )
    }
    static let settle: Duration = .milliseconds(560)
}
