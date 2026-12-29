import Foundation
import Darwin
import CoreAudio
import AVFoundation
import AudioToolbox

// MARK: - Now Playing Data Collection

func collectNowPlayingData() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Try multiple sources
    let spotify = checkSpotify()
    let music = checkMusic()
    let quicktime = checkQuickTime()
    let vlc = checkVLC()
    
    // Combine results
    let activeApp = spotify.app ?? music.app ?? quicktime.app ?? vlc.app
    let data = spotify.data ?? music.data ?? quicktime.data ?? vlc.data
    
    if let data = data {
        result["app"] = activeApp
        result["artist"] = data["artist"]
        result["title"] = data["title"]
        result["album"] = data["album"]
        result["coverArtUrl"] = data["coverArtUrl"]
        result["playbackState"] = data["playbackState"]
        result["progress"] = data["progress"]
        result["duration"] = data["duration"]
    }
    
    return result
}

func checkSpotify() -> (app: String?, data: [String: Any]?) {
    // Use AppleScript to query Spotify via System Events
    let script = """
        tell application "System Events"
            set theApp to first process where name is "Spotify"
            if exists theApp then
                set playingInfo to get playing info of theApp
                return {
                    artist: item 1 of playingInfo,
                    title: item 2 of playingInfo,
                    album: item 3 of playingInfo,
                    artistName: item 4 of playingInfo
                }
            end if
        end tell
    """
    
    if let info = executeAppleScript(script) {
        return (
            app: "Spotify",
            data: [
                "artist": info["artist"] as Any,
                "title": info["title"] as Any,
                "album": info["album"] as Any,
                "playbackState": "playing",
            ]
        )
    }
    
    return (app: nil, data: nil)
}

func checkMusic() -> (app: String?, data: [String: Any]?) {
    // Check if Music app is running
    let isMusicRunning = checkAppRunning("com.apple.Music")
    
    if !isMusicRunning {
        return (app: nil, data: nil)
    }
    
    // Use AppleScript to get now playing info
    let script = """
        tell application "System Events"
            set theApp to first process where name is "Music"
            if exists theApp then
                set playingInfo to get playing info of theApp
                return {
                    artist: item 1 of playingInfo,
                    title: item 2 of playingInfo,
                    album: item 3 of playingInfo,
                    coverArtURL: item 4 of playingInfo,
                    trackName: item 5 of playingInfo
                }
            end if
        end tell
    """
    
    if let info = executeAppleScript(script) {
        return (
            app: "Music",
            data: [
                "artist": info["artist"] as Any,
                "title": info["title"] as Any,
                "album": info["album"] as Any,
                "coverArtUrl": info["coverArtURL"] as Any,
                "playbackState": "playing",
            ]
        )
    }
    
    return (app: nil, data: nil)
}

func checkQuickTime() -> (app: String?, data: [String: Any]?) {
    // Check if QuickTime Player is running
    let isQuickTimeRunning = checkAppRunning("com.apple.QuickTimePlayerX")
    
    if !isQuickTimeRunning {
        return (app: nil, data: nil)
    }
    
    // Get active movie
    let script = """
        tell application "System Events"
            set theApp to first process where name is "QuickTime Player"
            if exists theApp then
                return true
            end if
        end tell
    """
    
    if let _ = executeAppleScript(script) {
        return (
            app: "QuickTime",
            data: [
                "playbackState": "playing",
            ]
        )
    }
    
    return (app: nil, data: nil)
}

func checkVLC() -> (app: String?, data: [String: Any]?) {
    // Check if VLC is in the process list
    let isVLCRunning = checkAppRunning("com.videolan.vlc")
    
    if !isVLCRunning {
        return (app: nil, data: nil)
    }
    
    return (
        app: "VLC",
        data: [
            "playbackState": "playing",
        ]
    )
}

func checkAppRunning(appId: String) -> Bool {
    let script = """
        tell application "System Events"
            return (name of every process) contains "\(appId)"
        end tell
    """
    
    if let result = executeAppleScript(script) as? Bool {
        return result
    }
    
    return false
}

func executeAppleScript(script: String) -> Any? {
    do {
        let appleScript = NSAppleScript(source: script)
        
        guard let error = appleScript?.executionError else {
            if let result = appleScript?.executeReturnDictionary(forKey: "-result") as? [String: Any] {
                return result
            }
            if let result = appleScript?.executeReturnData() as? Data {
                return String(data: result, encoding: .utf8)
            }
            return appleScript?.executeReturnError()
        }
        
        print("[AppleScript] Error: \(error)")
        return nil
    } catch {
        print("[AppleScript] Error: \(error)")
        return nil
    }
}

// MARK: - Entry Point

#if !SWIFT_PACKAGE
if #file != mainFilePath {
    print("MediaMonitor running in background")
} else {
    let data = collectNowPlayingData()
    print(toJSON(data))
}
#endif

extension String {
    var mainFilePath: String {
        return #file
    }
}

func toJSON(_ data: [String: Any]) -> String {
    guard let jsonData = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]),
          let jsonString = String(data: jsonData, encoding: .utf8) else {
        return "{}"
    }
    return jsonString
}
