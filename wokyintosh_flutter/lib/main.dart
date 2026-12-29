import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/woky_models.dart';
import 'woky_bridge/woky_bridge.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Set system UI overlay style for dark theme integration
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );

  runApp(const WokyintoshApp());
}

class WokyintoshApp extends StatefulWidget {
  const WokyintoshApp({super.key});

  @override
  State<WokyintoshApp> createState() => _WokyintoshAppState();
}

class _WokyintoshAppState extends State<WokyintoshApp>
    with TickerProviderStateMixin {
  final WokyBridge _bridge = WokyBridge();

  // State streams
  late final StreamController<SystemSnapshot> _systemController;
  late final StreamController<NowPlayingData> _mediaController;
  late final StreamController<UsageSnapshot> _usageController;
  late final StreamController<WallpaperPalette> _wallpaperController;
  late final StreamController<WeatherData> _weatherController;
  late final StreamController<VolumeData> _volumeController;

  // UI state
  bool _isLoading = true;
  final _mediaListController = StreamController<Map<String, dynamic>>.broadcast();
  final _mediaList = MediaList(items: [], currentIndex: -1);

  @override
  void initState() {
    super.initState();
    _systemController = StreamController<SystemSnapshot>.broadcast();
    _mediaController = StreamController<NowPlayingData>.broadcast();
    _usageController = StreamController<UsageSnapshot>.broadcast();
    _wallpaperController = StreamController<WallpaperPalette>.broadcast();
    _weatherController = StreamController<WeatherData>.broadcast();
    _volumeController = StreamController<VolumeData>.broadcast();
    _setupStreams();
    _initializeMonitors();
  }

  void _setupStreams() {
    // System monitor stream
    _bridge.subscribe<SystemSnapshot>('woky.system_monitor',
            onData: (snapshot) {
          if (snapshot != null) _systemController.add(snapshot);
        })
        .listen((_) {});

    // Media monitor stream
    _bridge.subscribe<NowPlayingData>('woky.media_monitor',
            onData: (data) {
          if (data != null) _mediaController.add(data);
        })
        .listen((_) {});

    // Media roster stream
    _bridge.subscribe<Map<String, dynamic>>('woky.media_monitor',
            onData: (roster) {
          if (roster != null) {
            setState(() {
              _mediaList = MediaList(
                items: roster['items'] ?? [],
                currentIndex: roster['currentIndex'] ?? -1,
                currentUrl: roster['currentUrl'],
              );
            });
          }
        })
        .listen((_) {});

    // Usage monitor stream
    _bridge.subscribe<UsageSnapshot>('woky.usage_monitor',
            onData: (snapshot) {
          if (snapshot != null) _usageController.add(snapshot);
        })
        .listen((_) {});

    // Wallpaper theme stream
    _bridge.subscribe<WallpaperPalette>('woky.wallpaper_theme',
            onData: (palette) {
          if (palette != null) _wallpaperController.add(palette);
        })
        .listen((_) {});

    // Weather stream
    _bridge.subscribe<WeatherData>('woky.weather',
            onData: (data) {
          if (data != null) _weatherController.add(data);
        })
        .listen((_) {});

    // Volume stream
    _bridge.subscribe<VolumeData>('woky.volume',
            onData: (data) {
          if (data != null) _volumeController.add(data);
        })
        .listen((_) {});

    // Media list updates
    _mediaListController.stream.listen((roster) {
      if (mounted) {
        setState(() {
          _mediaList = MediaList(
            items: roster['items'] ?? [],
            currentIndex: roster['currentIndex'] ?? -1,
            currentUrl: roster['currentUrl'],
          );
        });
      }
    }, onError: (error) {
      print('[MediaList] Stream error: $error');
    });
  }

  void _initializeMonitors() {
    // Start all monitors
    SystemMonitor.start();
    MediaMonitor.start();
    UsageMonitor.start();
    WallpaperTheme.start();
    WeatherService.start();
    VolumeMonitor.start();

    // Simulate initial loading
    Future.delayed(const Duration(seconds: 1), () {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    });
  }

  @override
  void dispose() {
    // Clean up all monitors
    SystemMonitor.stop();
    MediaMonitor.stop();
    UsageMonitor.stop();
    WallpaperTheme.stop();
    WeatherService.stop();
    VolumeMonitor.stop();

    _bridge.dispose();
    _systemController.close();
    _mediaController.close();
    _usageController.close();
    _wallpaperController.close();
    _weatherController.close();
    _volumeController.close();
    _mediaListController.close();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wokyintosh',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: Brightness.dark,
        ),
        cardTheme: CardThemeData(
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      home: Scaffold(
        body: _isLoading
            ? const _LoadingWidget()
            : _MainContent(
                systemController: _systemController as StreamController<SystemSnapshot>,
                mediaController: _mediaController as StreamController<NowPlayingData>,
                usageController: _usageController as StreamController<UsageSnapshot>,
                wallpaperController: _wallpaperController as StreamController<WallpaperPalette>,
                weatherController: _weatherController as StreamController<WeatherData>,
                volumeController: _volumeController as StreamController<VolumeData>,
                mediaListController: _mediaListController as StreamController<Map<String, dynamic>>,
              ),
      ),
    );
  }
}

