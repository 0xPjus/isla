import SwiftUI
import Charts

/// The listening history in Settings: how much, what and who, for a day, a week, a month or
/// everything.
struct YourMusicPane: View {
    @ObservedObject var history: ListeningHistory
    @ObservedObject var settings: AppSettings

    @State var range: HistoryRange = .week
    @State var confirmsClear = false

    var body: some View {
        let summary = history.summary(range)
        Form {
            Section {
                Picker("Show", selection: $range) {
                    ForEach(HistoryRange.allCases) { range in
                        Text(range.label).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if summary.seconds > 0 {
                    ListeningTotals(summary: summary)
                    if range != .today {
                        ListeningChart(days: summary.days)
                    }
                } else {
                    Text(settings.keepHistory
                        ? "Nothing here yet. Play some music and it shows up."
                        : "The history is off. Turn it on below to start counting.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                }
            }

            if !summary.songs.isEmpty {
                Section("Top songs") {
                    ForEach(Array(summary.songs.prefix(10).enumerated()), id: \.element.id) { index, song in
                        SongRow(rank: index + 1, tally: song.tally)
                    }
                }
            }
            if !summary.artists.isEmpty {
                Section("Top artists") {
                    ForEach(Array(summary.artists.prefix(5).enumerated()), id: \.element.id) { index, artist in
                        ArtistRow(rank: index + 1, artist: artist, most: summary.artists[0].seconds)
                    }
                }
            }

            Section {
                Toggle("Keep a listening history", isOn: $settings.keepHistory)
                Button("Clear History…", role: .destructive) {
                    confirmsClear = true
                }
                .disabled(history.days.isEmpty)
            } footer: {
                Text("Counts music from any player, your own files included. A song counts as played after 30 seconds. Browsers, videos and anything longer than 20 minutes don't count. It's saved only on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Clear your listening history?", isPresented: $confirmsClear) {
            Button("Clear History", role: .destructive, action: history.clear)
        } message: {
            Text("This can't be undone.")
        }
    }
}

/// Time, plays and songs, side by side.
struct ListeningTotals: View {
    let summary: ListeningHistory.Summary

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            total(listeningTime(summary.seconds), "listened")
            total("\(summary.plays)", summary.plays == 1 ? "play" : "plays")
            total("\(summary.songCount)", summary.songCount == 1 ? "song" : "different songs")
        }
        .padding(.vertical, 4)
    }

    private func total(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Minutes per day.
struct ListeningChart: View {
    let days: [ListeningHistory.Day]

    /// "All Time" shows the last three months at most, so the bars stay readable.
    private var shown: [ListeningHistory.Day] { Array(days.suffix(90)) }

    var body: some View {
        Chart(shown) { day in
            BarMark(
                x: .value("Day", day.id, unit: .day),
                y: .value("Minutes", day.minutes)
            )
            .foregroundStyle(Color.accentColor.gradient)
            .cornerRadius(3)
        }
        .chartXAxis {
            if shown.count <= 7 {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true)
                }
            } else {
                AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let minutes = value.as(Double.self) {
                        Text(verbatim: "\(Int(minutes)) min")
                    }
                }
            }
        }
        .frame(height: 130)
        .padding(.vertical, 4)
    }
}

struct SongRow: View {
    let rank: Int
    let tally: SongTally

    var body: some View {
        HStack(spacing: 10) {
            RankText(rank: rank)
            ArtworkPlaceholder(style: .initial, size: 30, info: sample)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(tally.title)
                    .lineLimit(1)
                if !tally.artist.isEmpty {
                    Text(tally.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(tally.plays == 1 ? "1 play" : "\(tally.plays) plays")
                Text(listeningTime(tally.seconds))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
    }

    /// Gives the letter tile the same letter and color as in the island.
    private var sample: NowPlayingInfo {
        NowPlayingInfo(
            source: .mediaRemote,
            appBundleID: nil,
            title: tally.title,
            artist: tally.artist,
            album: "",
            duration: 0,
            elapsed: 0,
            timestamp: Date(),
            rate: 0,
            isPlaying: false
        )
    }
}

struct ArtistRow: View {
    let rank: Int
    let artist: ListeningHistory.Artist
    /// The first artist's seconds, for the bar's length.
    let most: Double

    var body: some View {
        HStack(spacing: 10) {
            RankText(rank: rank)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(artist.name)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(listeningTime(artist.seconds))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                GeometryReader { geometry in
                    Capsule()
                        .fill(Color.accentColor.gradient)
                        .frame(width: max(4, geometry.size.width * CGFloat(most > 0 ? artist.seconds / most : 0)))
                }
                .frame(height: 4)
            }
        }
        .padding(.vertical, 2)
    }
}

struct RankText: View {
    let rank: Int

    var body: some View {
        Text(verbatim: "\(rank)")
            .font(.system(size: 12, weight: .semibold).monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(width: 18, alignment: .trailing)
    }
}
