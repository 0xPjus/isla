import SwiftUI
import AppKit

/// The full player shown when the pointer rests on the island.
struct ExpandedMusicView: View {
    let info: NowPlayingInfo
    let artwork: NSImage?
    let appIcon: NSImage?
    let artworkAccent: Color
    let barColor: Color
    let layout: IslandLayout
    /// Whether the lyrics block is part of the layout right now.
    let showLyrics: Bool
    /// Whether lyrics are switched on in the settings.
    let lyricsEnabled: Bool
    @ObservedObject var lyrics: LyricsManager
    let outputSymbol: String
    let bars: BarEngine
    /// -1 or 1 for a moment after a two-finger swipe, so the island reacts right away.
    var nudge: CGFloat = 0
    /// The panel open under the controls.
    var panel: PlayerPanel = .none
    let timer: IslandTimer
    let audio: AudioOutputMonitor
    @ObservedObject var settings: AppSettings
    let shelf: FileShelf
    let actions: IslandActions

    @State var scrubFraction: Double?

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: 56)
            progressRow
                .frame(height: 16)
                .padding(.top, 10)
            controls
                .frame(height: 34)
                .padding(.top, 8)
            if panel == .sound {
                SoundPanel(audio: audio)
                    .padding(.top, 10)
                    .transition(.opacity)
            } else if panel == .timer {
                TimerPanel(timer: timer, settings: settings)
                    .padding(.top, 10)
                    .transition(.opacity)
            } else if panel == .shelf {
                ShelfPanel(shelf: shelf)
                    .padding(.top, 10)
                    .transition(.opacity)
            } else if showLyrics {
                ExpandedLyricsView(info: info, lyrics: lyrics)
                    .frame(height: 46)
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, layout.contentTop)
        .padding(.bottom, IslandSizes.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var subtitle: String {
        if info.artist.isEmpty { return info.album }
        if info.album.isEmpty { return info.artist }
        return "\(info.artist) · \(info.album)"
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(action: actions.openPlayer) {
                ArtworkView(image: artwork, size: 56, cornerRadius: 12, accent: artworkAccent, info: info, bars: bars)
            }
            .buttonStyle(IslandButtonStyle())
            .help("Open the player")
            .offset(x: nudge * 8)

            ZStack(alignment: .leading) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color.white.opacity(0.58))
                        .lineLimit(1)
                }
                .id(info.trackKey)
                .transition(.opacity)
            }
            .offset(x: nudge * 14)
            .animation(.easeInOut(duration: 0.25), value: info.trackKey)

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 8) {
                if let icon = appIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 16, height: 16)
                }
                LiveAudioBars(
                    engine: bars,
                    info: info,
                    color: barColor,
                    barCount: 5,
                    height: 16,
                    barWidth: 3
                )
            }
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.55), value: nudge)
    }

    private var progressRow: some View {
        TimelineView(.periodic(from: Date(), by: 0.5)) { context in
            let live = info.progress(at: context.date)
            let fraction = scrubFraction ?? live
            let elapsed = info.duration > 0 ? fraction * info.duration : info.position(at: context.date)
            HStack(spacing: 8) {
                Text(formatPlaybackTime(elapsed))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.55))
                    .frame(width: 42, alignment: .leading)
                ScrubBar(
                    progress: live,
                    tint: barColor,
                    onScrub: { value in actions.seek(value) },
                    onDragChanged: { value in scrubFraction = value }
                )
                Text(remainingText(elapsed: elapsed))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.55))
                    .frame(width: 42, alignment: .trailing)
            }
        }
    }

    private func remainingText(elapsed: Double) -> String {
        guard info.duration > 0 else { return "LIVE" }
        return "-" + formatPlaybackTime(max(0, info.duration - elapsed))
    }

    private var controls: some View {
        ZStack {
            HStack(spacing: 0) {
                IslandIconButton(systemName: "backward.fill", size: 17, action: actions.previous)
                IslandIconButton(
                    systemName: info.isPlaying ? "pause.fill" : "play.fill",
                    size: 22,
                    frameSize: 40,
                    action: actions.playPause
                )
                .padding(.horizontal, 14)
                IslandIconButton(systemName: "forward.fill", size: 17, action: actions.next)
            }
            sideControls
        }
    }

    /// Lyrics and the timer on the left, the sound on the right.
    private var sideControls: some View {
        HStack(spacing: 2) {
            IslandIconButton(
                systemName: lyricsEnabled ? "quote.bubble.fill" : "quote.bubble",
                size: 13,
                color: Color.white.opacity(lyricsEnabled ? 0.9 : 0.45),
                action: actions.toggleLyrics
            )
            .help(lyricsEnabled ? "Hide lyrics" : "Show lyrics")

            if settings.timerEnabled {
                TimerButton(timer: timer, isOpen: panel == .timer, action: { actions.togglePanel(.timer) })
            }

            Spacer(minLength: 0)

            if settings.shelfEnabled {
                ShelfButton(shelf: shelf, isOpen: panel == .shelf, action: { actions.togglePanel(.shelf) })
            }
            if settings.soundPanelEnabled {
                IslandIconButton(
                    systemName: outputSymbol,
                    size: 13,
                    color: Color.white.opacity(panel == .sound ? 1 : 0.65),
                    action: { actions.togglePanel(.sound) }
                )
                .help("Volume and output")
            } else {
                Image(systemName: outputSymbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .frame(width: 30, height: 30)
                    .help("Audio output")
            }
        }
    }
}

/// Current and next lyric line, or a status message.
struct ExpandedLyricsView: View {
    let info: NowPlayingInfo
    @ObservedObject var lyrics: LyricsManager

    var body: some View {
        if lyrics.state.hasSyncedLines {
            syncedLines
        } else {
            Text(statusMessage)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var statusMessage: String {
        switch lyrics.state {
        case .loading:
            return "Looking for lyrics…"
        case .plain:
            return "Lyrics for this song aren't synced"
        case .instrumental:
            return "Instrumental"
        default:
            return "No lyrics found"
        }
    }

    private var syncedLines: some View {
        TimelineView(.periodic(from: Date(), by: 0.25)) { context in
            let index = lyrics.lineIndex(at: info.position(at: context.date))
            let nextIndex = (index ?? -1) + 1
            ZStack {
                VStack(spacing: 5) {
                    Text(lyrics.text(at: index))
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                    Text(lyrics.text(at: nextIndex))
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.4))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .id(index ?? -1)
                .transition(
                    AnyTransition.asymmetric(
                        insertion: AnyTransition.move(edge: .bottom).combined(with: .opacity),
                        removal: AnyTransition.move(edge: .top).combined(with: .opacity)
                    )
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.easeInOut(duration: 0.3), value: index ?? -1)
        }
    }
}