class _LoadingWidget extends StatelessWidget {
  const _LoadingWidget();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          const Text(
            'Wokyintosh',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Loading system monitors...',
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey,
            ),
          ),
        ],
      ),
    );
  }
}

class _MainContent extends StatelessWidget {
  final dynamic systemController;
  final dynamic mediaController;
  final dynamic usageController;
  final dynamic wallpaperController;
  final dynamic weatherController;
  final dynamic volumeController;
  final dynamic mediaListController;

  const _MainContent({
    required this.systemController,
    required this.mediaController,
    required this.usageController,
    required this.wallpaperController,
    required this.weatherController,
    required this.volumeController,
    required this.mediaListController,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SystemSnapshot>(
      stream: systemController.stream,
      builder: (context, snapshot) {
        final system = snapshot.hasData ? snapshot.data! : SystemSnapshot.zero();

        return Scaffold(
          appBar: AppBar(
            title: const Text('Wokyintosh'),
            actions: [
              IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: () {
                  WeatherService.refresh();
                  BrowserTabControl.scanTabs();
                },
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Now Playing Card
                _NowPlayingCard(mediaController: mediaController),

                // System Metrics Row
                const SizedBox(height: 16),
                Text(
                  'System Metrics',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _SystemMetricsRow(system: system),

                // Usage Tracker
                const SizedBox(height: 16),
                Text(
                  'Usage Tracker',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _UsageTrackerCard(usageController: usageController),

                // Weather Card
                const SizedBox(height: 16),
                Text(
                  'Weather',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _WeatherCard(weatherController: weatherController),

                // Wallpaper Palette
                const SizedBox(height: 16),
                Text(
                  'Wallpaper Palette',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _WallpaperPaletteCard(wallpaperController: wallpaperController),

                // Volume Card
                const SizedBox(height: 16),
                Text(
                  'Volume',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _VolumeCard(volumeController: volumeController),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NowPlayingCard extends StatelessWidget {
  final StreamController<NowPlayingData> mediaController;

  const _NowPlayingCard({required this.mediaController});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<NowPlayingData>(
      stream: mediaController.stream,
      builder: (context, snapshot) {
        final nowPlaying = snapshot.hasData ? snapshot.data! : NowPlayingData(
          timestamp: DateTime.now(),
        );

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Now Playing',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: nowPlaying.isPlaying
                            ? Colors.green
                            : Colors.grey,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        nowPlaying.isPlaying ? 'PLAYING' : 'PAUSED',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (nowPlaying.title != null)
                  Text(
                    nowPlaying.title!,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                if (nowPlaying.artist != null)
                  SizedBox(
                    height: 20,
                    child: Text(
                      nowPlaying.artist!,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                if (nowPlaying.app != null)
                  const SizedBox(height: 8),
                Text(
                  nowPlaying.app ?? 'Unknown App',
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 12,
                  ),
                ),
                if (nowPlaying.progress != null && nowPlaying.duration != null)
                  SizedBox(
                    height: 6,
                    child: LinearProgressIndicator(
                      value: nowPlaying.progress,
                      backgroundColor: Colors.grey[800],
                      valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SystemMetricsRow extends StatelessWidget {
  final SystemSnapshot system;

  const _SystemMetricsRow({required this.system});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 80,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          _MetricCard(
            label: 'CPU',
            value: '${(system.cpuUtilization * 100).toStringAsFixed(1)}%',
            color: Colors.blue,
          ),
          const SizedBox(width: 8),
          _MetricCard(
            label: 'RAM',
            value: _formatMemory(system.memoryAvailable),
            color: Colors.green,
          ),
          const SizedBox(width: 8),
          _MetricCard(
            label: 'Disk',
            value: '${(system.diskUsedPercent * 100).toStringAsFixed(0)}%',
            color: Colors.orange,
          ),
          const SizedBox(width: 8),
          _MetricCard(
            label: 'Net Rx',
            value: '${_formatBps(system.networkRxRate)}/s',
            color: Colors.cyan,
          ),
          const SizedBox(width: 8),
          _MetricCard(
            label: 'Net Tx',
            value: '${_formatBps(system.networkTxRate)}/s',
            color: Colors.pink,
          ),
        ],
      ),
    );
  }

  String _formatMemory(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  String _formatBps(double bps) {
    if (bps < 1000) return '${bps.toStringAsFixed(0)} B';
    if (bps < 1000000) return '${(bps / 1000).toStringAsFixed(1)} KB';
    return '${(bps / 1000000).toStringAsFixed(1)} MB';
  }
}

class _MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _MetricCard({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 120,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey[850],
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color.withOpacity(0.3),
          width: 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Colors.grey,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _UsageTrackerCard extends StatelessWidget {
  final StreamController<UsageSnapshot> usageController;

  const _UsageTrackerCard({required this.usageController});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<UsageSnapshot>(
      stream: usageController.stream,
      builder: (context, snapshot) {
        final usage = snapshot.hasData ? snapshot.data! : UsageSnapshot(
          provider: 'unknown',
          tokensIn: 0,
          tokensOut: 0,
          costUSD: 0.0,
          ratePerM: 0.0,
          timestamp: DateTime.now(),
        );

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Usage: $usage.provider',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _UsageStat(
                      label: 'In',
                      value: usage.tokensIn.toString(),
                      color: Colors.blue,
                    ),
                    _UsageStat(
                      label: 'Out',
                      value: usage.tokensOut.toString(),
                      color: Colors.purple,
                    ),
                    _UsageStat(
                      label: 'Cost',
                      value: '\$${usage.costUSD.toStringAsFixed(2)}',
                      color: Colors.green,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Rate: \$${usage.ratePerM.toStringAsFixed(2)}/M tokens',
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _UsageStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _UsageStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            color: Colors.grey,
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}

class _WeatherCard extends StatelessWidget {
  final StreamController<WeatherData> weatherController;

  const _WeatherCard({required this.weatherController});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<WeatherData>(
      stream: weatherController.stream,
      builder: (context, snapshot) {
        final weather = snapshot.hasData ? snapshot.data! : WeatherData(
          location: 'Unknown',
          temperatureC: 0.0,
          temperatureF: 32.0,
          condition: 'unknown',
          humidity: 0.0,
          windSpeedKmh: 0.0,
          timestamp: DateTime.now(),
        );

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  weather.location,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      '${weather.temperatureC.toStringAsFixed(1)}°C',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(width: 16),
                    Text(
                      '${weather.temperatureF.toStringAsFixed(0)}°F',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  weather.condition,
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _WeatherStat('Humidity', '${weather.humidity.toStringAsFixed(0)}%'),
                    _WeatherStat('Wind', '${weather.windSpeedKmh.toStringAsFixed(0)} km/h'),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _WeatherStat extends StatelessWidget {
  final String label;
  final String value;

  const _WeatherStat(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Text(
      '$value',
      style: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.bold,
      ),
    );
  }
}

class _WallpaperPaletteCard extends StatelessWidget {
  final StreamController<WallpaperPalette> wallpaperController;

  const _WallpaperPaletteCard({required this.wallpaperController});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<WallpaperPalette>(
      stream: wallpaperController.stream,
      builder: (context, snapshot) {
        final palette = snapshot.hasData ? snapshot.data! : WallpaperPalette(
          dominantColors: [0.5, 0.5, 0.5],
          colorFrequencies: {},
          temperature: 'neutral',
          timestamp: DateTime.now(),
        );

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Palette',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 60,
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: palette.dominantColors.length,
                    itemBuilder: (context, index) {
                      final color = palette.dominantColors[index];
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: Color.fromRGBO(
                              (color * 255).toInt(),
                              (color * 255).toInt(),
                              (color * 255).toInt(),
                              1.0,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  palette.temperature,
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _VolumeCard extends StatelessWidget {
  final StreamController<VolumeData> volumeController;

  const _VolumeCard({required this.volumeController});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<VolumeData>(
      stream: volumeController.stream,
      builder: (context, snapshot) {
        final volume = snapshot.hasData ? snapshot.data! : VolumeData(
          outputLevel: 0.5,
          isMuted: false,
          timestamp: DateTime.now(),
        );

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Volume',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Icon(
                      volume.isMuted ? Icons.volume_off : Icons.volume_up,
                      color: volume.isMuted
                          ? Colors.grey
                          : Colors.white,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Slider(
                  value: volume.outputLevel,
                  min: 0.0,
                  max: 1.0,
                  divisions: 10,
                  label: '${(volume.outputLevel * 100).toInt()}%',
                  onChanged: (value) {
                    // TODO: Send volume change to native
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
