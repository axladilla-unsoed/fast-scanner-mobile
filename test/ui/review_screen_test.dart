import 'dart:io';

import 'package:fastscan/domain/paper_size.dart';
import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/domain/scan_session.dart';
import 'package:fastscan/scan/camera_pipeline.dart';
import 'package:fastscan/storage/document_store.dart';
import 'package:fastscan/storage/settings_store.dart';
import 'package:fastscan/theme/app_theme.dart';
import 'package:fastscan/ui/review_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

int pdfPages(File f) => RegExp(r'/Type\s*/Page(?![s\w])').allMatches(String.fromCharCodes(f.readAsBytesSync())).length;

void main() {
  late Directory tmp;
  late ProviderContainer c;
  SaveOutcome? saved;
  final processed = <(String, Quad?, PageFilter)>[];

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('fastscan_review_');
    saved = null;
    processed.clear();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  ScanPage page(String id) {
    final p = '${tmp.path}/$id.jpg';
    cv.imwrite(p, cv.Mat.zeros(160, 120, cv.MatType.CV_8UC3)..setTo(cv.Scalar.all(220)));
    return ScanPage(id: id, rawPath: p, processedPath: p, quad: null);
  }

  Future<void> pumpReview(WidgetTester t, List<String> ids) async {
    final pages = await t.runAsync(() async => ids.map(page).toList());
    c = ProviderContainer(overrides: [
      documentStoreProvider.overrideWithValue(DocumentStore(baseDir: () async => tmp)),
      sessionDirProvider.overrideWithValue('${tmp.path}/session'),
      pageProcessorProvider.overrideWithValue(
          ({required String rawPath, required Quad? quad, required PageFilter filter, required String outDir}) async {
        processed.add((rawPath, quad, filter));
        return rawPath;
      }),
    ]);
    for (final p in pages!) {
      c.read(scanSessionProvider.notifier).add(p);
    }
    await t.binding.setSurfaceSize(const Size(420, 900));
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: ReviewScreen(onAddMore: () {}, onSaved: (o) => saved = o),
      ),
    ));
    await t.pumpAndSettle();
  }

  List<String> ids() => c.read(scanSessionProvider).pages.map((p) => p.id).toList();

  testWidgets('title shows page count', (t) async {
    await pumpReview(t, ['a', 'b', 'c']);
    expect(find.text('3 halaman'), findsOneWidget);
  });

  testWidgets('drag card 1 onto card 3 reorders session', (t) async {
    await pumpReview(t, ['a', 'b', 'c']);
    final from = t.getCenter(find.byKey(const Key('card_a')));
    final to = t.getCenter(find.byKey(const Key('card_c')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 600)); // long press
    await g.moveTo(Offset.lerp(from, to, 0.5)!);
    await t.pump();
    await g.moveTo(to);
    await t.pump();
    await g.up();
    await t.pumpAndSettle();
    expect(ids(), ['b', 'c', 'a']);
    expect(find.text('1'), findsOneWidget); // nomor halaman ikut diperbarui
  });

  testWidgets('rotate button rotates thumbnail and session page', (t) async {
    await pumpReview(t, ['a', 'b']);
    await t.tap(find.byKey(const Key('rot_b')));
    await t.pumpAndSettle();
    expect(c.read(scanSessionProvider).pages[1].rotation, 90);
    expect(t.widget<RotatedBox>(find.byKey(const Key('thumb_b'))).quarterTurns, 1);
  });

  testWidgets('delete removes page', (t) async {
    await pumpReview(t, ['a', 'b']);
    await t.tap(find.byKey(const Key('del_a')));
    await t.pumpAndSettle();
    expect(ids(), ['b']);
    expect(find.text('1 halaman'), findsOneWidget);
  });

  testWidgets('changing filter reprocesses every page from raw', (t) async {
    await pumpReview(t, ['a', 'b']);
    await t.tap(find.text('Grayscale'));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(c.read(scanSessionProvider).filter, PageFilter.grayscale);
    expect(processed.map((e) => e.$3).toSet(), {PageFilter.grayscale});
    expect(processed, hasLength(2));
  });

  testWidgets('paper size row hidden when JPG selected', (t) async {
    await pumpReview(t, ['a']);
    await t.tap(find.text('Lanjut simpan →'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('paperRow')), findsOneWidget);
    expect(find.textContaining('1 halaman → 1 file PDF A4'), findsOneWidget);
    await t.tap(find.text('Gambar (JPG)'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('paperRow')), findsNothing);
    expect(find.textContaining('1 file JPG'), findsOneWidget);
  });

  testWidgets('save creates scan_*.pdf with chosen F4 size and clears session', (t) async {
    await pumpReview(t, ['a', 'b']);
    await t.tap(find.text('Lanjut simpan →'));
    await t.pumpAndSettle();
    await t.tap(find.text('F4 · 215×330'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('saveBtn')));
    for (var i = 0; i < 20 && saved == null; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pump();
    }
    expect(saved, isNotNull);
    expect(saved!.path, matches(RegExp(r'/scans/scan_\d{8}_\d{6}\.pdf$')));
    expect(saved!.paper, PaperSize.f4);
    final f = File(saved!.path);
    expect(f.existsSync(), isTrue);
    expect(pdfPages(f), 2);
    expect(String.fromCharCodes(f.readAsBytesSync()), contains('609.45'));
    expect(c.read(scanSessionProvider).pages, isEmpty);
  });

  testWidgets('Kualitas Tinggi shows pixel size and low-detail warning', (t) async {
    await pumpReview(t, ['a']); // halaman 120×160 px → detail asli sangat rendah
    await t.tap(find.text('Lanjut simpan →'));
    await t.pumpAndSettle();
    expect(find.textContaining('1654 × 2339 px'), findsOneWidget); // default Standar 200
    await t.tap(find.text('Tinggi'));
    await t.pumpAndSettle();
    expect(find.textContaining('2480 × 3508 px'), findsOneWidget);
    expect(find.textContaining('Detail asli ±'), findsOneWidget);
    expect(find.textContaining('pada 1 dari 1 halaman'), findsOneWidget);
  });

  testWidgets('Kualitas Sangat/Maks (400/500) fit a 360 dp phone and show pixel size', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3; // 360 × 780 dp
    addTearDown(t.view.reset);
    await pumpReview(t, ['a']);
    await t.tap(find.text('Lanjut simpan →'));
    await t.pumpAndSettle();
    expect(find.text('Sangat'), findsOneWidget);
    await t.tap(find.text('Maks'));
    await t.pumpAndSettle();
    expect(find.textContaining('4134 × 5846 px'), findsOneWidget);
    expect(find.textContaining('Detail asli ±'), findsOneWidget);
    expect(c.read(settingsProvider).dpi, 500);
    expect(t.takeException(), isNull); // tidak overflow
  });

  testWidgets('chosen DPI is remembered and reaches the outcome', (t) async {
    await pumpReview(t, ['a']);
    await t.tap(find.text('Lanjut simpan →'));
    await t.pumpAndSettle();
    await t.tap(find.text('Hemat'));
    await t.pumpAndSettle();
    expect(c.read(settingsProvider).dpi, 150);
    await t.tap(find.byKey(const Key('saveBtn')));
    for (var i = 0; i < 20 && saved == null; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pump();
    }
    expect(saved!.dpi, 150);
  });

  test('document store lists newest first', () async {
    final base = Directory.systemTemp.createTempSync('fastscan_store_');
    final store = DocumentStore(baseDir: () async => base);
    final d = await store.scansDir();
    final old = File('${d.path}/scan_20261224_083015.jpg')..writeAsBytesSync([1, 2, 3]);
    final neu = File('${d.path}/scan_20261228_090507.jpg')..writeAsBytesSync([1, 2, 3, 4]);
    File('${d.path}/catatan.txt').writeAsStringSync('abaikan');
    old.setLastModifiedSync(DateTime(2026, 12, 24));
    neu.setLastModifiedSync(DateTime(2026, 12, 28));
    final list = await store.list();
    expect(list.map((e) => e.name), ['scan_20261228_090507.jpg', 'scan_20261224_083015.jpg']);
    base.deleteSync(recursive: true);
  });
}
