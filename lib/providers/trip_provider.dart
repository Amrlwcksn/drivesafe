import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';

import '../core/utils/distance_calculator.dart';
import '../core/utils/formatters.dart';
import '../models/hazard_marker.dart';
import '../models/trip_alert.dart';
import '../models/trip_point.dart';
import '../models/trip_session.dart';
import '../services/alert_engine.dart';
import '../services/audio_route_service.dart';
import '../services/database_service.dart';
import '../services/voice_clip_service.dart';
import '../services/voice_queue.dart';
import 'marker_provider.dart';
import 'settings_provider.dart';
import 'voice_pack_provider.dart';

class TripProvider with ChangeNotifier {
  final SettingsProvider settings;
  final MarkerProvider markerProvider;
  final DatabaseService db;
  final AudioRouteService audioRoute;
  final VoicePackProvider? voicePacks;
  final DateTime Function() _now;
  late final VoiceClipService voice;

  TripProvider({
    required this.settings,
    required this.markerProvider,
    DatabaseService? database,
    AudioRouteService? audioRoute,
    VoiceClipService? voice,
    this.voicePacks,
    DateTime Function()? clock,
  }) : db = database ?? DatabaseService.instance,
       audioRoute = audioRoute ?? AudioRouteService(),
       _now = clock ?? DateTime.now {
    this.voice =
        voice ??
        VoiceClipService(audioRoute: this.audioRoute, packs: voicePacks);
  }

  final AlertEngine _alertEngine = AlertEngine();
  bool _initialized = false;
  bool _disposed = false;

  // ---------------- Rekaman perjalanan ----------------
  bool _isRecording = false;
  bool _startingTrip = false;
  int? _activeSessionId;
  DateTime? _startedAt;
  Duration _elapsed = Duration.zero;
  double _distanceKm = 0;
  double _currentSpeedKmh = 0;
  double _maxSpeedKmh = 0;
  double? _latitude;
  double? _longitude;
  double _heading = 0;
  double _accuracy = 0;
  Position? _lastPosition;
  DateTime? _lastPositionAt;
  DateTime? _lastPointAt;
  StreamSubscription<Position>? _positionSub;
  Timer? _ticker;
  int _tickCount = 0;
  final List<TripPoint> _pendingPoints = [];
  final List<TripPoint> _liveTrack = [];
  bool _flushing = false;
  double _totalDistanceKm = 0;

  // ---------------- Peringatan & penanda ----------------
  HazardMarker? _nextMarker;
  double? _nextMarkerDistanceM;

  // ---------------- Suara (output info GPS) ----------------
  bool _isSpeaking = false;
  String? _errorMessage;
  final Set<String> _connectedAudioDeviceIds = {};
  DateTime? _lastIntercomGreetingAt;

  // ---------------- Getter publik ----------------
  bool get isInitialized => _initialized;
  bool get isRecording => _isRecording;
  bool get isStartingTrip => _startingTrip;
  int? get activeSessionId => _activeSessionId;
  DateTime? get startedAt => _startedAt;
  Duration get elapsed => _elapsed;
  double get distanceKm => _distanceKm;
  double get currentSpeedKmh => _currentSpeedKmh;
  double get maxSpeedKmh => _maxSpeedKmh;
  double get avgSpeedKmh {
    final seconds = _elapsed.inSeconds;
    if (seconds <= 0) return 0;
    return _distanceKm / (seconds / 3600);
  }

  double? get latitude => _latitude;
  double? get longitude => _longitude;
  double get heading => _heading;
  double get accuracy => _accuracy;
  double get totalDistanceKm => _totalDistanceKm;
  List<TripPoint> get liveTrack => List.unmodifiable(_liveTrack);
  HazardMarker? get nextMarker => _nextMarker;
  double? get nextMarkerDistanceM => _nextMarkerDistanceM;
  bool get isSpeaking => _isSpeaking;
  String? get errorMessage => _errorMessage;

  String get alertStatusText {
    if (_isSpeaking) return 'Memutar informasi dari data GPS...';
    if (_isRecording) return 'Merekam GPS • info suara aktif';
    return 'Siap merekam GPS untuk info perjalanan';
  }

