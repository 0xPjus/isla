import SwiftUI
import AppKit

/// What Isla draws when a song has no artwork (music files you downloaded, some radio
/// streams). Chosen in Settings, under Music & Lyrics.
enum MissingArtworkStyle: String, CaseIterable, Identifiable {
    case vinyl
    case aurora
    case waveform
    case cassette
    case initial
    case graphite
    case classic

    /// The UserDefaults key. `AppSettings` and `ArtworkView` both read it.
    static let defaultsKey = "missingArtwork"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vinyl: return "Vinyl"
        case .aurora: return "Aurora"
        case .waveform: return "Sound Wave"
        case .cassette: return "Cassette"
        case .initial: return "Letter"
        case .graphite: return "Graphite"
        case .classic: return "Classic"
        }
    }

    var detail: String {
        switch self {
        case .vinyl: return "A record in the song's color. Its label turns while the song plays and stops when you pause."
        case .aurora: return "Soft colors that drift slowly while the song plays, like an abstract album cover."
        case .waveform: return "Bars that move with the music, the same way as the bars in the island."
        case .cassette: return "A tape in the song's color, with reels that turn while it plays."
        case .initial: return "The song's first letter on its own color, like a contact without a photo."
        case .graphite: return "A quiet gray square with a note, like Apple Music."
        case .classic: return "A colored square with a note."
        }
    }
}

/// Colors picked from a song's name, so every song without artwork gets its own, and always
/// the same one.
struct SongPalette: Equatable {
    /// The bright color: labels, bars, highlights.
    let light: Color
    /// The deeper color of the same family.
    let deep: Color
    /// The deep color, much darker: backgrounds.
    let night: Color
    /// The light color, brighter still.
    let glow: Color

    /// Handpicked pairs (light, then deep) that look good on black. A plain color wheel gives
    /// muddy greens and yellows.
    private static let swatches: [(Double, Double, Double, Double, Double, Double)] = [
        (0.98, 0.45, 0.38, 0.78, 0.18, 0.30), // coral
        (0.99, 0.65, 0.26, 0.88, 0.34, 0.14), // amber
        (0.98, 0.80, 0.33, 0.90, 0.50, 0.13), // gold
        (0.44, 0.85, 0.52, 0.09, 0.55, 0.45), // green
        (0.30, 0.83, 0.79, 0.09, 0.45, 0.65), // teal
        (0.38, 0.77, 0.99, 0.16, 0.43, 0.89), // sky
        (0.40, 0.56, 0.99, 0.33, 0.27, 0.85), // blue
        (0.68, 0.51, 0.99, 0.42, 0.23, 0.80), // violet
        (0.97, 0.45, 0.71, 0.66, 0.21, 0.68), // pink
        (0.97, 0.37, 0.40, 0.64, 0.11, 0.25), // red
    ]

    init(seed: String) {
        let index = Int(SongPalette.stableHash(seed) % UInt64(SongPalette.swatches.count))
        let s = SongPalette.swatches[index]
        light = Color(red: s.0, green: s.1, blue: s.2)
        deep = Color(red: s.3, green: s.4, blue: s.5)
        night = Color(red: s.3 * 0.26, green: s.4 * 0.26, blue: s.5 * 0.26)
        glow = Color(
            red: s.0 + (1 - s.0) * 0.4,
            green: s.1 + (1 - s.1) * 0.4,
            blue: s.2 + (1 - s.2) * 0.4
        )
    }

    init(info: NowPlayingInfo?) {
        self.init(seed: SongPalette.seed(for: info))
    }

    static func seed(for info: NowPlayingInfo?) -> String {
        guard let info = info else { return "" }
        return info.title.lowercased() + "\u{1F}" + info.artist.lowercased()
    }

    /// FNV-1a: the same text always gives the same number. Swift's own hash changes at
    /// every launch, which would give a song a new color each time.
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }
}

/// How far the record and the tape reels have turned. It follows the playback position, so
/// they stop when the song pauses and spin along when you seek.
private func turnAngle(_ info: NowPlayingInfo?, at date: Date, degreesPerSecond: Double) -> Double {
    guard let info = info else { return 0 }
    return (info.position(at: date) * degreesPerSecond).truncatingRemainder(dividingBy: 360)
}

