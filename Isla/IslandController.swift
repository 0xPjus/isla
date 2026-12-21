import AppKit
import SwiftUI
import Combine

/// Hosting view that reacts to the first click even though the island panel never becomes
/// the key window (so buttons work without stealing focus from the app you're using).
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    /// The menu shown on a right-click (two-finger click on the trackpad), if any.
    var contextMenuProvider: (() -> NSMenu?)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = contextMenuProvider?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        } else {
            super.rightMouseDown(with: event)
        }
    }
}

/// Owns the island window: positions it on the right screen, decides which mode to show,
/// tracks the pointer for hover-to-expand and shows the short notifications.
final class IslandController {
    let model = IslandModel()
    private(set) var screen: NSScreen?
    var onOpenSettings: (() -> Void)?
    /// Builds the menu for a right-click on the island: playback, Settings, Quit.
    var contextMenuProvider: (() -> NSMenu?)?

    private let settings: AppSettings
    private let nowPlaying: NowPlayingManager
    private let lyrics: LyricsManager
    private let power: PowerMonitor
    private let audio: AudioOutputMonitor
    private let bars: BarEngine
    private let timer: IslandTimer
    private let history: ListeningHistory
    private let shelf: FileShelf
    private var spectrum: AudioSpectrum { bars.spectrum }

    private var panel: NSPanel?
    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?

    private var hoverTimer: Timer?
    private var collapseTimer: Timer?
    private var exitTimer: Timer?
    private var hudTimer: Timer?
    private var pauseTimer: Timer?

    private var isHovering = false
    private var isExpanded = false
    private var frontAppIsFullScreen = false
    private var previewUntil = Date.distantPast
    private var lastNotchSignature = ""
    private var lastTrackKey: String?
    private var swipeDistance: CGFloat = 0
    private var swipeVertical: CGFloat = 0
    private var swipeHandled = false
    private var scrollMonitor: Any?
    private var refreshScheduled = false
    private let startDate = Date()
    /// The app whose menus are in the menu bar (its bundle identifier).
    private var frontAppID: String? = MenuBarSpace.frontAppID

    private var dragMonitor: Any?
    /// The drag pasteboard's count between drags. A different one means something is dragged.
    private var dragCount = NSPasteboard(name: .drag).changeCount
    private var dragChecks = 0
    private var lastDragCheck = Date.distantPast
    private var isFileDrag = false
    private var dragTimer: Timer?
    private var dragReleased: Date?
    /// The island shows where to drop the file.
    private var dropActive = false
    /// Closes the island when a shortcut opened it and the pointer never came.
    private var closeTimer: Timer?

    init(
        settings: AppSettings,
        nowPlaying: NowPlayingManager,
        lyrics: LyricsManager,
        power: PowerMonitor,
        audio: AudioOutputMonitor,
        bars: BarEngine,
        timer: IslandTimer,
        history: ListeningHistory,
        shelf: FileShelf
    ) {
        self.settings = settings
        self.nowPlaying = nowPlaying
        self.lyrics = lyrics
        self.power = power
        self.audio = audio
        self.bars = bars
        self.timer = timer
        self.history = history
        self.shelf = shelf
    }

    func start() {
        lastNotchSignature = notchSignature()
        buildPanel()
        updateScreen()
        observe()
        installMouseMonitors()
        refresh()
    }

