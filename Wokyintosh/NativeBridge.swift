import Foundation
import WebKit

final class NativeBridge: NSObject, WKScriptMessageHandler {
    private weak var webView: WKWebView?
    private let systemMonitor = SystemMonitor()
    private let nowPlaying = NowPlayingMonitor()
    private let playback = PlaybackController()
    private let usage = UsageMonitor()
    private let weather = WeatherService()

    private var systemTimer: Timer?
    private var mediaTimer: Timer?
    private var usageTimer: Timer?
    private var weatherTimer: Timer?
    private var wallpaperTimer: Timer?
    private var volumeTimer: Timer?
    private var themeObserver: NSObjectProtocol?
    private var volumeObserver: NSObjectProtocol?
    private var weatherInFlight = false
    private let wallpaperTheme = WallpaperTheme()

    struct VolumeData: Codable {
        let volume: Int
        let muted: Bool
    }

    struct MediaList: Codable {
        let items: [NowPlayingData]
    }

    init(configuration: WKWebViewConfiguration) {
        super.init()
        playback.bind(monitor: nowPlaying)
        configuration.userContentController.add(self, name: "woky")
        themeObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("WokyThemeChanged"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.pushWallpaperPaletteIfNeeded()
        }
        volumeObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("WokyVolumeChanged"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.pushVolume()
            }
        }
    }

    deinit {
        for observer in [themeObserver, volumeObserver] {
            if let observer {
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }

    func attach(webView: WKWebView) {
        self.webView = webView
    }

    func start() {
        let savedTheme = UserDefaults.standard.string(forKey: "wokyTheme") ?? "auto"
        send(function: "window.WokyintoshNative.applyTheme", payload: savedTheme)
        let savedDesign = UserDefaults.standard.string(forKey: "wokyDesign") ?? "studio"
        send(function: "window.WokyintoshNative.applyDesign", payload: savedDesign)
        let savedClock = UserDefaults.standard.string(forKey: "wokyClock") ?? "digital"
        send(function: "window.WokyintoshNative.applyClock", payload: savedClock)

        pushSystem()
        pushMedia()
        pushUsage()
        pushWeather()

        systemTimer = Timer.scheduledTimer(withTimeInterval: 2.2, repeats: true) { [weak self] _ in
            self?.pushSystem()
        }
        mediaTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: true) { [weak self] _ in
            self?.pushMedia()
        }
        usageTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.pushUsage()
        }
        weatherTimer = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            self?.pushWeather()
        }
        wallpaperTimer = Timer.scheduledTimer(withTimeInterval: 90, repeats: true) { [weak self] _ in
            self?.pushWallpaperPaletteIfNeeded()
        }
        volumeTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            self?.pushVolume()
        }

        for timer in [systemTimer, mediaTimer, usageTimer, weatherTimer, wallpaperTimer, volumeTimer] {
            if let timer {
                RunLoop.main.add(timer, forMode: .common)
            }
        }

        pushWallpaperPaletteIfNeeded()
        pushVolume()
    }

    func stop() {
        for timer in [systemTimer, mediaTimer, usageTimer, weatherTimer, wallpaperTimer, volumeTimer] {
            timer?.invalidate()
        }
    }

    private var isWallpaperThemeActive: Bool {
        (UserDefaults.standard.string(forKey: "wokyTheme") ?? "auto") == "wallpaper"
    }

    private func pushWallpaperPaletteIfNeeded() {
        guard isWallpaperThemeActive else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self, self.isWallpaperThemeActive else { return }
            let palette = self.wallpaperTheme.palette()
            self.send(function: "window.WokyintoshNative.updateWallpaperTheme", payload: palette)
        }
    }

    private func pushVolume() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard
                let result = runAppleScript(
                    """
                    set s to (get volume settings)
                    return (output volume of s as text) & "|" & ((output muted of s) as text)
                    """
                )
            else { return }

            let parts = result.components(separatedBy: "|")
            guard
                parts.count == 2,
                let level = Int(parts[0].trimmingCharacters(in: .whitespaces))
            else { return }

            let data = VolumeData(volume: level, muted: parts[1].contains("true"))
            self?.send(function: "window.WokyintoshNative.updateVolume", payload: data)
        }
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        playback.userContentController(userContentController, didReceive: message)
    }

    private func pushSystem() {
        let data = systemMonitor.snapshot()
        send(function: "window.WokyintoshNative.updateSystem", payload: data)
    }

    private func pushMedia() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let items = self.nowPlaying.roster()
            self.send(
                function: "window.WokyintoshNative.updateMedia",
                payload: MediaList(items: items)
            )
        }
    }

    private func pushUsage() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let snapshot = self.usage.snapshot()
            self.send(function: "window.WokyintoshNative.updateUsage", payload: snapshot)
        }
    }

    private func pushWeather() {
        guard !weatherInFlight else { return }
        weatherInFlight = true
        weather.current { [weak self] data in
            guard let self else { return }
            self.weatherInFlight = false
            self.send(function: "window.WokyintoshNative.updateWeather", payload: data)
        }
    }

    private func send<T: Encodable>(function: String, payload: T) {
        guard let json = encode(payload) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript("\(function)(\(json));", completionHandler: nil)
        }
    }

    private func encode<T: Encodable>(_ value: T) -> String? {
        let encoder = JSONEncoder()
        guard
            let data = try? encoder.encode(value),
            let string = String(data: data, encoding: .utf8)
        else {
            debugLog("encode failed for \(T.self)")
            return nil
        }
        return string
    }
}
