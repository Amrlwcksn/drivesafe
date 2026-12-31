class TripPoint {
  final int? id;
  final int? tripSessionId;
  final double latitude;
  final double longitude;
  final double? speed;
  final double? altitude;
  final double accuracy;
  final DateTime recordedAt;

  const TripPoint({
    this.id,
    this.tripSessionId,
    required this.latitude,
    required this.longitude,
    this.speed,
    this.altitude,
    this.accuracy = 0,
    required this.recordedAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'tripSessionId': tripSessionId,
    'latitude': latitude,
    'longitude': longitude,
    'speed': speed,
    'altitude': altitude,
    'accuracy': accuracy,
    'recordedAt': recordedAt.toIso8601String(),
  };

  factory TripPoint.fromMap(Map<String, dynamic> map) => TripPoint(
    id: map['id'] as int?,
    tripSessionId: map['tripSessionId'] as int?,
    latitude: (map['latitude'] as num).toDouble(),
    longitude: (map['longitude'] as num).toDouble(),
    speed: (map['speed'] as num?)?.toDouble(),
    altitude: (map['altitude'] as num?)?.toDouble(),
    accuracy: (map['accuracy'] as num?)?.toDouble() ?? 0,
    recordedAt: DateTime.parse(map['recordedAt'] as String),
  );
}
