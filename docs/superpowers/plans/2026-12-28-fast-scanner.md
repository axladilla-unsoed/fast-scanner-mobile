# FastScan Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Aplikasi Android Flutter yang memotret dokumen dengan kamera HP, hanya menjepret saat tajam, lalu menyimpannya sebagai PDF (A4/F4) atau JPG dalam < 15 detik.

**Architecture:** Kamera (`camera`) mengalirkan frame resolusi rendah ke analyzer OpenCV di isolate (deteksi tepi + skor ketajaman). Accelerometer (`sensors_plus`) memberi skor gerak. `CaptureGate` (Dart murni, tanpa Flutter) menggabungkan keduanya per frame dan memutuskan kapan menjepret. Foto resolusi penuh lalu di-warp perspektif, difilter, disimpan ke file sementara. Sesi halaman (Riverpod) mendukung urut ulang/rotasi/hapus, lalu `PdfExporter` merender ke kertas A4/F4.

**Tech Stack:** Flutter 3.50.1 / Dart 3.14, `camera` 0.12.x, `opencv_dart` 2.3.x, `sensors_plus` 7.x, `flutter_riverpod` 3.x, `pdf` 3.14.x, `image` 4.x, `path_provider` 2.1.x, `share_plus` 13.x, `open_filex` 5.x.

**Spec:** `docs/superpowers/specs/2026-12-28-fast-scanner-design.md`
**UI acuan:** `prototype/index.html` (alur, teks, warna, tata letak layar diambil dari sini).

## Global Constraints

- Android saja. `minSdk 24`, package id `id.dwicompany.fastscan`, nama app `FastScan`.
- Tanpa internet: manifest TIDAK boleh berisi permission `INTERNET` di build release. Tanpa komponen berbayar, tanpa Google Play Services.
- UI Bahasa Indonesia, istilah teknis Inggris (Scan, Crop, Grayscale, Auto-capture, PDF). Teks label diambil persis dari prototype.
- Tema cerah: latar `#F5F8FC`, surface `#FFFFFF`, surface2 `#EAF0F7`, garis `#D7E0EC`, teks `#132033`, muted `#5D6B80`, aksen `#1677FF`, ok/tajam `#12B76A`, fokus/peringatan `#F59E0B`, bahaya `#EF4444`.
- Ukuran kertas: A4 = 210×297 mm = 595.28×841.89 pt; F4 = 215×330 mm = 609.45×935.43 pt. Halaman per PDF tidak dibatasi.
- Ukuran file: rata-rata < 1 MB per halaman (JPEG di dalam PDF: sisi panjang 1754 px, kualitas 72).
- Nama file: `scan_YYYYMMDD_HHMMSS.pdf`; JPG: `scan_YYYYMMDD_HHMMSS_hal{n}.jpg` (n mulai 1).
- Filter default: Dokumen. Auto-capture default: ON.
- **Aturan jepret:** foto hanya diambil jika Tepi ✓, Fokus ✓, Diam ✓ dan ketajaman ≥ ambang. Shutter manual juga menunggu syarat ini. Foto buram tidak pernah disimpan.
- **"Fokus" = proksi:** plugin `camera` tidak mengekspos status autofocus. Fokus ✓ didefinisikan sebagai: skor ketajaman ≥ ambang selama ≥ 3 frame berturut dan tidak naik > 10% dari frame sebelumnya (fokus sudah konvergen). Sebelum analisis dimulai, panggil `setFocusMode(FocusMode.auto)` dan `setFocusPoint` ke tengah dokumen.
- Target waktu: jepretan pertama → file tersimpan < 15 dtk untuk 3 halaman.

## Review Focus

