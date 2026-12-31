import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drivesafe/models/voice_pack.dart';
import 'package:drivesafe/services/audio_route_service.dart';
import 'package:drivesafe/services/voice_clip_service.dart';
import 'package:drivesafe/services/voice_pack_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _DiskAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final bytes = await File(key).readAsBytes();
    return ByteData.sublistView(Uint8List.fromList(bytes));
  }
}

class _CaptureAudioRoute extends AudioRouteService {
  Uint8List? savedBytes;
  String? savedName;

  @override
  Future<bool> saveVoicePack({
    required Uint8List bytes,
    required String fileName,
  }) async {
    savedBytes = bytes;
    savedName = fileName;
    return true;
  }
}

class _RecordingAudioRoute extends AudioRouteService {
  final List<String> played = [];

  @override
  Future<bool> playClip(String path) async {
    played.add(path);
    return File(path).existsSync();
  }

  @override
  Future<void> stopClip() async {}
}

class _BatchRecordingAudioRoute extends AudioRouteService {
  final List<List<String>> batches = [];

  @override
  Future<bool> playClips(List<String> paths) async {
    batches.add(List<String>.from(paths));
    return true;
  }

  @override
  Future<void> stopClip() async {}
}

Map<String, dynamic> _manifestMap({
  String id = 'com.test.voice',
  Map<String, dynamic>? responsesOverride,
  String? responseAudio,
}) {
  final responses = <String, dynamic>{};
  for (final key in kRequiredVoiceResponseKeys) {
    responses[key] = [
      {'audio': responseAudio ?? 'audio/clip.mp3'},
    ];
  }
  if (responsesOverride != null) responses.addAll(responsesOverride);
  return {
    'schemaVersion': 1,
    'id': id,
    'name': 'Test Voice',
    'accent': 'en-US',
    'responses': responses,
    'numbers': {
      for (final key in kRequiredVoiceNumberKeys) key: 'audio/n_$key.mp3',
    },
    'words': {
      for (final key in kRequiredVoiceWordKeys) key: 'audio/w_$key.mp3',
    },
  };
}

VoicePackManifest _minimalManifest() {
  return VoicePackManifest.parse(_manifestMap(responseAudio: 'audio/clip.mp3'));
}

List<int> _zipFiles(Map<String, List<int>> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.add(ArchiveFile.bytes(entry.key, entry.value));
  }
  return ZipEncoder().encode(archive);
}

List<int> _validZip({
  String id = 'com.test.voice',
  String? responseAudio,
  Map<String, dynamic>? responsesOverride,
  Map<String, List<int>> extraFiles = const {},
}) {
  final manifest = _manifestMap(
    id: id,
    responseAudio: responseAudio,
    responsesOverride: responsesOverride,
  );
  final parsed = VoicePackManifest.parse(manifest);
  final files = <String, List<int>>{
    'manifest.json': utf8.encode(jsonEncode(manifest)),
  };
  for (final relative in parsed.referencedFiles) {
    files[relative] = utf8.encode('audio-$relative');
  }
  files.addAll(extraFiles);
  return _zipFiles(files);
}