/// The picture drawn in place of missing artwork.
struct ArtworkPlaceholder: View {
    let style: MissingArtworkStyle
    let size: CGFloat
    /// The song: its color, its first letter, and whether it's playing.
    let info: NowPlayingInfo?
    var bars: BarEngine? = nil
    /// The color of the classic style.
    var accent: Color = .gray

    var body: some View {
        content
            .frame(width: size, height: size)
            .clipped()
    }

    private var palette: SongPalette { SongPalette(info: info) }

    @ViewBuilder
    private var content: some View {
        switch style {
        case .vinyl:
            VinylArt(size: size, palette: palette, info: info)
        case .aurora:
            AuroraArt(size: size, palette: palette, info: info)
        case .waveform:
            WaveformArt(size: size, palette: palette, info: info, bars: bars)
        case .cassette:
            CassetteArt(size: size, palette: palette, info: info)
        case .initial:
            InitialArt(size: size, palette: palette, info: info)
        case .graphite:
            GraphiteArt(size: size)
        case .classic:
            ClassicArt(size: size, accent: accent)
        }
    }
}

// MARK: - Vinyl

struct VinylArt: View {
    let size: CGFloat
    let palette: SongPalette
    let info: NowPlayingInfo?

    var body: some View {
        ZStack {
            palette.night
            LinearGradient(
                colors: [palette.deep.opacity(0.6), Color.clear],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            record
            // Only the label redraws while it turns.
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !(info?.isPlaying ?? false))) { context in
                label
                    .rotationEffect(.degrees(turnAngle(info, at: context.date, degreesPerSecond: 100)))
            }
            .frame(width: labelSize, height: labelSize)
        }
        .frame(width: size, height: size)
    }

    private var disc: CGFloat { size * 0.88 }

    private var labelSize: CGFloat { disc * (size < 30 ? 0.46 : 0.38) }

    private var grooveCount: Int {
        if size < 30 { return 2 }
        if size < 90 { return 5 }
        return 16
    }

    /// Light catching the grooves: two soft wedges on opposite sides. They stay still while
    /// the label turns, like a real reflection.
    private static let sheen = AngularGradient(
        gradient: Gradient(stops: [
            .init(color: Color.white.opacity(0), location: 0),
            .init(color: Color.white.opacity(0.13), location: 0.09),
            .init(color: Color.white.opacity(0), location: 0.2),
            .init(color: Color.white.opacity(0), location: 0.5),
            .init(color: Color.white.opacity(0.08), location: 0.59),
            .init(color: Color.white.opacity(0), location: 0.7),
            .init(color: Color.white.opacity(0), location: 1),
        ]),
        center: .center,
        angle: .degrees(-40)
    )

    private var record: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.17), Color(white: 0.08), Color(white: 0.03)],
                        center: .center,
                        startRadius: disc * 0.18,
                        endRadius: disc * 0.5
                    )
                )
            ForEach(0..<grooveCount, id: \.self) { index in
                Circle()
                    .stroke(
                        Color.white.opacity(index % 3 == 1 ? 0.09 : 0.045),
                        lineWidth: max(0.5, disc * 0.004)
                    )
                    .frame(width: grooveDiameter(index), height: grooveDiameter(index))
            }
            Circle()
                .fill(VinylArt.sheen)
            Circle()
                .stroke(Color.white.opacity(0.08), lineWidth: max(0.5, disc * 0.006))
        }
        .frame(width: disc, height: disc)
        .shadow(color: Color.black.opacity(0.45), radius: size * 0.04, x: 0, y: size * 0.015)
    }

    private func grooveDiameter(_ index: Int) -> CGFloat {
        let fraction = (CGFloat(index) + 1) / (CGFloat(grooveCount) + 1)
        return disc * (0.44 + 0.52 * fraction)
    }

    private var label: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [palette.light, palette.deep], startPoint: .top, endPoint: .bottom))
            // A darker quarter, so you can see the label turn.
            PieSlice(start: .degrees(-90), end: .degrees(0))
                .fill(Color.black.opacity(0.24))
            if size >= 40 {
                Circle()
                    .stroke(Color.white.opacity(0.35), lineWidth: max(0.5, labelSize * 0.02))
                    .frame(width: labelSize * 0.72, height: labelSize * 0.72)
            }
            Circle()
                .fill(Color(white: 0.05))
                .frame(width: max(1.5, labelSize * 0.12), height: max(1.5, labelSize * 0.12))
        }
        .frame(width: labelSize, height: labelSize)
    }
}

