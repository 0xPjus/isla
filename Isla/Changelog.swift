import Foundation

/// One change in a release, with an SF Symbol for the What's New page.
struct ReleaseItem: Hashable {
    let symbol: String
    let text: String

    init(_ symbol: String, _ text: String) {
        self.symbol = symbol
        self.text = text
    }
}

/// One version of Isla and what changed in it. Shown in Settings, under What's New.
struct Release: Identifiable {
    let version: String
    let date: String
    let items: [ReleaseItem]

    var id: String { version }
}

enum Changelog {
    /// Newest first. Add a release here with every update.
    static let releases: [Release] = [
        Release(
            version: "1.0",
            date: "December 21, 2026",
            items: [
                ReleaseItem("play.circle", "Now playing from any app, with the artwork, the controls and a progress bar you can drag. Swipe with two fingers to change songs."),
                ReleaseItem("quote.bubble", "Synced lyrics in the open island, or live under the small one."),
                ReleaseItem("waveform", "Music bars that follow the song's beat, or the real sound your Mac plays."),
                ReleaseItem("speaker.wave.2.fill", "Volume and output: click the output icon for a slider and to switch between your Mac, AirPods and other outputs."),
                ReleaseItem("lock.rectangle", "A lock screen player with three looks, in the size you like."),
                ReleaseItem("tray.full.fill", "A file shelf: drag files to the top middle of the screen to keep them in the island or send them with AirDrop. Later, drag them out wherever you need them."),
                ReleaseItem("timer", "A timer next to the music, which can pause your music when it ends."),
                ReleaseItem("chart.bar.fill", "Your Music: how much you listen, your top songs and your top artists, from any player. Saved only on this Mac."),
                ReleaseItem("wand.and.stars", "Music files look right: \u{201C}Artist - Song\u{201D} names are split, and missing covers are found when the song matches exactly. The rest get one of seven looks, each in its own color."),
                ReleaseItem("airpods", "AirPods show their battery when they connect, with charger and low battery alerts too."),
                ReleaseItem("keyboard.fill", "Keyboard shortcuts that work in any app. Turn them on in Settings, under Shortcuts."),
                ReleaseItem("rectangle.topthird.inset.filled", "A floating pill, a drawn notch in MacBook Air or Pro sizes, or wrapped around a real notch."),
                ReleaseItem("switch.2", "Too much? Every extra has its own switch in Settings, under Features."),
            ]
        ),
    ]
}
