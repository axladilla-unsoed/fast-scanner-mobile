import 'dart:async';
import 'dart:ui';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/domain/scan_session.dart';
import 'package:fastscan/scan/camera_pipeline.dart';
import 'package:fastscan/scan/capture_gate.dart';
import 'package:fastscan/scan/stitcher.dart';
import 'package:fastscan/storage/settings_store.dart';
import 'package:fastscan/theme/app_theme.dart';
import 'package:fastscan/ui/crop_screen.dart';
import 'package:fastscan/ui/camera_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _q = Quad.ordered(const [Offset(100, 150), Offset(900, 160), Offset(880, 1700), Offset(90, 1690)]);

class FakeOrientation implements OrientationLock {
  final calls = <String>[];
  @override
  Future<void> landscape() async => calls.add('landscape');
  @override
  Future<void> portrait() async => calls.add('portrait');
}

class FakeFrameSource implements FrameSource {
  final ctrl = StreamController<FrameReading>.broadcast();
  int shots = 0, pauses = 0, resumes = 0;
  bool torch = false;
  Duration t = Duration.zero;

  void emit(int n, {double sharp = 300, double motion = 0.05, bool noQuad = false}) {
    for (var i = 0; i < n; i++) {
      t += const Duration(milliseconds: 100);
      ctrl.add(FrameReading(quad: noQuad ? null : _q, sharpness: sharp, motion: motion, t: t));
    }
  }

  @override
  Future<void> init() async {}
  @override
  Stream<FrameReading> readings() => ctrl.stream;
  @override
  Size get uprightSize => const Size(1080, 1920);
  @override
  Widget preview() => const ColoredBox(color: Color(0xFF3A2F25));
  @override
  Future<String> takePicture() async => '/raw/${shots++}.jpg';
  @override
  Future<void> setTorch(bool on) async => torch = on;
  @override
  Future<void> pause() async => pauses++;
  @override
  Future<void> resume() async => resumes++;
  @override
  Future<void> dispose() async => ctrl.close();
}

