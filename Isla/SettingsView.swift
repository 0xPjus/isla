import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers

/// The sections of the Settings window, listed in its sidebar.
enum SettingsPane: String, CaseIterable, Identifiable, Hashable {
    case island
    case music
    case bars
    case yourMusic
    case timer
    case shelf
    case features
    case shortcuts
    case lockScreen
    case alerts
    case general
    case whatsNew

    var id: String { rawValue }

    var title: String {
        switch self {
        case .island: return "Island"
        case .music: return "Music & Lyrics"
        case .bars: return "Music Bars"
        case .yourMusic: return "Your Music"
        case .timer: return "Timer"
        case .shelf: return "File Shelf"
        case .features: return "Features"
        case .shortcuts: return "Shortcuts"
        case .lockScreen: return "Lock Screen"
        case .alerts: return "Alerts"
        case .general: return "General"
        case .whatsNew: return "What's New"
        }
    }

    var symbol: String {
        switch self {
        case .island: return "capsule.fill"
        case .music: return "music.note"
        case .bars: return "waveform"
        case .yourMusic: return "chart.bar.fill"
        case .timer: return "timer"
        case .shelf: return "tray.full.fill"
        case .features: return "switch.2"
        case .shortcuts: return "keyboard.fill"
        case .lockScreen: return "lock.fill"
        case .alerts: return "bell.badge.fill"
        case .general: return "gearshape.fill"
        case .whatsNew: return "sparkles"
        }
    }

    var tint: Color {
        switch self {
        case .island: return Color(red: 0.22, green: 0.22, blue: 0.25)
        case .music: return Color(red: 0.98, green: 0.24, blue: 0.36)
        case .bars: return Color(red: 0.56, green: 0.36, blue: 0.96)
        case .yourMusic: return Color(red: 0.2, green: 0.74, blue: 0.36)
        case .timer: return Color(red: 0.98, green: 0.5, blue: 0.1)
        case .shelf: return Color(red: 0.2, green: 0.55, blue: 0.95)
        case .features: return Color(red: 0.4, green: 0.38, blue: 0.9)
        case .shortcuts: return Color(red: 0.42, green: 0.44, blue: 0.5)
        case .lockScreen: return Color(red: 0.0, green: 0.62, blue: 0.72)
        case .alerts: return Color(red: 1.0, green: 0.57, blue: 0.0)
        case .general: return Color(red: 0.54, green: 0.55, blue: 0.6)
        case .whatsNew: return Color(red: 0.16, green: 0.5, blue: 1.0)
        }
    }
}

/// Which pane is showing. The menu bar's "What's New" item opens that pane.
final class SettingsRouter: ObservableObject {
    @Published var pane: SettingsPane? = .island
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var nowPlaying: NowPlayingManager
    @ObservedObject var spectrum: AudioSpectrum
    @ObservedObject var tempo: TempoProvider
    @ObservedObject var router: SettingsRouter
    /// Read for the screen's shape only; not observed, so hovering the island doesn't
    /// redraw this window.
    let island: IslandModel
    let lyrics: LyricsManager
    let bars: BarEngine
    let history: ListeningHistory
    let timer: IslandTimer
    let shelf: FileShelf
    let shortcuts: ShortcutCenter
    let previewLayout: () -> IslandLayout
    let previewLockScreen: () -> Void

