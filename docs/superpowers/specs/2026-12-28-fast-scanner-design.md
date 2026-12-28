# Design: AplikasiFastScannerToDocument

Tanggal: 2026-12-28
Status: Disetujui pemilik 2026-12-28 (lihat "Keputusan pemilik")

## Intent & Why

Scan dengan printer scanner sangat lambat, dan scanner dedicated mahal.
Pemilik sudah punya kamera HP yang jauh lebih baik dari webcam. Dibutuhkan
alur scan yang **cepat secara keseluruhan**: dari jepretan pertama sampai
PDF jadi dalam hitungan detik, untuk pemakaian pribadi.

## Goals

- Buka app → kamera langsung aktif, deteksi tepi dokumen otomatis.
- Jepret → crop + koreksi perspektif otomatis (bisa disesuaikan manual).
- Mode pembersihan: asli / grayscale / dokumen (kontras tinggi).
- Simpan sebagai gambar atau PDF; multi-halaman (jepret beberapa lembar → satu PDF).
- Target: < 15 detik dari jepretan pertama sampai PDF tersimpan.
- Semua pemrosesan on-device (tanpa internet).

## Non-Goals (fase ini)

- Tidak ada OCR (dipertimbangkan untuk fase lanjut bila dibutuhkan).
- Tidak ada sinkronisasi cloud/VPS — VPS hanya opsi fase 2.
- Tidak ada fitur berbagi tim, akun, atau komentar.

## Anti-Goals (gagal meski teknis jalan)

- Alur yang butuh banyak langkah/tap sebelum PDF jadi.
- Proses yang harus menunggu server/internet.

## Constraints

- Perangkat target: HP Android pengguna (Xiaomi 2409FPCC4G, terverifikasi
  terhubung via USB debugging `EM9LPNPZOZSCQSLN`).
- Mesin build: macOS (Apple Silicon), Flutter + Android toolchain baru dipasang.
- Bahasa UI: Indonesia, istilah teknis Inggris.

## Approaches dipertimbangkan

1. **Web app + HP via browser lokal** — satu codebase, tapi ergonomi kamera
   browser HP bergantung permission/HTTPS, dan butuh laptop menyala.
   Tidak dipilih karena inti kebutuhan adalah kecepatan & kemudahan di HP.
2. **Kotlin native (Android saja)** — performa terbaik, tapi pengembangan
   lebih lambat dan terkunci satu platform. Tidak dipilih.
3. **Flutter (DIPILIH)** — satu codebase, plugin kamera &
   image-processing matang, cepat sampai MVP. Pengguna menyetujui Flutter.

Engine scanner di dalam Flutter:
- **ML Kit Document Scanner** (gratis, on-device) — UI kamera milik Google
  (tidak bisa tema cerah), kriteria auto-capture tidak bisa diatur. Ditolak.
- **Kamera sendiri + OpenCV (DIPILIH)** — kendali penuh atas syarat jepret
  & tampilan; lebih banyak kerja, deteksi tepi perlu dikalibrasi.

## Keputusan yang sudah diambil

- Platform: Flutter, target deploy Android (device USB).
- **Engine scanner: pipeline kamera sendiri + OpenCV (opencv_dart)**, dipilih
  pemilik 2026-12-28 menggantikan ML Kit. Alasan: hanya cara ini yang bisa
  menjamin jepret saat tajam dan seluruh UI bertema cerah; 100% offline,
  tidak bergantung Google Play Services. (Catatan: ML Kit sebenarnya gratis;
  ditolak karena UI & aturan auto-capture-nya tidak bisa dikendalikan.)
- Pemrosesan on-device: deteksi tepi, koreksi perspektif, filter, render PDF.

## Keputusan pemilik (builder check, 2026-12-28)

1. **Tanpa biaya:** tidak boleh ada komponen berbayar. (Pertanyaan akun
   Google gugur karena engine diganti ke OpenCV offline.)
2. **Kualitas:** cukup jelas, file kecil (target < 1 MB/halaman).
3. **Ukuran kertas:** dua opsi, **A4** (210×297 mm) dan **F4** (215×330 mm);
   jumlah halaman per PDF bebas.
4. **Organisasi:** tersimpan di app + tombol Share. Halaman bisa **diubah
   urutannya** (drag) dan **dirotasi** per halaman.
5. **Platform:** Android saja (iOS tidak dijaga).
6. **Auto-capture hanya saat tajam:** jepret otomatis hanya jika keempat syarat
   terpenuhi: tepi dokumen terkunci, autofocus kamera terkunci, HP diam
   (beberapa frame stabil), dan skor ketajaman (varian Laplacian di area
   dokumen) melewati ambang. Shutter manual juga menunggu tajam; foto buram
   tidak pernah disimpan. UI menampilkan ✓Tepi ✓Fokus ✓Diam + meter ketajaman.
7. **Tema:** cerah (latar terang, aksen biru #1677ff, hijau = siap/tajam,
   kuning = sedang fokus).
8. Dokumen ini disetujui sebagai baseline. Sebelum build: **prototype HTML
   UI & flow** ditinjau pemilik dulu.

## Yang diserahkan ke builder

- Struktur state (Riverpod/Provider), library PDF yang dipilih
  (`pdf`/`printing` vs `image_to_pdf`), dan detail UI.
- Strategi penyimpanan file lokal (path & naming).

## Fase 2 (terekam, tidak dikerjakan sekarang)

- Sinkronisasi opsional ke VPS milik pengguna; OCR; share sheet.
