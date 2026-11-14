import Foundation

/// The control target of a browser media card, as sent to and from the
/// dashboard.
///
/// Format: `browserjs:<bundleID>[:id<tabID> | :w<window>t<tab>]` or
/// `browser:<bundleID>`. `browserjs` means the page answered the JavaScript
/// probe, so exact position and direct video control are available. The
/// suffix pins the exact tab: Chromium browsers by their stable tab id,
/// Safari (which has no tab id) by window/tab index.
public struct BrowserTarget: Equatable {
    public enum Pin: Equatable {
        case none
        case tabID(String)
        case index(window: Int, tab: Int)
    }

    public let bundleID: String
    public let jsCapable: Bool
    public let pin: Pin

    public init(bundleID: String, jsCapable: Bool, pin: Pin) {
        self.bundleID = bundleID
        self.jsCapable = jsCapable
        // Without a JS answer there is no tab to pin.
        self.pin = jsCapable ? pin : .none
    }

    /// Returns nil for targets that are not browser targets.
    public init?(parsing target: String) {
        let jsCapable: Bool
        let rest: Substring
        if target.hasPrefix("browserjs:") {
            jsCapable = true
            rest = target.dropFirst("browserjs:".count)
        } else if target.hasPrefix("browser:") {
            jsCapable = false
            rest = target.dropFirst("browser:".count)
        } else {
            return nil
        }

        // Bundle identifiers never contain a colon.
        let parts = rest.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let bundleID = String(parts[0])
        guard !bundleID.isEmpty else { return nil }

        var pin = Pin.none
        if parts.count == 2 {
            let suffix = parts[1]
            if suffix.hasPrefix("id"), suffix.count > 2 {
                pin = .tabID(String(suffix.dropFirst(2)))
            } else if suffix.hasPrefix("w"), let t = suffix.firstIndex(of: "t"),
                      let window = Int(suffix[suffix.index(after: suffix.startIndex)..<t]),
                      let tab = Int(suffix[suffix.index(after: t)...]),
                      window > 0, tab > 0 {
                pin = .index(window: window, tab: tab)
            }
        }
        self.init(bundleID: bundleID, jsCapable: jsCapable, pin: pin)
    }

    public var encoded: String {
        let prefix = jsCapable ? "browserjs:" : "browser:"
        switch pin {
        case .none:
            return prefix + bundleID
        case .tabID(let id):
            return "\(prefix)\(bundleID):id\(id)"
        case .index(let window, let tab):
            return "\(prefix)\(bundleID):w\(window)t\(tab)"
        }
    }
}
