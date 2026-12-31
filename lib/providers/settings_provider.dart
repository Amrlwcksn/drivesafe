import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsProvider with ChangeNotifier {
  double _speedLimitKmh = 60;
  double _distanceAnnounceKm = 5;
  int _distanceAnnounceMin = 15;
  double _hazardRadiusDefaultM = 200;
  double _voiceVolume = 1.5;
  bool _loaded = false;

  double get speedLimitKmh => _speedLimitKmh;
  double get distanceAnnounceKm => _distanceAnnounceKm;
  int get distanceAnnounceMin => _distanceAnnounceMin;
  double get hazardRadiusDefaultM => _hazardRadiusDefaultM;
  double get voiceVolume => _voiceVolume;
  bool get loaded => _loaded;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _speedLimitKmh = prefs.getDouble('speedLimitKmh') ?? 60;
      _distanceAnnounceKm = prefs.getDouble('distanceAnnounceKm') ?? 5;
      _distanceAnnounceMin = prefs.getInt('distanceAnnounceMin') ?? 15;
      _hazardRadiusDefaultM =
          prefs.getDouble('hazardRadiusDefaultM') ?? 200;
      _voiceVolume = (prefs.getDouble('voiceVolume') ?? 1.5)
          .clamp(0.0, 2.0)
          .toDouble();
    } catch (_) {
      // Preferensi gagal dimuat (mis. lingkungan test) — pakai default.
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _setDouble(String key, double value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(key, value);
    } catch (_) {}
  }

  Future<void> setSpeedLimitKmh(double value) async {
    final clamped = value.clamp(10, 200).toDouble();
    if (clamped == _speedLimitKmh) return;
    _speedLimitKmh = clamped;
    notifyListeners();
    await _setDouble('speedLimitKmh', clamped);
  }

  Future<void> setDistanceAnnounceKm(double value) async {
    final clamped = value < 0 ? 0.0 : value;
    if (clamped == _distanceAnnounceKm) return;
    _distanceAnnounceKm = clamped;
    notifyListeners();
    await _setDouble('distanceAnnounceKm', clamped);
  }

  Future<void> setDistanceAnnounceMin(int value) async {
    final clamped = value < 0 ? 0 : value;
    if (clamped == _distanceAnnounceMin) return;
    _distanceAnnounceMin = clamped;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('distanceAnnounceMin', clamped);
    } catch (_) {}
  }

  Future<void> setHazardRadiusDefaultM(double value) async {
    final clamped = value.clamp(50, 1000).toDouble();
    if (clamped == _hazardRadiusDefaultM) return;
    _hazardRadiusDefaultM = clamped;
    notifyListeners();
    await _setDouble('hazardRadiusDefaultM', clamped);
  }

  Future<void> setVoiceVolume(double value) async {
    final clamped = value.clamp(0.0, 2.0).toDouble();
    if (clamped == _voiceVolume) return;
    _voiceVolume = clamped;
    notifyListeners();
    await _setDouble('voiceVolume', clamped);
  }
}
