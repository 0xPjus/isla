import SwiftUI
import AppKit

/// Callbacks the island views use. The controller wires them to the managers.
struct IslandActions {
    var playPause: () -> Void
    var next: () -> Void
    var previous: () -> Void
    /// Seek to a fraction of the track, from 0 to 1.
    var seek: (Double) -> Void
    var openPlayer: () -> Void
    var expand: () -> Void
    var toggleLyrics: () -> Void
    var openSettings: () -> Void
    var openApp: (String) -> Void
    /// Opens the sound or timer panel, or closes it when it's open.
    var togglePanel: (PlayerPanel) -> Void
}

extension AnimationStyle {
    /// The spring used when the island changes size.
    var spring: Animation {
        switch self {
        case .smooth:
            return .spring(response: 0.42, dampingFraction: 0.82)
        case .snappy:
            return .spring(response: 0.28, dampingFraction: 0.92)
        case .bouncy:
            return .spring(response: 0.5, dampingFraction: 0.62)
        }
    }
}

/// Everything drawn in the island panel. The panel is transparent and a bit larger than
/// the biggest island, which is drawn at the top center and animates between sizes.
struct IslandRootView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var nowPlaying: NowPlayingManager
    @ObservedObject var lyrics: LyricsManager
    @ObservedObject var power: PowerMonitor
    @ObservedObject var settings: AppSettings
    @ObservedObject var audio: AudioOutputMonitor
    /// Not observed here on purpose: only the bars redraw when the sound or tempo changes.
    let bars: BarEngine
    let timer: IslandTimer
    let history: ListeningHistory
    let shelf: FileShelf
    let actions: IslandActions

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            island
                .opacity(model.mode == .hidden ? 0 : 1)
                .scaleEffect(model.mode == .hidden ? 0.85 : 1, anchor: .top)
        }
        // Fill the panel and pin the island to its top center, whatever the panel's size.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .animation(settings.animationStyle.spring, value: model.layout)
        .animation(.easeInOut(duration: 0.25), value: model.mode)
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

    private var island: some View {
        let layout = model.layout
        let shape = IslandShape(
            earRadius: layout.earRadius,
            topRadius: layout.topRadius,
            bottomRadius: layout.bottomRadius
        )
        let raised = model.mode == .expanded || model.mode == .hud
        return ZStack(alignment: .top) {
            shape.fill(Color.black)
            content
                .padding(.horizontal, layout.earRadius)
                .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .clipShape(shape)
        .contentShape(shape)
        .shadow(color: Color.black.opacity(raised ? 0.4 : 0), radius: 14, x: 0, y: 6)
        .padding(.top, layout.topGap)
    }

    @ViewBuilder
    private var content: some View {
        switch model.mode {
        case .hidden, .idle:
            Color.clear
        case .compact:
            if let info = nowPlaying.info {
                CompactMusicView(
                    info: info,
                    artwork: nowPlaying.artwork,
                    artworkAccent: nowPlaying.accent,
                    barColor: barColor,
                    metrics: model.metrics,
                    layout: model.layout,
                    compactText: model.compactTight ? CompactMusicView.tightChoice(settings.compactText) : settings.compactText,
                    artistBeside: settings.artistPlacement == .beside,
                    showLiveLyric: model.showLiveLyric,
                    lyrics: lyrics,
                    bars: bars,
                    nudge: model.swipeNudge,
                    timer: timer,
                    showsTimer: model.showsTimer,
                    onTap: actions.expand
                )
                .transition(IslandRootView.contentTransition)
            }
        case .timer:
            CompactTimerView(timer: timer, onTap: actions.expand)
                .transition(IslandRootView.contentTransition)
        case .shelf:
            CompactShelfView(shelf: shelf, onTap: actions.expand)
                .transition(IslandRootView.contentTransition)
        case .drop:
            DropZoneView(layout: model.layout, side: model.dropSide, offersAirDrop: settings.shelfOffersAirDrop)
                .transition(IslandRootView.contentTransition)
        case .expanded:
            if let info = nowPlaying.info {
                ExpandedMusicView(
                    info: info,
                    artwork: nowPlaying.artwork,
                    appIcon: nowPlaying.appIcon,
                    artworkAccent: nowPlaying.accent,
                    barColor: barColor,
                    layout: model.layout,
                    showLyrics: model.showLyricsSection,
                    lyricsEnabled: settings.showLyrics,
                    lyrics: lyrics,
                    outputSymbol: audio.current?.symbolName ?? "speaker.wave.2.fill",
                    bars: bars,
                    nudge: model.swipeNudge,
                    panel: model.panel,
                    timer: timer,
                    audio: audio,
                    settings: settings,
                    shelf: shelf,
                    actions: actions
                )
                .transition(IslandRootView.contentTransition)
            } else {
                IdleExpandedView(
                    layout: model.layout,
                    power: power,
                    panel: model.panel,
                    timer: timer,
                    audio: audio,
                    settings: settings,
                    shelf: shelf,
                    history: history,
                    actions: actions
                )
                    .transition(IslandRootView.contentTransition)
            }
        case .hud:
            if let hud = model.hud {
                HUDView(
                    content: hud,
                    layout: model.layout,
                    battery: model.airpodsBattery,
                    volume: model.airpodsVolume,
                    artwork: nowPlaying.artwork,
                    artworkAccent: nowPlaying.accent,
                    barColor: barColor,
                    isPlaying: nowPlaying.info?.isPlaying ?? false,
                    songInfo: nowPlaying.info,
                    bars: bars
                )
                .transition(IslandRootView.contentTransition)
            }
        }
    }

    private static var contentTransition: AnyTransition {
        AnyTransition.asymmetric(
            insertion: AnyTransition.opacity.animation(.easeOut(duration: 0.22).delay(0.1)),
            removal: AnyTransition.opacity.animation(.easeIn(duration: 0.08))
        )
    }
}
