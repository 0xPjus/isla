import SwiftUI
import AppKit

/// The times and the progress bar of the two cards.
private struct LockScreenProgress: View {
    let info: NowPlayingInfo
    let fontSize: CGFloat
    let timeWidth: CGFloat
    let spacing: CGFloat
    let barHeight: CGFloat
    let live: Bool
    let onSeek: (Double) -> Void

    @State var scrubFraction: Double?

    var body: some View {
        if live {
            TimelineView(.periodic(from: Date(), by: 0.5)) { context in
                row(at: context.date)
            }
        } else {
            row(at: Date())
        }
    }

    private func row(at date: Date) -> some View {
        let current = info.progress(at: date)
        let fraction = scrubFraction ?? current
        let elapsed = info.duration > 0 ? fraction * info.duration : info.position(at: date)
        let remaining = info.duration > 0 ? "-" + formatPlaybackTime(max(0, info.duration - elapsed)) : ""
        return HStack(spacing: spacing) {
            Text(formatPlaybackTime(elapsed))
                .frame(minWidth: timeWidth, alignment: .leading)
            LockScreenScrubber(progress: current, height: barHeight, onScrub: onSeek, onDragChanged: { scrubFraction = $0 })
                .disabled(info.duration <= 0)
            Text(remaining)
                .frame(minWidth: timeWidth, alignment: .trailing)
        }
        .font(.system(size: fontSize, weight: .medium).monospacedDigit())
        .foregroundStyle(Color.white.opacity(0.6))
    }
}

/// Previous, play or pause and next in the middle, with where the sound is playing on the right.
private struct LockScreenCardControls: View {
    let isPlaying: Bool
    let outputSymbol: String
    let spacing: CGFloat
    /// The symbol's size and the button's, for the outer two and the middle one.
    let side: (CGFloat, CGFloat)
    let middle: (CGFloat, CGFloat)
    let output: CGFloat
    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void

    var body: some View {
        ZStack {
            HStack(spacing: spacing) {
                LockScreenControlButton(systemName: "backward.fill", size: side.0, frame: side.1, action: onPrevious)
                LockScreenControlButton(systemName: isPlaying ? "pause.fill" : "play.fill", size: middle.0, frame: middle.1, action: onPlayPause)
                LockScreenControlButton(systemName: "forward.fill", size: side.0, frame: side.1, action: onNext)
            }
            HStack {
                Spacer(minLength: 0)
                Image(systemName: outputSymbol)
                    .font(.system(size: output))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .frame(width: output * 1.9)
            }
        }
        .frame(height: middle.1)
    }
}

/// The music bars in a card's corner.
private struct LockScreenCornerBars: View {
    let info: NowPlayingInfo
    let bars: BarEngine?
    let height: CGFloat

    var body: some View {
        if let bars = bars {
            LiveAudioBars(engine: bars, info: info, color: Color.white.opacity(0.82), barCount: 4, height: height, barWidth: height * 0.18)
        } else {
            Image(systemName: "waveform")
                .font(.system(size: height, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.82))
        }
    }
}

/// The small clear card under the artwork (Artwork and Card).
struct LockScreenSmallCard: View {
    let info: NowPlayingInfo
    let layout: LockScreenLayout
    let outputSymbol: String
    let bars: BarEngine?
    let live: Bool
    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void
    let onSeek: (Double) -> Void

    var body: some View {
        // Everything is sized for a 229 point wide card.
        let unit = max(0.6, layout.smallCardSize.width / 229)
        VStack(spacing: 0) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 1.5 * unit) {
                    Text(verbatim: info.title)
                        .font(.system(size: 11.5 * unit, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.95))
                    if !info.artist.isEmpty {
                        Text(verbatim: info.artist)
                            .font(.system(size: 10.5 * unit))
                            .foregroundStyle(Color.white.opacity(0.7))
                    }
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 22 * unit)
                .frame(maxWidth: .infinity)
                .id(info.trackKey)
                .transition(.opacity)
                LockScreenCornerBars(info: info, bars: live ? bars : nil, height: 10 * unit)
                    .padding(.top, 2 * unit)
            }
            Spacer(minLength: 0)
            LockScreenProgress(
                info: info, fontSize: 8.5 * unit, timeWidth: 24 * unit, spacing: 6 * unit,
                barHeight: 3 * unit, live: live, onSeek: onSeek
            )
            Spacer(minLength: 0)
            LockScreenCardControls(
                isPlaying: info.isPlaying, outputSymbol: outputSymbol, spacing: 16 * unit,
                side: (13 * unit, 28 * unit), middle: (17 * unit, 30 * unit), output: 12 * unit,
                onPrevious: onPrevious, onPlayPause: onPlayPause, onNext: onNext
            )
        }
        .padding(.horizontal, 13 * unit)
        .padding(.top, 9 * unit)
        .padding(.bottom, 6 * unit)
        .shadow(color: Color.black.opacity(0.25), radius: 2, x: 0, y: 0.5)
        .frame(width: layout.smallCardSize.width, height: layout.smallCardSize.height)
        .modifier(LockScreenGlass(cornerRadius: layout.glass.corner, live: live, isClear: true))
        .animation(.easeInOut(duration: 0.3), value: info.trackKey)
    }
}