/// A slice of a circle, from `start` to `end`.
struct PieSlice: Shape {
    var start: Angle
    var end: Angle

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: center)
        path.addArc(
            center: center,
            radius: min(rect.width, rect.height) / 2,
            startAngle: start,
            endAngle: end,
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - Aurora

struct AuroraArt: View {
    let size: CGFloat
    let palette: SongPalette
    let info: NowPlayingInfo?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !(info?.isPlaying ?? false))) { context in
            AuroraFrame(size: size, palette: palette, time: info?.position(at: context.date) ?? 0)
        }
        .frame(width: size, height: size)
    }
}

/// The aurora at `time` seconds into the song.
struct AuroraFrame: View {
    let size: CGFloat
    let palette: SongPalette
    let time: Double

    var body: some View {
        if #available(macOS 15.0, *) {
            mesh
        } else {
            blobs
        }
    }

    @available(macOS 15.0, *)
    private var mesh: some View {
        let a = Float(sin(time * 0.55) * 0.16)
        let b = Float(cos(time * 0.42) * 0.16)
        let c = Float(sin(time * 0.31 + 1.3) * 0.12)
        var points: [SIMD2<Float>] = []
        points.append(SIMD2<Float>(0, 0))
        points.append(SIMD2<Float>(0.5 + c, 0))
        points.append(SIMD2<Float>(1, 0))
        points.append(SIMD2<Float>(0, 0.5 + b * 0.6))
        points.append(SIMD2<Float>(0.5 + a, 0.5 + b))
        points.append(SIMD2<Float>(1, 0.5 - a * 0.6))
        points.append(SIMD2<Float>(0, 1))
        points.append(SIMD2<Float>(0.5 - c, 1))
        points.append(SIMD2<Float>(1, 1))
        var colors: [Color] = []
        colors.append(palette.night)
        colors.append(palette.deep)
        colors.append(palette.night)
        colors.append(palette.light)
        colors.append(palette.glow)
        colors.append(palette.deep)
        colors.append(palette.deep)
        colors.append(palette.night)
        colors.append(palette.light)
        return MeshGradient(width: 3, height: 3, points: points, colors: colors)
            .frame(width: size, height: size)
    }

    /// For macOS 14, which has no mesh gradients: two soft blobs of color.
    private var blobs: some View {
        ZStack {
            palette.night
            Circle()
                .fill(palette.light)
                .frame(width: size * 0.8, height: size * 0.8)
                .offset(x: CGFloat(sin(time * 0.55)) * size * 0.2, y: CGFloat(cos(time * 0.42)) * size * 0.2)
                .blur(radius: size * 0.22)
            Circle()
                .fill(palette.deep)
                .frame(width: size * 0.7, height: size * 0.7)
                .offset(x: CGFloat(cos(time * 0.37)) * size * 0.25, y: CGFloat(sin(time * 0.29)) * size * 0.22)
                .blur(radius: size * 0.2)
        }
        .frame(width: size, height: size)
        .clipped()
    }
}

// MARK: - Sound wave

struct WaveformArt: View {
    let size: CGFloat
    let palette: SongPalette
    let info: NowPlayingInfo?
    let bars: BarEngine?

