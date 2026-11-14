import AppKit
import Foundation
import WokyintoshCore

struct NowPlayingData: Codable {
    let playing: Bool
    let app: String
    let track: String
    let artist: String
    let duration: Double
    let position: Double
    let state: String
    let artworkURL: String
    let controlTarget: String

    enum CodingKeys: String, CodingKey {
        case playing, app, track, artist, duration, position, state
        case artworkURL = "artwork_url"
        case controlTarget = "control_target"
    }

    static let empty = NowPlayingData(
        playing: false, app: "", track: "", artist: "",
        duration: 0, position: 0, state: "stopped", artworkURL: "", controlTarget: ""
    )
}

// Shared helper so playback controls can reuse the same execution path.
// All AppleScript runs on one serial queue: NSAppleScript is not thread-safe
// and concurrent executions from different threads can fail silently.
private let appleScriptExecQueue = DispatchQueue(label: "wokyintosh.appleScript.exec")

/// Opt-in diagnostics. Off by default; enable with
/// `defaults write com.salarfarahani.wokyintosh debugLog -bool YES`
/// or by launching with `WOKY_DEBUG=1`. Writes to
/// `~/Library/Logs/Wokyintosh/debug.log`, capped at 1 MB (rotated once).
private let debugLogEnabled: Bool =
    UserDefaults.standard.bool(forKey: "debugLog")
    || ProcessInfo.processInfo.environment["WOKY_DEBUG"] == "1"
private let debugLogQueue = DispatchQueue(label: "wokyintosh.debugLog", qos: .background)
private let debugLogURL = FileManager.default
    .homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/Wokyintosh/debug.log")
private let debugLogMaxBytes: UInt64 = 1_048_576

func debugLog(_ message: @autoclosure () -> String) {
    guard debugLogEnabled else { return }
    let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
    let line = "[\(stamp)] \(message())\n"
    debugLogQueue.async {
        guard let data = line.data(using: .utf8) else { return }
        let fm = FileManager.default
        let path = debugLogURL.path
        try? fm.createDirectory(at: debugLogURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        if let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? UInt64, size > debugLogMaxBytes {
            let old = debugLogURL.appendingPathExtension("1")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: debugLogURL, to: old)
        }

        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: debugLogURL, options: .atomic)
        }
    }
}

/// AppleScript error raised when the user has denied Automation access.
let appleScriptNotAuthorized = -1743

@discardableResult
func runAppleScript(_ source: String) -> String? {
    runAppleScriptReporting(source).result
}

/// Runs a script and also returns the AppleScript error number (0 on success).
func runAppleScriptReporting(_ source: String) -> (result: String?, errorCode: Int) {
    var error: NSDictionary?
    var resultString: String?

    appleScriptExecQueue.sync {
        guard let script = NSAppleScript(source: source) else { return }
        let result = script.executeAndReturnError(&error)
        if error == nil { resultString = result.stringValue }
    }

    guard let error else { return (resultString, 0) }
    let message = error[NSAppleScript.errorMessage] as? String ?? "unknown"
    let code = error[NSAppleScript.errorNumber] as? Int ?? -1
    debugLog("AppleScript ERROR \(code): \(message) | source: \(source.prefix(120).replacingOccurrences(of: "\n", with: " "))")
    return (resultString, code)
}

final class NowPlayingMonitor {
    private(set) var controlTarget: String = ""

    private var artworkCache: [String: String] = [:]
    private var artworkFailures: [String: Date] = [:]
    private let scriptQueue = DispatchQueue(label: "wokyintosh.appleScript", qos: .utility)

    // Browsers we can read the active tab of, in default priority order.
    private static let browsers: [(bundleID: String, name: String, safari: Bool)] = [
        ("com.google.Chrome", "Google Chrome", false),
        ("company.thebrowser.Browser", "Arc", false),
        ("company.thebrowser.dia", "Dia", false),
        ("com.apple.Safari", "Safari", true),
        ("com.microsoft.edgemac", "Microsoft Edge", false),
        ("com.brave.Browser", "Brave", false),
        ("com.operasoftware.Opera", "Opera", false),
        ("com.vivaldi.Vivaldi", "Vivaldi", false)
    ]

    // Tab titles that just mean "the user is browsing, not watching".
    private static let ignorableTitles: Set<String> = [
        "new tab", "youtube", "youtube music", "netflix", "spotify web player",
        "google chrome", "safari", "arc", "microsoft edge", "brave", "opera", "vivaldi", "dia"
    ]

