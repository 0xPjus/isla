import AppKit
import SwiftUI
import Combine
import os

/// Lets a window show on the lock screen, through SkyLight, the private framework behind
/// the window server. It's the approach of the SkyLightWindow project (MIT, Lakr Aream):
/// make a space at the level macOS uses for notifications on the lock screen, and move the
/// window into it. Private API: if a macOS update changes it, this returns nil and the
/// player just doesn't show.
final class LockScreenSpace {
    private typealias MainConnectionID = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SpaceSetAbsoluteLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindowsAndRemoveFromSpaces = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private let connection: Int32
    private let space: Int32
    private let addWindows: AddWindowsAndRemoveFromSpaces

    init?() {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let mainConnection = dlsym(handle, "SLSMainConnectionID"),
              let create = dlsym(handle, "SLSSpaceCreate"),
              let setLevel = dlsym(handle, "SLSSpaceSetAbsoluteLevel"),
              let show = dlsym(handle, "SLSShowSpaces"),
              let add = dlsym(handle, "SLSSpaceAddWindowsAndRemoveFromSpaces") else {
            return nil
        }
        let connectionID = unsafeBitCast(mainConnection, to: MainConnectionID.self)()
        let newSpace = unsafeBitCast(create, to: SpaceCreate.self)(connectionID, 1, 0)
        guard newSpace != 0 else { return nil }
        // 400 is the level of notifications on the lock screen.
        _ = unsafeBitCast(setLevel, to: SpaceSetAbsoluteLevel.self)(connectionID, newSpace, 400)
        _ = unsafeBitCast(show, to: ShowSpaces.self)(connectionID, [newSpace] as CFArray)
        connection = connectionID
        space = newSpace
        addWindows = unsafeBitCast(add, to: AddWindowsAndRemoveFromSpaces.self)
    }

    func adopt(_ window: NSWindow) {
        _ = addWindows(connection, space, [window.windowNumber] as CFArray, 7)
    }
}

/// The lock screen player's window. It never becomes the key window, so typing on the lock
/// screen still goes to the password field.
final class LockScreenPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The looks to choose from in Settings, under Lock Screen.
enum LockScreenStyle: String, CaseIterable, Identifiable {
    /// The album art big, large type under it, and one glass bar.
    case bigArtwork
    /// The album art bigger still, with a small clear glass card under it.
    case artworkAndCard
    /// One compact glass card.
    case card

    var id: String { rawValue }

    var label: String {
        switch self {
        case .bigArtwork: return "Big Artwork"
        case .artworkAndCard: return "Artwork and Card"
        case .card: return "Compact Card"
        }
    }

    /// The largest size that still fits between the clock and your picture.
    var largestScale: Double { self == .card ? 1.5 : 1.05 }
}

/// Sizes and places the player on a screen. On the macOS 27 lock screen everything sits at a
/// fixed share of the screen's height: the clock's digits end about 24% of the way down, and
/// your picture starts about 78% of the way down. The player fits in between.
struct LockScreenLayout {
    /// Room around the window's content for the shadows.
    static let padding: CGFloat = 40

    let screenHeight: CGFloat
    var style: LockScreenStyle = .bigArtwork
    /// The size chosen in Settings, 1 for the usual one.
    var chosenScale: CGFloat = 1

    private var scale: CGFloat { min(chosenScale, CGFloat(style.largestScale)) }

    /// Everything is drawn for an 881 point tall screen and scaled from there.
    var unit: CGFloat { min(1.3, max(0.9, screenHeight / 881)) * scale }

    // Big Artwork
    var artSize: CGFloat { (260 * unit).rounded() }
    var artCorner: CGFloat { (22 * unit).rounded() }
    /// The song's name and the artist, under the artwork.
    var textTop: CGFloat { artSize + 16 * unit }
    var textHeight: CGFloat { 59 * unit }
    /// The glass bar with the progress and the controls.
    var barSize: CGSize { CGSize(width: (500 * unit).rounded(), height: (54 * unit).rounded()) }
    var barTop: CGFloat { textTop + textHeight + 16 * unit }

    // Artwork and Card
    var tallArtSize: CGFloat { (screenHeight * 0.36 * scale).rounded() }
    var tallGap: CGFloat { (screenHeight * 0.02 * scale).rounded() }
    var smallCardSize: CGSize {
        CGSize(width: (screenHeight * 0.245 * scale).rounded(), height: (screenHeight * 0.103 * scale).rounded())
    }