/// One glass card with everything in it (Compact Card).
struct LockScreenWideCard: View {
    let info: NowPlayingInfo
    let artwork: NSImage?
    let accent: Color
    let layout: LockScreenLayout
    let outputSymbol: String
    let bars: BarEngine?
    let live: Bool
    let onPrevious: () -> Void
    let onPlayPause: () -> Void
    let onNext: () -> Void
    let onSeek: (Double) -> Void

    var body: some View {
        let unit = layout.unit
        VStack(spacing: 0) {
            header(unit)
            LockScreenProgress(
                info: info, fontSize: 11 * unit, timeWidth: 30 * unit, spacing: 8 * unit,
                barHeight: 4 * unit, live: live, onSeek: onSeek
            )
            .padding(.top, 12 * unit)
            LockScreenCardControls(
                isPlaying: info.isPlaying, outputSymbol: outputSymbol, spacing: 30 * unit,
                side: (18 * unit, 38 * unit), middle: (25 * unit, 44 * unit), output: 14 * unit,
                onPrevious: onPrevious, onPlayPause: onPlayPause, onNext: onNext
            )
            .padding(.top, 2 * unit)
        }
        .padding(.horizontal, 18 * unit)
        .padding(.top, 16 * unit)
        .padding(.bottom, 10 * unit)
        .frame(width: layout.wideCardSize.width, height: layout.wideCardSize.height, alignment: .top)
        .modifier(LockScreenGlass(cornerRadius: layout.glass.corner, live: live))
        .animation(.easeInOut(duration: 0.3), value: info.trackKey)
    }

    private func header(_ unit: CGFloat) -> some View {
        HStack(alignment: .center, spacing: 14 * unit) {
            ArtworkView(image: artwork, size: 62 * unit, cornerRadius: 13 * unit, accent: accent, info: info, bars: bars)
                .shadow(color: Color.black.opacity(0.3), radius: 6 * unit, x: 0, y: 3 * unit)
            VStack(alignment: .leading, spacing: 3 * unit) {
                Text(verbatim: info.title)
                    .font(.system(size: 15 * unit, weight: .semibold))
                    .foregroundStyle(Color.white)
                if !info.artist.isEmpty {
                    Text(verbatim: info.artist)
                        .font(.system(size: 13 * unit))
                        .foregroundStyle(Color.white.opacity(0.62))
                }
            }
            .lineLimit(1)
            .truncationMode(.tail)
            .id(info.trackKey)
            .transition(.opacity)
            .frame(maxWidth: .infinity, alignment: .leading)
            LockScreenCornerBars(info: info, bars: live ? bars : nil, height: 14 * unit)
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 6 * unit)
        }
        .frame(height: 62 * unit)
    }
}

/// The three looks side by side in Settings, drawn with the song that's playing.
struct LockScreenStylePicker: View {
    @Binding var selection: LockScreenStyle
    let info: NowPlayingInfo
    let artwork: NSImage?
    let accent: Color

    var body: some View {
        HStack(spacing: 12) {
            ForEach(LockScreenStyle.allCases) { style in
                Button {
                    selection = style
                } label: {
                    VStack(spacing: 6) {
                        preview(style)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(selection == style ? Color.accentColor : Color.white.opacity(0.1), lineWidth: selection == style ? 2.5 : 1)
                            )
                        Text(style.label)
                            .font(.caption)
                            .foregroundStyle(selection == style ? Color.primary : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
    }

    private func preview(_ style: LockScreenStyle) -> some View {
        let layout = LockScreenLayout(screenHeight: 881, style: style)
        return ZStack {
            LinearGradient(
                colors: [Color(red: 0.2, green: 0.2, blue: 0.42), Color(red: 0.08, green: 0.08, blue: 0.2)],
                startPoint: .top,
                endPoint: .bottom
            )
            LockScreenPlayerStack(info: info, artwork: artwork, accent: accent, layout: layout, outputSymbol: "laptopcomputer", live: false)
                .frame(width: layout.contentSize.width, height: layout.contentSize.height)
                .scaleEffect(0.24)
                .frame(width: 130, height: 112)
                .environment(\.colorScheme, .dark)
        }
        .frame(height: 118)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .allowsHitTesting(false)
    }
}
