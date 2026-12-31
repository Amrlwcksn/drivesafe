class TripAlert {
  final int? id;
  final int tripSessionId;
  final int? hazardMarkerId;
  final DateTime triggeredAt;
  final double distanceM;
  final String snapshotLabel;
  final String snapshotVoiceText;

  const TripAlert({
    this.id,
    required this.tripSessionId,
    this.hazardMarkerId,
    required this.triggeredAt,
    required this.distanceM,
    required this.snapshotLabel,
    required this.snapshotVoiceText,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'tripSessionId': tripSessionId,
    'hazardMarkerId': hazardMarkerId,
    'triggeredAt': triggeredAt.toIso8601String(),
    'distanceM': distanceM,
    'snapshotLabel': snapshotLabel,
    'snapshotVoiceText': snapshotVoiceText,
  };

  factory TripAlert.fromMap(Map<String, dynamic> map) => TripAlert(
    id: map['id'] as int?,
    tripSessionId: map['tripSessionId'] as int,
    hazardMarkerId: map['hazardMarkerId'] as int?,
    triggeredAt: DateTime.parse(map['triggeredAt'] as String),
    distanceM: (map['distanceM'] as num).toDouble(),
    snapshotLabel: (map['snapshotLabel'] as String?) ?? '',
    snapshotVoiceText: (map['snapshotVoiceText'] as String?) ?? '',
  );
}
