class TripSession {
  final int? id;
  final DateTime startedAt;
  final DateTime endedAt;
  final double distanceKm;
  final int durationSec;
  final double avgSpeedKmh;
  final double maxSpeedKmh;
  final String notes;
  final bool editedManually;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TripSession({
    this.id,
    required this.startedAt,
    required this.endedAt,
    required this.distanceKm,
    required this.durationSec,
    required this.avgSpeedKmh,
    required this.maxSpeedKmh,
    this.notes = '',
    this.editedManually = false,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'startedAt': startedAt.toIso8601String(),
    'endedAt': endedAt.toIso8601String(),
    'distanceKm': distanceKm,
    'durationSec': durationSec,
    'avgSpeedKmh': avgSpeedKmh,
    'maxSpeedKmh': maxSpeedKmh,
    'notes': notes,
    'editedManually': editedManually ? 1 : 0,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory TripSession.fromMap(Map<String, dynamic> map) => TripSession(
    id: map['id'] as int?,
    startedAt: DateTime.parse(map['startedAt'] as String),
    endedAt: DateTime.parse(map['endedAt'] as String),
    distanceKm: (map['distanceKm'] as num).toDouble(),
    durationSec: map['durationSec'] as int,
    avgSpeedKmh: (map['avgSpeedKmh'] as num).toDouble(),
    maxSpeedKmh: (map['maxSpeedKmh'] as num).toDouble(),
    notes: (map['notes'] as String?) ?? '',
    editedManually: (map['editedManually'] as int? ?? 0) == 1,
    createdAt: DateTime.parse(map['createdAt'] as String),
    updatedAt: DateTime.parse(map['updatedAt'] as String),
  );

  TripSession copyWith({
    int? id,
    DateTime? startedAt,
    DateTime? endedAt,
    double? distanceKm,
    int? durationSec,
    double? avgSpeedKmh,
    double? maxSpeedKmh,
    String? notes,
    bool? editedManually,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => TripSession(
    id: id ?? this.id,
    startedAt: startedAt ?? this.startedAt,
    endedAt: endedAt ?? this.endedAt,
    distanceKm: distanceKm ?? this.distanceKm,
    durationSec: durationSec ?? this.durationSec,
    avgSpeedKmh: avgSpeedKmh ?? this.avgSpeedKmh,
    maxSpeedKmh: maxSpeedKmh ?? this.maxSpeedKmh,
    notes: notes ?? this.notes,
    editedManually: editedManually ?? this.editedManually,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