    var body: some View {
        ZStack {
            Color(white: 0.07)
            RadialGradient(
                colors: [palette.deep.opacity(0.7), Color.clear],
                center: .center,
                startRadius: 0,
                endRadius: size * 0.72
            )
            if !(info?.isPlaying ?? false) {
                restingWave
            } else if let bars = bars {
                LiveAudioBars(
                    engine: bars,
                    info: info,
                    color: palette.light,
                    barCount: barCount,
                    height: size * 0.56,
                    barWidth: barWidth
                )
            } else {
                AudioBars(
                    isPlaying: true,
                    color: palette.light,
                    barCount: barCount,
                    height: size * 0.56,
                    barWidth: barWidth
                )
            }
        }
        .frame(width: size, height: size)
    }

    /// A still wave, a little dimmer, while the song is paused (the moving bars would rest as
    /// a row of dots).
    private var restingWave: some View {
        let pattern: [CGFloat] = barCount == 3 ? [0.5, 1.0, 0.7] : [0.42, 0.78, 1.0, 0.66, 0.38]
        return HStack(alignment: .center, spacing: barWidth * 0.75) {
            ForEach(0..<pattern.count, id: \.self) { index in
                Capsule()
                    .fill(palette.light.opacity(0.6))
                    .frame(width: barWidth, height: max(barWidth, size * 0.56 * pattern[index]))
            }
        }
        .frame(height: size * 0.56)
    }

    private var barCount: Int { size < 30 ? 3 : 5 }

    private var barWidth: CGFloat { max(2, size * (size < 30 ? 0.13 : 0.09)) }
}

// MARK: - Cassette

struct CassetteArt: View {
    let size: CGFloat
    let palette: SongPalette
    let info: NowPlayingInfo?

    var body: some View {
        ZStack {
            palette.night
            tape(width: size * 0.84)
        }
        .frame(width: size, height: size)
    }

    private func tape(width: CGFloat) -> some View {
        let height = width * 0.64
        let detailed = size >= 30
        let reel = detailed ? height * 0.27 : height * 0.3
        let reelGap = width * (detailed ? 0.19 : 0.2)
        return ZStack {
            RoundedRectangle(cornerRadius: width * 0.07, style: .continuous)
                .fill(LinearGradient(colors: [palette.light, palette.deep], startPoint: .top, endPoint: .bottom))
            if detailed {
                // The paper label.
                RoundedRectangle(cornerRadius: width * 0.03, style: .continuous)
                    .fill(Color.white.opacity(0.9))
                    .frame(width: width * 0.84, height: height * 0.6)
                    .offset(y: -height * 0.09)
                // A stripe in the song's color across the label.
                Rectangle()
                    .fill(palette.deep.opacity(0.85))
                    .frame(width: width * 0.84, height: max(1, height * 0.05))
                    .offset(y: -height * 0.3)
                // The window with the reels.
                RoundedRectangle(cornerRadius: height * 0.08, style: .continuous)
                    .fill(Color(white: 0.13))
                    .frame(width: width * 0.58, height: height * 0.32)
                    .offset(y: -height * 0.05)
                // The notch at the bottom where the tape shows.
                Trapezoid()
                    .fill(Color.black.opacity(0.22))
                    .frame(width: width * 0.56, height: height * 0.17)
                    .offset(y: height * 0.415)
            }
            // Only the reels redraw while they turn.
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !(info?.isPlaying ?? false))) { context in
                let angle = turnAngle(info, at: context.date, degreesPerSecond: 150)
                HStack(spacing: reelGap * 2 - reel) {
                    Reel(diameter: reel, angle: angle, detailed: detailed)
                    Reel(diameter: reel, angle: angle + 40, detailed: detailed)
                }
            }
            .frame(width: reelGap * 2 + reel, height: reel)
            .offset(y: detailed ? -height * 0.05 : 0)
        }
        .frame(width: width, height: height)
        .shadow(color: Color.black.opacity(0.4), radius: size * 0.035, x: 0, y: size * 0.015)
    }
}

/// A tape reel: a white hub with three spokes.
private struct Reel: View {
    let diameter: CGFloat
    let angle: Double
    let detailed: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(detailed ? 0.92 : 0.85))
            if detailed {
                ForEach(0..<3, id: \.self) { index in
                    Capsule()
                        .fill(Color(white: 0.2))
                        .frame(width: diameter * 0.14, height: diameter * 0.3)
                        .offset(y: -diameter * 0.24)
                        .rotationEffect(.degrees(Double(index) * 120))
                }
            }
            Circle()
                .fill(Color(white: 0.15))
                .frame(width: diameter * 0.3, height: diameter * 0.3)
        }
        .frame(width: diameter, height: diameter)
        .rotationEffect(.degrees(angle))
    }
}

