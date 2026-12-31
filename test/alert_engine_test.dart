import 'package:drivesafe/models/hazard_marker.dart';
import 'package:drivesafe/services/alert_engine.dart';
import 'package:flutter_test/flutter_test.dart';

HazardMarker _marker({
  int id = 1,
  double lat = 0.001,
  double lng = 0,
  double radiusM = 200,
  bool active = true,
  String label = 'polisi tidur',
}) {
  final now = DateTime(2026, 1, 1);
  return HazardMarker(
    id: id,
    label: label,
    type: HazardType.polisiTidur,
    latitude: lat,
    longitude: lng,
    radiusM: radiusM,
    voiceText: 'ada $label',
    active: active,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('AlertEngine overspeed', () {
    test('bunyi setelah melewati batas 4 detik dan hormati cooldown', () {
      final engine = AlertEngine(
        settings: const AlertSettings(
          speedLimitKmh: 60,
          overspeedDurationSec: 4,
          overspeedCooldownSec: 45,
          periodicDistanceKm: 0,
          periodicMinutes: 0,
        ),
      );
      final start = DateTime(2026, 1, 1, 10, 0, 0);
      List<AlertEvent> at(int seconds, double speed) => engine.update(
        latitude: 0,
        longitude: 0,
        speedKmh: speed,
        bearing: 0,
        tripDistanceKm: 0,
        elapsed: Duration(seconds: seconds),
        now: start.add(Duration(seconds: seconds)),
        markers: const [],
      );

      expect(at(0, 70), isEmpty);
      expect(at(3, 72), isEmpty);
      final first = at(4, 72);
      expect(first, hasLength(1));
      expect(first.first.kind, AlertKind.overspeed);
      expect(first.first.message, 'Kecepatan 72, batas 60.');
      expect(first.first.priority, 3);
      expect(first.first.voiceKey, 'alert.overspeed');
      expect(first.first.voiceVariables['speed'], 72);
      expect(first.first.voiceVariables['limit'], 60);

      // Masih dalam cooldown.
      expect(at(10, 80), isEmpty);
      expect(at(40, 80), isEmpty);
      // Setelah cooldown 45 detik sejak peringatan pertama.
      final second = at(49, 80);
      expect(second.where((e) => e.kind == AlertKind.overspeed), hasLength(1));

      // Turun di bawah batas mereset timer.
      expect(at(55, 50), isEmpty);
      expect(at(59, 70), isEmpty);
    });

    test('tidak bunyi bila kecepatan hanya sesaat', () {
      final engine = AlertEngine(
        settings: const AlertSettings(
          periodicDistanceKm: 0,
          periodicMinutes: 0,
        ),
      );
      final start = DateTime(2026, 1, 1);
      expect(
        engine.update(
          latitude: 0,
          longitude: 0,
          speedKmh: 90,
          bearing: 0,
          tripDistanceKm: 0,
          elapsed: Duration.zero,
          now: start,
          markers: const [],
        ),
        isEmpty,
      );
      expect(
        engine.update(
          latitude: 0,
          longitude: 0,
          speedKmh: 50,
          bearing: 0,
          tripDistanceKm: 0,
          elapsed: const Duration(seconds: 3),
          now: start.add(const Duration(seconds: 3)),
          markers: const [],
        ),
        isEmpty,
      );
    });
  });

  group('AlertEngine penanda bahaya', () {
    test('diumumkan sekali per lintasan lalu reset setelah terlewati', () {
      final engine = AlertEngine(
        settings: const AlertSettings(
          periodicDistanceKm: 0,
          periodicMinutes: 0,
        ),
      );
      final marker = _marker();
      final now = DateTime(2026, 1, 1, 10);

      List<AlertEvent> update(double lat, double lng) => engine.update(
        latitude: lat,
        longitude: lng,
        speedKmh: 30,
        bearing: 0,
        tripDistanceKm: 0,
        elapsed: Duration.zero,
        now: now,
        markers: [marker],
      );

      final first = update(0, 0);
      final hazard = first.where((e) => e.kind == AlertKind.hazard).toList();
      expect(hazard, hasLength(1));
      expect(hazard.first.message, contains('meter lagi ada polisi tidur.'));
      expect(hazard.first.marker?.id, 1);
      expect(hazard.first.voiceKey, startsWith('alert.hazard.'));
      expect(hazard.first.voiceKey, endsWith('.polisi_tidur'));
      expect(hazard.first.voiceVariables['markerDistanceM'], greaterThan(0));

      // Masih dekat, tidak diumumkan lagi.
      expect(update(0.0004, 0), isEmpty);

      // Sudah jauh melewati marker (lebih dari 1.6x radius) → reset.
      expect(update(-0.004, 0), isEmpty);

      // Mendekati lagi → diumumkan lagi.
      final again = update(0, 0).where((e) => e.kind == AlertKind.hazard);
      expect(again, hasLength(1));
    });

    test('hanya marker di depan sesuai heading yang diumumkan', () {
      final engine = AlertEngine(
        settings: const AlertSettings(
          periodicDistanceKm: 0,
          periodicMinutes: 0,
        ),
      );
      final marker = _marker(); // utara dari posisi awal
      final now = DateTime(2026, 1, 1, 10);
      final events = engine.update(
        latitude: 0,
        longitude: 0,
        speedKmh: 30,
        bearing: 180, // menghadap selatan, marker di utara (belakang)
        tripDistanceKm: 0,
        elapsed: Duration.zero,
        now: now,
        markers: [marker],
      );
      expect(events, isEmpty);
    });

    test('marker tidak aktif diabaikan', () {
      final engine = AlertEngine(
        settings: const AlertSettings(
          periodicDistanceKm: 0,
          periodicMinutes: 0,
        ),
      );
      final events = engine.update(
        latitude: 0,
        longitude: 0,
        speedKmh: 30,
        bearing: 0,
        tripDistanceKm: 0,
        elapsed: Duration.zero,
        now: DateTime(2026, 1, 1),
        markers: [_marker(active: false)],
      );
      expect(events, isEmpty);
    });

    test('nextMarker mengembalikan marker terdekat di depan', () {
      final engine = AlertEngine(
        settings: const AlertSettings(
          periodicDistanceKm: 0,
          periodicMinutes: 0,
        ),
      );
      final near = _marker(id: 1, lat: 0.0008);
      final far = _marker(id: 2, lat: 0.0015);
      final result = engine.nextMarker(
        latitude: 0,
        longitude: 0,
        bearing: 0,
        markers: [far, near],
      );
      expect(result?.marker.id, 1);
      expect(result?.distanceM, lessThan(100));
    });
  });

  group('AlertEngine info berkala', () {
    test('info jarak berkala tiap 5 km', () {
      final engine = AlertEngine(
        settings: const AlertSettings(
          speedLimitKmh: 0,
          periodicDistanceKm: 5,
          periodicMinutes: 0,
        ),
      );
      final now = DateTime(2026, 1, 1);
      List<AlertEvent> at(double km) => engine.update(
        latitude: 0,
        longitude: 0,
        speedKmh: 0,
        bearing: 0,
        tripDistanceKm: km,
        elapsed: Duration.zero,
        now: now,
        markers: const [],
      );

      expect(at(4.9), isEmpty);
      final first = at(5.0);
      expect(first, hasLength(1));
      expect(first.first.kind, AlertKind.periodicDistance);
      expect(first.first.message, 'Sudah 5.0 km.');
      expect(first.first.priority, 1);
      expect(first.first.voiceKey, 'alert.periodic.distance');
      expect(first.first.voiceVariables['periodicKm'], 5.0);
      expect(at(5.5), isEmpty);
      expect(at(10.1), hasLength(1));
    });

    test('info waktu berkala tiap 15 menit', () {
      final engine = AlertEngine(
        settings: const AlertSettings(
          speedLimitKmh: 0,
          periodicDistanceKm: 0,
          periodicMinutes: 15,
        ),
      );
      final now = DateTime(2026, 1, 1);
      List<AlertEvent> at(int minutes) => engine.update(
        latitude: 0,
        longitude: 0,
        speedKmh: 0,
        bearing: 0,
        tripDistanceKm: 0,
        elapsed: Duration(minutes: minutes),
        now: now,
        markers: const [],
      );

      expect(at(14), isEmpty);
      final event = at(15);
      expect(event, hasLength(1));
      expect(event.first.kind, AlertKind.periodicTime);
      expect(event.first.message, 'Sudah 15 menit berkendara.');
      expect(event.first.voiceKey, 'alert.periodic.time');
      expect(event.first.voiceVariables['periodicMinutes'], 15);
    });
  });
}
