import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/woky_models.dart';

/// Central bridge for all platform channels
class WokyBridge {
  static final WokyBridge _instance = WokyBridge._internal();
  factory WokyBridge() => _instance;
  WokyBridge._internal();

  final Map<String, StreamController> _controllers = {};
  final Map<String, Timer> _pollingTimers = {};

  /// Subscribes to updates from a given channel
  Stream<T?> subscribe<T>(String channel, {T? Function(T?)? onData}) {
    if (!_controllers.containsKey(channel)) {
      _controllers[channel] = StreamController<T?>.broadcast();
    }
    final controller = _controllers[channel]!;

    if (onData != null) {
      controller.stream.listen((dynamic data) {
        if (data != null) {
          onData(data as T?);
        }
      });
    }

    // Return the controller's stream directly for use in this class
    return controller.stream;
  }

  /// Stops polling for a channel
  void stopPolling(String channel) {
    _pollingTimers[channel]?.cancel();
    _pollingTimers.remove(channel);
  }

  /// Starts polling for a channel
  void startPolling(String channel, void Function() pollFn, {int intervalMs = 2000}) {
    if (_pollingTimers.containsKey(channel)) return;

    _pollingTimers[channel] = Timer.periodic(Duration(milliseconds: intervalMs), (_) {
      try {
        pollFn();
      } catch (e) {
        print('[WokyBridge] Error polling $channel: $e');
      }
    });
  }

  /// Gracefully shuts down all polling timers
  void dispose() {
    for (final timer in _pollingTimers.values) {
      timer.cancel();
    }
    _pollingTimers.clear();
    for (final controller in _controllers.values) {
      controller.close();
    }
    _controllers.clear();
  }
}

/// System monitor platform channel
class SystemMonitor {
  static WokyBridge _getBridge() => WokyBridge();

  static const String _channelName = 'woky.system_monitor';

  static Stream<SystemSnapshot?> get snapshotStream =>
      _getBridge().subscribe<SystemSnapshot>(_channelName);

  static void start() {
    _getBridge().startPolling(
      _channelName,
      _pollSnapshot,
      intervalMs: 2000,
    );
  }

  static void stop() => _getBridge().stopPolling(_channelName);

  static void _pollSnapshot() {
    final snapshot = _pollSnapshotNative();
    _getBridge().subscribe<SystemSnapshot?>(_channelName).add(snapshot);
  }

  static SystemSnapshot _pollSnapshotNative() {
    try {
      final result = Platform.isMacOS
          ? _callNativePoll()
          : SystemSnapshot.zero();
      return result as SystemSnapshot;
    } catch (e) {
      print('[SystemMonitor] Error: $e');
      return SystemSnapshot.zero();
    }
  }

  static Future<SystemSnapshot> _callNativePoll() async {
    if (!Platform.isMacOS) return SystemSnapshot.zero();

    try {
      final projectRoot = '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter';
      final swiftPath = '$projectRoot/woky_monitors/system_monitor/main.swift';
      
      final result = await Process.run('swift', [
        '-c',
        swiftPath,
      ]);

      if (result.exitCode != 0) {
        print('[SystemMonitor] Native error: ${result.stderr}');
        return SystemSnapshot.zero();
      }

      final data = jsonDecode(result.stdout.toString()) as Map;
      return SystemSnapshot(
        cpuLoad: (data['cpuLoad'] as num).toDouble(),
        cpuUtilization: (data['cpuUtilization'] as num).toDouble(),
        memoryAvailable: (data['memoryAvailable'] as num).toInt(),
        memoryTotal: (data['memoryTotal'] as num).toInt(),
        diskUsedPercent: (data['diskUsedPercent'] as num).toDouble(),
        diskUsageByPartition: (data['diskUsageByPartition'] as Map)
            .map((k, v) => MapEntry(k, (v as num).toDouble())),
        networkRxRate: (data['networkRxRate'] as num).toDouble(),
        networkTxRate: (data['networkTxRate'] as num).toDouble(),
        timestamp: DateTime.now(),
      ) as SystemSnapshot;
    } catch (e) {
      print('[SystemMonitor] Parse error: $e');
      return SystemSnapshot.zero();
    }
  }
}

/// Media monitor platform channel
class MediaMonitor {
  static WokyBridge _getBridge() => WokyBridge();

  static const String _channelName = 'woky.media_monitor';

  static Stream<NowPlayingData?> get nowPlayingStream =>
      _getBridge().subscribe<NowPlayingData>(_channelName);

