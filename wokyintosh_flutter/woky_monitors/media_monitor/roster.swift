import Foundation

// MARK: - Roster Collection

func collectRoster() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Collect from all known sources
    let spotify = collectSpotifyRoster()
    let music = collectMusicRoster()
    let quicktime = collectQuickTimeRoster()
    let vlc = collectVLCRoster()
    
    // Build roster list
    var items: [[String: Any]] = []
    
    if let spotifyData = spotify.data {
        items.append([
            "app": "Spotify",
            "artist": spotifyData["artist"],
            "title": spotifyData["title"],
            "state": spotifyData["playbackState"],
            "url": spotifyData["coverArtUrl"],
        ])
    }
    
    if let musicData = music.data {
        items.append([
            "app": "Music",
            "artist": musicData["artist"],
            "title": musicData["title"],
            "state": musicData["playbackState"],
            "url": musicData["coverArtUrl"],
        ])
    }
    
    if let quicktimeData = quicktime.data {
        items.append([
            "app": "QuickTime",
            "state": quicktimeData["playbackState"],
        ])
    }
    
    if let vlcData = vlc.data {
        items.append([
            "app": "VLC",
            "state": vlcData["playbackState"],
        ])
    }
    
    result["items"] = items
    result["timestamp"] = Date().toIso8601String()
    
    return result
}

func collectSpotifyRoster() -> (data: [String: Any]?) {
    var state = false
    var title: CFString?
    var artist: CFString?
    var coverArtUrl: CFString?
    
    let result = AudioServicesGetSystemNowPlayingInfo(
        &state,
        &artist,
        &title,
        nil,
        &coverArtUrl,
        nil,
        nil,
        nil
    )
    
    if result == kAudioServicesErrNoError && state {
        return (
            data: [
                "title": title as Any,
                "artist": artist as Any,
                "playbackState": "playing",
                "coverArtUrl": coverArtUrl as Any,
            ]
        )
    }
    
    return (data: nil)
}

func collectMusicRoster() -> (data: [String: Any]?) {
    let script = """
        tell application "System Events"
            set theApp to first process where name is "Music"
            if exists theApp then
                set playingInfo to get playing info of theApp
                return {
                    title: item 2 of playingInfo,
                    artist: item 1 of playingInfo,
                    coverArtURL: item 4 of playingInfo
                }
            end if
        end tell
    """
    
    if let info = executeAppleScript(script) {
        return (
            data: [
                "title": info["title"] as Any,
                "artist": info["artist"] as Any,
                "playbackState": "playing",
                "coverArtUrl": info["coverArtURL"] as Any,
            ]
        )
    }
    
    return (data: nil)
}

func collectQuickTimeRoster() -> (data: [String: Any]?) {
    let script = """
        tell application "System Events"
            set theApp to first process where name is "QuickTime Player"
            if exists theApp then
                return "Playing"
            end if
        end tell
    """
    
    if let _ = executeAppleScript(script) {
        return (
            data: [
                "playbackState": "playing",
            ]
        )
    }
    
    return (data: nil)
}

func collectVLCRoster() -> (data: [String: Any]?) {
    let script = """
        tell application "System Events"
            set theApp to first process where name is "VLC"
            if exists theApp then
                return "Playing"
            end if
        end tell
    """
    
    if let _ = executeAppleScript(script) {
        return (
            data: [
                "playbackState": "playing",
            ]
        )
    }
    
    return (data: nil)
}

func executeAppleScript(script: String) -> [String: Any]? {
    let appleScript = NSAppleScript(source: script.data(using: .utf8)!)
    
    guard let error = appleScript?.executionError else {
        if let result = appleScript?.executeReturnDictionary(forKey: "-result") as? [String: Any] {
            return result
        }
        return nil
    }
    
    print("[AppleScript] Error: \(error)")
    return nil
}

extension Date {
    func toIso8601String() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-ddTHH:mm:ssZ"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: self)
    }
}

// MARK: - Entry Point

if #file != mainFilePath {
    print("MediaRosterMonitor running in background")
} else {
    let roster = collectRoster()
    print(roster.toJSON())
}
