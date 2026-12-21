import AppKit
import SwiftUI
import Combine

/// Creates and connects every part of the app: the island, the menu bar icon,
/// the settings window and the background monitors.
final class AppCoordinator: NSObject {
    let settings = AppSettings()
    let nowPlaying = NowPlayingManager()
    let lyrics = LyricsManager()
    let power = PowerMonitor()
    let audio = AudioOutputMonitor()
    let spectrum = AudioSpectrum()
    let tempo = TempoProvider()
    lazy var bars = BarEngine(spectrum: spectrum, tempo: tempo, motion: settings.barMotion)
    lazy var lockScreen = LockScreenController(settings: settings, nowPlaying: nowPlaying, bars: bars, audio: audio)
    let settingsRouter = SettingsRouter()
    let timer = IslandTimer()
    let history = ListeningHistory()
    let shelf = FileShelf()
    let shortcuts = ShortcutCenter()

    private var island: IslandController?
    private let corners = ScreenCornersController()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var lastSourceMode: MusicSourceMode?

    func start() {
        let island = IslandController(
            settings: settings,
            nowPlaying: nowPlaying,
            lyrics: lyrics,
            power: power,
            audio: audio,
            bars: bars,
            timer: timer,
            history: history,
            shelf: shelf
        )
        island.onOpenSettings = { [weak self] in self?.showSettings() }
        island.contextMenuProvider = { [weak self] in self?.buildMenu() }
        self.island = island

        setupMainMenu()
        updateStatusItem()
        lockScreen.start()

        spectrum.sensitivity = settings.visualizerSensitivity
        lastSourceMode = settings.musicSource
        applyFeatureSettings()
        history.bind(to: nowPlaying)
        nowPlaying.start(mode: settings.musicSource)
        lyrics.bind(to: nowPlaying)
        lyrics.setEnabled(wantsLyrics, current: nowPlaying.info)
        power.start()
        audio.start()
        island.start()
        updateCorners()
        shortcuts.perform = { [weak self] action in self?.perform(action) }
        shortcuts.start()
        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.settingsChanged() }
            .store(in: &cancellables)
        nowPlaying.$info
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)
        timer.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.rebuildMenu() }
            .store(in: &cancellables)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )

        // Isla has no Dock icon and hides when nothing plays, so the first launch shows Settings.
        if island.showWelcomeIfNeeded() {
            settingsRouter.pane = .general
            showSettings()
        }
    }

    func stop() {
        lockScreen.stop()
        spectrum.shutdown()
        nowPlaying.stop()
        history.save()
    }

    private func applyFeatureSettings() {
        nowPlaying.tidiesNames = settings.tidyNames
        nowPlaying.findsCovers = settings.findCovers
        history.isEnabled = settings.keepHistory
        shelf.keepsFiles = settings.shelfKeepsFiles
        shelf.alwaysCopies = settings.shelfAlwaysCopies
        shortcuts.isEnabled = settings.shortcutsEnabled
        if !settings.timerEnabled && timer.isActive {
            timer.cancel()
        }
    }

    private func perform(_ action: ShortcutAction) {
        switch action {
        case .open:
            island?.toggleFromKeyboard(.none)
        case .playPause:
            nowPlaying.playPause()
        case .next:
            nowPlaying.next()
        case .previous:
            nowPlaying.previous()
        case .timer:
            if settings.timerEnabled { island?.toggleFromKeyboard(.timer) }
        case .shelf:
            if settings.shelfEnabled { island?.toggleFromKeyboard(.shelf) }
        }
    }

    private func settingsChanged() {
        applyFeatureSettings()
        spectrum.sensitivity = settings.visualizerSensitivity
        if bars.motion != settings.barMotion {
            bars.motion = settings.barMotion
        }
        island?.settingsChanged()
        if lastSourceMode != settings.musicSource {
            lastSourceMode = settings.musicSource
            nowPlaying.apply(mode: settings.musicSource)
        }
        lyrics.setEnabled(wantsLyrics, current: nowPlaying.info)
        updateCorners()
        updateStatusItem()
        rebuildMenu()
    }

    @objc private func screensChanged() {
        // Let the island pick its screen first, then follow it.
        DispatchQueue.main.async { [weak self] in
            self?.updateCorners()
        }
    }

    private func updateCorners() {
        corners.update(
            enabled: settings.roundCorners,
            radius: CGFloat(settings.cornerRadius),
            screen: island?.screen
        )
    }

    // MARK: - Menu bar icon

    /// Shows or removes the menu bar icon, following the setting. Without it, Settings is a
    /// right-click on the island away, or opening Isla again from Applications or Spotlight.
    private func updateStatusItem() {
        if settings.showMenuBarIcon {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = AppCoordinator.statusImage()
            item.button?.toolTip = "Isla"
            statusItem = item
            rebuildMenu()
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func rebuildMenu() {
        guard let statusItem = statusItem else { return }
        statusItem.menu = buildMenu()
    }

    /// The menu of the menu bar icon, also shown when the island is right-clicked.
    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        if let info = nowPlaying.info {
            let title = info.artist.isEmpty ? info.title : "\(info.title) · \(info.artist)"
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            menu.addItem(makeItem(info.isPlaying ? "Pause" : "Play", action: #selector(menuPlayPause)))
            menu.addItem(makeItem("Next Track", action: #selector(menuNext)))
            menu.addItem(makeItem("Previous Track", action: #selector(menuPrevious)))
        } else {
            let header = NSMenuItem(title: "Nothing playing", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
        }
        menu.addItem(NSMenuItem.separator())
        if settings.timerEnabled {
            menu.addItem(makeTimerItem())
        }
        if settings.keepHistory {
            menu.addItem(makeItem("Your Music", action: #selector(showYourMusic)))
        }
        if settings.timerEnabled || settings.keepHistory {
            menu.addItem(NSMenuItem.separator())
        }

        menu.addItem(makeItem("Settings…", action: #selector(showSettings), key: ","))
        menu.addItem(makeItem("What's New", action: #selector(showWhatsNew)))
        let login = makeItem("Launch at Login", action: #selector(toggleLaunchAtLogin))
        login.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(login)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(makeItem("Quit Isla", action: #selector(quit), key: "q"))
        return menu
    }

    private func makeTimerItem() -> NSMenuItem {
        let menu = NSMenu()
        if timer.isActive {
            menu.addItem(makeItem(timer.isRunning ? "Pause" : "Resume", action: #selector(menuTimerPause)))
            menu.addItem(makeItem("Add 5 Minutes", action: #selector(menuTimerAdd)))
            menu.addItem(makeItem("Cancel", action: #selector(menuTimerCancel)))
        } else {
            for minutes in settings.timerMinutes {
                let item = makeItem(minutes == 1 ? "1 Minute" : "\(minutes) Minutes", action: #selector(menuTimerStart(_:)))
                item.tag = minutes
                menu.addItem(item)
            }
        }
        menu.addItem(NSMenuItem.separator())
        let pauses = makeItem("Pause Music at the End", action: #selector(menuTimerPausesMusic))
        pauses.state = settings.timerPausesMusic ? .on : .off
        menu.addItem(pauses)
        let title = timer.isActive ? "Timer (\(IslandTimer.text(timer.remaining())))" : "Timer"
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    @objc private func menuTimerStart(_ sender: NSMenuItem) {
        timer.start(minutes: sender.tag)
    }

    @objc private func menuTimerPause() {
        timer.togglePause()
    }

    @objc private func menuTimerAdd() {
        timer.add(minutes: 5)
    }

    @objc private func menuTimerCancel() {
        timer.cancel()
    }

    @objc private func menuTimerPausesMusic() {
        settings.timerPausesMusic.toggle()
    }

    @objc private func showYourMusic() {
        settingsRouter.pane = .yourMusic
        showSettings()
    }

    private func makeItem(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func menuPlayPause() {
        nowPlaying.playPause()
    }

    @objc private func menuNext() {
        nowPlaying.next()
    }

    @objc private func menuPrevious() {
        nowPlaying.previous()
    }

    @objc private func toggleLaunchAtLogin() {
        LaunchAtLogin.setEnabled(!LaunchAtLogin.isEnabled)
        rebuildMenu()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Settings window

    /// Lyrics are fetched only when something shows them.
    private var wantsLyrics: Bool {
        settings.showLyrics || settings.liveLyrics
    }

    @objc func showWhatsNew() {
        settingsRouter.pane = .whatsNew
        showSettings()
    }

    private func makeSettingsView(router: SettingsRouter) -> SettingsView? {
        guard let island = island else { return nil }
        return SettingsView(
            settings: settings,
            nowPlaying: nowPlaying,
            spectrum: spectrum,
            tempo: tempo,
            router: router,
            island: island.model,
            lyrics: lyrics,
            bars: bars,
            history: history,
            timer: timer,
            shelf: shelf,
            shortcuts: shortcuts,
            previewLayout: { [weak island] in island?.previewLayout() ?? .initial },
            previewLockScreen: { [weak self] in self?.lockScreen.preview() }
        )
    }

    static func makeSettingsWindow(for view: SettingsView) -> NSWindow {
        let controller = NSHostingController(rootView: view)
        // Let SwiftUI fill in the window's title and toolbar, like System Settings.
        controller.sceneBridgingOptions = [.title, .toolbars]
        controller.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: controller)
        window.title = "Isla Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 780, height: 580))
        return window
    }

    @objc func showSettings() {
        if settingsWindow == nil, let view = makeSettingsView(router: settingsRouter) {
            let window = Self.makeSettingsWindow(for: view)
            window.collectionBehavior = [.moveToActiveSpace]
            window.delegate = self
            if !window.setFrameUsingName("IslaSettingsWindow") {
                window.center()
            }
            window.setFrameAutosaveName("IslaSettingsWindow")
            settingsWindow = window
        }
        // While Settings is open Isla behaves like a normal app: Dock icon, Command-Tab,
        // Command-W. It goes back to living in the menu bar when the window closes.
        NSApp.setActivationPolicy(.regular)
        // The newer NSApp.activate() often doesn't bring menu bar apps forward, so this uses
        // the older call. It works; Xcode just shows a deprecation warning for it.
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsWindow?.orderFrontRegardless()
    }

    /// The menus shown while Settings is open. Also makes Command-W, Command-Q and the
    /// editing shortcuts work in the window.
    private func setupMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Isla", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(makeItem("Settings…", action: #selector(showSettings), key: ","))
        appMenu.addItem(makeItem("What's New", action: #selector(showWhatsNew)))
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Hide Isla", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit Isla", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    /// Menu bar icon: a small screen with an island at the top. Template, so it follows the
    /// menu bar's light or dark look.
    static func statusImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 2.5, width: 15, height: 13), xRadius: 3.5, yRadius: 3.5)
            screen.lineWidth = 1.3
            screen.stroke()
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 5, y: 10.2, width: 8, height: 3.2), xRadius: 1.6, yRadius: 1.6).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

extension AppCoordinator: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        // Back to living in the menu bar, without a Dock icon.
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