    /// Called whenever a setting changes.
    func settingsChanged() {
        let signature = notchSignature()
        if signature != lastNotchSignature {
            lastNotchSignature = signature
            // Show the island for a moment so a new size or style can be seen while choosing it.
            previewUntil = Date().addingTimeInterval(2.5)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
                self?.refresh()
            }
        }
        updateScreen()
        let isOff: Bool
        switch model.panel {
        case .none: isOff = false
        case .sound: isOff = !settings.soundPanelEnabled
        case .timer: isOff = !settings.timerEnabled
        case .shelf: isOff = !settings.shelfEnabled
        }
        if isOff { model.panel = .none }
        refresh()
    }

    private func notchSignature() -> String {
        let size = settings.notchSize
        return "\(settings.notchlessStyle.rawValue)|\(size.width)|\(size.height)|\(settings.idleBehavior.rawValue)"
    }

    // MARK: - Window

    private func buildPanel() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 320),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        // Above the menu bar, below menus and the screen saver.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.becomesKeyOnlyIfNeeded = true

        let root = IslandRootView(
            model: model,
            nowPlaying: nowPlaying,
            lyrics: lyrics,
            power: power,
            settings: settings,
            audio: audio,
            bars: bars,
            timer: timer,
            history: history,
            shelf: shelf,
            actions: makeActions()
        )
        let host = IslandHostingView(rootView: root)
        host.contextMenuProvider = { [weak self] in self?.contextMenuProvider?() }
        host.sizingOptions = []
        let drop = IslandDropView(frame: NSRect(origin: .zero, size: panel.frame.size))
        drop.onMove = { [weak self] point in self?.dropMoved(to: point) ?? false }
        drop.onDrop = { [weak self] board in self?.dropped(board) ?? false }
        host.frame = drop.bounds
        host.autoresizingMask = [.width, .height]
        drop.addSubview(host)
        panel.contentView = drop
        panel.orderFrontRegardless()
        self.panel = panel
    }

    private func makeActions() -> IslandActions {
        IslandActions(
            playPause: { [weak self] in self?.nowPlaying.playPause() },
            next: { [weak self] in self?.nowPlaying.next() },
            previous: { [weak self] in self?.nowPlaying.previous() },
            seek: { [weak self] fraction in self?.nowPlaying.seek(toFraction: fraction) },
            openPlayer: { [weak self] in self?.nowPlaying.openPlayer() },
            expand: { [weak self] in self?.setExpanded(true) },
            toggleLyrics: { [weak self] in self?.settings.showLyrics.toggle() },
            openSettings: { [weak self] in self?.onOpenSettings?() },
            openApp: { bundleID in IslandController.openApp(bundleID) },
            togglePanel: { [weak self] panel in self?.togglePanel(panel) }
        )
    }

    func togglePanel(_ panel: PlayerPanel) {
        model.panel = model.panel == panel ? .none : panel
        panelOpened()
        refresh()
    }

    private func panelOpened() {
        switch model.panel {
        case .sound: audio.refreshSound()
        case .shelf: shelf.refresh()
        default: break
        }
    }

    /// A shortcut: opens the island with this panel, or closes it when that's what's open.
    /// Without the pointer on it, it closes by itself after a while.
    func toggleFromKeyboard(_ panel: PlayerPanel) {
        if isExpanded && (panel == .none || model.panel == panel) {
            setExpanded(false)
            return
        }
        model.panel = panel
        panelOpened()
        if isExpanded {
            refresh()
        } else {
            setExpanded(true)
        }
        closeUnlessHovered(after: 8)
    }

    private func closeUnlessHovered(after seconds: TimeInterval) {
        closeTimer?.invalidate()
        closeTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self = self, self.isExpanded, !self.isHovering else { return }
            if NSEvent.pressedMouseButtons != 0 && !self.shelf.isDraggingOut {
                self.closeUnlessHovered(after: 1)
            } else {
                self.setExpanded(false)
            }
        }
    }

    static func openApp(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    func updateScreen() {
        guard let panel = panel else { return }
        let target = pickScreen()
        screen = target
        let metrics = target.map { ScreenMetrics(screen: $0) } ?? ScreenMetrics.fallback
        if model.metrics != metrics {
            model.metrics = metrics
        }
        let size = panelSize(for: metrics)
        if model.panelSize != size {
            model.panelSize = size
        }
        let frame = NSRect(
            x: (metrics.frame.midX - size.width / 2).rounded(),
            y: metrics.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
    }

    private func pickScreen() -> NSScreen? {
        let screens = NSScreen.screens
        if settings.displayChoice == .builtIn, let builtIn = screens.first(where: { IslandController.isBuiltIn($0) }) {
            return builtIn
        }
        // The first screen is the one with the menu bar.
        return screens.first ?? NSScreen.main
    }

    static func isBuiltIn(_ screen: NSScreen) -> Bool {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return false
        }
        return CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) != 0
    }

    // MARK: - Layout

    private func panelSize(for metrics: ScreenMetrics) -> CGSize {
        let expanded = layout(for: .expanded, metrics: metrics, forceMusic: true, forcePanel: true)
        let hud = layout(for: .hud, metrics: metrics)
        let width = max(expanded.size.width, hud.size.width) + 80
        let height = max(expanded.size.height + expanded.topGap, hud.size.height + hud.topGap) + 40
        return CGSize(width: width.rounded(), height: height.rounded())
    }

    /// The small island with the current settings, for the preview in Settings.
    func previewLayout() -> IslandLayout {
        layout(for: .compact, metrics: model.metrics, liveLyric: false, allowTight: false, allowTimer: false)
    }

    private func layout(
        for mode: IslandMode,
        metrics m: ScreenMetrics,
        forceMusic: Bool = false,
        forcePanel: Bool = false,
        liveLyric: Bool? = nil,
        allowTight: Bool = true,
        allowTimer: Bool = true
    ) -> IslandLayout {
        let floating = !m.hasNotch && settings.notchlessStyle == .floating
        // Attached style without a real notch: draw one, sized like a MacBook Air or Pro notch.
        let drawnNotch = !m.hasNotch && !floating
        let notchWidth: CGFloat = m.hasNotch ? m.notchWidth : (drawnNotch ? CGFloat(settings.notchSize.width) : 0)
        let notchHeight: CGFloat = m.hasNotch ? m.notchHeight : (drawnNotch ? CGFloat(settings.notchSize.height) : 0)
        let notchLike = m.hasNotch || drawnNotch
        let topGap: CGFloat = floating ? 4 : 0
        let barHeight: CGFloat = notchLike ? notchHeight : 28
        let contentTop: CGFloat = m.hasNotch ? m.notchHeight + 6 : (floating ? 14 : 12)

        func make(_ size: CGSize, ear: CGFloat, bottom: CGFloat, round: CGFloat) -> IslandLayout {
            if floating {
                return IslandLayout(
                    size: size,
                    earRadius: 0,
                    topRadius: round,
                    bottomRadius: round,
                    topGap: topGap,
                    contentTop: contentTop
                )
            }
            return IslandLayout(
                size: size,
                earRadius: ear,
                topRadius: 0,
                bottomRadius: bottom,
                topGap: 0,
                contentTop: contentTop
            )
        }

        switch mode {
        case .hidden:
            let height = barHeight * 0.7
            return make(CGSize(width: 80, height: height), ear: 0, bottom: height / 2, round: height / 2)

        case .idle:
            if m.hasNotch {
                return IslandLayout(
                    size: CGSize(width: m.notchWidth, height: m.notchHeight),
                    earRadius: 0,
                    topRadius: 0,
                    bottomRadius: 9,
                    topGap: 0,
                    contentTop: contentTop
                )
            }
            if drawnNotch {
                // A MacBook-style notch: small ears at the top, rounded bottom corners.
                // The ears sit outside the chosen width, so the body matches the real notch.
                return make(CGSize(width: notchWidth + 10, height: notchHeight), ear: 5, bottom: 10, round: 10)
            }
            let height = max(barHeight - 8, 16)
            return make(CGSize(width: 92, height: height), ear: 4, bottom: height / 2, round: height / 2)

        case .compact:
            let lyricRow: CGFloat = (liveLyric ?? model.showLiveLyric) ? IslandSizes.liveLyricRow : 0
            let height = barHeight + lyricRow
            var width: CGFloat
            if notchLike {
                width = notchWidth + 2 * (barHeight + 16)
            } else {
                if settings.compactText == .none {
                    width = 152
                } else if settings.compactText == .titleAndArtist && settings.artistPlacement == .beside {
                    // One longer line needs a little more room.
                    width = 280
                } else {
                    width = 236
                }
            }
            // The time left sits next to the bars. Around a real notch both sides grow, so the
            // camera stays in the middle.
            let timerRoom: CGFloat = allowTimer && showsTimer ? CompactTimerBadge.width + 7 : 0
            width += m.hasNotch ? 2 * timerRoom : timerRoom
            if allowTight, let tight = tightCompactWidth(normal: width, rowHeight: barHeight, ear: floating ? 0 : 6, extra: timerRoom, metrics: m) {
                width = tight
            }
            let bottom: CGFloat = lyricRow > 0 ? 16 : min(barHeight * 0.45, 14)
            let round: CGFloat = lyricRow > 0 ? 18 : barHeight / 2
            return make(CGSize(width: width, height: height), ear: 6, bottom: bottom, round: round)

        case .timer:
            if m.hasNotch {
                let width = notchWidth + 2 * (CompactTimerBadge.width + 18)
                return make(CGSize(width: width, height: barHeight), ear: 6, bottom: 12, round: 12)
            }
            let height = drawnNotch ? notchHeight : max(barHeight - 2, 24)
            return make(CGSize(width: 132, height: height), ear: 6, bottom: min(height * 0.45, 14), round: height / 2)

        case .shelf:
            if m.hasNotch {
                return make(CGSize(width: notchWidth + 2 * 42, height: barHeight), ear: 6, bottom: 12, round: 12)
            }
            let height = drawnNotch ? notchHeight : max(barHeight - 2, 24)
            return make(CGSize(width: 92, height: height), ear: 6, bottom: min(height * 0.45, 14), round: height / 2)

        case .drop:
            let width = max(440, notchWidth + 190)
            let height = contentTop + IslandSizes.panel + IslandSizes.bottomPadding + 4
            return make(CGSize(width: width, height: height), ear: 10, bottom: 30, round: 32)

        case .expanded:
            let width = max(440, notchWidth + 190)
            let hasMusic = forceMusic || nowPlaying.info != nil
            var body: CGFloat = hasMusic ? IslandSizes.expandedMusicBody : IslandSizes.expandedIdleBody
            if forcePanel || model.panel != .none {
                body += IslandSizes.panelBlock
            } else if hasMusic && model.showLyricsSection {
                body += IslandSizes.lyricsBlock
            }
            let height = contentTop + body + IslandSizes.bottomPadding
            return make(CGSize(width: width, height: height), ear: 10, bottom: 26, round: 28)

        case .hud:
            let width = max(370, notchWidth + 160)
            let height = contentTop + IslandSizes.hudBody + IslandSizes.hudBottomPadding
            return make(CGSize(width: width, height: height), ear: 8, bottom: 22, round: 24)
        }
    }

    /// The small island's width while an app from the long-menus list is in front (Settings,
    /// Island), or nil otherwise. Then it shows only the song's name, kept short, so more of
    /// that app's menus stay visible.
    private func tightCompactWidth(normal: CGFloat, rowHeight: CGFloat, ear: CGFloat, extra: CGFloat, metrics m: ScreenMetrics) -> CGFloat? {
        guard settings.makeRoomForMenus, !m.hasNotch, settings.compactText != .none,
              let front = frontAppID, settings.narrowApps.contains(front),
              let info = nowPlaying.info else { return nil }
        let text = CompactMusicView.tightText(for: info, choice: settings.compactText)
        let font = NSFont.systemFont(ofSize: CompactMusicView.singleLineFontSize, weight: .semibold)
        let textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 2
        let fixed = 2 * ear + CompactMusicView.widthWithoutText(rowHeight: rowHeight) + extra
        // Longer names are cut short, so the island stays small.
        return min(normal, fixed + min(textWidth, 96)).rounded()
    }

    // MARK: - The app in front

    private func frontAppChanged(_ notification: Notification) {
        let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        let id = app?.bundleIdentifier ?? MenuBarSpace.frontAppID
        guard id != frontAppID else { return }
        frontAppID = id
        refresh()
    }

    // MARK: - State

    private func observe() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateScreen()
            self?.refresh()
        })

        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.panel?.orderFrontRegardless()
            self?.scheduleFullScreenCheck()
        })
        observers.append(workspace.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.scheduleFullScreenCheck()
            self?.frontAppChanged(notification)
        })
        observers.append(workspace.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateScreen()
            self?.refresh()
        })

        nowPlaying.objectWillChange
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)
        lyrics.objectWillChange
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)

        timer.objectWillChange
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)
        shelf.objectWillChange
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &cancellables)
        timer.onFinish = { [weak self] length in self?.timerFinished(length: length) }

        power.onPluggedIn = { [weak self] percent in self?.pluggedIn(percent: percent) }
        power.onLowBattery = { [weak self] percent in self?.lowBattery(percent: percent) }
        audio.onChange = { [weak self] old, new in self?.outputChanged(from: old, to: new) }
    }

    /// `objectWillChange` fires before the new value is stored, so refresh on the next turn
    /// of the run loop. Several changes in a row collapse into one refresh.
    private func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.refreshScheduled = false
            self.refresh()
        }
    }

    func refresh() {
        let info = nowPlaying.info

        let lyricsDisplayable: Bool
        switch lyrics.state {
        case .synced, .loading, .plain, .instrumental:
            lyricsDisplayable = true
        default:
            lyricsDisplayable = false
        }
        let showSection = settings.showLyrics && info != nil && lyricsDisplayable
        if model.showLyricsSection != showSection {
            model.showLyricsSection = showSection
        }
        let live = settings.liveLyrics && (info?.isPlaying ?? false) && lyrics.state.hasSyncedLines
        if model.showLiveLyric != live {
            model.showLiveLyric = live
        }

        checkSongChange(info)

        if model.showsTimer != showsTimer {
            model.showsTimer = showsTimer
        }
        let mode = evaluateMode()
        if model.mode != mode {
            model.mode = mode
        }
        // Listen to the sound only while the bars are on screen and music plays.
        let barsVisible = mode == .compact || mode == .expanded || (mode == .hud && (model.hud?.isSong ?? false))
        spectrum.setWanted(settings.barMotion == .sound && (info?.isPlaying ?? false) && barsVisible)
        // The tempo is the fallback for the real sound too, so it's looked up in both modes.
        bars.tempo.update(for: info, enabled: settings.barMotion != .simple)
        let newLayout = layout(for: mode, metrics: model.metrics)
        // Narrower than usual means it's making room for the menu bar: song name only.
        let tight = mode == .compact
            && newLayout.size.width < layout(for: .compact, metrics: model.metrics, allowTight: false).size.width
        if model.compactTight != tight {
            model.compactTight = tight
        }
        if model.layout != newLayout {
            model.layout = newLayout
        }
        updateMouse(at: NSEvent.mouseLocation)
        schedulePauseCheck()
    }

    /// Shows the new song for a moment when the track changes, like the iPhone does.
    private func checkSongChange(_ info: NowPlayingInfo?) {
        // A player closing or a blank title between songs doesn't count as a new song.
        guard let current = info, !current.title.isEmpty else { return }
        let key = "\(current.title)\u{1F}\(current.artist)"
        guard key != lastTrackKey else { return }
        let hadTrack = lastTrackKey != nil
        lastTrackKey = key
        guard let info = info, info.isPlaying, hadTrack, settings.songPeek,
              !isExpanded, !(settings.hideInFullScreen && frontAppIsFullScreen),
              Date().timeIntervalSince(startDate) > 3 else { return }
        // Don't cover a more important notification.
        if let hud = model.hud, !hud.isSong { return }
        DispatchQueue.main.async { [weak self] in
            self?.showHUD(.song(title: info.title, artist: info.artist), duration: 3, haptic: false)
        }
    }

    private var showsTimer: Bool { timer.isActive && settings.timerInSmallIsland }

    private func evaluateMode() -> IslandMode {
        if dropActive { return .drop }
        if isExpanded { return .expanded }
        if model.hud != nil { return .hud }
        if settings.hideInFullScreen && frontAppIsFullScreen { return .hidden }
        if musicVisible() { return .compact }
        if showsTimer { return .timer }
        if settings.shelfEnabled && settings.shelfInSmallIsland && !shelf.items.isEmpty { return .shelf }
        if model.metrics.hasNotch { return .idle }
        if Date() < previewUntil { return .idle }
        return settings.idleBehavior == .pill ? .idle : .hidden
    }

    private func musicVisible() -> Bool {
        guard let info = nowPlaying.info else { return false }
        if info.isPlaying { return true }
        let timeout = settings.pausedTimeout
        if timeout == .always { return true }
        guard let since = nowPlaying.pausedSince else { return true }
        return Date().timeIntervalSince(since) < Double(timeout.rawValue)
    }

    /// Re-evaluates the mode when paused music should disappear.
    private func schedulePauseCheck() {
        pauseTimer?.invalidate()
        pauseTimer = nil
        guard let info = nowPlaying.info, !info.isPlaying,
              let since = nowPlaying.pausedSince,
              settings.pausedTimeout != .always else { return }
        let remaining = Double(settings.pausedTimeout.rawValue) - Date().timeIntervalSince(since)
        guard remaining > 0 else { return }
        pauseTimer = Timer.scheduledTimer(withTimeInterval: remaining + 0.1, repeats: false) { [weak self] _ in
            self?.refresh()
        }
    }

    // MARK: - Full screen

    /// Full screen apps animate into their own Space, so check shortly after and once more
    /// when the animation has surely finished.
    private func scheduleFullScreenCheck() {
        for delay in [0.4, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.checkFullScreen()
            }
        }
    }

    private func checkFullScreen() {
        let fullScreen = screen.map { IslandController.frontAppCoversScreen($0) } ?? false
        guard fullScreen != frontAppIsFullScreen else { return }
        frontAppIsFullScreen = fullScreen
        refresh()
    }

    /// True when the frontmost app has a normal window covering the whole screen, menu bar
    /// area included, which only happens in full screen. Window sizes and owners are
    /// readable without the Screen Recording permission.
    static func frontAppCoversScreen(_ screen: NSScreen) -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return false }
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        // Window bounds use a top-left origin on the primary display.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let target = CGRect(
            x: screen.frame.minX,
            y: primaryHeight - screen.frame.maxY,
            width: screen.frame.width,
            height: screen.frame.height
        )
        for window in windows {
            guard let owner = window[kCGWindowOwnerPID as String] as? Int32, owner == front.processIdentifier,
                  let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                  let boundsInfo = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary) else { continue }
            if abs(bounds.minX - target.minX) < 2, abs(bounds.minY - target.minY) < 2,
               abs(bounds.width - target.width) < 2, abs(bounds.height - target.height) < 2 {
                return true
            }
        }
        return false
    }

    // MARK: - Pointer

    private func installMouseMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            self?.updateMouse(at: NSEvent.mouseLocation)
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            self?.updateMouse(at: NSEvent.mouseLocation)
            return event
        }
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged]) { [weak self] event in
            if event.type == .leftMouseDown {
                self?.mousePressed()
            } else {
                self?.watchDrag()
            }
        }
        // Scroll events only reach Isla while the pointer is on the island.
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            self?.handleScroll(event)
            return event
        }
    }

    // MARK: - Files dragged to the island

    private func mousePressed() {
        guard !isFileDrag else { return }
        // A new press means a drag from the shelf is over, even if its end went unnoticed.
        if shelf.isDraggingOut {
            shelf.dragEnded([], accepted: false)
        }
        dragCount = NSPasteboard(name: .drag).changeCount
        dragChecks = 0
    }

    /// Something is dragged somewhere. When it's a file, the island opens as it gets close.
    private func watchDrag() {
        guard settings.shelfEnabled, !shelf.isDraggingOut else { return }
        if !isFileDrag {
            // Moving a window or selecting text doesn't change the drag pasteboard. When it does
            // change, its types can take a moment to appear, so look a few times.
            guard dragChecks < 20, Date().timeIntervalSince(lastDragCheck) > 0.04 else { return }
            lastDragCheck = Date()
            let board = NSPasteboard(name: .drag)
            guard board.changeCount != dragCount else { return }
            dragChecks += 1
            guard FileShelf.holdsFiles(board) else { return }
            startFileDrag()
        }
        updateDrop(at: NSEvent.mouseLocation)
    }

    private func startFileDrag() {
        isFileDrag = true
        dragReleased = nil
        dragTimer?.invalidate()
        // Follows the pointer even if an event goes missing, and notices the button being let
        // go. The drop itself can arrive a moment after that.
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if NSEvent.pressedMouseButtons & 1 != 0 {
                self.dragReleased = nil
                self.updateDrop(at: NSEvent.mouseLocation)
                self.updateMouse(at: NSEvent.mouseLocation)
            } else if let released = self.dragReleased {
                if Date().timeIntervalSince(released) > 0.5 { self.endFileDrag() }
            } else {
                self.dragReleased = Date()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragTimer = timer
    }

    private func endFileDrag() {
        dragTimer?.invalidate()
        dragTimer = nil
        dragReleased = nil
        isFileDrag = false
        dragCount = NSPasteboard(name: .drag).changeCount
        dragChecks = 0
        setDropActive(false)
    }

    /// Opens the drop zone near the island, and closes it a bit further away.
    private func updateDrop(at point: NSPoint) {
        let frame = model.metrics.frame
        let depth: CGFloat = dropActive ? model.layout.size.height + model.layout.topGap + 50 : 80
        let isNear = abs(point.x - frame.midX) < (dropActive ? 280 : 210)
            && point.y > frame.maxY - depth
            && point.y <= frame.maxY + 1
            && !(settings.hideInFullScreen && frontAppIsFullScreen)
        setDropActive(isNear)
    }

    private func setDropActive(_ active: Bool) {
        guard dropActive != active else { return }
        dropActive = active
        model.dropSide = nil
        hoverTimer?.invalidate()
        hoverTimer = nil
        if active && settings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        refresh()
    }

    /// The file is over the island at this point (or left it). Returns whether it can land there.
    private func dropMoved(to point: NSPoint?) -> Bool {
        guard settings.shelfEnabled, let point = point else {
            if model.dropSide != nil { model.dropSide = nil }
            return false
        }
        if !isFileDrag { startFileDrag() }
        setDropActive(true)
        let size = model.layout.size
        let middle = model.panelSize.width / 2
        let isInside = abs(point.x - middle) <= size.width / 2
            && point.y >= model.panelSize.height - size.height - model.layout.topGap - 6
        let side: DropSide? = isInside ? (settings.shelfOffersAirDrop && point.x > middle ? .airDrop : .shelf) : nil
        if model.dropSide != side { model.dropSide = side }
        return side != nil
    }

    private func dropped(_ board: NSPasteboard) -> Bool {
        let side = model.dropSide ?? .shelf
        let isTaken = shelf.read(board) { [weak self] urls, areCopies in
            if side == .airDrop {
                // Once the drag is over, so the app it came from isn't kept waiting.
                DispatchQueue.main.async { FileShelf.airDrop(urls) }
            } else {
                self?.shelf.add(urls, isCopy: areCopies)
            }
        }
        endFileDrag()
        if isTaken && side == .shelf {
            model.panel = .shelf
            if isExpanded {
                refresh()
            } else {
                setExpanded(true)
            }
            closeUnlessHovered(after: 2.5)
        }
        return isTaken
    }

    /// Two-finger swipe on the island: left for the next song, right for the previous one.
    private func handleScroll(_ event: NSEvent) {
        // With a panel open, two fingers scroll its files or outputs instead.
        guard settings.swipeToSkip, isHovering, nowPlaying.info != nil, model.panel == .none,
              model.mode == .compact || model.mode == .expanded || model.mode == .hud else { return }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            swipeDistance = 0
            swipeVertical = 0
            swipeHandled = false
        }
        // Ignore the momentum that continues after the fingers leave the trackpad.
        guard event.momentumPhase.isEmpty, event.hasPreciseScrollingDeltas else { return }
        // With natural scrolling the deltas follow the fingers; flip them otherwise.
        let horizontal = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        swipeDistance += horizontal
        swipeVertical += abs(event.scrollingDeltaY)
        if !swipeHandled && abs(swipeDistance) > 60 && abs(swipeDistance) > swipeVertical * 1.4 {
            swipeHandled = true
            let direction: CGFloat = swipeDistance < 0 ? -1 : 1
            if direction < 0 {
                nowPlaying.next()
            } else {
                nowPlaying.previous()
            }
            // A small push in the swipe's direction, so the island answers before the player does.
            model.swipeNudge = direction
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) { [weak self] in
                self?.model.swipeNudge = 0
            }
            if settings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            swipeDistance = 0
            swipeVertical = 0
            swipeHandled = false
        }
    }

    /// The area that reacts to the pointer: the island plus a small margin, reaching up to
    /// the screen's top edge so you can "throw" the pointer up there.
    private func interactiveRect() -> CGRect {
        let metrics = model.metrics
        let layout = model.layout
        let width = layout.size.width + 12
        let height = layout.size.height + layout.topGap + 6
        return CGRect(
            x: metrics.frame.midX - width / 2,
            y: metrics.frame.maxY - height,
            width: width,
            height: height
        )
    }

    private func updateMouse(at point: NSPoint) {
        guard let panel = panel else { return }
        let inside = model.mode != .hidden && interactiveRect().contains(point)
        // Outside the island every click goes straight through to the apps below.
        if panel.ignoresMouseEvents == inside {
            panel.ignoresMouseEvents = !inside
        }
        if inside && !isHovering {
            isHovering = true
            model.isHovering = true
            beginHover()
        } else if !inside && isHovering {
            isHovering = false
            model.isHovering = false
            endHover()
        }
    }

    private func beginHover() {
        collapseTimer?.invalidate()
        collapseTimer = nil
        guard settings.expandOnHover, !isExpanded, !dropActive else { return }
        hoverTimer?.invalidate()
        hoverTimer = Timer.scheduledTimer(withTimeInterval: max(0.02, settings.hoverDelay), repeats: false) { [weak self] _ in
            guard let self = self, self.isHovering else { return }
            self.setExpanded(true)
        }
    }

    private func endHover() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        guard isExpanded else { return }
        scheduleCollapse()
    }

    private func scheduleCollapse() {
        collapseTimer?.invalidate()
        collapseTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
            guard let self = self, !self.isHovering else { return }
            // Still dragging a slider: wait until the button is let go. For a file on its way
            // out of the shelf, the island gets out of the way instead.
            if NSEvent.pressedMouseButtons != 0 && !self.shelf.isDraggingOut {
                self.scheduleCollapse()
                return
            }
            self.setExpanded(false)
        }
    }

    func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        isExpanded = expanded
        if !expanded {
            model.panel = .none
        } else if model.panel == .none, settings.shelfEnabled, !shelf.items.isEmpty,
                  nowPlaying.info == nil, !timer.isActive {
            // Only the shelf has something to show.
            model.panel = .shelf
            shelf.refresh()
        }
        hoverTimer?.invalidate()
        hoverTimer = nil
        exitTimer?.invalidate()
        exitTimer = nil
        if expanded {
            if settings.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            // Safety net in case a mouse event is missed while the pointer leaves.
            exitTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
                self?.updateMouse(at: NSEvent.mouseLocation)
            }
        }
        refresh()
    }

    // MARK: - Notifications in the island

    func showHUD(_ content: HUDContent, duration: TimeInterval, haptic: Bool = true) {
        model.hud = content
        if haptic && settings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        hudTimer?.invalidate()
        hudTimer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.model.hud = nil
            self.refresh()
        }
        refresh()
    }

    /// Says hello in the island after an install or an update. Returns true on the very first
    /// launch.
    @discardableResult
    func showWelcomeIfNeeded() -> Bool {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
        let key = "welcomedVersion"
        let previous = UserDefaults.standard.string(forKey: key)
        guard previous != version else { return false }
        UserDefaults.standard.set(version, forKey: key)
        let content: HUDContent
        if previous == nil {
            content = .message(title: "Isla is running", subtitle: "Play some music and it shows up here", symbol: "sparkles")
        } else {
            let subtitle = settings.showMenuBarIcon
                ? "See what's new in Settings"
                : "Right-click the island for Settings"
            content = .message(title: "Isla updated to \(version)", subtitle: subtitle, symbol: "sparkles")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.showHUD(content, duration: 4.5)
        }
        return previous == nil
    }

    private func outputChanged(from old: OutputDevice?, to new: OutputDevice?) {
        if old?.uid != new?.uid {
            spectrum.restartIfRunning()
        }
        guard settings.airpodsHUD, let new = new, new.isBluetooth, new.uid != old?.uid else { return }
        // Ignore the device that was already connected when Isla started.
        guard Date().timeIntervalSince(startDate) > 3 else { return }
        model.airpodsBattery = nil
        model.airpodsVolume = AudioOutputMonitor.volume(of: new.id)
        showHUD(.airpods(name: new.name, symbol: AudioOutputMonitor.headphoneSymbol(for: new.name)), duration: 5)
        fetchBattery(for: new.name, attempt: 1)
    }

    /// AirPods report their battery a moment after connecting, so try a few times.
    private func fetchBattery(for name: String, attempt: Int) {
        BluetoothBattery.fetch(deviceName: name) { [weak self] levels in
            guard let self = self, let hud = self.model.hud, hud.isAirPods else { return }
            if let levels = levels, !levels.isEmpty {
                self.model.airpodsBattery = levels
            } else if attempt < 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                    self?.fetchBattery(for: name, attempt: attempt + 1)
                }
            }
        }
    }

    private func timerFinished(length: Double) {
        let pauses = settings.timerPausesMusic && (nowPlaying.info?.isPlaying ?? false)
        if pauses {
            nowPlaying.playPause()
        } else if settings.timerChime {
            NSSound(named: NSSound.Name(settings.timerSound))?.play()
        }
        let subtitle = pauses ? "Isla paused your music" : "Your \(Int(length / 60)) minute timer is done"
        showHUD(.message(title: "Time's up", subtitle: subtitle, symbol: "timer"), duration: 8)
    }

    private func pluggedIn(percent: Int) {
        guard settings.chargingHUD, Date().timeIntervalSince(startDate) > 2 else { return }
        showHUD(.charging(percent: percent), duration: 3)
    }

    private func lowBattery(percent: Int) {
        guard settings.batteryAlerts else { return }
        showHUD(.lowBattery(percent: percent), duration: 4)
    }
}
