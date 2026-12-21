import SwiftUI

/// The island outline.
///
/// Attached style (Macs with a notch, or "attached" on Macs without one): flush with the
/// top edge, small concave "ears" at the top corners and rounded bottom corners, like the
/// MacBook notch. Floating style: a rounded rectangle or capsule, like the iPhone island.
struct IslandShape: Shape {
    var earRadius: CGFloat
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(earRadius, AnimatablePair(topRadius, bottomRadius)) }
        set {
            earRadius = newValue.first
            topRadius = newValue.second.first
            bottomRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        // Circle approximation constant for cubic Bézier corners.
        let k: CGFloat = 0.5523
        let ear = max(0, min(earRadius, rect.width / 4, rect.height / 2))
        let body = rect.insetBy(dx: ear, dy: 0)
        let limit = max(0, min(body.width / 2, body.height / 2))
        let bottom = max(0, min(bottomRadius, limit))
        var path = Path()

        if ear > 0.01 {
            // Left ear, curving from the screen edge into the left side.
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: body.minX, y: rect.minY + ear),
                control: CGPoint(x: body.minX, y: rect.minY)
            )
            path.addLine(to: CGPoint(x: body.minX, y: body.maxY - bottom))
            // Bottom-left corner.
            path.addCurve(
                to: CGPoint(x: body.minX + bottom, y: body.maxY),
                control1: CGPoint(x: body.minX, y: body.maxY - bottom + k * bottom),
                control2: CGPoint(x: body.minX + bottom - k * bottom, y: body.maxY)
            )
            path.addLine(to: CGPoint(x: body.maxX - bottom, y: body.maxY))
            // Bottom-right corner.
            path.addCurve(
                to: CGPoint(x: body.maxX, y: body.maxY - bottom),
                control1: CGPoint(x: body.maxX - bottom + k * bottom, y: body.maxY),
                control2: CGPoint(x: body.maxX, y: body.maxY - bottom + k * bottom)
            )
            path.addLine(to: CGPoint(x: body.maxX, y: rect.minY + ear))
            // Right ear.
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.minY),
                control: CGPoint(x: body.maxX, y: rect.minY)
            )
            path.closeSubpath()
            return path
        }

        let top = max(0, min(topRadius, limit))
        path.move(to: CGPoint(x: body.minX + top, y: body.minY))
        path.addLine(to: CGPoint(x: body.maxX - top, y: body.minY))
        // Top-right corner.
        path.addCurve(
            to: CGPoint(x: body.maxX, y: body.minY + top),
            control1: CGPoint(x: body.maxX - top + k * top, y: body.minY),
            control2: CGPoint(x: body.maxX, y: body.minY + top - k * top)
        )
        path.addLine(to: CGPoint(x: body.maxX, y: body.maxY - bottom))
        // Bottom-right corner.
        path.addCurve(
            to: CGPoint(x: body.maxX - bottom, y: body.maxY),
            control1: CGPoint(x: body.maxX, y: body.maxY - bottom + k * bottom),
            control2: CGPoint(x: body.maxX - bottom + k * bottom, y: body.maxY)
        )
        path.addLine(to: CGPoint(x: body.minX + bottom, y: body.maxY))
        // Bottom-left corner.
        path.addCurve(
            to: CGPoint(x: body.minX, y: body.maxY - bottom),
            control1: CGPoint(x: body.minX + bottom - k * bottom, y: body.maxY),
            control2: CGPoint(x: body.minX, y: body.maxY - bottom + k * bottom)
        )
        path.addLine(to: CGPoint(x: body.minX, y: body.minY + top))
        // Top-left corner.
        path.addCurve(
            to: CGPoint(x: body.minX + top, y: body.minY),
            control1: CGPoint(x: body.minX, y: body.minY + top - k * top),
            control2: CGPoint(x: body.minX + top - k * top, y: body.minY)
        )
        path.closeSubpath()
        return path
    }
}