    // Compact Card
    var wideCardSize: CGSize { CGSize(width: (380 * unit).rounded(), height: (162 * unit).rounded()) }

    var contentSize: CGSize {
        switch style {
        case .bigArtwork:
            return CGSize(width: barSize.width, height: barTop + barSize.height)
        case .artworkAndCard:
            return CGSize(width: max(tallArtSize, smallCardSize.width), height: tallArtSize + tallGap + smallCardSize.height)
        case .card:
            return wideCardSize
        }
    }

    /// The glass part, inside the content.
    var glass: (top: CGFloat, size: CGSize, corner: CGFloat) {
        switch style {
        case .bigArtwork: return (barTop, barSize, barSize.height / 2)
        case .artworkAndCard: return (tallArtSize + tallGap, smallCardSize, smallCardSize.height * 0.24)
        case .card: return (0, wideCardSize, (26 * unit).rounded())
        }
    }

    /// The player's top edge, a little under the clock.
    var top: CGFloat { (screenHeight * (style == .artworkAndCard ? 0.27 : 0.275)).rounded() }

    /// The window on a screen: the player, with room around it for the artwork's shadow.
    func windowFrame(on screen: NSRect) -> NSRect {
        let width = contentSize.width + Self.padding * 2
        let height = contentSize.height + Self.padding * 2
        let windowTop = top - Self.padding
        return NSRect(
            x: (screen.midX - width / 2).rounded(),
            y: (screen.maxY - windowTop - height).rounded(),
            width: width,
            height: height
        )
    }
}

/// The height of the screen the player is on, so its window can size what's inside.
final class LockScreenSizing: ObservableObject {
    @Published var screenHeight: CGFloat = 881
    @Published var style: LockScreenStyle = .bigArtwork
    @Published var scale: CGFloat = 1

    var layout: LockScreenLayout {
        LockScreenLayout(screenHeight: screenHeight, style: style, chosenScale: scale)
    }

    /// Takes over the screen's height and the look chosen in Settings.
    func update(for screen: NSScreen, settings: AppSettings) {
        if screenHeight != screen.frame.height { screenHeight = screen.frame.height }
        if style != settings.lockScreenStyle { style = settings.lockScreenStyle }
        if scale != CGFloat(settings.lockScreenScale) { scale = CGFloat(settings.lockScreenScale) }
    }
}

/// Shows the song that's playing on the lock screen: the album art big under the clock, and a
/// glass card below it with the song, a progress bar and the controls, on your own lock screen
/// wallpaper. Isla never changes the wallpaper. The window never takes the keyboard, so typing
/// still goes to the password, and clicks outside the player go through to the system.
final class LockScreenController: NSObject {
    private let settings: AppSettings
    private let nowPlaying: NowPlayingManager
    private let bars: BarEngine
    private let audio: AudioOutputMonitor
    private let sizing = LockScreenSizing()

    private var isLocked = false
    private var space: LockScreenSpace?
    private var triedSpace = false
    private var lockPanel: LockScreenPanel?
    private var previewPanel: LockScreenPanel?
    private var previewWork: DispatchWorkItem?
    /// Checks every second that the Mac is still locked, in case the unlock notice comes late.
    private var lockWatchTimer: Timer?
    private var sawLockedFlag = false
    /// The screen saver is on: the player stays hidden until it stops.
    private var screensaverActive = false
    private var screensaverAppWasRunning = false

    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []

