# Template Paket Suara DriveSafe (`.dsvoice`)

Folder ini adalah struktur siap pakai. Semua klip audio di dalamnya masih berupa
contoh bawaan (bahasa Inggris). Kamu cukup mengganti file `.mp3` di folder
`audio/` dengan suaramu sendiri, lalu mengemas folder ini menjadi file
`.dsvoice`.

## Struktur

```
voicepack-template/
├── manifest.json
└── audio/
    ├── numbers/       # angka 0–20 dan 30–90
    ├── words/         # hundred, thousand, point, hour(s), minute(s)
    └── responses/     # potongan kalimat untuk info GPS
```

## Cara mengganti suara

1. Ganti file di `audio/numbers/`:
   - `0.mp3` … `20.mp3` = angka nol sampai dua puluh.
   - `30.mp3`, `40.mp3`, … `90.mp3` = tiga puluh sampai sembilan puluh.
2. Ganti file di `audio/words/`:
   - `hundred` = seratus, `thousand` = seribu, `point` = koma.
   - `hour` = jam (satu), `hours` = jam (banyak).
   - `minute` = menit (satu), `minutes` = menit (banyak).
3. Ganti file di `audio/responses/` sesuai potongan kalimatnya. Lihat tabel
   di bawah. Nama file harus tetap sama (atau jika diubah, ubah path-nya di
   `manifest.json`).
4. Opsional: ubah `id`, `name`, `accent`, `outputLocale`, `description`, dan
   teks `"text"` di `manifest.json`. `id` harus unik, huruf kecil/angka/`.`/`_`/`-`.
5. Kemas menjadi `.dsvoice`:

   ```bash
   python3 tools/voicepack/build_dsvoice.py voicepack-template paket-saya.dsvoice
   ```

6. Impor lewat **Pengaturan → Paket Suara → Impor Paket Suara (.dsvoice)**.

Format audio yang didukung: `.mp3`, `.ogg`, `.opus`, `.wav`, `.m4a`, `.aac`.
Maksimal 8 MB per klip dan 50 MB per paket. Path audio harus relatif terhadap
root folder dan tidak boleh mengandung `..`.

## Tabel klip respons

Klip gabungan dibacakan berurutan sesuai `audio` di `manifest.json`; token
seperti `@speed` diisi otomatis oleh aplikasi dengan klip angka dari folder
`numbers/` dan `words/`.

| File di `audio/responses/` | Isi yang diucapkan (contoh) | Dipakai untuk |
|---|---|---|
| `greeting_intercom.mp3` | "DriveSafe connected. Ride safely." | sapaan saat intercom/headset pertama kali tersambung |
| `trip_start.mp3` | "Trip started. Ride safely." | saat perjalanan dimulai |
| `summary_saved.mp3` | "Trip saved." | pembuka ringkasan perjalanan selesai |
| `summary_duration.mp3` | "Duration," | ringkasan durasi |
| `summary_avg.mp3` | "Average speed," | ringkasan kecepatan rata-rata |
| `summary_max.mp3` | "Maximum speed," | ringkasan kecepatan maksimal |
| `kilometers.mp3` | "kilometers" | satuan jarak (km) |
| `kmh.mp3` | "kilometers per hour" | satuan kecepatan (km/j) |
| `overspeed_speed.mp3` | "Speed" | overspeed: kecepatan saat ini |
| `overspeed_limit.mp3` | "The limit is" | overspeed: batas kecepatan |
| `periodic_distance.mp3` | "You have travelled" | info jarak berkala |
| `periodic_time.mp3` | "You have been riding for" | info waktu berkala |
| `hazard_ahead_prefix.mp3` | "In" | awalan peringatan bahaya di depan |
| `hazard_ahead_meters.mp3` | "meters," | satuan jarak bahaya |
| `hazard_ahead_polisi_tidur.mp3` | "speed bump ahead." | peringatan polisi tidur |
| `hazard_ahead_lubang.mp3` | "pothole ahead." | peringatan lubang |
| `hazard_ahead_tikungan.mp3` | "sharp bend ahead." | peringatan tikungan |
| `hazard_ahead_rawan.mp3` | "hazard area ahead." | peringatan area rawan |
| `hazard_ahead_lainnya.mp3` | "hazard ahead." | peringatan bahaya lain |
| `hazard_now_polisi_tidur.mp3` | "Caution. Speed bump right here." | bahaya tepat di lokasi |
| `hazard_now_lubang.mp3` | "Caution. Pothole right here." | bahaya tepat di lokasi |
| `hazard_now_tikungan.mp3` | "Caution. Sharp bend right here." | bahaya tepat di lokasi |
| `hazard_now_rawan.mp3` | "Caution. Hazard area right here." | bahaya tepat di lokasi |
| `hazard_now_lainnya.mp3` | "Caution. Hazard right here." | bahaya tepat di lokasi |

Urutan respons di `manifest.json`:

- `greeting.intercom`: satu klip `greeting_intercom`.
- `trip.start`: satu klip `trip_start`.
- `trip.summary`: `summary_saved` → `@distanceKm` → `kilometers` → `summary_duration` → `@duration` → `summary_avg` → `@avgSpeed` → `kmh` → `summary_max` → `@maxSpeed` → `kmh`.
- `alert.overspeed`: `overspeed_speed` → `@speed` → `kmh` → `overspeed_limit` → `@limit` → `kmh`.
- `alert.periodic.distance`: `periodic_distance` → `@periodicKm` → `kilometers`.
- `alert.periodic.time`: `periodic_time` → `@periodicMinutes` → `minutes`.
- `alert.hazard.ahead.*`: `hazard_ahead_prefix` → `@markerDistanceM` → `hazard_ahead_meters` → `hazard_ahead_<tipe>`.
- `alert.hazard.now.*`: satu klip `hazard_now_<tipe>`.

Kalau ingin kalimat bahasa Indonesia yang mengalir, ganti potongan-potongan
tersebut dengan padanan Indonesianya, misalnya `hazard_ahead_prefix` =
"Dalam", `hazard_ahead_meters` = "meter, ada", `hazard_ahead_lubang` =
"lubang di depan.", lalu ubah `accent` dan `outputLocale` di `manifest.json`
menjadi `id-ID`.

## Daftar lengkap respons

Respons wajib (paket ditolak jika tidak ada):

- `trip.summary`
- `alert.overspeed`
- `alert.periodic.distance`
- `alert.periodic.time`
- `alert.hazard.now.polisi_tidur` dan `alert.hazard.ahead.polisi_tidur`
- `alert.hazard.now.lubang` dan `alert.hazard.ahead.lubang`
- `alert.hazard.now.tikungan` dan `alert.hazard.ahead.tikungan`
- `alert.hazard.now.rawan` dan `alert.hazard.ahead.rawan`
- `alert.hazard.now.lainnya` dan `alert.hazard.ahead.lainnya`

Respons opsional yang sudah termasuk di template ini:

- `greeting.intercom` — diputar saat perangkat audio eksternal/intercom
  pertama kali tersambung.
- `trip.start` — diputar saat perjalanan mulai direkam.

Jika salah satu respons opsional dihapus, aplikasi tetap berjalan tanpa
memutar suara untuk peristiwa tersebut. Untuk menghapusnya dengan rapi, hapus
pula entri `manifest.json` dan file klipnya.