  // ---------------- Inisialisasi ----------------
  Future<void> initialize() async {
    if (_initialized || _disposed) return;
    _initialized = true;

    settings.addListener(_onSettingsChanged);
    markerProvider.addListener(_onMarkersChanged);
    voice.onSpeakingChanged = _onSpeakingChanged;

    _configureAlertEngine();
    unawaited(audioRoute.setVoiceVolume(settings.voiceVolume));
    await refreshTotalDistance();
    audioRoute.onAudioDevicesChanged = _handleAudioDevicesChanged;
    try {
      final devices = await audioRoute.startAudioDeviceMonitoring();
      _handleAudioDevicesChanged(devices);
    } catch (_) {}
    try {
      await audioRoute.startForegroundService();
    } catch (_) {}
    _safeNotify();
  }

  static const Set<int> _bluetoothAudioTypes = {
    7, // AudioDeviceInfo.TYPE_BLUETOOTH_SCO
    8, // AudioDeviceInfo.TYPE_BLUETOOTH_A2DP
    26, // AudioDeviceInfo.TYPE_BLE_HEADSET
    27, // AudioDeviceInfo.TYPE_BLE_SPEAKER
  };

  static const Duration _intercomGreetingCooldown = Duration(seconds: 5);

  void _handleAudioDevicesChanged(List<Map<String, dynamic>> devices) {
    if (_disposed) return;
    final currentKeys = <String>{};
    for (final device in devices) {
      final key = _audioDeviceKey(device);
      if (key != null) currentKeys.add(key);
    }
    if (currentKeys.isEmpty) {
      _connectedAudioDeviceIds.clear();
      return;
    }

    final hasNewDevice = currentKeys.any(
      (key) => !_connectedAudioDeviceIds.contains(key),
    );

    _connectedAudioDeviceIds
      ..clear()
      ..addAll(currentKeys);
    if (hasNewDevice) {
      final now = _now();
      final last = _lastIntercomGreetingAt;
      if (last != null && now.difference(last) < _intercomGreetingCooldown) {
        return;
      }
      _lastIntercomGreetingAt = now;
      unawaited(
        voice.speakKey('greeting.intercom', priority: VoicePriority.command),
      );
    }
  }

  String? _audioDeviceKey(Map<String, dynamic> device) {
    final type = device['type'] as int?;
    if (type != null && _bluetoothAudioTypes.contains(type)) {
      // Semua profil Bluetooth (A2DP, SCO, BLE) dianggap satu koneksi
      // intercom agar perpindahan/penambahan profil tidak memutar sapaan ganda.
      return 'bluetooth_audio';
    }

    final id = device['id'];
    if (id != null) return 'id_$id';
    final rawName = (device['name'] as String?)?.trim() ?? '';
    if (rawName.isNotEmpty) return 'name_${rawName.toLowerCase()}';
    return null;
  }

  Future<void> refreshTotalDistance() async {
    try {
      _totalDistanceKm = await db.getTotalDistanceKm();
    } catch (_) {
      _totalDistanceKm = 0;
    }
    _safeNotify();
  }

  void _configureAlertEngine() {
    _alertEngine.configure(
      AlertSettings(
        speedLimitKmh: settings.speedLimitKmh,
        periodicDistanceKm: settings.distanceAnnounceKm,
        periodicMinutes: settings.distanceAnnounceMin,
      ),
    );
  }

  void _onSettingsChanged() {
    if (_disposed) return;
    _configureAlertEngine();
    unawaited(audioRoute.setVoiceVolume(settings.voiceVolume));
    _safeNotify();
  }

  void _onSpeakingChanged(bool speaking) {
    _isSpeaking = speaking;
    _safeNotify();
  }

  void _onMarkersChanged() {
    if (_disposed) return;
    _updateNextMarker();
    _safeNotify();
  }

  void _updateNextMarker() {
    final lat = _latitude;
    final lng = _longitude;
    if (lat == null || lng == null) {
      _nextMarker = null;
      _nextMarkerDistanceM = null;
      return;
    }
    final result = _alertEngine.nextMarker(
      latitude: lat,
      longitude: lng,
      bearing: _heading,
      markers: markerProvider.activeMarkers,
    );
    _nextMarker = result?.marker;
    _nextMarkerDistanceM = result?.distanceM;
  }

