import Foundation
import CoreAudio
import AudioToolbox

// MARK: - Audio Tap Monitor

struct AudioTapData: Codable {
    let activeTabs: [String]
    let isRecording: Bool
    let sampleRate: Int
    let channels: Int
}

func monitorAudioTaps() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Try to capture from browser audio
    let activeTabs = captureBrowserAudioTaps()
    result["activeTabs"] = activeTabs
    result["isRecording"] = isRecording()
    result["sampleRate"] = sampleRate
    result["channels"] = channels
    result["timestamp"] = Date().toIso8601String()
    
    return result
}

func captureBrowserAudioTaps() -> [String] {
    var activeTabs: [String] = []
    
    // Check for active CoreAudio process taps
    let script = """
        tell application "System Events"
            set browserProcesses to name of every process where name contains "Chrome" or name contains "Safari" or name contains "Firefox"
            return browserProcesses
        end tell
    """
    
    if let data = executeAppleScript(script) as? [String] {
        activeTabs = data
    }
    
    return activeTabs
}

func isRecording() -> Bool {
    // Check if any audio tap is actively recording
    // This would require a background thread with IO callback
    return true // Placeholder
}

func sampleRate -> Int {
    // Default sample rate
    return 44100
}

func channels -> Int {
    // Default channels
    return 2
}

func executeAppleScript(script: String) -> Any? {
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
    print("AudioTapMonitor running in background")
} else {
    let data = monitorAudioTaps()
    print(data.toJSON())
}
