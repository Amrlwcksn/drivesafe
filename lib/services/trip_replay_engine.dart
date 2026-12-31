import 'dart:math' as math;

import '../core/utils/distance_calculator.dart';
import '../models/trip_alert.dart';
import '../models/trip_point.dart';
import '../models/trip_session.dart';

/// Snapshot telemetri pada posisi waktu tertentu saat replay perjalanan.
class ReplayFrame {
  final double positionMs;
  final double cursorIndex;
  final int pointIndex;
  final double latitude;
  final double longitude;
  final double? speedKmh;
  final double? altitudeM;
  final double accuracyM;
  final double coveredDistanceM;
  final double elevationGainM;
  final double headingDeg;
  final DateTime recordedAt;
  final TripAlert? activeAlert;

  const ReplayFrame({
    required this.positionMs,
    required this.cursorIndex,
    required this.pointIndex,
    required this.latitude,
    required this.longitude,
    required this.speedKmh,
    required this.altitudeM,
    required this.accuracyM,
    required this.coveredDistanceM,
    required this.elevationGainM,
    required this.headingDeg,
    required this.recordedAt,
    this.activeAlert,
  });
}

/// Mesin interpolasi dan analitik untuk pemutaran ulang (replay) perjalanan.
class TripReplayEngine {
  final TripSession trip;
  final List<TripPoint> points;
  final List<TripAlert> alerts;

  late final List<double> timelineOffsetsMs;
  late final double totalDurationMs;
  late final List<double> cumulativeDistancesM;
  late final List<double> cumulativeElevationGainM;
  late final List<({TripAlert alert, double offsetMs, int pointIndex})>
  indexedAlerts;

  double? minElevationM;
  double? maxElevationM;
  double peakSpeedKmh = 0;

  TripReplayEngine({
    required this.trip,
    required this.points,
    this.alerts = const [],
  }) {
    _precompute();
  }

  bool get isEmpty => points.isEmpty;

  void _precompute() {
    if (points.isEmpty) {
      timelineOffsetsMs = const [];
      totalDurationMs = 0;
      cumulativeDistancesM = const [];
      cumulativeElevationGainM = const [];
      indexedAlerts = const [];
      return;
    }

    final n = points.length;
    final offsets = List<double>.filled(n, 0);
    final startTime = points.first.recordedAt;
    var monotonic = true;
    for (var i = 1; i < n; i++) {
      final diff = points[i].recordedAt
          .difference(startTime)
          .inMilliseconds
          .toDouble();
      if (diff <= offsets[i - 1]) {
        monotonic = false;
        break;
      }
      offsets[i] = diff;
    }

    if (!monotonic || (n > 1 && offsets.last <= 0)) {
      final fallbackTotalMs = trip.durationSec > 0
          ? trip.durationSec * 1000.0
          : math.max(1000.0, (n - 1) * 1000.0);
      for (var i = 0; i < n; i++) {
        offsets[i] = n == 1 ? 0 : fallbackTotalMs * i / (n - 1);
      }
    }

    timelineOffsetsMs = offsets;
    totalDurationMs = offsets.isEmpty ? 0 : offsets.last;

    final dists = List<double>.filled(n, 0);
    final gains = List<double>.filled(n, 0);
    double? minAlt;
    double? maxAlt;
    double peakKmh = 0;

    for (var i = 0; i < n; i++) {
      final p = points[i];
      final alt = p.altitude;
      if (alt != null && alt.isFinite) {
        minAlt = minAlt == null ? alt : math.min(minAlt, alt);
        maxAlt = maxAlt == null ? alt : math.max(maxAlt, alt);
      }
      final spd = p.speed;
      if (spd != null && spd.isFinite) {
        peakKmh = math.max(peakKmh, spd * 3.6);
      }
      if (i > 0) {
        final prev = points[i - 1];
        dists[i] =
            dists[i - 1] +
            DistanceCalculator.haversineMeters(
              prev.latitude,
              prev.longitude,
              p.latitude,
              p.longitude,
            );
        final prevAlt = prev.altitude;
        final gain = (prevAlt != null && alt != null)
            ? math.max(0.0, alt - prevAlt)
            : 0.0;
        gains[i] = gains[i - 1] + gain;
      }
    }

    cumulativeDistancesM = dists;
    cumulativeElevationGainM = gains;
    minElevationM = minAlt;
    maxElevationM = maxAlt;
    peakSpeedKmh = peakKmh;

    final mappedAlerts =
        <({TripAlert alert, double offsetMs, int pointIndex})>[];
    for (final alert in alerts) {
      final rawOffset = alert.triggeredAt
          .difference(startTime)
          .inMilliseconds
          .toDouble();
      final clampedOffset = rawOffset.clamp(0.0, totalDurationMs).toDouble();
      final nearestIdx = _pointIndexAtOffset(clampedOffset);
      mappedAlerts.add((
        alert: alert,
        offsetMs: clampedOffset,
        pointIndex: nearestIdx,
      ));
    }
    mappedAlerts.sort((a, b) => a.offsetMs.compareTo(b.offsetMs));
    indexedAlerts = mappedAlerts;
  }

