import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/formatters.dart';
import '../core/utils/responsive.dart';
import '../models/trip_point.dart';
import '../providers/marker_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/trip_provider.dart';
import '../providers/voice_pack_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_container.dart';
import '../widgets/map_widgets.dart';
import 'main_screen.dart';
import 'marker_edit_screen.dart';

class DriveScreen extends StatefulWidget {
  const DriveScreen({super.key});

  @override
  State<DriveScreen> createState() => _DriveScreenState();
}

class _DriveScreenState extends State<DriveScreen> {
  final MapController _mapController = MapController();
  MapLayerStyle _style = MapLayerStyle.streets;
  bool _follow = true;
  bool _mapReady = false;
  bool _hasCenteredOnce = false;
  LatLng? _lastCameraTarget;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final trip = context.read<TripProvider>();
      if (trip.latitude == null) {
        unawaited(trip.locateCurrent(requestPermission: false));
      }
    });
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _toggleTrip() async {
    final trip = context.read<TripProvider>();
    if (trip.isRecording) {
      final summary = await trip.stopTrip();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(summary)),
      );
      return;
    }
    final ok = await trip.startTrip();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(trip.errorMessage ?? 'Gagal memulai perjalanan.'),
        ),
      );
    } else if (mounted) {
      setState(() => _follow = true);
    }
  }

  Future<void> _markHazard() async {
    final trip = context.read<TripProvider>();
    final ok = await trip.markHazardManually();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trip.errorMessage ?? 'Gagal menandai bahaya.')),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Penanda bahaya ditambahkan di lokasi ini.')),
    );
  }

  Future<void> _recenter() async {
    final trip = context.read<TripProvider>();
    if (trip.latitude == null || trip.longitude == null) {
      final ok = await trip.locateCurrent();
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(trip.errorMessage ?? 'Lokasi belum tersedia.'),
          ),
        );
        return;
      }
    }
    final lat = trip.latitude;
    final lng = trip.longitude;
    if (lat == null || lng == null) return;
    final target = LatLng(lat, lng);
    setState(() {
      _follow = true;
      _lastCameraTarget = target;
    });
    if (_mapReady) {
      final zoom = _mapController.camera.zoom < 13
          ? 16.0
          : _mapController.camera.zoom;
      _mapController.move(target, zoom);
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = context.watch<TripProvider>();
    final markersProvider = context.watch<MarkerProvider>();
    final settings = context.watch<SettingsProvider>();
    final voicePacks = context.watch<VoicePackProvider>();
    final markers = markersProvider.markers;

    final currentLat = trip.latitude;
    final currentLng = trip.longitude;
    final hasLocation = currentLat != null && currentLng != null;
    final currentPoint = hasLocation ? LatLng(currentLat, currentLng) : null;
    final track = trip.liveTrack;
    final trackPoints = track
        .map((TripPoint p) => LatLng(p.latitude, p.longitude))
        .toList(growable: false);

    if (_follow &&
        _mapReady &&
        currentPoint != null &&
        currentPoint != _lastCameraTarget) {
      _lastCameraTarget = currentPoint;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_mapReady) return;
        final zoom = _hasCenteredOnce
            ? (_mapController.camera.zoom < 12 ? 16.0 : _mapController.camera.zoom)
            : 16.5;
        _hasCenteredOnce = true;
        _mapController.move(currentPoint, zoom);
      });
    }

    final bottomOffset =
        Responsive.bottomNavClearance(
          context,
          phoneNavHeight: MainScreen.navClearance,
        ) +
        (Responsive.useSideRail(context) ? 12 : 0);
    final topInset = MediaQuery.paddingOf(context).top;

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: AppTheme.softOf(context)),
        RepaintBoundary(
          child: FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: currentPoint ?? kDefaultMapCenter,
            initialZoom: hasLocation ? 16.5 : kDefaultMapZoom,
            minZoom: 3,
            maxZoom: 20,
            backgroundColor: Colors.transparent,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: () {
              _mapReady = true;
              if (_follow && currentPoint != null && !_hasCenteredOnce) {
                _hasCenteredOnce = true;
                _lastCameraTarget = currentPoint;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted) return;
                  _mapController.move(currentPoint, 16.5);
                });
              }
            },
            onPositionChanged: (camera, hasGesture) {
              if (hasGesture && _follow) {
                setState(() => _follow = false);
              }
            },
          ),
          children: [
            ...buildBaseMapLayers(_style),
            if (hasLocation && trip.accuracy > 0 && trip.accuracy < 600)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: currentPoint!,
                    radius: trip.accuracy,
                    useRadiusInMeter: true,
                    color: AppTheme.iosBlue.withValues(alpha: 0.09),
                    borderColor: AppTheme.iosBlue.withValues(alpha: 0.28),
                    borderStrokeWidth: 1.2,
                  ),
                ],
              ),
            CircleLayer(
              circles: [
                for (final marker in markers)
                  if (marker.active)
                    CircleMarker(
                      point: LatLng(marker.latitude, marker.longitude),
                      radius: marker.radiusM,
                      useRadiusInMeter: true,
                      color: AppTheme.iosOrange.withValues(alpha: 0.13),
                      borderColor: AppTheme.iosOrange.withValues(alpha: 0.5),
                      borderStrokeWidth: 1.2,
                    ),
              ],
            ),
            if (trackPoints.length >= 2)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: trackPoints,
                    strokeWidth: 5.5,
                    color: AppTheme.iosBlue,
                    borderStrokeWidth: 2.2,
                    borderColor: Colors.white.withValues(alpha: 0.86),
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                for (final marker in markers)
                  Marker(
                    point: LatLng(marker.latitude, marker.longitude),
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => MarkerEditScreen(marker: marker),
                          ),
                        );
                      },
                      child: Center(
                        child: HazardMapPin(
                          type: marker.type,
                          active: marker.active,
                        ),
                      ),
                    ),
                  ),
                if (hasLocation)
                  Marker(
                    point: currentPoint!,
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    child: CurrentLocationMarker(
                      headingDegrees: trip.heading,
                    ),
                  ),
              ],
            ),
          ],
        ),
        ),

        // Header kaca.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: GlassContainer(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      borderRadius: 22,
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: AppTheme.iosBlue.withValues(alpha: 0.13),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              trip.isRecording
                                  ? Icons.fiber_manual_record_rounded
                                  : Icons.explore_rounded,
                              size: 19,
                              color: trip.isRecording
                                  ? AppTheme.iosRed
                                  : AppTheme.iosBlue,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Berkendara',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  '${trip.isRecording ? 'Merekam perjalanan' : 'Siap merekam GPS'} • '
                                  '${voicePacks.activePack?.name ?? 'Paket suara belum ada'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: AppTheme.muteOf(context),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: (trip.isRecording
                                      ? AppTheme.iosRed
                                      : AppTheme.iosGreen)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    color: trip.isRecording
                                        ? AppTheme.iosRed
                                        : AppTheme.iosGreen,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  trip.isRecording ? 'REC' : 'SIAP',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    color: trip.isRecording
                                        ? AppTheme.iosRed
                                        : const Color(0xFF1E8E3E),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Pemilih jenis peta.
        Positioned(
          top: topInset + 76,
          left: 12,
          child: MapStyleSwitcher(
            value: _style,
            onChanged: (value) => setState(() => _style = value),
          ),
        ),
        Positioned(
          top: topInset + 124,
          left: 12,
          child: const MapAttribution(),
        ),

        // Kontrol peta kanan.
        Positioned(
          top: topInset + 76,
          right: 12,
          child: Column(
            children: [
              MapRoundButton(
                icon: _follow
                    ? Icons.my_location_rounded
                    : Icons.location_searching_rounded,
                tooltip: 'Ikuti lokasi saya',
                onPressed: _recenter,
                active: _follow,
              ),
            ],
          ),
        ),

        // HUD bawah gaya pemutar rute.
        Positioned(
          left: 12,
          right: 12,
          bottom: bottomOffset,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 560,
                maxHeight: MediaQuery.sizeOf(context).height * 0.58,
              ),
              child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              child: GlassContainer(
                padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
                borderRadius: 28,
                opacity: 0.82,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          flex: 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'KECEPATAN',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.7,
                                  color: AppTheme.muteOf(context),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    trip.currentSpeedKmh.toStringAsFixed(0),
                                    style: TextStyle(
                                      fontSize: 46,
                                      height: 1,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -2.4,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                      color: AppTheme.inkOf(context),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 4,
                                      bottom: 5,
                                    ),
                                    child: Text(
                                      'km/j',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.muteOf(context),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 42,
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          color: AppTheme.lineOf(context),
                        ),
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'KOORDINAT',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.7,
                                  color: AppTheme.muteOf(context),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                hasLocation
                                    ? currentLat.toStringAsFixed(5)
                                    : '—',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              Text(
                                hasLocation
                                    ? currentLng.toStringAsFixed(5)
                                    : '—',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.muteOf(context),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.only(top: 8),
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: AppTheme.lineOf(context)),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _HudStat(
                              label: 'Jarak',
                              value: formatDistanceKm(trip.distanceKm),
                            ),
                          ),
                          Expanded(
                            child: _HudStat(
                              label: 'Durasi',
                              value: formatDuration(trip.elapsed.inSeconds),
                            ),
                          ),
                          Expanded(
                            child: _HudStat(
                              label: 'Rata-rata',
                              value: '${trip.avgSpeedKmh.toStringAsFixed(0)} km/j',
                            ),
                          ),
                          Expanded(
                            child: _HudStat(
                              label: 'Maks',
                              value:
                                  '${trip.maxSpeedKmh.toStringAsFixed(0)} km/j',
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (trip.nextMarker != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.iosOrange.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              size: 17,
                              color: AppTheme.iosOrange,
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                '${trip.nextMarker!.label} • '
                                '${trip.nextMarkerDistanceM?.round() ?? 0} m lagi',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              trip.nextMarker!.type.label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.muteOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 11),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: SizedBox(
                            height: 46,
                            child: FilledButton.icon(
                              onPressed: trip.isStartingTrip
                                  ? null
                                  : _toggleTrip,
                              style: FilledButton.styleFrom(
                                backgroundColor: trip.isRecording
                                    ? AppTheme.iosRed
                                    : AppTheme.iosBlue,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                              ),
                              icon: Icon(
                                trip.isRecording
                                    ? Icons.stop_rounded
                                    : Icons.play_arrow_rounded,
                                size: 20,
                              ),
                              label: Text(
                                trip.isRecording
                                    ? 'Berhenti & Simpan'
                                    : 'Mulai Perjalanan',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 46,
                            child: OutlinedButton.icon(
                              onPressed: _markHazard,
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.iosOrange,
                                side: BorderSide(
                                  color: AppTheme.iosOrange.withValues(
                                    alpha: 0.5,
                                  ),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              icon: const Icon(
                                Icons.add_location_alt_outlined,
                                size: 18,
                              ),
                              label: const Text(
                                'Tandai Bahaya',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          trip.isSpeaking
                              ? Icons.volume_up_rounded
                              : Icons.graphic_eq_rounded,
                          size: 16,
                          color: trip.isSpeaking
                              ? AppTheme.iosBlue
                              : AppTheme.muteOf(context),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            trip.alertStatusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.muteOf(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Batas ${settings.speedLimitKmh.round()} km/j',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.muteOf(context),
                          ),
                        ),
                      ],
                    ),
                    if (trip.errorMessage != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 15,
                            color: AppTheme.iosOrange,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              trip.errorMessage!,
                              style: const TextStyle(
                                color: AppTheme.iosOrange,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        ),
      ],
    );
  }
}

class _HudStat extends StatelessWidget {
  final String label;
  final String value;

  const _HudStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: AppTheme.muteOf(context),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w800,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
