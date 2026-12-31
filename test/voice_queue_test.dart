import 'package:drivesafe/services/voice_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('VoiceQueue', () {
    test('mengurutkan berdasarkan prioritas lalu urutan masuk', () {
      final queue = VoiceQueue();
      final now = DateTime(2026, 1, 1);
      queue.enqueue(text: 'jarak 5 km', priority: VoicePriority.periodic, now: now);
      queue.enqueue(text: 'status', priority: VoicePriority.command, now: now);
      queue.enqueue(text: 'ada polisi tidur', priority: VoicePriority.alert, now: now);
      queue.enqueue(text: 'jarak 10 km', priority: VoicePriority.periodic, now: now);

      expect(queue.takeNext(now: now)?.text, 'ada polisi tidur');
      expect(queue.takeNext(now: now)?.text, 'status');
      expect(queue.takeNext(now: now)?.text, 'jarak 5 km');
      expect(queue.takeNext(now: now)?.text, 'jarak 10 km');
      expect(queue.takeNext(now: now), isNull);
    });

    test('membuang pesan kedaluwarsa dan menyelesaikan completer', () async {
      final queue = VoiceQueue();
      final now = DateTime(2026, 1, 1, 10);
      final message = queue.enqueue(
        text: 'lama',
        priority: VoicePriority.periodic,
        now: now,
        withCompleter: true,
      );
      var completed = false;
      message.completer!.future.then((_) => completed = true);
      final next = queue.takeNext(
        now: now.add(const Duration(minutes: 1)),
        maxAge: const Duration(seconds: 20),
      );
      expect(next, isNull);
      await Future<void>.delayed(Duration.zero);
      expect(completed, isTrue);
    });

    test('clear mengosongkan antrean dan menyelesaikan completer', () async {
      final queue = VoiceQueue();
      final message = queue.enqueue(
        text: 'batal',
        priority: VoicePriority.command,
        withCompleter: true,
      );
      var completed = false;
      message.completer!.future.then((_) => completed = true);
      queue.clear();
      await Future<void>.delayed(Duration.zero);
      expect(queue.isEmpty, isTrue);
      expect(completed, isTrue);
    });
  });
}
