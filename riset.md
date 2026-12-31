# Riset & Pegangan AI — DriveSafe (ARSIP LAMA)

> **CATATAN:** Dokumen ini adalah riset versi lama (sebelum pivot). Fokus proyek sudah berubah menjadi **asisten pengendara offline**, dan seluruh fitur maintenance/kesehatan kendaraan telah dihapus. Sumber kebenaran terbaru ada di **`AGENTS.md`**.

Dokumen ini adalah ringkasan teknis proyek yang dijadikan pegangan (konteks dasar) bagi AI saat bekerja pada codebase ini. Perbarui jika ada perubahan arsitektur penting.

## 1. Identitas Proyek

- **Nama**: DriveSafe — aplikasi monitoring & perawatan kendaraan pribadi (motor/mobil).
- **Fokus**: offline-first, penyimpanan lokal, pengingat perawatan berbasis jarak (km), waktu (bulan), dan harian.
- **Stack**: Flutter / Dart (SDK ^3.9.0), `provider` (state), `sqflite` (SQLite lokal), `shared_preferences` (user & preferensi), `flutter_local_notifications`, `image_picker`, `intl`.
- **Target utama**: Android (platform lain masih template bawaan).
- **Dokumen desain sumber**: `desainsistem.txt`, `Analisis_Desain_Sistem_Maintenance_Kendaraan.docx`, `Analisis.zip`.
- **Bahasa UI**: Indonesia.

## 2. Struktur `lib/`

```
lib/
├── main.dart                 # MultiProvider (VehicleProvider, ThemeProvider) + MaterialApp
├── models/
│   ├── vehicle.dart          # Vehicle + enum VehicleType { motor, mobil }
│   ├── maintenance_item.dart # MaintenanceItem (intervalDistance/Month/Day, iconCode, oilBrand/Volume)
│   ├── maintenance_log.dart  # MaintenanceLog
│   └── distance_log.dart     # DistanceLog (tabel distance_logs)
├── providers/
│   ├── vehicle_provider.dart # State inti (~753 baris)
│   └── theme_provider.dart   # Light/dark mode via SharedPreferences key 'isDarkMode'
├── services/
│   ├── database_service.dart     # Singleton SQLite
│   └── notification_service.dart # Notifikasi lokal Android
├── screens/
│   ├── main_screen.dart          # Gate: loading -> onboarding username -> tab utama
│   ├── dashboard_screen.dart     # Beranda (~904 baris)
│   ├── maintenance_screen.dart   # Daftar item maintenance
│   ├── add_maintenance_screen.dart
│   ├── edit_maintenance_screen.dart
│   ├── vehicle_detail_screen.dart # Detail kendaraan + update odometer (~811 baris)
│   ├── history_screen.dart       # Riwayat maintenance & jarak
│   ├── profile_screen.dart       # Profil, tema, reset data
│   └── edit_profile_screen.dart
├── theme/app_theme.dart          # Tema iOS-style + dark mode (warna iOS)
└── widgets/glass_container.dart  # Glassmorphism
```

## 3. Alur Aplikasi

1. **Startup**: `VehicleProvider.loadUsername()` membaca `username`, `profilePhotoPath`, `isReminderEnabled` dari SharedPreferences, lalu `fetchVehicles()` dari SQLite dan menandai `_isInitialized = true`.
2. **Onboarding**: bila `provider.username.isEmpty`, `MainScreen` menampilkan form input username.
3. **Navigasi**: bottom `NavigationBar` 4 tab — Home, Maintenance, History, Profile. Background memakai `Scaffold.applyGlassBackground`.
4. **Tambah kendaraan** (`addVehicle`): insert ke `vehicles`, lalu otomatis membuat 6 item maintenance default:
   - Oli Mesin — 2.000 km / 2 bulan
   - Tekanan Ban — harian (`intervalDay: 1`, `intervalDistance: 0`, `intervalMonth: 0`)
   - Kampas Rem — 8.000 km / 8 bulan
   - Filter Udara — 10.000 km / 12 bulan
   - Rantai / CVT (motor) atau Fan Belt (mobil) — 15.000 km / 18 bulan
   - Aki — 15.000 km / 18 bulan
5. **Update odometer** (`updateOdometer`): update `vehicles.currentOdometer`; jika bertambah, insert `distance_logs` (prev, new, added) dan update cache lokal; lalu `checkMaintenanceStatus()`.
6. **Selesaikan maintenance** (`completeMaintenance`): update `lastServiceDate`/`lastServiceOdometer` item, insert `maintenance_logs` (catatan, merek & volume oli).
7. **Notifikasi**:
   - ID `999`: pengingat harian update odometer (`periodicallyShow`, RepeatInterval.daily), aktif jika `isReminderEnabled` (default true).
   - Notifikasi `wajibGanti`: ID = `item.id`, hanya dicek untuk kendaraan pertama (`_vehicles.first`).
   - `NotificationService.init()` dipanggil di `MainScreen.initState` (non-blocking), Android-only.

## 4. Database SQLite (`drivesafe.db`, versi 7)

| Tabel | Kolom penting |
|---|---|
| `vehicles` | id, name, type (int, index enum), year, currentOdometer |
| `maintenance_items` | id, vehicleId, name, lastServiceDate (ISO8601), lastServiceOdometer, intervalDistance, intervalMonth, intervalDay, iconCode, oilBrand, oilVolume |
| `maintenance_logs` | id, maintenanceItemId, date, odometer, notes, oilBrand, oilVolume |
| `distance_logs` | id, vehicleId, date, previousOdometer, newOdometer, addedDistance |