1. **Halaman sama terjepret dua kali.** Setelah auto-capture, HP masih diam di atas kertas yang sama. Orang mengharapkan satu halaman = satu foto. → Gate wajib "re-arm": setelah jepret, harus ada gerakan (motion > ambang) ATAU quad bergeser > 15% diagonal sebelum boleh jepret lagi. Test di Task 4: `does not fire twice on same still page`.
2. **Cahaya kurang, tidak pernah tajam.** Orang mengharapkan petunjuk, bukan layar yang diam. → Setelah 4 dtk tepi terkunci tanpa tajam, status `lowLight` → hint "Kurang cahaya — nyalakan lampu ⚡" + tombol senter. Tetap tidak menyimpan foto buram. Test di Task 4: `reports lowLight after 4s locked without sharpness`.
3. **Kertas putih di meja terang (tepi tak terdeteksi).** → Detector mengembalikan null; tidak ada jepret, hint "Mencari tepi dokumen…" tetap; setelah 5 dtk hint "Taruh dokumen di alas yang lebih gelap". Test di Task 5 (gambar kontras rendah → null) dan Task 4 (`hint noEdge after 5s`).
4. **Orientasi foto (EXIF) & rotasi.** Foto dari `takePicture` bisa punya EXIF rotate; hasil PDF harus tegak seperti yang dilihat. → Normalisasi EXIF sebelum warp (Task 5 test `bakes exif orientation`), rotasi pengguna diterapkan saat ekspor (Task 6 test `applies 90deg rotation`).
5. **Banyak halaman (mis. 40) kehabisan memori.** → Halaman disimpan sebagai file JPG di direktori temp, sesi hanya menyimpan path; exporter memproses satu halaman satu per satu. Test di Task 6: `exports 40 pages without holding decoded images` (PDF berisi 40 halaman).

---

## File Structure

```
lib/
  main.dart                      # ProviderScope + FastScanApp
  app.dart                       # MaterialApp, routes, theme
  theme/app_theme.dart           # ThemeData cerah + AppColors
  domain/scan_page.dart          # ScanPage (immutable)
  domain/scan_session.dart       # ScanSession notifier: add/remove/reorder/rotate/setQuad/filter
  domain/quad.dart               # Quad (4 titik, urut TL,TR,BR,BL)
  domain/paper_size.dart         # PaperSize enum A4/F4 (pt)
  domain/file_namer.dart         # nama file
  scan/capture_gate.dart         # state machine jepret (Dart murni)
  scan/frame_analyzer.dart       # OpenCV: sharpness + findDocumentQuad (dipanggil di isolate)
  scan/image_processor.dart      # EXIF normalize, warp perspektif, filter, simpan JPG
  export/pdf_exporter.dart       # halaman → PDF A4/F4
  export/jpg_exporter.dart       # halaman → file JPG
  storage/document_store.dart    # daftar dokumen tersimpan
  ui/home_screen.dart
  ui/camera_screen.dart
  ui/crop_screen.dart
  ui/review_screen.dart
  ui/save_sheet.dart
  ui/done_screen.dart
test/                            # cermin struktur lib/
test/fixtures/                   # gambar uji yang dibangkitkan oleh test_helpers.dart
```

---

### Task 0: Toolchain Android + scaffold + app kosong jalan di HP

**Files:**
- Create: project Flutter di root repo (`flutter create`), `android/app/build.gradle.kts` (ubah), `pubspec.yaml`

- [ ] **Step 1: Pasang JDK 17 & Android SDK (tanpa Android Studio)**

Run: `brew install openjdk@17 && brew install --cask android-commandlinetools`
Set di `~/.zshrc`: `JAVA_HOME=$(/usr/libexec/java_home -v17)`, `ANDROID_HOME=/opt/homebrew/share/android-commandlinetools`.
Run: `sdkmanager "platform-tools" "platforms;android-36" "build-tools;36.0.0" && yes | sdkmanager --licenses && flutter config --android-sdk $ANDROID_HOME`
Expected: `flutter doctor` → `[✓] Android toolchain`.

- [ ] **Step 2: Scaffold**

Run: `flutter create --org id.dwicompany --project-name fastscan --platforms android .`
Set `minSdk = 24`, `applicationId = "id.dwicompany.fastscan"`, label `FastScan`. Tambah dependensi dari Tech Stack (`flutter pub add ...`).
Tambah permission `CAMERA` di `AndroidManifest.xml`; pastikan `INTERNET` hanya ada di `src/debug` & `src/profile` (bawaan untuk hot reload), tidak di `src/main`.

- [ ] **Step 3: Spike opencv_dart di device**

Di `main.dart` sementara: buat `cv.Mat.zeros(10,10,cv.MatType.CV_8UC1)` dan tampilkan `cv.openCvVersion()` di layar.
Run: `flutter run -d EM9LPNPZOZSCQSLN`
Expected: app terbuka di HP, menampilkan versi OpenCV. Jika build gagal (native lib arm64) → BERHENTI, laporkan ke pemilik; engine adalah keputusan spec.

- [ ] **Step 4: Commit**

`git add -A && git commit -m "chore: scaffold flutter android + opencv_dart jalan di device"`

---

### Task 1: Tema cerah + shell app + Home kosong

