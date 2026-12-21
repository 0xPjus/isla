import AppKit
import SwiftUI

/// Reads Spotify and Apple Music directly. This is the fallback for when the MediaRemote
/// helper can't be used, and the source in "Spotify and Music only" mode.
///
/// Both apps broadcast a notification on every track or play/pause change, which needs no
/// permission. When active, it also uses AppleScript for artwork, the exact position and
/// the playback buttons. macOS asks once: "Isla wants to control Spotify".
final class ScriptingSource: NSObject {
    static let spotifyID = "com.spotify.client"
    static let musicID = "com.apple.Music"

    /// Called on the main thread with the best track among the two players.
    var onUpdate: ((NowPlayingInfo?, NSImage?, Color?) -> Void)?
    /// Called when a player reports play or pause (bundle ID, is playing).
    var onPlayerEvent: ((String, Bool) -> Void)?
    /// Called when macOS blocks AppleScript for a player (bundle ID).
    var onPermissionProblem: ((String) -> Void)?

    private(set) var isActive = false

    private struct PlayerState {
        var info: NowPlayingInfo?
        var artwork: NSImage?
        var accent: Color?
        var artworkTrackKey: String?
        var lastEvent = Date.distantPast
    }

    private var players: [String: PlayerState] = [:]
    private var pollTimer: Timer?
    private var terminationObserver: NSObjectProtocol?

    // Only touched on `queue`.
    private let queue = DispatchQueue(label: "io.github.0xpjus.Isla.scripting")
    private var compiledScripts: [String: NSAppleScript] = [:]