    @State var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        NavigationSplitView {
            sidebar
                .frame(minWidth: 200)
                .navigationSplitViewColumnWidth(min: 200, ideal: 214, max: 260)
                .toolbar(removing: .sidebarToggle)
        } detail: {
            detail
        }
        .frame(minWidth: 700, minHeight: 500)
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        List(selection: $router.pane) {
            Section {
                ForEach([SettingsPane.island, .music, .bars, .lockScreen, .timer, .shelf, .yourMusic, .alerts]) { pane in
                    NavigationLink(value: pane) {
                        SidebarLabel(pane: pane)
                    }
                }
            }
            Section {
                ForEach([SettingsPane.features, .shortcuts, .general, .whatsNew]) { pane in
                    NavigationLink(value: pane) {
                        SidebarLabel(pane: pane)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Isla")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Version \(SettingsView.shortVersion)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Detail

    @ViewBuilder
    private var detail: some View {
        let pane = router.pane ?? .island
        Group {
            switch pane {
            case .island:
                islandPane
            case .music:
                musicPane
            case .bars:
                barsPane
            case .yourMusic:
                YourMusicPane(history: history, settings: settings)
            case .timer:
                TimerSettingsPane(timer: timer, settings: settings)
            case .shelf:
                ShelfSettingsPane(shelf: shelf, settings: settings)
            case .features:
                FeaturesPane(settings: settings, router: router)
            case .shortcuts:
                ShortcutSettingsPane(center: shortcuts, settings: settings)
            case .lockScreen:
                lockScreenPane
            case .alerts:
                alertsPane
            case .general:
                generalPane
            case .whatsNew:
                whatsNewPane
            }
        }
        .navigationTitle(pane.title)
    }

    private var barColor: Color {
        switch settings.barColor {
        case .artwork:
            return nowPlaying.accent
        case .white:
            return Color.white
        case .system:
            return Color.accentColor
        }
    }

    /// The song playing, or a sample one for the previews.
    private var previewInfo: NowPlayingInfo {
        nowPlaying.info ?? NowPlayingInfo(
            source: .mediaRemote,
            appBundleID: nil,
            title: "Song title",
            artist: "Artist",
            album: "",
            duration: 200,
            elapsed: 30,
            timestamp: Date(),
            rate: 0,
            isPlaying: false
        )
    }

    // MARK: - Island

    private var islandPane: some View {
        let metrics = island.metrics
        return Form {
            Section {
                IslandPreview(
                    layout: previewLayout(),
                    metrics: metrics,
                    info: previewInfo,
                    artwork: nowPlaying.artwork,
                    artworkAccent: nowPlaying.accent,
                    barColor: barColor,
                    compactText: settings.compactText,
                    artistBeside: settings.artistPlacement == .beside,
                    lyrics: lyrics,
                    bars: bars
                )
            } footer: {
                Text(nowPlaying.info == nil
                    ? "A preview of the small island. Play a song to see it with your music."
                    : "A preview of the small island with the song that's playing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if metrics.hasNotch {
                Section {
                    Text("This screen has a notch, so the island wraps around it. The camera covers the middle, so the song's name shows when the island opens.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section("Look") {
                    Picker("Style", selection: $settings.notchlessStyle) {
                        Text("Floating pill").tag(NotchlessStyle.floating)
                        Text("Notch").tag(NotchlessStyle.attached)
                    }
                    .pickerStyle(.segmented)
                    if settings.notchlessStyle == .attached {
                        Picker("Notch size", selection: $settings.notchPreset) {
                            ForEach(NotchPreset.allCases) { preset in
                                Text(preset.label).tag(preset)
                            }
                        }
                        if settings.notchPreset == .custom {
                            sliderRow(
                                "Width",
                                value: $settings.customNotchWidth,
                                range: 120...300,
                                step: 2,
                                text: "\(Int(settings.customNotchWidth)) pt"
                            )
                            sliderRow(
                                "Height",
                                value: $settings.customNotchHeight,
                                range: 24...44,
                                step: 1,
                                text: "\(Int(settings.customNotchHeight)) pt"
                            )
                        }
                    }
                    Toggle("Show the song's name", isOn: $settings.showSongName)
                    Toggle("Show the artist's name", isOn: $settings.showArtistName)
                    if settings.showSongName && settings.showArtistName {
                        Picker("Artist's name", selection: $settings.artistPlacement) {
                            ForEach(ArtistPlacement.allCases) { placement in
                                Text(placement.label).tag(placement)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("When nothing is playing", selection: $settings.idleBehavior) {
                        ForEach(IdleBehavior.allCases) { behavior in
                            Text(behavior.label).tag(behavior)
                        }
                    }
                }
                menuBarSection
            }

            Section {
                Picker("Animation", selection: $settings.animationStyle) {
                    ForEach(AnimationStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                Toggle("Open when the pointer rests on it", isOn: $settings.expandOnHover)
                if settings.expandOnHover {
                    sliderRow(
                        "Delay",
                        value: $settings.hoverDelay,
                        range: 0...0.8,
                        step: 0.05,
                        text: String(format: "%.2f s", settings.hoverDelay)
                    )
                }
                Toggle("Grow to show the new song when it changes", isOn: $settings.songPeek)
                Toggle("Swipe with two fingers to change songs", isOn: $settings.swipeToSkip)
                Toggle("Haptic feedback on the trackpad", isOn: $settings.haptics)
            } header: {
                Text("Behavior")
            } footer: {
                Text("When the song changes, the island grows for 3 seconds to show it. Swipe left on the island for the next song, right for the previous one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Where it shows") {
                Picker("Show the island on", selection: $settings.displayChoice) {
                    ForEach(DisplayChoice.allCases) { choice in
                        Text(choice.label).tag(choice)
                    }
                }
                Toggle("Hide while an app is in full screen", isOn: $settings.hideInFullScreen)
                Picker("Keep paused music visible", selection: $settings.pausedTimeout) {
                    ForEach(PausedTimeout.allCases) { timeout in
                        Text(timeout.label).tag(timeout)
                    }
                }
            }

            Section("Screen") {
                Toggle("Round the bottom corners of the screen", isOn: $settings.roundCorners)
                if settings.roundCorners {
                    sliderRow(
                        "Corner radius",
                        value: $settings.cornerRadius,
                        range: 4...24,
                        step: 1,
                        text: "\(Int(settings.cornerRadius)) pt"
                    )
                }
            }
        }
        .formStyle(.grouped)
    }

    private var menuBarSection: some View {
        Section {
            Toggle("Narrow the island for apps with long menus", isOn: $settings.makeRoomForMenus)
            if settings.makeRoomForMenus {
                ForEach(settings.narrowApps, id: \.self) { id in
                    narrowAppRow(id)
                }
                Button("Add an App…") {
                    addNarrowApps()
                }
            }
        } header: {
            Text("Menu bar")
        } footer: {
            Text("While one of these apps is in front, the island shows only the song's name and gets narrower, so more of its menus stay visible. Isla can't see where an app's menus end without a permission that lets it control your whole Mac, so it goes by this list.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func narrowAppRow(_ id: String) -> some View {
        let app = MenuBarSpace.appInfo(for: id)
        return HStack(spacing: 8) {
            if let icon = app?.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "app.dashed")
                    .frame(width: 20, height: 20)
                    .foregroundStyle(.secondary)
            }
            Text(app?.name ?? id)
            if app == nil {
                Text("Not installed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                settings.narrowApps.removeAll { $0 == id }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Remove from the list")
        }
    }

    private func addNarrowApps() {
        let panel = NSOpenPanel()
        panel.message = "Choose apps whose menus reach the island."
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            if let id = Bundle(url: url)?.bundleIdentifier, !settings.narrowApps.contains(id) {
                settings.narrowApps.append(id)
            }
        }
    }

    // MARK: - Music & Lyrics

    private var musicPane: some View {
        Form {
            Section {
                Picker("Read music from", selection: $settings.musicSource) {
                    ForEach(MusicSourceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                if let hint = nowPlaying.permissionHint {
                    Label(hint, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(Color.orange)
                    Button("Open Automation Settings") {
                        SettingsView.openPrivacyPane("Privacy_Automation")
                    }
                }
            } header: {
                Text("Source")
            } footer: {
                Text(nowPlaying.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Lyrics in the open island", isOn: $settings.showLyrics)
                Toggle("Live lyrics under the small island", isOn: $settings.liveLyrics)
            } header: {
                Text("Lyrics")
            } footer: {
                Text("Lyrics come from LRCLIB, a free community lyrics database.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Tidy up song names", isOn: $settings.tidyNames)
                Toggle("Find missing covers", isOn: $settings.findCovers)
            } header: {
                Text("Your own music files")
            } footer: {
                Text("A file named \u{201C}Artist - Song (Official Audio)\u{201D} shows as the song and its artist, so its lyrics and tempo can be found too. Covers are looked up by name on Deezer and Apple Music, and used only when the song and artist match exactly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                MissingArtworkPicker(selection: $settings.missingArtwork, info: previewInfo, bars: bars)
                Text(settings.missingArtwork.detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } header: {
                Text("Songs without artwork")
            } footer: {
                Text("Shown in the island, the song preview and on the lock screen when a song has no picture, like music files you downloaded. Each song gets its own color, always the same one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Music Bars

    private var barsPane: some View {
        Form {
            Section {
                barsPreview
            }

            Section("The bars move with") {
                ForEach(BarMotion.allCases) { motion in
                    Button {
                        settings.barMotion = motion
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: settings.barMotion == motion ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 16))
                                .foregroundStyle(settings.barMotion == motion ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(motion.label)
                                Text(motion.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if settings.barMotion != .simple {
                Section("Right now") {
                    barsStatus
                    if settings.barMotion == .sound {
                        sliderRow(
                            "Sensitivity",
                            value: $settings.visualizerSensitivity,
                            range: 0.5...1.5,
                            step: 0.05,
                            text: "\(Int((settings.visualizerSensitivity * 100).rounded()))%"
                        )
                    }
                }
            }

            Section("Look") {
                Picker("Color", selection: $settings.barColor) {
                    ForEach(BarColorChoice.allCases) { choice in
                        Text(choice.label).tag(choice)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var barsPreview: some View {
        HStack(spacing: 14) {
            ArtworkView(image: nowPlaying.artwork, size: 46, cornerRadius: 10, accent: nowPlaying.accent, info: nowPlaying.info, bars: bars)
            VStack(alignment: .leading, spacing: 2) {
                Text(nowPlaying.info?.title ?? "Nothing playing")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                Text(nowPlaying.info?.artist ?? "Play a song to see the bars move")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.6))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            LiveAudioBars(
                engine: bars,
                info: nowPlaying.info,
                color: barColor,
                barCount: 5,
                height: 30,
                barWidth: 5
            )
            .padding(.trailing, 4)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.black)
        )
    }

    @ViewBuilder
    private var barsStatus: some View {
        if settings.barMotion == .sound {
            switch spectrum.status {
            case .running:
                if spectrum.isLive {
                    statusLine("Following the sound.", symbol: "waveform", color: .green)
                } else {
                    statusLine("Waiting for sound. If the bars don't react, allow Isla under Screen & System Audio Recording, then play the song again.", symbol: "ear", color: .secondary)
                    Button("Open Screen & System Audio Recording") {
                        SettingsView.openPrivacyPane("Privacy_ScreenCapture")
                    }
                }
            case .off:
                statusLine("Starts listening when music plays.", symbol: "pause.circle", color: .secondary)
            case let .failed(message):
                statusLine(message, symbol: "exclamationmark.triangle.fill", color: .orange)
                Button("Open Screen & System Audio Recording") {
                    SettingsView.openPrivacyPane("Privacy_ScreenCapture")
                }
            }
        }
        tempoStatus
    }

    @ViewBuilder
    private var tempoStatus: some View {
        switch tempo.state {
        case .off:
            statusLine("The tempo is looked up when a song plays.", symbol: "metronome", color: .secondary)
        case .loading:
            statusLine("Looking up this song's tempo…", symbol: "metronome", color: .secondary)
        case let .found(bpm):
            statusLine("This song: \(Int(bpm.rounded())) BPM, from Deezer.", symbol: "metronome", color: .secondary)
        case .unknown:
            statusLine("Deezer doesn't know this song's tempo, so the bars use the simple animation for it.", symbol: "metronome", color: .secondary)
        case .offline:
            statusLine("Couldn't reach Deezer to look up the tempo. Isla tries again with the next song.", symbol: "wifi.exclamationmark", color: .orange)
        }
    }

    private func statusLine(_ text: String, symbol: String, color: Color) -> some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(color)
        }
        .font(.callout)
    }

    // MARK: - Lock Screen

    private var lockScreenPane: some View {
        Form {
            Section {
                Toggle("Show what's playing on the lock screen", isOn: $settings.lockScreenPlayer)
            } footer: {
                Text("Shows under the clock while your Mac is locked and music is playing. Your wallpaper is never changed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if settings.lockScreenPlayer {
                Section("Look") {
                    LockScreenStylePicker(
                        selection: $settings.lockScreenStyle,
                        info: previewInfo,
                        artwork: nowPlaying.artwork,
                        accent: nowPlaying.accent
                    )
                    sliderRow(
                        "Size",
                        value: $settings.lockScreenScale,
                        range: 0.7...settings.lockScreenStyle.largestScale,
                        step: 0.05,
                        text: "\(Int((min(settings.lockScreenScale, settings.lockScreenStyle.largestScale) * 100).rounded()))%"
                    )
                }
            }
            Section {
                Button("Preview on the Desktop") {
                    previewLockScreen()
                }
            } footer: {
                Text("Shows the player on your desktop for 10 seconds, where it sits on the lock screen. It relies on a private part of macOS, so a future macOS update could stop it from showing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Alerts

    private var alertsPane: some View {
        Form {
            Section {
                Toggle("AirPods and headphones connecting", isOn: $settings.airpodsHUD)
                Toggle("Charger plugged in", isOn: $settings.chargingHUD)
                Toggle("Low battery (20% and 10%)", isOn: $settings.batteryAlerts)
            } header: {
                Text("Show in the island")
            } footer: {
                Text("AirPods show their battery for the left and right earbuds and the case.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - General

    private var generalPane: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Isla")
                            .font(.title2.weight(.semibold))
                        Text("Version \(SettingsView.versionString)")
                            .foregroundStyle(.secondary)
                        Text("A free music island for the top of your screen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            Section("How to use it") {
                Label("Play a song in any app. The island appears at the top of the screen.", systemImage: "music.note")
                Label("Rest the pointer on it to open the player.", systemImage: "cursorarrow")
                Label("Swipe on it with two fingers to change songs.", systemImage: "hand.draw")
                Label("Drag a file to the top of the screen to put it on the shelf.", systemImage: "tray.and.arrow.down")
                Label("Right-click it for the timer, Settings and Quit.", systemImage: "contextualmenu.and.cursorarrow")
            }
            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { newValue in
                        LaunchAtLogin.setEnabled(newValue)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
                ))
                Toggle("Show Isla in the menu bar", isOn: $settings.showMenuBarIcon)
            } footer: {
                Text("Without the menu bar icon, right-click the island (or open Isla again from Applications or Spotlight) to get to Settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Button("See What's New") {
                    router.pane = .whatsNew
                }
                Button("Quit Isla") {
                    NSApp.terminate(nil)
                }
            }
            Section {
                Link("Isla on GitHub", destination: URL(string: "https://github.com/0xPjus/isla")!)
                Link("Report a problem", destination: URL(string: "https://github.com/0xPjus/isla/issues")!)
            } header: {
                Text("About")
            } footer: {
                Text("Free and open source (MIT). Vibecoded with Claude. Uses mediaremote-adapter by Jonas van den Berg (BSD 3-Clause) and the lock screen approach of SkyLightWindow by Lakr Aream (MIT). Lyrics come from LRCLIB, song tempos from Deezer, and missing covers from Deezer and Apple Music.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - What's New

    private var whatsNewPane: some View {
        Form {
            ForEach(Changelog.releases) { release in
                Section {
                    ForEach(release.items, id: \.self) { item in
                        Label {
                            Text(item.text)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: item.symbol)
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("Isla \(release.version)")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        if release.version == SettingsView.shortVersion {
                            Text("Installed")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.accentColor))
                        }
                        Spacer()
                        Text(release.date)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Helpers

    private func sliderRow(
        _ title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        text: String
    ) -> some View {
        HStack {
            Text(title)
            Slider(value: value, in: range, step: step)
            Text(verbatim: text)
                .font(.body.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 56, alignment: .trailing)
        }
    }

    static func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    static var versionString: String {
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(shortVersion) (\(build))"
    }
}

/// A sidebar row with a colored icon, like System Settings.
struct SidebarLabel: View {
    let pane: SettingsPane

    var body: some View {
        Label {
            Text(pane.title)
        } icon: {
            Image(systemName: pane.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 22, height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(pane.tint.gradient)
                )
        }
    }
}

/// A small picture of the top of the screen with the island, drawn with the current settings.
struct IslandPreview: View {
    let layout: IslandLayout
    let metrics: ScreenMetrics
    let info: NowPlayingInfo
    let artwork: NSImage?
    let artworkAccent: Color
    let barColor: Color
    let compactText: CompactText
    let artistBeside: Bool
    let lyrics: LyricsManager
    let bars: BarEngine

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [
                    Color(red: 0.13, green: 0.2, blue: 0.45),
                    Color(red: 0.47, green: 0.3, blue: 0.62),
                    Color(red: 0.93, green: 0.56, blue: 0.47),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            menuBar
            island
        }
        .frame(height: 128)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
    }

    /// A plain menu bar: a few blank items on each side, as on a real screen.
    private var menuBar: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.white.opacity(0.85))
                .frame(width: 9, height: 9)
            menuItem(30)
            menuItem(24)
            menuItem(28)
            Spacer()
            menuItem(16)
            menuItem(16)
            menuItem(38)
        }
        .padding(.horizontal, 12)
        .frame(height: max(20, metrics.menuBarHeight))
        .background(Color.white.opacity(0.14))
    }

    private func menuItem(_ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(Color.white.opacity(0.55))
            .frame(width: width, height: 6)
    }

    private var island: some View {
        let shape = IslandShape(
            earRadius: layout.earRadius,
            topRadius: layout.topRadius,
            bottomRadius: layout.bottomRadius
        )
        return ZStack(alignment: .top) {
            shape.fill(Color.black)
            CompactMusicView(
                info: info,
                artwork: artwork,
                artworkAccent: artworkAccent,
                barColor: barColor,
                metrics: metrics,
                layout: layout,
                compactText: compactText,
                artistBeside: artistBeside,
                showLiveLyric: false,
                lyrics: lyrics,
                bars: bars,
                onTap: {}
            )
            .padding(.horizontal, layout.earRadius)
            .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .clipShape(shape)
        .padding(.top, layout.topGap)
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: layout)
    }
}