    init(settings: AppSettings, nowPlaying: NowPlayingManager, bars: BarEngine, audio: AudioOutputMonitor) {
        self.settings = settings
        self.nowPlaying = nowPlaying
        self.bars = bars
        self.audio = audio
        super.init()
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(
            self,
            selector: #selector(screenLocked),
            name: NSNotification.Name("com.apple.screenIsLocked"),
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(screenUnlocked),
            name: NSNotification.Name("com.apple.screenIsUnlocked"),
            object: nil
        )
        // The screen saver's own notices. They can go missing on newer macOS, so the lock watch
        // also checks whether the screen saver app is running.
        center.addObserver(
            self,
            selector: #selector(screensaverStarted),
            name: NSNotification.Name("com.apple.screensaver.didstart"),
            object: nil
        )
        for name in ["com.apple.screensaver.willstop", "com.apple.screensaver.didstop"] {
            center.addObserver(
                self,
                selector: #selector(screensaverStopped),
                name: NSNotification.Name(name),
                object: nil
            )
        }
        nowPlaying.$info
            .map { $0 != nil }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.update() }
            .store(in: &cancellables)
        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.update()
                self?.placePreview()
            }
            .store(in: &cancellables)
        // A monitor plugged in or out, or a resolution change: place it again.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.update()
            self?.placePreview()
        })
        checkAlreadyLocked()
    }

    /// Isla can be opened while the Mac is already locked, by an update for example. The notice
    /// that it locked has long passed then.
    private func checkAlreadyLocked() {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        if (session?["CGSSessionScreenIsLocked"] as? Bool) == true && !isLocked {
            LockScreenLog.write("opened while the Mac is locked")
            screenLocked()
        }
    }

    /// Isla is quitting: hide the player.
    func stop() {
        lockPanel?.orderOut(nil)
    }

    @objc private func screenLocked() {
        LockScreenLog.write("--- the Mac locked")
        isLocked = true
        endPreview()
        // Locked by the screen saver: don't show the player over it, even for a moment.
        checkScreensaverApp()
        startLockWatch()
        update()
        // Screens can settle a moment after locking (a display waking, a mode change).
        for delay in [0.6, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self, self.isLocked else { return }
                self.update()
            }
        }
    }

    @objc private func screenUnlocked() {
        guard isLocked else { return }
        LockScreenLog.write("unlocked")
        isLocked = false
        screensaverActive = false
        screensaverAppWasRunning = false
        stopLockWatch()
        update()
    }

    @objc private func screensaverStarted() {
        guard !screensaverActive else { return }
        LockScreenLog.write("screen saver started")
        screensaverActive = true
        update()
    }

    @objc private func screensaverStopped() {
        guard screensaverActive else { return }
        LockScreenLog.write("screen saver stopped")
        screensaverActive = false
        update()
    }

    /// Notices the screen saver app starting or quitting. Only a change counts, so an app that
    /// lingers after the screen saver ends can't keep the player hidden.
    private func checkScreensaverApp() {
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.ScreenSaver.Engine").isEmpty
        guard running != screensaverAppWasRunning else { return }
        screensaverAppWasRunning = running
        if running {
            screensaverStarted()
        } else {
            screensaverStopped()
        }
    }

    private func startLockWatch() {
        sawLockedFlag = false
        lockWatchTimer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkStillLocked()
        }
        RunLoop.main.add(timer, forMode: .common)
        lockWatchTimer = timer
    }

    private func stopLockWatch() {
        lockWatchTimer?.invalidate()
        lockWatchTimer = nil
    }

    /// Counts as unlocked only once the session has been seen locked, so a macOS that stopped
    /// reporting it can't end the lock screen early.
    private func checkStillLocked() {
        guard isLocked else { return }
        checkScreensaverApp()
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let locked = (session?["CGSSessionScreenIsLocked"] as? Bool) == true
        if locked {
            sawLockedFlag = true
        } else if sawLockedFlag {
            screenUnlocked()
        }
    }

    private func update() {
        let shouldShow = isLocked && !screensaverActive && settings.lockScreenPlayer && nowPlaying.info != nil
        if isLocked {
            LockScreenLog.write("locked; setting on \(settings.lockScreenPlayer), song \(nowPlaying.info != nil), screen saver \(screensaverActive), showing \(shouldShow)")
        }
        if shouldShow {
            showOnLockScreen()
        } else {
            lockPanel?.orderOut(nil)
        }
    }

    private func showOnLockScreen() {
        if !triedSpace {
            triedSpace = true
            space = LockScreenSpace()
            LockScreenLog.write("lock screen layer: \(space == nil ? "unavailable" : "ready")")
            let screens = NSScreen.screens.map { "\($0.localizedName) \(NSStringFromRect($0.frame))" }
            LockScreenLog.write("screens: \(screens.joined(separator: ", "))")
        }
        guard let space = space, let screen = NSScreen.screens.first else { return }
        sizing.update(for: screen, settings: settings)
        let panel = lockPanel ?? makePanel(onLockScreen: true)
        lockPanel = panel
        panel.setFrame(sizing.layout.windowFrame(on: screen.frame), display: true)
        guard !panel.isVisible else { return }
        // No fade: a window fading in on the lock screen can stay invisible.
        panel.alphaValue = 1
        panel.displayIfNeeded()
        space.adopt(panel)
        panel.orderFrontRegardless()
        LockScreenLog.write("shown at \(NSStringFromRect(panel.frame)) on \(screen.localizedName)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak panel] in
            guard let self = self, let panel = panel, self.isLocked else { return }
            let visible = panel.occlusionState.contains(.visible)
            LockScreenLog.write("1.5 s later: on screen \(panel.isVisible), alpha \(panel.alphaValue), not covered \(visible), window \(panel.windowNumber)")
        }
    }

    /// Shows the player on the desktop for 10 seconds, where it sits on the lock screen.
    func preview() {
        if previewPanel == nil {
            previewPanel = makePanel(onLockScreen: false)
        }
        previewWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.endPreview()
        }
        previewWork = work
        placePreview()
        previewPanel?.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
    }

    private func placePreview() {
        guard previewWork != nil, let panel = previewPanel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        sizing.update(for: screen, settings: settings)
        panel.setFrame(sizing.layout.windowFrame(on: screen.frame), display: true)
    }

    private func endPreview() {
        previewWork?.cancel()
        previewWork = nil
        previewPanel?.orderOut(nil)
    }

    private func makePanel(onLockScreen: Bool) -> LockScreenPanel {
        let size = CGSize(width: 400, height: 500)
        let panel = LockScreenPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // ignoresMouseEvents is left alone on purpose: set to false explicitly, the window
        // would also catch clicks on its see-through parts.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        if onLockScreen {
            panel.canBecomeVisibleWithoutLogin = true
            panel.level = NSWindow.Level(rawValue: Int(Int32.max - 2))
        } else {
            panel.level = .statusBar
        }
        let view = LockScreenNowPlayingView(
            nowPlaying: nowPlaying,
            sizing: sizing,
            audio: audio,
            bars: bars,
            standIn: onLockScreen ? nil : Self.previewStandIn
        )
        let host = IslandHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }

    /// What the desktop preview shows when no music is playing.
    static let previewStandIn = NowPlayingInfo(
        source: .mediaRemote,
        appBundleID: nil,
        title: "Nothing is playing",
        artist: "Play a song to see it here",
        album: "",
        duration: 0,
        elapsed: 0,
        timestamp: Date(),
        rate: 0,
        isPlaying: true
    )
}

