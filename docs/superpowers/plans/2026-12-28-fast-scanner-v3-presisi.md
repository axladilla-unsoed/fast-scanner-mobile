# FastScan v3 — Mode Presisi (eksperimen) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (native) atau subagent-driven-development. Checkbox `- [ ]`.

**Goal:** Mode kamera ketiga yang memotret 2–4 potongan dekat dalam landscape lalu menjahitnya on-device jadi satu halaman ±400 DPI.
**Architecture:** `lib/scan/stitcher.dart` (murni OpenCV, tanpa Flutter: registrasi + komposisi) dipanggil lewat isolate dari kamera; state potongan di `PresisiPieces`; UI di `camera_screen.dart` memakai provider yang bisa dipalsukan di tes.
**Tech Stack:** Flutter, Riverpod, opencv_dart/dartcv4 2.3.3 (+ features2d, calib3d, flann).
**Spec:** `docs/superpowers/specs/2026-12-28-fast-scanner-design.md` bagian "Tambahan v3". Referensi algoritma: `spikes/stitching/stitch.py` di branch `spike/stitching`.

## Global Constraints
- Branch `fast-scanner`. TDD per tugas (red → green → commit). Tanpa dependensi pub baru.
- Konstanta: `kDetectEdge=1600`, `kLoweRatio=0.75`, `kRansacPx=3.0`, `kMinInliers=100`, skala 0.6–1.6, `kStitchLongEdge=7000`, `kLongEdge` 3900→6500, `kDpiChoices=[150,200,300,400,500]`, potongan 2–4, ghost 1/3 tinggi @35%.
- Copy UI persis: "Presisi", "EKSP", "Jahit (n)", "Menjahit n potongan…", "Sambungan kurang yakin", "Potongan a–b: hanya N titik cocok (butuh ≥100)", "Ulangi potongan terakhir", "Batalkan halaman", "🧪 Hasil jahitan · pastikan 4 sudut di tepi halaman".

## Review Focus
1. Tumpang tindih kurang / potongan tak berhubungan → `StitchFail` dengan pasangan & jumlah inlier, tak pernah halaman jelek tersimpan → tes T1.
2. Potongan beda terang (eksposur) → tak ada undakan nada di sambungan → tes T2.
3. Keluar kamera / ganti mode saat Presisi → orientasi tegak dipulihkan, potongan tak terjahit dihapus → tes T4.
4. Potongan dipotret terbalik urutan (bawah dulu) → tetap dijahit benar (urut menurut posisi, bukan waktu) → tes T1/T2.
5. Mode `presisi` tersimpan lalu dimuat ulang; settings lama tanpa kunci baru tidak crash → tes T3.
6. Memori: kanvas 7000 px berwarna ±100 MB/buffer — proses satu potongan per kali; diukur di HP → T2/T5.

### Task 0: Kualitas 400 / 500 DPI
**Files:** Modify `lib/storage/settings_store.dart` (`kDpiChoices`), `lib/ui/save_sheet.dart` (segmen dari `kDpiChoices`; label Hemat/Standar/Tinggi/Sangat/Maks, muat di lebar 360 dp), `lib/scan/image_processor.dart` (`kLongEdge = 6500`). Tests `test/storage/settings_store_test.dart`, `test/export/dpi_export_test.dart`, `test/ui/review_screen_test.dart`.
- [ ] Tes: settings simpan/muat dpi 500; dpi tak dikenal (mis. 600) → 200.
- [ ] Tes: `targetLongEdge(PaperSize.f4, 500)` = 6496, `(a4, 400)` = 4677; ekspor 500 DPI halaman 3000 px tidak diperbesar.
- [ ] Tes: lembar Simpan menampilkan "Sangat" & "Maks"; tap "Maks" → "4134 × 5846 px" (A4) dan peringatan detail asli untuk halaman ±257 DPI; tanpa overflow di lebar 360.
- [ ] Hijau → commit `feat(v3): Kualitas 400/500 DPI, simpan sesi sampai 6500 px`.

### Task 1: Registrasi potongan (stitcher)
**Files:** Modify `pubspec.yaml` (include_modules + features2d, calib3d, flann); Create `lib/scan/stitcher.dart`; Test `test/scan/stitcher_test.dart`; Fixture `test/fixtures/presisi/p0..p2.jpg` (dari spike, diperkecil sisi 1600 px, ±150 KB/berkas).
**Interfaces — Produces:**
- `sealed class StitchResult`; `class StitchOk(String path, List<int> inliers)`; `class StitchFail(int pairA, int pairB, int inliers, String reason)` (pairA/pairB = nomor potongan 1-based).
- `List<cv.Mat>? registerPieces(List<cv.Mat> gray, {void Function(StitchFail) onFail})` → homografi tiap potongan ke potongan tengah (null bila gagal) — internal, diuji langsung.
- [ ] Tes: sintetis — tekstur acak 2400×3400, 3 crop tumpang tindih 35% dengan perspektif kecil (warpPerspective ±2%) → registrasi sukses, sudut terproyeksi dalam 3 px dari kebenaran.
- [ ] Tes: crop ke-3 diganti gambar lain → `StitchFail(2,3, inliers<100, ...)`.
- [ ] Tes: tumpang tindih 5% → gagal (bukan halaman jelek).
- [ ] Tes: fixture spike p0..p2 → sukses, inlier tiap pasangan ≥ 100.
- [ ] Implementasi mengikuti `stitch.py` (`features`, `match`, `homography`); cek cembung via `cv.isContourConvex` pada sudut terproyeksi.
- [ ] `flutter test test/scan/stitcher_test.dart` hijau → commit `feat(v3): registrasi potongan Presisi (SIFT+MAGSAC)`.

