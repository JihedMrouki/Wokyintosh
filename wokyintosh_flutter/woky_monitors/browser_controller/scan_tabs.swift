import Foundation

// MARK: - Browser Tab Scanning

func scanAllTabs() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Scan Chrome, Safari, and Firefox
    let chromeTabs = scanChromeTabs()
    let safariTabs = scanSafariTabs()
    let firefoxTabs = scanFirefoxTabs()
    
    // Combine all tabs
    var allTabs: [[String: Any]] = []
    
    allTabs.append(contentsOf: chromeTabs)
    allTabs.append(contentsOf: safariTabs)
    allTabs.append(contentsOf: firefoxTabs)
    
    // Sort by last accessed
    allTabs.sort { $0["lastAccessed"] as? Int > $1["lastAccessed"] as? Int }
    
    result["tabs"] = allTabs
    result["timestamp"] = Date().toIso8601String()
    
    return result
}

func scanChromeTabs() -> [[String: Any]] {
    var tabs: [[String: Any]] = []
    
    let script = """
        tell application "Google Chrome"
            set tabList to tabs of window 1
            set result to {}
            repeat with aTab in tabList
                set tabInfo to {
                    id: id of aTab,
                    title: name of aTab,
                    url: URL of aTab,
                    index: index of aTab
                }
                set end of result to result & {tabInfo}
            end repeat
            return result
        end tell
    """
    
    if let data = executeAppleScript(script) as? [[String: Any]] {
        for (i, tab) in data.enumerated() {
            tab["source"] = "Chrome"
            tab["lastAccessed"] = Int(Date().timeIntervalSince1970)
        }
        return data
    }
    
    return []
}

func scanSafariTabs() -> [[String: Any]] {
    var tabs: [[String: Any]] = []
    
    let script = """
        tell application "Safari"
            set frontWindow to front window
            if exists frontWindow then
                set tabList to tabs of frontWindow
                set result to {}
                repeat with aTab in tabList
                    set tabInfo to {
                        id: id of aTab,
                        title: name of aTab,
                        url: URL of aTab,
                        index: index of aTab
                    }
                    set end of result to result & {tabInfo}
                end repeat
                return result
            end if
        end tell
    """
    
    if let data = executeAppleScript(script) as? [[String: Any]] {
        for (i, tab) in data.enumerated() {
            tab["source"] = "Safari"
            tab["lastAccessed"] = Int(Date().timeIntervalSince1970)
        }
        return data
    }
    
    return []
}

func scanFirefoxTabs() -> [[String: Any]] {
    var tabs: [[String: Any]] = []
    
    let script = """
        tell application "Firefox"
            set tabList to tabs of window 1
            set result to {}
            repeat with aTab in tabList
                set tabInfo to {
                    id: id of aTab,
                    title: name of aTab,
                    url: URL of aTab,
                    index: index of aTab
                }
                set end of result to result & {tabInfo}
            end repeat
            return result
        end tell
    """
    
    if let data = executeAppleScript(script) as? [[String: Any]] {
        for (i, tab) in data.enumerated() {
            tab["source"] = "Firefox"
            tab["lastAccessed"] = Int(Date().timeIntervalSince1970)
        }
        return data
    }
    
    return []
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

func toJSON(_ data: [String: Any]) -> String {
    guard let jsonData = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]),
          let jsonString = String(data: jsonData, encoding: .utf8) else {
        return "{}"
    }
    return jsonString
}

// MARK: - Entry Point

#if !SWIFT_PACKAGE
if #file != mainFilePath {
    print("BrowserTabScanner running in background")
} else {
    let tabs = scanAllTabs()
    print(toJSON(tabs))
}
#endif
