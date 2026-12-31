import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/responsive.dart';
import '../models/hazard_marker.dart';
import '../providers/marker_provider.dart';
import '../providers/trip_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/glass_container.dart';
import '../widgets/map_widgets.dart';
import 'main_screen.dart';
import 'marker_edit_screen.dart';

class MarkersScreen extends StatefulWidget {
  const MarkersScreen({super.key});

  @override
  State<MarkersScreen> createState() => _MarkersScreenState();
}

class _MarkersScreenState extends State<MarkersScreen> {
  final MapController _mapController = MapController();
  MapLayerStyle _style = MapLayerStyle.streets;
  bool _mapReady = false;
  int? _selectedMarkerId;

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  LatLng get _fallbackCenter {
    final trip = context.read<TripProvider>();
    if (trip.latitude != null && trip.longitude != null) {
      return LatLng(trip.latitude!, trip.longitude!);
    }
    return kDefaultMapCenter;
  }

  Future<void> _openEdit({
    HazardMarker? marker,
    double? initialLat,
    double? initialLng,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MarkerEditScreen(
          marker: marker,
          initialLatitude: initialLat,
          initialLongitude: initialLng,
        ),
      ),
    );
    if (!mounted) return;
    final markers = context.read<MarkerProvider>().markers;
    if (_selectedMarkerId != null &&
        !markers.any((m) => m.id == _selectedMarkerId)) {
      setState(() => _selectedMarkerId = null);
    }
  }

  Future<void> _confirmDelete(HazardMarker marker) async {
    final provider = context.read<MarkerProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus penanda?'),
        content: Text(
          'Penanda "${marker.label}" akan dihapus. Log peringatan lama tetap '
          'tersimpan di arsip perjalanan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.iosRed),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || marker.id == null) return;
    await provider.deleteMarker(marker.id!);
    if (!mounted) return;
    if (_selectedMarkerId == marker.id) {
      setState(() => _selectedMarkerId = null);
    }
  }

  void _selectMarker(HazardMarker marker, {bool center = true}) {
    setState(() => _selectedMarkerId = marker.id);
    if (center && marker.id != null && _mapReady) {
      final target = LatLng(marker.latitude, marker.longitude);
      final zoom = _mapController.camera.zoom < 14
          ? 16.0
          : _mapController.camera.zoom;
      _mapController.move(target, zoom);
    }
  }

  void _fitMarkers(List<HazardMarker> markers) {
    if (!_mapReady || markers.isEmpty) return;
    final points = markers
        .map((m) => LatLng(m.latitude, m.longitude))
        .toList(growable: false);
    final bottom = MediaQuery.paddingOf(context).bottom + MainScreen.navClearance;
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: EdgeInsets.fromLTRB(54, 160, 54, bottom + 250),
        maxZoom: 16.5,
      ),
    );
  }

  Future<void> _locateCurrent() async {
    final trip = context.read<TripProvider>();
    if (trip.latitude == null || trip.longitude == null || trip.accuracy <= 0) {
      final ok = await trip.locateCurrent();
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(trip.errorMessage ?? 'Lokasi belum tersedia.')),
        );
        return;
      }
    }
    final lat = trip.latitude;
    final lng = trip.longitude;
    if (lat == null || lng == null || !_mapReady) return;
    _mapController.move(LatLng(lat, lng), 16);
  }

  Future<void> _addMarker() async {
    final trip = context.read<TripProvider>();
    double? lat = trip.latitude;
    double? lng = trip.longitude;
    if (lat == null || lng == null) {
      final center = _mapReady
          ? _mapController.camera.center
          : _fallbackCenter;
      lat = center.latitude;
      lng = center.longitude;
    }
    await _openEdit(initialLat: lat, initialLng: lng);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MarkerProvider>();
    final trip = context.watch<TripProvider>();
    final markers = provider.markers;
    final selected = _selectedMarkerId == null
        ? null
        : markers
              .where((m) => m.id == _selectedMarkerId)
              .cast<HazardMarker?>()
              .firstWhere((m) => true, orElse: () => null);

    final hasCurrent = trip.latitude != null && trip.longitude != null;
    final currentPoint = hasCurrent
        ? LatLng(trip.latitude!, trip.longitude!)
        : null;
    final initialCenter =
        currentPoint ??
        (markers.isNotEmpty
            ? LatLng(markers.first.latitude, markers.first.longitude)
            : kDefaultMapCenter);
    final initialZoom = markers.isNotEmpty || hasCurrent ? 14.0 : 5.5;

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
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: initialCenter,
            initialZoom: initialZoom,
            minZoom: 3,
            maxZoom: 20,
            backgroundColor: Colors.transparent,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: () {
              _mapReady = true;
            },
            onTap: (_, _) {
              if (_selectedMarkerId != null) {
                setState(() => _selectedMarkerId = null);
              }
            },
            onLongPress: (_, point) {
              _openEdit(
                initialLat: point.latitude,
                initialLng: point.longitude,
              );
            },
          ),
          children: [
            ...buildBaseMapLayers(_style),

            // Lingkaran radius penanda.
            CircleLayer(
              circles: [
                for (final marker in markers)
                  CircleMarker(
                    point: LatLng(marker.latitude, marker.longitude),
                    radius: marker.radiusM,
                    useRadiusInMeter: true,
                    color: (marker.active
                            ? AppTheme.iosOrange
                            : AppTheme.iosGrey)
                        .withValues(
                          alpha: marker.id == _selectedMarkerId ? 0.2 : 0.11,
                        ),
                    borderColor: (marker.active
                            ? AppTheme.iosOrange
                            : AppTheme.iosGrey)
                        .withValues(
                          alpha: marker.id == _selectedMarkerId ? 0.8 : 0.45,
                        ),
                    borderStrokeWidth: marker.id == _selectedMarkerId ? 2 : 1.2,
                  ),
              ],
            ),

            // Lingkaran akurasi lokasi saat ini.
            if (currentPoint != null && trip.accuracy > 0 && trip.accuracy < 600)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: currentPoint,
                    radius: trip.accuracy,
                    useRadiusInMeter: true,
                    color: AppTheme.iosBlue.withValues(alpha: 0.1),
                    borderColor: AppTheme.iosBlue.withValues(alpha: 0.3),
                    borderStrokeWidth: 1.2,
                  ),
                ],
              ),

            MarkerLayer(
              markers: [
                for (final marker in markers)
                  Marker(
                    point: LatLng(marker.latitude, marker.longitude),
                    width: 50,
                    height: 50,
                    alignment: Alignment.center,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _selectMarker(marker),
                      onDoubleTap: () => _openEdit(marker: marker),
                      child: Center(
                        child: HazardMapPin(
                          type: marker.type,
                          active: marker.active,
                          selected: marker.id == _selectedMarkerId,
                        ),
                      ),
                    ),
                  ),
                if (currentPoint != null)
                  Marker(
                    point: currentPoint,
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    child: CurrentLocationMarker(
                      headingDegrees: trip.heading,
                    ),
                  ),
              ],
            ),
          ],
        ),

        // Header kaca mengambang.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: GlassContainer(
                padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                borderRadius: 22,
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppTheme.iosOrange.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.warning_amber_rounded,
                        size: 19,
                        color: AppTheme.iosOrange,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Penanda Bahaya',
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
                            markers.isEmpty
                                ? 'Tekan lama peta untuk menambah penanda'
                                : '${markers.length} penanda tersimpan • tekan lama peta untuk menambah',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.muteOf(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _addMarker,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        minimumSize: const Size(0, 36),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text(
                        'Tambah',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Pemilih lapisan peta.
        Positioned(
          top: topInset + 72,
          left: 12,
          child: MapStyleSwitcher(
            value: _style,
            onChanged: (value) => setState(() => _style = value),
          ),
        ),
        Positioned(
          top: topInset + 118,
          left: 12,
          child: const MapAttribution(),
        ),

        // Kontrol peta kanan.
        Positioned(
          top: topInset + 72,
          right: 12,
          child: Column(
            children: [
              MapRoundButton(
                icon: Icons.fit_screen_rounded,
                tooltip: 'Tampilkan semua penanda',
                onPressed: () => _fitMarkers(markers),
              ),
              const SizedBox(height: 8),
              MapRoundButton(
                icon: Icons.my_location_rounded,
                tooltip: 'Lokasi saya',
                active: hasCurrent,
                onPressed: _locateCurrent,
              ),
            ],
          ),
        ),

        // Panel kaca bawah: daftar atau detail penanda terpilih.
        Positioned(
          left: 12,
          right: 12,
          bottom: bottomOffset,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 580,
                maxHeight: MediaQuery.sizeOf(context).height * 0.42,
              ),
              child: GlassContainer(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              borderRadius: 26,
              opacity: 0.84,
              child: selected != null
                  ? _SelectedMarkerPanel(
                      marker: selected,
                      onBack: () =>
                          setState(() => _selectedMarkerId = null),
                      onEdit: () => _openEdit(marker: selected),
                      onDuplicate: () =>
                          provider.duplicateMarker(selected),
                      onDelete: () => _confirmDelete(selected),
                      onToggle: (value) =>
                          provider.setActive(selected, value),
                    )
                  : _MarkerListPanel(
                      markers: markers,
                      selectedId: _selectedMarkerId,
                      onTap: (marker) => _selectMarker(marker),
                      onEdit: (marker) => _openEdit(marker: marker),
                    ),
            ),
          ),
          ),
        ),
      ],
    );
  }
}