/// The shape at the bottom of a cassette: wider at the bottom than at the top.
private struct Trapezoid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let inset = rect.width * 0.12
        path.move(to: CGPoint(x: rect.minX + inset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Letter

struct InitialArt: View {
    let size: CGFloat
    let palette: SongPalette
    let info: NowPlayingInfo?

    var body: some View {
        ZStack {
            LinearGradient(colors: [palette.light, palette.deep], startPoint: .topLeading, endPoint: .bottomTrailing)
            // A soft shine from the top corner.
            RadialGradient(
                colors: [Color.white.opacity(0.24), Color.clear],
                center: .topLeading,
                startRadius: 0,
                endRadius: size * 0.95
            )
            if let letter = letter {
                Text(letter)
                    .font(.system(size: size * 0.52, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.96))
                    .shadow(color: Color.black.opacity(0.18), radius: size * 0.025, x: 0, y: size * 0.012)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
            }
        }
        .frame(width: size, height: size)
    }

    /// The first letter or digit of the song's name (or the artist's), skipping symbols
    /// like "(" or "#".
    private var letter: String? {
        guard let info = info else { return nil }
        let source = info.title.isEmpty ? info.artist : info.title
        guard let first = source.first(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return String(first).uppercased()
    }
}

// MARK: - Graphite

struct GraphiteArt: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(white: 0.25), Color(white: 0.16)],
                startPoint: .top,
                endPoint: .bottom
            )
            Image(systemName: "music.note")
                .font(.system(size: size * 0.4, weight: .regular))
                .foregroundStyle(Color(white: 0.58))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Classic

/// A colored square with a note.
struct ClassicArt: View {
    let size: CGFloat
    let accent: Color

    var body: some View {
        ZStack {
            LinearGradient(
                gradient: Gradient(colors: [accent.opacity(0.9), accent.opacity(0.35)]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.85))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Picker

/// The styles side by side in Settings, drawn with the song that's playing.
struct MissingArtworkPicker: View {
    @Binding var selection: MissingArtworkStyle
    let info: NowPlayingInfo
    let bars: BarEngine

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 80, maximum: 104), spacing: 10)], alignment: .leading, spacing: 12) {
            ForEach(MissingArtworkStyle.allCases) { style in
                Button {
                    selection = style
                } label: {
                    VStack(spacing: 6) {
                        ArtworkPlaceholder(
                            style: style,
                            size: 64,
                            info: info,
                            bars: bars,
                            accent: NowPlayingManager.placeholderAccent(for: info)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .padding(4)
                        .overlay(
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .stroke(selection == style ? Color.accentColor : Color.clear, lineWidth: 2.5)
                        )
                        Text(style.label)
                            .font(.caption)
                            .foregroundStyle(selection == style ? Color.primary : Color.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(style.detail)
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Check sheet

/// Every style side by side: big (as on the lock screen), as in the open player and as in
/// the small island.
struct ArtworkStyleSheet: View {
    let info: NowPlayingInfo
    var bigSize: CGFloat = 200

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            ForEach(MissingArtworkStyle.allCases) { style in
                VStack(spacing: 14) {
                    tile(style, size: bigSize, corner: bigSize * 0.04)
                    HStack(alignment: .center, spacing: 14) {
                        tile(style, size: 56, corner: 12)
                        tile(style, size: 18, corner: 18 * 0.28)
                    }
                    Text(style.label)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                }
            }
        }
        .padding(28)
        .background(Color.black)
        .environment(\.colorScheme, .dark)
    }

    private func tile(_ style: MissingArtworkStyle, size: CGFloat, corner: CGFloat) -> some View {
        ArtworkPlaceholder(
            style: style,
            size: size,
            info: info,
            accent: NowPlayingManager.placeholderAccent(for: info)
        )
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}