    func snapshot() -> NowPlayingData {
        roster().first ?? .empty
    }

    var current: NowPlayingData {
        scriptQueue.sync { currentData }
    }

    /// Duration of one specific source. The dashboard seeks whichever card is
    /// in front, which is not always the primary source.
    func duration(for target: String) -> Double {
        scriptQueue.sync {
            lastRoster.first { $0.controlTarget == target }?.duration ?? currentData.duration
        }
    }

    private var currentData: NowPlayingData = .empty
    private var lastRoster: [NowPlayingData] = []
    /// Browser targets that have been seen playing since launch — the only
    /// paused browser tabs worth showing as stack cards.
    private var seenPlaying: Set<String> = []
    private var lastRosterCount = -1

    /// Every media source that currently has something loaded, most relevant
    /// first: playing sources before paused ones, native apps before browsers.
    /// The dashboard builds its stack of media cards from this.
    func roster() -> [NowPlayingData] {
        scriptQueue.sync {
            let items = collect()
            lastRoster = items
            remember(items.first ?? .empty)
            if items.count != lastRosterCount {
                lastRosterCount = items.count
                let summary = items.map { "\($0.app)/\($0.state)" }.joined(separator: ", ")
                debugLog("roster: \(items.count) [\(summary)]")
            }
            return items
        }
    }

    private func collect() -> [NowPlayingData] {
        var found: [NowPlayingData] = []

        let chain: [(String, () -> NowPlayingData?)] = [
            ("com.spotify.client", { self.spotifySnapshot() }),
            ("com.apple.Music", { self.musicSnapshot() }),
            ("com.apple.QuickTimePlayerX", { self.quickTimeSnapshot() }),
            ("org.videolan.vlc", { self.vlcSnapshot() })
        ]

        for (bundleID, probe) in chain {
            guard isRunning(bundleID: bundleID), let data = probe(), !data.track.isEmpty else { continue }
            found.append(data)
        }

        // Browsers, frontmost first. A browser can contribute several items:
        // one video playing, another paused in a background tab.
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let ordered = Self.browsers.sorted {
            ($0.bundleID == frontmost ? 0 : 1) < ($1.bundleID == frontmost ? 0 : 1)
        }
        for browser in ordered {
            guard isRunning(bundleID: browser.bundleID) else { continue }
            found.append(contentsOf: browserSnapshots(browser))
        }

        let playing = found.filter { $0.state == "playing" }
        for item in playing where item.controlTarget.hasPrefix("browser") {
            seenPlaying.insert(item.controlTarget)
        }

        let rest = found.filter { $0.state != "playing" }.filter { item in
            // A paused browser tab only earns a card once it has played in this
            // session; otherwise every stale video tab would pile up here.
            !item.controlTarget.hasPrefix("browser") || seenPlaying.contains(item.controlTarget)
        }

        return Array((playing + rest).prefix(6)).map(clean)
    }

    /// JSON cannot carry infinity or NaN, and a live stream reports `Infinity`
    /// as its duration. One bad item would drop the whole roster payload.
    /// Also derives `playing` from the actual state.
    private func clean(_ item: NowPlayingData) -> NowPlayingData {
        NowPlayingData(
            playing: item.state == "playing",
            app: item.app,
            track: item.track,
            artist: item.artist,
            duration: item.duration.isFinite ? item.duration : 0,
            position: item.position.isFinite ? item.position : 0,
            state: item.state,
            artworkURL: item.artworkURL,
            controlTarget: item.controlTarget
        )
    }

    @discardableResult
    private func remember(_ data: NowPlayingData) -> NowPlayingData {
        if data.controlTarget != currentData.controlTarget || abs(data.duration - currentData.duration) > 1 {
            debugLog("source: \(data.app) | target=\(data.controlTarget) | state=\(data.state) | dur=\(data.duration) | pos=\(data.position)")
        }
        currentData = data
        controlTarget = data.controlTarget
        return data
    }