  static Stream<Map<String, dynamic>?> get rosterStream =>
      _getBridge().subscribe<Map<String, dynamic>>(_channelName,
          onData: (data) => print('[MediaMonitor] Roster: $data'));

  static void start() {
    _getBridge().startPolling(_channelName, _pollNowPlaying, intervalMs: 1800);
    _getBridge().startPolling(_channelName, _pollRoster, intervalMs: 30000);
  }

  static void stop() {
    _getBridge().stopPolling(_channelName);
  }

  static void _pollNowPlaying() {
    final data = _pollNowPlayingNative();
    _getBridge().subscribe<NowPlayingData?>(_channelName).add(data);
  }

  static NowPlayingData _pollNowPlayingNative() {
    try {
      final result = Platform.isMacOS
          ? _callNativePoll()
          : NowPlayingData(timestamp: DateTime.now());
      return result as NowPlayingData;
    } catch (e) {
      print('[MediaMonitor] Error: $e');
      return NowPlayingData(timestamp: DateTime.now());
    }
  }

  static Future<NowPlayingData> _callNativePoll() async {
    if (!Platform.isMacOS) return NowPlayingData(timestamp: DateTime.now());

    try {
      final projectRoot = '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter';
      final swiftPath = '$projectRoot/woky_monitors/media_monitor/main.swift';
      
      final result = await Process.run('swift', [
        '-c',
        swiftPath,
      ]);

      if (result.exitCode != 0) {
        print('[MediaMonitor] Native error: ${result.stderr}');
        return NowPlayingData(timestamp: DateTime.now());
      }

      final data = jsonDecode(result.stdout.toString()) as Map;
      return NowPlayingData(
        artist: data['artist']?.toString(),
        title: data['title']?.toString(),
        album: data['album']?.toString(),
        coverArtUrl: data['coverArtUrl']?.toString(),
        app: data['app']?.toString(),
        browserTabId: data['browserTabId']?.toString(),
        browserUrl: data['browserUrl']?.toString(),
        thumbnailUrl: data['thumbnailUrl']?.toString(),
        playbackState: data['playbackState']?.toString(),
        progress: (data['progress'] as num?)?.toDouble(),
        duration: (data['duration'] as num?)?.toDouble(),
        timestamp: DateTime.now(),
      ) as NowPlayingData;
    } catch (e) {
      print('[MediaMonitor] Parse error: $e');
      return NowPlayingData(timestamp: DateTime.now());
    }
  }

  static void _pollRoster() {
    final roster = _pollRosterNative();
    _getBridge().subscribe<Map<String, dynamic>?>(_channelName).add(roster);
  }

  static Map<String, dynamic> _pollRosterNative() {
    try {
      final result = Platform.isMacOS
          ? _callNativeRoster()
          : {'timestamp': DateTime.now().toIso8601String()};
      return result as Map<String, dynamic>;
    } catch (e) {
      print('[MediaMonitor] Roster error: $e');
      return {'timestamp': DateTime.now().toIso8601String()};
    }
  }

  static Future<Map<String, dynamic>> _callNativeRoster() async {
    if (!Platform.isMacOS) return {'timestamp': DateTime.now().toIso8601String()};

    try {
      final projectRoot = '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter';
      final swiftPath = '$projectRoot/woky_monitors/media_monitor/roster.swift';
      
      final result = await Process.run('swift', [
        '-c',
        swiftPath,
      ]);

      if (result.exitCode != 0) {
        print('[MediaMonitor] Roster native error: ${result.stderr}');
        return {'timestamp': DateTime.now().toIso8601String()};
      }

      return jsonDecode(result.stdout.toString()) as Map<String, dynamic>;
    } catch (e) {
      print('[MediaMonitor] Roster parse error: $e');
      return {'timestamp': DateTime.now().toIso8601String()};
    }
  }
}

/// Media control commands
class MediaControl {
  static const String _channelName = 'woky.media_control';

  static Future<void> playPause() async {
    _executeCommand('playpause');
  }

  static Future<void> next() async {
    _executeCommand('next');
  }

  static Future<void> previous() async {
    _executeCommand('previous');
  }

  static Future<void> seek(double position) async {
    _executeCommand('seek', position);
  }

