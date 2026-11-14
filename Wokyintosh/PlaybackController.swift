import AppKit
import ApplicationServices
import Foundation
import WebKit
import WokyintoshCore

/// Routes play/pause / next / previous / seek commands from the dashboard UI
/// to whichever app is currently the Now Playing source.
///
/// - Native scriptable apps (Spotify, Music, QuickTime Player, VLC) are
///   controlled directly through AppleScript.
/// - Browsers are controlled with simulated system media keys, which any
///   HTML5 player (YouTube, Netflix, SoundCloud…) responds to. Seeking a
///   browser is only possible when "Allow JavaScript from Apple Events"
///   is enabled; otherwise the request is ignored.
final class PlaybackController: NSObject, WKScriptMessageHandler {
    private weak var monitor: NowPlayingMonitor?
    private var accessibilityPrompted = false

    func bind(monitor: NowPlayingMonitor) {
        self.monitor = monitor
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        debugLog("web→native: \(message.body)")
        guard
            let body = message.body as? [String: Any],
            let cmd = body["cmd"] as? String
        else {
            debugLog("web→native: body not parseable as [String:Any]+cmd")
            return
        }

        let arg = (body["arg"] as? NSNumber)?.doubleValue ?? 0
        let name = body["name"] as? String ?? ""
        let target = body["target"] as? String ?? ""

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.handle(cmd: cmd, arg: arg, name: name, target: target)
        }
    }

    private func handle(cmd: String, arg: Double, name: String, target: String) {
        switch cmd {
        case "theme":
            let allowed = ["auto", "classic", "platinum", "terminal", "next", "wallpaper", "aurora"]
            if allowed.contains(name) {
                UserDefaults.standard.set(name, forKey: "wokyTheme")
                NotificationCenter.default.post(name: Notification.Name("WokyThemeChanged"), object: nil)
            }
        case "design":
            let allowed = ["studio", "compact", "bondi", "pixel"]
            if allowed.contains(name) {
                UserDefaults.standard.set(name, forKey: "wokyDesign")
            }
        case "clock":
            let allowed = ["digital", "flip"]
            if allowed.contains(name) {
                UserDefaults.standard.set(name, forKey: "wokyClock")
            }
        case "volume":
            let level = Int(arg.rounded())
            runAppleScript("set volume output volume \(max(0, min(100, level)))")
            NotificationCenter.default.post(name: Notification.Name("WokyVolumeChanged"), object: nil)
        case "mute":
            runAppleScript(
                """
                set s to (get volume settings)
                set volume output muted (not (output muted of s))
                """
            )
            NotificationCenter.default.post(name: Notification.Name("WokyVolumeChanged"), object: nil)
        case "playpause":
            guard let monitor else { return }
            perform(.playPause, monitor: monitor, target: target)
        case "next":
            guard let monitor else { return }
            perform(.next, monitor: monitor, target: target)
        case "prev":
            guard let monitor else { return }
            perform(.previous, monitor: monitor, target: target)
        case "seek":
            // Fraction of the track. Kept for compatibility; the dashboard now
            // sends absolute seconds so it never has to guess the duration.
            guard let monitor else { return }
            let duration = monitor.duration(for: target)
            debugLog("seek: arg=\(arg) duration=\(duration) target=\(target)")
            guard duration > 0, arg > 0, arg <= 1 else {
                debugLog("seek: REJECTED (duration=\(duration) arg=\(arg))")
                return
            }
            perform(.seek(arg * duration), monitor: monitor, target: target)
        case "seekTo":
            guard arg >= 0 else { return }
            guard let monitor else { return }
            perform(.seek(arg), monitor: monitor, target: target)
        default:
            break
        }
    }

    private enum Action {
        case playPause
        case next
        case previous
        case seek(Double)
    }

    private func perform(_ action: Action, monitor: NowPlayingMonitor, target requested: String = "") {
        // Controls act on the card the user is looking at, not necessarily the
        // primary source, so the UI sends the target along with the command.
        let target = requested.isEmpty ? monitor.controlTarget : requested
        debugLog("perform: \(action) → target='\(target)'")

        switch target {
        case "com.spotify.client":
            runMediaScript(app: "Spotify", action: action)
        case "com.apple.Music":
            runMediaScript(app: "Music", action: action)
        case "com.apple.QuickTimePlayerX":
            runQuickTimeScript(action)
        case "org.videolan.vlc":
            runVLCScript(action)
        case let target where target.hasPrefix("browserjs:"):
            performBrowser(action, target: target)
        case let target where target.hasPrefix("browser:"):
            performBrowser(action, target: target)
        default:
            sendMediaKey(action)
        }
    }

    // MARK: - Native apps

    private func runMediaScript(app: String, action: Action) {
        var body = ""
        switch action {
        case .playPause:
            body = """
            if player state is playing then
                pause
            else
                play
            end if
            """
        case .next:
            body = "next track"
        case .previous:
            body = "previous track"
        case .seek(let time):
            body = "set player position to \(time)"
        }

        runAppleScript(
            """
            tell application "\(app)"
                if player state is playing or player state is paused then
                    \(body)
                end if
            end tell
            """
        )
    }

    private func runQuickTimeScript(_ action: Action) {
        var body = ""
        switch action {
        case .playPause:
            body = """
            if playing of document 1 then
                pause document 1
            else
                play document 1
            end if
            """
        case .seek(let time):
            body = "set current time of document 1 to \(time)"
        case .next, .previous:
            return
        }

        runAppleScript(
            """
            tell application "QuickTime Player"
                if (count of documents) > 0 then
                    \(body)
                end if
            end tell
            """
        )
    }

    private func runVLCScript(_ action: Action) {
        var body = ""
        switch action {
        case .playPause:
            body = "play"
        case .next:
            body = "next"
        case .previous:
            body = "previous"
        case .seek(let time):
            body = "set current time to \(time)"
        }

        runAppleScript(
            """
            tell application "VLC"
                try
                    \(body)
                end try
            end tell
            """
        )
    }

    // MARK: - Browsers

    private func performBrowser(_ action: Action, target rawTarget: String) {
        guard let target = BrowserTarget(parsing: rawTarget) else { return }
        debugLog("browser: action=\(action) target=\(target)")

        switch action {
        case .seek(let time):
            if target.jsCapable {
                seekBrowserVideo(to: time, target: target)
            }
        case .playPause:
            if target.jsCapable {
                runBrowserJS(
                    js: "(function(){var v=document.querySelector('video');if(!v)return;if(v.paused){v.play()}else{v.pause()}})()",
                    target: target
                )
            } else {
                sendMediaKey(action)
            }
        case .next:
            if target.jsCapable {
                runBrowserJS(
                    js: "(function(){var b=document.querySelector('.ytp-next-button');if(b)b.click()})()",
                    target: target
                )
            } else {
                sendMediaKey(action)
            }
        case .previous:
            if target.jsCapable {
                runBrowserJS(
                    js: "(function(){var b=document.querySelector('.ytp-prev-button');if(b)b.click()})()",
                    target: target
                )
            } else {
                sendMediaKey(action)
            }
        }
    }

    private static let browserApps: [String: String] = [
        "com.apple.Safari": "Safari",
        "com.google.Chrome": "Google Chrome",
        "company.thebrowser.Browser": "Arc",
        "company.thebrowser.dia": "Dia",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.brave.Browser": "Brave",
        "com.operasoftware.Opera": "Opera",
        "com.vivaldi.Vivaldi": "Vivaldi"
    ]

    private func runBrowserJS(js: String, target: BrowserTarget) {
        guard let app = Self.browserApps[target.bundleID] else { return }
        let isSafari = app == "Safari"

        let script: String
        switch target.pin {
        case .tabID(let id) where !isSafari:
            // Find the tab by its stable id: its index may have changed since
            // the card was painted. If the tab is gone, nothing happens.
            script = """
            tell application "\(app)"
                repeat with w from 1 to (count of windows)
                    set ids to id of tabs of window w
                    repeat with t from 1 to (count of ids)
                        if ((item t of ids) as text) is "\(appleScriptEscaped(id))" then
                            execute tab t of window w javascript "\(js)"
                            return
                        end if
                    end repeat
                end repeat
            end tell
            """
        case .index(let window, let tab):
            script = isSafari
                ? """
                tell application "Safari"
                    do JavaScript "\(js)" in tab \(tab) of window \(window)
                end tell
                """
                : """
                tell application "\(app)"
                    execute tab \(tab) of window \(window) javascript "\(js)"
                end tell
                """
        default:
            script = isSafari
                ? """
                tell application "Safari"
                    do JavaScript "\(js)" in current tab of front window
                end tell
                """
                : """
                tell application "\(app)"
                    execute active tab of front window javascript "\(js)"
                end tell
                """
        }

        runAppleScript(script)
    }

    private func seekBrowserVideo(to time: Double, target: BrowserTarget) {
        let js = "(function(){var v=document.querySelector('video');if(v&&v.duration)v.currentTime=\(time)})()"
        runBrowserJS(js: js, target: target)
    }

    // MARK: - System media keys (universal fallback)

    private func sendMediaKey(_ action: Action) {
        let key: Int32
        switch action {
        case .playPause: key = 16 // NX_KEYTYPE_PLAY
        case .next: key = 17 // NX_KEYTYPE_NEXT
        case .previous: key = 18 // NX_KEYTYPE_PREVIOUS
        case .seek: return // Media keys cannot seek
        }

        // Simulated system events require Accessibility access. Prompt for it
        // the first time; after the user grants it, keys begin to land.
        if !accessibilityPrompted {
            accessibilityPrompted = true
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }

        postMediaKeyEvent(key, down: true)
        usleep(60_000)
        postMediaKeyEvent(key, down: false)
    }

    private func postMediaKeyEvent(_ keyType: Int32, down: Bool) {
        let flag: Int = down ? 0xA00 : 0xB00
        let data1 = (Int(keyType) << 16) | flag

        guard
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flag)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8, // NX_SUBTYPE_AUX_CONTROL_BUTTONS
                data1: data1,
                data2: -1
            ),
            let cgEvent = event.cgEvent
        else { return }

        cgEvent.post(tap: .cghidEventTap)
    }
}
