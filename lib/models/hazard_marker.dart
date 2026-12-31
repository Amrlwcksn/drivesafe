enum HazardType {
  polisiTidur('polisi_tidur', 'Polisi tidur'),
  lubang('lubang', 'Lubang'),
  tikungan('tikungan', 'Tikungan'),
  rawan('rawan', 'Rawan'),
  lainnya('lainnya', 'Lainnya');

  final String dbValue;
  final String label;

  const HazardType(this.dbValue, this.label);

  static HazardType fromDb(String? value) {
    return HazardType.values.firstWhere(
      (e) => e.dbValue == value,
      orElse: () => HazardType.lainnya,
    );
  }
}

class HazardMarker {
  final int? id;
  final String label;
  final HazardType type;
  final double latitude;
  final double longitude;
  final double radiusM;
  final String voiceText;
  final bool active;
  final DateTime createdAt;
  final DateTime updatedAt;

  const HazardMarker({
    this.id,
    required this.label,
    required this.type,
    required this.latitude,
    required this.longitude,
    this.radiusM = 200,
    this.voiceText = 'ada bahaya',
    this.active = true,
    required this.createdAt,
    required this.updatedAt,
  });

  static String defaultVoiceText(String label) {
    final trimmed = label.trim();
    if (trimmed.isEmpty) return 'ada bahaya';
    return 'ada ${trimmed.toLowerCase()}';
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'label': label,
    'type': type.dbValue,
    'latitude': latitude,
    'longitude': longitude,
    'radiusM': radiusM,
    'voiceText': voiceText,
    'active': active ? 1 : 0,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory HazardMarker.fromMap(Map<String, dynamic> map) => HazardMarker(
    id: map['id'] as int?,
    label: (map['label'] as String?) ?? 'Bahaya',
    type: HazardType.fromDb(map['type'] as String?),
    latitude: (map['latitude'] as num).toDouble(),
    longitude: (map['longitude'] as num).toDouble(),
    radiusM: (map['radiusM'] as num?)?.toDouble() ?? 200,
    voiceText: (map['voiceText'] as String?) ?? 'ada bahaya',
    active: (map['active'] as int? ?? 1) == 1,
    createdAt: DateTime.parse(map['createdAt'] as String),
    updatedAt: DateTime.parse(map['updatedAt'] as String),
  );

  HazardMarker copyWith({
    int? id,
    String? label,
    HazardType? type,
    double? latitude,
    double? longitude,
    double? radiusM,
    String? voiceText,
    bool? active,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => HazardMarker(
    id: id ?? this.id,
    label: label ?? this.label,
    type: type ?? this.type,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    radiusM: radiusM ?? this.radiusM,
    voiceText: voiceText ?? this.voiceText,
    active: active ?? this.active,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
