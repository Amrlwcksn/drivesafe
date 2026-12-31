import 'package:drivesafe/models/trip_alert.dart';
import 'package:drivesafe/models/trip_point.dart';
import 'package:drivesafe/models/trip_session.dart';
import 'package:drivesafe/screens/trip_replay_screen.dart';
import 'package:drivesafe/services/trip_replay_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('TripReplayEngine menginterpolasi posisi, kecepatan, elevasi, dan jarak', () {
    final start = DateTime(2026, 12, 31, 8, 0, 0);
    final trip = TripSession(
      id: 1,
      startedAt: start,
      endedAt: start.add(const Duration(seconds: 10)),
      distanceKm: 0.2,
      durationSec: 10,
      avgSpeedKmh: 72,
      maxSpeedKmh: 72,
      createdAt: start,
      updatedAt: start,
    );
    final points = [
      TripPoint(
        latitude: -6.2000,
        longitude: 106.8000,
        speed: 10.0, // 36 km/h
        altitude: 20.0,
        accuracy: 4.0,
        recordedAt: start,
      ),
      TripPoint(
        latitude: -6.2010,
        longitude: 106.8000,
        speed: 20.0, // 72 km/h
        altitude: 30.0,
        accuracy: 6.0,
        recordedAt: start.add(const Duration(seconds: 10)),
      ),
    ];
    final alerts = [
      TripAlert(
        tripSessionId: 1,
        triggeredAt: start.add(const Duration(seconds: 5)),
        distanceM: 120,
        snapshotLabel: 'Polisi Tidur',
        snapshotVoiceText: 'ada polisi tidur',
      ),
    ];

    final engine = TripReplayEngine(
      trip: trip,
      points: points,
      alerts: alerts,
    );

    expect(engine.totalDurationMs, 10000);
    expect(engine.minElevationM, 20.0);
    expect(engine.maxElevationM, 30.0);
    expect(engine.peakSpeedKmh, 72.0);
    expect(engine.cumulativeElevationGainM.last, 10.0);

    final mid = engine.sampleAt(5000);
    expect(mid.latitude, closeTo(-6.2005, 1e-6));
    expect(mid.longitude, closeTo(106.8000, 1e-6));
    expect(mid.speedKmh, closeTo(54.0, 0.1));
    expect(mid.altitudeM, closeTo(25.0, 0.1));
    expect(mid.accuracyM, closeTo(5.0, 0.1));
    expect(mid.elevationGainM, closeTo(5.0, 0.1));
    expect(mid.coveredDistanceM, greaterThan(40));
    expect(mid.activeAlert?.snapshotLabel, 'Polisi Tidur');

    expect(engine.findNearestPointIndex(-6.2009, 106.8000), 1);
    expect(TripReplayEngine.compassLabel(0), '0° U');
    expect(TripReplayEngine.compassLabel(180), '180° S');
  });

  testWidgets('TripReplayScreen merender peta, HUD, drawer info, dan pemutaran tanpa error', (
    WidgetTester tester,
  ) async {
    final start = DateTime(2026, 12, 31, 8, 0, 0);
    final trip = TripSession(
      id: 1,
      startedAt: start,
      endedAt: start.add(const Duration(seconds: 20)),
      distanceKm: 0.4,
      durationSec: 20,
      avgSpeedKmh: 72,
      maxSpeedKmh: 72,
      notes: 'Rute Uji',
      createdAt: start,
      updatedAt: start,
    );
    final points = [
      TripPoint(
        latitude: -6.2000,
        longitude: 106.8000,
        speed: 10.0,
        altitude: 20.0,
        accuracy: 4.0,
        recordedAt: start,
      ),
      TripPoint(
        latitude: -6.2020,
        longitude: 106.8010,
        speed: 20.0,
        altitude: 30.0,
        accuracy: 5.0,
        recordedAt: start.add(const Duration(seconds: 20)),
      ),
    ];
    final alerts = [
      TripAlert(
        tripSessionId: 1,
        triggeredAt: start.add(const Duration(seconds: 1)),
        distanceM: 120,
        snapshotLabel: 'Polisi Tidur',
        snapshotVoiceText: 'ada polisi tidur',
      ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: TripReplayScreen(
          trip: trip,
          points: points,
          alerts: alerts,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Rute Uji'), findsOneWidget);
    expect(find.textContaining('Polisi Tidur'), findsOneWidget);
    expect(find.text('Siap diputar'), findsOneWidget);

    // Putar & jeda replay.
    await tester.tap(find.byIcon(Icons.play_arrow_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Sedang diputar'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump();
    expect(find.text('Dijeda'), findsOneWidget);

    // Buka drawer info perjalanan.
    await tester.tap(find.byTooltip('Info perjalanan'));
    await tester.pump();
    expect(find.text('Ringkasan'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Grafik Elevasi & Kecepatan'),
      150,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Grafik Elevasi & Kecepatan'), findsOneWidget);
  });
}
