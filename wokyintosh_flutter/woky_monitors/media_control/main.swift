import Foundation
import Darwin

// MARK: - Playback Control

func handleCommand(command: String, arg: String?) {
    switch command {
    case "playpause":
        handlePlayPause()
    case "next":
        handleNext()
    case "previous":
        handlePrevious()
    case "seek":
        if let arg = arg, let position = Double(arg) {
            handleSeek(position: position)
        }
    default:
        print("[MediaControl] Unknown command: \(command)")
    }
}

func handlePlayPause() {
    // Toggle between play and pause
    let isPlaying = AudioServicesIsSystemNowPlaying()
    
    if isPlaying {
        AudioServicesToggleSystemNowPlaying()
        print("[MediaControl] Toggled to pause")
    } else {
        AudioServicesToggleSystemNowPlaying()
        print("[MediaControl] Toggled to play")
    }
}

func handleNext() {
    AudioServicesPlaySystemSound(1523) // Next track sound
    print("[MediaControl] Next track requested")
}

func handlePrevious() {
    AudioServicesPlaySystemSound(1521) // Previous track sound
    print("[MediaControl] Previous track requested")
}

func handleSeek(position: Double) {
    print("[MediaControl] Seek to \(position)")
    // Note: Actual seek requires app-specific APIs via AppleScript
    // This would typically control the active media app directly
}

// MARK: - Entry Point

if #file != mainFilePath {
    print("MediaControl running in background")
} else {
    let command = CommandLine.arguments[1]
    let arg = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil
    handleCommand(command: command, arg: arg)
}
