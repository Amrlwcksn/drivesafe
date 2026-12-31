import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/hazard_marker.dart';
import '../providers/marker_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/trip_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/app_background.dart';
import '../widgets/glass_container.dart';
import '../widgets/map_widgets.dart';

class MarkerEditScreen extends StatefulWidget {
  final HazardMarker? marker;
  final double? initialLatitude;
  final double? initialLongitude;

  const MarkerEditScreen({
    super.key,
    this.marker,
    this.initialLatitude,
    this.initialLongitude,
  });

  @override
  State<MarkerEditScreen> createState() => _MarkerEditScreenState();
}

class _MarkerEditScreenState extends State<MarkerEditScreen> {
  late final TextEditingController _labelController;
  late final TextEditingController _latController;
  late final TextEditingController _lngController;
  late final TextEditingController _voiceController;
  final MapController _mapController = MapController();
  late HazardType _type;
  late double _radiusM;
  late bool _active;
  MapLayerStyle _mapStyle = MapLayerStyle.streets;
  bool _mapReady = false;
  String? _error;
  bool _saving = false;

  bool get _isEdit => widget.marker != null;

  @override
  void initState() {
    super.initState();
    final marker = widget.marker;
    final settings = context.read<SettingsProvider>();
    final trip = context.read<TripProvider>();
    _labelController = TextEditingController(
      text: marker?.label ?? 'Bahaya',
    );
    final initialLat =
        marker?.latitude ?? widget.initialLatitude ?? trip.latitude;
    final initialLng =
        marker?.longitude ?? widget.initialLongitude ?? trip.longitude;
    _latController = TextEditingController(
      text: initialLat?.toStringAsFixed(6) ?? '',
    );
    _lngController = TextEditingController(
      text: initialLng?.toStringAsFixed(6) ?? '',
    );
    _voiceController = TextEditingController(text: marker?.voiceText ?? '');
    _type = marker?.type ?? HazardType.lainnya;
    _radiusM = (marker?.radiusM ?? settings.hazardRadiusDefaultM).clamp(
      50,
      1000,
    ).toDouble();
    _active = marker?.active ?? true;
  }

  @override
  void dispose() {
    _labelController.dispose();
    _latController.dispose();
    _lngController.dispose();
    _voiceController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  LatLng? get _pickedPoint {
    final lat = double.tryParse(
      _latController.text.trim().replaceAll(',', '.'),
    );
    final lng = double.tryParse(
      _lngController.text.trim().replaceAll(',', '.'),
    );
    if (lat == null || lng == null) return null;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return null;
    return LatLng(lat, lng);
  }

  LatLng get _initialMapCenter {
    final picked = _pickedPoint;
    if (picked != null) return picked;
    final trip = context.read<TripProvider>();
    if (trip.latitude != null && trip.longitude != null) {
      return LatLng(trip.latitude!, trip.longitude!);
    }
    return kDefaultMapCenter;
  }

  void _setCoordinates(double lat, double lng) {
    _latController.text = lat.toStringAsFixed(6);
    _lngController.text = lng.toStringAsFixed(6);
    setState(() => _error = null);
  }

  Future<void> _pickCurrentLocation() async {
    final trip = context.read<TripProvider>();
    final wasAvailable = trip.latitude != null && trip.longitude != null;
    final ok = wasAvailable || await trip.locateCurrent();
    if (!mounted) return;
    final lat = trip.latitude;
    final lng = trip.longitude;
    if (!ok || lat == null || lng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(trip.errorMessage ?? 'Lokasi belum tersedia.')),
      );
      return;
    }
    _setCoordinates(lat, lng);
    if (_mapReady) {
      _mapController.move(LatLng(lat, lng), 16.5);
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final latText = _latController.text.trim().replaceAll(',', '.');
    final lngText = _lngController.text.trim().replaceAll(',', '.');
    final lat = double.tryParse(latText);
    final lng = double.tryParse(lngText);
    if (lat == null || lng == null) {
      setState(() => _error = 'Latitude dan longitude harus berupa angka.');
      return;
    }
    final validation = MarkerProvider.validate(
      latitude: lat,
      longitude: lng,
      radiusM: _radiusM,
    );
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }

    _saving = true;
    setState(() => _error = null);
    final provider = context.read<MarkerProvider>();
    final label = _labelController.text.trim().isEmpty
        ? 'Bahaya'
        : _labelController.text.trim();
    final voiceText = _voiceController.text.trim().isEmpty
        ? HazardMarker.defaultVoiceText(label)
        : _voiceController.text.trim();

    bool success;
    if (_isEdit) {
      final updated = widget.marker!.copyWith(
        label: label,
        type: _type,
        latitude: lat,
        longitude: lng,
        radiusM: _radiusM,
        voiceText: voiceText,
        active: _active,
        updatedAt: DateTime.now(),
      );
      success = await provider.updateMarker(updated);
    } else {
      final id = await provider.addMarker(
        label: label,
        type: _type,
        latitude: lat,
        longitude: lng,
        radiusM: _radiusM,
        voiceText: voiceText,
        active: _active,
      );
      success = id != null;
    }