### Task 2: Komposisi — sambungan + penyamaan nada
**Files:** Modify `lib/scan/stitcher.dart`; Test sama.
**Interfaces — Produces:** `Future<StitchResult> stitchPieces(List<String> paths, {required String outPath})` (berwarna, JPEG q90, kanvas ≤ `kStitchLongEdge`); `Future<StitchResult> stitchInIsolate(List<String>, String)`.
- [ ] Tes: 3 crop sintetis, crop ke-2 dikali 0.8 terang → selisih rerata baris tepat di atas/bawah sambungan < 4 level.
- [ ] Tes: hasil vs gambar asli (di-warp balik) — beda absolut median < 6 level; tak ada piksel hasil dari dua potongan (komposisi tanpa campur: setiap piksel sama persis dengan salah satu potongan setelah koreksi nada).
- [ ] Tes: urutan terbalik [p2,p1,p0] → ukuran hasil sama ±1% dengan urutan normal.
- [ ] Tes: 4 potongan 4000 px → kanvas sisi panjang ≤ 7000.
- [ ] Implementasi: `best_seam` (DP) + koreksi nada persis spike; proses satu potongan per kali (hemat memori).
- [ ] Hijau → commit `feat(v3): komposisi jahitan tanpa campur + penyamaan nada`.

### Task 3: Mode & state potongan
**Files:** Modify `lib/scan/capture_gate.dart` (`CaptureMode.presisi` = aturan Manual), `lib/storage/settings_store.dart` (`presisiInfoSeen: bool`, default false); Create `lib/domain/presisi_pieces.dart`; Tests `test/scan/capture_gate_test.dart`, `test/storage/settings_store_test.dart` (atau yang ada), `test/domain/presisi_pieces_test.dart`.
**Interfaces — Produces:** `class PresisiPieces { List<String> get paths; void add(String); String? removeLast(); void discardAll(); bool get canStitch /*≥2*/; bool get isFull /*==4*/; }` (`discardAll`/`removeLast` menghapus berkas).
- [ ] Tes gate: presisi tanpa quad + requestManual → fire; tanpa request → tidak pernah fire.
- [ ] Tes settings: simpan/muat `mode: presisi`, `presisiInfoSeen: true`; JSON lama `{mode:auto,dpi:200}` → presisiInfoSeen false.
- [ ] Tes pieces: canStitch/isFull/removeLast/discardAll (berkas terhapus).
- [ ] Hijau → commit `feat(v3): CaptureMode.presisi, PresisiPieces, settings presisiInfoSeen`.

### Task 4: Kamera Presisi (landscape, potongan, jahit, gagal)
**Files:** Modify `lib/ui/camera_screen.dart`, `lib/scan/camera_pipeline.dart` (provider `stitcherProvider` = `stitchInIsolate`, `orientationLockProvider` = fungsi kunci/lepas landscape via `SystemChrome.setPreferredOrientations`), `lib/ui/crop_screen.dart` (catatan 🧪 bila `page.stitched`); `lib/domain/scan_page.dart` (`bool stitched=false`). Test `test/ui/camera_screen_test.dart`.
- [ ] Tes: pilih Presisi pertama kali → lembar info; "Mengerti" → settings.presisiInfoSeen=true; kunci landscape dipanggil.
- [ ] Tes: 2 jepret → "Jahit (2)" aktif; 1 jepret → nonaktif; jepret ke-4 → stitcher dipanggil otomatis.
- [ ] Tes: stitcher palsu Ok → halaman `stitched:true` ditambah, CropScreen fresh dibuka dengan teks 🧪; orientasi tegak saat Crop, landscape lagi setelah kembali.
- [ ] Tes: stitcher palsu Fail(2,3,38) → teks "Potongan 2–3: hanya 38 titik cocok (butuh ≥100)"; "Ulangi potongan terakhir" → tersisa 2 potongan; "Batalkan halaman" → 0 potongan, tak ada halaman baru.
- [ ] Tes: ganti ke Otomatis / tekan Selesai dengan 1 potongan → potongan dibuang, kunci dilepas (tegak).
- [ ] UI: segmen 3 tombol + lencana EKSP; tata letak landscape (kontrol di kanan); ghost = `Image.file(potongan terakhir)` dipotong 1/3 bawah, opasitas 0.35, di 1/3 atas pratinjau; overlay "Menjahit n potongan…".
- [ ] Hijau + seluruh `flutter test` hijau → commit `feat(v3): kamera Mode Presisi (eksperimen)`.

### Task 5: Build, pasang, uji di HP
- [ ] `flutter build apk --release --target-platform android-arm64`; catat ukuran (harapan ±33,5 MB).
- [ ] Pasang via adb; uji bersama pemilik: 2 halaman folio × 3 potongan. Catat waktu jahit per halaman (logcat `FASTSCAN_STITCH ms=`), DPI asli hasil, dan sambungan yang terlihat.
- [ ] Catat hasil di `.superpowers/sdd/2026-12-28-fast-scanner/progress.md`; commit.
