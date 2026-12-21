import AppKit
import SwiftUI

/// Finds the real cover of a song that has none, such as a music file without artwork. It
/// asks Deezer's and Apple's free search (no account or key) for the exact song and artist, and
/// only takes a cover when both match, so a wrong picture never shows. Covers are kept on
/// disk; songs nobody knows are asked about again after a week.
///
/// Used from the main thread; the searching and decoding happen in the background.
final class CoverFinder {
    struct Cover {
        let image: NSImage
        let accent: Color?
    }

    struct Match {
        let title: String
        let artist: String
        let source: String
        let url: URL
    }

    enum Outcome {
        case found(Match)
        case notFound
        case failed
    }

    private struct Candidate {
        let title: String
        let artist: String
        let duration: Double
        let source: String
        let url: URL
    }

    var isEnabled = true
    /// A cover arrived.
    var onFound: (() -> Void)?

    private var memory: [String: Cover] = [:]
    private var memoryOrder: [String] = []
    /// When a song was last looked for without success (seconds since 1970).
    private var notFound: [String: Double] = [:]
    private var busy = Set<String>()
    private let queue = DispatchQueue(label: "io.github.0xpjus.Isla.covers", qos: .utility)
    private let folder: URL?
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.httpAdditionalHeaders = [
            "User-Agent": "Isla/1.0 (https://github.com/0xPjus/isla)",
        ]
        session = URLSession(configuration: configuration)
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        folder = caches?.appendingPathComponent("io.github.0xpjus.Isla/covers", isDirectory: true)
        if let folder = folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let data = try? Data(contentsOf: folder.appendingPathComponent("not-found.json")),
               let saved = try? JSONDecoder().decode([String: Double].self, from: data) {
                notFound = saved
            }
        }
    }

    /// The cover found for this song, if it's ready.
    func cover(for info: NowPlayingInfo) -> Cover? {
        guard isEnabled, !memory.isEmpty else { return nil }
        return memory[TempoProvider.key(title: info.title, artist: info.artist)]
    }

    /// Looks for the song's cover. Cheap when it's known, on its way or known to be missing.
    func look(for info: NowPlayingInfo) {
        guard isEnabled, !info.title.isEmpty, !info.artist.isEmpty, !SongNames.isBrowser(info.appBundleID) else { return }
        let key = TempoProvider.key(title: info.title, artist: info.artist)
        guard memory[key] == nil, !busy.contains(key) else { return }
        if let asked = notFound[key], Date().timeIntervalSince1970 - asked < 7 * 24 * 3600 { return }
        busy.insert(key)
        let file = folder?.appendingPathComponent(String(SongPalette.stableHash(key), radix: 16) + ".jpg")
        queue.async { [weak self] in
            if let file = file, let data = try? Data(contentsOf: file), let cover = CoverFinder.decode(data) {
                DispatchQueue.main.async { self?.finish(key, with: cover) }
                return
            }
            self?.search(title: info.title, artist: info.artist, duration: info.duration) { outcome in
                guard let self = self else { return }
                switch outcome {
                case let .found(match):
                    self.session.dataTask(with: match.url) { data, _, _ in
                        let cover = data.flatMap { CoverFinder.decode($0) }
                        if cover != nil, let data = data, let file = file {
                            try? data.write(to: file, options: .atomic)
                        }
                        DispatchQueue.main.async { self.finish(key, with: cover) }
                    }.resume()
                case .notFound:
                    DispatchQueue.main.async {
                        self.notFound[key] = Date().timeIntervalSince1970
                        self.saveNotFound()
                        self.finish(key, with: nil)
                    }
                case .failed:
                    DispatchQueue.main.async { self.finish(key, with: nil) }
                }
            }
        }
    }

    private func finish(_ key: String, with cover: Cover?) {
        busy.remove(key)
        guard let cover = cover else { return }
        memory[key] = cover
        memoryOrder.append(key)
        if memoryOrder.count > 30 {
            memory.removeValue(forKey: memoryOrder.removeFirst())
        }
        onFound?()
    }

    private func saveNotFound() {
        guard let folder = folder, let data = try? JSONEncoder().encode(notFound) else { return }
        try? data.write(to: folder.appendingPathComponent("not-found.json"), options: .atomic)
    }

    private static func decode(_ data: Data) -> Cover? {
        guard let picture = ArtworkColor.cgImage(from: data) else { return nil }
        return Cover(image: ArtworkColor.image(from: picture), accent: ArtworkColor.accent(for: picture))
    }

    // MARK: - Searching

    /// Asks Deezer for the exact song, then more loosely, then Apple.
    func search(title: String, artist: String, duration: Double, completion: @escaping (Outcome) -> Void) {
        let cleanTitle = TempoProvider.clean(title).replacingOccurrences(of: "\"", with: "")
        let mainArtist = TempoProvider.mainArtist(artist).replacingOccurrences(of: "\"", with: "")
        let steps: [(@escaping ([Candidate]?) -> Void) -> Void] = [
            { self.deezer("artist:\"\(mainArtist)\" track:\"\(cleanTitle)\"", completion: $0) },
            { self.deezer("\(mainArtist) \(cleanTitle)", completion: $0) },
            { self.apple("\(mainArtist) \(cleanTitle)", completion: $0) },
        ]
        run(steps, answered: false, title: title, artist: artist, duration: duration, completion: completion)
    }

    private func run(
        _ steps: [(@escaping ([Candidate]?) -> Void) -> Void],
        answered: Bool,
        title: String,
        artist: String,
        duration: Double,
        completion: @escaping (Outcome) -> Void
    ) {
        guard let step = steps.first else {
            // Only "not found" when somebody answered; without internet it's a failure.
            completion(answered ? .notFound : .failed)
            return
        }
        step { [weak self] candidates in
            if let best = CoverFinder.best(candidates ?? [], title: title, artist: artist, duration: duration) {
                completion(.found(Match(title: best.title, artist: best.artist, source: best.source, url: best.url)))
                return
            }
            self?.run(
                Array(steps.dropFirst()),
                answered: answered || candidates != nil,
                title: title,
                artist: artist,
                duration: duration,
                completion: completion
            )
        }
    }

    /// Same title and a shared artist; among those, the closest length. A video's sound can be
    /// a little longer than the song, so 40 seconds of difference are fine.
    private static func best(_ candidates: [Candidate], title: String, artist: String, duration: Double) -> Candidate? {
        let wantedTitle = TempoProvider.simplify(title)
        let wantedArtists = names(in: artist)
        guard !wantedTitle.isEmpty, !wantedArtists.isEmpty else { return nil }
        func difference(_ candidate: Candidate) -> Double {
            duration > 0 && candidate.duration > 0 ? abs(candidate.duration - duration) : 0
        }
        return candidates
            .filter { TempoProvider.simplify($0.title) == wantedTitle }
            .filter { !names(in: $0.artist).isDisjoint(with: wantedArtists) }
            .filter { difference($0) <= 40 }
            .min { difference($0) < difference($1) }
    }

    /// "Casa Marea & Mono Lago" is two names; either one counts as a match.
    private static func names(in artist: String) -> Set<String> {
        var text = artist
        for separator in [", ", " & ", " feat. ", " feat ", " ft. ", " ft ", " x ", " X ", " and ", " + ", "; "] {
            text = text.replacingOccurrences(of: separator, with: "\u{1F}")
        }
        var result = Set(text.components(separatedBy: "\u{1F}").map { TempoProvider.simplify($0) })
        result.insert(TempoProvider.simplify(artist))
        result.remove("")
        return result
    }

    private func deezer(_ query: String, completion: @escaping ([Candidate]?) -> Void) {
        fetch("https://api.deezer.com/search/track", ["q": query, "limit": "15"]) { json in
            guard let items = json?["data"] as? [[String: Any]] else {
                completion(nil)
                return
            }
            completion(items.compactMap { item in
                guard let title = (item["title_short"] as? String) ?? (item["title"] as? String),
                      let artist = (item["artist"] as? [String: Any])?["name"] as? String,
                      let address = (item["album"] as? [String: Any])?["cover_xl"] as? String,
                      // Albums without a cover have an empty name in the address.
                      !address.contains("cover//"), let url = URL(string: address) else { return nil }
                let length = (item["duration"] as? NSNumber)?.doubleValue ?? 0
                return Candidate(title: title, artist: artist, duration: length, source: "Deezer", url: url)
            })
        }
    }

    private func apple(_ query: String, completion: @escaping ([Candidate]?) -> Void) {
        fetch("https://itunes.apple.com/search", ["term": query, "media": "music", "entity": "song", "limit": "15"]) { json in
            guard let items = json?["results"] as? [[String: Any]] else {
                completion(nil)
                return
            }
            completion(items.compactMap { item in
                guard let title = item["trackName"] as? String,
                      let artist = item["artistName"] as? String,
                      let small = item["artworkUrl100"] as? String,
                      let url = URL(string: small.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")) else { return nil }
                let length = ((item["trackTimeMillis"] as? NSNumber)?.doubleValue ?? 0) / 1000
                return Candidate(title: title, artist: artist, duration: length, source: "Apple", url: url)
            })
        }
    }

    private func fetch(_ address: String, _ query: [String: String], completion: @escaping ([String: Any]?) -> Void) {
        var components = URLComponents(string: address)
        components?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components?.url else {
            completion(nil)
            return
        }
        session.dataTask(with: url) { data, response, _ in
            guard let data = data, (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                completion(nil)
                return
            }
            completion(json)
        }.resume()
    }
}
