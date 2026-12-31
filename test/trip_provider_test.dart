import 'package:drivesafe/providers/marker_provider.dart';
import 'package:drivesafe/providers/settings_provider.dart';
import 'package:drivesafe/providers/trip_provider.dart';
import 'package:drivesafe/services/audio_route_service.dart';
import 'package:drivesafe/services/database_service.dart';
import 'package:drivesafe/services/voice_clip_service.dart';
import 'package:drivesafe/services/voice_queue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAudioRoute extends AudioRouteService {
  int started = 0;
  int stopped = 0;
  double? lastVolume;
  List<Map<String, dynamic>> devices = const [];

  @override
  Future<void> setVoiceVolume(double volume) async {
    lastVolume = volume;
  }

  @override
  Future<List<Map<String, dynamic>>> startAudioDeviceMonitoring() async {
    return devices;
  }

  @override
  Future<void> startForegroundService() async => started++;

  @override
  Future<void> stopForegroundService() async => stopped++;

  @override
  Future<bool> playClip(String path) async => true;

  @override
  Future<void> stopClip() async {}
}

class _FakeVoiceClipService extends VoiceClipService {
  final List<String> spoken = [];

  _FakeVoiceClipService({required AudioRouteService audioRoute})
    : super(audioRoute: audioRoute);

  @override
  Future<void> speakKey(
    String key, {
    Map<String, num> variables = const {},
    int priority = VoicePriority.command,
  }) async {
    spoken.add(key);
    onSpeakingChanged?.call(true);
    onSpeakingChanged?.call(false);
  }

  @override
  Future<void> stop() async {}

  @override
  void dispose() {}
}

void main() {
  test('initialize tidak memutar sambutan/perintah suara', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    final audio = _FakeAudioRoute();
    final voice = _FakeVoiceClipService(audioRoute: audio);
    final provider = TripProvider(
      settings: settings,
      markerProvider: MarkerProvider(DatabaseService.instance),
      audioRoute: audio,
      voice: voice,
    );

    await provider.initialize();

    expect(voice.spoken, isEmpty);
    expect(audio.started, 1);
    expect(provider.alertStatusText, contains('GPS'));
    expect(provider.isRecording, isFalse);

    provider.dispose();
    expect(audio.stopped, 1);
  });

  test('initialize memutar sapaan saat intercom/headset tersambung', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    final audio = _FakeAudioRoute()
      ..devices = [
        {'id': 42, 'type': 0, 'name': 'Intercom'},
      ];
    final voice = _FakeVoiceClipService(audioRoute: audio);
    var now = DateTime(2026, 1, 1, 8, 0, 0);
    final provider = TripProvider(
      settings: settings,
      markerProvider: MarkerProvider(DatabaseService.instance),
      audioRoute: audio,
      voice: voice,
      clock: () => now,
    );

    await provider.initialize();

    expect(voice.spoken, ['greeting.intercom']);

    // Perangkat yang sama tidak memicu sapaan ulang.
    audio.onAudioDevicesChanged?.call([
      {'id': 42, 'type': 0, 'name': 'Intercom'},
    ]);
    expect(voice.spoken, ['greeting.intercom']);

    // Putus singkat (< cooldown) tidak memicu sapaan ulang.
    audio.onAudioDevicesChanged?.call(const []);
    audio.onAudioDevicesChanged?.call([
      {'id': 42, 'type': 0, 'name': 'Intercom'},
    ]);
    expect(voice.spoken, ['greeting.intercom']);

    // Putus lalu tersambung lagi setelah cooldown memicu sapaan baru.
    now = now.add(const Duration(seconds: 6));
    audio.onAudioDevicesChanged?.call(const []);
    audio.onAudioDevicesChanged?.call([
      {'id': 42, 'type': 0, 'name': 'Intercom'},
    ]);
    expect(voice.spoken, ['greeting.intercom', 'greeting.intercom']);

    provider.dispose();
  });

  test(
    'intercom Bluetooth dengan profil A2DP dan SCO tidak memutar sapaan dua kali',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsProvider();
      await settings.load();
      final audio = _FakeAudioRoute();
      final voice = _FakeVoiceClipService(audioRoute: audio);
      var now = DateTime(2026, 1, 1, 8, 0, 0);
      final provider = TripProvider(
        settings: settings,
        markerProvider: MarkerProvider(DatabaseService.instance),
        audioRoute: audio,
        voice: voice,
        clock: () => now,
      );

      await provider.initialize();
      expect(voice.spoken, isEmpty);

      // Profil A2DP terdeteksi lebih dulu.
      audio.onAudioDevicesChanged?.call([
        {
          'id': 10,
          'type': 8,
          'name': 'Sena 50S',
          'address': 'AA:BB:CC:DD:EE:FF',
        },
      ]);
      expect(voice.spoken, ['greeting.intercom']);

      // Profil SCO menyusul untuk perangkat fisik yang sama (id/nama berbeda).
      audio.onAudioDevicesChanged?.call([
        {
          'id': 10,
          'type': 8,
          'name': 'Sena 50S',
          'address': 'AA:BB:CC:DD:EE:FF',
        },
        {'id': 11, 'type': 7, 'name': 'Sena 50S Hands-Free'},
      ]);
      expect(voice.spoken, ['greeting.intercom']);

      // Putus total lalu tersambung lagi setelah cooldown memicu sapaan baru.
      now = now.add(const Duration(seconds: 6));
      audio.onAudioDevicesChanged?.call(const []);
      audio.onAudioDevicesChanged?.call([
        {'id': 20, 'type': 8, 'name': 'V6 Plus'},
      ]);
      audio.onAudioDevicesChanged?.call([
        {'id': 20, 'type': 8, 'name': 'V6 Plus'},
        {'id': 21, 'type': 7, 'name': 'V6 Plus'},
        {'id': 22, 'type': 7},
      ]);
      expect(voice.spoken, ['greeting.intercom', 'greeting.intercom']);

      provider.dispose();
    },
  );

  test('pengaturan volume suara tersimpan dan disinkronkan ke AudioRouteService', () async {
    SharedPreferences.setMockInitialValues({'voiceVolume': 0.75});
    final settings = SettingsProvider();
    await settings.load();
    expect(settings.voiceVolume, 0.75);

    final audio = _FakeAudioRoute();
    final voice = _FakeVoiceClipService(audioRoute: audio);
    final provider = TripProvider(
      settings: settings,
      markerProvider: MarkerProvider(DatabaseService.instance),
      audioRoute: audio,
      voice: voice,
    );

    await provider.initialize();
    expect(audio.lastVolume, 0.75);

    await settings.setVoiceVolume(0.4);
    expect(settings.voiceVolume, 0.4);
    expect(audio.lastVolume, 0.4);

    await settings.setVoiceVolume(1.6);
    expect(settings.voiceVolume, 1.6);
    expect(audio.lastVolume, 1.6);

    await settings.setVoiceVolume(2.5);
    expect(settings.voiceVolume, 2.0);
    await settings.setVoiceVolume(-0.2);
    expect(settings.voiceVolume, 0.0);

    provider.dispose();
  });
}
