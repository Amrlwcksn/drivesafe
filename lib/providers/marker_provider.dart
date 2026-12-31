import 'package:material_ui/material_ui.dart';

import '../models/hazard_marker.dart';
import '../services/database_service.dart';

class MarkerProvider with ChangeNotifier {
  final DatabaseService _db;
  List<HazardMarker> _markers = [];
  bool _loaded = false;
  String? _lastError;

  MarkerProvider(this._db);

  List<HazardMarker> get markers => List.unmodifiable(_markers);
  List<HazardMarker> get activeMarkers =>
      _markers.where((m) => m.active).toList(growable: false);
  bool get loaded => _loaded;
  String? get lastError => _lastError;

  Future<void> load() async {
    try {
      _markers = await _db.getMarkers();
      _lastError = null;
    } catch (e) {
      _lastError = e.toString();
      _markers = [];
    }
    _loaded = true;
    notifyListeners();
  }

  static String? validate({
    required double latitude,
    required double longitude,
    required double radiusM,
  }) {
    if (latitude < -90 || latitude > 90) {
      return 'Latitude harus antara -90 dan 90.';
    }
    if (longitude < -180 || longitude > 180) {
      return 'Longitude harus antara -180 dan 180.';
    }
    if (radiusM <= 0) {
      return 'Radius harus lebih dari 0 meter.';
    }
    return null;
  }

  Future<int?> addMarker({
    required String label,
    required HazardType type,
    required double latitude,
    required double longitude,
    required double radiusM,
    String? voiceText,
    bool active = true,
  }) async {
    final validation = validate(
      latitude: latitude,
      longitude: longitude,
      radiusM: radiusM,
    );
    if (validation != null) {
      _lastError = validation;
      notifyListeners();
      return null;
    }
    final now = DateTime.now();
    final trimmedLabel = label.trim().isEmpty ? 'Bahaya' : label.trim();
    final marker = HazardMarker(
      label: trimmedLabel,
      type: type,
      latitude: latitude,
      longitude: longitude,
      radiusM: radiusM,
      voiceText: (voiceText == null || voiceText.trim().isEmpty)
          ? HazardMarker.defaultVoiceText(trimmedLabel)
          : voiceText.trim(),
      active: active,
      createdAt: now,
      updatedAt: now,
    );
    try {
      final id = await _db.insertMarker(marker);
      await load();
      return id;
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return null;
    }
  }

  /// Dipakai perintah suara "tandai bahaya".
  Future<int?> addQuickHazard({
    required double latitude,
    required double longitude,
    required double defaultRadiusM,
  }) {
    return addMarker(
      label: 'Bahaya',
      type: HazardType.lainnya,
      latitude: latitude,
      longitude: longitude,
      radiusM: defaultRadiusM,
      voiceText: HazardMarker.defaultVoiceText('Bahaya'),
      active: true,
    );
  }

  Future<bool> updateMarker(HazardMarker marker) async {
    final validation = validate(
      latitude: marker.latitude,
      longitude: marker.longitude,
      radiusM: marker.radiusM,
    );
    if (validation != null) {
      _lastError = validation;
      notifyListeners();
      return false;
    }
    if (marker.id == null) {
      _lastError = 'Penanda belum tersimpan.';
      notifyListeners();
      return false;
    }
    final trimmedLabel = marker.label.trim().isEmpty
        ? 'Bahaya'
        : marker.label.trim();
    final updated = marker.copyWith(
      label: trimmedLabel,
      voiceText: marker.voiceText.trim().isEmpty
          ? HazardMarker.defaultVoiceText(trimmedLabel)
          : marker.voiceText.trim(),
      updatedAt: DateTime.now(),
    );
    try {
      await _db.updateMarker(updated);
      await load();
      return true;
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> setActive(HazardMarker marker, bool active) async {
    return updateMarker(marker.copyWith(active: active));
  }

  Future<bool> deleteMarker(int id) async {
    try {
      await _db.deleteMarker(id);
      await load();
      return true;
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<int?> duplicateMarker(HazardMarker marker) async {
    return addMarker(
      label: '${marker.label} (salinan)',
      type: marker.type,
      latitude: marker.latitude,
      longitude: marker.longitude,
      radiusM: marker.radiusM,
      voiceText: marker.voiceText,
      active: marker.active,
    );
  }
}