  int _pointIndexAtOffset(double offsetMs) {
    if (points.isEmpty) return 0;
    var lo = 0;
    var hi = points.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (timelineOffsetsMs[mid] < offsetMs) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo > 0 &&
        (offsetMs - timelineOffsetsMs[lo - 1]).abs() <
            (timelineOffsetsMs[lo] - offsetMs).abs()) {
      return lo - 1;
    }
    return lo;
  }

  ReplayFrame sampleAt(double rawPositionMs) {
    if (points.isEmpty) {
      return ReplayFrame(
        positionMs: 0,
        cursorIndex: 0,
        pointIndex: 0,
        latitude: 0,
        longitude: 0,
        speedKmh: null,
        altitudeM: null,
        accuracyM: 0,
        coveredDistanceM: 0,
        elevationGainM: 0,
        headingDeg: 0,
        recordedAt: trip.startedAt,
      );
    }

    final posMs = rawPositionMs.clamp(0.0, totalDurationMs).toDouble();
    if (points.length == 1 || totalDurationMs <= 0) {
      final p = points.first;
      return ReplayFrame(
        positionMs: 0,
        cursorIndex: 0,
        pointIndex: 0,
        latitude: p.latitude,
        longitude: p.longitude,
        speedKmh: p.speed == null ? null : p.speed! * 3.6,
        altitudeM: p.altitude,
        accuracyM: p.accuracy,
        coveredDistanceM: 0,
        elevationGainM: 0,
        headingDeg: 0,
        recordedAt: p.recordedAt,
        activeAlert: _activeAlertAt(0),
      );
    }

    var lo = 0;
    var hi = points.length - 1;
    while (lo + 1 < hi) {
      final mid = (lo + hi) >> 1;
      if (timelineOffsetsMs[mid] <= posMs) {
        lo = mid;
      } else {
        hi = mid;
      }
    }

    final t0 = timelineOffsetsMs[lo];
    final t1 = timelineOffsetsMs[hi];
    final span = t1 - t0;
    final mix = span > 0 ? ((posMs - t0) / span).clamp(0.0, 1.0) : 0.0;

    final p0 = points[lo];
    final p1 = points[hi];

    final lat = p0.latitude + (p1.latitude - p0.latitude) * mix;
    final lng = p0.longitude + (p1.longitude - p0.longitude) * mix;
    final spd = _lerpNullable(p0.speed, p1.speed, mix);
    final alt = _lerpNullable(p0.altitude, p1.altitude, mix);
    final acc = p0.accuracy + (p1.accuracy - p0.accuracy) * mix;
    final dist =
        cumulativeDistancesM[lo] +
        (cumulativeDistancesM[hi] - cumulativeDistancesM[lo]) * mix;
    final gain =
        cumulativeElevationGainM[lo] +
        (cumulativeElevationGainM[hi] - cumulativeElevationGainM[lo]) * mix;
    final heading = _headingForSegment(lo, hi);
    final recordedAt = p0.recordedAt.add(
      Duration(
        milliseconds:
            (p1.recordedAt.difference(p0.recordedAt).inMilliseconds * mix)
                .round(),
      ),
    );
    final nearestIdx = mix >= 0.5 ? hi : lo;

    return ReplayFrame(
      positionMs: posMs,
      cursorIndex: lo + mix,
      pointIndex: nearestIdx,
      latitude: lat,
      longitude: lng,
      speedKmh: spd == null ? null : spd * 3.6,
      altitudeM: alt,
      accuracyM: acc,
      coveredDistanceM: dist,
      elevationGainM: gain,
      headingDeg: heading,
      recordedAt: recordedAt,
      activeAlert: _activeAlertAt(posMs),
    );
  }

  TripAlert? _activeAlertAt(double posMs) {
    if (indexedAlerts.isEmpty) return null;
    for (final entry in indexedAlerts) {
      if ((posMs - entry.offsetMs).abs() <= 4000) {
        return entry.alert;
      }
    }
    return null;
  }

  double _headingForSegment(int lo, int hi) {
    final p0 = points[lo];
    final p1 = points[hi];
    if ((p1.latitude - p0.latitude).abs() < 1e-7 &&
        (p1.longitude - p0.longitude).abs() < 1e-7) {
      if (lo > 0) {
        return DistanceCalculator.bearingDegrees(
          points[lo - 1].latitude,
          points[lo - 1].longitude,
          p0.latitude,
          p0.longitude,
        );
      }
      return 0;
    }
    return DistanceCalculator.bearingDegrees(
      p0.latitude,
      p0.longitude,
      p1.latitude,
      p1.longitude,
    );
  }

  double? _lerpNullable(double? a, double? b, double t) {
    if (a != null && b != null) return a + (b - a) * t;
    return a ?? b;
  }

  int findNearestPointIndex(double targetLat, double targetLng) {
    if (points.isEmpty) return -1;
    var bestIdx = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < points.length; i++) {
      final d = DistanceCalculator.haversineMeters(
        targetLat,
        targetLng,
        points[i].latitude,
        points[i].longitude,
      );
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  static String compassLabel(double degrees) {
    const dirs = ['U', 'TL', 'T', 'TG', 'S', 'BD', 'B', 'BL'];
    final normalized = ((degrees % 360) + 360) % 360;
    final idx = ((normalized + 22.5) / 45.0).floor() % 8;
    return '${normalized.round()}° ${dirs[idx]}';
  }
}
