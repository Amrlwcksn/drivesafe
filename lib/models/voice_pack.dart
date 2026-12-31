import 'package:path/path.dart' as p;

const int kVoicePackSchemaVersion = 1;
const int kVoicePackMaxVariantsPerResponse = 20;
const int kVoicePackMaxAudioBytes = 8 * 1024 * 1024;

/// ID paket bawaan. ID ini dicadangkan agar paket impor tidak menimpanya.
const String kBuiltInVoicePackId = 'builtin.british-female';

const List<String> kVoiceHazardTypes = [
  'polisi_tidur',
  'lubang',
  'tikungan',
  'rawan',
  'lainnya',
];

/// Kunci wajib untuk info yang dihitung dari data GPS. Paket lama tetap
/// kompatibel tanpa kunci opsional di bawah.
final List<String> kRequiredVoiceResponseKeys = [
  'trip.summary',
  'alert.overspeed',
  'alert.periodic.distance',
  'alert.periodic.time',
  ...kVoiceHazardTypes.expand(
    (type) => ['alert.hazard.now.$type', 'alert.hazard.ahead.$type'],
  ),
];

/// Kunci tambahan yang disertakan di paket bawaan dan template lengkap.
/// Jika tidak ada di paket pengguna, aplikasi tetap berjalan tanpa suara untuk
/// peristiwa tersebut.
const List<String> kOptionalVoiceResponseKeys = [
  'greeting.intercom',
  'trip.start',
];

/// Semua kunci respons yang disediakan template lengkap `.dsvoice`.
final List<String> kTemplateVoiceResponseKeys = [
  ...kOptionalVoiceResponseKeys,
  ...kRequiredVoiceResponseKeys,
];

const Set<String> kVoiceTemplateTokens = {
  'speed',
  'limit',
  'distanceKm',
  'totalKm',
  'markerDistanceM',
  'periodicKm',
  'periodicMinutes',
  'avgSpeed',
  'maxSpeed',
  'duration',
};

const List<String> kRequiredVoiceNumberKeys = [
  '0',
  '1',
  '2',
  '3',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
  '10',
  '11',
  '12',
  '13',
  '14',
  '15',
  '16',
  '17',
  '18',
  '19',
  '20',
  '30',
  '40',
  '50',
  '60',
  '70',
  '80',
  '90',
];

const List<String> kRequiredVoiceWordKeys = [
  'hundred',
  'thousand',
  'point',
  'hour',
  'hours',
  'minute',
  'minutes',
];

const Set<String> _allowedAudioExtensions = {
  '.mp3',
  '.ogg',
  '.opus',
  '.wav',
  '.m4a',
  '.aac',
};

class VoicePackException implements Exception {
  final String message;

  const VoicePackException(this.message);

  @override
  String toString() => message;
}

class VoiceResponseVariant {
  /// Setiap segmen adalah path audio relatif atau token `@nama`.
  final List<String> segments;
  final String? text;

  const VoiceResponseVariant({required this.segments, this.text});
}

/// Manifest yang sudah divalidasi secara struktur. File audio belum tentu ada
/// di disk; repository yang memeriksa keberadaan file.
class VoicePackManifest {
  final String id;
  final String name;
  final String description;
  final String accent;
  final String outputLocale;
  final Map<String, List<VoiceResponseVariant>> responses;
  final Map<String, String> numbers;
  final Map<String, String> words;

  const VoicePackManifest({
    required this.id,
    required this.name,
    required this.description,
    required this.accent,
    required this.outputLocale,
    required this.responses,
    required this.numbers,
    required this.words,
  });

  Set<String> get referencedFiles {
    final files = <String>{...numbers.values, ...words.values};
    for (final variants in responses.values) {
      for (final variant in variants) {
        for (final segment in variant.segments) {
          if (!segment.startsWith('@')) files.add(segment);
        }
      }
    }
    return files;
  }

  static VoicePackManifest parse(dynamic raw) {
    if (raw is! Map) {
      throw const VoicePackException('Manifest harus berupa objek JSON.');
    }
    final map = Map<String, dynamic>.from(raw);

    final version = map['schemaVersion'];
    if (version is! int || version != kVoicePackSchemaVersion) {
      throw VoicePackException('schemaVersion harus $kVoicePackSchemaVersion.');
    }

    final id = _requiredString(map, 'id');
    if (!RegExp(r'^[a-z0-9][a-z0-9._-]{1,63}$').hasMatch(id)) {
      throw const VoicePackException(
        'id paket hanya boleh huruf kecil, angka, titik, garis bawah, atau '
        'tanda hubung (2–64 karakter).',
      );
    }

    final name = _requiredString(map, 'name');
    final description = _optionalString(map, 'description');
    final accent = _requiredString(map, 'accent');
    final outputLocale = _optionalString(map, 'outputLocale').isEmpty
        ? 'en-GB'
        : _optionalString(map, 'outputLocale');

    final responses = _parseResponses(map['responses']);
    final numbers = _parseAudioMap(
      map['numbers'],
      'numbers',
      kRequiredVoiceNumberKeys,
    );
    final words = _parseAudioMap(map['words'], 'words', kRequiredVoiceWordKeys);

    return VoicePackManifest(
      id: id,
      name: name,
      description: description,
      accent: accent,
      outputLocale: outputLocale,
      responses: responses,
      numbers: numbers,
      words: words,
    );
  }

