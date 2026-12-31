import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/voice_pack.dart';
import 'audio_route_service.dart';

/// Mengelola paket suara bawaan dan paket `.dsvoice` yang diimpor pengguna.
class VoicePackRepository {
  static const String builtInManifestAsset =
      'assets/voicepacks/default/manifest.json';
  static const String builtInAssetPrefix = 'assets/voicepacks/default/';
  static const int maxImportBytes = 50 * 1024 * 1024;
  static const int maxUncompressedBytes = 100 * 1024 * 1024;
  static const int maxArchiveEntries = 600;
  static const int maxManifestBytes = 2 * 1024 * 1024;
  static const String templatePackId = 'contoh.suara.anda';
  static const String templatePackName = 'Contoh Paket Suara';
  static const String templateFileName = 'template-drivesafe.dsvoice';

  final AudioRouteService _audioRoute;
  final AssetBundle _assets;
  final Future<Directory> Function() _rootDirProvider;

  VoicePackRepository({
    AudioRouteService? audioRoute,
    AssetBundle? assets,
    Future<Directory> Function()? rootDirProvider,
  }) : _audioRoute = audioRoute ?? AudioRouteService(),
       _assets = assets ?? rootBundle,
       _rootDirProvider = rootDirProvider ?? _defaultRootDir;

