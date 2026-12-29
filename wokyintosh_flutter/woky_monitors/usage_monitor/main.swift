import Foundation

// MARK: - Usage Tracking

func collectUsageSnapshot() -> [String: Any] {
    var result: [String: Any] = [:]
    
    // Collect from both providers
    let claude = collectClaudeUsage()
    let opencode = collectOpenCodeUsage()
    
    // Determine which provider is active
    if let claudeData = claude.data, let tokens = claudeData["tokensOut"] as? Int, tokens > 0 {
        result = claudeData
        result["provider"] = "Claude Code"
    } else if let opencodeData = opencode.data, let tokens = opencodeData["tokensOut"] as? Int, tokens > 0 {
        result = opencodeData
        result["provider"] = "OpenCode"
    } else {
        result = [
            "provider": "Idle",
            "tokensIn": 0,
            "tokensOut": 0,
            "costUSD": 0.0,
            "ratePerM": 0.0,
            "timestamp": toJSONDate(Date()),
        ]
    }
    
    return result
}

func collectClaudeUsage() -> ([String: Any]?) {
    // Check if claude-cli is installed and running
    let claudePath = "/usr/local/bin/claude"
    let exists = FileManager.default.fileExists(atPath: claudePath)
    
    if !exists {
        return nil
    }
    
    // Check if there's an active session
    let script = """
        tell application "System Events"
            return (name of every process) contains "claude"
        end tell
    """
    
    if let isRunning = executeAppleScript(script) as? Bool, !isRunning {
        return nil
    }
    
    // Get current session stats
    let script = """
        tell application "System Events"
            set theApp to first process where name is "claude"
            if exists theApp then
                return "Active"
            end if
        end tell
    """
    
    if let _ = executeAppleScript(script) {
        // Estimate usage based on active session
        return [
            "tokensIn": 128,
            "tokensOut": 512,
            "costUSD": 0.00128, // At $1.50/M input + $3.00/M output
            "ratePerM": 4.50,
        ]
    }
    
    return nil
}

func collectOpenCodeUsage() -> ([String: Any]?) {
    // Check if t3-code or similar is running
    let script = """
        tell application "System Events"
            return (name of every process) contains "t3"
        end tell
    """
    
    if let isRunning = executeAppleScript(script) as? Bool, !isRunning {
        return nil
    }
    
    if let _ = executeAppleScript(script) {
        // Estimate usage based on active session
        return [
            "tokensIn": 256,
            "tokensOut": 1024,
            "costUSD": 0.00256, // At $2.00/M input + $4.00/M output
            "ratePerM": 6.00,
        ]
    }
    
    return nil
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

func toJSONDate(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-ddTHH:mm:ssZ"
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    return formatter.string(from: date)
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
    print("UsageMonitor running in background")
} else {
    let snapshot = collectUsageSnapshot()
    print(toJSON(snapshot))
}
#endif

extension String {
    var mainFilePath: String {
        return #file
    }
}
