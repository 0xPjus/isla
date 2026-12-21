import Foundation
import Combine

/// What was heard of one song.
struct SongTally: Codable, Equatable {
    var title: String
    var artist: String
    var seconds: Double
    var plays: Int
}

enum HistoryRange: String, CaseIterable, Identifiable {
    case today
    case week
    case month
    case all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .today: return "Today"
        case .week: return "7 Days"
        case .month: return "30 Days"
        case .all: return "All Time"
        }
    }

    /// How many days it covers, today included. nil for everything.
    var days: Int? {
        switch self {
        case .today: return 1
        case .week: return 7
        case .month: return 30
        case .all: return nil
        }
    }
}

/// "1 h 12 min", "8 min" or "under a minute".
func listeningTime(_ seconds: Double) -> String {
    let minutes = Int(seconds / 60)
    if minutes < 1 { return "under a minute" }
    if minutes < 60 { return "\(minutes) min" }
    return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
}

/// Counts the music you listen to, from any player, your own files included. Everything is one
/// file on this Mac and never leaves it.
///
/// A play counts after 30 seconds. Browsers, video players and anything longer than 20 minutes
/// (podcasts, films) don't count.
final class ListeningHistory: ObservableObject {
    struct Song: Identifiable {
        let id: String
        let tally: SongTally
    }

    struct Artist: Identifiable {
        let id: String
        let name: String
        let seconds: Double
        let plays: Int
    }

    struct Day: Identifiable {
        let id: Date
        let minutes: Double
    }

    struct Summary {
        var seconds: Double = 0
        var plays = 0
        var songCount = 0
        var songs: [Song] = []
        var artists: [Artist] = []
        var days: [Day] = []
    }

    var isEnabled = true

    /// Day ("2026-12-21") to song to what was heard.
    private(set) var days: [String: [String: SongTally]] = [:]

    private var current: NowPlayingInfo?
    private var since = Date()
    /// Seconds heard of the current play, and whether it already counted.
    private var heard: Double = 0
    private var counted = false
    private var ticker: Timer?
    private var saveWork: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    private let fileURL: URL?

    private static let ignoredApps: Set<String> = [
        "com.apple.TV", "com.apple.QuickTimePlayerX", "org.videolan.vlc",
        "com.colliderli.iina", "com.apple.podcasts",
    ]

    /// `file` replaces the usual place, for the README pictures.
    init(file: URL? = nil) {
        if let file = file {
            fileURL = file
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            let folder = support?.appendingPathComponent("Isla", isDirectory: true)
            if let folder = folder {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            fileURL = folder?.appendingPathComponent("listening.json")
        }
        if let url = fileURL, let data = try? Data(contentsOf: url) {
            if let saved = try? JSONDecoder().decode([String: [String: SongTally]].self, from: data) {
                days = saved
            } else {
                // Unreadable: put it aside instead of writing over it.
                try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("damaged"))
            }
        }
    }

    func bind(to nowPlaying: NowPlayingManager) {
        nowPlaying.$info
            .receive(on: DispatchQueue.main)
            .sink { [weak self] info in self?.update(info) }
            .store(in: &cancellables)
    }

    // MARK: - Counting

    func update(_ info: NowPlayingInfo?, at now: Date = Date()) {
        settle(at: now)
        let oldKey = current.map { ListeningHistory.key(for: $0) }
        let newKey = info.map { ListeningHistory.key(for: $0) }
        if oldKey != newKey {
            heard = 0
            counted = false
        } else if counted, let old = current, let new = info,
                  old.position(at: now) > 30, new.position(at: now) < 5 {
            // The same song from the top: another play.
            heard = 0
            counted = false
        }
        current = info
        since = now
        if info?.isPlaying == true {
            startTicking()
        } else {
            ticker?.invalidate()
            ticker = nil
        }
    }

