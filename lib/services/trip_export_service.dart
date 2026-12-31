import 'dart:convert';
import 'dart:typed_data';

import '../models/trip_alert.dart';
import '../models/trip_point.dart';
import '../models/trip_session.dart';
import 'audio_route_service.dart';
import 'database_service.dart';

/// Mengekspor data rekaman perjalanan (sesi, titik rute GPS, dan log
/// peringatan) ke format JSON terstruktur agar mudah diolah kembali.
class TripExportService {
  static const int schemaVersion = 1;
  static const JsonEncoder _encoder = JsonEncoder.withIndent('  ');

  final DatabaseService _db;
  final AudioRouteService _audioRoute;
  final DateTime Function() _now;

  TripExportService({
    DatabaseService? database,
    AudioRouteService? audioRoute,
    DateTime Function()? clock,
  }) : _db = database ?? DatabaseService.instance,
       _audioRoute = audioRoute ?? AudioRouteService(),
       _now = clock ?? DateTime.now;

  /// Membangun payload JSON untuk satu perjalanan beserta titik GPS dan alert.
  Map<String, dynamic> buildTripPayload({
    required TripSession trip,
    required List<TripPoint> points,
    required List<TripAlert> alerts,
  }) {
    return {
      'schemaVersion': schemaVersion,
      'app': 'DriveSafe',
      'exportedAt': _now().toIso8601String(),
      'trip': _serializeTrip(trip, points, alerts),
    };
  }

  /// Membangun payload JSON untuk seluruh arsip perjalanan.
  Map<String, dynamic> buildAllTripsPayload(
    List<({TripSession trip, List<TripPoint> points, List<TripAlert> alerts})>
    entries,
  ) {
    return {
      'schemaVersion': schemaVersion,
      'app': 'DriveSafe',
      'exportedAt': _now().toIso8601String(),
      'tripCount': entries.length,
      'trips': entries
          .map((e) => _serializeTrip(e.trip, e.points, e.alerts))
          .toList(growable: false),
    };
  }

  String encodePayload(Map<String, dynamic> payload) =>
      _encoder.convert(payload);

  String singleTripFileName(TripSession trip) {
    final stamp = _fileStamp(trip.startedAt);
    final idPart = trip.id != null ? '${trip.id}-' : '';
    return 'drivesafe-trip-$idPart$stamp.json';
  }

  String allTripsFileName() => 'drivesafe-trips-${_fileStamp(_now())}.json';

  /// Mengambil data lengkap satu perjalanan dari DB dan menyimpannya ke
  /// `Download/drivesave/<nama>.json`. Mengembalikan path tujuan jika berhasil.
  Future<String?> exportTripToFile(int tripSessionId) async {
    final trip = await _db.getTripSession(tripSessionId);
    if (trip == null) {
      throw StateError('Perjalanan tidak ditemukan.');
    }
    final points = await _db.getTripPoints(tripSessionId);
    final alerts = await _db.getTripAlerts(tripSessionId);
    final jsonText = encodePayload(
      buildTripPayload(trip: trip, points: points, alerts: alerts),
    );
    return _audioRoute.saveJsonFile(
      bytes: Uint8List.fromList(utf8.encode(jsonText)),
      fileName: singleTripFileName(trip),
    );
  }

  /// Mengambil seluruh perjalanan dari DB dan menyimpannya ke
  /// `Download/drivesave/<nama>.json`. Mengembalikan path tujuan jika berhasil.
  Future<String?> exportAllTripsToFile() async {
    final trips = await _db.getTripSessions();
    if (trips.isEmpty) {
      throw StateError('Belum ada perjalanan untuk diunduh.');
    }
    final entries =
        <({TripSession trip, List<TripPoint> points, List<TripAlert> alerts})>[];
    for (final trip in trips) {
      final id = trip.id;
      if (id == null) continue;
      final points = await _db.getTripPoints(id);
      final alerts = await _db.getTripAlerts(id);
      entries.add((trip: trip, points: points, alerts: alerts));
    }
    final jsonText = encodePayload(buildAllTripsPayload(entries));
    return _audioRoute.saveJsonFile(
      bytes: Uint8List.fromList(utf8.encode(jsonText)),
      fileName: allTripsFileName(),
    );
  }

  Map<String, dynamic> _serializeTrip(
    TripSession trip,
    List<TripPoint> points,
    List<TripAlert> alerts,
  ) {
    return {
      'id': trip.id,
      'startedAt': trip.startedAt.toIso8601String(),
      'endedAt': trip.endedAt.toIso8601String(),
      'distanceKm': trip.distanceKm,
      'durationSec': trip.durationSec,
      'avgSpeedKmh': trip.avgSpeedKmh,
      'maxSpeedKmh': trip.maxSpeedKmh,
      'notes': trip.notes,
      'editedManually': trip.editedManually,
      'createdAt': trip.createdAt.toIso8601String(),
      'updatedAt': trip.updatedAt.toIso8601String(),
      'pointCount': points.length,
      'alertCount': alerts.length,
      'points': points.map(_serializePoint).toList(growable: false),
      'alerts': alerts.map(_serializeAlert).toList(growable: false),
    };
  }

  Map<String, dynamic> _serializePoint(TripPoint point) {
    final speedMs = point.speed;
    return {
      'id': point.id,
      'tripSessionId': point.tripSessionId,
      'latitude': point.latitude,
      'longitude': point.longitude,
      'speedMs': speedMs,
      'speedKmh': speedMs == null ? null : speedMs * 3.6,
      'altitudeM': point.altitude,
      'accuracyM': point.accuracy,
      'recordedAt': point.recordedAt.toIso8601String(),
    };
  }

  Map<String, dynamic> _serializeAlert(TripAlert alert) {
    return {
      'id': alert.id,
      'tripSessionId': alert.tripSessionId,
      'hazardMarkerId': alert.hazardMarkerId,
      'triggeredAt': alert.triggeredAt.toIso8601String(),
      'distanceM': alert.distanceM,
      'snapshotLabel': alert.snapshotLabel,
      'snapshotVoiceText': alert.snapshotVoiceText,
    };
  }

  String _fileStamp(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$y$m$d-$h$min';
  }
}