**Files:**
- Create: `lib/theme/app_theme.dart`, `lib/app.dart`, `lib/main.dart`, `lib/ui/home_screen.dart`
- Test: `test/ui/home_screen_test.dart`

**Interfaces:**
- Produces: `class AppColors { static const bg, surface, surface2, line, text, muted, accent, ok, warn, danger }`, `ThemeData buildAppTheme()`, route names `'/'`, `'/camera'`, `'/review'`, `'/crop'`, `'/done'`.

- [ ] **Step 1: Test gagal**

```dart
testWidgets('home empty shows hint and Scan button', (t) async {
  await t.pumpWidget(ProviderScope(overrides: [documentListProvider.overrideWith((_) => [])], child: const FastScanApp()));
  expect(find.text('Belum ada dokumen.'), findsOneWidget);
  expect(find.widgetWithText(FloatingActionButton, 'Scan'), findsOneWidget);
});
testWidgets('theme is bright', (t) async {
  expect(buildAppTheme().brightness, Brightness.light);
  expect(buildAppTheme().colorScheme.primary, const Color(0xFF1677FF));
});
```

- [ ] **Step 2:** `flutter test test/ui/home_screen_test.dart` → FAIL (simbol belum ada).
- [ ] **Step 3:** Implementasi. `documentListProvider` sementara mengembalikan list kosong (diisi Task 8). Tata letak = layar Home di prototype.
- [ ] **Step 4:** `flutter test` → PASS.
- [ ] **Step 5:** Commit `feat: tema cerah dan layar home`.

---

### Task 2: Domain — Quad, ScanPage, ScanSession

**Files:**
- Create: `lib/domain/quad.dart`, `lib/domain/scan_page.dart`, `lib/domain/scan_session.dart`
- Test: `test/domain/scan_session_test.dart`, `test/domain/quad_test.dart`

**Interfaces:**
- Produces:
  - `class Quad { final List<Offset> pts; Quad.ordered(List<Offset> any) /* urut TL,TR,BR,BL */; double diagonal; double shiftRatio(Quad other) /* rata-rata jarak titik ÷ diagonal */ }`
  - `enum PageFilter { original, grayscale, document }`
  - `class ScanPage { final String id; final String rawPath; final String processedPath; final Quad quad; final int rotation /* 0,90,180,270 */; ScanPage copyWith(...) }`
  - `class ScanSession { final List<ScanPage> pages; final PageFilter filter; }`
  - `final scanSessionProvider = NotifierProvider<ScanSessionNotifier, ScanSession>` dengan `add(ScanPage)`, `remove(String id)`, `reorder(int from, int to)`, `rotate(String id)` (+90 mod 360), `setQuad(String id, Quad q)`, `setFilter(PageFilter)`, `reset()`.

- [ ] **Step 1: Test gagal**

```dart
test('reorder moves page 0 to index 2', () { /* pages a,b,c → reorder(0,2) → b,c,a */ });
test('rotate cycles 0→90→180→270→0', ...);
test('remove deletes by id and keeps order', ...);
test('default filter is document', () => expect(c.read(scanSessionProvider).filter, PageFilter.document));
test('Quad.ordered sorts arbitrary points to TL,TR,BR,BL', () {
  final q = Quad.ordered([Offset(90,95), Offset(10,5), Offset(5,90), Offset(95,8)]);
  expect(q.pts, [Offset(10,5), Offset(95,8), Offset(90,95), Offset(5,90)]);
});
```

- [ ] **Step 2:** run → FAIL. **Step 3:** implementasi (urut sudut: TL = min(x+y), BR = max(x+y), TR = min(y−x), BL = max(y−x)). **Step 4:** run → PASS. **Step 5:** Commit `feat: domain sesi scan`.

---

### Task 3: PaperSize + FileNamer

**Files:**
- Create: `lib/domain/paper_size.dart`, `lib/domain/file_namer.dart`
- Test: `test/domain/paper_size_test.dart`, `test/domain/file_namer_test.dart`

**Interfaces:**
- Produces: `enum PaperSize { a4(595.28, 841.89, 'A4 · 210×297'), f4(609.45, 935.43, 'F4 · 215×330'); final double widthPt, heightPt; final String label; }`, `String pdfName(DateTime t)`, `String jpgName(DateTime t, int page)`.

- [ ] **Step 1: Test gagal**

