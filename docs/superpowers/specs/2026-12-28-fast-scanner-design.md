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

## Tambahan v2 (2026-12-28, setelah uji di HP)

Disetujui pemilik lewat prototype (`prototype/index.html`, commit 30d0e79, 45fc77d).

1. **Mode kamera Otomatis | Manual** (menggantikan toggle Auto-capture; mode terakhir diingat).
   - Otomatis: seperti sebelumnya (✓Tepi ✓Fokus ✓Diam → jepret sendiri).
   - Manual (folio / halaman bersambung, foto dekat): tepi tidak disyaratkan, tidak jepret sendiri;
     shutter tetap menunggu ✓Fokus ✓Diam; setelah jepret langsung layar "Atur tepi halaman N"
     (sudut awal = hasil deteksi, atau kotak 6%/5% di dalam pinggir foto) → "Simpan · lanjut" → kamera.
2. **Kualitas** di lembar Simpan: Hemat 150 / Standar 200 (default) / Tinggi 300 DPI, diingat.
   Ukuran piksel = ukuran kertas (A4/F4; JPG setara A4) × DPI. Tidak pernah memperbesar:
   jika detail asli halaman < DPI pilihan, halaman disimpan apa adanya + peringatan
   "Detail asli ±N DPI pada X dari Y halaman".
   Gambar halaman di sesi disimpan sampai sisi panjang 3900 px (F4 @ 300 DPI).
3. **Aturan tajam baru** (dari 92 frame kalibrasi: diam+tepi median 1663, p10 1413; bergerak p10 634):
   tajam = skor ≥ 600 DAN ≥ 85% skor tertinggi 3 detik terakhir (adaptif terhadap banyak/sedikit tulisan).
4. **Jepret beruntun**: tiap jepretan mengambil 3 foto berurutan, yang paling tajam disimpan.
5. Ditunda: mode panorama/stitching → spike terpisah bila hasil v2 masih kurang jelas.

## Tambahan v3: Mode Presisi (eksperimen) — 2026-12-28

Dasar: spike `spike/stitching` (commit 986fd16, `spikes/stitching/HASIL.md`): 3 potongan → ±406 DPI
(scan biasa ±257), sambungan tanpa goresan ganda. Prototype disetujui pemilik: 082688b, 47d2142, cd7c517.

1. **Mode ketiga** di segmen kamera: `Otomatis | Manual | Presisi [EKSP]`; diingat seperti mode lain.
   Label EKSP tetap sampai pemilik menyatakan stabil.
2. **Layar kamera landscape** selama Presisi aktif (orientasi dikunci); layar lain (Atur tepi, Halaman,
   Simpan) tetap tegak. Keluar dari kamera / ganti mode → orientasi tegak dipulihkan.
3. Pertama kali memilih Presisi: lembar penjelasan (beberapa potongan dari dekat, minimal 2, tumpang tindih ±⅓, ±3× lebih
   lambat, bisa gagal → diminta ulang). Tombol "Mengerti"; tidak muncul lagi (diingat).
4. **Potongan**: shutter seperti mode Manual (tepi tidak disyaratkan, tidak jepret sendiri, menunggu
   ✓Fokus ✓Diam, jepret beruntun 3 → tertajam). Bilah "Potongan ▣▢▢". Setelah potongan pertama, sepertiga
   bawah potongan sebelumnya tampil samar (±35%) di sepertiga atas pratinjau sebagai panduan tumpang tindih.
   Tombol kanan menjadi **Jahit (n)**, aktif bila n ≥ 2. **Jumlah potongan bebas** (keputusan pemilik):
   tidak ada batas atas dan tidak ada jahit otomatis — dijahit hanya saat pengguna menekan Jahit.
   Foto berwarna dibaca satu per satu saat penggabungan agar memori tidak tumbuh dengan jumlah potongan;
   kanvas tetap maks. 7000 px (potongan sangat banyak → diperkecil, bukan crash).
5. **Jahit** (on-device, isolate, foto mentah berwarna — difilter sekali setelah jadi):
   SIFT pada salinan sisi 1600 px → rasio Lowe 0.75 → homografi USAC_MAGSAC (3 px) antar potongan berurutan,
   dirantai ke potongan tengah. Komposisi tanpa campur: urut atas→bawah, sambungan = jalur biaya minimum
   (hindari tinta + selisih) di daerah tumpang tindih; nada potongan disamakan (linear persentil 5/50/95).
   Kanvas dibatasi sisi panjang 7000 px.
6. **Tolak, jangan diam-diam simpan**: sambungan gagal bila inlier < 60, atau skala di luar 0.6–1.6, atau
   sudut potongan hasil transformasi tidak cembung. Layar: "Sambungan kurang yakin — Potongan a–b: hanya N
   titik cocok (butuh ≥60; semula 100, diturunkan dari data struk 29 Des)" + [Ulangi potongan terakhir] [Batalkan halaman].
7. Berhasil → halaman ditambahkan (rawPath = hasil jahitan) → layar "Atur tepi halaman N" (catatan
   "🧪 Hasil jahitan") → kembali ke kamera landscape untuk halaman berikutnya.
8. Potongan yang belum dijahit dibuang (file dihapus) bila mode diganti atau Selesai/Batal ditekan; toast
   memberi tahu.
9. **Kualitas diperluas** (keputusan pemilik): Hemat 150 / Standar 200 / Tinggi 300 / **Sangat 400 / Maks 500**
   DPI. Aturan "tidak pernah memperbesar" + peringatan "Detail asli ±N DPI" tetap berlaku (scan biasa ±257 →
   400/500 tidak menambah detail; Presisi 3 potongan ±400, 4 potongan mendekati 500).
   Gambar halaman sesi disimpan sampai sisi panjang **6500 px** (F4 @ 500 DPI); kanvas jahitan maks. 7000 px.
10. Biaya: APK +2,6 MB (modul features2d, calib3d, flann; diukur). Target waktu jahit di HP ≤ 10 dtk / 3 potong.
