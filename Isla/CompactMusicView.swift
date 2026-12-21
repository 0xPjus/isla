import SwiftUI
import AppKit

/// The collapsed island while music plays: artwork on the left, bars on the right.
/// On Macs with a real notch the middle stays empty (the camera sits there). Otherwise the
/// middle shows the song and/or artist. An optional second row shows live lyrics.
struct CompactMusicView: View {
    let info: NowPlayingInfo
    let artwork: NSImage?
    let artworkAccent: Color
    let barColor: Color
    let metrics: ScreenMetrics
    let layout: IslandLayout
    let compactText: CompactText
    /// Song and artist on one line instead of two.
    var artistBeside: Bool = false
    let showLiveLyric: Bool
    @ObservedObject var lyrics: LyricsManager
    let bars: BarEngine
    /// -1 or 1 for a moment after a two-finger swipe, so the island reacts right away.
    var nudge: CGFloat = 0
    var timer: IslandTimer? = nil
    var showsTimer = false
    let onTap: () -> Void

    /// Text size of the single line (song or artist only).
    static let singleLineFontSize: CGFloat = 11.5

    static func artworkSize(rowHeight: CGFloat) -> CGFloat {
        max(14, min(rowHeight - 10, 22))
    }

    /// Room taken by everything but the text on a screen without a notch: the artwork, the
    /// bars and their padding (see `topRow`).
    static func widthWithoutText(rowHeight: CGFloat) -> CGFloat {
        let art = artworkSize(rowHeight: rowHeight)
        let side = max(6, (rowHeight - art) / 2 + 2)
        return 2 * side + 2 * art + 16
    }

    /// What stays when the island makes room for the menu bar: the song's name, or the
    /// artist's when only the artist is chosen.
    static func tightChoice(_ choice: CompactText) -> CompactText {
        choice == .artist ? .artist : .title
    }

    static func tightText(for info: NowPlayingInfo, choice: CompactText) -> String {
        if tightChoice(choice) == .artist && !info.artist.isEmpty {
            return info.artist
        }
        return info.title
    }

    var body: some View {
        VStack(spacing: 0) {
            topRow
                .frame(height: rowHeight)
            if showLiveLyric {
                LiveLyricLine(info: info, lyrics: lyrics)
                    .frame(height: IslandSizes.liveLyricRow - 4)
                    .padding(.horizontal, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    private var rowHeight: CGFloat {
        let lyricRow: CGFloat = showLiveLyric ? IslandSizes.liveLyricRow : 0
        return max(16, layout.size.height - lyricRow)
    }

    private var artSize: CGFloat {
        CompactMusicView.artworkSize(rowHeight: rowHeight)
    }

    private var sidePadding: CGFloat {
        if metrics.hasNotch { return 12 }
        return max(6, (rowHeight - artSize) / 2 + 2)
    }

    private var topRow: some View {
        HStack(spacing: 0) {
            ArtworkView(image: artwork, size: artSize, cornerRadius: artSize * 0.28, accent: artworkAccent, info: info, bars: bars)
                .padding(.leading, sidePadding)
                .offset(x: nudge * 6)
            middle
                .offset(x: nudge * 10)
            if showsTimer, let timer = timer {
                CompactTimerBadge(timer: timer)
                    .padding(.trailing, 7)
                    .transition(.opacity)
            }
            LiveAudioBars(
                engine: bars,
                info: info,
                color: barColor,
                barCount: 4,
                height: artSize * 0.72,
                barWidth: 2.6
            )
            .frame(width: artSize)
            .padding(.trailing, sidePadding)
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.55), value: nudge)
    }

    @ViewBuilder
    private var middle: some View {
        if metrics.hasNotch {
            // The camera hides the middle of a real notch.
            Spacer(minLength: metrics.notchWidth)
        } else if compactText == .none {
            Spacer(minLength: 8)
        } else {
            ZStack {
                textBlock
                    .id(info.trackKey)
                    .transition(.opacity)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity)
            .animation(.easeInOut(duration: 0.25), value: info.trackKey)
        }
    }

    @ViewBuilder
    private var textBlock: some View {
        switch compactText {
        case .titleAndArtist:
            if info.artist.isEmpty {
                singleLine(info.title)
            } else if artistBeside || rowHeight < 26 {
                titleBesideArtist
            } else {
                VStack(spacing: 0) {
                    Text(info.title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.95))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(info.artist)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        case .title:
            singleLine(info.title)
        case .artist:
            singleLine(info.artist.isEmpty ? info.title : info.artist)
        case .none:
            EmptyView()
        }
    }

    /// "Song · Artist" on one line, the artist a little dimmer.
    private var titleBesideArtist: some View {
        (
            Text(info.title)
                .foregroundStyle(Color.white.opacity(0.95))
            + Text(verbatim: " · " + info.artist)
                .fontWeight(.medium)
                .foregroundStyle(Color.white.opacity(0.58))
        )
        .font(.system(size: 11.5, weight: .semibold))
        .lineLimit(1)
        .truncationMode(.tail)
    }

    private func singleLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: CompactMusicView.singleLineFontSize, weight: .semibold))
            .foregroundStyle(Color.white.opacity(0.92))
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// One line of synced lyrics, following the playback position.
struct LiveLyricLine: View {
    let info: NowPlayingInfo
    @ObservedObject var lyrics: LyricsManager

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 0.25)) { context in
            let text = lyrics.line(at: info.position(at: context.date)) ?? "♪"
            ZStack {
                Text(text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
                    .id(text)
                    .transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.2), value: text)
        }
    }
}
