import Foundation
import AudioToolbox
import CoreAudio
import CoreMIDI

// Helper extension
extension String {
    var mainFilePath: String { return #file }
}

func toJSON(_ data: [String: Any]) -> String {
    guard let jsonData = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]),
          let jsonString = String(data: jsonData, encoding: .utf8) else {
        return "{}"
    }
    return jsonString
}

func collectVolumeData() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Get output level from AudioHDFramework if available
    if let output = getOutputLevel() {
        result["outputLevel"] = output
    } else {
        result["outputLevel"] = 0.5 // Default
    }
    
    // Check if muted
    let isMuted = isMuted()
    result["isMuted"] = isMuted
    result["timestamp"] = Date().toIso8601String()
    
    return result
}

func getOutputLevel() -> Double? {
    // Get the current output volume from the system
    var outputLevel: Double = 0.5
    
    // Try to get from AudioHardware
    var outputVolume = AVBObjectVolume()
    outputVolume.objectVolume = 1.0
    
    let error = AudioOutputUnitGetProperty(
        outputUnit,
        kAudioDeviceProperty_CurrentHardwareVolume,
        kAudioDevicePropertyScopeOutput,
        kAudioUnitPropertyDeviceProperty,
        &outputVolume,
        UInt32(MemoryLayout<AVBObjectVolume>.stride)
    )
    
    if error == kAudioHardwareNoError {
        outputLevel = outputVolume.objectVolume
    }
    
    return outputLevel
}

func isMuted() -> Bool {
    // Check if output is muted
    var isMuted = false
    
    let error = AudioOutputUnitGetProperty(
        outputUnit,
        kAudioUnitProperty_Mute,
        kAudioUnitPropertyScopeOutput,
        kAudioUnitPropertyDeviceProperty,
        &isMuted,
        UInt32(MemoryLayout<Bool>.stride)
    )
    
    if error != kAudioHardwareNoError {
        // Fallback: check from system preferences
        isMuted = checkSystemMuteStatus()
    }
    
    return isMuted
}

func checkSystemMuteStatus() -> Bool {
    // Use AppleScript to check system mute status
    let script = """
        tell application "System Events"
            return (name of every process) contains "SystemUIServer"
        end tell
    """
    
    if let _ = executeAppleScript(script) {
        // SystemUIServer is running, check its volume control
        // This is a simplified check
        return false
    }
    
    return false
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

// MARK: - Volume Monitoring

func collectVolumeData() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Get output level from AudioHDFramework if available
    if let output = getOutputLevel() {
        result["outputLevel"] = output
    } else {
        result["outputLevel"] = 0.5 // Default
    }
    
    // Check if muted
    let isMuted = isMuted()
    result["isMuted"] = isMuted
    result["timestamp"] = Date().toIso8601String()
    
    return result
}

func getOutputLevel() -> Double? {
    // Get the current output volume from the system
    var outputLevel: Double = 0.5
    
    // Try to get from AudioHardware
    var outputVolume = AVBObjectVolume()
    outputVolume.objectVolume = 1.0
    
    let error = AudioOutputUnitGetProperty(
        outputUnit,
        kAudioDeviceProperty_CurrentHardwareVolume,
        kAudioDevicePropertyScopeOutput,
        kAudioUnitPropertyDeviceProperty,
        &outputVolume,
        UInt32(MemoryLayout<AVBObjectVolume>.stride)
    )
    
    if error == kAudioHardwareNoError {
        outputLevel = outputVolume.objectVolume
    }
    
    return outputLevel
}

func isMuted() -> Bool {
    // Check if output is muted
    var isMuted = false
    
    let error = AudioOutputUnitGetProperty(
        outputUnit,
        kAudioUnitProperty_Mute,
        kAudioUnitPropertyScopeOutput,
        kAudioUnitPropertyDeviceProperty,
        &isMuted,
        UInt32(MemoryLayout<Bool>.stride)
    )
    
    if error != kAudioHardwareNoError {
        // Fallback: check from system preferences
        isMuted = checkSystemMuteStatus()
    }
    
    return isMuted
}

func checkSystemMuteStatus() -> Bool {
    // Use AppleScript to check system mute status
    let script = """
        tell application "System Events"
            return (name of every process) contains "SystemUIServer"
        end tell
    """
    
    if let _ = executeAppleScript(script) {
        // SystemUIServer is running, check its volume control
        // This is a simplified check
        return false
    }
    
    return false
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

// MARK: - Entry Point

if #file != mainFilePath {
    print("VolumeMonitor running in background")
} else {
    let data = collectVolumeData()
    print(data.toJSON())
}
