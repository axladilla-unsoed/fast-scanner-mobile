import 'dart:async';
import 'dart:ui';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/domain/scan_session.dart';
import 'package:fastscan/scan/camera_pipeline.dart';
import 'package:fastscan/scan/capture_gate.dart';
import 'package:fastscan/theme/app_theme.dart';
import 'package:fastscan/ui/camera_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _q = Quad.ordered(const [Offset(100, 150), Offset(900, 160), Offset(880, 1700), Offset(90, 1690)]);

class FakeFrameSource implements FrameSource {
  final ctrl = StreamController<FrameReading>.broadcast();
  int shots = 0;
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
  Future<void> dispose() async => ctrl.close();
}

void main() {
  late FakeFrameSource src;
  late ProviderContainer c;

  Future<void> pumpCamera(WidgetTester t) async {
    src = FakeFrameSource();
    c = ProviderContainer(overrides: [
      frameSourceProvider.overrideWithValue(src),
      captureGateFactoryProvider.overrideWithValue(
          () => CaptureGate(sharpThreshold: 100, motionThreshold: 0.35, stillFrames: 3, focusFrames: 2)),
      pageProcessorProvider.overrideWithValue(
          ({required String rawPath, required Quad? quad, required PageFilter filter, required String outDir}) async =>
              '$rawPath.processed.jpg'),
      sessionDirProvider.overrideWithValue('/tmp/fastscan_test'),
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

  testWidgets('manual shutter while blurry waits and adds no page', (t) async {
    await pumpCamera(t);
    await t.tap(find.byKey(const Key('autoToggle')));
    await t.pump();
    expect(find.text('Auto-capture OFF'), findsOneWidget);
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
}
