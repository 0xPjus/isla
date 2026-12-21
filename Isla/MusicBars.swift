import SwiftUI
import Combine

/// Everything the music bars need to decide how to move: the chosen mode, the sound levels
/// (when Isla may listen) and the song's tempo (when it's known).
final class BarEngine: ObservableObject {
    let spectrum: AudioSpectrum
    let tempo: TempoProvider

    @Published var motion: BarMotion
    @Published private(set) var soundIsLive = false
    @Published private(set) var beatsPerMinute: Double?

    private var cancellables = Set<AnyCancellable>()

    /// Bars at a fixed tempo, for the README pictures.
    init(sampleTempo: Double) {
        spectrum = AudioSpectrum()
        tempo = TempoProvider()
        motion = .beat
        beatsPerMinute = sampleTempo
    }

    init(spectrum: AudioSpectrum, tempo: TempoProvider, motion: BarMotion) {
        self.spectrum = spectrum
        self.tempo = tempo
        self.motion = motion
        spectrum.$isLive
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] live in self?.soundIsLive = live }
            .store(in: &cancellables)
        tempo.$state
            .map { $0.bpm }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] bpm in self?.beatsPerMinute = bpm }
            .store(in: &cancellables)
    }
}

/// The music bars. They follow the real sound when Isla hears it, otherwise the song's beat
/// when its tempo is known, otherwise they use the classic animation.
struct LiveAudioBars: View {
    @ObservedObject var engine: BarEngine
    let info: NowPlayingInfo?
    let color: Color
    var barCount: Int = 4
    var height: CGFloat = 14
    var barWidth: CGFloat = 3

    var body: some View {
        let playing = info?.isPlaying ?? false
        if playing && engine.motion == .sound && engine.soundIsLive {
            RealAudioBars(
                levels: engine.spectrum.levels,
                color: color,
                barCount: barCount,
                height: height,
                barWidth: barWidth
            )
        } else if playing, engine.motion != .simple, let bpm = engine.beatsPerMinute, let info = info {
            BeatBars(
                bpm: bpm,
                info: info,
                color: color,
                barCount: barCount,
                height: height,
                barWidth: barWidth
            )
        } else {
            AudioBars(isPlaying: playing, color: color, barCount: barCount, height: height, barWidth: barWidth)
        }
    }
}

enum BarMath {
    /// Spreads four bands (bass, low mids, high mids, treble) over any number of bars and
    /// turns a level from 0 to 1 into a bar height.
    static func height(index: Int, barCount: Int, bands: [CGFloat], maxHeight: CGFloat, barWidth: CGFloat) -> CGFloat {
        guard !bands.isEmpty else { return barWidth }
        var level = bands[0]
        if barCount > 1 && bands.count > 1 {
            let position = CGFloat(index) / CGFloat(barCount - 1) * CGFloat(bands.count - 1)
            let lower = min(bands.count - 1, max(0, Int(position.rounded(.down))))
            let upper = min(bands.count - 1, lower + 1)
            let fraction = position - CGFloat(lower)
            level = bands[lower] * (1 - fraction) + bands[upper] * fraction
        }
        return max(barWidth, maxHeight * (0.16 + 0.84 * min(1, max(0, level))))
    }
}

/// Bars drawn from measured sound levels.
struct RealAudioBars: View {
    @ObservedObject var levels: SpectrumLevels
    let color: Color
    var barCount: Int = 4
    var height: CGFloat = 14
    var barWidth: CGFloat = 3

    var body: some View {
        HStack(alignment: .center, spacing: barWidth * 0.75) {
            ForEach(0..<barCount, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(
                        width: barWidth,
                        height: BarMath.height(index: index, barCount: barCount, bands: levels.values, maxHeight: height, barWidth: barWidth)
                    )
            }
        }
        .frame(height: height)
        .animation(.linear(duration: 0.07), value: levels.values)
    }
}

/// Bars that pulse with the song's tempo, worked out from the playback position. Kick on
/// every beat (stronger on 1 and 3), snare on 2 and 4, hi-hats in between. The exact moment
/// of the first beat isn't known, so it's in tempo but not always on the hit.
struct BeatBars: View {
    let bpm: Double
    let info: NowPlayingInfo
    let color: Color
    var barCount: Int = 4
    var height: CGFloat = 14
    var barWidth: CGFloat = 3

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !info.isPlaying)) { context in
            let bands = BeatBars.bands(at: info.position(at: context.date), bpm: bpm)
            HStack(alignment: .center, spacing: barWidth * 0.75) {
                ForEach(0..<barCount, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(
                            width: barWidth,
                            height: BarMath.height(index: index, barCount: barCount, bands: bands, maxHeight: height, barWidth: barWidth)
                        )
                }
            }
            .frame(height: height)
        }
    }

    /// Four band levels from 0 to 1 at `time` seconds into the song.
    static func bands(at time: Double, bpm: Double) -> [CGFloat] {
        let beats = max(0, time) * bpm / 60
        let beatInBar = Int(beats.rounded(.down)) % 4

        // A sharp hit that fades until the next one.
        func pulse(_ position: Double, decay: Double) -> Double {
            let phase = position - position.rounded(.down)
            return exp(-phase * decay)
        }
        // Slow drift so the bars never look mechanical.
        func drift(_ speed: Double, _ offset: Double) -> Double {
            0.5 + 0.5 * sin(time * speed + offset)
        }

        let kickAccent = beatInBar % 2 == 0 ? 1.0 : 0.72
        let kick = pulse(beats, decay: 5.5) * kickAccent
        let snare = beatInBar % 2 == 1 ? pulse(beats, decay: 4.0) : 0.25 * pulse(beats, decay: 7)
        let eighths = pulse(beats * 2, decay: 6.5)
        // Very fast songs would flicker with sixteenths, so they get eighths.
        let hats = bpm < 135 ? pulse(beats * 4, decay: 8) : pulse(beats * 2 + 0.5, decay: 7)

        let bass = 0.14 + 0.78 * kick + 0.08 * drift(1.1, 0.3)
        let lowMid = 0.16 + 0.6 * snare + 0.12 * kick + 0.1 * drift(1.7, 1.9)
        let highMid = 0.14 + 0.4 * eighths + 0.3 * snare + 0.12 * drift(2.3, 4.1)
        let treble = 0.1 + 0.45 * hats * (0.7 + 0.3 * drift(3.1, 2.6)) + 0.1 * drift(0.9, 5.2)
        return [bass, lowMid, highMid, treble].map { CGFloat(min(1, max(0, $0))) }
    }
}