    private func startTicking() {
        guard ticker == nil else { return }
        let timer = Timer(timeInterval: 10, repeats: true) { [weak self] _ in
            self?.settle(at: Date())
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// Adds the time since the last check. At most 20 seconds at once, so a Mac that slept
    /// with a song on doesn't count the whole night.
    private func settle(at now: Date) {
        let elapsed = min(now.timeIntervalSince(since), 20)
        since = now
        guard isEnabled, elapsed > 0, let song = current, song.isPlaying, ListeningHistory.counts(song) else { return }
        heard += elapsed
        let needed = song.duration > 0 ? min(30, song.duration / 2) : 30
        let newPlay = !counted && heard >= needed
        if newPlay { counted = true }

        objectWillChange.send()
        let day = ListeningHistory.dayFormatter.string(from: now)
        let key = ListeningHistory.key(for: song)
        var tally = days[day]?[key] ?? SongTally(title: song.title, artist: song.artist, seconds: 0, plays: 0)
        tally.seconds += elapsed
        tally.plays += newPlay ? 1 : 0
        days[day, default: [:]][key] = tally
        scheduleSave()
    }

    static func counts(_ info: NowPlayingInfo) -> Bool {
        guard !info.title.isEmpty, info.duration <= 20 * 60, !SongNames.isBrowser(info.appBundleID) else { return false }
        return !(info.appBundleID.map { ignoredApps.contains($0) } ?? false)
    }

    private static func key(for info: NowPlayingInfo) -> String {
        TempoProvider.key(title: info.title, artist: info.artist)
    }

    func clear() {
        objectWillChange.send()
        days = [:]
        heard = 0
        counted = false
        save()
    }

    // MARK: - Reading

    var todaySeconds: Double {
        (days[ListeningHistory.dayFormatter.string(from: Date())] ?? [:]).values.reduce(0) { $0 + $1.seconds }
    }

    func summary(_ range: HistoryRange, today: Date = Date()) -> Summary {
        let calendar = Calendar.current
        let lastDay = calendar.startOfDay(for: today)
        var firstDay = lastDay
        if let count = range.days {
            firstDay = calendar.date(byAdding: .day, value: 1 - count, to: lastDay) ?? lastDay
        } else if let oldest = days.keys.min(), let date = ListeningHistory.dayFormatter.date(from: oldest) {
            firstDay = min(calendar.startOfDay(for: date), lastDay)
        }

        var result = Summary()
        var songs: [String: SongTally] = [:]
        var day = firstDay
        while day <= lastDay {
            var minutes: Double = 0
            for (key, tally) in days[ListeningHistory.dayFormatter.string(from: day)] ?? [:] {
                minutes += tally.seconds / 60
                var sum = songs[key] ?? SongTally(title: tally.title, artist: tally.artist, seconds: 0, plays: 0)
                sum.seconds += tally.seconds
                sum.plays += tally.plays
                songs[key] = sum
            }
            result.days.append(Day(id: day, minutes: minutes))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        var artists: [String: (name: String, seconds: Double, plays: Int)] = [:]
        for tally in songs.values {
            result.seconds += tally.seconds
            result.plays += tally.plays
            let name = TempoProvider.mainArtist(tally.artist)
            guard !name.isEmpty else { continue }
            var sum = artists[name.lowercased()] ?? (name, 0, 0)
            sum.seconds += tally.seconds
            sum.plays += tally.plays
            artists[name.lowercased()] = sum
        }
        // Skipped songs stay out of the lists, but their time counts.
        let played = songs.filter { $0.value.plays > 0 }
        result.songCount = played.count
        result.songs = played
            .map { Song(id: $0.key, tally: $0.value) }
            .sorted { ($0.tally.plays, $0.tally.seconds, $1.id) > ($1.tally.plays, $1.tally.seconds, $0.id) }
        result.artists = artists
            .filter { $0.value.plays > 0 }
            .map { Artist(id: $0.key, name: $0.value.name, seconds: $0.value.seconds, plays: $0.value.plays) }
            .sorted { ($0.seconds, $1.id) > ($1.seconds, $0.id) }
        return result
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // MARK: - Saving

    private func scheduleSave() {
        guard saveWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            self?.save()
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    func save() {
        saveWork?.cancel()
        saveWork = nil
        guard let url = fileURL, let data = try? JSONEncoder().encode(days) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
