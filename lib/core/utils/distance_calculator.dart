import 'dart:math' as math;

class DistanceCalculator {
  static const double earthRadiusKm = 6371.0;

  static double haversineKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final dLat = _toRadians(lat2 - lat1);
    final dLng = _toRadians(lng2 - lng1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusKm * c;
  }

  static double haversineMeters(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) => haversineKm(lat1, lng1, lat2, lng2) * 1000.0;

  static double bearingDegrees(
    double startLat,
    double startLng,
    double endLat,
    double endLng,
  ) {
    final startLatRad = _toRadians(startLat);
    final endLatRad = _toRadians(endLat);
    final dLng = _toRadians(endLng - startLng);
    final y = math.sin(dLng) * math.cos(endLatRad);
    final x =
        math.cos(startLatRad) * math.sin(endLatRad) -
        math.sin(startLatRad) * math.cos(endLatRad) * math.cos(dLng);
    final bearing = math.atan2(y, x);
    return (_toDegrees(bearing) + 360) % 360;
  }

  /// Selisih sudut terkecil antara dua arah (derajat), hasil 0..180.
  static double angleDifference(double a, double b) {
    final diff = ((a - b) % 360 + 360) % 360;
    return diff > 180 ? 360 - diff : diff;
  }

  static double _toRadians(double deg) => deg * math.pi / 180.0;
  static double _toDegrees(double rad) => rad * 180.0 / math.pi;
}
