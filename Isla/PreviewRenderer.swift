import AppKit
import SwiftUI
import ImageIO

/// Draws the pictures inside a normal app life, so windows look active, then quits.
final class PreviewDelegate: NSObject, NSApplicationDelegate {
    private let folder: URL
    private let frames: Bool

    init(folder: URL, frames: Bool) {
        self.folder = folder
        self.frames = frames
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            await PreviewRenderer.run(folder: folder, frames: frames)
            PreviewRenderer.cleanUp()
            NSApp.terminate(nil)
        }
    }
}

/// Draws the pictures in the README from the app's own views, with made-up songs:
///
///     Isla.app/Contents/MacOS/Isla --render-previews <folder> [--frames]
///
/// It reads covers, a wallpaper and files for the shelf from the folder (cover-1.png,
/// cover-2.png, wallpaper.png, shelf/) and writes see-through PNGs next to them. With --frames it also writes every frame of the
/// animation at the top of the README.
@MainActor
enum PreviewRenderer {
    // MARK: - Sample songs

    private struct Song {
        let title: String
        let artist: String
        let album: String
        let duration: Double
        let tempo: Double
        let artwork: NSImage?
        let accent: Color
        let lyrics: [LyricLine]

        func info(at seconds: Double) -> NowPlayingInfo {
            NowPlayingInfo(
                source: .mediaRemote,
                appBundleID: nil,
                title: title,
                artist: artist,
                album: album,
                duration: duration,
                elapsed: seconds,
                timestamp: Date(),
                rate: 1,
                isPlaying: true
            )
        }
    }

