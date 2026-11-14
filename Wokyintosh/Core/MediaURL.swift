import Foundation

/// URL heuristics for browser tabs that may be playing media.
public enum MediaURL {
    /// URL fragments that mark a tab as a likely media source.
    static let mediaURLKeys: Set<String> = [
        "youtube", "youtu.be", "youtube-nocookie", "netflix", "soundcloud",
        "spotify.com", "twitch", "vimeo", "dailymotion", "deezer", "tidal",
        "pandora", "bilibili", "crunchyroll", "hulu", "disneyplus",
        "primevideo", "udemy", "coursera", "music.apple.com", "tv.apple.com"
    ]

    public static func isMediaCandidate(url: String, title: String) -> Bool {
        let lowerURL = url.lowercased()
        if mediaURLKeys.contains(where: { lowerURL.contains($0) }) { return true }
        let lowerTitle = title.lowercased()
        return lowerTitle.hasSuffix(" - youtube") || lowerTitle.hasSuffix(" - youtube music")
    }

    public static func youTubeVideoID(from url: String) -> String? {
        guard let components = URLComponents(string: url) else { return nil }
        let host = components.host ?? ""

        if host.hasSuffix("youtube.com") || host.hasSuffix("youtube-nocookie.com") {
            if let id = components.queryItems?.first(where: { $0.name == "v" })?.value, !id.isEmpty {
                return id
            }
        }
        if host == "youtu.be" {
            let id = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if !id.isEmpty { return id }
        }
        return nil
    }

    /// "https://www.netflix.com/watch/1" -> "Netflix".
    public static func siteName(from url: String) -> String {
        guard let components = URLComponents(string: url),
              let host = components.host else { return "Web" }

        let parts = host.replacingOccurrences(of: "www.", with: "").split(separator: ".")
        guard let first = parts.first else { return "Web" }
        return first.prefix(1).uppercased() + first.dropFirst()
    }
}