class _MarkerListPanel extends StatelessWidget {
  final List<HazardMarker> markers;
  final int? selectedId;
  final ValueChanged<HazardMarker> onTap;
  final ValueChanged<HazardMarker> onEdit;

  const _MarkerListPanel({
    required this.markers,
    required this.selectedId,
    required this.onTap,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              'Daftar Penanda',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: AppTheme.inkOf(context),
              ),
            ),
            const Spacer(),
            Text(
              '${markers.length} lokasi',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: AppTheme.muteOf(context),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (markers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              children: [
                Icon(
                  Icons.add_location_alt_outlined,
                  size: 40,
                  color: AppTheme.muteOf(context),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Belum ada penanda bahaya',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  'Tekan Tambah untuk memilih titik di peta, atau ketuk lama '
                  'peta untuk menaruh penanda di lokasi tersebut.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.muteOf(context),
                  ),
                ),
              ],
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.only(top: 2),
              itemCount: markers.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                color: AppTheme.lineOf(context).withValues(alpha: 0.6),
              ),
              itemBuilder: (context, index) {
                final marker = markers[index];
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onTap(marker),
                    onLongPress: () => onEdit(marker),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: (marker.active
                                      ? AppTheme.iosOrange
                                      : AppTheme.iosGrey)
                                  .withValues(alpha: 0.14),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              HazardMapPin.iconFor(marker.type),
                              size: 18,
                              color: marker.active
                                  ? AppTheme.iosOrange
                                  : AppTheme.iosGrey,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  marker.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  '${marker.type.label} • radius ${marker.radiusM.round()} m'
                                  ' • ${marker.active ? 'aktif' : 'nonaktif'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w500,
                                    color: AppTheme.muteOf(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: AppTheme.muteOf(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _SelectedMarkerPanel extends StatelessWidget {
  final HazardMarker marker;
  final VoidCallback onBack;
  final VoidCallback onEdit;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final ValueChanged<bool> onToggle;

  const _SelectedMarkerPanel({
    required this.marker,
    required this.onBack,
    required this.onEdit,
    required this.onDuplicate,
    required this.onDelete,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final color = marker.active ? AppTheme.iosOrange : AppTheme.iosGrey;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: onBack,
                visualDensity: VisualDensity.compact,
                tooltip: 'Kembali ke daftar',
                icon: const Icon(Icons.arrow_back_rounded, size: 20),
              ),
              const SizedBox(width: 2),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  HazardMapPin.iconFor(marker.type),
                  size: 18,
                  color: color,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      marker.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${marker.type.label} • radius ${marker.radiusM.round()} m',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.muteOf(context),
                      ),
                    ),
                  ],
                ),
              ),
              Switch(value: marker.active, onChanged: onToggle),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${marker.latitude.toStringAsFixed(6)}, '
            '${marker.longitude.toStringAsFixed(6)}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.muteOf(context),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Suara: "${marker.voiceText}"',
            style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onEdit,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: onDuplicate,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Duplikat'),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: onDelete,
                tooltip: 'Hapus penanda',
                style: IconButton.styleFrom(
                  foregroundColor: AppTheme.iosRed,
                  backgroundColor: AppTheme.iosRed.withValues(alpha: 0.1),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