    private static func loadSongs(from folder: URL) -> [Song] {
        func cover(_ number: Int) -> (NSImage, Color)? {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("cover-\(number).png")),
                  let image = ArtworkColor.cgImage(from: data) else { return nil }
            return (ArtworkColor.image(from: image), ArtworkColor.accent(for: image) ?? NowPlayingManager.defaultAccent)
        }
        func plain(_ title: String, _ artist: String) -> Color {
            let info = NowPlayingInfo(
                source: .mediaRemote, appBundleID: nil, title: title, artist: artist, album: "",
                duration: 0, elapsed: 0, timestamp: Date(), rate: 1, isPlaying: true
            )
            return NowPlayingManager.placeholderAccent(for: info)
        }
        let first = cover(1)
        let third = cover(2)
        return [
            Song(
                title: "Low Tide", artist: "Casa Marea", album: "Litoral",
                duration: 214, tempo: 104,
                artwork: first?.0, accent: first?.1 ?? plain("Low Tide", "Casa Marea"),
                lyrics: [
                    LyricLine(time: 60.0, text: "The tide went out and left the lights on"),
                    LyricLine(time: 63.4, text: "We counted boats until the morning"),
                    LyricLine(time: 66.0, text: "Keep the window open, keep the music low"),
                    LyricLine(time: 72.0, text: "I'll meet you where the water used to be"),
                ]
            ),
            // No cover on purpose: this is what a song without artwork looks like.
            Song(
                title: "Slow Elevator", artist: "Mono Lago", album: "Fourth Floor",
                duration: 187, tempo: 92,
                artwork: nil, accent: plain("Slow Elevator", "Mono Lago"),
                lyrics: [
                    LyricLine(time: 0.0, text: "♪"),
                    LyricLine(time: 1.9, text: "Second floor, nobody's talking"),
                    LyricLine(time: 9.0, text: "Third floor, somebody smiles"),
                ]
            ),
            Song(
                title: "Neon Orchard", artist: "Velvet Static", album: "Night Fruit",
                duration: 241, tempo: 118,
                artwork: third?.0, accent: third?.1 ?? plain("Neon Orchard", "Velvet Static"),
                lyrics: []
            ),
        ]
    }

    // MARK: - Layouts, the same numbers as IslandController uses

    private static let metrics = ScreenMetrics(
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        hasNotch: false,
        notchWidth: 0,
        notchHeight: 0,
        menuBarHeight: 30
    )

    private enum Look {
        case floating
        case notch
    }

    private static func layout(_ mode: IslandMode, look: Look = .floating, lyrics: Bool = true, panel: Bool = false, timer: Bool = false) -> IslandLayout {
        let notch: (width: CGFloat, height: CGFloat) = (186, 37)
        let floating = look == .floating
        let barHeight: CGFloat = floating ? 28 : notch.height
        let contentTop: CGFloat = floating ? 14 : 12

        func make(_ size: CGSize, ear: CGFloat, bottom: CGFloat, round: CGFloat) -> IslandLayout {
            IslandLayout(
                size: size,
                earRadius: floating ? 0 : ear,
                topRadius: floating ? round : 0,
                bottomRadius: floating ? round : bottom,
                topGap: floating ? 4 : 0,
                contentTop: contentTop
            )
        }
        switch mode {
        case .drop:
            return make(CGSize(width: 440, height: contentTop + IslandSizes.panel + IslandSizes.bottomPadding + 4), ear: 10, bottom: 30, round: 32)
        case .expanded:
            var body = IslandSizes.expandedMusicBody
            if panel { body += IslandSizes.panelBlock } else if lyrics { body += IslandSizes.lyricsBlock }
            let width: CGFloat = floating ? 440 : max(440, notch.width + 190)
            return make(CGSize(width: width, height: contentTop + body + IslandSizes.bottomPadding), ear: 10, bottom: 26, round: 28)
        case .hud:
            return make(
                CGSize(width: 370, height: contentTop + IslandSizes.hudBody + IslandSizes.hudBottomPadding),
                ear: 8, bottom: 22, round: 24
            )
        default:
            let width: CGFloat = (floating ? 236 : notch.width + 2 * (barHeight + 16)) + (timer ? CompactTimerBadge.width + 7 : 0)
            return make(CGSize(width: width, height: barHeight), ear: 6, bottom: min(barHeight * 0.45, 14), round: barHeight / 2)
        }
    }

    // MARK: - What the island shows

    private enum Scene: Equatable {
        case small(song: Int)
        case smallTimer(song: Int)
        case player(song: Int)
        case sound(song: Int)
        case timer(song: Int)
        case shelf(song: Int)
        case drop(side: DropSide?)
        case airpods
        case charging
        case lowBattery
        case peek(song: Int)

        var mode: IslandMode {
            switch self {
            case .small, .smallTimer: return .compact
            case .player, .sound, .timer, .shelf: return .expanded
            case .drop: return .drop
            default: return .hud
            }
        }

        var hasPanel: Bool {
            switch self {
            case .sound, .timer, .shelf: return true
            default: return false
            }
        }

        var showsTimer: Bool {
            if case .smallTimer = self { return true }
            return false
        }
    }

    private static let noActions = IslandActions(
        playPause: {}, next: {}, previous: {}, seek: { _ in }, openPlayer: {},
        expand: {}, toggleLyrics: {}, openSettings: {}, openApp: { _ in }, togglePanel: { _ in }
    )

    private static var songs: [Song] = []
    private static var engines: [BarEngine] = []
    private static var lyricBooks: [LyricsManager] = []
    private static let timer = IslandTimer(saves: false)
    private static let settings: AppSettings = {
        let name = "io.github.0xpjus.Isla.previews"
        UserDefaults().removePersistentDomain(forName: name)
        let settings = AppSettings(defaults: UserDefaults(suiteName: name) ?? .standard)
        settings.shortcutsEnabled = true
        settings.narrowApps = []
        return settings
    }()
    private static let audio = AudioOutputMonitor.sample([
        OutputDevice(id: 1, uid: "mac", name: "MacBook", transport: fourCharCode("bltn")),
        OutputDevice(id: 2, uid: "pods", name: "AirPods Pro", transport: fourCharCode("blue")),
        OutputDevice(id: 3, uid: "room", name: "Living Room", transport: fourCharCode("airp")),
    ], current: 1)
    private static var shelf = FileShelf(folder: scratch("shelf"))
    /// The shelf's tiles scroll and can be dragged, which only a real window can draw. This is
    /// a picture of one.
    private static var shelfPicture: NSImage?

    private static func scratch(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("isla-previews-\(ProcessInfo.processInfo.processIdentifier)/\(name)", isDirectory: true)
    }

    @ViewBuilder
    private static func content(_ scene: Scene, look: Look, seconds: [Double], nudge: CGFloat = 0) -> some View {
        let target = layout(for: scene, look: look)
        switch scene {
        case let .small(index), let .smallTimer(index):
            let song = songs[index]
            CompactMusicView(
                info: song.info(at: seconds[index]),
                artwork: song.artwork,
                artworkAccent: song.accent,
                barColor: song.accent,
                metrics: metrics,
                layout: target,
                compactText: .titleAndArtist,
                showLiveLyric: false,
                lyrics: lyricBooks[index],
                bars: engines[index],
                nudge: nudge,
                timer: timer,
                showsTimer: scene.showsTimer,
                onTap: {}
            )
        case let .drop(side):
            DropZoneView(layout: target, side: side)
        case let .player(index), let .sound(index), let .timer(index), let .shelf(index):
            let song = songs[index]
            ZStack(alignment: .bottom) {
                ExpandedMusicView(
                    info: song.info(at: seconds[index]),
                    artwork: song.artwork,
                    appIcon: nil,
                    artworkAccent: song.accent,
                    barColor: song.accent,
                    layout: target,
                    showLyrics: false,
                    lyricsEnabled: true,
                    lyrics: lyricBooks[index],
                    outputSymbol: audio.current?.symbolName ?? "airpodspro",
                    bars: engines[index],
                    nudge: nudge,
                    panel: openPanel(scene),
                    timer: timer,
                    audio: audio,
                    settings: settings,
                    shelf: shelf,
                    actions: noActions
                )
                if case .player = scene {
                    SlidingLyrics(lines: song.lyrics, position: seconds[index])
                        .frame(height: 46)
                        .padding(.horizontal, 18)
                        .padding(.bottom, IslandSizes.bottomPadding)
                } else if case .shelf = scene, let picture = shelfPicture {
                    Image(nsImage: picture)
                        .resizable()
                        .frame(height: IslandSizes.panel)
                        .padding(.horizontal, 18)
                        .padding(.bottom, IslandSizes.bottomPadding)
                }
            }
        case .airpods, .charging, .lowBattery, .peek:
            hud(scene, layout: target, seconds: seconds)
        }
    }

    private static func openPanel(_ scene: Scene) -> PlayerPanel {
        switch scene {
        case .sound: return .sound
        case .timer: return .timer
        default: return .none
        }
    }

    private static func layout(for scene: Scene, look: Look) -> IslandLayout {
        layout(scene.mode, look: look, panel: scene.hasPanel, timer: scene.showsTimer)
    }

    @ViewBuilder
    private static func hud(_ scene: Scene, layout target: IslandLayout, seconds: [Double]) -> some View {
        let index: Int = {
            if case let .peek(song) = scene { return song }
            return 0
        }()
        let song = songs[index]
        let content: HUDContent = {
            switch scene {
            case .charging: return .charging(percent: 64)
            case .lowBattery: return .lowBattery(percent: 10)
            case .peek: return .song(title: song.title, artist: song.artist)
            default: return .airpods(name: "AirPods Pro", symbol: "airpodspro")
            }
        }()
        HUDView(
            content: content,
            layout: target,
            battery: BatteryLevels(left: 96, right: 94, caseLevel: 71, main: nil),
            volume: 0.45,
            artwork: song.artwork,
            artworkAccent: song.accent,
            barColor: song.accent,
            isPlaying: true,
            songInfo: song.info(at: seconds[index]),
            bars: engines[index]
        )
    }

    /// The island as it looks part of the way from one scene to the next.
    private static func island(
        from old: Scene?, to new: Scene, elapsed: Double, look: Look, seconds: [Double], nudge: CGFloat = 0, canvas: CGSize
    ) -> some View {
        let target = layout(for: new, look: look)
        let start = old.map { layout(for: $0, look: look) } ?? target
        let progress = CGFloat(old == nil ? 1 : spring(elapsed))
        let shown = blend(start, target, progress)
        let shape = IslandShape(earRadius: shown.earRadius, topRadius: shown.topRadius, bottomRadius: shown.bottomRadius)
        let sameMode = old?.mode == new.mode
        // The same timing as IslandRootView's transitions.
        let fadeOut = old == nil ? 0 : max(0, 1 - elapsed / (sameMode ? 0.25 : 0.08))
        let fadeIn = old == nil ? 1 : easeOut(min(1, max(0, (elapsed - (sameMode ? 0 : 0.1)) / (sameMode ? 0.25 : 0.22))))
        let raisedNow: Double = new.mode == .compact ? 0 : 1
        let raisedBefore: Double = (old?.mode ?? new.mode) == .compact ? 0 : 1
        let raised = raisedBefore + (raisedNow - raisedBefore) * min(1, elapsed / 0.25)

        return ZStack(alignment: .top) {
            Color.clear
            ZStack(alignment: .top) {
                shape.fill(Color.black)
                if let old = old, fadeOut > 0 {
                    content(old, look: look, seconds: seconds, nudge: nudge)
                        .padding(.horizontal, shown.earRadius)
                        .frame(width: shown.size.width, height: shown.size.height, alignment: .top)
                        .opacity(fadeOut)
                }
                content(new, look: look, seconds: seconds, nudge: sameMode ? -nudge : nudge)
                    .padding(.horizontal, shown.earRadius)
                    .frame(width: shown.size.width, height: shown.size.height, alignment: .top)
                    .opacity(fadeIn)
            }
            .frame(width: shown.size.width, height: shown.size.height)
            .clipShape(shape)
            .shadow(color: Color.black.opacity(0.4 * raised), radius: 14, x: 0, y: 6)
            .padding(.top, shown.topGap)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private static func blend(_ a: IslandLayout, _ b: IslandLayout, _ t: CGFloat) -> IslandLayout {
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return IslandLayout(
            size: CGSize(width: mix(a.size.width, b.size.width), height: mix(a.size.height, b.size.height)),
            earRadius: max(0, mix(a.earRadius, b.earRadius)),
            topRadius: max(0, mix(a.topRadius, b.topRadius)),
            bottomRadius: max(0, mix(a.bottomRadius, b.bottomRadius)),
            topGap: mix(a.topGap, b.topGap),
            contentTop: b.contentTop
        )
    }

    /// SwiftUI's .spring(response: 0.42, dampingFraction: 0.82), the island's "Smooth" style.
    private static func spring(_ time: Double) -> Double {
        let damping = 0.82
        let omega = 2 * Double.pi / 0.42
        let damped = omega * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * omega * time) * (cos(damped * time) + damping * omega / damped * sin(damped * time))
    }

    private static func easeOut(_ t: Double) -> Double {
        1 - (1 - t) * (1 - t)
    }

    // MARK: - The animation

    private struct Cut {
        let time: Double
        let scene: Scene
    }

    /// When each scene starts, in seconds. The last scene hands over to the first, so it loops.
    private static let cuts: [Cut] = [
        Cut(time: 0, scene: .small(song: 0)),
        Cut(time: 1.6, scene: .player(song: 0)),
        Cut(time: 5.4, scene: .player(song: 1)),
        Cut(time: 8.2, scene: .sound(song: 1)),
        Cut(time: 11.4, scene: .small(song: 1)),
        Cut(time: 12.6, scene: .drop(side: nil)),
        Cut(time: 13.1, scene: .drop(side: .shelf)),
        Cut(time: 13.9, scene: .shelf(song: 1)),
        Cut(time: 16.6, scene: .timer(song: 1)),
        Cut(time: 18.6, scene: .smallTimer(song: 1)),
        Cut(time: 20.4, scene: .airpods),
        Cut(time: 22.6, scene: .small(song: 1)),
        Cut(time: 23.2, scene: .peek(song: 0)),
        Cut(time: 25.2, scene: .small(song: 0)),
    ]
    private static let loopLength = 25.8
    /// When the volume moves, the output changes and the timer starts.
    private static let volumeFrom = 8.9, volumeTo = 9.7, outputChange = 10.3, timerStart = 17.6
    private static let framesPerSecond = 30.0

    private static func writeFrames(to folder: URL) {
        let frames = folder.appendingPathComponent("frames", isDirectory: true)
        try? FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        let canvas = CGSize(width: 520, height: 280)
        let count = Int((loopLength * framesPerSecond).rounded())
        for frame in 0..<count {
            autoreleasepool {
                let time = Double(frame) / framesPerSecond
                let index = cuts.lastIndex { $0.time <= time } ?? 0
                let cut = cuts[index]
                let old = index == 0 ? nil : cuts[index - 1].scene
                // Song 0 keeps playing across the loop: its second pass starts at 23.2 s.
                let firstSong = time >= 23.2 ? 61.0 - (loopLength - time) : 61.0 + time
                let seconds = [firstSong, max(0, time - 5.4), 30 + time]
                let slide = min(1, max(0, (time - volumeFrom) / (volumeTo - volumeFrom)))
                audio.show(output: time < outputChange || time > 20 ? 1 : 2, volume: 0.35 + 0.35 * easeOut(slide))
                if time >= timerStart && time < 23 {
                    timer.show(remaining: 1500 - (time - timerStart), of: 1500)
                } else if timer.isActive {
                    timer.cancel()
                }
                // The push the island gives when you swipe to the next song.
                let sinceSwipe = time - 5.4
                let nudge: CGFloat = sinceSwipe >= 0 && sinceSwipe < 0.3 ? CGFloat(-sin(sinceSwipe / 0.3 * .pi)) : 0
                let view = island(
                    from: old, to: cut.scene, elapsed: time - cut.time,
                    look: .floating, seconds: seconds, nudge: nudge, canvas: canvas
                )
                write(view, to: frames.appendingPathComponent(String(format: "%04d.png", frame)), scale: 2)
            }
        }
        print("frames: \(count) at \(Int(framesPerSecond)) per second")
    }

    // MARK: - Still pictures

    static func run(folder: URL, frames: Bool) async {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        songs = loadSongs(from: folder)
        engines = songs.map { BarEngine(sampleTempo: $0.tempo) }
        lyricBooks = songs.map { LyricsManager.sample($0.lyrics) }

        // Right on a beat, so the bars stand tall.
        let seconds: [Double] = [67.51, 41.75, 96.62]
        let small = CGSize(width: 300, height: 48)
        let tall = CGSize(width: 520, height: 280)
        let wide = CGSize(width: 440, height: 116)
        func still(_ name: String, _ scene: Scene, look: Look = .floating, canvas: CGSize) {
            let view = island(from: nil, to: scene, elapsed: 0, look: look, seconds: seconds, canvas: canvas)
            write(view, to: folder.appendingPathComponent(name + ".png"), scale: 3)
        }
        for index in songs.indices {
            still("small-\(index + 1)", .small(song: index), canvas: small)
            still("notch-\(index + 1)", .small(song: index), look: .notch, canvas: small)
        }
        still("player", .player(song: 0), canvas: tall)
        still("player-notch", .player(song: 0), look: .notch, canvas: tall)
        still("alert-airpods", .airpods, canvas: wide)
        still("alert-charging", .charging, canvas: wide)
        still("alert-low", .lowBattery, canvas: wide)
        still("peek", .peek(song: 2), canvas: wide)

        await fillShelf(from: folder.appendingPathComponent("shelf", isDirectory: true))
        still("sound", .sound(song: 0), canvas: tall)
        still("timer", .timer(song: 0), canvas: tall)
        still("shelf", .shelf(song: 0), canvas: tall)
        still("drop", .drop(side: .shelf), canvas: wide)
        timer.show(remaining: 1499, of: 1500)
        still("small-timer", .smallTimer(song: 0), canvas: small)
        timer.cancel()

        for style in MissingArtworkStyle.allCases {
            let song = songs[1]
            let tile = ArtworkPlaceholder(style: style, size: 200, info: song.info(at: 12), bars: engines[1], accent: song.accent)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .environment(\.colorScheme, .dark)
            write(tile, to: folder.appendingPathComponent("artwork-\(style.rawValue).png"), scale: 2)
        }
        lockScreen(folder: folder)
        if frames {
            writeFrames(to: folder)
        }
        await settingsWindow(folder: folder)
        print("previews written to \(folder.path)")
    }

    /// Puts sample files on the shelf and takes a picture of it.
    private static func fillShelf(from files: URL) async {
        let found = (try? FileManager.default.contentsOfDirectory(at: files, includingPropertiesForKeys: nil)) ?? []
        shelf.add(found.filter { !$0.lastPathComponent.hasPrefix(".") }.sorted { $0.lastPathComponent < $1.lastPathComponent })
        // The previews of the files arrive a moment later.
        try? await Task.sleep(for: .seconds(2))
        let host = NSHostingView(rootView: ShelfPanel(shelf: shelf).frame(width: 404).environment(\.colorScheme, .dark))
        host.frame = NSRect(x: 0, y: 0, width: 404, height: IslandSizes.panel)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.center()
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(1))
        if let image = windowImage(window) {
            shelfPicture = NSImage(cgImage: image, size: host.frame.size)
        }
        window.orderOut(nil)
    }

    /// A week of made-up listening.
    private static func sampleHistory() -> ListeningHistory {
        let played: [(String, String, [Int])] = [
            ("Low Tide", "Casa Marea", [3, 5, 2, 6, 4, 7, 4]),
            ("Neon Orchard", "Velvet Static", [2, 3, 5, 1, 4, 6, 3]),
            ("Slow Elevator", "Mono Lago", [4, 1, 2, 3, 2, 3, 2]),
            ("Slow Disco Planet", "Marble Fox", [1, 2, 1, 2, 5, 6, 1]),
            ("Dos Relojes", "Lupe Norte", [2, 0, 3, 2, 1, 2, 2]),
            ("Sunday Shoes", "The Soft Hours", [0, 1, 1, 0, 2, 3, 2]),
            ("Fold Twice", "Paper Comets", [1, 2, 0, 1, 2, 1, 0]),
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        var days: [String: [String: SongTally]] = [:]
        for back in 0..<7 {
            let day = formatter.string(from: Calendar.current.date(byAdding: .day, value: back - 6, to: Date()) ?? Date())
            for (title, artist, plays) in played where plays[back] > 0 {
                days[day, default: [:]][TempoProvider.key(title: title, artist: artist)] =
                    SongTally(title: title, artist: artist, seconds: Double(plays[back]) * 211, plays: plays[back])
            }
        }
        let file = scratch("history").appendingPathComponent("listening.json")
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(days).write(to: file)
        return ListeningHistory(file: file)
    }

    private static func lockScreen(folder: URL) {
        let wallpaper = NSImage(contentsOf: folder.appendingPathComponent("wallpaper.png"))
        var parts = DateComponents()
        parts.year = 2026
        parts.month = 12
        parts.day = 21
        parts.hour = 9
        parts.minute = 41
        let song = songs[0]
        for style in LockScreenStyle.allCases {
            let view = LockScreenRenderView(
                size: CGSize(width: 1440, height: 900),
                wallpaper: wallpaper,
                info: song.info(at: 67.51),
                artwork: song.artwork,
                accent: song.accent,
                outputSymbol: "airpodspro",
                style: style,
                date: Calendar(identifier: .gregorian).date(from: parts) ?? Date()
            )
            write(view, to: folder.appendingPathComponent("lock-screen-\(style.rawValue).png"), scale: 2)
        }
    }

    /// The Settings window, captured from the app's own window (no permission needed for that).
    private static func settingsWindow(folder: URL) async {
        let song = songs[0]
        let engine = engines[0]
        let history = sampleHistory()
        let shortcuts = ShortcutCenter()
        let looks: [(String, NSAppearance.Name)] = [("dark", .darkAqua), ("light", .aqua)]
        for pane in [SettingsPane.island, .music, .lockScreen, .shelf, .yourMusic, .shortcuts, .features, .general] {
            for (look, appearance) in looks {
                NSApp.appearance = NSAppearance(named: appearance)
                let router = SettingsRouter()
                router.pane = pane
                let model = IslandModel()
                model.metrics = metrics
                let view = SettingsView(
                    settings: settings,
                    nowPlaying: NowPlayingManager.sample(info: song.info(at: 67.51), artwork: song.artwork, accent: song.accent),
                    spectrum: engine.spectrum,
                    tempo: engine.tempo,
                    router: router,
                    island: model,
                    lyrics: lyricBooks[0],
                    bars: engine,
                    history: history,
                    timer: timer,
                    shelf: shelf,
                    shortcuts: shortcuts,
                    previewLayout: { layout(.compact) },
                    previewLockScreen: {}
                )
                let window = AppCoordinator.makeSettingsWindow(for: view)
                window.center()
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
                window.orderFrontRegardless()
                try? await Task.sleep(for: .seconds(1.6))
                if let image = windowImage(window) {
                    writeImage(image, to: folder.appendingPathComponent("settings-\(pane.rawValue)-\(look).png"))
                } else {
                    print("settings: couldn't capture the \(pane.rawValue) pane")
                }
                print("settings \(pane.rawValue) \(look): scale \(window.backingScaleFactor), key \(window.isKeyWindow), active \(NSApp.isActive)")
                window.orderOut(nil)
            }
        }
    }

    private static func windowImage(_ window: NSWindow) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let graphics = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW),
              let symbol = dlsym(graphics, "CGWindowListCreateImage") else { return nil }
        // Only this window, without its shadow, at the best resolution.
        let onlyThisWindow: UInt32 = 1 << 3
        let withoutShadowBestResolution: UInt32 = (1 << 0) | (1 << 3)
        let capture = unsafeBitCast(symbol, to: Capture.self)
        return capture(.null, onlyThisWindow, UInt32(window.windowNumber), withoutShadowBestResolution)?.takeRetainedValue()
    }

    // MARK: - Files

    static func cleanUp() {
        try? FileManager.default.removeItem(at: scratch("").standardizedFileURL)
    }

    private static func write<Content: View>(_ view: Content, to url: URL, scale: CGFloat) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.isOpaque = false
        guard let image = renderer.cgImage else {
            print("couldn't draw \(url.lastPathComponent)")
            return
        }
        writeImage(image, to: url)
    }

    private static func writeImage(_ image: CGImage, to url: URL) {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        if !CGImageDestinationFinalize(destination) {
            print("couldn't save \(url.lastPathComponent)")
        }
    }
}

/// The two lyric lines of the open player, with the same slide the app shows when the line
/// changes. A still picture can't run SwiftUI transitions, so this works them out by time.
private struct SlidingLyrics: View {
    let lines: [LyricLine]
    let position: Double

    private var index: Int {
        // The app shows each line a quarter of a second early.
        lines.lastIndex { $0.time <= position + 0.25 } ?? -1
    }

    var body: some View {
        let current = index
        let since = current >= 0 ? position + 0.25 - lines[current].time : 1
        let t = min(1, max(0, since / 0.3))
        let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
        ZStack {
            if eased < 1 {
                pair(at: current - 1)
                    .offset(y: -46 * eased)
                    .opacity(1 - eased)
            }
            pair(at: current)
                .offset(y: 46 * (1 - eased))
                .opacity(eased)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private func text(at index: Int) -> String {
        guard index >= 0 else { return lines.isEmpty ? "" : "♪" }
        return index < lines.count ? lines[index].text : ""
    }

    private func pair(at index: Int) -> some View {
        VStack(spacing: 5) {
            Text(verbatim: text(at: index))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.white)
                .lineLimit(1)
            Text(verbatim: text(at: index + 1))
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.4))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}