  Future<({double latitude, double longitude})?> _coordinatesForHazard() async {
    if (_latitude != null && _longitude != null) {
      return (latitude: _latitude!, longitude: _longitude!);
    }
    final granted = await _ensureLocationPermission();
    if (!granted) return null;
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 5),
        ),
      ).timeout(const Duration(seconds: 6));
      _applyLivePosition(position);
      return (latitude: position.latitude, longitude: position.longitude);
    } catch (_) {
      return null;
    }
  }

  // ---------------- Penanda bahaya manual ----------------
  Future<bool> markHazardManually() async {
    _errorMessage = null;
    final coords = await _coordinatesForHazard();
    if (coords == null) {
      _errorMessage = 'Lokasi belum tersedia. Aktifkan GPS dan izin lokasi terlebih dahulu.';
      _safeNotify();
      return false;
    }
    final id = await markerProvider.addQuickHazard(
      latitude: coords.latitude,
      longitude: coords.longitude,
      defaultRadiusM: settings.hazardRadiusDefaultM,
    );
    if (id == null) {
      _errorMessage = markerProvider.lastError ?? 'Gagal menandai bahaya.';
      _safeNotify();
      return false;
    }
    _safeNotify();
    return true;
  }

  // ---------------- GPS & perekaman ----------------
  Future<bool> _ensureLocationPermission() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _errorMessage = 'Layanan lokasi (GPS) nonaktif.';
        return false;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _errorMessage = 'Izin lokasi ditolak.';
        return false;
      }
      return true;
    } catch (_) {
      _errorMessage = 'Tidak dapat mengakses layanan lokasi.';
      return false;
    }
  }

  /// Mendapatkan posisi GPS saat ini untuk peta dan tombol "lokasi saya".
  ///
  /// Bila [requestPermission] false, metode ini tidak memunculkan dialog izin
  /// dan tidak mengubah pesan error — dipakai untuk percobaan awal yang tenang.
  Future<bool> locateCurrent({bool requestPermission = true}) async {
    if (_disposed) return false;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (requestPermission) {
          _errorMessage = 'Layanan lokasi (GPS) nonaktif.';
          _safeNotify();
        }
        return false;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (requestPermission) {
          _errorMessage = 'Izin lokasi ditolak.';
          _safeNotify();
        }
        return false;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 5),
        ),
      ).timeout(const Duration(seconds: 6));
      _handlePosition(position);
      if (requestPermission) {
        _errorMessage = null;
        _safeNotify();
      }
      return true;
    } catch (_) {
      if (requestPermission) {
        _errorMessage = 'Tidak dapat mengakses layanan lokasi.';
        _safeNotify();
      }
      return false;
    }
  }

  Future<bool> startTrip() async {
    if (_isRecording || _startingTrip) return _isRecording;
    _startingTrip = true;
    _errorMessage = null;
    _safeNotify();
    try {
      final granted = await _ensureLocationPermission();
      if (!granted) {
        _errorMessage ??= 'Izin lokasi diperlukan untuk merekam perjalanan.';
        return false;
      }

      final now = DateTime.now();
      Position? initial;
      try {
        initial = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 5),
          ),
        ).timeout(const Duration(seconds: 6));
      } catch (_) {
        initial = null;
      }

      _startedAt = now;
      _elapsed = Duration.zero;
      _distanceKm = 0;
      _currentSpeedKmh = 0;
      _maxSpeedKmh = 0;
      _pendingPoints.clear();
      _liveTrack.clear();
      _lastPosition = null;
      _lastPositionAt = null;
      _lastPointAt = null;
      _tickCount = 0;
      _nextMarker = null;
      _nextMarkerDistanceM = null;
      _alertEngine.reset();

      final session = TripSession(
        startedAt: now,
        endedAt: now,
        distanceKm: 0,
        durationSec: 0,
        avgSpeedKmh: 0,
        maxSpeedKmh: 0,
        notes: '',
        editedManually: false,
        createdAt: now,
        updatedAt: now,
      );
      _activeSessionId = await db.insertTripSession(session);
      _isRecording = true;

      if (initial != null) {
        _handlePosition(initial, initial: true);
      }

      _positionSub =
          Geolocator.getPositionStream(
            locationSettings: AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
              intervalDuration: const Duration(seconds: 2),
            ),
          ).listen(
            _handlePosition,
            onError: (_) {
              _errorMessage = 'Sinyal GPS terputus sementara.';
              _safeNotify();
            },
            cancelOnError: false,
          );

      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());

      try {
        await audioRoute.startForegroundService();
      } catch (_) {}

      unawaited(voice.speakKey('trip.start', priority: VoicePriority.command));
      _errorMessage = null;
      return true;
    } catch (e) {
      _errorMessage = 'Gagal memulai perjalanan: $e';
      _isRecording = false;
      return false;
    } finally {
      _startingTrip = false;
      _safeNotify();
    }
  }

  void _applyLivePosition(Position position) {
    _latitude = position.latitude;
    _longitude = position.longitude;
    _accuracy = position.accuracy;
    final speedMs = position.speed;
    if (speedMs.isFinite && speedMs > 0) {
      final kmh = speedMs * 3.6;
      if (kmh <= 300) _currentSpeedKmh = kmh;
    }
    if (position.heading.isFinite && position.heading >= 0) {
      _heading = position.heading;
    }
  }

  void _handlePosition(Position position, {bool initial = false}) {
    if (_disposed) return;
    final now = position.timestamp.isUtc
        ? position.timestamp.toLocal()
        : position.timestamp;
    final effectiveNow = now.isAfter(DateTime.now())
        ? DateTime.now()
        : (now.year < 2000 ? DateTime.now() : now);

    _latitude = position.latitude;
    _longitude = position.longitude;
    _accuracy = position.accuracy;

    final previous = _lastPosition;
    double movedM = 0;
    if (previous != null) {
      movedM = DistanceCalculator.haversineMeters(
        previous.latitude,
        previous.longitude,
        position.latitude,
        position.longitude,
      );
    }

    var speedKmh = position.speed.isFinite && position.speed > 0
        ? position.speed * 3.6
        : 0.0;
    if (speedKmh <= 0 && previous != null && _lastPositionAt != null) {
      final dt =
          effectiveNow.difference(_lastPositionAt!).inMilliseconds / 1000.0;
      if (dt > 0 && movedM > 1) {
        speedKmh = (movedM / dt) * 3.6;
      }
    }
    if (speedKmh > 300) speedKmh = 300;
    _currentSpeedKmh = speedKmh;

    if (position.heading.isFinite && position.heading >= 0) {
      _heading = position.heading;
    } else if (previous != null && movedM >= 3 && speedKmh >= 2) {
      _heading = DistanceCalculator.bearingDegrees(
        previous.latitude,
        previous.longitude,
        position.latitude,
        position.longitude,
      );
    }

    if (!_isRecording || _activeSessionId == null) {
      _lastPosition = position;
      _lastPositionAt = effectiveNow;
      _safeNotify();
      return;
    }

    // Akumulasi jarak: abaikan lompatan GPS tidak wajar dan noise kecil.
    final accurateEnough = position.accuracy <= 60 || position.accuracy <= 0;
    if (previous != null && movedM >= 3 && movedM < 1500 && accurateEnough) {
      _distanceKm += movedM / 1000.0;
    }
    if (speedKmh > _maxSpeedKmh) _maxSpeedKmh = speedKmh;

    final shouldAddPoint =
        initial ||
        _lastPointAt == null ||
        movedM >= 5 ||
        effectiveNow.difference(_lastPointAt!).inSeconds >= 3;
    if (shouldAddPoint) {
      final speedMs = position.speed.isFinite && position.speed >= 0
          ? position.speed
          : speedKmh / 3.6;
      final point = TripPoint(
        tripSessionId: _activeSessionId,
        latitude: position.latitude,
        longitude: position.longitude,
        speed: speedMs,
        altitude: position.altitude.isFinite ? position.altitude : null,
        accuracy: position.accuracy,
        recordedAt: effectiveNow,
      );
      _pendingPoints.add(point);
      _liveTrack.add(point);
      if (_liveTrack.length > 4000) {
        _liveTrack.removeRange(0, _liveTrack.length - 4000);
      }
      _lastPointAt = effectiveNow;
      if (_pendingPoints.length >= 5) {
        unawaited(_flushPendingPoints());
      }
    }

    _lastPosition = position;
    _lastPositionAt = effectiveNow;

    _runAlerts(effectiveNow);
    _updateNextMarker();
    _safeNotify();
  }

  void _runAlerts(DateTime now) {
    if (_startedAt == null) return;
    final lat = _latitude;
    final lng = _longitude;
    if (lat == null || lng == null) return;
    final events = _alertEngine.update(
      latitude: lat,
      longitude: lng,
      speedKmh: _currentSpeedKmh,
      bearing: _heading,
      tripDistanceKm: _distanceKm,
      elapsed: now.difference(_startedAt!),
      now: now,
      markers: markerProvider.activeMarkers,
    );
    for (final event in events) {
      if (event.kind == AlertKind.hazard && event.marker != null) {
        final marker = event.marker!;
        if (_activeSessionId != null) {
          unawaited(
            db
                .insertTripAlert(
                  TripAlert(
                    tripSessionId: _activeSessionId!,
                    hazardMarkerId: marker.id,
                    triggeredAt: now,
                    distanceM: event.distanceM ?? 0,
                    snapshotLabel: marker.label,
                    snapshotVoiceText: marker.voiceText,
                  ),
                )
                .catchError((_) => 0),
          );
        }
      }
      final priority = event.priority >= 3
          ? VoicePriority.alert
          : VoicePriority.periodic;
      unawaited(
        voice.speakKey(
          event.voiceKey,
          variables: event.voiceVariables,
          priority: priority,
        ),
      );
    }
  }

  void _onTick() {
    if (!_isRecording || _startedAt == null) return;
    _elapsed = DateTime.now().difference(_startedAt!);
    _tickCount++;
    if (_pendingPoints.isNotEmpty) {
      unawaited(_flushPendingPoints());
    }
    if (_tickCount % 10 == 0) {
      unawaited(_persistProgress());
    }
    _safeNotify();
  }

  Future<void> _persistProgress() async {
    final sessionId = _activeSessionId;
    final startedAt = _startedAt;
    if (sessionId == null || startedAt == null || !_isRecording) return;
    final now = DateTime.now();
    try {
      if (!_isRecording || _activeSessionId != sessionId) return;
      final session = TripSession(
        id: sessionId,
        startedAt: startedAt,
        endedAt: now,
        distanceKm: _distanceKm,
        durationSec: now.difference(startedAt).inSeconds,
        avgSpeedKmh: avgSpeedKmh,
        maxSpeedKmh: _maxSpeedKmh,
        notes: '',
        editedManually: false,
        createdAt: startedAt,
        updatedAt: now,
      );
      await db.updateTripSession(session);
    } catch (_) {}
  }

  Future<void> _flushPendingPoints() async {
    if (_flushing) return;
    final sessionId = _activeSessionId;
    if (sessionId == null || _pendingPoints.isEmpty) return;
    _flushing = true;
    try {
      while (_pendingPoints.isNotEmpty) {
        final batch = List<TripPoint>.from(_pendingPoints);
        _pendingPoints.clear();
        await db.insertTripPoints(batch);
      }
    } catch (_) {
      // Abaikan kegagalan sementara penulisan batch; titik berikutnya tetap jalan.
    } finally {
      _flushing = false;
    }
  }

  Future<String> stopTrip() async {
    if (!_isRecording) return 'Tidak sedang ada perjalanan.';
    final sessionId = _activeSessionId;
    final startedAt = _startedAt;
    _ticker?.cancel();
    _ticker = null;
    await _positionSub?.cancel();
    _positionSub = null;

    _isRecording = false;
    final endedAt = DateTime.now();
    final duration = endedAt.difference(startedAt ?? endedAt);
    final durationSec = duration.inSeconds;
    final distance = _distanceKm;
    final avg = durationSec > 0 ? distance / (durationSec / 3600) : 0.0;
    final maxSpeed = _maxSpeedKmh;
    _elapsed = duration;
    _currentSpeedKmh = 0;

    // Tunggu flush yang mungkin sedang berjalan, lalu simpan sisa titik.
    while (_flushing) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await _flushPendingPoints();
    while (_flushing) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    if (sessionId != null && startedAt != null) {
      try {
        await db.updateTripSession(
          TripSession(
            id: sessionId,
            startedAt: startedAt,
            endedAt: endedAt,
            distanceKm: distance,
            durationSec: durationSec,
            avgSpeedKmh: avg,
            maxSpeedKmh: maxSpeed,
            notes: '',
            editedManually: false,
            createdAt: startedAt,
            updatedAt: endedAt,
          ),
        );
      } catch (_) {
        _errorMessage = 'Gagal menyimpan arsip perjalanan.';
      }
    }
    _activeSessionId = null;
    await refreshTotalDistance();

    final summary =
        'Perjalanan selesai. Jarak ${formatDistanceKm(distance)}, '
        'durasi ${formatDuration(durationSec)}, '
        'kecepatan rata-rata ${avg.round()} km/j, '
        'maksimal ${maxSpeed.round()} km/j.';
    if (!_disposed) {
      unawaited(
        voice.speakKey(
          'trip.summary',
          variables: {
            'distanceKm': distance,
            'duration': durationSec,
            'avgSpeed': avg.round(),
            'maxSpeed': maxSpeed.round(),
          },
          priority: VoicePriority.command,
        ),
      );
    }
    _safeNotify();
    return summary;
  }

  // ---------------- Util ----------------
  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    settings.removeListener(_onSettingsChanged);
    markerProvider.removeListener(_onMarkersChanged);
    _ticker?.cancel();
    unawaited(_positionSub?.cancel());
    voice.dispose();
    unawaited(audioRoute.stopForegroundService());
    super.dispose();
  }
}