  static Map<String, List<VoiceResponseVariant>> _parseResponses(dynamic raw) {
    if (raw is! Map) {
      throw const VoicePackException('Bagian "responses" wajib berupa objek.');
    }
    final result = <String, List<VoiceResponseVariant>>{};
    for (final entry in raw.entries) {
      final key = entry.key.toString();
      final variantsRaw = entry.value;
      if (variantsRaw is! List || variantsRaw.isEmpty) {
        throw VoicePackException(
          'Respons "$key" harus berisi minimal satu varian.',
        );
      }
      if (variantsRaw.length > kVoicePackMaxVariantsPerResponse) {
        throw VoicePackException(
          'Respons "$key" melebihi batas $kVoicePackMaxVariantsPerResponse '
          'varian.',
        );
      }
      final variants = <VoiceResponseVariant>[];
      for (var i = 0; i < variantsRaw.length; i++) {
        final item = variantsRaw[i];
        if (item is! Map) {
          throw VoicePackException(
            'Varian ${i + 1} pada "$key" harus berupa objek.',
          );
        }
        final variantMap = Map<String, dynamic>.from(item);
        final audioRaw = variantMap['audio'];
        final segments = <String>[];
        if (audioRaw is String) {
          segments.add(audioRaw.trim());
        } else if (audioRaw is List && audioRaw.isNotEmpty) {
          for (final segment in audioRaw) {
            if (segment is! String || segment.trim().isEmpty) {
              throw VoicePackException(
                'Segmen audio pada "$key" tidak boleh kosong.',
              );
            }
            segments.add(segment.trim());
          }
        } else {
          throw VoicePackException(
            'Varian ${i + 1} pada "$key" wajib memiliki "audio" berupa path '
            'atau daftar segmen.',
          );
        }
        for (final segment in segments) {
          if (segment.startsWith('@')) {
            final token = segment.substring(1);
            if (!kVoiceTemplateTokens.contains(token)) {
              throw VoicePackException(
                'Token "$segment" pada "$key" tidak dikenal.',
              );
            }
          } else {
            _validateRelativeAudioPath(segment, 'respons "$key"');
          }
        }
        final textRaw = variantMap['text'];
        if (textRaw != null && textRaw is! String) {
          throw VoicePackException(
            '"text" pada varian "$key" harus berupa teks.',
          );
        }
        variants.add(
          VoiceResponseVariant(
            segments: segments,
            text: textRaw is String && textRaw.trim().isNotEmpty
                ? textRaw.trim()
                : null,
          ),
        );
      }
      result[key] = variants;
    }
    for (final key in kRequiredVoiceResponseKeys) {
      if (!result.containsKey(key)) {
        throw VoicePackException('Respons wajib belum ada: "$key".');
      }
    }
    return result;
  }

  static Map<String, String> _parseAudioMap(
    dynamic raw,
    String section,
    List<String> requiredKeys,
  ) {
    if (raw is! Map) {
      throw VoicePackException('Bagian "$section" wajib berupa objek.');
    }
    final result = <String, String>{};
    for (final entry in raw.entries) {
      final key = entry.key.toString();
      final value = entry.value;
      if (value is! String || value.trim().isEmpty) {
        throw VoicePackException(
          'Audio "$section.$key" harus berupa path file.',
        );
      }
      final path = value.trim();
      _validateRelativeAudioPath(path, '$section.$key');
      result[key] = path;
    }
    for (final key in requiredKeys) {
      if (!result.containsKey(key)) {
        throw VoicePackException('Audio wajib belum ada: "$section.$key".');
      }
    }
    return result;
  }

