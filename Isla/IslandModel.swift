import AppKit
import SwiftUI
import Combine

/// What the island is showing right now.
enum IslandMode: Equatable {
    /// Nothing to show (Macs without a notch, when idle and set to hide).
    case hidden
    /// Resting: the size of the notch, or a small pill on Macs without one.
    case idle
    /// Music playing, collapsed: artwork on the left, bars on the right.
    case compact
    /// A timer runs and no music plays: a small pill with the time left.
    case timer
    /// Files are on the shelf and nothing else is going on: a small pill with how many.
    case shelf
    /// A file is dragged near the island: the places to drop it.
    case drop
    /// The pointer is on the island: full player or clock.
    case expanded
    /// A short notification (AirPods, charging, low battery).
    case hud
}

/// Geometry of the screen the island lives on.
struct ScreenMetrics: Equatable {
    var frame: CGRect
    var hasNotch: Bool
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var menuBarHeight: CGFloat

    static let fallback = ScreenMetrics(
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        hasNotch: false,
        notchWidth: 0,
        notchHeight: 0,
        menuBarHeight: 24
    )
}

extension ScreenMetrics {
    init(screen: NSScreen) {
        let frame = screen.frame
        var menuBar = frame.maxY - screen.visibleFrame.maxY
        if menuBar <= 0 || menuBar > 60 {
            // The menu bar is hidden (auto-hide or full screen).
            menuBar = NSStatusBar.system.thickness
        }
        var notchWidth: CGFloat = 0
        var notchHeight: CGFloat = 0
        let topInset = screen.safeAreaInsets.top
        if topInset > 0 {
            let left = screen.auxiliaryTopLeftArea?.width ?? 0
            let right = screen.auxiliaryTopRightArea?.width ?? 0
            let width = frame.width - left - right
            if left > 0, right > 0, width > 40, width < 600 {
                notchWidth = width
                notchHeight = topInset
            }
        }
        self.init(
            frame: frame,
            hasNotch: notchWidth > 0,
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            menuBarHeight: menuBar
        )
    }
}

/// Size and corner shape of the island for one mode.
struct IslandLayout: Equatable {
    var size: CGSize
    /// Concave "ears" that blend the top corners into the screen edge (attached style).
    var earRadius: CGFloat
    /// Convex top corners (floating style).
    var topRadius: CGFloat
    var bottomRadius: CGFloat
    /// Gap between the screen's top edge and the island (floating style).
    var topGap: CGFloat
    /// Where content starts, measured from the island's top edge.
    var contentTop: CGFloat

    static let initial = IslandLayout(
        size: CGSize(width: 100, height: 20),
        earRadius: 0,
        topRadius: 0,
        bottomRadius: 10,
        topGap: 0,
        contentTop: 0
    )
}

/// Heights shared by the layout code and the views, so both always agree.
enum IslandSizes {
    static let liveLyricRow: CGFloat = 24
    /// Artwork row 56 + gap 10 + progress 16 + gap 8 + controls 34.
    static let expandedMusicBody: CGFloat = 124
    static let expandedIdleBody: CGFloat = 52
    /// Gap 8 + two lyric lines 46.
    static let lyricsBlock: CGFloat = 54
    /// The sound or timer panel, and with the gap of 10 above it.
    static let panel: CGFloat = 84
    static let panelBlock: CGFloat = 94
    static let bottomPadding: CGFloat = 14
    static let hudBody: CGFloat = 50
    static let hudBottomPadding: CGFloat = 12
}

/// Battery levels of a Bluetooth audio device, in percent.
struct BatteryLevels: Equatable {
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var main: Int?

    var isEmpty: Bool {
        left == nil && right == nil && caseLevel == nil && main == nil
    }
}

/// Short notifications shown in the island (AirPods, charging, low battery, messages, songs).
enum HUDContent: Equatable {
    case airpods(name: String, symbol: String)
    case charging(percent: Int)
    case lowBattery(percent: Int)
    case message(title: String, subtitle: String, symbol: String)
    /// A quick look at the new song when the track changes.
    case song(title: String, artist: String)

    var isAirPods: Bool {
        switch self {
        case .airpods:
            return true
        default:
            return false
        }
    }

    var isSong: Bool {
        switch self {
        case .song:
            return true
        default:
            return false
        }
    }
}

/// Observable state the island views draw from. The `IslandController` writes it.
final class IslandModel: ObservableObject {
    @Published var mode: IslandMode = .hidden
    @Published var layout: IslandLayout = .initial
    @Published var panelSize = CGSize(width: 600, height: 320)
    @Published var metrics: ScreenMetrics = .fallback
    @Published var hud: HUDContent?
    @Published var airpodsBattery: BatteryLevels?
    @Published var airpodsVolume: Double?
    @Published var showLyricsSection = false
    @Published var showLiveLyric = false
    @Published var isHovering = false
    /// -1 (next song) or 1 (previous song) for a moment after a two-finger swipe.
    @Published var swipeNudge: CGFloat = 0
    /// The small island is making room for the menu bar: the song's name only, and narrower.
    @Published var compactTight = false
    /// The panel open under the controls of the open island.
    @Published var panel: PlayerPanel = .none
    /// The small island shows the timer next to the music bars.
    @Published var showsTimer = false
    /// The drop target under the dragged file.
    @Published var dropSide: DropSide?
}
