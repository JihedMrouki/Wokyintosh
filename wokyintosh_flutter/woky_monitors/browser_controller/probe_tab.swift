import Foundation

// MARK: - Tab Probe

func probeTab(tabId: String, url: String) -> Bool {
    let script = """
        tell application "System Events"
            repeat with appName in {"Google Chrome", "Safari", "Firefox"}
                try
                    tell application appName
                        set found to false
                        repeat with window in windows
                            if name of window contains "\(tabId)" then
                                set found to true
                                exit repeat
                            end repeat
                        end repeat
                        if not found then
                            activate
                            return false
                        end if
                    end tell
                end try
            end repeat
            return true
        end tell
    """
    
    if let _ = executeAppleScript(script) {
        return true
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
    print("BrowserTabProbe running in background")
} else {
    let tabId = CommandLine.arguments[1]
    let url = CommandLine.arguments[2]
    let result = probeTab(tabId: tabId, url: url)
    print(result)
}
