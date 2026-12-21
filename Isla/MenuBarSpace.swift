import AppKit

/// Apps whose menus reach the middle of the menu bar, where the island sits. While one of
/// them is in front, the small island shows only the song's name and gets narrower.
///
/// Isla can't see where another app's menus end: on recent macOS versions that takes a
/// permission that lets an app control the whole Mac. So it goes by this list, which can be
/// changed in Settings, under Island.
enum MenuBarSpace {
    /// The list to start with: apps with long menus.
    static let defaultApps = [
        "com.apple.dt.Xcode",
        "com.microsoft.Word",
        "com.microsoft.Excel",
        "com.microsoft.Powerpoint",
    ]

    /// The app whose menus are in the menu bar now.
    static var frontAppID: String? {
        (NSWorkspace.shared.menuBarOwningApplication ?? NSWorkspace.shared.frontmostApplication)?.bundleIdentifier
    }

    /// An app's name and icon for Settings, or nil when it isn't installed.
    static func appInfo(for bundleID: String) -> (name: String, icon: NSImage)? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.hasSuffix(".app") {
            name = String(name.dropLast(4))
        }
        return (name, NSWorkspace.shared.icon(forFile: url.path))
    }
}