  static Future<void> _executeCommand(String cmd, [dynamic arg]) async {
    try {
      final result = await Process.run('swift', [
        '-c',
        '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter/woky_monitors/media_control/main.swift',
        cmd,
        if (arg != null) arg.toString(),
      ]);

      if (result.exitCode != 0) {
        print('[MediaControl] Error: ${result.stderr}');
      }
    } catch (e) {
      print('[MediaControl] Exception: $e');
    }
  }
}

/// Usage monitor platform channel
class UsageMonitor {
  static WokyBridge _getBridge() => WokyBridge();

  static const String _channelName = 'woky.usage_monitor';

  static Stream<UsageSnapshot?> get snapshotStream =>
      _getBridge().subscribe<UsageSnapshot>(_channelName);

  static void start() {
    _getBridge().startPolling(_channelName, _pollSnapshot, intervalMs: 30000);
  }

  static void stop() => _getBridge().stopPolling(_channelName);

  static void _pollSnapshot() {
    final snapshot = _pollSnapshotNative();
    _getBridge().subscribe<UsageSnapshot?>(_channelName).add(snapshot);
  }

  static UsageSnapshot _pollSnapshotNative() {
    try {
      final result = Platform.isMacOS
          ? _callNativePoll()
          : UsageSnapshot(
              provider: 'unknown',
              tokensIn: 0,
              tokensOut: 0,
              costUSD: 0.0,
              ratePerM: 0.0,
              timestamp: DateTime.now(),
            );
      return result as UsageSnapshot;
    } catch (e) {
      print('[UsageMonitor] Error: $e');
      return UsageSnapshot(
        provider: 'unknown',
        tokensIn: 0,
        tokensOut: 0,
        costUSD: 0.0,
        ratePerM: 0.0,
        timestamp: DateTime.now(),
      );
    }
  }

  static Future<UsageSnapshot> _callNativePoll() async {
    if (!Platform.isMacOS) {
      return UsageSnapshot(
        provider: 'unknown',
        tokensIn: 0,
        tokensOut: 0,
        costUSD: 0.0,
        ratePerM: 0.0,
        timestamp: DateTime.now(),
      );
    }

    try {
      final projectRoot = '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter';
      final swiftPath = '$projectRoot/woky_monitors/usage_monitor/main.swift';
      
      final result = await Process.run('swift', [
        '-c',
        swiftPath,
      ]);

      if (result.exitCode != 0) {
        print('[UsageMonitor] Native error: ${result.stderr}');
        return UsageSnapshot(
          provider: 'unknown',
          tokensIn: 0,
          tokensOut: 0,
          costUSD: 0.0,
          ratePerM: 0.0,
          timestamp: DateTime.now(),
        );
      }

      final data = jsonDecode(result.stdout.toString()) as Map;
      return UsageSnapshot(
        provider: data['provider']?.toString() ?? 'unknown',
        tokensIn: (data['tokensIn'] as num).toInt(),
        tokensOut: (data['tokensOut'] as num).toInt(),
        costUSD: (data['costUSD'] as num).toDouble(),
        ratePerM: (data['ratePerM'] as num).toDouble(),
        timestamp: DateTime.now(),
      ) as UsageSnapshot;
    } catch (e) {
      print('[UsageMonitor] Parse error: $e');
      return UsageSnapshot(
        provider: 'unknown',
        tokensIn: 0,
        tokensOut: 0,
        costUSD: 0.0,
        ratePerM: 0.0,
        timestamp: DateTime.now(),
      );
    }
  }
}

/// Wallpaper theme platform channel
class WallpaperTheme {
  static WokyBridge _getBridge() => WokyBridge();

  static const String _channelName = 'woky.wallpaper_theme';

  static Stream<WallpaperPalette?> get paletteStream =>
      _getBridge().subscribe<WallpaperPalette>(_channelName);

  static void start() {
    _getBridge().startPolling(_channelName, _pollPalette, intervalMs: 90000);
  }

  static void stop() => _getBridge().stopPolling(_channelName);

  static void _pollPalette() {
    final palette = _pollPaletteNative();
    _getBridge().subscribe<WallpaperPalette>(_channelName).add(palette);
  }

  static WallpaperPalette _pollPaletteNative() {
    try {
      final result = Platform.isMacOS
          ? _callNativePoll()
          : WallpaperPalette(
              dominantColors: [0.5, 0.5, 0.5],
              colorFrequencies: {},
              temperature: 'neutral',
              timestamp: DateTime.now(),
            );
      return result;
    } catch (e) {
      print('[WallpaperTheme] Error: $e');
      return WallpaperPalette(
        dominantColors: [0.5, 0.5, 0.5],
        colorFrequencies: {},
        temperature: 'neutral',
        timestamp: DateTime.now(),
      );
    }
  }