  static String _requiredString(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is! String || value.trim().isEmpty) {
      throw VoicePackException('Field "$key" wajib diisi.');
    }
    return value.trim();
  }

  static String _optionalString(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value == null) return '';
    if (value is! String) {
      throw VoicePackException('Field "$key" harus berupa teks.');
    }
    return value.trim();
  }

  static void _validateRelativeAudioPath(String path, String label) {
    if (path.startsWith('/') || path.startsWith('\\')) {
      throw VoicePackException('Path audio $label harus relatif.');
    }
    if (path.contains('\\') || path.contains(':')) {
      throw VoicePackException(
        'Path audio $label memakai pemisah yang tidak didukung.',
      );
    }
    final parts = path.split('/');
    if (parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw VoicePackException('Path audio $label tidak aman.');
    }
    final lower = path.toLowerCase();
    if (!_allowedAudioExtensions.any(lower.endsWith)) {
      throw VoicePackException(
        'Format audio $label tidak didukung (gunakan mp3, ogg, opus, wav, '
        'm4a, atau aac).',
      );
    }
  }
}

/// Manifest + direktori tempat file audio berada.
class VoicePack {
  final VoicePackManifest manifest;
  final String baseDir;
  final bool builtIn;

  const VoicePack({
    required this.manifest,
    required this.baseDir,
    required this.builtIn,
  });

  String get id => manifest.id;
  String get name => manifest.name;
  String get description => manifest.description;
  String get accent => manifest.accent;
  String get outputLocale => manifest.outputLocale;
  Map<String, List<VoiceResponseVariant>> get responses => manifest.responses;

  String absoluteAudioPath(String relativePath) {
    return p.joinAll([baseDir, ...relativePath.split('/')]);
  }

  String phraseClip(String relativePath) => absoluteAudioPath(relativePath);

  /// Mengubah token numerik menjadi urutan path klip audio.
  List<String> resolveToken(String token, Map<String, num> variables) {
    final name = token.startsWith('@') ? token.substring(1) : token;
    final value = (variables[name] ?? 0).toDouble();
    switch (name) {
      case 'distanceKm':
      case 'totalKm':
      case 'periodicKm':
        return _decimalNumberClips(value);
      case 'duration':
        return _durationClips(value.round());
      case 'speed':
      case 'limit':
      case 'markerDistanceM':
      case 'periodicMinutes':
      case 'avgSpeed':
      case 'maxSpeed':
        return _integerNumberClips(value.round().abs());
      default:
        throw VoicePackException('Token tidak dikenal: "@$name".');
    }
  }

  List<String> _decimalNumberClips(double value) {
    final safe = value.isFinite ? value.abs() : 0.0;
    final scaled = (safe * 10).round();
    final whole = scaled ~/ 10;
    final fraction = scaled % 10;
    final clips = _integerNumberClips(whole);
    if (fraction != 0) {
      clips.add(manifest.words['point']!);
      clips.add(manifest.numbers['$fraction']!);
    }
    return clips;
  }

  List<String> _durationClips(int seconds) {
    var minutes = seconds <= 0 ? 0 : (seconds / 60).round();
    if (seconds > 0 && minutes < 1) minutes = 1;
    final hours = minutes ~/ 60;
    final remainingMinutes = minutes % 60;
    final clips = <String>[];
    if (hours > 0) {
      clips.addAll(_integerNumberClips(hours));
      clips.add(manifest.words[hours == 1 ? 'hour' : 'hours']!);
    }
    if (hours == 0 || remainingMinutes > 0) {
      clips.addAll(_integerNumberClips(remainingMinutes));
      clips.add(manifest.words[remainingMinutes == 1 ? 'minute' : 'minutes']!);
    }
    return clips;
  }

  List<String> _integerNumberClips(int value) {
    final n = value < 0 ? value.abs() : value;
    if (n <= 999999) return _wordsUnderOneMillion(n);
    // Fallback untuk angka yang sangat besar: eja per digit.
    return n
        .toString()
        .split('')
        .map((digit) => manifest.numbers[digit]!)
        .toList(growable: false);
  }

  List<String> _wordsUnderOneMillion(int n) {
    if (n == 0) return [manifest.numbers['0']!];
    if (n < 20) return [manifest.numbers['$n']!];
    if (n < 100) {
      final tens = (n ~/ 10) * 10;
      final ones = n % 10;
      return [
        manifest.numbers['$tens']!,
        if (ones > 0) manifest.numbers['$ones']!,
      ];
    }
    if (n < 1000) {
      final hundreds = n ~/ 100;
      final rest = n % 100;
      return [
        manifest.numbers['$hundreds']!,
        manifest.words['hundred']!,
        if (rest > 0) ..._wordsUnderOneMillion(rest),
      ];
    }
    final thousands = n ~/ 1000;
    final rest = n % 1000;
    return [
      ..._wordsUnderOneMillion(thousands),
      manifest.words['thousand']!,
      if (rest > 0) ..._wordsUnderOneMillion(rest),
    ];
  }
}
