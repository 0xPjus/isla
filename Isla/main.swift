import AppKit

// Isla is a menu bar agent (LSUIElement = YES), so there is no storyboard.
// Create the application, attach the delegate and start the run loop.
let application = NSApplication.shared

if let index = CommandLine.arguments.firstIndex(of: "--render-previews"), index + 1 < CommandLine.arguments.count {
    // Draws the pictures in the README from the app's own views, then quits.
    let previews = PreviewDelegate(
        folder: URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true),
        frames: CommandLine.arguments.contains("--frames")
    )
    application.delegate = previews
    application.setActivationPolicy(.regular)
    withExtendedLifetime(previews) {
        application.run()
    }
} else {
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    application.setActivationPolicy(.accessory)
    withExtendedLifetime(appDelegate) {
        application.run()
    }
}