- `onUpgrade` (oldVersion < 7) menambah kolom `intervalDay` dengan try/catch (mengabaikan error bila kolom sudah ada).
- Foreign key ada di DDL (`ON DELETE CASCADE`), tetapi **`PRAGMA foreign_keys = ON` tidak diaktifkan** — cascade belum tentu berjalan.
- Cache di provider: `_vehicles`, `_maintenanceItems[vehicleId]`, `_distanceLogs[vehicleId]`, `_logs` (seluruh log), `_selectedVehicleId`. Selected vehicle default ke kendaraan pertama.

## 5. Logika Status & Health

- `getItemHealth(item, currentOdometer)`:
  1. Jika `intervalDay > 0` (prioritas): `1 - daysPassed / intervalDay`, clamp 0..1.
  2. Jarak: `1 - (currentOdo - lastServiceOdo) / intervalDistance`.
  3. Bulan: `1 - daysPassed / (intervalMonth * 30)`.
  4. Ambil nilai minimum antara progres jarak dan waktu.
- `getStatus`: `health <= 0.1` → `wajibGanti`; `<= 0.3` → `mendekati`; lainnya `aman`.
- `getItemHealthColor`: > 0.5 hijau, > 0.2 oranye, selain itu merah.
- `calculateHealthScore`: rata-rata (aman=100, mendekati=50, wajib=0).
- `getMaintenanceStatusText`: teks Indonesia — "WAJIB GANTI", "CEK SEKARANG", "Besok", "X hari lagi", "X minggu lagi", "X bulan lagi", "X km lagi".
- **Migrasi di `fetchVehicles`**:
  - `_cleanUpObsoleteItems()`: hapus item bernama "Ban Depan" / "Ban Belakang".
  - `_migrateTirePressureItems()`: item dengan nama mengandung "ban" dan `intervalDay == 0` diubah ke interval harian (`intervalDay: 1`, jarak & bulan 0).

## 6. Batasan / Bug yang Diketahui (Pegangan Penting)

Saat menyentuh kode terkait, pertimbangkan perbaikan berikut:

1. **`addMaintenanceItem()`**: objek yang disimpan ke DB memakai `item` asli (lengkap), tetapi objek yang masuk ke state memori (`newItem`) tidak menyalin `intervalDay` dan `iconCode`. Akibatnya "Tekanan Ban" kendaraan baru tampil dengan `intervalDay = 0` di memori sampai aplikasi di-reload/migrasi. → salin `intervalDay` dan `iconCode` ke `newItem`.
2. **`completeMaintenance()`**: `updatedItem` tidak menyalin `intervalDay`, `iconCode`, `oilBrand`, `oilVolume`. Update DB menimpa `intervalDay` menjadi 0 dan `iconCode` ke default — merusak interval harian & ikon. → salin semua field tersebut.
3. **Cascade tidak aktif**: `deleteVehicle` / `deleteMaintenanceItem` tidak menghapus `maintenance_logs` / `distance_logs` terkait (FK cascade tidak aktif). → aktifkan pragma atau hapus manual.
4. **Notifikasi terbatas**: hanya untuk kendaraan pertama; Android-only (inisialisasi iOS belum ada); `scheduleDailyReminder` dipanggil tanpa `await` (fire-and-forget).
5. **Test minim**: hanya `test/widget_test.dart` bawaan; belum ada test untuk `VehicleProvider`/`DatabaseService`.
6. **Dokumentasi**: `README.md` masih template Flutter; `pubspec.yaml` description masih default.
7. **Fitur tambahan desain belum ada**: catatan bengkel & foto struk, mode jual/export histori, checklist sebelum perjalanan.

## 7. Konvensi & Gaya

- Gunakan `Provider` (`ChangeNotifier`) untuk state baru; hindari state global liar.
- Akses DB hanya lewat `DatabaseService` (singleton) — jangan buka `openDatabase` di tempat lain.
- Format tanggal DB: `toIso8601String()`; parsing dengan `DateTime.parse`.
- Nama field DB & model: camelCase (kecuali tabel snake_case: `distance_logs`, `maintenance_items`, `maintenance_logs`, `vehicles`).
- Warna: pakai konstanta `AppTheme` (iOS blue/green/orange/red/grey), dukung light & dark mode lewat `ThemeProvider`.
- Teks UI dan status memakai Bahasa Indonesia.
- Preferensi persisten via `SharedPreferences` key: `username`, `profilePhotoPath`, `isReminderEnabled`, `isDarkMode`.
- Jangan hardcode path database; gunakan `getDatabasesPath()` + `path.join`.
- Setelah perubahan skema DB, naikkan `version` di `openDatabase` dan tambahkan migrasi di `_onUpgrade`.

## 8. Lokasi File Kunci

- Entry point: `lib/main.dart`
- State inti: `lib/providers/vehicle_provider.dart`
- Skema & query DB: `lib/services/database_service.dart`
- Notifikasi: `lib/services/notification_service.dart`
- Tema: `lib/theme/app_theme.dart`
- Desain sistem: `desainsistem.txt`
