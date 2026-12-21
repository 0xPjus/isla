import Foundation
import Combine

enum NotchlessStyle: String, CaseIterable, Identifiable {
    case floating
    case attached

    var id: String { rawValue }

    var label: String {
        switch self {
        case .floating: return "Floating pill"
        case .attached: return "Attached to the top edge"
        }
    }
}

enum IdleBehavior: String, CaseIterable, Identifiable {
    case hide
    case pill

    var id: String { rawValue }

    var label: String {
        switch self {
        case .hide: return "Hide the island"
        case .pill: return "Keep it visible"
        }
    }
}

enum PausedTimeout: Int, CaseIterable, Identifiable {
    case thirtySeconds = 30
    case twoMinutes = 120
    case tenMinutes = 600
    case always = -1

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .thirtySeconds: return "30 seconds"
        case .twoMinutes: return "2 minutes"
        case .tenMinutes: return "10 minutes"
        case .always: return "Until the player closes"
        }
    }
}

enum MusicSourceMode: String, CaseIterable, Identifiable {
    case automatic
    case scriptingOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .automatic: return "Any app (recommended)"
        case .scriptingOnly: return "Spotify and Music only"
        }
    }
}

enum DisplayChoice: String, CaseIterable, Identifiable {
    case builtIn
    case main

    var id: String { rawValue }

    var label: String {
        switch self {
        case .builtIn: return "Built-in display"
        case .main: return "Main display"
        }
    }
}

enum NotchPreset: String, CaseIterable, Identifiable {
    case air13
    case air15
    case pro14
    case pro16
    case custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .air13: return "MacBook Air 13\u{2033}"
        case .air15: return "MacBook Air 15\u{2033}"
        case .pro14: return "MacBook Pro 14\u{2033}"
        case .pro16: return "MacBook Pro 16\u{2033}"
        case .custom: return "Custom"
        }
    }

    /// Approximate notch size in points. Air notches are 64 px tall, Pro notches 74 px.
    var size: (width: Double, height: Double)? {
        switch self {
        case .air13: return (186, 32)
        case .air15: return (196, 32)
        case .pro14: return (186, 37)
        case .pro16: return (196, 37)
        case .custom: return nil
        }
    }
}

enum CompactText: String, CaseIterable, Identifiable {
    case titleAndArtist
    case title
    case artist
    case none

    var id: String { rawValue }

    var label: String {
        switch self {
        case .titleAndArtist: return "Song and artist"
        case .title: return "Song only"
        case .artist: return "Artist only"
        case .none: return "Nothing (artwork and bars)"
        }
    }
}

/// Where the artist's name goes when the small island shows both names.
enum ArtistPlacement: String, CaseIterable, Identifiable {
    case below
    case beside

    var id: String { rawValue }

    var label: String {
        switch self {
        case .below: return "Below the song"
        case .beside: return "Next to the song"
        }
    }
}

/// What makes the music bars move.
enum BarMotion: String, CaseIterable, Identifiable {
    /// The sound the Mac plays (needs System Audio Recording permission).
    case sound
    /// The song's tempo, looked up online. No permission needed.
    case beat
    /// The classic random animation.
    case simple

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sound: return "The real sound"
        case .beat: return "The song's beat"
        case .simple: return "A simple animation"
        }
    }

    var detail: String {
        switch self {
        case .sound:
            return "Reacts to every kick and drop. Needs System Audio Recording permission; nothing is recorded or saved. Without it, the bars follow the beat."
        case .beat:
            return "No permission needed. Moves at the song's tempo, looked up on Deezer, so it's close but not exact."
        case .simple:
            return "A relaxed animation that doesn't follow the music."
        }
    }
}

enum BarColorChoice: String, CaseIterable, Identifiable {
    case artwork
    case white
    case system

    var id: String { rawValue }

    var label: String {
        switch self {
        case .artwork: return "From the album art"
        case .white: return "White"
        case .system: return "System accent color"
        }
    }
}

enum AnimationStyle: String, CaseIterable, Identifiable {
    case smooth
    case snappy
    case bouncy

    var id: String { rawValue }

    var label: String {
        switch self {
        case .smooth: return "Smooth"
        case .snappy: return "Snappy"
        case .bouncy: return "Bouncy"
        }
    }
}