    func startListening() {
        let center = DistributedNotificationCenter.default()
        // `.deliverImmediately` matters: Isla is never the active app, and distributed
        // notifications are otherwise held back until the app becomes active.
        center.addObserver(
            self,
            selector: #selector(spotifyChanged(_:)),
            name: NSNotification.Name("com.spotify.client.PlaybackStateChanged"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        center.addObserver(
            self,
            selector: #selector(musicChanged(_:)),
            name: NSNotification.Name("com.apple.Music.playerInfo"),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let self = self, let bundleID = app?.bundleIdentifier, self.players[bundleID] != nil else { return }
            self.players[bundleID] = nil
            self.emit()
        }
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        pollTimer?.invalidate()
        pollTimer = nil
        guard active else { return }
        refresh(ScriptingSource.spotifyID)
        refresh(ScriptingSource.musicID)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.poll()
        }
    }

    private func poll() {
        for bundleID in [ScriptingSource.spotifyID, ScriptingSource.musicID] where ScriptingSource.isRunning(bundleID) {
            refresh(bundleID)
        }
    }

    static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    // MARK: - Notifications from the players

    @objc private func spotifyChanged(_ note: Notification) {
        handle(note, bundleID: ScriptingSource.spotifyID, source: .spotify, durationKey: "Duration", positionKey: "Playback Position")
    }

    @objc private func musicChanged(_ note: Notification) {
        handle(note, bundleID: ScriptingSource.musicID, source: .music, durationKey: "Total Time", positionKey: nil)
    }

    private func handle(_ note: Notification, bundleID: String, source: NowPlayingSource, durationKey: String, positionKey: String?) {
        let values = note.userInfo ?? [:]
        let stateName = (values["Player State"] as? String) ?? ""
        let playing = stateName == "Playing"
        let title = (values["Name"] as? String) ?? ""
        var player = players[bundleID] ?? PlayerState()
        player.lastEvent = Date()

        if stateName == "Stopped" || title.isEmpty {
            player.info = nil
        } else {
            let artist = (values["Artist"] as? String) ?? ""
            let album = (values["Album"] as? String) ?? ""
            let durationMs = (values[durationKey] as? NSNumber)?.doubleValue ?? 0
            let now = Date()
            var elapsed = 0.0
            if let key = positionKey, let position = (values[key] as? NSNumber)?.doubleValue {
                elapsed = position
            } else if let previous = player.info, previous.title == title, previous.artist == artist {
                elapsed = previous.position(at: now)
            }
            let info = NowPlayingInfo(
                source: source,
                appBundleID: bundleID,
                title: title,
                artist: artist,
                album: album,
                duration: durationMs / 1000,
                elapsed: elapsed,
                timestamp: now,
                rate: playing ? 1 : 0,
                isPlaying: playing
            )
            if player.artworkTrackKey != info.trackKey {
                player.artwork = nil
                player.accent = nil
            }
            player.info = info
        }
        players[bundleID] = player
        onPlayerEvent?(bundleID, playing)
        emit()
        if isActive {
            refresh(bundleID)
        }
    }

    private func emit() {
        var best: PlayerState?
        for player in players.values where player.info != nil {
            guard let current = best, let currentInfo = current.info, let candidateInfo = player.info else {
                best = player
                continue
            }
            if candidateInfo.isPlaying != currentInfo.isPlaying {
                if candidateInfo.isPlaying { best = player }
            } else if player.lastEvent > current.lastEvent {
                best = player
            }
        }
        onUpdate?(best?.info, best?.artwork, best?.accent)
    }

    // MARK: - AppleScript

    private struct ScriptResult {
        var state = ""
        var title = ""
        var artist = ""
        var album = ""
        var duration = 0.0
        var position = 0.0
        var artworkURL: String?
    }

    func refresh(_ bundleID: String) {
        guard isActive, ScriptingSource.isRunning(bundleID) else { return }
        let source = bundleID == ScriptingSource.spotifyID ? ScriptingSource.spotifyInfoScript : ScriptingSource.musicInfoScript
        queue.async { [weak self] in
            guard let self = self else { return }
            let (descriptor, errorNumber) = self.run(source)
            let result = ScriptingSource.parse(descriptor)
            DispatchQueue.main.async {
                self.apply(result, errorNumber: errorNumber, bundleID: bundleID)
            }
        }
    }

    private func apply(_ result: ScriptResult?, errorNumber: Int?, bundleID: String) {
        if let errorNumber = errorNumber {
            // -1743: the user hasn't allowed Isla to control this app.
            if errorNumber == -1743 {
                onPermissionProblem?(bundleID)
            }
            return
        }
        guard let result = result else { return }
        var player = players[bundleID] ?? PlayerState()
        if result.state == "stopped" || result.title.isEmpty {
            player.info = nil
        } else {
            let isSpotify = bundleID == ScriptingSource.spotifyID
            let playing = result.state == "playing"
            let info = NowPlayingInfo(
                source: isSpotify ? .spotify : .music,
                appBundleID: bundleID,
                title: result.title,
                artist: result.artist,
                album: result.album,
                // Spotify reports milliseconds, Music reports seconds.
                duration: isSpotify ? result.duration / 1000 : result.duration,
                elapsed: result.position,
                timestamp: Date(),
                rate: playing ? 1 : 0,
                isPlaying: playing
            )
            if player.artworkTrackKey != info.trackKey {
                player.artworkTrackKey = info.trackKey
                player.artwork = nil
                player.accent = nil
                fetchArtwork(bundleID: bundleID, url: result.artworkURL, trackKey: info.trackKey)
            }
            player.info = info
        }
        players[bundleID] = player
        emit()
    }

    private func fetchArtwork(bundleID: String, url: String?, trackKey: String) {
        if bundleID == ScriptingSource.spotifyID {
            guard let text = url, let address = URL(string: text) else { return }
            URLSession.shared.dataTask(with: address) { [weak self] data, _, _ in
                guard let data = data, let cgImage = ArtworkColor.cgImage(from: data) else { return }
                let image = ArtworkColor.image(from: cgImage)
                let accent = ArtworkColor.accent(for: cgImage)
                DispatchQueue.main.async {
                    self?.setArtwork(image, accent: accent, bundleID: bundleID, trackKey: trackKey)
                }
            }.resume()
        } else {
            queue.async { [weak self] in
                guard let self = self else { return }
                let (descriptor, _) = self.run(ScriptingSource.musicArtworkScript)
                guard let data = descriptor?.data, !data.isEmpty, let cgImage = ArtworkColor.cgImage(from: data) else { return }
                let image = ArtworkColor.image(from: cgImage)
                let accent = ArtworkColor.accent(for: cgImage)
                DispatchQueue.main.async {
                    self.setArtwork(image, accent: accent, bundleID: bundleID, trackKey: trackKey)
                }
            }
        }
    }

    private func setArtwork(_ image: NSImage, accent: Color?, bundleID: String, trackKey: String) {
        guard var player = players[bundleID], player.info?.trackKey == trackKey else { return }
        player.artwork = image
        player.accent = accent
        players[bundleID] = player
        emit()
    }

    // MARK: - Commands

    func playPause(_ bundleID: String) {
        command(bundleID, "playpause")
    }

    func next(_ bundleID: String) {
        command(bundleID, "next track")
    }

    func previous(_ bundleID: String) {
        command(bundleID, "previous track")
    }

    func seek(_ bundleID: String, to seconds: Double) {
        command(bundleID, "set player position to " + String(format: "%.2f", max(0, seconds)))
    }

    private func command(_ bundleID: String, _ verb: String) {
        guard ScriptingSource.isRunning(bundleID) else { return }
        let source = "tell application id \"\(bundleID)\" to \(verb)"
        queue.async { [weak self] in
            guard let self = self else { return }
            let (_, errorNumber) = self.run(source)
            DispatchQueue.main.async {
                if errorNumber == -1743 {
                    self.onPermissionProblem?(bundleID)
                }
                self.refresh(bundleID)
            }
        }
    }

    /// Runs AppleScript on the private queue. Returns the result or the error number.
    private func run(_ source: String) -> (NSAppleEventDescriptor?, Int?) {
        let script: NSAppleScript
        if let cached = compiledScripts[source] {
            script = cached
        } else {
            guard let created = NSAppleScript(source: source) else { return (nil, nil) }
            compiledScripts[source] = created
            script = created
        }
        var error: NSDictionary?
        let descriptor = script.executeAndReturnError(&error)
        if let error = error {
            let number = (error[NSAppleScript.errorNumber] as? NSNumber)?.intValue ?? -1
            return (nil, number)
        }
        return (descriptor, nil)
    }

    private static func parse(_ descriptor: NSAppleEventDescriptor?) -> ScriptResult? {
        guard let list = descriptor, list.numberOfItems >= 1 else { return nil }
        var result = ScriptResult()
        result.state = list.atIndex(1)?.stringValue ?? ""
        guard list.numberOfItems >= 6 else { return result }
        result.title = list.atIndex(2)?.stringValue ?? ""
        result.artist = list.atIndex(3)?.stringValue ?? ""
        result.album = list.atIndex(4)?.stringValue ?? ""
        result.duration = list.atIndex(5)?.doubleValue ?? 0
        result.position = list.atIndex(6)?.doubleValue ?? 0
        if list.numberOfItems >= 7, let url = list.atIndex(7)?.stringValue, !url.isEmpty {
            result.artworkURL = url
        }
        return result
    }

    private static let spotifyInfoScript = """
    tell application id "com.spotify.client"
        with timeout of 3 seconds
            set st to "stopped"
            try
                if player state is playing then
                    set st to "playing"
                else if player state is paused then
                    set st to "paused"
                end if
            end try
            if st is "stopped" then return {st}
            set t to current track
            set u to ""
            try
                set u to artwork url of t
            end try
            return {st, name of t, artist of t, album of t, duration of t, player position, u}
        end timeout
    end tell
    """

    private static let musicInfoScript = """
    tell application id "com.apple.Music"
        with timeout of 3 seconds
            set st to "stopped"
            try
                if player state is playing then
                    set st to "playing"
                else if player state is paused then
                    set st to "paused"
                end if
            end try
            if st is "stopped" then return {st}
            try
                set t to current track
                return {st, name of t, artist of t, album of t, duration of t, player position}
            on error
                return {st}
            end try
        end timeout
    end tell
    """

    private static let musicArtworkScript = """
    tell application id "com.apple.Music"
        with timeout of 3 seconds
            try
                return raw data of artwork 1 of current track
            on error
                try
                    return data of artwork 1 of current track
                on error
                    return ""
                end try
            end try
        end timeout
    end tell
    """
}
