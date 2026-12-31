import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/voice_pack.dart';
import '../services/voice_pack_repository.dart';

/// Menyimpan daftar paket suara terpasang dan paket yang sedang aktif.
class VoicePackProvider extends ChangeNotifier {
  static const String activePackPrefsKey = 'activeVoicePackId';

  final VoicePackRepository _repository;
  List<VoicePack> _packs = const [];
  VoicePack? _activePack;
  bool _loading = false;
  bool _initialized = false;
  bool _importing = false;
  bool _exporting = false;
  String? _error;

  VoicePackProvider({VoicePackRepository? repository})
    : _repository = repository ?? VoicePackRepository();

  List<VoicePack> get packs => _packs;
  VoicePack? get activePack => _activePack;
  bool get loading => _loading;
  bool get initialized => _initialized;
  bool get importing => _importing;
  bool get exporting => _exporting;
  String? get error => _error;

  Future<void> initialize() async {
    if (_initialized || _loading) return;
    _loading = true;
    notifyListeners();
    try {
      _packs = await _repository.loadAll();
      String? savedId;
      try {
        final prefs = await SharedPreferences.getInstance();
        savedId = prefs.getString(activePackPrefsKey);
      } catch (_) {}
      _activePack = _find(savedId) ?? _defaultPack();
      _error = null;
    } on VoicePackException catch (e) {
      _error = e.message;
      _packs = const [];
      _activePack = null;
    } catch (_) {
      _error = 'Paket suara belum dapat dimuat.';
      _packs = const [];
      _activePack = null;
    } finally {
      _loading = false;
      _initialized = true;
      notifyListeners();
    }
  }

  VoicePack? _find(String? id) {
    if (id == null) return null;
    for (final pack in _packs) {
      if (pack.id == id) return pack;
    }
    return null;
  }

  VoicePack? _defaultPack() {
    for (final pack in _packs) {
      if (pack.builtIn) return pack;
    }
    return _packs.isEmpty ? null : _packs.first;
  }

  Future<void> selectPack(String id) async {
    final pack = _find(id);
    if (pack == null || pack.id == _activePack?.id) return;
    _activePack = pack;
    _error = null;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(activePackPrefsKey, pack.id);
    } catch (_) {}
  }

  /// Membuka pemilih file dan memasang paket. Mengembalikan null bila
  /// pengguna membatalkan. Melempar [VoicePackException] bila paket tidak valid.
  Future<VoicePack?> importPack() async {
    if (_importing) return null;
    _importing = true;
    _error = null;
    notifyListeners();
    try {
      final imported = await _repository.importFromPicker();
      if (imported == null) return null;
      _packs = await _repository.loadInstalled();
      _activePack = _find(imported.id) ?? _defaultPack();
      _error = null;
      try {
        final prefs = await SharedPreferences.getInstance();
        if (_activePack != null) {
          await prefs.setString(activePackPrefsKey, _activePack!.id);
        }
      } catch (_) {}
      return _activePack ?? imported;
    } on VoicePackException catch (e) {
      _error = e.message;
      rethrow;
    } catch (_) {
      _error = 'Gagal mengimpor paket suara.';
      throw VoicePackException(_error!);
    } finally {
      _importing = false;
      notifyListeners();
    }
  }

  Future<String> loadTemplateManifest() {
    return _repository.buildTemplateManifestText();
  }

  /// Mengekspor paket contoh `.dsvoice` melalui dialog simpan Android.
  Future<bool> exportTemplatePack() async {
    if (_exporting) return false;
    _exporting = true;
    _error = null;
    notifyListeners();
    try {
      return await _repository.exportTemplate();
    } on VoicePackException catch (e) {
      _error = e.message;
      rethrow;
    } catch (_) {
      _error = 'Gagal menyiapkan template paket suara.';
      throw const VoicePackException('Gagal menyiapkan template paket suara.');
    } finally {
      _exporting = false;
      notifyListeners();
    }
  }

  Future<void> deletePack(String id) async {
    final pack = _find(id);
    if (pack == null || pack.builtIn) return;
    await _repository.deletePack(id);
    _packs = await _repository.loadInstalled();
    if (_activePack?.id == id) {
      _activePack = _defaultPack();
      try {
        final prefs = await SharedPreferences.getInstance();
        if (_activePack != null) {
          await prefs.setString(activePackPrefsKey, _activePack!.id);
        } else {
          await prefs.remove(activePackPrefsKey);
        }
      } catch (_) {}
    }
    notifyListeners();
  }
}
