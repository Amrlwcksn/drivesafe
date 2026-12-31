import 'dart:async';

/// Prioritas antrean suara:
/// 3 = peringatan bahaya / overspeed
/// 2 = ringkasan perjalanan
/// 1 = info jarak/waktu berkala
class VoicePriority {
  static const int periodic = 1;
  static const int command = 2;
  static const int alert = 3;
}

class VoiceMessage {
  final int id;

  /// Label internal (mis. kunci respons atau teks untuk pengujian/debug).
  final String text;
  final int priority;
  final DateTime createdAt;
  final List<String> clipPaths;
  final Completer<void>? completer;

  VoiceMessage({
    required this.id,
    required this.text,
    required this.priority,
    required this.createdAt,
    this.clipPaths = const [],
    this.completer,
  });
}

/// Antrean suara offline yang murni (tanpa plugin) sehingga mudah diuji.
/// Pesan dengan prioritas lebih tinggi selalu didahulukan; pesan kedaluwarsa
/// (mis. info jarak lama) dibuang agar tidak menumpuk.
class VoiceQueue {
  final List<VoiceMessage> _items = [];
  int _seq = 0;

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;

  VoiceMessage enqueue({
    required String text,
    required int priority,
    DateTime? now,
    bool withCompleter = false,
    List<String> clipPaths = const [],
  }) {
    final message = VoiceMessage(
      id: _seq++,
      text: text,
      priority: priority,
      createdAt: now ?? DateTime.now(),
      clipPaths: clipPaths,
      completer: withCompleter ? Completer<void>() : null,
    );
    _items.add(message);
    _items.sort((a, b) {
      final byPriority = b.priority.compareTo(a.priority);
      if (byPriority != 0) return byPriority;
      return a.id.compareTo(b.id);
    });
    return message;
  }

  VoiceMessage? takeNext({
    DateTime? now,
    Duration maxAge = const Duration(seconds: 20),
  }) {
    final reference = now ?? DateTime.now();
    _items.removeWhere((m) {
      final expired = reference.difference(m.createdAt) > maxAge;
      if (expired) {
        if (m.completer != null && !m.completer!.isCompleted) {
          m.completer!.complete();
        }
      }
      return expired;
    });
    if (_items.isEmpty) return null;
    return _items.removeAt(0);
  }

  VoiceMessage? peekNext() => _items.isEmpty ? null : _items.first;

  void clear() {
    for (final item in _items) {
      if (item.completer != null && !item.completer!.isCompleted) {
        item.completer!.complete();
      }
    }
    _items.clear();
  }
}