  static Future<Directory> _defaultRootDir() async {
    final support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'voice_packs'));
  }

  Future<Directory> _ensureRootDir() async {
    final root = await _rootDirProvider();
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root;
  }

  /// Menyiapkan paket bawaan dan memuat seluruh paket yang terpasang.
  Future<List<VoicePack>> loadAll() async {
    await _installBuiltInIfNeeded();
    return loadInstalled();
  }

  Future<void> _installBuiltInIfNeeded() async {
    final manifestRaw = await _assets.loadString(builtInManifestAsset);
    final manifest = _decodeManifest(manifestRaw);
    if (manifest.id != kBuiltInVoicePackId) {
      throw VoicePackException(
        'ID paket bawaan harus "$kBuiltInVoicePackId", ditemukan '
        '"${manifest.id}".',
      );
    }

    final root = await _ensureRootDir();
    final targetDir = Directory(p.join(root.path, kBuiltInVoicePackId));
    final manifestFile = File(p.join(targetDir.path, 'manifest.json'));
    if (await manifestFile.exists()) {
      try {
        final installed = await manifestFile.readAsString();
        if (installed == manifestRaw) {
          await _loadPackFromDirectory(
            targetDir,
            builtIn: true,
            expectedId: kBuiltInVoicePackId,
          );
          return;
        }
      } catch (_) {
        // Salinan bawaan rusak atau versi lama — pasang ulang di bawah.
      }
    }

    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final tempDir = Directory(
      p.join(root.path, '.builtin_$timestamp'),
    );
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
    await tempDir.create(recursive: true);
    try {
      await File(p.join(tempDir.path, 'manifest.json'))
          .writeAsString(manifestRaw, flush: true);
      for (final relative in manifest.referencedFiles) {
        final data = await _assets.load('$builtInAssetPrefix$relative');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final target = File(
          p.joinAll([tempDir.path, ...relative.split('/')]),
        );
        await target.parent.create(recursive: true);
        await target.writeAsBytes(bytes, flush: true);
      }
      await _loadPackFromDirectory(
        tempDir,
        builtIn: true,
        expectedId: kBuiltInVoicePackId,
      );
      if (await targetDir.exists()) await targetDir.delete(recursive: true);
      await tempDir.rename(targetDir.path);
    } catch (e) {
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
      throw VoicePackException('Gagal memasang paket suara bawaan: $e');
    }
  }

  Future<List<VoicePack>> loadInstalled() async {
    final root = await _ensureRootDir();
    final packs = <VoicePack>[];
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final folderName = p.basename(entity.path);
      if (folderName.startsWith('.')) continue;
      try {
        final isBuiltIn = folderName == kBuiltInVoicePackId;
        final pack = await _loadPackFromDirectory(
          entity,
          builtIn: isBuiltIn,
          expectedId: folderName,
        );
        packs.add(pack);
      } catch (_) {
        // Lewati paket rusak tanpa menggagalkan paket lain.
      }
    }
    packs.sort((a, b) {
      if (a.builtIn != b.builtIn) return a.builtIn ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return packs;
  }

  Future<VoicePack> _loadPackFromDirectory(
    Directory dir, {
    required bool builtIn,
    String? expectedId,
  }) async {
    final manifestFile = File(p.join(dir.path, 'manifest.json'));
    if (!await manifestFile.exists()) {
      throw const VoicePackException('manifest.json tidak ditemukan.');
    }
    final raw = await manifestFile.readAsString();
    final manifest = _decodeManifest(raw);
    if (expectedId != null && manifest.id != expectedId) {
      throw VoicePackException(
        'ID paket "${manifest.id}" tidak cocok dengan nama folder '
        '"$expectedId".',
      );
    }
    for (final relative in manifest.referencedFiles) {
      final file = File(p.joinAll([dir.path, ...relative.split('/')]));
      if (!await file.exists()) {
        throw VoicePackException('File audio tidak ditemukan: "$relative".');
      }
      final size = await file.length();
      if (size <= 0) {
        throw VoicePackException('File audio kosong: "$relative".');
      }
      if (size > kVoicePackMaxAudioBytes) {
        throw VoicePackException(
          'File audio terlalu besar: "$relative" (maks 8 MB per klip).',
        );
      }
    }
    return VoicePack(
      manifest: manifest,
      baseDir: dir.path,
      builtIn: builtIn,
    );
  }

  VoicePackManifest _decodeManifest(String raw) {
    try {
      final cleaned = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
      return VoicePackManifest.parse(jsonDecode(cleaned));
    } on VoicePackException {
      rethrow;
    } catch (e) {
      throw VoicePackException('manifest.json tidak valid: $e');
    }
  }

  /// Membuka pemilih dokumen lalu mengimpor paket yang dipilih.
  /// Mengembalikan null jika pengguna membatalkan.
  Future<VoicePack?> importFromPicker() async {
    final path = await _audioRoute.pickVoicePack();
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    try {
      return await importFromFile(file);
    } finally {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
  }

  Future<VoicePack> importFromFile(File file) async {
    final length = await file.length();
    if (length <= 0) {
      throw const VoicePackException('File paket kosong.');
    }
    if (length > maxImportBytes) {
      throw const VoicePackException('Ukuran paket melebihi batas 50 MB.');
    }
    return importBytes(await file.readAsBytes());
  }

  /// Memvalidasi arsip `.dsvoice`, mengekstrak hanya file yang dirujuk
  /// manifest, lalu memasangnya secara atomik ke penyimpanan aplikasi.
  Future<VoicePack> importBytes(Uint8List bytes) async {
    if (bytes.isEmpty) {
      throw const VoicePackException('File paket kosong.');
    }
    if (bytes.length > maxImportBytes) {
      throw const VoicePackException('Ukuran paket melebihi batas 50 MB.');
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: true);
    } catch (_) {
      throw const VoicePackException(
        'File bukan arsip .dsvoice yang valid (harus berupa ZIP).',
      );
    }

    final entries = <String, ArchiveFile>{};
    var totalSize = 0;
    for (final file in archive.files) {
      if (file.isDirectory) continue;
      final name = file.name.replaceAll('\\', '/');
      if (name.startsWith('__MACOSX/') ||
          name == '.DS_Store' ||
          name.endsWith('/.DS_Store') ||
          name == 'Thumbs.db') {
        continue;
      }
      _validateArchivePath(name);
      if (entries.containsKey(name)) {
        throw VoicePackException('Entri arsip ganda: "$name".');
      }
      if (entries.length >= maxArchiveEntries) {
        throw const VoicePackException('Jumlah file dalam paket terlalu banyak.');
      }
      totalSize += file.size;
      if (totalSize > maxUncompressedBytes) {
        throw const VoicePackException('Isi paket terlalu besar setelah dibuka.');
      }
      entries[name] = file;
    }

    final manifestEntry = entries['manifest.json'];
    if (manifestEntry == null) {
      throw const VoicePackException(
        'manifest.json harus berada di root arsip (bukan di dalam folder).',
      );
    }
    if (manifestEntry.size > maxManifestBytes) {
      throw const VoicePackException('manifest.json terlalu besar.');
    }
    String manifestRaw;
    try {
      final data = manifestEntry.readBytes();
      if (data == null) throw const FormatException('manifest kosong');
      manifestRaw = utf8.decode(data);
    } catch (_) {
      throw const VoicePackException('manifest.json bukan teks UTF-8 yang valid.');
    }
    final manifest = _decodeManifest(manifestRaw);
    if (manifest.id == kBuiltInVoicePackId) {
      throw VoicePackException(
        'ID "${manifest.id}" dicadangkan untuk paket bawaan. Gunakan ID lain.',
      );
    }

    final referenced = manifest.referencedFiles;
    final fileData = <String, Uint8List>{};
    for (final relative in referenced) {
      final entry = entries[relative];
      if (entry == null) {
        throw VoicePackException('File yang dirujuk manifest tidak ada: "$relative".');
      }
      if (entry.size <= 0) {
        throw VoicePackException('File audio kosong: "$relative".');
      }
      if (entry.size > kVoicePackMaxAudioBytes) {
        throw VoicePackException(
          'File audio terlalu besar: "$relative" (maks 8 MB per klip).',
        );
      }
      Uint8List? data;
      try {
        data = entry.readBytes();
      } catch (_) {
        throw VoicePackException('Gagal membaca file: "$relative".');
      }
      if (data == null || data.isEmpty) {
        throw VoicePackException('File audio kosong: "$relative".');
      }
      if (data.length > kVoicePackMaxAudioBytes) {
        throw VoicePackException(
          'File audio terlalu besar: "$relative" (maks 8 MB per klip).',
        );
      }
      fileData[relative] = data;
    }

    final root = await _ensureRootDir();
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final tempDir = Directory(p.join(root.path, '.import_${manifest.id}_$timestamp'));
    final targetDir = Directory(p.join(root.path, manifest.id));
    try {
      await tempDir.create(recursive: true);
      await File(p.join(tempDir.path, 'manifest.json'))
          .writeAsString(manifestRaw, flush: true);
      for (final entry in fileData.entries) {
        final target = File(
          p.joinAll([tempDir.path, ...entry.key.split('/')]),
        );
        await target.parent.create(recursive: true);
        await target.writeAsBytes(entry.value, flush: true);
      }
      await _loadPackFromDirectory(
        tempDir,
        builtIn: false,
        expectedId: manifest.id,
      );
      if (await targetDir.exists()) {
        await targetDir.delete(recursive: true);
      }
      await tempDir.rename(targetDir.path);
    } catch (e) {
      if (await tempDir.exists()) {
        try {
          await tempDir.delete(recursive: true);
        } catch (_) {}
      }
      if (e is VoicePackException) rethrow;
      throw VoicePackException('Gagal memasang paket suara: $e');
    }

    return VoicePack(
      manifest: manifest,
      baseDir: targetDir.path,
      builtIn: false,
    );
  }

  /// Menyusun teks manifest contoh berdasarkan manifest paket bawaan dengan
  /// ID dan nama baru agar dapat diimpor sebagai paket pengguna.
  static String buildTemplateManifestJson({
    required Map<String, dynamic> baseManifest,
    String id = templatePackId,
    String name = templatePackName,
    String description =
        'Paket suara contoh buatan pengguna. Ganti klip audio dan sesuaikan '
        'manifest.json sebelum mengimpor.',
    String accent = 'en-GB',
  }) {
    final map = Map<String, dynamic>.from(baseManifest);
    map['schemaVersion'] = kVoicePackSchemaVersion;
    map['id'] = id;
    map['name'] = name;
    map['description'] = description;
    map['accent'] = accent;
    map['outputLocale'] = map['outputLocale'] is String
        ? map['outputLocale']
        : accent;
    final valid = VoicePackManifest.parse(map);
    final normalized = Map<String, dynamic>.from(map);
    normalized['id'] = valid.id;
    normalized['name'] = valid.name;
    normalized['description'] = valid.description;
    normalized['accent'] = valid.accent;
    normalized['outputLocale'] = valid.outputLocale;
    return const JsonEncoder.withIndent('  ').convert(normalized);
  }

  /// Membangun arsip `.dsvoice` contoh yang valid dan dapat langsung diimpor.
  static Uint8List buildTemplateArchive({
    required Map<String, dynamic> baseManifest,
    required Map<String, Uint8List> audioFiles,
    String id = templatePackId,
    String name = templatePackName,
    String description =
        'Paket suara contoh buatan pengguna. Ganti klip audio dan sesuaikan '
        'manifest.json sebelum mengimpor.',
    String accent = 'en-GB',
  }) {
    final manifestJson = buildTemplateManifestJson(
      baseManifest: baseManifest,
      id: id,
      name: name,
      description: description,
      accent: accent,
    );
    final manifest = VoicePackManifest.parse(jsonDecode(manifestJson));
    final archive = Archive();
    archive.add(
      ArchiveFile.bytes('manifest.json', utf8.encode(manifestJson)),
    );
    final referenced = manifest.referencedFiles.toList()..sort();
    for (final relative in referenced) {
      final bytes = audioFiles[relative];
      if (bytes == null || bytes.isEmpty) {
        throw VoicePackException(
          'File audio template tidak ditemukan: "$relative".',
        );
      }
      if (bytes.length > kVoicePackMaxAudioBytes) {
        throw VoicePackException(
          'File audio template terlalu besar: "$relative" (maks 8 MB per klip).',
        );
      }
      archive.add(ArchiveFile.bytes(relative, bytes));
    }
    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  Future<Map<String, dynamic>> _loadBuiltInManifestMap() async {
    final raw = await _assets.loadString(builtInManifestAsset);
    dynamic decoded;
    try {
      decoded = jsonDecode(
        raw.startsWith('\uFEFF') ? raw.substring(1) : raw,
      );
    } catch (e) {
      throw VoicePackException('Manifest bawaan tidak dapat dibaca: $e');
    }
    if (decoded is! Map) {
      throw const VoicePackException('Manifest bawaan tidak valid.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<String> buildTemplateManifestText({
    String id = templatePackId,
    String name = templatePackName,
  }) async {
    final base = await _loadBuiltInManifestMap();
    return buildTemplateManifestJson(
      baseManifest: base,
      id: id,
      name: name,
    );
  }

  Future<Uint8List> buildTemplateBytes({
    String id = templatePackId,
    String name = templatePackName,
  }) async {
    final base = await _loadBuiltInManifestMap();
    final manifestJson = buildTemplateManifestJson(
      baseManifest: base,
      id: id,
      name: name,
    );
    final manifest = VoicePackManifest.parse(jsonDecode(manifestJson));
    final files = <String, Uint8List>{};
    for (final relative in manifest.referencedFiles) {
      final data = await _assets.load('$builtInAssetPrefix$relative');
      files[relative] = Uint8List.fromList(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    }
    return buildTemplateArchive(
      baseManifest: base,
      audioFiles: files,
      id: id,
      name: name,
    );
  }

  Future<bool> exportTemplate({
    String id = templatePackId,
    String name = templatePackName,
  }) async {
    final bytes = await buildTemplateBytes(id: id, name: name);
    return _audioRoute.saveVoicePack(
      bytes: bytes,
      fileName: templateFileName,
    );
  }

  void _validateArchivePath(String name) {
    if (name.isEmpty ||
        name.startsWith('/') ||
        name.contains(':') ||
        name.contains('\u0000')) {
      throw VoicePackException('Path tidak aman di arsip: "$name".');
    }
    final parts = name.split('/');
    if (parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
      throw VoicePackException('Path tidak aman di arsip: "$name".');
    }
  }

  Future<void> deletePack(String id) async {
    if (id == kBuiltInVoicePackId) {
      throw const VoicePackException('Paket bawaan tidak dapat dihapus.');
    }
    if (!RegExp(r'^[a-z0-9][a-z0-9._-]{1,63}$').hasMatch(id)) {
      throw const VoicePackException('ID paket tidak valid.');
    }
    final root = await _ensureRootDir();
    final dir = Directory(p.join(root.path, id));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}