    if (!mounted) return;
    _saving = false;
    if (success) {
      Navigator.of(context).pop();
    } else {
      setState(
        () => _error = provider.lastError ?? 'Gagal menyimpan penanda.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final labelText = _labelController.text.trim().isEmpty
        ? 'Bahaya'
        : _labelController.text.trim();
    final autoVoice = HazardMarker.defaultVoiceText(labelText);
    final picked = _pickedPoint;

    return AppBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(_isEdit ? 'Edit Penanda' : 'Tambah Penanda'),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            // Pemilih lokasi di peta.
            GlassContainer(
              padding: EdgeInsets.zero,
              borderRadius: 24,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Column(
                  children: [
                    SizedBox(
                      height: 240,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: AppTheme.softOf(context)),
                          FlutterMap(
                            mapController: _mapController,
                            options: MapOptions(
                              initialCenter: _initialMapCenter,
                              initialZoom: picked != null ? 15.5 : 12,
                              minZoom: 3,
                              maxZoom: 20,
                              backgroundColor: Colors.transparent,
                              interactionOptions: const InteractionOptions(
                                flags:
                                    InteractiveFlag.all &
                                    ~InteractiveFlag.rotate,
                              ),
                              onMapReady: () => _mapReady = true,
                              onTap: (_, point) => _setCoordinates(
                                point.latitude,
                                point.longitude,
                              ),
                            ),
                            children: [
                              ...buildBaseMapLayers(_mapStyle),
                              if (picked != null)
                                CircleLayer(
                                  circles: [
                                    CircleMarker(
                                      point: picked,
                                      radius: _radiusM,
                                      useRadiusInMeter: true,
                                      color: AppTheme.iosOrange.withValues(
                                        alpha: 0.14,
                                      ),
                                      borderColor: AppTheme.iosOrange.withValues(
                                        alpha: 0.6,
                                      ),
                                      borderStrokeWidth: 1.4,
                                    ),
                                  ],
                                ),
                              if (picked != null)
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: picked,
                                      width: 52,
                                      height: 52,
                                      alignment: Alignment.center,
                                      child: HazardMapPin(
                                        type: _type,
                                        active: _active,
                                        selected: true,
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
                              onChanged: (value) =>
                                  setState(() => _mapStyle = value),
                            ),
                          ),
                          Positioned(
                            top: 10,
                            right: 10,
                            child: MapRoundButton(
                              icon: Icons.my_location_rounded,
                              tooltip: 'Gunakan lokasi saya',
                              active: true,
                              size: 40,
                              onPressed: _pickCurrentLocation,
                            ),
                          ),
                          Positioned(
                            bottom: 8,
                            left: 10,
                            child: IgnorePointer(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.glassOf(
                                    context,
                                    opacity: 0.78,
                                  ),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.touch_app_rounded,
                                      size: 13,
                                      color: AppTheme.muteOf(context),
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      'Ketuk peta untuk memilih titik',
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.muteOf(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            GlassContainer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _labelController,
                    onChanged: (_) => setState(() {}),
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Label / nama penanda',
                      hintText: 'Contoh: Polisi tidur depan pasar',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<HazardType>(
                    initialValue: _type,
                    decoration: const InputDecoration(
                      labelText: 'Tipe',
                    ),
                    items: HazardType.values
                        .map(
                          (t) => DropdownMenuItem(
                            value: t,
                            child: Text(t.label),
                          ),
                        )
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _type = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _latController,
                          onChanged: (_) => setState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Latitude',
                            hintText: '-6.200000',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: _lngController,
                          onChanged: (_) => setState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                            signed: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Longitude',
                            hintText: '106.816666',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text(
                        'Radius',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      Text(
                        '${_radiusM.round()} meter',
                        style: const TextStyle(
                          color: AppTheme.iosBlue,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _radiusM,
                    min: 50,
                    max: 1000,
                    divisions: 95,
                    label: '${_radiusM.round()} m',
                    onChanged: (value) => setState(() => _radiusM = value),
                  ),
                  TextField(
                    controller: _voiceController,
                    decoration: InputDecoration(
                      labelText: 'Teks suara (opsional)',
                      hintText: autoVoice,
                      helperText: 'Kosongkan untuk otomatis: "$autoVoice"',
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Penanda aktif'),
                    subtitle: const Text(
                      'Hanya penanda aktif yang diumumkan saat berkendara',
                    ),
                    value: _active,
                    onChanged: (value) => setState(() => _active = value),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              GlassContainer(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                borderRadius: 16,
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: AppTheme.iosRed,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: AppTheme.iosRed,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  _saving ? 'Menyimpan...' : 'Simpan Penanda',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
