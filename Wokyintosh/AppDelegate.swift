import Cocoa
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var bridge: NativeBridge!

    func applicationDidFinishLaunching(_ notification: Notification) {
        migrateSettingsFromOriginalBundle()
        buildMainMenu()

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()

        bridge = NativeBridge(configuration: configuration)

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]
        bridge.attach(webView: webView)

        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            showFatal("No display is available.")
            return
        }

        let visible = screen.visibleFrame
        let width = min(1180.0, visible.width * 0.88)
        let height = min(664.0, visible.height * 0.84)
        let frame = NSRect(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2,
            width: width,
            height: height
        )

        window = NSWindow(
            contentRect: frame,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false,
            screen: screen
        )

        window.title = "Wokyintosh"
        window.isReleasedWhenClosed = false
        window.backgroundColor = NSColor(
            calibratedRed: 0.87,
            green: 0.84,
            blue: 0.77,
            alpha: 1.0
        )
        window.contentView = webView
        window.level = .normal
        window.collectionBehavior = [.moveToActiveSpace]

        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()

        guard
            let resourcesURL = Bundle.main.resourceURL,
            let indexURL = Bundle.main.url(
                forResource: "index",
                withExtension: "html",
                subdirectory: "Resources"
            )
        else {
            showFatal("Wokyintosh resources are missing.")
            return
        }

        webView.loadFileURL(indexURL, allowingReadAccessTo: resourcesURL)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        bridge?.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        bridge?.stop()
        if #available(macOS 14.2, *) {
            AudioTapMonitor.shared.stop()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    /// The app used to ship as com.salarfarahani.wokyintosh. Carry the saved
    /// dashboard choices over once, so the new bundle id does not reset them.
    private func migrateSettingsFromOriginalBundle() {
        let defaults = UserDefaults.standard
        let migratedKey = "migratedFromOriginalBundle"
        guard !defaults.bool(forKey: migratedKey) else { return }
        defaults.set(true, forKey: migratedKey)

        guard let original = UserDefaults(suiteName: "com.salarfarahani.wokyintosh") else { return }
        for key in ["wokyTheme", "wokyDesign", "wokyClock"] where defaults.object(forKey: key) == nil {
            if let value = original.string(forKey: key) {
                defaults.set(value, forKey: key)
            }
        }
    }

    private func showFatal(_ message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Wokyintosh"
            alert.informativeText = message
            alert.alertStyle = .critical
            alert.runModal()
        }
    }

    private func buildMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(
            NSMenuItem(
                title: "Quit Wokyintosh",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        appMenuItem.submenu = appMenu
        NSApp.mainMenu = mainMenu
    }
}
