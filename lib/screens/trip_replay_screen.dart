import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:material_ui/material_ui.dart';

import '../core/utils/formatters.dart';
import '../models/trip_alert.dart';
import '../models/trip_point.dart';
import '../models/trip_session.dart';
import '../services/trip_export_service.dart';
import '../services/trip_replay_engine.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_container.dart';
import '../widgets/map_widgets.dart';

/// Layar replay perjalanan interaktif bergaya Route Viewer (`index.html`):
/// peta penuh, penanda arah bergerak, HUD telemetri realtime, timeline scrubber,
/// serta panel info dengan grafik elevasi/kecepatan, log peringatan, dan tabel koordinat.
class TripReplayScreen extends StatefulWidget {
  final TripSession trip;
  final List<TripPoint> points;
  final List<TripAlert> alerts;

  const TripReplayScreen({
    super.key,
    required this.trip,
    required this.points,
    this.alerts = const [],
  });

  @override
  State<TripReplayScreen> createState() => _TripReplayScreenState();
}

class _TripReplayScreenState extends State<TripReplayScreen>
    with SingleTickerProviderStateMixin {
  static const List<int> _speedOptions = [1, 5, 10, 20, 30];

  late final TripReplayEngine _engine;
  late final List<LatLng> _routeCoords;
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final ValueNotifier<double> _positionMsNotifier = ValueNotifier<double>(0);

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;
  bool _mapReady = false;
  MapLayerStyle _mapStyle = MapLayerStyle.streets;

  bool _isPlaying = false;
  bool _followPosition = true;
  int _playbackSpeed = 10;
  String _statusText = 'Siap diputar';
  bool _drawerOpen = false;
  bool _exporting = false;
  String _searchQuery = '';
  String? _searchStatus;

  double get _positionMs => _positionMsNotifier.value;

  @override
  void initState() {
    super.initState();
    _engine = TripReplayEngine(
      trip: widget.trip,
      points: widget.points,
      alerts: widget.alerts,
    );
    _routeCoords = _engine.points
        .map((p) => LatLng(p.latitude, p.longitude))
        .toList(growable: false);
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _positionMsNotifier.dispose();
    _mapController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onTick(Duration elapsed) {
    if (!_isPlaying) return;
    if (_lastTick == Duration.zero) {
      _lastTick = elapsed;
      return;
    }
    final deltaMs = (elapsed - _lastTick).inMicroseconds / 1000.0;
    _lastTick = elapsed;
    final nextMs = _positionMs + deltaMs * _playbackSpeed;

    if (nextMs >= _engine.totalDurationMs) {
      _stopPlayback(status: 'Selesai');
      _positionMsNotifier.value = _engine.totalDurationMs;
      _panIfFollowing(_engine.sampleAt(_engine.totalDurationMs));
      return;
    }

    _positionMsNotifier.value = nextMs;
    _panIfFollowing(_engine.sampleAt(nextMs));
  }

  void _startPlayback() {
    if (_engine.isEmpty) return;
    if (_positionMs >= _engine.totalDurationMs) {
      _positionMsNotifier.value = 0;
    }
    _lastTick = Duration.zero;
    if (!_ticker.isActive) _ticker.start();
    setState(() {
      _isPlaying = true;
      _statusText = 'Sedang diputar';
    });
  }

  void _stopPlayback({String? status}) {
    if (_ticker.isActive) _ticker.stop();
    _lastTick = Duration.zero;
    setState(() {
      _isPlaying = false;
      if (status != null) _statusText = status;
    });
  }

  void _togglePlay() {
    if (_isPlaying) {
      _stopPlayback(status: 'Dijeda');
    } else {
      _startPlayback();
    }
  }

  void _resetPlayback() {
    _stopPlayback(status: 'Diulang dari awal');
    _positionMsNotifier.value = 0;
    _panIfFollowing(_engine.sampleAt(0));
  }

  void _seekToMs(double ms, {String status = 'Posisi diubah'}) {
    _stopPlayback(status: status);
    final clamped = ms.clamp(0.0, _engine.totalDurationMs).toDouble();
    _positionMsNotifier.value = clamped;
    _panIfFollowing(_engine.sampleAt(clamped));
  }

  void _selectPoint(int index) {
    if (index < 0 || index >= _engine.points.length) return;
    final offsetMs = _engine.timelineOffsetsMs[index];
    _stopPlayback(status: 'Titik dipilih');
    _positionMsNotifier.value = offsetMs;
    final p = _engine.points[index];
    if (_mapReady) {
      _mapController.move(LatLng(p.latitude, p.longitude), _mapController.camera.zoom);
    }
  }

  void _panIfFollowing(ReplayFrame frame) {
    if (!_followPosition || !_mapReady || _engine.isEmpty) return;
    _mapController.move(
      LatLng(frame.latitude, frame.longitude),
      _mapController.camera.zoom,
    );
  }

  void _fitRoute({bool disableFollow = true}) {
    if (!_mapReady || _engine.isEmpty) return;
    if (disableFollow && _followPosition) {
      setState(() => _followPosition = false);
    }
    if (_routeCoords.length == 1) {
      _mapController.move(_routeCoords.first, 16.5);
      return;
    }
    var minLat = _routeCoords.first.latitude;
    var maxLat = minLat;
    var minLng = _routeCoords.first.longitude;
    var maxLng = minLng;
    for (final c in _routeCoords) {
      if (c.latitude < minLat) minLat = c.latitude;
      if (c.latitude > maxLat) maxLat = c.latitude;
      if (c.longitude < minLng) minLng = c.longitude;
      if (c.longitude > maxLng) maxLng = c.longitude;
    }
    if ((maxLat - minLat).abs() < 1e-6 && (maxLng - minLng).abs() < 1e-6) {
      _mapController.move(_routeCoords.first, 16.5);
      return;
    }
    final screenH = MediaQuery.sizeOf(context).height;
    final topPad = math.min(110.0, screenH * 0.22);
    final bottomPad = math.min(250.0, screenH * 0.38);
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: _routeCoords,
        padding: EdgeInsets.fromLTRB(32, topPad, 32, bottomPad),
        maxZoom: 17.5,
      ),
    );
  }

  Future<void> _exportJson() async {
    final id = widget.trip.id;
    if (_exporting || id == null) return;
    setState(() => _exporting = true);
    try {
      final path = await TripExportService().exportTripToFile(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            path != null
                ? 'Disimpan di $path'
                : 'Gagal menyimpan ke folder Download/drivesave/.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal ekspor JSON: $e')));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _runCoordSearch({required bool jumpToMatch}) {
    final raw = _searchController.text.trim();
    if (raw.isEmpty) {
      setState(() {
        _searchQuery = '';
        _searchStatus = null;
      });
      return;
    }

    final pairMatch = RegExp(
      r'^\s*(-?\d+(?:\.\d+)?)\s*[,\s]\s*(-?\d+(?:\.\d+)?)\s*$',
    ).firstMatch(raw);
    if (pairMatch != null) {
      final targetLat = double.tryParse(pairMatch.group(1)!);
      final targetLng = double.tryParse(pairMatch.group(2)!);
      if (targetLat != null && targetLng != null && !_engine.isEmpty) {
        final nearest = _engine.findNearestPointIndex(targetLat, targetLng);
        setState(() {
          _searchQuery = '';
          _searchStatus = 'Terdekat: Titik #${nearest + 1}';
        });
        if (jumpToMatch) _selectPoint(nearest);
        return;
      }
    }

    var matchCount = 0;
    var firstIdx = -1;
    for (var i = 0; i < _engine.points.length; i++) {
      final p = _engine.points[i];
      final latStr = p.latitude.toStringAsFixed(5);
      final lngStr = p.longitude.toStringAsFixed(5);
      if (latStr.contains(raw) ||
          lngStr.contains(raw) ||
          p.latitude.toString().contains(raw) ||
          p.longitude.toString().contains(raw)) {
        if (firstIdx == -1) firstIdx = i;
        matchCount++;
      }
    }

    setState(() {
      _searchQuery = raw;
      _searchStatus = matchCount > 0
          ? '$matchCount titik cocok'
          : 'Tidak ada koordinat cocok';
    });
    if (jumpToMatch && firstIdx != -1) {
      _selectPoint(firstIdx);
    }
  }

  String _formatClock(double ms) {
    final totalSec = math.max(0, (ms / 1000).floor());
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    final mm = m.toString().padLeft(2, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }

  String _formatTimeOfDay(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (_engine.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Replay Perjalanan')),
        body: const Center(
          child: Text('Belum ada titik GPS untuk diputar ulang.'),
        ),
      );
    }

    final routeCoords = _routeCoords;
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: Stack(
        children: [
          // ---------------- Peta Full-Screen ----------------
          Positioned.fill(
            child: RepaintBoundary(
              child: FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: routeCoords.first,
                  initialZoom: 15.5,
                  onMapReady: () {
                    _mapReady = true;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _fitRoute(disableFollow: false);
                    });
                  },
                  onPositionChanged: (_, hasGesture) {
                    if (hasGesture && _followPosition) {
                      setState(() => _followPosition = false);
                    }
                  },
                ),
                children: [
                  ...buildBaseMapLayers(_mapStyle),
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: routeCoords,
                        strokeWidth: 10,
                        color: const Color(0xFF101827).withValues(alpha: 0.68),
                      ),
                      Polyline(
                        points: routeCoords,
                        strokeWidth: 7,
                        color: Colors.white.withValues(alpha: 0.92),
                      ),
                      Polyline(
                        points: routeCoords,
                        strokeWidth: 4.5,
                        color: const Color(0xFF93C5FD),
                      ),
                    ],
                  ),
                  ValueListenableBuilder<double>(
                    valueListenable: _positionMsNotifier,
                    builder: (context, posMs, _) {
                      final frame = _engine.sampleAt(posMs);
                      final passedCount = math.min(
                        routeCoords.length,
                        frame.cursorIndex.floor() + 1,
                      );
                      final passedCoords = <LatLng>[
                        ...routeCoords.take(passedCount),
                        LatLng(frame.latitude, frame.longitude),
                      ];
                      if (passedCoords.length < 2) {
                        return const SizedBox.shrink();
                      }
                      return PolylineLayer(
                        polylines: [
                          Polyline(
                            points: passedCoords,
                            strokeWidth: 5,
                            color: AppTheme.iosBlue,
                          ),
                        ],
                      );
                    },
                  ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: routeCoords.first,
                        width: 18,
                        height: 18,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.iosGreen,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.5),
                            boxShadow: const [
                              BoxShadow(color: Colors.black38, blurRadius: 6),
                            ],
                          ),
                        ),
                      ),
                      Marker(
                        point: routeCoords.last,
                        width: 18,
                        height: 18,
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.iosRed,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.5),
                            boxShadow: const [
                              BoxShadow(color: Colors.black38, blurRadius: 6),
                            ],
                          ),
                        ),
                      ),
                      for (final entry in _engine.indexedAlerts)
                        Marker(
                          point: routeCoords[entry.pointIndex],
                          width: 26,
                          height: 26,
                          child: GestureDetector(
                            onTap: () => _seekToMs(
                              entry.offsetMs,
                              status: 'Peringatan: ${entry.alert.snapshotLabel}',
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                color: AppTheme.iosOrange,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2),
                                boxShadow: const [
                                  BoxShadow(color: Colors.black38, blurRadius: 6),
                                ],
                              ),
                              child: const Icon(
                                Icons.warning_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  ValueListenableBuilder<double>(
                    valueListenable: _positionMsNotifier,
                    builder: (context, posMs, _) {
                      final frame = _engine.sampleAt(posMs);
                      return MarkerLayer(
                        markers: [
                          Marker(
                            point: LatLng(frame.latitude, frame.longitude),
                            width: 44,
                            height: 44,
                            child: _PlayerArrowMarker(
                              headingDeg: frame.headingDeg,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),

          // ---------------- Header Atas ----------------
          Positioned(
            top: topPad + 8,
            left: 10,
            right: 10,
            child: Row(
              children: [
                GlassContainer(
                  borderRadius: 99,
                  padding: EdgeInsets.zero,
                  blur: 22,
                  child: IconButton(
                    tooltip: 'Kembali',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GlassContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    blur: 22,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.trip.notes.trim().isEmpty
                              ? 'Replay Perjalanan #${widget.trip.id ?? '—'}'
                              : widget.trip.notes.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${formatDistanceKm(widget.trip.distanceKm)} • '
                          '${formatDuration(widget.trip.durationSec)} • '
                          '${_engine.points.length} titik',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.muteOf(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GlassContainer(
                  borderRadius: 99,
                  padding: EdgeInsets.zero,
                  blur: 22,
                  child: IconButton(
                    tooltip: 'Fokus rute',
                    onPressed: _fitRoute,
                    icon: const Icon(Icons.fit_screen_rounded),
                  ),
                ),
                const SizedBox(width: 6),
                GlassContainer(
                  borderRadius: 99,
                  padding: EdgeInsets.zero,
                  blur: 22,
                  child: IconButton(
                    tooltip: 'Info perjalanan',
                    onPressed: () => setState(() => _drawerOpen = !_drawerOpen),
                    style: IconButton.styleFrom(
                      backgroundColor: _drawerOpen ? AppTheme.iosBlue : null,
                      foregroundColor: _drawerOpen ? Colors.white : null,
                    ),
                    icon: const Icon(Icons.analytics_outlined),
                  ),
                ),
              ],
            ),
          ),

          // ---------------- Pengalih Jenis Peta ----------------
          Positioned(
            top: topPad + 68,
            left: 10,
            child: MapStyleSwitcher(
              value: _mapStyle,
              onChanged: (style) => setState(() => _mapStyle = style),
            ),
          ),

          // ---------------- Banner Peringatan Bahaya Aktif ----------------
          Positioned(
            top: topPad + 112,
            left: 10,
            right: _drawerOpen ? null : 10,
            child: ValueListenableBuilder<double>(
              valueListenable: _positionMsNotifier,
              builder: (context, posMs, _) {
                final alert = _engine.sampleAt(posMs).activeAlert;
                if (alert == null) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment.centerLeft,
                  child: GlassContainer(
                    borderRadius: 16,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    blur: 10,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          color: AppTheme.iosOrange,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '${alert.snapshotLabel} (${alert.distanceM.round()} m)',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),

          // ---------------- Drawer Info Perjalanan ----------------
          if (_drawerOpen)
            Positioned(
              top: topPad + 112,
              right: 10,
              left: 10,
              bottom: math.min(
                bottomPad + 236,
                MediaQuery.sizeOf(context).height * 0.42,
              ),
              child: Align(
                alignment: Alignment.topRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: ValueListenableBuilder<double>(
                    valueListenable: _positionMsNotifier,
                    builder: (context, posMs, _) =>
                        _buildInfoDrawer(_engine.sampleAt(posMs)),
                  ),
                ),
              ),
            ),

          // ---------------- HUD Telemetri Bawah ----------------
          Positioned(
            left: 10,
            right: 10,
            bottom: bottomPad + 10,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 820),
                child: ValueListenableBuilder<double>(
                  valueListenable: _positionMsNotifier,
                  builder: (context, posMs, _) =>
                      _buildHud(_engine.sampleAt(posMs)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHud(ReplayFrame frame) {
    final mute = AppTheme.muteOf(context);
    final speedText = frame.speedKmh == null
        ? '—'
        : frame.speedKmh!.toStringAsFixed(1);
    final altText = frame.altitudeM == null
        ? '—'
        : frame.altitudeM!.toStringAsFixed(0);
    final coveredText = frame.coveredDistanceM >= 1000
        ? '${(frame.coveredDistanceM / 1000).toStringAsFixed(2)} km'
        : '${frame.coveredDistanceM.round()} m';
    final progress = _engine.totalDurationMs > 0
        ? (_positionMs / _engine.totalDurationMs).clamp(0.0, 1.0)
        : 0.0;

    return GlassContainer(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      blur: 28,
      opacity: 0.88,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Readout utama: Kecepatan, Elevasi, Koordinat
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Kecepatan',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: mute,
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          speedText,
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1,
                            height: 1,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'km/j',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: mute,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 34, color: AppTheme.lineOf(context)),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Elevasi',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: mute,
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          altText,
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.6,
                            height: 1,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Text(
                          'mdpl',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: mute,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 34, color: AppTheme.lineOf(context)),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Koordinat',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: mute,
                      ),
                    ),
                    Text(
                      '${frame.latitude.toStringAsFixed(5)}\n${frame.longitude.toStringAsFixed(5)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Divider(height: 1, color: AppTheme.lineOf(context)),
          const SizedBox(height: 8),
          // 4 chip telemetri
          Row(
            children: [
              _HudChip(label: 'Jarak', value: coveredText),
              _HudChip(
                label: 'Arah',
                value: TripReplayEngine.compassLabel(frame.headingDeg),
              ),
              _HudChip(
                label: 'Akurasi',
                value: '±${frame.accuracyM.toStringAsFixed(0)} m',
              ),
              _HudChip(
                label: 'Total naik',
                value: '+${frame.elevationGainM.round()} m',
              ),
            ],
          ),
          // Timeline scrubber
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              value: progress,
              onChanged: (v) => _seekToMs(v * _engine.totalDurationMs),
            ),
          ),
          // Kontrol pemutaran
          Row(
            children: [
              FilledButton(
                onPressed: _togglePlay,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.iosBlue,
                  shape: const CircleBorder(),
                  padding: const EdgeInsets.all(10),
                  minimumSize: const Size(40, 40),
                ),
                child: Icon(
                  _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 22,
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Ulangi dari awal',
                onPressed: _resetPlayback,
                icon: const Icon(Icons.replay_rounded, size: 20),
              ),
              Text(
                '${_formatClock(_positionMs)} / ${_formatClock(_engine.totalDurationMs)}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Ikuti posisi',
                onPressed: () {
                  setState(() => _followPosition = !_followPosition);
                  if (_followPosition) _panIfFollowing(frame);
                },
                icon: Icon(
                  _followPosition
                      ? Icons.my_location_rounded
                      : Icons.location_searching_rounded,
                  size: 19,
                  color: _followPosition ? AppTheme.iosBlue : mute,
                ),
              ),
              DropdownButton<int>(
                value: _playbackSpeed,
                underline: const SizedBox.shrink(),
                isDense: true,
                items: _speedOptions
                    .map(
                      (s) => DropdownMenuItem<int>(
                        value: s,
                        child: Text(
                          '$s×',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() => _playbackSpeed = value);
                },
              ),
            ],
          ),
          // Meta baris bawah
          Row(
            children: [
              Text(
                'Jam ${_formatTimeOfDay(frame.recordedAt)}',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Titik #${frame.pointIndex + 1}/${_engine.points.length}',
                style: TextStyle(fontSize: 11, color: mute),
              ),
              const Spacer(),
              Text(_statusText, style: TextStyle(fontSize: 11, color: mute)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoDrawer(ReplayFrame frame) {
    final alts = _engine.points.map((p) => p.altitude).toList(growable: false);
    final speeds = _engine.points
        .map((p) => p.speed == null ? null : p.speed! * 3.6)
        .toList(growable: false);

    final filteredIndices = <int>[];
    for (var i = 0; i < _engine.points.length; i++) {
      if (_searchQuery.isEmpty) {
        filteredIndices.add(i);
        continue;
      }
      final p = _engine.points[i];
      if (p.latitude.toStringAsFixed(5).contains(_searchQuery) ||
          p.longitude.toStringAsFixed(5).contains(_searchQuery) ||
          p.latitude.toString().contains(_searchQuery) ||
          p.longitude.toString().contains(_searchQuery)) {
        filteredIndices.add(i);
      }
    }

    return GlassContainer(
      borderRadius: 22,
      padding: const EdgeInsets.all(12),
      blur: 28,
      opacity: 0.94,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          ExpansionTile(
            initiallyExpanded: true,
            tilePadding: EdgeInsets.zero,
            title: const Text(
              'Ringkasan',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            children: [
              _kv('Jarak', formatDistanceKm(widget.trip.distanceKm)),
              _kv('Durasi', formatDuration(widget.trip.durationSec)),
              _kv(
                'Kecepatan rata-rata',
                '${widget.trip.avgSpeedKmh.toStringAsFixed(1)} km/j',
              ),
              _kv(
                'Kecepatan maks',
                '${widget.trip.maxSpeedKmh.toStringAsFixed(1)} km/j',
              ),
              _kv('Sampel GPS', '${_engine.points.length} titik'),
              _kv('Peringatan bahaya', '${_engine.alerts.length} kali'),
              _kv('Mulai', formatDateTime(widget.trip.startedAt)),
              _kv('Selesai', formatDateTime(widget.trip.endedAt)),
              _kv(
                'Elevasi min–maks',
                _engine.minElevationM != null && _engine.maxElevationM != null
                    ? '${_engine.minElevationM!.toStringAsFixed(1)} – '
                          '${_engine.maxElevationM!.toStringAsFixed(1)} m'
                    : 'Tidak tersedia',
              ),
              if (widget.trip.notes.trim().isNotEmpty)
                _kv('Catatan', widget.trip.notes.trim()),
            ],
          ),
          ExpansionTile(
            initiallyExpanded: true,
            tilePadding: EdgeInsets.zero,
            title: const Text(
              'Grafik Elevasi & Kecepatan',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Elevasi (m)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    frame.altitudeM != null
                        ? '${frame.altitudeM!.toStringAsFixed(1)} m'
                        : '—',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.iosBlue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 110,
                width: double.infinity,
                child: CustomPaint(
                  painter: _TelemetryChartPainter(
                    values: alts,
                    cursorIndex: frame.cursorIndex,
                    baseColor: AppTheme.iosGreen,
                    unit: ' m',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Kecepatan (km/j)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    frame.speedKmh != null
                        ? '${frame.speedKmh!.toStringAsFixed(1)} km/j'
                        : '—',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.iosBlue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 110,
                width: double.infinity,
                child: CustomPaint(
                  painter: _TelemetryChartPainter(
                    values: speeds,
                    cursorIndex: frame.cursorIndex,
                    baseColor: AppTheme.iosOrange,
                    unit: ' km/j',
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
          if (_engine.indexedAlerts.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                'Log Peringatan (${_engine.indexedAlerts.length})',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              children: [
                for (final entry in _engine.indexedAlerts)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.warning_amber_rounded,
                      color: AppTheme.iosOrange,
                      size: 18,
                    ),
                    title: Text(
                      entry.alert.snapshotLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '${_formatTimeOfDay(entry.alert.triggeredAt)} • '
                      'jarak ${entry.alert.distanceM.round()} m',
                      style: const TextStyle(fontSize: 11),
                    ),
                    onTap: () => _seekToMs(
                      entry.offsetMs,
                      status: 'Peringatan: ${entry.alert.snapshotLabel}',
                    ),
                  ),
              ],
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              'Tabel Koordinat (${filteredIndices.length})',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'Cari lat, lng',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => _runCoordSearch(jumpToMatch: false),
                      onSubmitted: (_) => _runCoordSearch(jumpToMatch: true),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () => _runCoordSearch(jumpToMatch: true),
                    child: const Text('Cari'),
                  ),
                ],
              ),
              if (_searchStatus != null) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _searchStatus!,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.muteOf(context),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              SizedBox(
                height: 200,
                child: ListView.builder(
                  itemCount: filteredIndices.length,
                  itemBuilder: (context, pos) {
                    final idx = filteredIndices[pos];
                    final p = _engine.points[idx];
                    final active = idx == frame.pointIndex;
                    return InkWell(
                      onTap: () => _selectPoint(idx),
                      child: Container(
                        color: active
                            ? AppTheme.iosBlue.withValues(alpha: 0.14)
                            : null,
                        padding: const EdgeInsets.symmetric(
                          vertical: 6,
                          horizontal: 4,
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 34,
                              child: Text(
                                '#${idx + 1}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                '${p.latitude.toStringAsFixed(5)}, '
                                '${p.longitude.toStringAsFixed(5)}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ),
                            Text(
                              p.speed == null
                                  ? '—'
                                  : '${(p.speed! * 3.6).toStringAsFixed(1)} km/j',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          if (widget.trip.id != null) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _exporting ? null : _exportJson,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(
                _exporting ? 'Menyimpan...' : 'Unduh JSON ke Download/drivesave',
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kv(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            k,
            style: TextStyle(fontSize: 12, color: AppTheme.muteOf(context)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              v,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _HudChip extends StatelessWidget {
  final String label;
  final String value;

  const _HudChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: AppTheme.muteOf(context),
            ),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _PlayerArrowMarker extends StatelessWidget {
  final double headingDeg;

  const _PlayerArrowMarker({required this.headingDeg});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: AppTheme.iosBlue.withValues(alpha: 0.45),
            blurRadius: 12,
            spreadRadius: 2,
          ),
        ],
      ),
      child: Center(
        child: Transform.rotate(
          angle: headingDeg * math.pi / 180.0,
          child: const Icon(
            Icons.navigation_rounded,
            color: AppTheme.iosBlue,
            size: 26,
          ),
        ),
      ),
    );
  }
}

class _TelemetryChartPainter extends CustomPainter {
  final List<double?> values;
  final double cursorIndex;
  final Color baseColor;
  final String unit;

  _TelemetryChartPainter({
    required this.values,
    required this.cursorIndex,
    required this.baseColor,
    required this.unit,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final valid = values
        .whereType<double>()
        .where((v) => v.isFinite)
        .toList(growable: false);
    if (valid.isEmpty) {
      final tp = TextPainter(
        text: const TextSpan(
          text: 'Data tidak tersedia',
          style: TextStyle(color: Colors.grey, fontSize: 11),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, const Offset(8, 24));
      return;
    }

    var minVal = valid.reduce(math.min);
    var maxVal = valid.reduce(math.max);
    if ((maxVal - minVal).abs() < 0.001) {
      minVal -= 1;
      maxVal += 1;
    }
    final span = maxVal - minVal;
    const left = 6.0;
    final right = size.width - 6.0;
    const top = 10.0;
    final bottom = size.height - 16.0;

    final gridPaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.2)
      ..strokeWidth = 1;
    for (var j = 0; j < 4; j++) {
      final y = top + (bottom - top) * j / 3;
      canvas.drawLine(Offset(left, y), Offset(right, y), gridPaint);
    }

    final offsets = <Offset?>[];
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null || !v.isFinite) {
        offsets.add(null);
      } else {
        final x =
            left + (right - left) * i / math.max(1, values.length - 1);
        final y = bottom - ((v - minVal) / span) * (bottom - top);
        offsets.add(Offset(x, y));
      }
    }

    final path = Path();
    var started = false;
    for (final pt in offsets) {
      if (pt == null) {
        started = false;
        continue;
      }
      if (!started) {
        path.moveTo(pt.dx, pt.dy);
        started = true;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = baseColor.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (offsets.isNotEmpty) {
      final ci = cursorIndex.clamp(0.0, (offsets.length - 1).toDouble());
      final lo = ci.floor();
      final hi = math.min(offsets.length - 1, lo + 1);
      final mix = ci - lo;
      final a = offsets[lo];
      final b = offsets[hi];
      final cursorX = left + (right - left) * ci / math.max(1, offsets.length - 1);
      final double? cursorY = (a != null && b != null)
          ? a.dy + (b.dy - a.dy) * mix
          : (a?.dy ?? b?.dy);

      // Sorot progres hingga posisi replay saat ini.
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(0, 0, cursorX, size.height));
      canvas.drawPath(
        path,
        Paint()
          ..color = AppTheme.iosBlue
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();

      canvas.drawLine(
        Offset(cursorX, top),
        Offset(cursorX, bottom),
        Paint()
          ..color = AppTheme.iosBlue.withValues(alpha: 0.65)
          ..strokeWidth = 1.2,
      );
      if (cursorY != null) {
        canvas.drawCircle(
          Offset(cursorX, cursorY),
          5,
          Paint()..color = Colors.white,
        );
        canvas.drawCircle(
          Offset(cursorX, cursorY),
          5,
          Paint()
            ..color = AppTheme.iosBlue
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
    }

    _drawLabel(canvas, '${minVal.toStringAsFixed(0)}$unit', Offset(left, bottom + 2));
    _drawLabel(
      canvas,
      '${maxVal.toStringAsFixed(0)}$unit',
      Offset(right - 46, top - 2),
    );
  }

  void _drawLabel(Canvas canvas, String text, Offset pos) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(color: Colors.grey, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos);
  }

  @override
  bool shouldRepaint(covariant _TelemetryChartPainter old) =>
      old.cursorIndex != cursorIndex || old.values != values;
}
