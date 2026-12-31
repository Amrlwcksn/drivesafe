import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Provider tile peta dengan cache disk agar peta tetap tampil untuk area yang
/// pernah dibuka saat perangkat offline.
///
/// Mendukung URL cadangan (mis. Esri lalu OpenStreetMap) dan memvalidasi byte
/// gambar sebelum disimpan agar halaman error tidak ikut ter-cache.
class CachedTileProvider extends TileProvider {
  CachedTileProvider({super.headers});

  static Future<Directory>? _cacheDirFuture;

  static Future<Directory> _cacheDir() {
    return _cacheDirFuture ??= () async {
      try {
        final base = await getApplicationSupportDirectory();
        final dir = Directory(p.join(base.path, 'map_tiles'));
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir;
      } catch (_) {
        final dir = Directory(
          p.join(Directory.systemTemp.path, 'drivesafe_map_tiles'),
        );
        try {
          if (!await dir.exists()) await dir.create(recursive: true);
        } catch (_) {}
        return dir;
      }
    }();
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    final fallback = getTileFallbackUrl(coordinates, options);
    final hasFallback = fallback != null && fallback.isNotEmpty && fallback != url;
    return _CachedTileImage(
      url: url,
      fallbackUrl: hasFallback ? fallback : null,
      cacheFileFuture: _cacheFileFor(url),
      fallbackCacheFileFuture: hasFallback ? _cacheFileFor(fallback) : null,
    );
  }

  Future<File> _cacheFileFor(String url) async {
    final dir = await _cacheDir();
    return File(p.join(dir.path, 'tile_${_fnv1a64(url)}.tile'));
  }

  /// FNV-1a 64-bit hash yang stabil antar-run untuk nama file cache.
  static String _fnv1a64(String value) {
    const offset = 0xcbf29ce484222325;
    const prime = 0x100000001b3;
    var hash = offset;
    for (final code in utf8.encode(value)) {
      hash ^= code;
      hash = (hash * prime) & 0xFFFFFFFFFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}

class _CachedTileImage extends ImageProvider<_CachedTileImage> {
  final String url;
  final String? fallbackUrl;
  final Future<File> cacheFileFuture;
  final Future<File>? fallbackCacheFileFuture;

  const _CachedTileImage({
    required this.url,
    required this.fallbackUrl,
    required this.cacheFileFuture,
    required this.fallbackCacheFileFuture,
  });

  // PNG transparan 1x1 sebagai tile kosong saat offline dan belum ter-cache.
  static final Uint8List _transparentPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  @override
  Future<_CachedTileImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<_CachedTileImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _CachedTileImage key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: 1.0,
      debugLabel: key.url,
    );
  }

  Future<ui.Codec> _loadAsync(
    _CachedTileImage key,
    ImageDecoderCallback decode,
  ) async {
    Uint8List? bytes;
    File? primaryFile;
    File? fallbackFile;
    try {
      primaryFile = await key.cacheFileFuture;
      bytes = await _readImageFile(primaryFile);
    } catch (_) {}

    if (bytes == null) {
      bytes = await _fetchImage(key.url);
      if (bytes != null && primaryFile != null) {
        await _writeCache(primaryFile, bytes);
      }
    }

    if (bytes == null && key.fallbackUrl != null) {
      try {
        fallbackFile = await key.fallbackCacheFileFuture;
        if (fallbackFile != null) {
          bytes = await _readImageFile(fallbackFile);
        }
      } catch (_) {}
      if (bytes == null) {
        bytes = await _fetchImage(key.fallbackUrl!);
        if (bytes != null && fallbackFile != null) {
          await _writeCache(fallbackFile, bytes);
        }
      }
    }

    if (bytes == null || bytes.isEmpty) {
      bytes = _transparentPng;
    }
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      return await decode(buffer);
    } catch (_) {
      final buffer = await ui.ImmutableBuffer.fromUint8List(_transparentPng);
      return decode(buffer);
    }
  }

  static Future<Uint8List?> _readImageFile(File file) async {
    try {
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty || !_looksLikeImage(bytes)) return null;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeCache(File file, Uint8List bytes) async {
    try {
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      final tmp = File('${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp');
      await tmp.writeAsBytes(bytes, flush: false);
      try {
        if (await file.exists()) await file.delete();
        await tmp.rename(file.path);
      } catch (_) {
        try {
          if (await tmp.exists()) await tmp.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  static Future<Uint8List?> _fetchImage(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client
          .getUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 8));
      request.headers.set('User-Agent', 'DriveSafe/1.0 (com.example.drivesafe)');
      request.headers.set('Accept', 'image/png,image/jpeg,image/webp,*/*;q=0.8');
      final response = await request
          .close()
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        await response.drain<void>().catchError((_) {});
        return null;
      }
      final bytes = await consolidateHttpClientResponseBytes(response)
          .timeout(const Duration(seconds: 14));
      if (bytes.isEmpty || !_looksLikeImage(bytes)) return null;
      return bytes;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static bool _looksLikeImage(Uint8List bytes) {
    if (bytes.length < 12) return false;
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true; // PNG
    }
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
      return true; // JPEG
    }
    if (bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return true; // GIF
    }
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true; // WebP
    }
    return false;
  }

  @override
  bool operator ==(Object other) =>
      other is _CachedTileImage &&
      other.url == url &&
      other.fallbackUrl == fallbackUrl;

  @override
  int get hashCode => Object.hash(url, fallbackUrl);
}