/// Notes on what the lock screen did, for Console (debug level, so macOS doesn't keep them).
enum LockScreenLog {
    private static let logger = Logger(subsystem: "io.github.0xpjus.Isla", category: "lockscreen")

    static func write(_ message: String) {
        logger.debug("\(message, privacy: .public)")
    }
}

/// The player on the lock screen, live.
struct LockScreenNowPlayingView: View {
    @ObservedObject var nowPlaying: NowPlayingManager
    @ObservedObject var sizing: LockScreenSizing
    @ObservedObject var audio: AudioOutputMonitor
    let bars: BarEngine
    /// Shown when nothing is playing (the desktop preview), so there's something to see.
    var standIn: NowPlayingInfo? = nil

    var body: some View {
        ZStack {
            if let info = nowPlaying.info ?? standIn {
                LockScreenPlayerStack(
                    info: info,
                    artwork: nowPlaying.artwork,
                    accent: nowPlaying.accent,
                    layout: sizing.layout,
                    outputSymbol: audio.current?.symbolName ?? "laptopcomputer",
                    bars: bars,
                    onPrevious: { nowPlaying.previous() },
                    onPlayPause: { nowPlaying.playPause() },
                    onNext: { nowPlaying.next() },
                    onSeek: { nowPlaying.seek(toFraction: $0) }
                )
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.3), value: nowPlaying.info == nil)
        .environment(\.colorScheme, .dark)
    }
}

/// The player on the lock screen: the album art big under the clock, the song's name and the
/// artist under it, and a glass bar with a progress bar you can drag, previous, play or pause
/// and next, and where the sound is playing (this Mac, AirPods...).
struct LockScreenPlayerStack: View {
    let info: NowPlayingInfo
    let artwork: NSImage?
    let accent: Color
    let layout: LockScreenLayout
    let outputSymbol: String
    var bars: BarEngine? = nil
    /// False for a still picture: no glass, no moving parts.
    var live = true
    var onPrevious: () -> Void = {}
    var onPlayPause: () -> Void = {}
    var onNext: () -> Void = {}
    var onSeek: (Double) -> Void = { _ in }

    @State var scrubFraction: Double?

    private var unit: CGFloat { layout.unit }

