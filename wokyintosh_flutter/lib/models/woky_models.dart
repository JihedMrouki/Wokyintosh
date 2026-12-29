/// System metrics snapshot (CPU, RAM, disk, network)
class SystemSnapshot {
  final double cpuLoad;
  final double cpuUtilization;
  final int memoryAvailable;
  final int memoryTotal;
  final double diskUsedPercent;
  final Map<String, double> diskUsageByPartition;
  final double networkRxRate;
  final double networkTxRate;
  final DateTime timestamp;

  SystemSnapshot({
    required this.cpuLoad,
    required this.cpuUtilization,
    required this.memoryAvailable,
    required this.memoryTotal,
    required this.diskUsedPercent,
    required this.diskUsageByPartition,
    required this.networkRxRate,
    required this.networkTxRate,
    required this.timestamp,
  });

  factory SystemSnapshot.zero() => SystemSnapshot(
        cpuLoad: 0.0,
        cpuUtilization: 0.0,
        memoryAvailable: 0,
        memoryTotal: 0,
        diskUsedPercent: 0.0,
        diskUsageByPartition: {},
        networkRxRate: 0.0,
        networkTxRate: 0.0,
        timestamp: DateTime.now(),
      );
}

/// Media playback information
class NowPlayingData {
  final String? artist;
  final String? title;
  final String? album;
  final String? coverArtUrl;
  final String? app; // e.g., "Spotify", "Music", "Chrome", "Safari"
  final String? browserTabId;
  final String? browserUrl;
  final String? thumbnailUrl;
  final String? playbackState; // "playing", "paused", "buffering"
  final double? progress; // 0.0 to 1.0
  final double? duration; // in seconds
  final DateTime timestamp;

  NowPlayingData({
    this.artist,
    this.title,
    this.album,
    this.coverArtUrl,
    this.app,
    this.browserTabId,
    this.browserUrl,
    this.thumbnailUrl,
    this.playbackState = 'stopped',
    this.progress,
    this.duration,
    required this.timestamp,
  });

  bool get isPlaying => playbackState == 'playing';
}

/// Provider usage snapshot (Claude Code, OpenCode, etc.)
class UsageSnapshot {
  final String provider;
  final int tokensIn;
  final int tokensOut;
  final double costUSD;
  final double ratePerM; // Rate per million tokens
  final DateTime timestamp;

  UsageSnapshot({
    required this.provider,
    required this.tokensIn,
    required this.tokensOut,
    required this.costUSD,
    required this.ratePerM,
    required this.timestamp,
  });
}

/// Wallpaper color palette
class WallpaperPalette {
  final List<double> dominantColors; // RGB values 0.0-1.0
  final Map<String, int> colorFrequencies;
  final double temperature; // "warm", "cool", "neutral"
  final DateTime timestamp;

  WallpaperPalette({
    required this.dominantColors,
    required this.colorFrequencies,
    required this.temperature,
    required this.timestamp,
  });
}

/// Weather data
class WeatherData {
  final String location;
  final double temperatureC;
  final double temperatureF;
  final String condition; // "sunny", "cloudy", "rainy", etc.
  final double humidity;
  final double windSpeedKmh;
  final DateTime timestamp;

  WeatherData({
    required this.location,
    required this.temperatureC,
    required this.temperatureF,
    required this.condition,
    required this.humidity,
    required this.windSpeedKmh,
    required this.timestamp,
  });
}

/// Volume level data
class VolumeData {
  final double outputLevel; // 0.0 to 1.0
  final bool isMuted;
  final DateTime timestamp;

  VolumeData({
    required this.outputLevel,
    required this.isMuted,
    required this.timestamp,
  });
}

/// Media list for playback control
class MediaList {
  final List<Map<String, dynamic>> items;
  final int currentIndex;
  final String? currentUrl;

  MediaList({
    required this.items,
    this.currentIndex = -1,
    this.currentUrl,
  });
}
