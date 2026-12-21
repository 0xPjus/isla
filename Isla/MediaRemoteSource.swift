import AppKit
import SwiftUI

/// Reads what's playing in any app (Spotify, Music, Safari, Chrome, YouTube, podcasts...)
/// through Apple's private MediaRemote framework.
///
/// Since macOS 15.4 only Apple-signed processes may use MediaRemote, so this runs the
/// bundled helper inside `/usr/bin/perl`, the same approach used by the open source
/// mediaremote-adapter project (vendored in the MediaRemoteAdapter folder, BSD license).
/// The helper streams one JSON object per line on stdout.
final class MediaRemoteSource {
    enum Status: Equatable {
        case idle
        case running
        case unavailable(String)
    }

    private(set) var status: Status = .idle {
        didSet {
            if status != oldValue {
                onStatusChange?(status)
            }
        }
    }

    /// Called on the main thread with the current track (nil when nothing plays),
    /// the artwork and an accent color picked from it.
    var onUpdate: ((NowPlayingInfo?, NSImage?, Color?) -> Void)?
    var onStatusChange: ((Status) -> Void)?

    var isRunning: Bool {
        status == .running
    }

    private var process: Process?
    private var startedAt = Date.distantPast
    private var quickFailures = 0

    // Only touched on `queue`.
    private let queue = DispatchQueue(label: "io.github.0xpjus.Isla.mediaremote")
    private var buffer = Data()
    private var state: [String: Any] = [:]
    private var artworkSignature: String?
    private var artworkTrackKey: String?
    private var artworkImage: NSImage?
    private var artworkAccent: Color?

    static var scriptURL: URL? {
        Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl")
    }

    static var frameworkURL: URL? {
        guard let url = Bundle.main.privateFrameworksURL?.appendingPathComponent("MediaRemoteAdapter.framework") else {
            return nil
        }
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func start() {
        guard process == nil else { return }
        guard let script = MediaRemoteSource.scriptURL, let framework = MediaRemoteSource.frameworkURL else {
            status = .unavailable("The MediaRemote helper isn't inside the app. Check the build log for a warning about it.")
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, framework.path, "stream", "--micros", "--debounce=40"]
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors

        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.queue.async { self?.consume(data) }
        }
        errors.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if let text = String(data: data, encoding: .utf8) {
                NSLog("Isla MediaRemote helper: %@", text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        process.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async {
                self?.handleExit(of: finished)
            }
        }

        do {
            try process.run()
            self.process = process
            startedAt = Date()
            status = .running
        } catch {
            status = .unavailable("Couldn't start the MediaRemote helper: \(error.localizedDescription)")
        }
    }

    func stop() {
        let running = process
        process = nil
        running?.terminate()
        if status == .running {
            status = .idle
        }
        queue.async { [weak self] in
            self?.state = [:]
            self?.buffer = Data()
        }
    }

    private func handleExit(of finished: Process) {
        // Ignore processes we stopped or replaced on purpose.
        guard finished === process else { return }
        process = nil
        let lifetime = Date().timeIntervalSince(startedAt)
        quickFailures = lifetime < 8 ? quickFailures + 1 : 0
        if quickFailures >= 3 {
            status = .unavailable("The MediaRemote helper keeps stopping (exit code \(finished.terminationStatus)).")
            onUpdate?(nil, nil, nil)
            return
        }
        let delay = lifetime < 8 ? Double(quickFailures) * 2 : 1
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.start()
        }
    }

    // MARK: - Commands

    /// MediaRemote command IDs: 2 toggles play/pause, 4 is next track, 5 is previous track.
    func send(command: Int) {
        runOnce(["send", "--force", String(command)])
    }

    func seek(to seconds: Double) {
        let micros = Int64(max(0, seconds) * 1_000_000)
        runOnce(["seek", String(micros)])
    }

    /// Emits the latest known state again (used to undo an optimistic UI update
    /// when a command didn't change anything).
    func reemitLatest() {
        queue.async { [weak self] in
            self?.emit()
        }
    }

    private func runOnce(_ arguments: [String]) {
        guard let script = MediaRemoteSource.scriptURL, let framework = MediaRemoteSource.frameworkURL else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
            process.arguments = [script.path, framework.path] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                NSLog("Isla: couldn't send a media command: %@", error.localizedDescription)
            }
        }
    }

    // MARK: - Parsing (on `queue`)

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            if !line.isEmpty {
                handle(line: line)
            }
        }
        if buffer.count > 30_000_000 {
            buffer.removeAll()
        }
    }

    private func handle(line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line, options: []),
              let message = object as? [String: Any],
              let payload = message["payload"] as? [String: Any] else { return }
        let isDiff = (message["diff"] as? NSNumber)?.boolValue ?? false
        if isDiff {
            for (key, value) in payload {
                if value is NSNull {
                    state.removeValue(forKey: key)
                } else {
                    state[key] = value
                }
            }
        } else {
            state = payload
        }
        emit()
    }

    private func emit() {
        let info = makeInfo(from: state)
        updateArtwork(for: info)
        let image = artworkImage
        let accent = artworkAccent
        DispatchQueue.main.async { [weak self] in
            self?.onUpdate?(info, image, accent)
        }
    }

    private func makeInfo(from values: [String: Any]) -> NowPlayingInfo? {
        guard let rawTitle = values["title"] as? String else { return nil }
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }

        let playing = (values["playing"] as? NSNumber)?.boolValue ?? false
        let bundle = values["bundleIdentifier"] as? String
        let parent = values["parentApplicationBundleIdentifier"] as? String
        let duration = (number(values["durationMicros"]) ?? 0) / 1_000_000
        let elapsed = (number(values["elapsedTimeMicros"]) ?? 0) / 1_000_000
        var timestamp = Date()
        if let micros = number(values["timestampEpochMicros"]) {
            timestamp = Date(timeIntervalSince1970: micros / 1_000_000)
        }
        var rate = number(values["playbackRate"]) ?? (playing ? 1 : 0)
        if playing && rate <= 0 {
            rate = 1
        }

        return NowPlayingInfo(
            source: .mediaRemote,
            appBundleID: parent ?? bundle,
            title: title,
            artist: (values["artist"] as? String) ?? "",
            album: (values["album"] as? String) ?? "",
            duration: max(0, duration),
            elapsed: max(0, elapsed),
            timestamp: timestamp,
            rate: rate,
            isPlaying: playing
        )
    }

    private func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    private func updateArtwork(for info: NowPlayingInfo?) {
        guard let base64 = state["artworkData"] as? String, !base64.isEmpty else {
            // Artwork often loads a moment after the title. Keep the old picture only while
            // the same track continues, otherwise clear it right away.
            if let info = info, info.trackKey == artworkTrackKey {
                return
            }
            artworkImage = nil
            artworkAccent = nil
            artworkSignature = nil
            artworkTrackKey = info?.trackKey
            return
        }
        let signature = "\(base64.count):\(base64.prefix(48)):\(base64.suffix(48))"
        guard signature != artworkSignature else { return }
        artworkSignature = signature
        artworkTrackKey = info?.trackKey
        guard let data = Data(base64Encoded: base64), let cgImage = ArtworkColor.cgImage(from: data) else {
            artworkImage = nil
            artworkAccent = nil
            return
        }
        artworkImage = ArtworkColor.image(from: cgImage)
        artworkAccent = ArtworkColor.accent(for: cgImage)
    }
}
