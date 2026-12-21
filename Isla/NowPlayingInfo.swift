import Foundation

/// Where the current track information comes from.
enum NowPlayingSource: String {
    /// Any app, read through the system's MediaRemote framework (via the bundled helper).
    case mediaRemote
    /// Spotify, read directly with AppleScript and its notifications.
    case spotify
    /// Apple Music, read directly with AppleScript and its notifications.
    case music
}

/// A snapshot of what is playing. All times are in seconds.
struct NowPlayingInfo: Equatable {
    var source: NowPlayingSource
    /// The app that plays the media. For browsers this is the browser, not its WebKit helper.
    var appBundleID: String?
    var title: String
    var artist: String
    var album: String
    /// Track length, or 0 when unknown (live streams).
    var duration: Double
    /// Elapsed time at `timestamp`.
    var elapsed: Double
    var timestamp: Date
    var rate: Double
    var isPlaying: Bool

    /// Identifies the track independently of the playback state.
    var trackKey: String {
        "\(title)\u{1F}\(artist)\u{1F}\(album)"
    }

    /// The playback position at `date`, extrapolated from the last update.
    func position(at date: Date = Date()) -> Double {
        var value = elapsed
        if isPlaying {
            let speed = rate > 0 ? rate : 1
            value += date.timeIntervalSince(timestamp) * speed
        }
        if duration > 0 {
            value = min(value, duration)
        }
        return max(0, value)
    }

    /// Progress from 0 to 1, or 0 when the duration is unknown.
    func progress(at date: Date = Date()) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, position(at: date) / duration))
    }
}