void main() {
  late FakeFrameSource src;
  late ProviderContainer c;
  late List<List<String>> picks;
  late FakeOrientation orient;
  late List<List<String>> stitched;
  Future<StitchResult> Function(List<String>)? stitchResult;

  Future<void> pumpCamera(WidgetTester t, {int burst = 1, AppSettings settings = const AppSettings()}) async {
    src = FakeFrameSource();
    picks = [];
    orient = FakeOrientation();
    stitched = [];
    c = ProviderContainer(overrides: [
      burstCountProvider.overrideWithValue(burst),
      burstPickerProvider.overrideWithValue((paths) async {
        picks.add(paths);
        return paths.last;
      }),
      initialSettingsProvider.overrideWithValue(settings),
      photoInfoProvider.overrideWith((ref, path) async => const PhotoInfo(Size(1000, 1400), null)),
      frameSourceProvider.overrideWithValue(src),
      captureGateFactoryProvider.overrideWithValue(
          () => CaptureGate(sharpThreshold: 100, motionThreshold: 0.35, stillFrames: 3, focusFrames: 2)),
      pageProcessorProvider.overrideWithValue(
          ({required String rawPath, required Quad? quad, required PageFilter filter, required String outDir}) async =>
              '$rawPath.processed.jpg'),
      sessionDirProvider.overrideWithValue('/tmp/fastscan_test'),
      orientationLockProvider.overrideWithValue(orient),
      stitcherProvider.overrideWithValue((paths, out) {
        stitched.add(List.of(paths));
        return stitchResult?.call(paths) ?? Future.value(StitchOk(out, const [300]));
      }),
    ]);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildAppTheme(), home: CameraScreen(onDone: () {}, onCancel: () {})),
    ));
    await t.pump();
  }

  Future<void> frames(WidgetTester t, int n, {double sharp = 300, double motion = 0.05, bool noQuad = false}) async {
    for (var i = 0; i < n; i++) {
      src.emit(1, sharp: sharp, motion: motion, noQuad: noQuad);
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pump(const Duration(milliseconds: 600)); // proses + animasi
  }

  QuadPainter? painter(WidgetTester t) {
    final cp = t.widgetList<CustomPaint>(find.byKey(const Key('quad'))).firstOrNull;
    return cp?.painter as QuadPainter?;
  }

  testWidgets('quad turns green and page added on ready frames', (t) async {
    await pumpCamera(t);
    await frames(t, 1, sharp: 50);
    expect(painter(t)!.color, AppColors.warn);
    await frames(t, 4);
    expect(src.shots, 1);
    expect(c.read(scanSessionProvider).pages, hasLength(1));
    expect(c.read(scanSessionProvider).pages.first.processedPath, '/raw/0.jpg.processed.jpg');
    // halaman sama masih diam → tidak jepret lagi
    await frames(t, 10);
    expect(src.shots, 1);
    expect(find.textContaining('ganti halaman'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('shutter while blurry waits and adds no page', (t) async {
    await pumpCamera(t);
    await t.tap(find.byKey(const Key('shutter')));
    await frames(t, 10, sharp: 40);
    expect(find.text('Menunggu tajam untuk jepret…'), findsOneWidget);
    expect(src.shots, 0);
    expect(c.read(scanSessionProvider).pages, isEmpty);
    await frames(t, 4); // jadi tajam → shutter yang tertunda terpenuhi
    expect(src.shots, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('lowLight shows torch button and hint', (t) async {
    await pumpCamera(t);
    expect(find.byKey(const Key('torch')), findsNothing);
    await frames(t, 45, sharp: 40);
    expect(find.text('Kurang cahaya — nyalakan lampu ⚡'), findsOneWidget);
    await t.tap(find.byKey(const Key('torch')));
    await t.pump();
    expect(src.torch, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Selesai disabled at 0 pages, shows "Selesai (2)" after 2', (t) async {
    await pumpCamera(t);
    final done = find.byKey(const Key('done'));
    expect(t.widget<FilledButton>(done).onPressed, isNull);
    await frames(t, 5);
    await frames(t, 2, motion: 0.9); // gerak → halaman berikut
    await frames(t, 5);
    expect(src.shots, 2);
    expect(find.text('Selesai (2)'), findsOneWidget);
    expect(t.widget<FilledButton>(done).onPressed, isNotNull);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('checklist shows Tepi Fokus Diam states', (t) async {
    await pumpCamera(t);
    await frames(t, 1, sharp: 40);
    expect(find.text('✓ Tepi'), findsOneWidget);
    expect(find.text('○ Fokus'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('burst takes 3 photos, keeps the sharpest, adds one page', (t) async {
    await pumpCamera(t, burst: 3);
    await frames(t, 6);
    expect(src.shots, 3);
    expect(picks.single, ['/raw/0.jpg', '/raw/1.jpg', '/raw/2.jpg']);
    expect(c.read(scanSessionProvider).pages.single.rawPath, '/raw/2.jpg');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('mode switch to Manual is remembered', (t) async {
    await pumpCamera(t);
    expect(find.text('Otomatis'), findsOneWidget);
    await t.tap(find.text('Manual'));
    await t.pump();
    expect(c.read(settingsProvider).mode, CaptureMode.manual);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Manual never shoots by itself and shows no Tepi check', (t) async {
    await pumpCamera(t, settings: const AppSettings(mode: CaptureMode.manual));
    await frames(t, 3, sharp: 40);
    expect(find.text('Dekatkan ke halaman · tekan shutter'), findsOneWidget);
    await frames(t, 20);
    expect(src.shots, 0);
    expect(find.textContaining('Tepi'), findsNothing);
    expect(find.text('Tajam ✓ — tekan shutter'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Manual: shutter → sharp capture → Atur tepi opens, Simpan · lanjut returns', (t) async {
    await pumpCamera(t, settings: const AppSettings(mode: CaptureMode.manual));
    await t.tap(find.byKey(const Key('shutter')));
    await frames(t, 6, noQuad: true);
    expect(src.shots, 1);
    await t.pumpAndSettle();
    expect(find.byType(CropScreen), findsOneWidget);
    expect(find.text('Atur tepi halaman 1'), findsOneWidget);
    await t.tap(find.text('Simpan · lanjut'));
    await t.pumpAndSettle();
    expect(find.byType(CropScreen), findsNothing);
    expect(find.text('Selesai (1)'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  // ---------- Mode Presisi (v3) ----------
  const presisi = AppSettings(mode: CaptureMode.presisi, presisiInfoSeen: true);

  Future<void> piece(WidgetTester t) async {
    await t.tap(find.byKey(const Key('shutter')));
    await frames(t, 6, noQuad: true);
  }

  String doneText(WidgetTester t) {
    final b = t.widget<FilledButton>(find.byKey(const Key('done')));
    return (b.child! as Text).data!;
  }

  bool doneEnabled(WidgetTester t) => t.widget<FilledButton>(find.byKey(const Key('done'))).onPressed != null;

  testWidgets('Presisi first time: explanation, Mengerti is remembered, screen locks landscape', (t) async {
    await pumpCamera(t);
    expect(find.text('EKSP'), findsOneWidget);
    await t.tap(find.text('Presisi'));
    await t.pump();
    expect(c.read(settingsProvider).mode, CaptureMode.presisi);
    expect(orient.calls.last, 'landscape');
    expect(find.text('🧪 Mode Presisi (eksperimen)'), findsOneWidget);
    await t.tap(find.text('Mengerti'));
    await t.pump();
    expect(find.text('🧪 Mode Presisi (eksperimen)'), findsNothing);
    expect(c.read(settingsProvider).presisiInfoSeen, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Presisi starts landscape when it was the remembered mode; explanation not repeated', (t) async {
    await pumpCamera(t, settings: presisi);
    expect(orient.calls, ['landscape']);
    expect(find.text('🧪 Mode Presisi (eksperimen)'), findsNothing);
    await frames(t, 3, sharp: 40, noQuad: true);
    expect(find.text('Potongan 1 · bagian atas halaman'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Presisi pieces: never self-fires, Jahit (1) disabled, Jahit (2) enabled, no page yet', (t) async {
    await pumpCamera(t, settings: presisi);
    await frames(t, 20, noQuad: true);
    expect(src.shots, 0);
    await piece(t);
    expect(src.shots, 1);
    expect(doneText(t), 'Jahit (1)');
    expect(doneEnabled(t), isFalse);
    expect(find.byKey(const Key('ghost')), findsOneWidget);
    await piece(t);
    expect(doneText(t), 'Jahit (2)');
    expect(doneEnabled(t), isTrue);
    expect(c.read(scanSessionProvider).pages, isEmpty);
    expect(stitched, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('no auto-stitch: 5 pieces wait for Jahit (5) → stitched page, Atur tepi portrait, back landscape', (t) async {
    final done = Completer<StitchResult>();
    stitchResult = (_) => done.future;
    addTearDown(() => stitchResult = null);
    await pumpCamera(t, settings: presisi);
    for (var i = 0; i < 5; i++) {
      await piece(t);
    }
    expect(stitched, isEmpty); // tidak menjahit sendiri
    expect(doneText(t), 'Jahit (5)');
    await t.tap(find.byKey(const Key('done')));
    await t.pump();
    expect(stitched.single, ['/raw/0.jpg', '/raw/1.jpg', '/raw/2.jpg', '/raw/3.jpg', '/raw/4.jpg']);
    expect(find.text('Menjahit 5 potongan…'), findsOneWidget);
    done.complete(const StitchOk('/tmp/fastscan_test/stitch.jpg', [300, 300, 300, 300]));
    await t.pumpAndSettle();
    final page = c.read(scanSessionProvider).pages.single;
    expect(page.stitched, isTrue);
    expect(page.rawPath, '/tmp/fastscan_test/stitch.jpg');
    expect(find.byType(CropScreen), findsOneWidget);
    expect(find.text('🧪 Hasil jahitan · pastikan 4 sudut di tepi halaman'), findsOneWidget);
    expect(orient.calls.last, 'portrait');
    await t.tap(find.text('Simpan · lanjut'));
    await t.pumpAndSettle();
    expect(find.byType(CropScreen), findsNothing);
    expect(orient.calls.last, 'landscape');
    expect(doneText(t), 'Selesai (1)');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('stitch failure: Batalkan halaman clears pieces, no page added', (t) async {
    stitchResult = (_) async =>
        const StitchFail(2, 3, 38, 'hanya 38 titik cocok (butuh ≥60)', kind: StitchFailKind.overlap);
    addTearDown(() => stitchResult = null);
    await pumpCamera(t, settings: presisi);
    for (var i = 0; i < 3; i++) {
      await piece(t);
    }
    await t.tap(find.byKey(const Key('done')));
    await t.pump();
    await t.pump();
    expect(find.text('Ulangi potongan 3'), findsOneWidget);
    await t.tap(find.text('Batalkan halaman'));
    await t.pump();
    expect(find.text('Potongan belum bisa disambung'), findsNothing);
    expect(doneText(t), 'Selesai');
    expect(c.read(scanSessionProvider).pages, isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('switching to Otomatis drops unstitched pieces and returns to portrait', (t) async {
    await pumpCamera(t, settings: presisi);
    await piece(t);
    await t.tap(find.text('Otomatis'));
    await t.pump();
    expect(find.text('Potongan belum dijahit dibuang'), findsOneWidget);
    expect(orient.calls.last, 'portrait');
    expect(doneText(t), 'Selesai');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('leaving the camera in Presisi restores portrait', (t) async {
    await pumpCamera(t, settings: presisi);
    await t.pumpWidget(const SizedBox());
    expect(orient.calls.last, 'portrait');
  });

  testWidgets('portrait 360 dp: three modes + stopwatch fit without overflow', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await pumpCamera(t);
    await frames(t, 5); // 1 halaman → stopwatch tampil
    expect(find.textContaining('dtk'), findsOneWidget);
    expect(find.text('Presisi'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });

  // ---------- v4: latar belakang, gagal jahit yang jelas, ganti potongan di tempat ----------
  testWidgets('app to background releases the camera; back to foreground reopens it and restores landscape', (t) async {
    await pumpCamera(t, settings: presisi);
    orient.calls.clear();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(src.pauses, 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.pump();
    expect(src.resumes, 1);
    expect(orient.calls, ['landscape']);
    await piece(t); // kamera bisa dipakai lagi
    expect(src.shots, 1);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('stitch fails in the middle: thumbnails, plain message, pick piece, retake replaces in place and re-stitches',
      (t) async {
    var calls = 0;
    stitchResult = (_) async => ++calls == 1
        ? const StitchFail(3, 4, 46, 'hanya 46 titik cocok (butuh ≥60)', kind: StitchFailKind.overlap)
        : const StitchOk('/tmp/fastscan_test/s.jpg', [300, 300, 300, 300]);
    addTearDown(() => stitchResult = null);
    await pumpCamera(t, settings: presisi);
    for (var i = 0; i < 5; i++) {
      await piece(t);
    }
    await t.tap(find.byKey(const Key('done')));
    await t.pump();
    await t.pump();
    expect(find.text('Potongan belum bisa disambung'), findsOneWidget);
    expect(find.textContaining('Potongan 4 tidak nyambung dengan potongan 3'), findsOneWidget);
    expect(find.textContaining('46'), findsNothing); // angka teknis hanya di Detail
    for (var i = 0; i < 5; i++) {
      expect(find.byKey(Key('pieceThumb_$i')), findsOneWidget);
    }
    expect(find.text('Ulangi potongan 4'), findsOneWidget);
    await t.tap(find.byKey(const Key('pieceThumb_2')));
    await t.pump();
    expect(find.text('Ulangi potongan 3'), findsOneWidget);
    await t.tap(find.text('Detail'));
    await t.pump();
    expect(find.textContaining('hanya 46 titik cocok'), findsOneWidget);
    await t.tap(find.text('Ulangi potongan 3'));
    await t.pump();
    expect(find.textContaining('Mengganti potongan 3 dari 5'), findsOneWidget);
    await piece(t); // jepret ulang → ganti di tempat → jahit ulang otomatis
    await t.pumpAndSettle();
    expect(stitched, hasLength(2));
    expect(stitched.last, ['/raw/0.jpg', '/raw/1.jpg', '/raw/5.jpg', '/raw/3.jpg', '/raw/4.jpg']);
    expect(c.read(scanSessionProvider).pages.single.stitched, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('unexpected stitch error shows a human message, not the exception text', (t) async {
    stitchResult = (_) => Future.error(StateError('Mat assertion failed: !_src.empty()'));
    addTearDown(() => stitchResult = null);
    await pumpCamera(t, settings: presisi);
    await piece(t);
    await piece(t);
    await t.tap(find.byKey(const Key('done')));
    await t.pump();
    await t.pump();
    expect(find.text('Terjadi kesalahan tak terduga saat menjahit'), findsOneWidget);
    expect(find.textContaining('assertion'), findsNothing);
    expect(find.text('Coba lagi'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('landscape controls stay inside the safe area (no cut-off shutter / Jahit)', (t) async {
    t.view.physicalSize = const Size(2400, 1080);
    t.view.devicePixelRatio = 2.75;
    t.view.padding = const FakeViewPadding(right: 120); // bilah navigasi / cutout di kanan
    addTearDown(t.view.reset);
    await pumpCamera(t, settings: presisi);
    final w = 2400 / 2.75, safeRight = w - 120 / 2.75;
    expect(t.getRect(find.byKey(const Key('shutter'))).right, lessThanOrEqualTo(safeRight + 0.5));
    expect(t.getRect(find.byKey(const Key('done'))).right, lessThanOrEqualTo(safeRight + 0.5));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
