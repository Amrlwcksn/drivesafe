import '../core/utils/distance_calculator.dart';
import '../models/hazard_marker.dart';

enum AlertKind { overspeed, hazard, periodicDistance, periodicTime }

class AlertEvent {
  final AlertKind kind;
  final String message;
  final int priority;
  final HazardMarker? marker;
  final double? distanceM;

  /// Kunci respons di paket suara aktif dan variabel untuk token dinamis.
  final String voiceKey;
  final Map<String, num> voiceVariables;

  const AlertEvent({
    required this.kind,
    required this.message,
    required this.priority,
    required this.voiceKey,
    this.voiceVariables = const {},
    this.marker,
    this.distanceM,
  });
}

class AlertSettings {
  final double speedLimitKmh;
  final int overspeedDurationSec;
  final int overspeedCooldownSec;
  final double hazardAngleDeg;
  final double periodicDistanceKm;
  final int periodicMinutes;

  const AlertSettings({
    this.speedLimitKmh = 60,
    this.overspeedDurationSec = 4,
    this.overspeedCooldownSec = 45,
    this.hazardAngleDeg = 45,
    this.periodicDistanceKm = 5,
    this.periodicMinutes = 15,
  });
}

/// Engine peringatan offline yang murni (tanpa plugin) agar mudah diuji.
class AlertEngine {
  AlertSettings settings;
  DateTime? _overspeedSince;
  DateTime? _lastOverspeedAt;
  final Set<int> _announcedMarkerIds = {};
  double _nextDistanceThresholdKm = 0;
  int _nextTimeThresholdSec = 0;

  AlertEngine({this.settings = const AlertSettings()}) {
    _resetPeriodic();
  }

  void configure(AlertSettings newSettings) {
    final distanceChanged =
        newSettings.periodicDistanceKm != settings.periodicDistanceKm;
    final timeChanged = newSettings.periodicMinutes != settings.periodicMinutes;
    settings = newSettings;
    if (distanceChanged) {
      _nextDistanceThresholdKm = settings.periodicDistanceKm;
    }
    if (timeChanged) {
      _nextTimeThresholdSec = settings.periodicMinutes * 60;
    }
  }

  void reset() {
    _overspeedSince = null;
    _lastOverspeedAt = null;
    _announcedMarkerIds.clear();
    _resetPeriodic();
  }

  void _resetPeriodic() {
    _nextDistanceThresholdKm = settings.periodicDistanceKm;
    _nextTimeThresholdSec = settings.periodicMinutes * 60;
  }

  List<AlertEvent> update({
    required double latitude,
    required double longitude,
    required double speedKmh,
    required double bearing,
    required double tripDistanceKm,
    required Duration elapsed,
    required DateTime now,
    required List<HazardMarker> markers,
  }) {
    final events = <AlertEvent>[];

    _checkOverspeed(speedKmh, now, events);
    _checkHazards(
      latitude: latitude,
      longitude: longitude,
      bearing: bearing,
      speedKmh: speedKmh,
      markers: markers,
      now: now,
      events: events,
    );
    _checkPeriodic(tripDistanceKm, elapsed, events);

    events.sort((a, b) => b.priority.compareTo(a.priority));
    return events;
  }

  void _checkOverspeed(
    double speedKmh,
    DateTime now,
    List<AlertEvent> events,
  ) {
    final limit = settings.speedLimitKmh;
    if (limit <= 0) return;
    if (speedKmh > limit) {
      _overspeedSince ??= now;
      final sustained =
          now.difference(_overspeedSince!).inSeconds >=
          settings.overspeedDurationSec;
      final cooledDown =
          _lastOverspeedAt == null ||
          now.difference(_lastOverspeedAt!).inSeconds >=
              settings.overspeedCooldownSec;
      if (sustained && cooledDown) {
        _lastOverspeedAt = now;
        _overspeedSince = now;
        events.add(
          AlertEvent(
            kind: AlertKind.overspeed,
            message:
                'Kecepatan ${speedKmh.round()}, batas ${limit.round()}.',
            priority: 3,
            voiceKey: 'alert.overspeed',
            voiceVariables: {
              'speed': speedKmh.round(),
              'limit': limit.round(),
            },
          ),
        );
      }
    } else {
      _overspeedSince = null;
    }
  }

