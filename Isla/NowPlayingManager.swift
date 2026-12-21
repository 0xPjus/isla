import AppKit
import SwiftUI
import Combine

/// Combines the two sources (MediaRemote for any app, Spotify and Music directly) into the
/// one track the island shows, and routes the playback buttons to the right place.
final class NowPlayingManager: ObservableObject {
    @Published private(set) var info: NowPlayingInfo?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: Color = NowPlayingManager.defaultAccent
    @Published private(set) var appIcon: NSImage?
    /// When the current track was paused (nil while playing or when nothing plays).
    @Published private(set) var pausedSince: Date?
    /// Plain-language description of where music info comes from, for Settings.
    @Published private(set) var statusText = "Starting…"
    /// Set when macOS blocks Isla from controlling Spotify or Music.
    @Published private(set) var permissionHint: String?

    static let defaultAccent = Color(red: 1.0, green: 0.45, blue: 0.38)

    /// The color of a song without artwork: picked from its name, like its placeholder, so the
    /// bars and the progress bar match it.
    static func placeholderAccent(for info: NowPlayingInfo?) -> Color {
        guard let info = info else { return defaultAccent }
        return SongPalette(info: info).light
    }

    /// Finds covers for songs that have none.
    let covers = CoverFinder()
    /// Splits "Artist - Song" titles of music files.
    var tidiesNames = true {
        didSet { if tidiesNames != oldValue { recompute() } }
    }
    var findsCovers = true {
        didSet {
            guard findsCovers != oldValue else { return }
            covers.isEnabled = findsCovers
            coverSearchKey = nil
            recompute()
        }
    }
    /// The song whose cover was last looked for.
    private var coverSearchKey: String?

    private struct Snapshot {
        var info: NowPlayingInfo?
        var artwork: NSImage?
        var accent: Color?
    }

    private let mediaRemote = MediaRemoteSource()
    private let scripting = ScriptingSource()
    private var mode: MusicSourceMode = .automatic
    private var fallbackActive = false
    private var started = false
    private var remoteSnapshot = Snapshot()
    private var scriptSnapshot = Snapshot()
    private var iconCache: [String: NSImage] = [:]
    private var silenceCheck: DispatchWorkItem?
    private var resyncWork: DispatchWorkItem?
    /// Clears the old artwork if the new song's picture never arrives.
    private var artworkGraceWork: DispatchWorkItem?
    /// Clears the track if the player really stopped reporting one.
    private var emptyGraceWork: DispatchWorkItem?
    private var allowEmpty = false

    /// A song that's already playing, for the README pictures.
    static func sample(info: NowPlayingInfo, artwork: NSImage?, accent: Color) -> NowPlayingManager {
        let manager = NowPlayingManager()
        manager.info = info
        manager.artwork = artwork
        manager.accent = accent
        manager.statusText = "Reading every app that plays media."
        return manager
    }

    func start(mode: MusicSourceMode) {
        guard !started else { return }
        started = true

        mediaRemote.onUpdate = { [weak self] info, image, accent in
            self?.remoteSnapshot = Snapshot(info: info, artwork: image, accent: accent)
            self?.recompute()
        }
        mediaRemote.onStatusChange = { [weak self] status in
            self?.mediaRemoteStatusChanged(status)
        }
        scripting.onUpdate = { [weak self] info, image, accent in
            self?.scriptSnapshot = Snapshot(info: info, artwork: image, accent: accent)
            self?.recompute()
        }
        scripting.onPlayerEvent = { [weak self] bundleID, playing in
            self?.playerEvent(bundleID: bundleID, playing: playing)
        }
        scripting.onPermissionProblem = { [weak self] bundleID in
            let name = bundleID == ScriptingSource.spotifyID ? "Spotify" : "Music"
            self?.permissionHint = "macOS is blocking Isla from controlling \(name). Allow it in System Settings, Privacy & Security, Automation."
        }
        covers.onFound = { [weak self] in
            self?.recompute()
        }
        scripting.startListening()
        apply(mode: mode)
    }

    func apply(mode newMode: MusicSourceMode) {
        mode = newMode
        switch newMode {
        case .automatic:
            fallbackActive = false
            scripting.setActive(false)
            mediaRemote.start()
        case .scriptingOnly:
            mediaRemote.stop()
            remoteSnapshot = Snapshot()
            scripting.setActive(true)
        }
        updateStatusText()
        recompute()
    }

    func stop() {
        mediaRemote.stop()
        scripting.setActive(false)
    }

