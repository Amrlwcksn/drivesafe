# Paket Suara DriveSafe (`.dsvoice`)

Paket suara adalah arsip ZIP berisi `manifest.json` di root dan folder `audio/`.
Tidak ada kode yang dijalankan. Satu paket mewakili satu karakter/aksen suara.

## Struktur

```
manifest.json
audio/
  responses/...
  numbers/...
  words/...
```

## Manifest v1

Lihat contoh lengkap di `assets/voicepacks/default/manifest.json`.

- `schemaVersion`: harus `1`.
- `id`: huruf kecil, angka, `.`, `_`, `-` (2–64 karakter). `builtin.british-female`
  dicadangkan untuk paket bawaan.
- `name`, `accent`, `description`: informasi karakter.
- `outputLocale`: locale balasan (mis. `en-GB`).
- `responses`: memetakan kunci respons ke minimal satu varian
  `{ "audio": "audio/file.mp3" | ["segmen", "@token", ...], "text": "opsional" }`.
  Respons wajib hanya untuk info yang dihitung dari data GPS: `trip.summary`,
  `alert.overspeed`, `alert.periodic.distance`, `alert.periodic.time`, serta
  `alert.hazard.now.*` dan `alert.hazard.ahead.*` untuk tiap tipe bahaya.
  Respons opsional yang sudah disertakan di paket bawaan dan template lengkap:
  `greeting.intercom` (saat intercom/headset audio tersambung) dan `trip.start`
  (saat perjalanan dimulai).
- `numbers`: klip angka `0`–`19` dan kelipatan sepuluh `20`–`90`.
- `words`: klip kata `hundred`, `thousand`, `point`, `hour`, `hours`, `minute`,
  `minutes`.

Aplikasi tidak menerima perintah suara/mikrofon; paket suara hanya dipakai
untuk memutar informasi hasil rekaman GPS. Token dinamis yang tersedia: `@speed`, `@limit`, `@distanceKm`, `@totalKm`,
`@markerDistanceM`, `@periodicKm`, `@periodicMinutes`, `@avgSpeed`,
`@maxSpeed`, `@duration`.

Kunci respons wajib beserta token yang dipakai aplikasi ada di
`lib/models/voice_pack.dart` (`kRequiredVoiceResponseKeys`).

## Catatan penting

- Audio adalah satu-satunya sumber suara; tidak ada TTS. Teks `text` hanya
  dokumentasi/petunjuk dan tidak dibacakan.
- Jika satu klip wajib hilang atau manifest tidak valid, seluruh paket ditolak
  dan paket aktif sebelumnya tetap dipakai. Tidak ada fallback ke karakter
  lain.
- Format audio: `.mp3`, `.ogg`, `.opus`, `.wav`, `.m4a`, `.aac`; maks 8 MB per
  klip dan 50 MB per paket.
- Paket bawaan `builtin.british-female` adalah contoh suara Inggris Britania
  (bukan karakter Evie). Ganti dengan paket `.dsvoice` buatan sendiri untuk
  memakai suara Evie.

## Membuat file `.dsvoice`

Template siap edit tersedia di folder `voicepack-template/` di root proyek:
ganti file audio di `voicepack-template/audio/`, lalu kemas:

```bash
python3 tools/voicepack/build_dsvoice.py voicepack-template paket-saya.dsvoice
```

Penjelasan tiap klip ada di `voicepack-template/README.md`.

Lalu impor melalui **Pengaturan → Paket Suara → Impor Paket Suara (.dsvoice)**.

Di aplikasi, buka **Pengaturan → Buat Paket Suara (.dsvoice)** untuk melihat
panduan lengkap, contoh `manifest.json`, dan tombol **Ekspor Template** yang
menghasilkan berkas `.dsvoice` siap impor (manifest contoh + klip audio bawaan).
Ganti klip audio dan sesuaikan `id`/`name` di manifest untuk membuat paket
sendiri.