    var body: some View {
        switch layout.style {
        case .bigArtwork:
            bigArtwork
        case .artworkAndCard:
            VStack(spacing: layout.tallGap) {
                ArtworkView(image: artwork, size: layout.tallArtSize, cornerRadius: layout.tallArtSize * 0.026, accent: accent, info: info, bars: bars)
                    .shadow(color: Color.black.opacity(0.3), radius: layout.tallArtSize * 0.06, x: 0, y: layout.tallArtSize * 0.025)
                LockScreenSmallCard(
                    info: info, layout: layout, outputSymbol: outputSymbol, bars: bars, live: live,
                    onPrevious: onPrevious, onPlayPause: onPlayPause, onNext: onNext, onSeek: onSeek
                )
            }
        case .card:
            LockScreenWideCard(
                info: info, artwork: artwork, accent: accent, layout: layout, outputSymbol: outputSymbol, bars: bars, live: live,
                onPrevious: onPrevious, onPlayPause: onPlayPause, onNext: onNext, onSeek: onSeek
            )
        }
    }

    private var bigArtwork: some View {
        VStack(spacing: 0) {
            ArtworkView(image: artwork, size: layout.artSize, cornerRadius: layout.artCorner, accent: accent, info: info, bars: bars)
                .shadow(color: Color.black.opacity(0.35), radius: 18 * unit, x: 0, y: 8 * unit)
            songText
                .frame(width: layout.contentSize.width, height: layout.textHeight, alignment: .top)
                .padding(.top, 16 * unit)
            controlBar
                .padding(.top, 16 * unit)
        }
        .frame(width: layout.contentSize.width, height: layout.contentSize.height, alignment: .top)
        .animation(.easeInOut(duration: 0.3), value: info.trackKey)
    }

    private var songText: some View {
        ZStack {
            VStack(spacing: 2 * unit) {
                Text(verbatim: info.title)
                    .font(.system(size: 30 * unit, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(height: 36 * unit)
                if !info.artist.isEmpty {
                    Text(verbatim: info.artist)
                        .font(.system(size: 17 * unit))
                        .foregroundStyle(Color.white.opacity(0.65))
                        .frame(height: 21 * unit)
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .shadow(color: Color.black.opacity(0.25), radius: 2 * unit, x: 0, y: 1)
            .id(info.trackKey)
            .transition(.opacity)
        }
    }

    private var controlBar: some View {
        HStack(spacing: 12 * unit) {
            progressRow
            HStack(spacing: 14 * unit) {
                LockScreenControlButton(systemName: "backward.fill", size: 17 * unit, frame: 34 * unit, action: onPrevious)
                LockScreenControlButton(
                    systemName: info.isPlaying ? "pause.fill" : "play.fill",
                    size: 22 * unit,
                    frame: 40 * unit,
                    action: onPlayPause
                )
                LockScreenControlButton(systemName: "forward.fill", size: 17 * unit, frame: 34 * unit, action: onNext)
            }
            .padding(.leading, 4 * unit)
            Image(systemName: outputSymbol)
                .font(.system(size: 15 * unit, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.7))
                .frame(width: 22 * unit)
        }
        .padding(.horizontal, 20 * unit)
        .frame(width: layout.barSize.width, height: layout.barSize.height)
        .modifier(LockScreenGlass(cornerRadius: layout.barSize.height / 2, live: live))
    }

    @ViewBuilder
    private var progressRow: some View {
        if live {
            TimelineView(.periodic(from: Date(), by: 0.5)) { context in
                progress(at: context.date)
            }
        } else {
            progress(at: Date())
        }
    }

    private func progress(at date: Date) -> some View {
        let current = info.progress(at: date)
        let fraction = scrubFraction ?? current
        let elapsed = info.duration > 0 ? fraction * info.duration : info.position(at: date)
        let remaining = info.duration > 0 ? "-" + formatPlaybackTime(max(0, info.duration - elapsed)) : ""
        return HStack(spacing: 10 * unit) {
            Text(formatPlaybackTime(elapsed))
                .frame(minWidth: 30 * unit, alignment: .leading)
            LockScreenScrubber(
                progress: current,
                height: 4 * unit,
                onScrub: onSeek,
                onDragChanged: { scrubFraction = $0 }
            )
            .disabled(info.duration <= 0)
            Text(remaining)
                .frame(minWidth: 34 * unit, alignment: .trailing)
        }
        .font(.system(size: 12 * unit, weight: .medium).monospacedDigit())
        .foregroundStyle(Color.white.opacity(0.62))
    }
}

/// Frosted Liquid Glass, so the song stays readable on any wallpaper. A still picture can't
/// sample what's behind it, so there a light tint over the blurred wallpaper stands in.
struct LockScreenGlass: ViewModifier {
    let cornerRadius: CGFloat
    let live: Bool
    /// Clearer glass that shows more of the wallpaper.
    var isClear = false

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if live {
            if #available(macOS 26.0, *) {
                content
                    .glassEffect(isClear ? .clear : .regular, in: shape)
            } else {
                content
                    .background(.ultraThinMaterial, in: shape)
                    .overlay(shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
            }
        } else {
            content
                .background(Color.white.opacity(0.08), in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
        }
    }
}

/// A thin progress bar you can click or drag to move in the song.
struct LockScreenScrubber: View {
    let progress: Double
    let height: CGFloat
    let onScrub: (Double) -> Void
    let onDragChanged: (Double?) -> Void

    @State var dragValue: Double?

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let shown = min(1, max(0, dragValue ?? progress))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.25))
                Capsule()
                    .fill(Color.white.opacity(0.92))
                    .frame(width: CGFloat(shown) * width)
            }
            .frame(height: dragValue == nil ? height : height * 1.8)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = Double(min(max(value.location.x / width, 0), 1))
                        dragValue = fraction
                        onDragChanged(fraction)
                    }
                    .onEnded { value in
                        let fraction = Double(min(max(value.location.x / width, 0), 1))
                        dragValue = nil
                        onDragChanged(nil)
                        onScrub(fraction)
                    }
            )
        }
        .frame(height: height * 4)
        .animation(.easeOut(duration: 0.15), value: dragValue == nil)
    }
}

