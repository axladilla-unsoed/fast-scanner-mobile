# FastScan

Aplikasi Android untuk memindai dokumen dengan kamera HP secara cepat, dari jepretan pertama sampai PDF/JPG jadi.
Semua pemrosesan berjalan **di HP (offline)** dengan OpenCV, tanpa layanan cloud, tanpa akun, tanpa biaya.

## Fitur

- **Tiga mode kamera**
  - **Otomatis** — menjepret sendiri hanya bila tepi dokumen terkunci, fokus tajam, dan HP diam.
  - **Manual** — untuk folio/halaman bersambung: potret dekat, lalu atur 4 sudut halaman.
  - **Presisi** *(eksperimen)* — kamera mendatar; satu halaman dipotret beberapa potongan dari dekat lalu
    dijahit otomatis menjadi satu halaman (±400 DPI dengan 3 potongan, scan biasa ±257 DPI).
- Pelurusan perspektif, filter dokumen/abu-abu/asli, rotasi, dan ubah urutan halaman.
- Simpan sebagai **PDF (A4/F4)** atau **JPG**, kualitas 150–500 DPI (tidak pernah memperbesar gambar).
- Daftar dokumen: buka, bagikan, ganti nama, hapus (satu atau beberapa sekaligus).

## Unduh

Ambil APK di halaman [Releases](../../releases). Pilih sesuai HP:

| Berkas | Untuk |
|---|---|
| `fastscan-<versi>-arm64-v8a.apk` | Hampir semua HP Android 2017 ke atas (**pilih ini bila ragu**) |
| `fastscan-<versi>-armeabi-v7a.apk` | HP Android lama / 32-bit |
| `fastscan-<versi>-x86_64.apk` | Emulator dan perangkat Intel/AMD |
| `fastscan-<versi>-universal.apk` | Semua jenis (berkas lebih besar) |

Minimal Android 7.0 (API 24). Saat memasang, izinkan "instal dari sumber tidak dikenal".

## Build dari kode

Prasyarat: Flutter (stable), JDK 17, Android SDK + NDK, CMake.

```bash
flutter pub get
flutter test
flutter build apk --release --split-per-abi --obfuscate --split-debug-info=build/symbols
```

## Struktur

```
lib/domain    model sesi & halaman
lib/scan      analisis frame, gerbang jepret, pemrosesan gambar, penjahit (Mode Presisi)
lib/export    PDF/JPG sesuai DPI
lib/storage   penyimpanan dokumen, pengaturan, pembersihan file sementara
lib/ui        layar aplikasi
prototype/    prototype HTML UI & logo
docs/         desain & rencana implementasi
```