  void _checkHazards({
    required double latitude,
    required double longitude,
    required double bearing,
    required double speedKmh,
    required List<HazardMarker> markers,
    required DateTime now,
    required List<AlertEvent> events,
  }) {
    final activeIds = <int>{};
    for (final marker in markers) {
      if (!marker.active || marker.id == null) continue;
      final markerId = marker.id!;
      activeIds.add(markerId);
      final distanceM = DistanceCalculator.haversineMeters(
        latitude,
        longitude,
        marker.latitude,
        marker.longitude,
      );

      if (_announcedMarkerIds.contains(markerId)) {
        // Reset pengumuman setelah benar-benar melewati/menjauh dari marker.
        if (distanceM > marker.radiusM * 1.6) {
          _announcedMarkerIds.remove(markerId);
        }
        continue;
      }

      if (speedKmh < 2) continue;
      if (distanceM > marker.radiusM) continue;

      final bearingToMarker = DistanceCalculator.bearingDegrees(
        latitude,
        longitude,
        marker.latitude,
        marker.longitude,
      );
      final angleDiff = DistanceCalculator.angleDifference(
        bearing,
        bearingToMarker,
      );
      if (angleDiff > settings.hazardAngleDeg) continue;

      _announcedMarkerIds.add(markerId);
      final rounded = distanceM >= 100
          ? (distanceM / 10).round() * 10
          : (distanceM / 5).round() * 5;
      final prefix = rounded <= 5 ? 'Sekarang' : '$rounded meter lagi';
      final voice = marker.voiceText.trim().isEmpty
          ? HazardMarker.defaultVoiceText(marker.label)
          : marker.voiceText.trim();
      final typeKey = marker.type.dbValue;
      final voiceKey = rounded <= 5
          ? 'alert.hazard.now.$typeKey'
          : 'alert.hazard.ahead.$typeKey';
      events.add(
        AlertEvent(
          kind: AlertKind.hazard,
          message: '$prefix $voice.',
          priority: 3,
          voiceKey: voiceKey,
          voiceVariables: {'markerDistanceM': rounded},
          marker: marker,
          distanceM: distanceM,
        ),
      );
      // ignore: unused_local_variable
      final _ = now;
    }
    _announcedMarkerIds.removeWhere((id) => !activeIds.contains(id));
  }

  void _checkPeriodic(
    double tripDistanceKm,
    Duration elapsed,
    List<AlertEvent> events,
  ) {
    if (settings.periodicDistanceKm > 0 &&
        tripDistanceKm >= _nextDistanceThresholdKm &&
        _nextDistanceThresholdKm > 0) {
      events.add(
        AlertEvent(
          kind: AlertKind.periodicDistance,
          message: 'Sudah ${tripDistanceKm.toStringAsFixed(1)} km.',
          priority: 1,
          voiceKey: 'alert.periodic.distance',
          voiceVariables: {'periodicKm': tripDistanceKm},
        ),
      );
      _nextDistanceThresholdKm += settings.periodicDistanceKm;
    }
    if (settings.periodicMinutes > 0 &&
        elapsed.inSeconds >= _nextTimeThresholdSec &&
        _nextTimeThresholdSec > 0) {
      final minutes = elapsed.inMinutes;
      events.add(
        AlertEvent(
          kind: AlertKind.periodicTime,
          message: 'Sudah $minutes menit berkendara.',
          priority: 1,
          voiceKey: 'alert.periodic.time',
          voiceVariables: {'periodicMinutes': minutes},
        ),
      );
      _nextTimeThresholdSec += settings.periodicMinutes * 60;
    }
  }

  /// Marker terdekat di depan untuk ditampilkan di layar berkendara.
  ({HazardMarker marker, double distanceM})? nextMarker({
    required double latitude,
    required double longitude,
    required double bearing,
    required List<HazardMarker> markers,
  }) {
    ({HazardMarker marker, double distanceM})? result;
    for (final marker in markers) {
      if (!marker.active) continue;
      final distanceM = DistanceCalculator.haversineMeters(
        latitude,
        longitude,
        marker.latitude,
        marker.longitude,
      );
      if (distanceM > marker.radiusM) continue;
      final bearingToMarker = DistanceCalculator.bearingDegrees(
        latitude,
        longitude,
        marker.latitude,
        marker.longitude,
      );
      if (DistanceCalculator.angleDifference(bearing, bearingToMarker) >
          settings.hazardAngleDeg) {
        continue;
      }
      if (result == null || distanceM < result.distanceM) {
        result = (marker: marker, distanceM: distanceM);
      }
    }
    return result;
  }
}
