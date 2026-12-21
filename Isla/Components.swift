import SwiftUI
import AppKit
import Combine

/// Formats seconds as m:ss, or h:mm:ss for long media.
func formatPlaybackTime(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "0:00" }
    let total = max(0, Int(seconds.rounded(.down)))
    let hours = total / 3600
    let minutes = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, secs)
    }
    return String(format: "%d:%02d", minutes, secs)
}

/// SF Symbol name for a battery level.
func batterySymbolName(percent: Int, charging: Bool) -> String {
    if charging { return "battery.100.bolt" }
    switch percent {
    case ..<13: return "battery.0"
    case ..<38: return "battery.25"
    case ..<63: return "battery.50"
    case ..<88: return "battery.75"
    default: return "battery.100"
    }
}

/// Album artwork, or the style chosen in Settings when there is none (Music & Lyrics,
/// Songs without artwork). A new picture fades in over the old one instead of popping.
struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let cornerRadius: CGFloat
    var accent: Color = .gray
    /// The song, so a missing picture gets its own color and moves with the music.
    var info: NowPlayingInfo? = nil
    var bars: BarEngine? = nil
    /// Draws this style instead of the one chosen in Settings.
    var style: MissingArtworkStyle? = nil
    @AppStorage(MissingArtworkStyle.defaultsKey) var chosenStyle: MissingArtworkStyle = .vinyl

    var body: some View {
        ZStack {
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .id(ObjectIdentifier(image))
                    .transition(.opacity)
            } else {
                placeholder
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.easeInOut(duration: 0.3), value: image.map { ObjectIdentifier($0) })
    }

    private var placeholder: some View {
        ArtworkPlaceholder(style: style ?? chosenStyle, size: size, info: info, bars: bars, accent: accent)
    }
}

/// Animated equalizer bars, tinted with the artwork color. They rest when playback pauses.
struct AudioBars: View {
    let isPlaying: Bool
    let color: Color
    var barCount: Int = 4
    var height: CGFloat = 14
    var barWidth: CGFloat = 3

    @State var levels: [CGFloat] = [0.45, 0.8, 0.6, 0.95, 0.5, 0.7]
    let ticker = Timer.publish(every: 0.24, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(alignment: .center, spacing: barWidth * 0.75) {
            ForEach(0..<barCount, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(width: barWidth, height: barHeight(for: index))
            }
        }
        .frame(height: height)
        .onReceive(ticker) { _ in
            guard isPlaying else { return }
            withAnimation(.easeInOut(duration: 0.24)) {
                levels = (0..<max(barCount, 1)).map { _ in CGFloat.random(in: 0.28...1.0) }
            }
        }
        .animation(.easeOut(duration: 0.3), value: isPlaying)
    }

    private func barHeight(for index: Int) -> CGFloat {
        let level: CGFloat = isPlaying ? levels[index % levels.count] : 0.22
        return max(barWidth, height * level)
    }
}

/// A progress bar you can drag to seek.
struct ScrubBar: View {
    let progress: Double
    let tint: Color
    let onScrub: (Double) -> Void
    var onDragChanged: ((Double?) -> Void)? = nil

    @State var dragValue: Double?

    var body: some View {
        GeometryReader { geometry in
            let width = max(geometry.size.width, 1)
            let shown = min(1, max(0, dragValue ?? progress))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.16))
                Capsule()
                    .fill(tint)
                    .frame(width: CGFloat(shown) * width)
            }
            .frame(height: dragValue == nil ? 5 : 8)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let fraction = Double(min(max(value.location.x / width, 0), 1))
                        dragValue = fraction
                        onDragChanged?(fraction)
                    }
                    .onEnded { value in
                        let fraction = Double(min(max(value.location.x / width, 0), 1))
                        dragValue = nil
                        onDragChanged?(nil)
                        onScrub(fraction)
                    }
            )
        }
        .frame(height: 16)
        .animation(.easeOut(duration: 0.15), value: dragValue == nil)
    }
}

/// Plain button style with a small press effect.
struct IslandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.65 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// An SF Symbol button with a generous hit area.
struct IslandIconButton: View {
    let systemName: String
    var size: CGFloat = 15
    var weight: Font.Weight = .semibold
    var color: Color = .white
    var frameSize: CGFloat = 30
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(color)
                .frame(width: frameSize, height: frameSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandButtonStyle())
    }
}

/// A battery ring with the percentage inside and a label underneath.
struct BatteryRing: View {
    let level: Int
    let label: String

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.15), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: CGFloat(max(0, min(100, level))) / 100)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(level)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
            }
            .frame(width: 26, height: 26)
            Text(label)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.55))
        }
    }

    private var ringColor: Color {
        if level <= 20 { return Color.red }
        if level <= 40 { return Color.orange }
        return Color.green
    }
}