  static Future<WallpaperPalette> _callNativePoll() async {
    if (!Platform.isMacOS) {
      return WallpaperPalette(
        dominantColors: [0.5, 0.5, 0.5],
        colorFrequencies: {},
        temperature: 'neutral',
        timestamp: DateTime.now(),
      );
    }

    try {
      final projectRoot = '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter';
      final swiftPath = '$projectRoot/woky_monitors/wallpaper_theme/main.swift';
      
      final result = await Process.run('swift', [
        '-c',
        swiftPath,
      ]);

      if (result.exitCode != 0) {
        print('[WallpaperTheme] Native error: ${result.stderr}');
        return WallpaperPalette(
          dominantColors: [0.5, 0.5, 0.5],
          colorFrequencies: {},
          temperature: 'neutral',
          timestamp: DateTime.now(),
        );
      }

      final data = jsonDecode(result.stdout.toString()) as Map;
      return WallpaperPalette(
        dominantColors: (data['dominantColors'] as List)
            .map((c) => (c as num).toDouble())
            .toList(),
        colorFrequencies: (data['colorFrequencies'] as Map)
            .map((k, v) => MapEntry(k, (v as num).toInt())),
        temperature: data['temperature']?.toString() ?? 'neutral',
        timestamp: DateTime.now(),
      );
    } catch (e) {
      print('[WallpaperTheme] Parse error: $e');
      return WallpaperPalette(
        dominantColors: [0.5, 0.5, 0.5],
        colorFrequencies: {},
        temperature: 'neutral',
        timestamp: DateTime.now(),
      );
    }
  }
}

/// Weather service platform channel
class WeatherService {
  static WokyBridge _getBridge() => WokyBridge();

  static const String _channelName = 'woky.weather';

  static Stream<WeatherData?> get dataStream =>
      _getBridge().subscribe<WeatherData>(_channelName);

  static Future<void> refresh() async {
    _executeCommand();
  }

  static void start() {
    _getBridge().startPolling(_channelName, _pollData, intervalMs: 300000);
  }

  static void stop() => _getBridge().stopPolling(_channelName);

  static void _pollData() {
    final data = _pollDataNative();
    _getBridge().subscribe<WeatherData>(_channelName).add(data);
  }

  static WeatherData _pollDataNative() {
    try {
      final result = Platform.isMacOS
          ? _callNativePoll()
          : WeatherData(
              location: 'Unknown',
              temperatureC: 0.0,
              temperatureF: 32.0,
              condition: 'unknown',
              humidity: 0.0,
              windSpeedKmh: 0.0,
              timestamp: DateTime.now(),
            );
      return result;
    } catch (e) {
      print('[WeatherService] Error: $e');
      return WeatherData(
        location: 'Unknown',
        temperatureC: 0.0,
        temperatureF: 32.0,
        condition: 'unknown',
        humidity: 0.0,
        windSpeedKmh: 0.0,
        timestamp: DateTime.now(),
      );
    }
  }

  static Future<WeatherData> _callNativePoll() async {
    if (!Platform.isMacOS) {
      return WeatherData(
        location: 'Unknown',
        temperatureC: 0.0,
        temperatureF: 32.0,
        condition: 'unknown',
        humidity: 0.0,
        windSpeedKmh: 0.0,
        timestamp: DateTime.now(),
      );
    }

    try {
      final projectRoot = '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter';
      final swiftPath = '$projectRoot/woky_monitors/weather_service/main.swift';
      
      final result = await Process.run('swift', [
        '-c',
        swiftPath,
      ]);

      if (result.exitCode != 0) {
        print('[WeatherService] Native error: ${result.stderr}');
        return WeatherData(
          location: 'Unknown',
          temperatureC: 0.0,
          temperatureF: 32.0,
          condition: 'unknown',
          humidity: 0.0,
          windSpeedKmh: 0.0,
          timestamp: DateTime.now(),
        );
      }

      final data = jsonDecode(result.stdout.toString()) as Map;
      return WeatherData(
        location: data['location']?.toString() ?? 'Unknown',
        temperatureC: (data['temperatureC'] as num).toDouble(),
        temperatureF: (data['temperatureF'] as num).toDouble(),
        condition: data['condition']?.toString() ?? 'unknown',
        humidity: (data['humidity'] as num).toDouble(),
        windSpeedKmh: (data['windSpeedKmh'] as num).toDouble(),
        timestamp: DateTime.now(),
      );
    } catch (e) {
      print('[WeatherService] Parse error: $e');
      return WeatherData(
        location: 'Unknown',
        temperatureC: 0.0,
        temperatureF: 32.0,
        condition: 'unknown',
        humidity: 0.0,
        windSpeedKmh: 0.0,
        timestamp: DateTime.now(),
      );
    }
  }

