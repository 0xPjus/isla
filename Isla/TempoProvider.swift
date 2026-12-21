import Foundation
import Combine

/// Finds the tempo (beats per minute) of the song that's playing, so the music bars can
/// move with the beat without listening to the sound.
///
/// It asks Deezer's free public API (no account or key): first a search for the song,
/// then the track details, which include its BPM. Results are cached on disk, so each song
/// is looked up only once. Deezer doesn't know the tempo of every song; then the bars use
/// the simple animation.
final class TempoProvider: ObservableObject {
    enum State: Equatable {
        case off
        case loading
        case found(Double)
        case unknown
        case offline

        var bpm: Double? {
            if case let .found(value) = self {
                return value
            }
            return nil
        }
    }

    @Published private(set) var state: State = .off

    private enum Outcome {
        case found(Double)
        case notFound
        case failed
    }

    private var currentKey: String?
    private var generation = 0
    /// Song key to BPM. 0 means Deezer answered but doesn't know the tempo.
    private var cache: [String: Double] = [:]
    private var saveWork: DispatchWorkItem?
    private let cacheURL: URL?
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Isla/1.0 (https://github.com/0xPjus/isla)",
        ]
        session = URLSession(configuration: configuration)

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        let folder = caches?.appendingPathComponent("io.github.0xpjus.Isla", isDirectory: true)
        if let folder = folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        cacheURL = folder?.appendingPathComponent("tempo.json")
        loadCache()
    }

    /// Call whenever the track or the bar setting may have changed. Cheap when nothing did.
    func update(for info: NowPlayingInfo?, enabled: Bool) {
        guard enabled, let info = info, !info.title.isEmpty else {
            currentKey = nil
            generation += 1
            setState(.off)
            return
        }
        let key = TempoProvider.key(title: info.title, artist: info.artist)
        guard key != currentKey else { return }
        currentKey = key
        generation += 1

        if let cached = cache[key] {
            setState(cached > 0 ? .found(cached) : .unknown)
            return
        }
        setState(.loading)
        let lookupGeneration = generation
        lookUp(title: info.title, artist: info.artist, duration: info.duration) { [weak self] outcome in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch outcome {
                case let .found(bpm):
                    self.cache[key] = bpm
                    self.scheduleSave()
                case .notFound:
                    self.cache[key] = 0
                    self.scheduleSave()
                case .failed:
                    break
                }
                guard lookupGeneration == self.generation else { return }
                switch outcome {
                case let .found(bpm):
                    self.setState(.found(bpm))
                case .notFound:
                    self.setState(.unknown)
                case .failed:
                    // Not cached: the lookup runs again when this song comes back later.
                    self.setState(.offline)
                }
            }
        }
    }

    private func setState(_ new: State) {
        if state != new {
            state = new
        }
    }

    // MARK: - Deezer

    private func lookUp(title: String, artist: String, duration: Double, completion: @escaping (Outcome) -> Void) {
        let cleanTitle = TempoProvider.clean(title)
        let mainArtist = TempoProvider.mainArtist(artist)
        let strict = mainArtist.isEmpty ? cleanTitle : "artist:\"\(mainArtist)\" track:\"\(cleanTitle)\""
        search(strict) { [weak self] items in
            guard let self = self else { return }
            guard let items = items else {
                completion(.failed)
                return
            }
            let ranked = TempoProvider.rank(items, title: cleanTitle, duration: duration)
            if !ranked.isEmpty {
                self.details(ids: Array(ranked.prefix(3)), completion: completion)
                return
            }
            // Nothing with the exact artist: try a looser search.
            let loose = mainArtist.isEmpty ? cleanTitle : "\(mainArtist) \(cleanTitle)"
            guard loose != strict else {
                completion(.notFound)
                return
            }
            self.search(loose) { [weak self] looseItems in
                guard let self = self else { return }
                guard let looseItems = looseItems else {
                    completion(.failed)
                    return
                }
                let looseRanked = TempoProvider.rank(looseItems, title: cleanTitle, duration: duration)
                self.details(ids: Array(looseRanked.prefix(3)), completion: completion)
            }
        }
    }

    private func search(_ query: String, completion: @escaping ([[String: Any]]?) -> Void) {
        var components = URLComponents(string: "https://api.deezer.com/search/track")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "10"),
        ]
        fetchJSON(components?.url) { json in
            guard let json = json, json["error"] == nil else {
                completion(nil)
                return
            }
            completion((json["data"] as? [[String: Any]]) ?? [])
        }
    }

    /// Reads the track details one by one until one has a tempo.
    private func details(ids: [Int], completion: @escaping (Outcome) -> Void) {
        guard let first = ids.first else {
            completion(.notFound)
            return
        }
        fetchJSON(URL(string: "https://api.deezer.com/track/\(first)")) { [weak self] json in
            guard let self = self else { return }
            guard let json = json, json["error"] == nil else {
                completion(.failed)
                return
            }
            if let raw = (json["bpm"] as? NSNumber)?.doubleValue, let bpm = TempoProvider.normalize(raw) {
                completion(.found(bpm))
            } else {
                self.details(ids: Array(ids.dropFirst()), completion: completion)
            }
        }
    }

    private func fetchJSON(_ url: URL?, completion: @escaping ([String: Any]?) -> Void) {
        guard let url = url else {
            completion(nil)
            return
        }
        session.dataTask(with: url) { data, response, _ in
            guard let data = data,
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let object = try? JSONSerialization.jsonObject(with: data, options: []),
                  let json = object as? [String: Any] else {
                completion(nil)
                return
            }
            completion(json)
        }.resume()
    }

    // MARK: - Matching

    /// Best matches first: same title, then the closest length.
    private static func rank(_ items: [[String: Any]], title: String, duration: Double) -> [Int] {
        let wanted = simplify(title)
        var scored: [(id: Int, score: Double)] = []
        for item in items {
            guard let id = (item["id"] as? NSNumber)?.intValue else { continue }
            let itemTitle = (item["title_short"] as? String) ?? (item["title"] as? String) ?? ""
            let itemLength = (item["duration"] as? NSNumber)?.doubleValue ?? 0
            let simplified = simplify(itemTitle)
            var score: Double = 0
            if simplified != wanted {
                if simplified.contains(wanted) || wanted.contains(simplified) {
                    score += 5
                } else {
                    score += 50
                }
            }
            if duration > 0 && itemLength > 0 {
                let difference = abs(itemLength - duration)
                if difference > 8 {
                    continue
                }
                score += difference
            }
            scored.append((id, score))
        }
        return scored.filter { $0.score < 50 }.sorted { $0.score < $1.score }.map { $0.id }
    }

    /// Deezer sometimes reports half or double the felt tempo. Keep it in a lively range.
    private static func normalize(_ raw: Double) -> Double? {
        guard raw.isFinite, raw >= 30, raw <= 300 else { return nil }
        var bpm = raw
        while bpm > 180 {
            bpm /= 2
        }
        while bpm < 70 {
            bpm *= 2
        }
        return bpm
    }

    /// "Song (feat. X) - Remastered 2011" becomes "Song".
    static func clean(_ title: String) -> String {
        var result = title
        let noise = ["feat", "ft.", "with ", "remaster", "live", "version", "edit", "mix", "mono", "stereo", "deluxe", "bonus", "radio", "prod"]
        // Bracketed extras.
        for (open, close) in [("(", ")"), ("[", "]")] {
            while let start = result.range(of: open),
                  let end = result.range(of: close, range: start.upperBound..<result.endIndex) {
                let inside = result[start.upperBound..<end.lowerBound].lowercased()
                guard noise.contains(where: { inside.contains($0) }) else { break }
                result.removeSubrange(start.lowerBound..<end.upperBound)
            }
        }
        // " - Remastered 2011" and similar.
        if let dash = result.range(of: " - ") {
            let tail = result[dash.upperBound...].lowercased()
            if noise.contains(where: { tail.contains($0) }) {
                result = String(result[..<dash.lowerBound])
            }
        }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? title : trimmed
    }

    /// The first artist of "A, B & C feat. D".
    static func mainArtist(_ artist: String) -> String {
        var result = artist
        for separator in [", ", " & ", " feat", " ft.", " x ", " X ", " and "] {
            if let range = result.range(of: separator) {
                result = String(result[..<range.lowerBound])
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func simplify(_ text: String) -> String {
        let folded = clean(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var scalars = String.UnicodeScalarView()
        for scalar in folded.unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            scalars.append(scalar)
        }
        return String(scalars)
    }

    static func key(title: String, artist: String) -> String {
        "\(simplify(title))|\(simplify(mainArtist(artist)))"
    }

    // MARK: - Cache

    private func loadCache() {
        guard let url = cacheURL,
              let data = try? Data(contentsOf: url),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let saved = object as? [String: Double] else { return }
        cache = saved
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveCache()
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    private func saveCache() {
        guard let url = cacheURL else { return }
        if cache.count > 4000 {
            // Keep the file small: forget an arbitrary half.
            for key in Array(cache.keys).prefix(cache.count / 2) {
                cache.removeValue(forKey: key)
            }
        }
        if let data = try? JSONSerialization.data(withJSONObject: cache, options: []) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