    private func isRunning(bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    // MARK: - Native apps

    private func spotifySnapshot() -> NowPlayingData? {
        let script = """
        tell application "Spotify"
            if player state is playing or player state is paused then
                set t to name of current track
                set a to artist of current track
                set d to duration of current track / 1000
                set p to player position
                set s to player state as text
                try
                    set u to artwork url of current track
                on error
                    set u to ""
                end try
                return t & "|||RD|||" & a & "|||RD|||" & d & "|||RD|||" & p & "|||RD|||" & s & "|||RD|||" & u
            end if
        end tell
        return ""
        """

        guard let result = runAppleScript(script), !result.isEmpty else { return nil }
        let parts = result.components(separatedBy: "|||RD|||")
        guard parts.count == 6 else { return nil }

        return NowPlayingData(
            playing: true,
            app: "Spotify",
            track: parts[0],
            artist: parts[1],
            duration: parseNumber(parts[2]),
            position: parseNumber(parts[3]),
            state: parts[4].trimmingCharacters(in: .whitespaces),
            artworkURL: parts[5],
            controlTarget: "com.spotify.client"
        )
    }

    private func musicSnapshot() -> NowPlayingData? {
        let script = """
        tell application "Music"
            if player state is playing or player state is paused then
                set t to name of current track
                set a to artist of current track
                set d to duration of current track
                set p to player position
                set s to player state as text
                return t & "|||RD|||" & a & "|||RD|||" & d & "|||RD|||" & p & "|||RD|||" & s
            end if
        end tell
        return ""
        """

        guard let result = runAppleScript(script), !result.isEmpty else { return nil }
        let parts = result.components(separatedBy: "|||RD|||")
        guard parts.count == 5 else { return nil }

        let track = parts[0]
        let artist = parts[1]

        return NowPlayingData(
            playing: true,
            app: "Music",
            track: track,
            artist: artist,
            duration: parseNumber(parts[2]),
            position: parseNumber(parts[3]),
            state: parts[4].trimmingCharacters(in: .whitespaces),
            artworkURL: artworkURL(track: track, artist: artist),
            controlTarget: "com.apple.Music"
        )
    }

    private func quickTimeSnapshot() -> NowPlayingData? {
        let script = """
        tell application "QuickTime Player"
            if (count of documents) is 0 then return ""
            set d to document 1
            set t to name of d
            set pl to playing of d as text
            set du to duration of d
            set p to current time of d
            return t & "|||RD|||" & pl & "|||RD|||" & du & "|||RD|||" & p
        end tell
        return ""
        """

        guard let result = runAppleScript(script), !result.isEmpty else { return nil }
        let parts = result.components(separatedBy: "|||RD|||")
        guard parts.count == 4 else { return nil }

        return NowPlayingData(
            playing: true,
            app: "QuickTime",
            track: parts[0],
            artist: "QuickTime Player",
            duration: parseNumber(parts[2]),
            position: parseNumber(parts[3]),
            state: parts[1] == "true" ? "playing" : "paused",
            artworkURL: "",
            controlTarget: "com.apple.QuickTimePlayerX"
        )
    }

    private func vlcSnapshot() -> NowPlayingData? {
        let script = """
        tell application "VLC"
            try
                if not (exists current item) then return ""
                set t to name of current item
                set pl to playing as text
                set du to duration of current item
                set p to current time
                return t & "|||RD|||" & pl & "|||RD|||" & du & "|||RD|||" & p
            on error
                return ""
            end try
        end tell
        return ""
        """

        guard let result = runAppleScript(script), !result.isEmpty else { return nil }
        let parts = result.components(separatedBy: "|||RD|||")
        guard parts.count == 4 else { return nil }

        return NowPlayingData(
            playing: true,
            app: "VLC",
            track: parts[0],
            artist: "VLC",
            duration: parseNumber(parts[2]),
            position: parseNumber(parts[3]),
            state: parts[1] == "true" ? "playing" : "paused",
            artworkURL: "",
            controlTarget: "org.videolan.vlc"
        )
    }

    // MARK: - Browsers (YouTube, Netflix, SoundCloud, local video in a tab, …)

    private struct TabCandidate {
        let win: Int
        let tab: Int
        /// Stable tab id (Chromium browsers). Empty for Safari, which has none.
        let id: String
        let title: String
        let url: String
        let isFrontTab: Bool
    }

    // MARK: - Browser tab registry

    /// Chromium browsers identify a tab by a stable `id`; window/tab indices
    /// shift whenever tabs are opened, closed or moved, so they are only used
    /// for Safari, which has no tab id.
    private struct TabRef: Equatable {
        let win: Int
        let tab: Int
        let id: String
    }

    private struct ProbeRow {
        let ref: TabRef
        let title: String
        let url: String
        let videoInfo: String
    }

    /// Tabs known to hold a <video>, per browser bundle ID. Re-probing them is
    /// one AppleScript call per browser; the full window/tab enumeration only
    /// runs when this registry is empty or stale.
    private var tabRegistry: [String: [TabRef]] = [:]
    /// Browsers whose Automation access was denied, and when. They are only
    /// retried after `deniedRetryInterval`, not on every poll.
    private var automationDenied: [String: Date] = [:]
    private let deniedRetryInterval: TimeInterval = 60
    private var lastBrowserScan: [String: Date] = [:]
    private let browserScanInterval: TimeInterval = 12

    private static let videoProbeJS =
        "(function(){var v=document.querySelector('video');if(!v)return '';var d=v.duration;if(!d||!isFinite(d))return '';return (v.paused?'paused':'playing')+'|'+Math.floor(v.currentTime||0)+'|'+Math.floor(d)})()"

    /// Every tab of this browser that has a playable video, as dashboard
    /// items. A browser can contribute several (a video playing in one tab,
    /// another paused in the background) — that is what the stacked media
    /// cards are for.
    private func browserSnapshots(_ browser: (bundleID: String, name: String, safari: Bool)) -> [NowPlayingData] {
        let now = Date()
        if let deniedAt = automationDenied[browser.bundleID],
           now.timeIntervalSince(deniedAt) < deniedRetryInterval {
            return []
        }
        let known = tabRegistry[browser.bundleID] ?? []
        let scanIsFresh = lastBrowserScan[browser.bundleID]
            .map { now.timeIntervalSince($0) < browserScanInterval } ?? false

        if !known.isEmpty, scanIsFresh {
            let rows = probeTabs(known, browser: browser)
            if !rows.isEmpty {
                tabRegistry[browser.bundleID] = rows.map(\.ref)
                return rows.compactMap { makeBrowserItem(browser: browser, row: $0) }
            }
            // Every pinned tab is gone — rescan below.
        }

        let candidates = scanBrowserTabs(browser) ?? []
        guard !candidates.isEmpty else {
            tabRegistry[browser.bundleID] = []
            return []
        }

        lastBrowserScan[browser.bundleID] = now
        let refs = Array(candidates.prefix(6)).map { TabRef(win: $0.win, tab: $0.tab, id: $0.id) }
        let rows = probeTabs(refs, browser: browser)
        tabRegistry[browser.bundleID] = rows.map(\.ref)

        let items = rows.compactMap { makeBrowserItem(browser: browser, row: $0) }
        if !items.isEmpty { return items }
        return audioTapFallback(browser: browser, candidate: candidates.first)
    }

    /// Enumerate every window/tab (titles + URLs only). The front tab comes
    /// first, then the tabs whose URL or title looks like media.
    private func scanBrowserTabs(_ browser: (bundleID: String, name: String, safari: Bool)) -> [TabCandidate]? {
        let titleProperty = browser.safari ? "name" : "title"
        let listScript = """
        tell application "\(browser.name)"
            if (count of windows) is 0 then return ""
            set fw to index of front window
            set ft to \(browser.safari ? "index of current tab of front window" : "active tab index of front window")
            set out to ""
            set wc to count of windows
            repeat with w from 1 to wc
                try
                    set tc to count of tabs of window w
                    repeat with t from 1 to tc
                        try
                            set mark to ""
                            if w = fw and t = ft then set mark to "1"
                            set tid to \(browser.safari ? "\"\"" : "(id of tab t of window w) as text")
                            set out to out & w & "|||RD|||" & t & "|||RD|||" & tid & "|||RD|||" & (\(titleProperty) of tab t of window w) & "|||RD|||" & (URL of tab t of window w) & "|||RD|||" & mark & linefeed
                        end try
                    end repeat
                end try
            end repeat
            return out
        end tell
        """

        let (output, errorCode) = runAppleScriptReporting(listScript)
        if errorCode == appleScriptNotAuthorized {
            automationDenied[browser.bundleID] = Date()
        } else if errorCode == 0 {
            automationDenied.removeValue(forKey: browser.bundleID)
        }
        guard let listing = output, !listing.isEmpty else { return nil }

        var candidates: [TabCandidate] = []
        for line in listing.split(separator: "\n") {
            let fields = line.components(separatedBy: "|||RD|||")
            guard fields.count == 6 else { continue }
            guard
                let win = Int(fields[0].trimmingCharacters(in: .whitespaces)),
                let tab = Int(fields[1].trimmingCharacters(in: .whitespaces))
            else { continue }

            let id = fields[2].trimmingCharacters(in: .whitespaces)
            let title = fields[3].trimmingCharacters(in: .whitespaces)
            let url = fields[4]
            let isFrontTab = fields[5].trimmingCharacters(in: .whitespaces) == "1"

            guard !title.isEmpty, !Self.ignorableTitles.contains(title.lowercased()) else { continue }
            guard url.hasPrefix("http://") || url.hasPrefix("https://") else { continue }
            guard MediaURL.isMediaCandidate(url: url, title: title) || isFrontTab else { continue }
            candidates.append(TabCandidate(win: win, tab: tab, id: id, title: title, url: url, isFrontTab: isFrontTab))
        }

        // Front tab first: it is the most likely video the user just started.
        return candidates.filter(\.isFrontTab) + candidates.filter { !$0.isFrontTab }
    }

    /// Probe the given tabs for play state and clock in a single AppleScript
    /// call. Title and URL are read in the same pass as the video state.
    /// Chromium tabs are found by their stable id (their index may have moved
    /// since the scan); Safari tabs by window/tab index.
    private func probeTabs(
        _ refs: [TabRef],
        browser: (bundleID: String, name: String, safari: Bool)
    ) -> [ProbeRow] {
        guard !refs.isEmpty else { return [] }

        let script: String
        if browser.safari {
            let pairs = refs.map { "{\($0.win), \($0.tab)}" }.joined(separator: ", ")
            script = """
            tell application "\(browser.name)"
                set out to ""
                repeat with pr in {\(pairs)}
                    set w to item 1 of pr
                    set t to item 2 of pr
                    try
                        set ti to name of tab t of window w
                        set u to URL of tab t of window w
                        set v to do JavaScript "\(Self.videoProbeJS)" in tab t of window w
                        if v is missing value then set v to ""
                        set out to out & w & "|||RD|||" & t & "|||RD|||" & "" & "|||RD|||" & ti & "|||RD|||" & u & "|||RD|||" & v & linefeed
                    end try
                end repeat
                return out
            end tell
            """
        } else {
            let wanted = refs
                .map { "\"" + appleScriptEscaped($0.id) + "\"" }
                .joined(separator: ", ")
            script = """
            tell application "\(browser.name)"
                set wanted to {\(wanted)}
                set out to ""
                repeat with w from 1 to (count of windows)
                    try
                        set ids to id of tabs of window w
                        repeat with t from 1 to (count of ids)
                            set tid to (item t of ids) as text
                            if wanted contains tid then
                                try
                                    set ti to title of tab t of window w
                                    set u to URL of tab t of window w
                                    set v to execute tab t of window w javascript "\(Self.videoProbeJS)"
                                    if v is missing value then set v to ""
                                    set out to out & w & "|||RD|||" & t & "|||RD|||" & tid & "|||RD|||" & ti & "|||RD|||" & u & "|||RD|||" & v & linefeed
                                end try
                            end if
                        end repeat
                    end try
                end repeat
                return out
            end tell
            """
        }

        guard let result = runAppleScript(script), !result.isEmpty else { return [] }

        var rows: [ProbeRow] = []
        for line in result.split(separator: "\n") {
            let fields = line.components(separatedBy: "|||RD|||")
            guard fields.count == 6,
                  let win = Int(fields[0].trimmingCharacters(in: .whitespaces)),
                  let tab = Int(fields[1].trimmingCharacters(in: .whitespaces))
            else { continue }

            rows.append(
                ProbeRow(
                    ref: TabRef(win: win, tab: tab, id: fields[2].trimmingCharacters(in: .whitespaces)),
                    title: fields[3].trimmingCharacters(in: .whitespaces),
                    url: fields[4],
                    videoInfo: fields[5].trimmingCharacters(in: .whitespaces)
                )
            )
        }
        return rows
    }

    private func makeBrowserItem(
        browser: (bundleID: String, name: String, safari: Bool),
        row: ProbeRow
    ) -> NowPlayingData? {
        let parts = row.videoInfo.components(separatedBy: "|")
        guard parts.count == 3, parts[0] == "playing" || parts[0] == "paused" else { return nil }

        let candidate = TabCandidate(
            win: row.ref.win, tab: row.ref.tab, id: row.ref.id,
            title: row.title, url: row.url, isFrontTab: false
        )
        return makeBrowserData(
            browser: browser,
            candidate: candidate,
            state: parts[0],
            duration: parseNumber(parts[2]),
            position: parseNumber(parts[1]),
            jsCapable: true
        )
    }

    /// When nothing answers the JS probe but the browser is audibly playing,
    /// show the tab anyway. No timeline, and controls fall back to system media
    /// keys because this browser is not scriptable here.
    private func audioTapFallback(
        browser: (bundleID: String, name: String, safari: Bool),
        candidate: TabCandidate?
    ) -> [NowPlayingData] {
        guard #available(macOS 14.2, *), let candidate else { return [] }
        AudioTapMonitor.shared.ensureTap(bundleID: browser.bundleID)
        guard AudioTapMonitor.shared.audibility(bundleID: browser.bundleID) == .audible else { return [] }

        return [
            makeBrowserData(
                browser: browser,
                candidate: candidate,
                state: "playing",
                duration: 0,
                position: 0,
                jsCapable: false
            )
        ]
    }

    private func makeBrowserData(
        browser: (bundleID: String, name: String, safari: Bool),
        candidate: TabCandidate,
        state: String,
        duration: Double,
        position: Double,
        jsCapable: Bool
    ) -> NowPlayingData {
        var track = candidate.title
        var artist = MediaURL.siteName(from: candidate.url)
        var artwork = ""

        // YouTube: strip the suffix and grab the thumbnail from the video ID.
        if let videoID = MediaURL.youTubeVideoID(from: candidate.url) {
            track = track
                .replacingOccurrences(of: " - YouTube Music", with: "")
                .replacingOccurrences(of: " - YouTube", with: "")
            artist = candidate.url.contains("music.youtube.com") ? "YouTube Music" : "YouTube"
            artwork = "https://i.ytimg.com/vi/\(videoID)/hqdefault.jpg"
        }

        // Pin the control target to the exact tab the probe read, so commands
        // still land on the right tab if the user switches tabs: Chromium tabs
        // by their stable id, Safari (no tab id) by window/tab index.
        let pin: BrowserTarget.Pin
        if !candidate.id.isEmpty {
            pin = .tabID(candidate.id)
        } else if candidate.win > 0 && candidate.tab > 0 {
            pin = .index(window: candidate.win, tab: candidate.tab)
        } else {
            pin = .none
        }
        let target = BrowserTarget(bundleID: browser.bundleID, jsCapable: jsCapable, pin: pin)
        return NowPlayingData(
            playing: true,
            app: browser.name.replacingOccurrences(of: "Google Chrome", with: "Chrome"),
            track: track,
            artist: artist,
            duration: duration,
            position: position,
            state: state,
            artworkURL: artwork,
            controlTarget: target.encoded
        )
    }

    // MARK: - Artwork lookup for Music

    private func artworkURL(track: String, artist: String) -> String {
        let key = "\(artist.lowercased())|\(track.lowercased())"
        if let cached = artworkCache[key] { return cached }
        // A failed lookup (timeout, offline) is retried, but not on every poll.
        if let failedAt = artworkFailures[key], Date().timeIntervalSince(failedAt) < 60 { return "" }

        let semaphore = DispatchSemaphore(value: 0)
        var resultURL = ""

        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(track)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "1")
        ]

        guard let url = components.url else { return "" }

        URLSession.shared.dataTask(with: url) { data, _, _ in
            defer { semaphore.signal() }
            guard
                let data,
                let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let results = json["results"] as? [[String: Any]],
                let first = results.first,
                var art = first["artworkUrl100"] as? String
            else { return }

            art = art.replacingOccurrences(of: "100x100bb", with: "600x600bb")
            resultURL = art
        }.resume()

        let completed = semaphore.wait(timeout: .now() + 2.5) == .success
        if completed {
            // A definitive answer, even "no artwork", is cached for good.
            artworkCache[key] = resultURL
            artworkFailures.removeValue(forKey: key)
        } else {
            artworkFailures[key] = Date()
        }
        // After a timeout the request may still be writing `resultURL`.
        return completed ? resultURL : ""
    }
}
