import Foundation

// MARK: - Execute JavaScript in Browser

func executeJavaScript(tabId: String, js: String) -> Bool {
    // Use JavaScriptCore via AppleScript for Safari
    // For Chrome, we'd need a content script or extension
    
    let script = """
        tell application "Safari"
            activate
            set frontWindow to front window
            if exists frontWindow then
                set frontTab to front tab of frontWindow
                if exists frontTab then
                    set result to execute JavaScript "\(js)" in frontTab
                    return result
                end if
            end if
        end tell
    """
    
    if let result = executeAppleScript(script) as? Bool {
        return result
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
    print("BrowserJavaScriptExecutor running in background")
} else {
    let tabId = CommandLine.arguments[1]
    let js = CommandLine.arguments[2]
    let result = executeJavaScript(tabId: tabId, js: js)
    print(result)
}
