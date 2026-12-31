import 'package:drivesafe/core/utils/distance_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DistanceCalculator', () {
    test('haversineKm nol untuk titik sama', () {
      expect(DistanceCalculator.haversineKm(-6.2, 106.8, -6.2, 106.8), 0);
    });

    test('haversineKm satu derajat lintang sekitar 111 km', () {
      final km = DistanceCalculator.haversineKm(0, 0, 1, 0);
      expect(km, closeTo(111.19, 0.2));
    });

    test('haversineMeters satu derajat lintang sekitar 111190 m', () {
      final m = DistanceCalculator.haversineMeters(0, 0, 1, 0);
      expect(m, closeTo(111195, 300));
    });

    test('bearingDegrees utara, timur, selatan, barat', () {
      expect(DistanceCalculator.bearingDegrees(0, 0, 1, 0), closeTo(0, 0.1));
      expect(DistanceCalculator.bearingDegrees(0, 0, 0, 1), closeTo(90, 0.1));
      expect(DistanceCalculator.bearingDegrees(0, 0, -1, 0), closeTo(180, 0.1));
      expect(DistanceCalculator.bearingDegrees(0, 0, 0, -1), closeTo(270, 0.1));
    });

    test('angleDifference mengambil selisih sudut terkecil 0..180', () {
      expect(DistanceCalculator.angleDifference(10, 350), closeTo(20, 0.001));
      expect(DistanceCalculator.angleDifference(350, 10), closeTo(20, 0.001));
      expect(DistanceCalculator.angleDifference(0, 180), closeTo(180, 0.001));
      expect(DistanceCalculator.angleDifference(90, 90), 0);
    });
  });
}
