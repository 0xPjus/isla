import Foundation
import Combine

/// One timed line of lyrics.
struct LyricLine: Codable, Equatable {
    let time: Double
    let text: String
}

/// Fetches time-synced lyrics from LRCLIB (https://lrclib.net), a free community lyrics
/// database that needs no account or API key. Results are cached on disk.
final class LyricsManager: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case synced([LyricLine])
        case plain
        case instrumental
        case notFound

        var hasSyncedLines: Bool {
            switch self {
            case .synced:
                return true
            default:
                return false
            }
        }
    }

    @Published private(set) var state: State = .idle
    private(set) var lines: [LyricLine] = []

    private static let userAgent = "Isla/1.0 (https://github.com/0xPjus/isla)"

    private var enabled = true
    private var currentKey: String?
    private var memoryCache: [String: CachedLyrics] = [:]
    private var pendingFetch: DispatchWorkItem?
    private var cancellables = Set<AnyCancellable>()
    private let session: URLSession

    private struct CachedLyrics: Codable {
        var kind: String
        var lines: [LyricLine]
        var savedAt: Date
    }

    private struct LRCRecord: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let instrumental: Bool?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 10
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    /// Lyrics that are already loaded, for the README pictures.
    static func sample(_ lines: [LyricLine]) -> LyricsManager {
        let manager = LyricsManager()
        manager.lines = lines
        manager.state = .synced(lines)
        return manager
    }

    func bind(to nowPlaying: NowPlayingManager) {
        // `$info` hands over the new value, so it is safe to use directly.
        nowPlaying.$info
            .receive(on: DispatchQueue.main)
            .sink { [weak self] info in self?.trackChanged(info) }
            .store(in: &cancellables)
    }

    func setEnabled(_ on: Bool, current: NowPlayingInfo?) {
        guard on != enabled else { return }
        enabled = on
        currentKey = nil
        if on {
            trackChanged(current)
        } else {
            reset()
        }
    }

    // MARK: - Reading lines

    /// Index of the line being sung at `position` (seconds), or nil before the first line.
    func lineIndex(at position: Double) -> Int? {
        guard !lines.isEmpty else { return nil }
        // Show each line a fraction early, it feels more in time.
        let target = position + 0.25
        var low = 0
        var high = lines.count - 1
        var found = -1
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= target {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found >= 0 ? found : nil
    }

    /// Text of a line. Before the first line and on empty lines this shows a note.
    func text(at index: Int?) -> String {
        guard let index = index else { return lines.isEmpty ? "" : "♪" }
        guard index >= 0, index < lines.count else { return "" }
        let text = lines[index].text
        return text.isEmpty ? "♪" : text
    }

    /// When a line starts, and when the next one does (or a few seconds later for the last).
    func timing(at index: Int) -> (start: Double, end: Double)? {
        guard index >= 0, index < lines.count else { return nil }
        let start = lines[index].time
        let end = index + 1 < lines.count ? lines[index + 1].time : start + 5
        return (start, max(start + 0.5, end))
    }

    /// The current line for live lyrics, or nil when there are no synced lyrics.
    func line(at position: Double) -> String? {
        guard !lines.isEmpty else { return nil }
        return text(at: lineIndex(at: position))
    }

    // MARK: - Fetching

    private func reset() {
        pendingFetch?.cancel()
        pendingFetch = nil
        currentKey = nil
        lines = []
        if state != .idle {
            state = .idle
        }
    }

    private func trackChanged(_ info: NowPlayingInfo?) {
        guard enabled else { return }
        guard let info = info, !info.title.isEmpty else {
            if info == nil {
                reset()
            }
            return
        }
        let key = LyricsManager.cacheKey(title: info.title, artist: info.artist)
        guard key != currentKey else { return }
        currentKey = key
        pendingFetch?.cancel()

        if let cached = memoryCache[key] ?? loadFromDisk(key: key) {
            memoryCache[key] = cached
            show(cached)
            return
        }

        lines = []
        state = .loading
        // Wait a moment: players often send the title before the artist and duration.
        let work = DispatchWorkItem { [weak self] in
            self?.fetch(info, key: key)
        }
        pendingFetch = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func fetch(_ info: NowPlayingInfo, key: String) {
        guard !info.artist.isEmpty else {
            search(info, key: key)
            return
        }
        var items = [
            URLQueryItem(name: "track_name", value: info.title),
            URLQueryItem(name: "artist_name", value: info.artist),
        ]
        if !info.album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: info.album))
        }
        if info.duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(Int(info.duration.rounded()))))
        }
        request(path: "/api/get", items: items) { [weak self] data, status in
            guard let self = self, self.currentKey == key else { return }
            if status == 200, let data = data,
               let record = try? JSONDecoder().decode(LRCRecord.self, from: data),
               let result = LyricsManager.result(from: record) {
                self.finish(result, key: key)
            } else {
                self.search(info, key: key)
            }
        }
    }

    private func search(_ info: NowPlayingInfo, key: String) {
        var items = [URLQueryItem(name: "track_name", value: LyricsManager.cleanTitle(info.title))]
        let artist = LyricsManager.primaryArtist(info.artist)
        if !artist.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artist))
        }
        request(path: "/api/search", items: items) { [weak self] data, status in
            guard let self = self, self.currentKey == key else { return }
            guard status == 200, let data = data,
                  let records = try? JSONDecoder().decode([LRCRecord].self, from: data),
                  let best = LyricsManager.pickBest(records, duration: info.duration),
                  let result = LyricsManager.result(from: best) else {
                self.finish(CachedLyrics(kind: "notFound", lines: [], savedAt: Date()), key: key)
                return
            }
            self.finish(result, key: key)
        }
    }

    private func request(path: String, items: [URLQueryItem], completion: @escaping (Data?, Int) -> Void) {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = items
        // "+" is legal in a query but servers read it as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else {
            completion(nil, 0)
            return
        }
        var request = URLRequest(url: url)
        request.setValue(LyricsManager.userAgent, forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async {
                completion(data, status)
            }
        }.resume()
    }

    private func finish(_ result: CachedLyrics, key: String) {
        memoryCache[key] = result
        saveToDisk(result, key: key)
        guard currentKey == key else { return }
        show(result)
    }

    private func show(_ cached: CachedLyrics) {
        switch cached.kind {
        case "synced":
            lines = cached.lines
            state = .synced(cached.lines)
        case "plain":
            lines = []
            state = .plain
        case "instrumental":
            lines = []
            state = .instrumental
        default:
            lines = []
            state = .notFound
        }
    }

    // MARK: - Matching

    private static func result(from record: LRCRecord) -> CachedLyrics? {
        if record.instrumental == true {
            return CachedLyrics(kind: "instrumental", lines: [], savedAt: Date())
        }
        if let synced = record.syncedLyrics, !synced.isEmpty {
            let parsed = parseLRC(synced)
            if !parsed.isEmpty {
                return CachedLyrics(kind: "synced", lines: parsed, savedAt: Date())
            }
        }
        if let plain = record.plainLyrics, !plain.isEmpty {
            return CachedLyrics(kind: "plain", lines: [], savedAt: Date())
        }
        return nil
    }

    private static func pickBest(_ records: [LRCRecord], duration: Double) -> LRCRecord? {
        func distance(_ record: LRCRecord) -> Double {
            guard duration > 0, let other = record.duration else { return 0 }
            return abs(other - duration)
        }
        let synced = records.filter { ($0.syncedLyrics ?? "").isEmpty == false }
        if let close = synced.filter({ distance($0) <= 4 }).min(by: { distance($0) < distance($1) }) {
            return close
        }
        if duration <= 0, let first = synced.first {
            return first
        }
        return records.first { ($0.plainLyrics ?? "").isEmpty == false && distance($0) <= 4 }
    }

    /// Removes "(Remastered 2011)", "- Live", "(feat. ...)" and similar from titles.
    static func cleanTitle(_ title: String) -> String {
        var result = title
        let patterns = [
            "\\s*[\\(\\[][^\\)\\]]*(remaster|live|version|edit|mix|mono|stereo|deluxe|feat\\.?|ft\\.?|with )[^\\)\\]]*[\\)\\]]",
            "\\s+-\\s+.*(remaster|live|version|edit|mix|mono|stereo).*$",
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
            }
        }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? title : trimmed
    }

    static func primaryArtist(_ artist: String) -> String {
        let separators = [", ", " & ", " feat. ", " feat ", " ft. ", " x ", " X "]
        var result = artist
        for separator in separators {
            if let range = result.range(of: separator) {
                result = String(result[..<range.lowerBound])
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Parses LRC text: "[mm:ss.xx] line", several tags per line allowed.
    static func parseLRC(_ text: String) -> [LyricLine] {
        guard let tagRegex = try? NSRegularExpression(pattern: "\\[(\\d{1,3}):(\\d{1,2})(?:[\\.:](\\d{1,3}))?\\]") else {
            return []
        }
        // Word timing tags like <00:12.34> (enhanced LRC) are removed from the text.
        let wordTagRegex = try? NSRegularExpression(pattern: "<\\d{1,3}:\\d{1,2}(?:[\\.:]\\d{1,3})?>")
        var result: [LyricLine] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let nsLine = line as NSString
            let matches = tagRegex.matches(in: line, options: [], range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            var times: [Double] = []
            var end = 0
            for match in matches {
                // Only tags at the start of the line are timestamps.
                guard match.range.location == end else { break }
                let minutes = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                let seconds = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
                var fraction = 0.0
                let fractionRange = match.range(at: 3)
                if fractionRange.location != NSNotFound {
                    let digits = nsLine.substring(with: fractionRange)
                    fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
                }
                times.append(minutes * 60 + seconds + fraction)
                end = match.range.location + match.range.length
            }

            var lyric = nsLine.substring(from: end)
            if let wordTagRegex = wordTagRegex {
                let range = NSRange(location: 0, length: (lyric as NSString).length)
                lyric = wordTagRegex.stringByReplacingMatches(in: lyric, options: [], range: range, withTemplate: "")
            }
            lyric = lyric.trimmingCharacters(in: .whitespaces)
            for time in times {
                result.append(LyricLine(time: time, text: lyric))
            }
        }
        return result.sorted { $0.time < $1.time }
    }

    // MARK: - Disk cache

    static func cacheKey(title: String, artist: String) -> String {
        "\(title.lowercased())\u{1F}\(artist.lowercased())"
    }

    private static var cacheDirectory: URL? {
        guard let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("io.github.0xpjus.Isla/Lyrics", isDirectory: true)
    }

    /// Stable file name for a key (Swift's own hash changes on every launch).
    private static func fileName(for key: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in key.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(format: "%016llx.json", hash)
    }

    private func loadFromDisk(key: String) -> CachedLyrics? {
        guard let directory = LyricsManager.cacheDirectory else { return nil }
        let url = directory.appendingPathComponent(LyricsManager.fileName(for: key))
        guard let data = try? Data(contentsOf: url),
              let cached = try? JSONDecoder().decode(CachedLyrics.self, from: data) else { return nil }
        // Try again for songs that weren't found after 3 days, keep found lyrics for 60.
        let maxAge: TimeInterval = cached.kind == "notFound" ? 3 * 86_400 : 60 * 86_400
        guard Date().timeIntervalSince(cached.savedAt) < maxAge else { return nil }
        return cached
    }

    private func saveToDisk(_ cached: CachedLyrics, key: String) {
        guard let directory = LyricsManager.cacheDirectory else { return }
        let url = directory.appendingPathComponent(LyricsManager.fileName(for: key))
        DispatchQueue.global(qos: .utility).async {
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(cached)
                try data.write(to: url, options: .atomic)
            } catch {
                NSLog("Isla: couldn't cache lyrics: %@", error.localizedDescription)
            }
        }
    }
}
