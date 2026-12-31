import 'dart:io';

import 'package:drivesafe/models/hazard_marker.dart';
import 'package:drivesafe/models/trip_alert.dart';
import 'package:drivesafe/models/trip_point.dart';
import 'package:drivesafe/models/trip_session.dart';
import 'package:drivesafe/providers/marker_provider.dart';
import 'package:drivesafe/services/database_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late DatabaseService db;
  late String dbPath;

  setUp(() async {
    dbPath = p.join(
      Directory.systemTemp.path,
      'drivesafe_test_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    db = DatabaseService(factory: databaseFactoryFfi, pathOverride: dbPath);
  });

  tearDown(() async {
    await db.close();
    final file = File(dbPath);
    if (file.existsSync()) file.deleteSync();
  });

  test('skema baru: marker CRUD dan validasi', () async {
    final provider = MarkerProvider(db);
    await provider.load();
    expect(provider.markers, isEmpty);

    final id = await provider.addQuickHazard(
      latitude: -6.2,
      longitude: 106.8,
      defaultRadiusM: 200,
    );
    expect(id, isNotNull);
    await provider.load();
    expect(provider.markers, hasLength(1));
    final marker = provider.markers.first;
    expect(marker.label, 'Bahaya');
    expect(marker.type, HazardType.lainnya);
    expect(marker.radiusM, 200);
    expect(marker.voiceText, 'ada bahaya');
    expect(marker.active, isTrue);

    final updated = marker.copyWith(
      label: 'Polisi tidur',
      type: HazardType.polisiTidur,
      radiusM: 300,
      voiceText: 'ada polisi tidur',
    );
    expect(await provider.updateMarker(updated), isTrue);
    await provider.load();
    expect(provider.markers.first.label, 'Polisi tidur');
    expect(provider.markers.first.type, HazardType.polisiTidur);
    expect(provider.markers.first.radiusM, 300);

    expect(await provider.setActive(provider.markers.first, false), isTrue);
    expect(provider.activeMarkers, isEmpty);

    final duplicateId = await provider.duplicateMarker(provider.markers.first);
    expect(duplicateId, isNotNull);
    await provider.load();
    expect(provider.markers, hasLength(2));
    expect(provider.markers.any((m) => m.label.contains('(salinan)')), isTrue);

    expect(await provider.deleteMarker(id!), isTrue);
    await provider.load();
    expect(provider.markers, hasLength(1));

    // Validasi koordinat dan radius.
    expect(
      await provider.addMarker(
        label: 'X',
        type: HazardType.lubang,
        latitude: 95,
        longitude: 106.8,
        radiusM: 200,
      ),
      isNull,
    );
    expect(
      await provider.addMarker(
        label: 'X',
        type: HazardType.lubang,
        latitude: -6.2,
        longitude: 181,
        radiusM: 200,
      ),
      isNull,
    );
    expect(
      await provider.addMarker(
        label: 'X',
        type: HazardType.lubang,
        latitude: -6.2,
        longitude: 106.8,
        radiusM: 0,
      ),
      isNull,
    );
    expect(MarkerProvider.validate(latitude: -6, longitude: 106, radiusM: 1), isNull);
  });

  test('trip session, titik rute, alert, dan cascade delete', () async {
    final now = DateTime(2026, 1, 1, 10);
    final session = TripSession(
      startedAt: now,
      endedAt: now.add(const Duration(minutes: 10)),
      distanceKm: 3.5,
      durationSec: 600,
      avgSpeedKmh: 21,
      maxSpeedKmh: 45,
      notes: 'uji',
      createdAt: now,
      updatedAt: now,
    );
    final sessionId = await db.insertTripSession(session);
    expect(sessionId, greaterThan(0));

    await db.insertTripPoints([
      TripPoint(
        tripSessionId: sessionId,
        latitude: -6.2,
        longitude: 106.8,
        speed: 5,
        altitude: 10,
        accuracy: 5,
        recordedAt: now,
      ),
      TripPoint(
        tripSessionId: sessionId,
        latitude: -6.201,
        longitude: 106.801,
        speed: 6,
        accuracy: 4,
        recordedAt: now.add(const Duration(seconds: 5)),
      ),
    ]);
    final points = await db.getTripPoints(sessionId);
    expect(points, hasLength(2));
    expect(points.first.latitude, -6.2);

    final alertId = await db.insertTripAlert(
      TripAlert(
        tripSessionId: sessionId,
        hazardMarkerId: 99,
        triggeredAt: now.add(const Duration(minutes: 2)),
        distanceM: 150,
        snapshotLabel: 'Polisi tidur',
        snapshotVoiceText: 'ada polisi tidur',
      ),
    );
    expect(alertId, greaterThan(0));
    final alerts = await db.getTripAlerts(sessionId);
    expect(alerts, hasLength(1));
    expect(alerts.first.snapshotLabel, 'Polisi tidur');

    expect(await db.getTotalDistanceKm(), closeTo(3.5, 0.001));

    final sessions = await db.getTripSessions();
    expect(sessions, hasLength(1));
    expect(sessions.first.notes, 'uji');

    final updated = sessions.first.copyWith(
      notes: 'diedit',
      distanceKm: 4.0,
      editedManually: true,
      updatedAt: now.add(const Duration(minutes: 1)),
    );
    await db.updateTripSession(updated);
    final reloaded = await db.getTripSession(sessionId);
    expect(reloaded?.notes, 'diedit');
    expect(reloaded?.editedManually, isTrue);
    expect(await db.getTotalDistanceKm(), closeTo(4.0, 0.001));

    await db.deleteTripSession(sessionId);
    expect(await db.getTripSession(sessionId), isNull);
    expect(await db.getTripPoints(sessionId), isEmpty);
    expect(await db.getTripAlerts(sessionId), isEmpty);
    expect(await db.getTotalDistanceKm(), 0);
  });
}