/// A plain white symbol; a faint circle shows behind it when the pointer is over it. The
/// almost invisible fill makes the whole circle clickable, not just the symbol's own pixels.
struct LockScreenControlButton: View {
    let systemName: String
    let size: CGFloat
    let frame: CGFloat
    let action: () -> Void

    @State var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(Color.white.opacity(hovering ? 1 : 0.85))
                .frame(width: frame, height: frame)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.14 : 0.012)))
                .contentShape(Circle())
        }
        .buttonStyle(IslandButtonStyle())
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

/// A still picture of the lock screen for the README: the background, a stand-in for the
/// system's clock, and the player where it sits.
struct LockScreenRenderView: View {
    let size: CGSize
    let wallpaper: NSImage?
    let info: NowPlayingInfo
    let artwork: NSImage?
    let accent: Color
    let outputSymbol: String
    var style: LockScreenStyle = .bigArtwork
    var scale: CGFloat = 1
    /// What the clock shows.
    var date = Date()

    var body: some View {
        let layout = LockScreenLayout(screenHeight: size.height, style: style, chosenScale: scale)
        ZStack(alignment: .top) {
            background
            clock
            frostedGlass(layout)
            LockScreenPlayerStack(
                info: info,
                artwork: artwork,
                accent: accent,
                layout: layout,
                outputSymbol: outputSymbol,
                live: false
            )
            .frame(width: size.width)
            .padding(.top, layout.top)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var background: some View {
        if let wallpaper = wallpaper {
            Image(nsImage: wallpaper)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: size.width, height: size.height)
                .clipped()
        } else {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.16, blue: 0.32), Color(red: 0.05, green: 0.05, blue: 0.12)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: size.width, height: size.height)
        }
    }

    /// What the glass would show behind the control bar: the wallpaper, blurred.
    private func frostedGlass(_ layout: LockScreenLayout) -> some View {
        background
            .blur(radius: layout.style == .artworkAndCard ? 0 : 24)
            .overlay(Color.black.opacity(layout.style == .artworkAndCard ? 0 : 0.12))
            .mask(
                RoundedRectangle(cornerRadius: layout.glass.corner, style: .continuous)
                    .frame(width: layout.glass.size.width, height: layout.glass.size.height)
                    .padding(.top, layout.top + layout.glass.top)
                    .frame(width: size.width, height: size.height, alignment: .top)
            )
    }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "EEE MMM d"
        return formatter.string(from: date)
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateFormat = "h:mm"
        return formatter.string(from: date)
    }

    /// Like the macOS 27 clock: the short date, then large rounded digits ending about 24% of
    /// the way down the screen.
    private var clock: some View {
        VStack(spacing: -size.height * 0.012) {
            Text(verbatim: dateText)
                .font(.system(size: size.height * 0.03, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.62))
            Text(verbatim: timeText)
                .font(.system(size: size.height * 0.142, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(red: 0.82, green: 0.8, blue: 0.95).opacity(0.72))
        }
        .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 2)
        .padding(.top, size.height * 0.085)
        .frame(width: size.width)
    }
}
