import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Jembatan native Android untuk memutar klip suara, memilih/menyimpan paket
/// suara, dan menjalankan foreground service perekaman GPS.
class AudioRouteService {
  static const MethodChannel _channel = MethodChannel('drivesafe/audio');

  /// Dipanggil saat daftar perangkat audio keluaran eksternal berubah.
  void Function(List<Map<String, dynamic>> devices)? onAudioDevicesChanged;

  double _voiceVolume = 1.5;
  double get voiceVolume => _voiceVolume;

  /// Mengatur volume pemutaran klip suara (`0.0` hingga `2.0`, >1.0 = boost).
  Future<void> setVoiceVolume(double volume) async {
    _voiceVolume = volume.clamp(0.0, 2.0).toDouble();
    try {
      await _channel.invokeMethod('setVoiceVolume', {'volume': _voiceVolume});
    } catch (_) {}
  }

  /// Memulai pemantauan perangkat audio keluaran (Bluetooth/intercom,
  /// headset, USB). Mengembalikan perangkat eksternal yang sedang tersambung.
  Future<List<Map<String, dynamic>>> startAudioDeviceMonitoring() async {
    try {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'audioDevicesChanged') {
          onAudioDevicesChanged?.call(_parseAudioDevices(call.arguments));
        }
        return null;
      });
      final raw = await _channel.invokeMethod<dynamic>(
        'startAudioDeviceMonitoring',
      );
      return _parseAudioDevices(raw);
    } catch (_) {
      return const [];
    }
  }

  List<Map<String, dynamic>> _parseAudioDevices(dynamic raw) {
    if (raw is! List) return const [];
    final devices = <Map<String, dynamic>>[];
    for (final item in raw) {
      if (item is Map) {
        devices.add(Map<String, dynamic>.from(item));
      }
    }
    return devices;
  }

  /// Memutar satu klip audio sampai selesai. Mengembalikan true jika selesai
  /// normal; false jika dihentikan, gagal, atau platform tidak mendukung.
  Future<bool> playClip(String path) async {
    try {
      final result = await _channel.invokeMethod<bool>('playClip', {
        'path': path,
        'volume': _voiceVolume,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Memutar rangkaian klip audio secara berkesinambungan (gapless) dalam satu
  /// aliran audio agar terdengar natural tanpa jeda antar klip.
  Future<bool> playClips(List<String> paths) async {
    if (paths.isEmpty) return true;
    if (paths.length == 1) return playClip(paths.first);
    try {
      final result = await _channel.invokeMethod<bool>('playClips', {
        'paths': paths,
        'volume': _voiceVolume,
      });
      return result ?? false;
    } on MissingPluginException {
      for (final path in paths) {
        if (!await playClip(path)) return false;
      }
      return true;
    } on FlutterError {
      for (final path in paths) {
        if (!await playClip(path)) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Menghentikan klip yang sedang diputar (jika ada).
  Future<void> stopClip() async {
    try {
      await _channel.invokeMethod('stopClip');
    } catch (_) {}
  }

  /// Membuka pemilih dokumen Android untuk memilih file `.dsvoice`.
  /// Mengembalikan path salinan sementara, atau null bila dibatalkan.
  Future<String?> pickVoicePack() async {
    try {
      return await _channel.invokeMethod<String>('pickVoicePack');
    } catch (_) {
      return null;
    }
  }

  /// Membuka dialog simpan dokumen Android untuk mengekspor paket `.dsvoice`.
  /// Mengembalikan true bila pengguna menyimpan berkas.
  Future<bool> saveVoicePack({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      final result = await _channel.invokeMethod<bool>('saveVoicePack', {
        'bytes': bytes,
        'fileName': fileName,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Menyimpan file `.json` langsung ke folder `Download/drivesave/`.
  /// Mengembalikan path relatif tujuan jika berhasil, atau null jika gagal.
  Future<String?> saveJsonFile({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      return await _channel.invokeMethod<String>('saveToDownloads', {
        'bytes': bytes,
        'fileName': fileName,
        'mimeType': 'application/json',
        'subDir': 'drivesave',
      });
    } catch (_) {
      return null;
    }
  }

  Future<void> startForegroundService() async {
    try {
      await _channel.invokeMethod('startForegroundService');
    } catch (_) {}
  }

  Future<void> stopForegroundService() async {
    try {
      await _channel.invokeMethod('stopForegroundService');
    } catch (_) {}
  }
}
