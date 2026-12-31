# DriveSafe

**DriveSafe** adalah aplikasi asisten pengendara **offline-first** untuk sepeda motor maupun mobil yang dibangun dengan Flutter. Aplikasi ini merekam perjalanan GPS secara lokal, memberikan peringatan suara berbasis data GPS melalui paket suara `.dsvoice` (tanpa TTS, tanpa mikrofon/PTT, dan tanpa koneksi internet wajib), serta menyediakan arsip, ekspor `.json`, dan *replay* perjalanan interaktif.

---

## Fitur Utama

- **Perekaman Perjalanan GPS Offline**
  - Merekam sesi perjalanan, titik rute (`latitude`, `longitude`, kecepatan, elevasi, akurasi, waktu), jarak tempuh, durasi, kecepatan rata-rata, dan kecepatan maksimum ke SQLite lokal (`drivesafe.db`).
  - Berjalan dengan *foreground service* Android agar perekaman tetap stabil saat layar mati atau aplikasi di latar belakang.
- **Informasi & Peringatan Suara Berbasis Paket `.dsvoice`**
  - Pemutaran klip audio **gapless** melalui satu aliran `AudioTrack` native Android (`GaplessClipPlayer.kt`) dengan pemangkasan jeda hening (*silence trimming*), *micro-crossfade*, *audio ducking*, serta penguatan volume hingga **200% (Boost)** dengan *soft-knee limiter*.
  - Peringatan **Overspeed** sesuai batas kecepatan pengguna, info **jarak/waktu berkala**, peringatan **penanda bahaya** berdasarkan jarak dan arah gerak (*heading/bearing*), serta sapaan otomatis saat **intercom/headset Bluetooth** tersambung (satu kali per koneksi).
  - Paket suara bawaan contoh (`builtin.british-female`) terpasang otomatis; pengguna dapat mengimpor, memilih, mengekspor template, atau menghapus paket `.dsvoice` di **Pengaturan → Paket Suara**.
- **Penanda Bahaya Pribadi (CRUD + Peta)**
  - Tambah, edit penuh (label, tipe, koordinat, radius 50–1000 m, teks suara, status aktif), duplikat, dan hapus penanda bahaya lokal.
- **Arsip, Ekspor JSON, & Replay Perjalanan**
  - Lihat daftar perjalanan, statistik, peta rute, dan edit manual catatan/jarak/waktu.
  - **Unduh JSON** per perjalanan atau seluruh perjalanan langsung ke folder **`Download/drivesave/`** dalam format terstruktur (`schemaVersion: 1`) untuk diolah kembali.
  - **Replay Perjalanan Interaktif** dengan peta penuh (*Jalan / Satelit / Hybrid*), panah arah bergerak, HUD telemetri *realtime*, *timeline scrubber*, pengatur kecepatan putar (`1×`–`30×`), grafik elevasi & kecepatan, log peringatan, dan tabel koordinat dengan pencarian.
- **UI/UX Responsif & Ringan**
  - Tampilan *liquid-glass* yang dioptimalkan agar ringan di Android, mendukung mode terang/gelap, serta adaptif untuk ponsel Android, iPhone, dan tablet (*bottom navigation bar* di ponsel dan *side navigation rail* + grid 2 kolom di tablet).

---

## Struktur Proyek

```text
lib/
├── core/utils/
│   ├── distance_calculator.dart   # Kalkulasi Haversine & bearing/heading
│   ├── formatters.dart            # Format durasi, tanggal, dan jarak
│   └── responsive.dart            # Breakpoint & layout responsif ponsel/tablet
├── models/                        # TripSession, TripPoint, HazardMarker, TripAlert, VoicePack
├── providers/                     # ThemeProvider, SettingsProvider, MarkerProvider, TripProvider, VoicePackProvider
├── screens/
│   ├── main_screen.dart           # Shell navigasi adaptif (bottom bar / side rail)
│   ├── drive_screen.dart          # Layar berkendara live & kontrol rekaman GPS
│   ├── trips_screen.dart          # Arsip perjalanan & unduh semua JSON
│   ├── trip_detail_screen.dart    # Detail perjalanan, edit, unduh JSON, akses replay
│   ├── trip_replay_screen.dart    # Pemutar replay perjalanan interaktif
│   ├── markers_screen.dart        # Peta & daftar penanda bahaya
│   ├── marker_edit_screen.dart    # Tambah/edit penanda bahaya
│   └── settings_screen.dart       # Pengaturan peringatan, volume suara, paket .dsvoice, tema
├── services/
│   ├── database_service.dart      # SQLite lokal (drivesafe.db)
│   ├── alert_engine.dart          # Deteksi overspeed, geofence bahaya, info berkala
│   ├── audio_route_service.dart   # MethodChannel ke native Android (audio, file, service)
│   ├── voice_clip_service.dart    # Antrean prioritas & resolusi token klip suara
│   ├── voice_pack_repository.dart # Impor/ekspor/validasi paket .dsvoice
│   ├── trip_export_service.dart   # Ekspor rekaman perjalanan ke JSON
│   ├── trip_replay_engine.dart    # Interpolasi telemetri & analitik replay
│   └── cached_tile_provider.dart  # Cache tile peta lokal
└── widgets/                       # AppBackground, GlassContainer, MapStyleSwitcher, dll.

android/app/src/main/kotlin/com/example/drivesafe/
├── MainActivity.kt                # Channel audio, monitoring perangkat BT, simpan Download/drivesave/
├── GaplessClipPlayer.kt           # Decoder PCM + silence trimming + crossfade + boost limiter
└── DriveSafeService.kt            # Foreground service lokasi GPS
```

---

## Paket Suara (`.dsvoice`)

Paket suara adalah arsip ZIP berekstensi `.dsvoice` yang berisi `manifest.json` di root dan folder `audio/` (format `.mp3`, `.ogg`, `.opus`, `.wav`, `.m4a`, atau `.aac`). Dokumentasi lengkap struktur manifest dan cara membuat paket suara tersedia di [`tools/voicepack/README.md`](tools/voicepack/README.md).

---

## Format Ekspor JSON (`Download/drivesave/`)

File hasil unduhan disimpan langsung ke `Download/drivesave/` dengan struktur:

- `drivesafe-trip-<id>-YYYYMMDD-HHmm.json` (satu perjalanan)
- `drivesafe-trips-YYYYMMDD-HHmm.json` (seluruh arsip perjalanan)

Setiap objek trip memuat ringkasan sesi (`distanceKm`, `durationSec`, `avgSpeedKmh`, `maxSpeedKmh`, `notes`, dll.), daftar lengkap `points` (`latitude`, `longitude`, `speedMs`, `speedKmh`, `altitudeM`, `accuracyM`, `recordedAt`), dan daftar `alerts` (`hazardMarkerId`, `triggeredAt`, `distanceM`, `snapshotLabel`, `snapshotVoiceText`).

---

## Pengembangan & Pengujian

### Prasyarat
- Flutter SDK (`^3.14.4` Dart constraint di `pubspec.yaml`)
- Android SDK dengan Java 17

### Menjalankan Aplikasi
```bash
flutter pub get
flutter run
```

### Analisis & Pengujian
```bash
flutter analyze lib test
flutter test
cd android && ./gradlew compileDebugKotlin
```
