import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/utils/formatters.dart';
import '../core/utils/responsive.dart';
import '../models/trip_alert.dart';
import '../models/trip_point.dart';
import '../models/trip_session.dart';
import '../providers/trip_provider.dart';
import '../services/database_service.dart';
import '../services/trip_export_service.dart';
import 'trip_replay_screen.dart';
import '../theme/app_theme.dart';
import '../widgets/app_background.dart';
import '../widgets/glass_container.dart';
import '../widgets/map_widgets.dart';

class TripDetailScreen extends StatefulWidget {
  final int tripSessionId;

  const TripDetailScreen({super.key, required this.tripSessionId});

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  final MapController _mapController = MapController();
  MapLayerStyle _mapStyle = MapLayerStyle.streets;
  bool _mapReady = false;
  TripSession? _trip;
  List<TripPoint> _points = [];
  List<TripAlert> _alerts = [];
  bool _loading = true;
  bool _exporting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final db = DatabaseService.instance;
      final trip = await db.getTripSession(widget.tripSessionId);
      final points = await db.getTripPoints(widget.tripSessionId);
      final alerts = await db.getTripAlerts(widget.tripSessionId);
      if (!mounted) return;
      setState(() {
        _trip = trip;
        _points = points;
        _alerts = alerts;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  List<LatLng> get _routePoints => _points
      .map((p) => LatLng(p.latitude, p.longitude))
      .toList(growable: false);

  void _fitRoute() {
    final points = _routePoints;
    if (!_mapReady || points.isEmpty) return;
    if (points.length == 1) {
      _mapController.move(points.first, 16.5);
      return;
    }
    var minLat = points.first.latitude;
    var maxLat = minLat;
    var minLng = points.first.longitude;
    var maxLng = minLng;
    for (final p in points) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    if ((maxLat - minLat).abs() < 1e-6 && (maxLng - minLng).abs() < 1e-6) {
      _mapController.move(points.first, 16.5);
      return;
    }
    _mapController.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.all(44),
        maxZoom: 17.5,
      ),
    );
  }

  Future<void> _edit() async {
    final trip = _trip;
    if (trip == null) return;
    final result = await showModalBottomSheet<_TripEditResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (_) => GlassContainer(
        borderRadius: 28,
        padding: EdgeInsets.zero,
        opacity: 0.94,
        child: _TripEditSheet(trip: trip),
      ),
    );
    if (result == null) return;
    final durationSec = result.endedAt.difference(result.startedAt).inSeconds;
    final safeDuration = durationSec < 0 ? 0 : durationSec;
    final avg = safeDuration > 0
        ? result.distanceKm / (safeDuration / 3600)
        : 0.0;
    final updated = trip.copyWith(
      notes: result.notes,
      distanceKm: result.distanceKm,
      startedAt: result.startedAt,
      endedAt: result.endedAt,
      durationSec: safeDuration,
      avgSpeedKmh: avg,
      editedManually: true,
      updatedAt: DateTime.now(),
    );
    await DatabaseService.instance.updateTripSession(updated);
    await _load();
    if (!mounted) return;
    context.read<TripProvider>().refreshTotalDistance();
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus perjalanan?'),
        content: const Text(
          'Arsip perjalanan beserta titik rute dan log peringatannya akan '
          'dihapus permanen dari perangkat.',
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
    if (confirmed != true) return;
    await DatabaseService.instance.deleteTripSession(widget.tripSessionId);
    if (!mounted) return;
    context.read<TripProvider>().refreshTotalDistance();
    Navigator.of(context).pop();
  }