```dart
expect(pdfName(DateTime(2026,12,28,9,5,7)), 'scan_20261228_090507.pdf');
expect(jpgName(DateTime(2026,12,28,9,5,7), 1), 'scan_20261228_090507_hal1.jpg');
expect(PaperSize.f4.heightPt, closeTo(330 / 25.4 * 72, 0.01));
expect(PaperSize.a4.widthPt, closeTo(210 / 25.4 * 72, 0.01));
```

- [ ] **Step 2–4:** FAIL → implement → PASS. **Step 5:** Commit `feat: ukuran kertas A4/F4 dan penamaan file`.

---

### Task 4: CaptureGate (aturan jepret)

**Files:**
- Create: `lib/scan/capture_gate.dart`
- Test: `test/scan/capture_gate_test.dart`

**Interfaces:**
- Consumes: `Quad` (Task 2).
- Produces:
  - `class FrameReading { final Quad? quad; final double sharpness; final double motion; final Duration t; }`
  - `enum GateHint { searching, focusing, shaky, ready, lowLight, noEdge }`
  - `class GateState { final bool edge, focus, still, ready; final double sharpness01 /* 0..1 untuk meter */; final GateHint hint; final bool fire; }`
  - `class CaptureGate { CaptureGate({this.sharpThreshold = 120, this.motionThreshold = 0.35, this.stillFrames = 5, this.focusFrames = 3}); GateState update(FrameReading r); void requestManual(); void setAuto(bool on); void didCapture(); }`
  - `fire == true` tepat satu kali saat `ready` dan (`auto` ON atau manual diminta). `sharpThreshold` dikalibrasi ulang di Task 9.

- [ ] **Step 1: Test gagal** (pakai helper `feed(gate, n, quad:, sharp:, motion:)` yang memajukan `t` 100 ms per frame)

```dart
test('fires only when edge+focus+still+sharp', ...);           // sharp 200, motion 0.1, 6 frame → satu fire
test('never fires while blurry, even with manual request', ...); // sharp 60 selama 100 frame + requestManual → fire tak pernah true
test('never fires while shaking', ...);                         // motion 0.9
test('focus requires plateau: rising sharpness does not count', ...); // 80,110,140,170,200 (naik >10%) → focus false s/d plateau
test('manual request waits then fires once sharp', ...);
test('auto off: ready but no fire until requestManual', ...);
test('does not fire twice on same still page', ...);            // setelah didCapture, 50 frame diam & quad sama → tak ada fire
test('re-arms after motion or quad shift > 15%', ...);
test('reports lowLight after 4s locked without sharpness', ...);
test('hint noEdge after 5s without quad', ...);
```

- [ ] **Step 2:** run → FAIL. **Step 3:** implementasi state machine. **Step 4:** run → PASS. **Step 5:** Commit `feat: capture gate - jepret hanya saat tajam`.

---

### Task 5: FrameAnalyzer + ImageProcessor (OpenCV)

**Files:**
- Create: `lib/scan/frame_analyzer.dart`, `lib/scan/image_processor.dart`, `test/test_helpers.dart`
- Test: `test/scan/frame_analyzer_test.dart`, `test/scan/image_processor_test.dart`

**Interfaces:**
- Consumes: `Quad`, `PageFilter`.
- Produces:
  - `double sharpness(cv.Mat gray, Quad? roi)` — varian Laplacian (`cv.laplacian` CV_64F → `meanStdDev`, kuadrat stddev) di dalam ROI.
  - `Quad? findDocumentQuad(cv.Mat gray)` — blur 5×5 → Canny(50,150) → dilate → kontur terbesar → `approxPolyDP(0.02·keliling)`; terima jika 4 titik, cembung, luas ≥ 20% frame.
  - `FrameResult analyzeYuv(Uint8List yPlane, int width, int height, int rowStride)` → `{Quad? quad (koordinat frame), double sharpness}`; frame diperkecil ke sisi panjang 640 px.
  - `Future<String> processCapture({required String rawPath, required Quad? quad, required PageFilter filter, required String outDir})` → path JPG hasil: normalisasi EXIF → warp ke persegi panjang (lebar/tinggi = rata-rata sisi quad) → filter → simpan sisi panjang 1754 px, kualitas 72. Jika `quad == null`, deteksi ulang di foto penuh; jika tetap null, pakai gambar penuh.
  - Filter: `original` = tanpa ubah; `grayscale` = cvtColor gray; `document` = gray → `adaptiveThreshold` GAUSSIAN blockSize 31, C 15, lalu campur 70% threshold + 30% gray (teks tegas, foto/stempel tidak hilang).