    // MARK: - Choosing what to show

    /// The snapshot to show, with its names tidied and a found cover filled in.
    private func chosenSnapshot() -> Snapshot? {
        guard var snapshot = reportedSnapshot() else { return nil }
        if tidiesNames, let info = snapshot.info {
            snapshot.info = SongNames.tidy(info)
        }
        if snapshot.artwork == nil, let info = snapshot.info, let cover = covers.cover(for: info) {
            snapshot.artwork = cover.image
            snapshot.accent = cover.accent
        }
        return snapshot
    }

    /// What the players report: whatever is playing, MediaRemote first because it has artwork
    /// for every app.
    private func reportedSnapshot() -> Snapshot? {
        // While MediaRemote works it covers Spotify and Music too, so the direct readings
        // are only used to notice when it goes silent. Mixing both would make the artwork
        // flicker on every play/pause.
        let useScripting = mode == .scriptingOnly || fallbackActive || !mediaRemote.isRunning
        var candidates: [Snapshot] = []
        if remoteSnapshot.info != nil {
            candidates.append(remoteSnapshot)
        }
        if useScripting && scriptSnapshot.info != nil {
            candidates.append(scriptSnapshot)
        }
        return candidates.first(where: { $0.info?.isPlaying == true }) ?? candidates.first
    }