  Future<void> _exportJson() async {
    if (_exporting || _trip == null) return;
    setState(() => _exporting = true);
    try {
      final savedPath = await TripExportService().exportTripToFile(
        widget.tripSessionId,
      );
      if (!mounted) return;
      if (savedPath != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Disimpan di $savedPath')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Gagal menyimpan ke folder Download/drivesave/.'),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengunduh JSON: $e')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _openReplay() {
    final trip = _trip;
    if (trip == null || _points.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TripReplayScreen(
          trip: trip,
          points: _points,
          alerts: _alerts,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Detail Perjalanan'),
          actions: [
            if (trip != null && _points.isNotEmpty)
              IconButton(
                tooltip: 'Putar replay perjalanan',
                onPressed: _openReplay,
                icon: const Icon(Icons.play_circle_outline_rounded),
              ),
            if (trip != null)
              IconButton(
                tooltip: 'Unduh JSON',
                onPressed: _exporting ? null : _exportJson,
                icon: _exporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_rounded),
              ),
            if (trip != null)
              IconButton(
                tooltip: 'Edit perjalanan',
                onPressed: _edit,
                icon: const Icon(Icons.edit_outlined),
              ),
            if (trip != null)
              IconButton(
                tooltip: 'Hapus perjalanan',
                onPressed: _delete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  color: AppTheme.iosRed,
                ),
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Gagal memuat perjalanan: $_error',
                    style: const TextStyle(color: AppTheme.iosRed),
                  ),
                ),
              )
            : trip == null
            ? const Center(child: Text('Perjalanan tidak ditemukan.'))
            : ResponsiveCenter(
                maxWidth: 920,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                children: [
                  _buildMap(),
                  if (_points.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      onPressed: _openReplay,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: const Text('Putar Replay Perjalanan'),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _buildStats(trip),
                  const SizedBox(height: 12),
                  _buildNotes(trip),
                  if (_alerts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _buildAlerts(),
                  ],
                ],
              ),
            ),
      ),
    );
  }

  Widget _buildMap() {
    if (_points.isEmpty) {
      return GlassContainer(
        height: 200,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.map_outlined,
                size: 42,
                color: AppTheme.muteOf(context),
              ),
              const SizedBox(height: 8),
              Text(
                'Tidak ada titik rute tersimpan.',
                style: TextStyle(color: AppTheme.muteOf(context)),
              ),
            ],
          ),
        ),
      );
    }
    final latLngs = _routePoints;
    final first = latLngs.first;
    final last = latLngs.last;

    return GlassContainer(
      padding: EdgeInsets.zero,
      borderRadius: 26,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(26),
        child: SizedBox(
          height: 330,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: AppTheme.softOf(context)),
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: first,
                  initialZoom: 15,
                  initialCameraFit: latLngs.length > 1
                      ? CameraFit.coordinates(
                          coordinates: latLngs,
                          padding: const EdgeInsets.all(44),
                          maxZoom: 17.5,
                        )
                      : null,
                  minZoom: 3,
                  maxZoom: 20,
                  backgroundColor: Colors.transparent,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                  ),
                  onMapReady: () => _mapReady = true,
                ),
                children: [
                  ...buildBaseMapLayers(_mapStyle),
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: latLngs,
                        strokeWidth: 7.5,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                      Polyline(
                        points: latLngs,
                        strokeWidth: 4.2,
                        color: AppTheme.iosBlue,
                      ),
                    ],
                  ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: first,
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        child: const RouteEndpointMarker(
                          color: AppTheme.iosGreen,
                        ),
                      ),
                      if (latLngs.length > 1)
                        Marker(
                          point: last,
                          width: 42,
                          height: 42,
                          alignment: Alignment.center,
                          child: const RouteEndpointMarker(
                            color: AppTheme.iosRed,
                            isEnd: true,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
              Positioned(
                top: 10,
                left: 10,
                child: MapStyleSwitcher(
                  value: _mapStyle,
                  onChanged: (value) => setState(() => _mapStyle = value),
                ),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: MapRoundButton(
                  icon: Icons.fit_screen_rounded,
                  tooltip: 'Tampilkan seluruh rute',
                  size: 42,
                  onPressed: _fitRoute,
                ),
              ),
              const Positioned(
                bottom: 10,
                left: 10,
                child: MapAttribution(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStats(TripSession trip) {
    final items = <({IconData icon, String label, String value})>[
      (
        icon: Icons.route_rounded,
        label: 'Jarak',
        value: formatDistanceKm(trip.distanceKm),
      ),
      (
        icon: Icons.timer_outlined,
        label: 'Durasi',
        value: formatDuration(trip.durationSec),
      ),
      (
        icon: Icons.speed_rounded,
        label: 'Kecepatan rata-rata',
        value: '${trip.avgSpeedKmh.toStringAsFixed(1)} km/j',
      ),
      (
        icon: Icons.bolt_rounded,
        label: 'Kecepatan maksimal',
        value: '${trip.maxSpeedKmh.toStringAsFixed(1)} km/j',
      ),
      (
        icon: Icons.play_circle_outline_rounded,
        label: 'Mulai',
        value: formatDateTime(trip.startedAt),
      ),
      (
        icon: Icons.flag_outlined,
        label: 'Selesai',
        value: formatDateTime(trip.endedAt),
      ),
      (
        icon: Icons.scatter_plot_rounded,
        label: 'Titik rute',
        value: '${_points.length} titik',
      ),
    ];

    return GlassContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.insights_rounded,
                size: 19,
                color: AppTheme.iosBlue,
              ),
              const SizedBox(width: 8),
              const Text(
                'Statistik',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
              if (trip.editedManually) ...[
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.iosOrange.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text(
                    'Diedit manual',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.iosOrange,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth = (constraints.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final item in items)
                    SizedBox(
                      width: tileWidth,
                      child: _StatTile(
                        icon: item.icon,
                        label: item.label,
                        value: item.value,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildNotes(TripSession trip) {
    return GlassContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.notes_rounded,
                size: 19,
                color: AppTheme.iosBlue,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Catatan',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              TextButton.icon(
                onPressed: _edit,
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Edit'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            trip.notes.trim().isEmpty ? 'Belum ada catatan.' : trip.notes,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: trip.notes.trim().isEmpty
                  ? AppTheme.muteOf(context)
                  : AppTheme.inkOf(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlerts() {
    return GlassContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 19,
                color: AppTheme.iosOrange,
              ),
              const SizedBox(width: 8),
              const Text(
                'Peringatan tercatat',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
              const Spacer(),
              Text(
                '${_alerts.length}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.muteOf(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ..._alerts.map(
            (alert) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppTheme.iosOrange,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      alert.snapshotLabel,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    formatDateTime(alert.triggeredAt),
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.muteOf(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 10, 10, 10),
      decoration: BoxDecoration(
        color: AppTheme.softOf(context).withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: AppTheme.muteOf(context)),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.1,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.muteOf(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _TripEditResult {
  final String notes;
  final double distanceKm;
  final DateTime startedAt;
  final DateTime endedAt;

  const _TripEditResult({
    required this.notes,
    required this.distanceKm,
    required this.startedAt,
    required this.endedAt,
  });
}

class _TripEditSheet extends StatefulWidget {
  final TripSession trip;

  const _TripEditSheet({required this.trip});

  @override
  State<_TripEditSheet> createState() => _TripEditSheetState();
}

class _TripEditSheetState extends State<_TripEditSheet> {
  late final TextEditingController _notesController;
  late final TextEditingController _distanceController;
  late DateTime _startedAt;
  late DateTime _endedAt;
  String? _error;

  @override
  void initState() {
    super.initState();
    _notesController = TextEditingController(text: widget.trip.notes);
    _distanceController = TextEditingController(
      text: widget.trip.distanceKm.toStringAsFixed(2),
    );
    _startedAt = widget.trip.startedAt;
    _endedAt = widget.trip.endedAt;
  }

  @override
  void dispose() {
    _notesController.dispose();
    _distanceController.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime({required bool start}) async {
    final current = start ? _startedAt : _endedAt;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null || !mounted) return;
    final combined = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    setState(() {
      if (start) {
        _startedAt = combined;
      } else {
        _endedAt = combined;
      }
    });
  }

  void _save() {
    final distanceText = _distanceController.text.trim().replaceAll(',', '.');
    final distance = double.tryParse(distanceText);
    if (distance == null || distance < 0) {
      setState(() => _error = 'Jarak harus berupa angka 0 atau lebih.');
      return;
    }
    if (_endedAt.isBefore(_startedAt)) {
      setState(() => _error = 'Waktu selesai tidak boleh sebelum waktu mulai.');
      return;
    }
    Navigator.of(context).pop(
      _TripEditResult(
        notes: _notesController.text.trim(),
        distanceKm: distance,
        startedAt: _startedAt,
        endedAt: _endedAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.muteOf(context).withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Edit Perjalanan',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _notesController,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Catatan'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _distanceController,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Jarak (km)'),
            ),
            const SizedBox(height: 12),
            _DateTimeTile(
              label: 'Waktu mulai',
              value: formatDateTime(_startedAt),
              onTap: () => _pickDateTime(start: true),
            ),
            const SizedBox(height: 8),
            _DateTimeTile(
              label: 'Waktu selesai',
              value: formatDateTime(_endedAt),
              onTap: () => _pickDateTime(start: false),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: AppTheme.iosRed, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Batal'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _save,
                    child: const Text('Simpan'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DateTimeTile extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  const _DateTimeTile({
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.softOf(context).withValues(alpha: 0.6),
          border: Border.all(
            color: AppTheme.lineOf(context).withValues(alpha: 0.8),
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      color: AppTheme.muteOf(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            const Icon(Icons.edit_calendar_outlined, size: 20),
          ],
        ),
      ),
    );
  }
}