/// User preferences, saved in UserDefaults as soon as they change.
final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    @Published var expandOnHover: Bool { didSet { defaults.set(expandOnHover, forKey: Keys.expandOnHover) } }
    @Published var hoverDelay: Double { didSet { defaults.set(hoverDelay, forKey: Keys.hoverDelay) } }
    @Published var showLyrics: Bool { didSet { defaults.set(showLyrics, forKey: Keys.showLyrics) } }
    @Published var liveLyrics: Bool { didSet { defaults.set(liveLyrics, forKey: Keys.liveLyrics) } }
    @Published var lockScreenPlayer: Bool { didSet { defaults.set(lockScreenPlayer, forKey: Keys.lockScreenPlayer) } }

    /// The song's name in the small island (Macs without a notch).
    @Published var showSongName: Bool { didSet { defaults.set(showSongName, forKey: Keys.showSongName) } }
    /// The artist's name in the small island (Macs without a notch).
    @Published var showArtistName: Bool { didSet { defaults.set(showArtistName, forKey: Keys.showArtistName) } }

    /// Isla's icon in the menu bar. Off by default: right-click the island instead.
    @Published var showMenuBarIcon: Bool { didSet { defaults.set(showMenuBarIcon, forKey: Keys.showMenuBarIcon) } }
    @Published var artistPlacement: ArtistPlacement { didSet { defaults.set(artistPlacement.rawValue, forKey: Keys.artistPlacement) } }

    /// What the small island shows, from the two switches above.
    var compactText: CompactText {
        switch (showSongName, showArtistName) {
        case (true, true): return .titleAndArtist
        case (true, false): return .title
        case (false, true): return .artist
        case (false, false): return .none
        }
    }
    @Published var notchPreset: NotchPreset { didSet { defaults.set(notchPreset.rawValue, forKey: Keys.notchPreset) } }
    @Published var customNotchWidth: Double { didSet { defaults.set(customNotchWidth, forKey: Keys.customNotchWidth) } }
    @Published var customNotchHeight: Double { didSet { defaults.set(customNotchHeight, forKey: Keys.customNotchHeight) } }
    @Published var barMotion: BarMotion { didSet { defaults.set(barMotion.rawValue, forKey: Keys.barMotion) } }
    @Published var visualizerSensitivity: Double { didSet { defaults.set(visualizerSensitivity, forKey: Keys.visualizerSensitivity) } }
    @Published var barColor: BarColorChoice { didSet { defaults.set(barColor.rawValue, forKey: Keys.barColor) } }
    @Published var songPeek: Bool { didSet { defaults.set(songPeek, forKey: Keys.songPeek) } }
    @Published var swipeToSkip: Bool { didSet { defaults.set(swipeToSkip, forKey: Keys.swipeToSkip) } }
    @Published var animationStyle: AnimationStyle { didSet { defaults.set(animationStyle.rawValue, forKey: Keys.animationStyle) } }
    @Published var airpodsHUD: Bool { didSet { defaults.set(airpodsHUD, forKey: Keys.airpodsHUD) } }
    @Published var chargingHUD: Bool { didSet { defaults.set(chargingHUD, forKey: Keys.chargingHUD) } }
    @Published var batteryAlerts: Bool { didSet { defaults.set(batteryAlerts, forKey: Keys.batteryAlerts) } }
    @Published var haptics: Bool { didSet { defaults.set(haptics, forKey: Keys.haptics) } }
    @Published var hideInFullScreen: Bool { didSet { defaults.set(hideInFullScreen, forKey: Keys.hideInFullScreen) } }
    @Published var roundCorners: Bool { didSet { defaults.set(roundCorners, forKey: Keys.roundCorners) } }
    @Published var cornerRadius: Double { didSet { defaults.set(cornerRadius, forKey: Keys.cornerRadius) } }
    @Published var notchlessStyle: NotchlessStyle { didSet { defaults.set(notchlessStyle.rawValue, forKey: Keys.notchlessStyle) } }
    @Published var idleBehavior: IdleBehavior { didSet { defaults.set(idleBehavior.rawValue, forKey: Keys.idleBehavior) } }
    @Published var pausedTimeout: PausedTimeout { didSet { defaults.set(pausedTimeout.rawValue, forKey: Keys.pausedTimeout) } }
    @Published var musicSource: MusicSourceMode { didSet { defaults.set(musicSource.rawValue, forKey: Keys.musicSource) } }
    @Published var displayChoice: DisplayChoice { didSet { defaults.set(displayChoice.rawValue, forKey: Keys.displayChoice) } }
    /// What a song without artwork looks like.
    @Published var missingArtwork: MissingArtworkStyle { didSet { defaults.set(missingArtwork.rawValue, forKey: Keys.missingArtwork) } }
    /// Narrows the small island while an app with long menus is in front.
    @Published var makeRoomForMenus: Bool { didSet { defaults.set(makeRoomForMenus, forKey: Keys.makeRoomForMenus) } }
    /// The apps with long menus (bundle identifiers).
    @Published var narrowApps: [String] { didSet { defaults.set(narrowApps, forKey: Keys.narrowApps) } }
    /// Splits "Artist - Song" titles of music files.
    @Published var tidyNames: Bool { didSet { defaults.set(tidyNames, forKey: Keys.tidyNames) } }
    /// Looks online for the cover of songs without one.
    @Published var findCovers: Bool { didSet { defaults.set(findCovers, forKey: Keys.findCovers) } }
    @Published var keepHistory: Bool { didSet { defaults.set(keepHistory, forKey: Keys.keepHistory) } }
    @Published var timerPausesMusic: Bool { didSet { defaults.set(timerPausesMusic, forKey: Keys.timerPausesMusic) } }
    @Published var timerChime: Bool { didSet { defaults.set(timerChime, forKey: Keys.timerChime) } }
    /// The sound at the end, one of macOS's alert sounds.
    @Published var timerSound: String { didSet { defaults.set(timerSound, forKey: Keys.timerSound) } }
    /// The lengths offered, in minutes.
    @Published var timerMinutes: [Int] { didSet { defaults.set(timerMinutes, forKey: Keys.timerMinutes) } }
    @Published var lockScreenStyle: LockScreenStyle { didSet { defaults.set(lockScreenStyle.rawValue, forKey: Keys.lockScreenStyle) } }
    @Published var lockScreenScale: Double { didSet { defaults.set(lockScreenScale, forKey: Keys.lockScreenScale) } }
    @Published var timerEnabled: Bool { didSet { defaults.set(timerEnabled, forKey: Keys.timerEnabled) } }
    @Published var timerInSmallIsland: Bool { didSet { defaults.set(timerInSmallIsland, forKey: Keys.timerInSmallIsland) } }
    /// The output icon opens the volume and output panel.
    @Published var soundPanelEnabled: Bool { didSet { defaults.set(soundPanelEnabled, forKey: Keys.soundPanelEnabled) } }
    @Published var shelfEnabled: Bool { didSet { defaults.set(shelfEnabled, forKey: Keys.shelfEnabled) } }
    @Published var shelfKeepsFiles: Bool { didSet { defaults.set(shelfKeepsFiles, forKey: Keys.shelfKeepsFiles) } }
    /// Files dragged from the shelf to a folder are copied, never moved.
    @Published var shelfAlwaysCopies: Bool { didSet { defaults.set(shelfAlwaysCopies, forKey: Keys.shelfAlwaysCopies) } }
    @Published var shelfOffersAirDrop: Bool { didSet { defaults.set(shelfOffersAirDrop, forKey: Keys.shelfOffersAirDrop) } }
    @Published var shelfInSmallIsland: Bool { didSet { defaults.set(shelfInSmallIsland, forKey: Keys.shelfInSmallIsland) } }
    /// Off at first: window managers often use the same keys.
    @Published var shortcutsEnabled: Bool { didSet { defaults.set(shortcutsEnabled, forKey: Keys.shortcutsEnabled) } }
    /// Today's listening time in the open island when nothing plays.
    @Published var todayInIsland: Bool { didSet { defaults.set(todayInIsland, forKey: Keys.todayInIsland) } }
    /// Icons instead of names for the music apps in the open island when nothing plays.
    @Published var appIconsInIsland: Bool { didSet { defaults.set(appIconsInIsland, forKey: Keys.appIconsInIsland) } }

    /// `defaults` replaces the usual place, for the README pictures.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let d = defaults
        expandOnHover = d.object(forKey: Keys.expandOnHover) as? Bool ?? true
        hoverDelay = d.object(forKey: Keys.hoverDelay) as? Double ?? 0.15
        showLyrics = d.object(forKey: Keys.showLyrics) as? Bool ?? true
        liveLyrics = d.object(forKey: Keys.liveLyrics) as? Bool ?? false
        showMenuBarIcon = d.object(forKey: Keys.showMenuBarIcon) as? Bool ?? false
        artistPlacement = ArtistPlacement(rawValue: d.string(forKey: Keys.artistPlacement) ?? "") ?? .below
        lockScreenPlayer = d.object(forKey: Keys.lockScreenPlayer) as? Bool ?? true
        showSongName = d.object(forKey: Keys.showSongName) as? Bool ?? true
        showArtistName = d.object(forKey: Keys.showArtistName) as? Bool ?? true
        notchPreset = NotchPreset(rawValue: d.string(forKey: Keys.notchPreset) ?? "") ?? .air13
        customNotchWidth = d.object(forKey: Keys.customNotchWidth) as? Double ?? 186
        customNotchHeight = d.object(forKey: Keys.customNotchHeight) as? Double ?? 32
        // The beat needs no permission, so a new install doesn't start with a macOS prompt.
        barMotion = BarMotion(rawValue: d.string(forKey: Keys.barMotion) ?? "") ?? .beat
        visualizerSensitivity = d.object(forKey: Keys.visualizerSensitivity) as? Double ?? 1.0
        barColor = BarColorChoice(rawValue: d.string(forKey: Keys.barColor) ?? "") ?? .artwork
        songPeek = d.object(forKey: Keys.songPeek) as? Bool ?? true
        swipeToSkip = d.object(forKey: Keys.swipeToSkip) as? Bool ?? true
        animationStyle = AnimationStyle(rawValue: d.string(forKey: Keys.animationStyle) ?? "") ?? .smooth
        airpodsHUD = d.object(forKey: Keys.airpodsHUD) as? Bool ?? true
        chargingHUD = d.object(forKey: Keys.chargingHUD) as? Bool ?? true
        batteryAlerts = d.object(forKey: Keys.batteryAlerts) as? Bool ?? true
        haptics = d.object(forKey: Keys.haptics) as? Bool ?? true
        hideInFullScreen = d.object(forKey: Keys.hideInFullScreen) as? Bool ?? true
        roundCorners = d.object(forKey: Keys.roundCorners) as? Bool ?? false
        cornerRadius = d.object(forKey: Keys.cornerRadius) as? Double ?? 10
        notchlessStyle = NotchlessStyle(rawValue: d.string(forKey: Keys.notchlessStyle) ?? "") ?? .floating
        idleBehavior = IdleBehavior(rawValue: d.string(forKey: Keys.idleBehavior) ?? "") ?? .hide
        pausedTimeout = PausedTimeout(rawValue: d.object(forKey: Keys.pausedTimeout) as? Int ?? 120) ?? .twoMinutes
        musicSource = MusicSourceMode(rawValue: d.string(forKey: Keys.musicSource) ?? "") ?? .automatic
        displayChoice = DisplayChoice(rawValue: d.string(forKey: Keys.displayChoice) ?? "") ?? .builtIn
        missingArtwork = MissingArtworkStyle(rawValue: d.string(forKey: Keys.missingArtwork) ?? "") ?? .vinyl
        makeRoomForMenus = d.object(forKey: Keys.makeRoomForMenus) as? Bool ?? true
        narrowApps = d.stringArray(forKey: Keys.narrowApps) ?? MenuBarSpace.defaultApps
        tidyNames = d.object(forKey: Keys.tidyNames) as? Bool ?? true
        findCovers = d.object(forKey: Keys.findCovers) as? Bool ?? true
        keepHistory = d.object(forKey: Keys.keepHistory) as? Bool ?? true
        timerPausesMusic = d.object(forKey: Keys.timerPausesMusic) as? Bool ?? false
        timerChime = d.object(forKey: Keys.timerChime) as? Bool ?? true
        timerSound = d.string(forKey: Keys.timerSound) ?? "Glass"
        timerMinutes = d.array(forKey: Keys.timerMinutes) as? [Int] ?? IslandTimer.presets
        lockScreenStyle = LockScreenStyle(rawValue: d.string(forKey: Keys.lockScreenStyle) ?? "") ?? .bigArtwork
        lockScreenScale = d.object(forKey: Keys.lockScreenScale) as? Double ?? 1
        timerEnabled = d.object(forKey: Keys.timerEnabled) as? Bool ?? true
        timerInSmallIsland = d.object(forKey: Keys.timerInSmallIsland) as? Bool ?? true
        soundPanelEnabled = d.object(forKey: Keys.soundPanelEnabled) as? Bool ?? true
        shelfEnabled = d.object(forKey: Keys.shelfEnabled) as? Bool ?? true
        shelfKeepsFiles = d.object(forKey: Keys.shelfKeepsFiles) as? Bool ?? false
        shelfAlwaysCopies = d.object(forKey: Keys.shelfAlwaysCopies) as? Bool ?? false
        shelfOffersAirDrop = d.object(forKey: Keys.shelfOffersAirDrop) as? Bool ?? true
        shelfInSmallIsland = d.object(forKey: Keys.shelfInSmallIsland) as? Bool ?? true
        shortcutsEnabled = d.object(forKey: Keys.shortcutsEnabled) as? Bool ?? false
        todayInIsland = d.object(forKey: Keys.todayInIsland) as? Bool ?? true
        appIconsInIsland = d.object(forKey: Keys.appIconsInIsland) as? Bool ?? true
    }

    /// Size of the drawn notch for the attached style on Macs without a real notch.
    var notchSize: (width: Double, height: Double) {
        notchPreset.size ?? (customNotchWidth, customNotchHeight)
    }

    private enum Keys {
        static let expandOnHover = "expandOnHover"
        static let hoverDelay = "hoverDelay"
        static let showLyrics = "showLyrics"
        static let liveLyrics = "liveLyrics"
        static let showSongName = "showSongName"
        static let artistPlacement = "artistPlacement"
        static let showMenuBarIcon = "showMenuBarIcon"
        static let lockScreenPlayer = "lockScreenPlayer"
        static let showArtistName = "showArtistName"
        static let notchPreset = "notchPreset"
        static let customNotchWidth = "customNotchWidth"
        static let customNotchHeight = "customNotchHeight"
        static let barMotion = "barMotion"
        static let visualizerSensitivity = "visualizerSensitivity"
        static let barColor = "barColor"
        static let songPeek = "songPeek"
        static let swipeToSkip = "swipeToSkip"
        static let animationStyle = "animationStyle"
        static let airpodsHUD = "airpodsHUD"
        static let chargingHUD = "chargingHUD"
        static let batteryAlerts = "batteryAlerts"
        static let haptics = "haptics"
        static let hideInFullScreen = "hideInFullScreen"
        static let roundCorners = "roundCorners"
        static let cornerRadius = "cornerRadius"
        static let notchlessStyle = "notchlessStyle"
        static let idleBehavior = "idleBehavior"
        static let pausedTimeout = "pausedTimeout"
        static let musicSource = "musicSource"
        static let displayChoice = "displayChoice"
        static let missingArtwork = MissingArtworkStyle.defaultsKey
        static let makeRoomForMenus = "makeRoomForMenus"
        static let narrowApps = "narrowApps"
        static let tidyNames = "tidyNames"
        static let findCovers = "findCovers"
        static let keepHistory = "keepHistory"
        static let timerPausesMusic = "timerPausesMusic"
        static let timerChime = "timerChime"
        static let timerSound = "timerSound"
        static let timerMinutes = "timerMinutes"
        static let lockScreenStyle = "lockScreenStyle"
        static let lockScreenScale = "lockScreenScale"
        static let timerEnabled = "timerEnabled"
        static let timerInSmallIsland = "timerInSmallIsland"
        static let soundPanelEnabled = "soundPanelEnabled"
        static let shelfEnabled = "shelfEnabled"
        static let shelfKeepsFiles = "shelfKeepsFiles"
        static let shelfOffersAirDrop = "shelfOffersAirDrop"
        static let shelfAlwaysCopies = "shelfAlwaysCopies"
        static let shelfInSmallIsland = "shelfInSmallIsland"
        static let shortcutsEnabled = "shortcutsEnabled"
        static let todayInIsland = "todayInIsland"
        static let appIconsInIsland = "appIconsInIsland"
    }
}