    private func recompute() {
        let chosen = chosenSnapshot()
        let newInfo = chosen?.info

        // Between songs some players report nothing for a split second. Keep the last track
        // for a moment instead of flashing the island away, and clear it only if nothing
        // comes back.
        if newInfo == nil && info != nil && !allowEmpty {
            if emptyGraceWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self = self else { return }
                    self.emptyGraceWork = nil
                    self.allowEmpty = true
                    self.recompute()
                    self.allowEmpty = false
                }
                emptyGraceWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
            }
            return
        }
        emptyGraceWork?.cancel()
        emptyGraceWork = nil

        if let new = newInfo, !new.isPlaying {
            if pausedSince == nil || info?.isPlaying == true || info?.trackKey != new.trackKey {
                pausedSince = Date()
            }
        } else if pausedSince != nil {
            pausedSince = nil
        }

        if info != newInfo {
            info = newInfo
        }
        updateArtwork(from: chosen)
        updateAppIcon(newInfo?.appBundleID)
    }

    /// A new song's artwork usually arrives a moment after its title. Until it does, keep
    /// showing the previous picture (the views crossfade when it changes), so the island
    /// never flashes an empty square. If no picture arrives at all, clear it after a moment.
    private func updateArtwork(from chosen: Snapshot?) {
        if let newArtwork = chosen?.artwork {
            artworkGraceWork?.cancel()
            artworkGraceWork = nil
            if artwork !== newArtwork {
                artwork = newArtwork
            }
            let newAccent = chosen?.accent ?? NowPlayingManager.defaultAccent
            if accent != newAccent {
                accent = newAccent
            }
            return
        }
        if chosen?.info == nil {
            // Nothing plays any more.
            artworkGraceWork?.cancel()
            artworkGraceWork = nil
            clearArtwork()
            return
        }
        lookForCover(of: chosen?.info)
        guard artwork != nil else {
            // Still no picture: the song's own color, which changes with the song.
            let songAccent = NowPlayingManager.placeholderAccent(for: chosen?.info)
            if accent != songAccent {
                accent = songAccent
            }
            return
        }
        guard artworkGraceWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.artworkGraceWork = nil
            if self.chosenSnapshot()?.artwork == nil {
                self.clearArtwork()
            }
        }
        artworkGraceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    /// Looks for the song's cover when its player still hasn't sent one after a moment.
    private func lookForCover(of info: NowPlayingInfo?) {
        guard findsCovers, let info = info, coverSearchKey != info.trackKey else { return }
        let key = info.trackKey
        coverSearchKey = key
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self = self, self.coverSearchKey == key,
                  let now = self.chosenSnapshot(), now.artwork == nil,
                  let current = now.info, current.trackKey == key else { return }
            self.covers.look(for: current)
        }
    }

    private func clearArtwork() {
        if artwork != nil {
            artwork = nil
        }
        let fallback = NowPlayingManager.placeholderAccent(for: chosenSnapshot()?.info)
        if accent != fallback {
            accent = fallback
        }
    }

    private func updateAppIcon(_ bundleID: String?) {
        guard let bundleID = bundleID else {
            if appIcon != nil { appIcon = nil }
            return
        }
        if let cached = iconCache[bundleID] {
            if appIcon !== cached { appIcon = cached }
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            if appIcon != nil { appIcon = nil }
            return
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        iconCache[bundleID] = icon
        appIcon = icon
    }

    // MARK: - Fallback handling

    private func mediaRemoteStatusChanged(_ status: MediaRemoteSource.Status) {
        switch status {
        case .unavailable:
            if mode == .automatic {
                activateFallback()
            }
        default:
            break
        }
        updateStatusText()
    }

    /// If Spotify or Music says it's playing but MediaRemote stays silent, a macOS update
    /// probably broke the helper. Switch to reading those two apps directly.
    private func playerEvent(bundleID: String, playing: Bool) {
        guard mode == .automatic, !fallbackActive, playing, mediaRemote.isRunning else { return }
        silenceCheck?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            let remotePlaying = self.remoteSnapshot.info?.isPlaying ?? false
            let scriptPlaying = self.scriptSnapshot.info?.isPlaying ?? false
            if !remotePlaying && scriptPlaying {
                NSLog("Isla: MediaRemote is silent while %@ plays, switching to the direct fallback", bundleID)
                self.activateFallback()
            }
        }
        silenceCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func activateFallback() {
        guard !fallbackActive else { return }
        fallbackActive = true
        scripting.setActive(true)
        updateStatusText()
        recompute()
    }

    private func updateStatusText() {
        let text: String
        switch mode {
        case .scriptingOnly:
            text = "Reading Spotify and Music directly."
        case .automatic:
            switch mediaRemote.status {
            case .unavailable(let reason):
                text = "\(reason) Using Spotify and Music directly instead."
            default:
                text = fallbackActive
                    ? "MediaRemote isn't answering, so Isla reads Spotify and Music directly."
                    : "Reading what's playing in any app (Spotify, Music, browsers and more)."
            }
        }
        if statusText != text {
            statusText = text
        }
    }

    // MARK: - Playback buttons

    func playPause() {
        guard let current = info else { return }
        var updated = current
        let now = Date()
        updated.elapsed = current.position(at: now)
        updated.timestamp = now
        updated.isPlaying.toggle()
        updated.rate = updated.isPlaying ? 1 : 0
        replaceCurrent(with: updated)

        switch current.source {
        case .mediaRemote:
            mediaRemote.send(command: 2)
        case .spotify:
            scripting.playPause(ScriptingSource.spotifyID)
        case .music:
            scripting.playPause(ScriptingSource.musicID)
        }
        scheduleResync()
    }

    func next() {
        guard let current = info else { return }
        switch current.source {
        case .mediaRemote:
            mediaRemote.send(command: 4)
        case .spotify:
            scripting.next(ScriptingSource.spotifyID)
        case .music:
            scripting.next(ScriptingSource.musicID)
        }
    }

    func previous() {
        guard let current = info else { return }
        switch current.source {
        case .mediaRemote:
            mediaRemote.send(command: 5)
        case .spotify:
            scripting.previous(ScriptingSource.spotifyID)
        case .music:
            scripting.previous(ScriptingSource.musicID)
        }
    }

    func seek(toFraction fraction: Double) {
        guard let current = info, current.duration > 0 else { return }
        let seconds = min(max(fraction, 0), 1) * current.duration
        var updated = current
        updated.elapsed = seconds
        updated.timestamp = Date()
        replaceCurrent(with: updated)

        switch current.source {
        case .mediaRemote:
            mediaRemote.seek(to: seconds)
        case .spotify:
            scripting.seek(ScriptingSource.spotifyID, to: seconds)
        case .music:
            scripting.seek(ScriptingSource.musicID, to: seconds)
        }
        scheduleResync()
    }

    func openPlayer() {
        guard let bundleID = info?.appBundleID else { return }
        IslandController.openApp(bundleID)
    }

    /// Shows the result of a button press right away instead of waiting for the player.
    private func replaceCurrent(with updated: NowPlayingInfo) {
        switch updated.source {
        case .mediaRemote:
            remoteSnapshot.info = updated
        case .spotify, .music:
            scriptSnapshot.info = updated
        }
        recompute()
    }

    /// If the player never confirms the change, go back to its real state.
    private func scheduleResync() {
        resyncWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.mediaRemote.reemitLatest()
            if self.scripting.isActive {
                self.scripting.refresh(ScriptingSource.spotifyID)
                self.scripting.refresh(ScriptingSource.musicID)
            }
        }
        resyncWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }
}