void main() {
  group('VoicePackManifest bawaan', () {
    test('manifest dan seluruh klip bawaan valid', () {
      final raw = File('assets/voicepacks/default/manifest.json')
          .readAsStringSync();
      final manifest = VoicePackManifest.parse(jsonDecode(raw));
      expect(manifest.id, kBuiltInVoicePackId);
      expect(manifest.accent, 'en-GB');
      expect(manifest.outputLocale, 'en-GB');
      expect(
        manifest.responses.keys.toSet(),
        containsAll(kTemplateVoiceResponseKeys),
      );
      for (final relative in manifest.referencedFiles) {
        final file = File('assets/voicepacks/default/$relative');
        expect(file.existsSync(), isTrue, reason: relative);
        expect(file.lengthSync(), greaterThan(0), reason: relative);
      }
    });

    test('folder voicepack-template lengkap dan seluruh klipnya ada', () {
      final raw = File('voicepack-template/manifest.json').readAsStringSync();
      final manifest = VoicePackManifest.parse(jsonDecode(raw));
      expect(manifest.id, 'contoh.suara.anda');
      expect(
        manifest.responses.keys.toSet(),
        containsAll(kTemplateVoiceResponseKeys),
      );
      for (final relative in manifest.referencedFiles) {
        final file = File('voicepack-template/$relative');
        expect(file.existsSync(), isTrue, reason: relative);
        expect(file.lengthSync(), greaterThan(0), reason: relative);
      }
    });

    test('validasi menolak manifest tanpa respons wajib', () {
      final map = _manifestMap();
      (map['responses'] as Map).remove('alert.overspeed');
      expect(
        () => VoicePackManifest.parse(map),
        throwsA(isA<VoicePackException>()),
      );
    });

    test('validasi menolak token tidak dikenal dan path tidak aman', () {
      expect(
        () => VoicePackManifest.parse(
          _manifestMap(
            responsesOverride: {
              'alert.overspeed': [
                {
                  'audio': ['@tidakAda'],
                },
              ],
            },
          ),
        ),
        throwsA(isA<VoicePackException>()),
      );
      expect(
        () => VoicePackManifest.parse(
          _manifestMap(responseAudio: '../rahasia.mp3'),
        ),
        throwsA(isA<VoicePackException>()),
      );
      expect(
        () => VoicePackManifest.parse(
          _manifestMap(responseAudio: '/absolut.mp3'),
        ),
        throwsA(isA<VoicePackException>()),
      );
    });
  });

  group('Verbalisasi nomor & durasi', () {
    late VoicePack pack;

    setUp(() {
      pack = VoicePack(
        manifest: _minimalManifest(),
        baseDir: '/tmp/pack',
        builtIn: true,
      );
    });

    test('angka puluhan, ratusan, ribuan', () {
      expect(pack.resolveToken('@speed', {'speed': 72}), [
        'audio/n_70.mp3',
        'audio/n_2.mp3',
      ]);
      expect(pack.resolveToken('@markerDistanceM', {'markerDistanceM': 200}), [
        'audio/n_2.mp3',
        'audio/w_hundred.mp3',
      ]);
      expect(pack.resolveToken('@limit', {'limit': 1500}), [
        'audio/n_1.mp3',
        'audio/w_thousand.mp3',
        'audio/n_5.mp3',
        'audio/w_hundred.mp3',
      ]);
    });

    test('desimal memakai kata point', () {
      expect(pack.resolveToken('@distanceKm', {'distanceKm': 3.5}), [
        'audio/n_3.mp3',
        'audio/w_point.mp3',
        'audio/n_5.mp3',
      ]);
      expect(pack.resolveToken('@distanceKm', {'distanceKm': 0}), [
        'audio/n_0.mp3',
      ]);
    });

    test('durasi jam dan menit', () {
      expect(pack.resolveToken('@duration', {'duration': 3665}), [
        'audio/n_1.mp3',
        'audio/w_hour.mp3',
        'audio/n_1.mp3',
        'audio/w_minute.mp3',
      ]);
      expect(pack.resolveToken('@duration', {'duration': 125}), [
        'audio/n_2.mp3',
        'audio/w_minutes.mp3',
      ]);
      expect(pack.resolveToken('@duration', {'duration': 10}), [
        'audio/n_1.mp3',
        'audio/w_minute.mp3',
      ]);
    });
  });

  group('VoiceClipService pemutaran klip', () {
    test('token angka memakai path absolut dan seluruh klip diputar', () async {
      final tempDir = await Directory.systemTemp.createTemp('dsvoice_play_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final manifest = VoicePackManifest.parse(
        _manifestMap(
          responsesOverride: {
            'trip.summary': [
              {
                'audio': [
                  'audio/clip.mp3',
                  '@distanceKm',
                  'audio/clip.mp3',
                  '@duration',
                ],
              },
            ],
          },
        ),
      );
      for (final relative in manifest.referencedFiles) {
        final file = File('${tempDir.path}/$relative');
        await file.parent.create(recursive: true);
        await file.writeAsBytes([1, 2, 3]);
      }
      final pack = VoicePack(
        manifest: manifest,
        baseDir: tempDir.path,
        builtIn: false,
      );
      final route = _RecordingAudioRoute();
      final service = VoiceClipService(audioRoute: route, fixedPack: pack);

      await service.speakKey(
        'trip.summary',
        variables: {
          'distanceKm': 3.5,
          'duration': 3665,
          'avgSpeed': 42,
          'maxSpeed': 75,
        },
      );

      expect(route.played, isNotEmpty);
      for (final path in route.played) {
        expect(path, startsWith(tempDir.path));
        expect(File(path).existsSync(), isTrue, reason: path);
      }
      expect(route.played, contains('${tempDir.path}/audio/n_3.mp3'));
      expect(route.played, contains('${tempDir.path}/audio/w_point.mp3'));
      expect(route.played, contains('${tempDir.path}/audio/w_hour.mp3'));
      expect(route.played.length, 9);
      service.dispose();
    });

    test('rangkaian klip dikirim dalam satu batch playClips agar gapless', () async {
      final tempDir = await Directory.systemTemp.createTemp('dsvoice_batch_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final manifest = VoicePackManifest.parse(
        _manifestMap(
          responsesOverride: {
            'alert.overspeed': [
              {
                'audio': [
                  'audio/clip.mp3',
                  '@speed',
                  'audio/clip.mp3',
                  '@limit',
                ],
              },
            ],
          },
        ),
      );
      final pack = VoicePack(
        manifest: manifest,
        baseDir: tempDir.path,
        builtIn: false,
      );
      final route = _BatchRecordingAudioRoute();
      final service = VoiceClipService(audioRoute: route, fixedPack: pack);

      await service.speakKey(
        'alert.overspeed',
        variables: {'speed': 72, 'limit': 60},
      );

      expect(route.batches.length, 1);
      expect(route.batches.first.length, 5);
      service.dispose();
    });
  });

  group('VoicePackRepository impor .dsvoice', () {
    late Directory tempRoot;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('dsvoice_test_');
    });

    tearDown(() async {
      if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
    });

    VoicePackRepository repo() =>
        VoicePackRepository(rootDirProvider: () async => tempRoot);

    test(
      'mengimpor paket valid dan hanya mengekstrak file yang dirujuk',
      () async {
        final zip = _validZip(
          extraFiles: {
            'audio/tidak_dipakai.mp3': [1, 2, 3],
            '../keluar.txt': [9],
          },
        );
        // Path traversal di arsip harus ditolak.
        expect(
          () => repo().importBytes(Uint8List.fromList(zip)),
          throwsA(isA<VoicePackException>()),
        );

        final cleanZip = _validZip(
          extraFiles: {
            'audio/tidak_dipakai.mp3': [1, 2, 3],
          },
        );
        final imported = await repo().importBytes(Uint8List.fromList(cleanZip));
        expect(imported.id, 'com.test.voice');
        expect(imported.builtIn, isFalse);
        expect(File('${imported.baseDir}/audio/clip.mp3').existsSync(), isTrue);
        expect(
          File('${imported.baseDir}/audio/tidak_dipakai.mp3').existsSync(),
          isFalse,
        );
        final loaded = await repo().loadInstalled();
        expect(loaded.map((p) => p.id), contains('com.test.voice'));
      },
    );

    test('menolak arsip tanpa manifest atau audio hilang', () async {
      final missingManifest = _zipFiles({
        'audio/clip.mp3': [1, 2, 3],
      });
      expect(
        () => repo().importBytes(Uint8List.fromList(missingManifest)),
        throwsA(isA<VoicePackException>()),
      );

      final manifest = _manifestMap();
      final missingAudio = _zipFiles({
        'manifest.json': utf8.encode(jsonEncode(manifest)),
      });
      expect(
        () => repo().importBytes(Uint8List.fromList(missingAudio)),
        throwsA(isA<VoicePackException>()),
      );
    });

    test('menolak ID paket bawaan dan ID tidak valid', () async {
      expect(
        () => repo().importBytes(
          Uint8List.fromList(_validZip(id: kBuiltInVoicePackId)),
        ),
        throwsA(isA<VoicePackException>()),
      );
      final manifest = _manifestMap(id: 'ID TIDAK VALID');
      final zip = _zipFiles({
        'manifest.json': utf8.encode(jsonEncode(manifest)),
      });
      expect(
        () => repo().importBytes(Uint8List.fromList(zip)),
        throwsA(isA<VoicePackException>()),
      );
    });

    test('template manifest & arsip dapat dibuat dan diimpor', () async {
      final base = _manifestMap();
      final manifestJson = VoicePackRepository.buildTemplateManifestJson(
        baseManifest: base,
      );
      final decoded = jsonDecode(manifestJson) as Map<String, dynamic>;
      expect(decoded['id'], VoicePackRepository.templatePackId);
      expect(decoded['name'], VoicePackRepository.templatePackName);
      final parsedBase = VoicePackManifest.parse(base);
      final audioFiles = {
        for (final relative in parsedBase.referencedFiles)
          relative: Uint8List.fromList(utf8.encode('audio-$relative')),
      };
      final archiveBytes = VoicePackRepository.buildTemplateArchive(
        baseManifest: base,
        audioFiles: audioFiles,
      );
      final imported = await repo().importBytes(archiveBytes);
      expect(imported.id, VoicePackRepository.templatePackId);
      expect(imported.name, VoicePackRepository.templatePackName);
      expect(imported.builtIn, isFalse);
      for (final relative in imported.manifest.referencedFiles) {
        expect(
          File('${imported.baseDir}/$relative').existsSync(),
          isTrue,
          reason: relative,
        );
      }
    });

    test('template dari aset bawaan lengkap dan dapat diekspor', () async {
      final audio = _CaptureAudioRoute();
      final repoWithAssets = VoicePackRepository(
        audioRoute: audio,
        assets: _DiskAssetBundle(),
        rootDirProvider: () async => tempRoot,
      );
      final text = await repoWithAssets.buildTemplateManifestText();
      expect(text, contains(VoicePackRepository.templatePackId));
      final bytes = await repoWithAssets.buildTemplateBytes();
      expect(bytes.length, greaterThan(10000));
      final imported = await repoWithAssets.importBytes(bytes);
      expect(imported.id, VoicePackRepository.templatePackId);
      expect(
        imported.responses.keys.toSet(),
        containsAll(kTemplateVoiceResponseKeys),
      );

      final saved = await repoWithAssets.exportTemplate();
      expect(saved, isTrue);
      expect(audio.savedName, VoicePackRepository.templateFileName);
      expect(audio.savedBytes, isNotNull);
      final exported = await repoWithAssets.importBytes(audio.savedBytes!);
      expect(exported.id, VoicePackRepository.templatePackId);
    });

    test('impor gagal tidak menimpa paket lama dengan ID sama', () async {
      final first = await repo().importBytes(
        Uint8List.fromList(_validZip(responseAudio: 'audio/lama.mp3')),
      );
      expect(File('${first.baseDir}/audio/lama.mp3').existsSync(), isTrue);

      final brokenManifest = _manifestMap(responseAudio: 'audio/baru.mp3');
      final brokenZip = _zipFiles({
        'manifest.json': utf8.encode(jsonEncode(brokenManifest)),
        'audio/lama.mp3': [1, 2, 3],
      });
      expect(
        () => repo().importBytes(Uint8List.fromList(brokenZip)),
        throwsA(isA<VoicePackException>()),
      );

      final loaded = await repo().loadInstalled();
      expect(loaded, hasLength(1));
      expect(
        loaded.first.manifest.responses['alert.overspeed']!.first.segments,
        ['audio/lama.mp3'],
      );
      expect(
        File('${loaded.first.baseDir}/audio/lama.mp3').existsSync(),
        isTrue,
      );
      expect(
        Directory(tempRoot.path).listSync().where((e) {
          return e is Directory && e.path.split('/').last.startsWith('.import');
        }),
        isEmpty,
      );
    });
  });
}
