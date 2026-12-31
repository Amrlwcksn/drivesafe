import 'dart:async';
import 'dart:math';

import '../models/voice_pack.dart';
import '../providers/voice_pack_provider.dart';
import 'audio_route_service.dart';
import 'voice_queue.dart';

/// Pemutar balasan suara berbasis klip dari paket suara aktif.
///
/// Tidak ada TTS: setiap respons adalah satu atau beberapa klip audio yang
/// sudah direkam. Antrean tetap berprioritas agar peringatan penting tidak
/// tumpang tindih dengan info berkala.
class VoiceClipService {
  final AudioRouteService _audioRoute;
  final VoicePackProvider? packs;
  final VoicePack? fixedPack;
  final VoiceQueue _queue = VoiceQueue();
  final Random _random;
  final Map<String, int> _lastVariantIndex = {};

  bool _processing = false;
  bool _speaking = false;
  bool _disposed = false;
  int _currentPriority = 0;

  void Function(bool speaking)? onSpeakingChanged;

  VoiceClipService({
    AudioRouteService? audioRoute,
    this.packs,
    this.fixedPack,
    Random? random,
  }) : _audioRoute = audioRoute ?? AudioRouteService(),
       _random = random ?? Random();

  bool get isSpeaking => _speaking;

  VoicePack? get _activePack => packs?.activePack ?? fixedPack;

  /// Mengucapkan respons berdasarkan kunci di manifest paket suara aktif.
  ///
  /// [variables] mengisi token dinamis seperti `speed`, `limit`, `distanceKm`,
  /// atau `duration`. Future selesai saat seluruh klip untuk pesan ini selesai
  /// diputar, dihentikan, atau dibuang karena kedaluwarsa.
  Future<void> speakKey(
    String key, {
    Map<String, num> variables = const {},
    int priority = VoicePriority.command,
  }) async {
    if (_disposed) return;
    final pack = _activePack;
    if (pack == null) return;
    final variants = pack.responses[key];
    if (variants == null || variants.isEmpty) return;

    final variantIndex = _pickVariantIndex(key, variants.length);
    final clips = <String>[];
    try {
      for (final segment in variants[variantIndex].segments) {
        if (segment.startsWith('@')) {
          clips.addAll(
            pack.resolveToken(segment, variables).map(pack.absoluteAudioPath),
          );
        } else {
          clips.add(pack.absoluteAudioPath(segment));
        }
      }
    } catch (_) {
      return;
    }
    if (clips.isEmpty) return;

    final message = _queue.enqueue(
      text: key,
      priority: priority,
      withCompleter: true,
      clipPaths: clips,
    );

    if (_speaking && priority > _currentPriority) {
      unawaited(_audioRoute.stopClip());
    }
    unawaited(_processQueue());
    return message.completer!.future;
  }

  int _pickVariantIndex(String key, int count) {
    if (count <= 1) return 0;
    final previous = _lastVariantIndex[key];
    int index;
    if (previous == null) {
      index = _random.nextInt(count);
    } else {
      index = _random.nextInt(count - 1);
      if (index >= previous) index++;
    }
    _lastVariantIndex[key] = index;
    return index;
  }

  Future<void> _processQueue() async {
    if (_processing || _disposed) return;
    _processing = true;
    var announced = false;
    try {
      while (!_disposed) {
        final message = _queue.takeNext();
        if (message == null) break;

        if (!announced) {
          announced = true;
          _speaking = true;
          onSpeakingChanged?.call(true);
        }
        _currentPriority = message.priority;

        try {
          await _audioRoute.playClips(message.clipPaths);
        } catch (_) {
          // Abaikan kegagalan pemutar; lanjut ke pesan berikutnya.
        } finally {
          if (message.completer != null && !message.completer!.isCompleted) {
            message.completer!.complete();
          }
        }
      }
    } finally {
      _processing = false;
      final wasSpeaking = _speaking;
      _speaking = false;
      _currentPriority = 0;
      if (wasSpeaking && !_disposed) {
        onSpeakingChanged?.call(false);
      }
    }
  }

  /// Menghentikan klip yang sedang diputar dan mengosongkan antrean.
  Future<void> stop() async {
    _queue.clear();
    if (_speaking) {
      await _audioRoute.stopClip();
    }
  }

  void dispose() {
    _disposed = true;
    _queue.clear();
    unawaited(_audioRoute.stopClip());
  }
}