- `test_helpers.dart`: `cv.Mat syntheticDoc({bool blur=false, double rotDeg=8, bool lowContrast=false})` — latar gelap 1280×960, kertas putih miring dengan garis-garis teks hitam.

- [ ] **Step 1: Test gagal**

```dart
test('sharp image scores much higher than blurred', () { expect(sharpness(sharp, null), greaterThan(3 * sharpness(blurred, null))); });
test('finds 4-corner quad of tilted paper within 3% of truth', ...);
test('returns null for low contrast white-on-white', ...);
test('warp output is upright rectangle with aspect ≈ 210/297 ±5%', ...);
test('bakes exif orientation', ...);   // tulis JPG dengan EXIF orientation=6 → hasil lebar<tinggi sesuai tampilan
test('document filter output is single channel-looking and long edge 1754', ...);
```

- [ ] **Step 2:** run → FAIL. **Step 3:** implementasi. **Step 4:** run → PASS (opencv_dart menjalankan native lib host macOS di `flutter test`; jika tidak tersedia di host, pindahkan test ini ke `integration_test/` dan jalankan di device: `flutter test integration_test/scan_test.dart -d EM9LPNPZOZSCQSLN`). **Step 5:** Commit `feat: analisis frame dan proses foto dengan opencv`.

---

### Task 6: Ekspor PDF & JPG

**Files:**
- Create: `lib/export/pdf_exporter.dart`, `lib/export/jpg_exporter.dart`
- Test: `test/export/pdf_exporter_test.dart`

**Interfaces:**
- Consumes: `ScanPage`, `PaperSize`, nama file dari Task 3.
- Produces: `Future<File> exportPdf(List<ScanPage> pages, PaperSize size, String outPath)`; `Future<List<File>> exportJpgs(List<ScanPage> pages, String outDir, DateTime t)`.
- Tiap halaman: baca `processedPath`, terapkan `rotation`, fit (contain) ke kertas dengan margin 0, tengah. Baca file satu per satu (`pw.MemoryImage` dari bytes JPG apa adanya, tanpa decode ulang kecuali rotasi ≠ 0).

- [ ] **Step 1: Test gagal**

```dart
test('pdf has one page per scan page in session order', ...);   // 3 halaman → parse ulang / hitung "/Type /Page"
test('A4 page mediabox is 595.28x841.89, F4 is 609.45x935.43', ...);
test('applies 90deg rotation', ...);                             // halaman potret dirotasi → gambar tergambar lanskap
test('average size under 1 MB per page for photo-like input', ...); // 5 halaman noise+teks 1754px → file < 5 MB
test('exports 40 pages without holding decoded images', ...);    // 40 halaman → 40 page
test('jpg export names files _hal1.._halN', ...);
```

- [ ] **Step 2–4:** FAIL → implement → PASS. **Step 5:** Commit `feat: ekspor pdf A4/F4 dan jpg`.

---

### Task 7: Layar Kamera

**Files:**
- Create: `lib/ui/camera_screen.dart`, `lib/scan/camera_pipeline.dart`
- Test: `test/ui/camera_screen_test.dart`

**Interfaces:**
- Consumes: `CaptureGate`, `analyzeYuv`, `processCapture`, `scanSessionProvider`.
- Produces: `abstract class FrameSource { Stream<FrameReading> readings(); Future<String> takePicture(); Future<void> setTorch(bool on); }` dengan `CameraFrameSource` (asli: `camera` startImageStream, analisis di `Isolate` maksimal ~8 fps — frame dibuang jika analisis sebelumnya belum selesai; `sensors_plus` userAccelerometer → motion = magnitudo rata-rata 300 ms) dan `FakeFrameSource` untuk test.
- Overlay meniru prototype: quad kuning (focusing) / hijau (ready), checklist ✓Tepi ✓Fokus ✓Diam, meter ketajaman dengan garis ambang, hint, flash putih saat jepret, toast "Halaman n tersimpan", tumpukan thumbnail + hitungan, tombol `Selesai (n)`, toggle `Auto-capture ON/OFF`, tombol senter muncul saat `lowLight`.
- Saat `fire`: `takePicture()` → `processCapture` berjalan di background (tidak memblokir jepretan berikutnya) → `session.add`. Stopwatch dimulai pada jepretan pertama (disimpan di session, dipakai Task 8).

- [ ] **Step 1: Test gagal** (pakai `FakeFrameSource`)