  static Future<void> _executeCommand() async {
    try {
      await Process.run('swift', [
        '-c',
        '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter/woky_monitors/weather_service/main.swift',
        'refresh',
      ]);
    } catch (e) {
      print('[WeatherService] Error: $e');
    }
  }
}

/// Volume monitor platform channel
class VolumeMonitor {
  static WokyBridge _getBridge() => WokyBridge();

  static const String _channelName = 'woky.volume';

  static Stream<VolumeData?> get dataStream =>
      _getBridge().subscribe<VolumeData>(_channelName);

  static void start() {
    _getBridge().startPolling(_channelName, _pollData, intervalMs: 4000);
  }

  static void stop() => _getBridge().stopPolling(_channelName);

  static void _pollData() {
    final data = _pollDataNative();
    _getBridge().subscribe<VolumeData>(_channelName).add(data);
  }

  static VolumeData _pollDataNative() {
    try {
      final result = Platform.isMacOS
          ? _callNativePoll()
          : VolumeData(
              outputLevel: 0.5,
              isMuted: false,
              timestamp: DateTime.now(),
            );
      return result;
    } catch (e) {
      print('[VolumeMonitor] Error: $e');
      return VolumeData(
        outputLevel: 0.5,
        isMuted: false,
        timestamp: DateTime.now(),
      );
    }
  }

  static Future<VolumeData> _callNativePoll() async {
    if (!Platform.isMacOS) {
      return VolumeData(
        outputLevel: 0.5,
        isMuted: false,
        timestamp: DateTime.now(),
      );
    }

    try {
      final projectRoot = '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter';
      final swiftPath = '$projectRoot/woky_monitors/volume_monitor/main.swift';
      
      final result = await Process.run('swift', [
        '-c',
        swiftPath,
      ]);

      if (result.exitCode != 0) {
        print('[VolumeMonitor] Native error: ${result.stderr}');
        return VolumeData(
          outputLevel: 0.5,
          isMuted: false,
          timestamp: DateTime.now(),
        );
      }

      final data = jsonDecode(result.stdout.toString()) as Map;
      return VolumeData(
        outputLevel: (data['outputLevel'] as num).toDouble(),
        isMuted: data['isMuted'] as bool,
        timestamp: DateTime.now(),
      );
    } catch (e) {
      print('[VolumeMonitor] Parse error: $e');
      return VolumeData(
        outputLevel: 0.5,
        isMuted: false,
        timestamp: DateTime.now(),
      );
    }
  }
}

/// Browser tab control platform channel
class BrowserTabControl {
  static const String _channelName = 'woky.browser_tab';

  static Future<Map<String, dynamic>?> scanTabs() async {
    try {
      final result = await Process.run('swift', [
        '-c',
        '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter/woky_monitors/browser_controller/scan_tabs.swift',
      ]);

      if (result.exitCode != 0) {
        print('[BrowserTabControl] Scan error: ${result.stderr}');
        return null;
      }

      return jsonDecode(result.stdout.toString()) as Map;
    } catch (e) {
      print('[BrowserTabControl] Exception: $e');
      return null;
    }
  }

  static Future<bool> probeTab(String tabId, String url) async {
    try {
      final result = await Process.run('swift', [
        '-c',
        '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter/woky_monitors/browser_controller/probe_tab.swift',
        tabId,
        url,
      ]);

      return result.exitCode == 0;
    } catch (e) {
      print('[BrowserTabControl] Probe error: $e');
      return false;
    }
  }

  static Future<bool> executeJavaScript(String tabId, String js) async {
    try {
      final result = await Process.run('swift', [
        '-c',
        '/Users/jihedmrouki/Projects/Wokyintosh/wokyintosh_flutter/woky_monitors/browser_controller/execute_js.swift',
        tabId,
        js,
      ]);

      return result.exitCode == 0;
    } catch (e) {
      print('[BrowserTabControl] JS error: $e');
      return false;
    }
  }
}
