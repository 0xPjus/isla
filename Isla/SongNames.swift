import Foundation

/// Tidies the names of songs that come from files. A music file often has no artist and
/// everything in its title ("Artist - Song (Official Audio)"). Split properly, it looks right
/// in the island, and its lyrics, tempo and cover can be found.
enum SongNames {
    /// Browsers name their own artist (the channel), and a page title isn't a song's name.
    static let browsers: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome",
        "com.google.Chrome.canary", "org.mozilla.firefox", "com.microsoft.edgemac",
        "com.brave.Browser", "company.thebrowser.Browser", "company.thebrowser.dia",
        "com.operasoftware.Opera", "com.vivaldi.Vivaldi", "com.kagi.kagimacOS",
        "app.zen-browser.zen", "org.chromium.Chromium", "com.duckduckgo.macos.browser",
    ]

    static func isBrowser(_ bundleID: String?) -> Bool {
        guard let bundleID = bundleID else { return false }
        return browsers.contains(bundleID)
    }

    /// The same track with its artist and title pulled apart. Songs that already have an
    /// artist are left alone.
    static func tidy(_ info: NowPlayingInfo) -> NowPlayingInfo {
        guard info.artist.trimmingCharacters(in: .whitespaces).isEmpty,
              !info.title.isEmpty, !isBrowser(info.appBundleID) else { return info }
        let names = split(info.title)
        var result = info
        result.artist = names.artist
        result.title = names.title
        return result
    }

    static func split(_ raw: String) -> (artist: String, title: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        text = remove(#"\.(mp3|m4a|wav|flac|aac|ogg|opus|aiff?)$"#, from: text)
        if !text.contains(" ") {
            text = text.replacingOccurrences(of: "_", with: " ")
        }
        // "(Official Video)", "[Lyrics]", "(Official Audio HD)": only when nothing else is in there.
        text = remove(#"\s*[\(\[]\s*(?:(?:official|lyrics?|audio|video|music|visuali[sz]er|hd|hq|4k|mv|explicit|with)\s*)+[\)\]]"#, from: text)
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // A track number: "01. Song" or "01 - Artist - Song", but not "99 Lanterns - Song".
        let unnumbered = remove(#"^\d{1,2}(?:\.| -)\s+"#, from: text)
        if !unnumbered.isEmpty {
            text = unnumbered
        }
        let fallback = text.isEmpty ? raw : text

        var first: Range<String.Index>?
        for separator in [" - ", " \u{2013} ", " \u{2014} "] {
            if let range = text.range(of: separator), first == nil || range.lowerBound < first!.lowerBound {
                first = range
            }
        }
        guard let dash = first else { return ("", fallback) }
        let left = String(text[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
        let right = String(text[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !left.isEmpty, !right.isEmpty, !isVersion(right) else { return ("", fallback) }
        return (left, right)
    }

    /// "Song - Remastered 2011" is one title, not an artist and a song.
    private static func isVersion(_ text: String) -> Bool {
        let pattern = #"^(?:\d{4}\s+)?(?:remaster(?:ed)?(?:\s+(?:\d{4}|version))?|live|live (?:at|from|in) .+|acoustic(?: version)?|instrumental|radio edit|extended(?: mix| version)?|sped up|slowed(?: \+ reverb)?|demo|original mix|mono|stereo|single version|album version|remix|bonus track)$"#
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func remove(_ pattern: String, from text: String) -> String {
        text.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
    }
}