```dart
testWidgets('quad turns green and page added on ready frames', ...);
testWidgets('manual shutter while blurry shows "Menunggu tajam untuk jepret…" and adds no page', ...);
testWidgets('lowLight shows torch button and hint', ...);
testWidgets('Selesai disabled at 0 pages, shows "Selesai (2)" after 2', ...);
```

- [ ] **Step 2–4:** FAIL → implement → PASS. **Step 5:** Commit `feat: layar kamera dengan capture gate`.

---

### Task 8: Crop, Review, Simpan, Selesai, Home berisi

**Files:**
- Create: `lib/ui/crop_screen.dart`, `lib/ui/review_screen.dart`, `lib/ui/save_sheet.dart`, `lib/ui/done_screen.dart`, `lib/storage/document_store.dart`
- Modify: `lib/ui/home_screen.dart`
- Test: `test/ui/review_screen_test.dart`, `test/ui/save_flow_test.dart`, `test/storage/document_store_test.dart`

**Interfaces:**
- Consumes: semua sebelumnya.
- Produces: `class SavedDoc { String path; int pages; int bytes; DateTime created; }`, `DocumentStore.list()` (folder `getApplicationDocumentsDirectory()/scans`, terbaru dulu), `documentListProvider`.
- Review: grid 2 kolom, `ReorderableGridView`-like via `LongPressDraggable` + `DragTarget` (seret kartu), tombol ⌗ crop, ⟳ rotasi, 🗑 hapus, kartu "+ Tambah halaman", segmen filter Asli/Grayscale/Dokumen (ganti filter → proses ulang dari `rawPath`).
- Crop: 4 handle seret di atas foto mentah; "Auto lagi" = quad hasil deteksi; "Simpan tepi" → `setQuad` + proses ulang.
- Save sheet: PDF/JPG, A4/F4 (hanya untuk PDF), nama file terisi `pdfName(now)`, estimasi ukuran, tombol Simpan. Setelah simpan: hapus file temp sesi, `session.reset()`, ke Done.
- Done: ✓, nama file + ukuran kertas, "Total waktu: x dtk", Buka (`open_filex`), Bagikan (`share_plus`), Scan lagi, Ke daftar dokumen. Home: daftar `SavedDoc` dengan tombol bagikan.

- [ ] **Step 1: Test gagal**

```dart
testWidgets('drag card 1 onto card 3 reorders session', ...);
testWidgets('rotate button rotates thumbnail and session page', ...);
testWidgets('paper size row hidden when JPG selected', ...);
testWidgets('save creates scan_*.pdf with chosen F4 size and clears session', ...);
test('document store lists newest first', ...);
```

- [ ] **Step 2–4:** FAIL → implement → PASS. **Step 5:** Commit `feat: review, crop, simpan, dan daftar dokumen`.

---

### Task 9: Verifikasi di HP + kalibrasi

**Files:**
- Modify: `lib/scan/capture_gate.dart` (nilai ambang terkalibrasi), `docs/superpowers/specs/...` (catat hasil)
- Create: `docs/verification/2026-12-28-device-check.md`

- [ ] **Step 1:** `flutter run --release -d EM9LPNPZOZSCQSLN`. Mode debug sementara menampilkan skor ketajaman mentah di overlay (flag `kDebugMode`).
- [ ] **Step 2: Kalibrasi ambang** — catat skor untuk: dokumen tajam (diam), sedikit goyang, sengaja tidak fokus (HP terlalu dekat 5 cm), cahaya lampu kamar. Set `sharpThreshold` = titik tengah antara skor "tajam" terendah dan "buram" tertinggi. Ulangi test Task 4 (ambang di test diinjeksi, tidak bergantung nilai default).
- [ ] **Step 3: Checklist manual** (bersama pemilik):
  - 3 halaman → PDF A4 & F4: jepretan pertama → tersimpan < 15 dtk (stopwatch di Done).
  - Tidak ada foto buram di PDF (zoom 100% di penampil PDF).
  - Satu halaman diam di bawah kamera 10 dtk → hanya 1 foto.
  - Rata-rata ukuran < 1 MB/halaman.
  - Mode pesawat ON → semua tetap jalan.
  - `aapt dump permissions build/app/outputs/flutter-apk/app-release.apk` → tidak ada `INTERNET`.
- [ ] **Step 4:** Catat hasil di `docs/verification/2026-12-28-device-check.md`. Commit `chore: kalibrasi ambang dan verifikasi device`.
