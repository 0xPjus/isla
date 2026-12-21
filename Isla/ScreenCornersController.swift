import AppKit
import SwiftUI

/// Rounds the bottom corners of the screen to match the rounded top corners, using two tiny
/// click-through windows that sit above everything.
final class ScreenCornersController {
    private var windows: [NSWindow] = []
    private var currentKey = ""

    func update(enabled: Bool, radius: CGFloat, screen: NSScreen?) {
        let frameKey = screen.map { NSStringFromRect($0.frame) } ?? "none"
        let key = "\(enabled)|\(radius)|\(frameKey)"
        guard key != currentKey else { return }
        currentKey = key

        for window in windows {
            window.orderOut(nil)
        }
        windows.removeAll()

        guard enabled, radius > 0, let screen = screen else { return }
        let frame = screen.frame
        let size = NSSize(width: radius, height: radius)
        // Bottom-left, then bottom-right (mirrored).
        let corners: [(origin: NSPoint, mirrored: Bool)] = [
            (origin: NSPoint(x: frame.minX, y: frame.minY), mirrored: false),
            (origin: NSPoint(x: frame.maxX - radius, y: frame.minY), mirrored: true),
        ]
        for corner in corners {
            let window = NSWindow(
                contentRect: NSRect(origin: corner.origin, size: size),
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.isReleasedWhenClosed = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

            let view = NSHostingView(rootView: CornerMaskView(radius: radius, mirrored: corner.mirrored))
            view.frame = NSRect(origin: .zero, size: size)
            window.contentView = view
            window.setFrame(NSRect(origin: corner.origin, size: size), display: true)
            window.orderFrontRegardless()
            windows.append(window)
        }
    }
}

/// Black fill between the square screen corner and a rounded corner.
private struct CornerMaskView: View {
    let radius: CGFloat
    let mirrored: Bool

    var body: some View {
        BottomLeftCornerShape()
            .fill(Color.black)
            .frame(width: radius, height: radius)
            .scaleEffect(x: mirrored ? -1 : 1, y: 1)
    }
}

private struct BottomLeftCornerShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height)
        let k: CGFloat = 0.5523
        var path = Path()
        // The screen's corner is the bottom-left of this rect.
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.minY + r))
        // Quarter circle back to the top-left, centred on the top-right point.
        path.addCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control1: CGPoint(x: rect.minX + r - k * r, y: rect.minY + r),
            control2: CGPoint(x: rect.minX, y: rect.minY + k * r)
        )
        path.closeSubpath()
        return path
    }
}
