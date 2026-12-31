import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drivesafe/models/trip_alert.dart';
import 'package:drivesafe/models/trip_point.dart';
import 'package:drivesafe/models/trip_session.dart';
import 'package:drivesafe/services/audio_route_service.dart';
import 'package:drivesafe/services/database_service.dart';
import 'package:drivesafe/services/trip_export_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _CaptureJsonAudioRoute extends AudioRouteService {
  Uint8List? savedBytes;
  String? savedFileName;

  @override
  Future<String?> saveJsonFile({
    required Uint8List bytes,
    required String fileName,
  }) async {
    savedBytes = bytes;
    savedFileName = fileName;
    return 'Download/drivesave/$fileName';
  }
}

void main() {
  sqfliteFfiInit();

  late DatabaseService db;
  late String dbPath;

  setUp(() async {
    dbPath = p.join(
      Directory.systemTemp.path,
      'drivesafe_export_test_${DateTime.now().microsecondsSinceEpoch}.db',
    );
    db = DatabaseService(factory: databaseFactoryFfi, pathOverride: dbPath);
  });

  tearDown(() async {
    await db.close();
    final file = File(dbPath);
    if (file.existsSync()) file.deleteSync();
  });

  test('exportTripToFile menghasilkan JSON lengkap sesi, titik GPS, dan alert', () async {

    final start = DateTime(2026, 12, 31, 8, 30, 0);
    final end = DateTime(2026, 12, 31, 8, 45, 0);
    final sessionId = await db.insertTripSession(
      TripSession(
        startedAt: start,
        endedAt: end,
        distanceKm: 10.5,
        durationSec: 900,
        avgSpeedKmh: 42.0,
        maxSpeedKmh: 76.5,
        notes: 'Perjalanan pagi',
        createdAt: start,
        updatedAt: end,
      ),
    );

    await db.insertTripPoints([
      TripPoint(
        tripSessionId: sessionId,
        latitude: -6.2,
        longitude: 106.8,
        speed: 10.0, // 36 km/h
        altitude: 25.0,
        accuracy: 4.5,
        recordedAt: start.add(const Duration(seconds: 5)),
      ),
      TripPoint(
        tripSessionId: sessionId,
        latitude: -6.201,
        longitude: 106.801,
        speed: 15.0, // 54 km/h
        altitude: 26.0,
        accuracy: 3.8,
        recordedAt: start.add(const Duration(seconds: 10)),
      ),
    ]);

    await db.insertTripAlert(
      TripAlert(
        tripSessionId: sessionId,
        hazardMarkerId: null,
        triggeredAt: start.add(const Duration(minutes: 3)),
        distanceM: 180.0,
        snapshotLabel: 'Polisi Tidur',
        snapshotVoiceText: 'ada polisi tidur',
      ),
    );

    final route = _CaptureJsonAudioRoute();
    final exporter = TripExportService(
      database: db,
      audioRoute: route,
      clock: () => DateTime(2026, 12, 31, 13, 50),
    );

    final savedPath = await exporter.exportTripToFile(sessionId);
    expect(savedPath, 'Download/drivesave/drivesafe-trip-$sessionId-20261231-0830.json');
    expect(route.savedFileName, 'drivesafe-trip-$sessionId-20261231-0830.json');
    expect(route.savedBytes, isNotNull);

    final decoded =
        jsonDecode(utf8.decode(route.savedBytes!)) as Map<String, dynamic>;
    expect(decoded['schemaVersion'], 1);
    expect(decoded['app'], 'DriveSafe');

    final trip = decoded['trip'] as Map<String, dynamic>;
    expect(trip['id'], sessionId);
    expect(trip['distanceKm'], 10.5);
    expect(trip['notes'], 'Perjalanan pagi');
    expect(trip['pointCount'], 2);
    expect(trip['alertCount'], 1);

    final points = trip['points'] as List<dynamic>;
    expect(points.length, 2);
    expect((points.first as Map<String, dynamic>)['speedMs'], 10.0);
    expect((points.first as Map<String, dynamic>)['speedKmh'], 36.0);

    final alerts = trip['alerts'] as List<dynamic>;
    expect(alerts.length, 1);
    expect((alerts.first as Map<String, dynamic>)['snapshotLabel'], 'Polisi Tidur');
  });

  test('exportAllTripsToFile menggabungkan seluruh trip ke satu file JSON', () async {

    final t1 = DateTime(2026, 12, 30, 7, 0);
    final t2 = DateTime(2026, 12, 31, 9, 0);
    await db.insertTripSession(
      TripSession(
        startedAt: t1,
        endedAt: t1.add(const Duration(minutes: 10)),
        distanceKm: 4.2,
        durationSec: 600,
        avgSpeedKmh: 25.2,
        maxSpeedKmh: 45.0,
        createdAt: t1,
        updatedAt: t1,
      ),
    );
    await db.insertTripSession(
      TripSession(
        startedAt: t2,
        endedAt: t2.add(const Duration(minutes: 20)),
        distanceKm: 12.0,
        durationSec: 1200,
        avgSpeedKmh: 36.0,
        maxSpeedKmh: 68.0,
        createdAt: t2,
        updatedAt: t2,
      ),
    );

    final route = _CaptureJsonAudioRoute();
    final exporter = TripExportService(
      database: db,
      audioRoute: route,
      clock: () => DateTime(2026, 12, 31, 13, 55),
    );

    final savedPath = await exporter.exportAllTripsToFile();
    expect(savedPath, 'Download/drivesave/drivesafe-trips-20261231-1355.json');
    expect(route.savedFileName, 'drivesafe-trips-20261231-1355.json');

    final decoded =
        jsonDecode(utf8.decode(route.savedBytes!)) as Map<String, dynamic>;
    expect(decoded['tripCount'], 2);
    expect((decoded['trips'] as List<dynamic>).length, 2);
  });
}
