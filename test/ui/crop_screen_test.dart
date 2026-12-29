import 'dart:io';
import 'dart:ui';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/domain/scan_session.dart';
import 'package:fastscan/scan/camera_pipeline.dart';
import 'package:fastscan/theme/app_theme.dart';
import 'package:fastscan/ui/crop_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final detected = Quad.ordered(const [Offset(100, 100), Offset(900, 100), Offset(900, 1300), Offset(100, 1300)]);

void main() {
  late ProviderContainer c;
  final calls = <Quad?>[];

  Future<void> pumpCrop(WidgetTester t) async {
    calls.clear();
    c = ProviderContainer(overrides: [
      photoInfoProvider.overrideWith((ref, path) async => PhotoInfo(const Size(1000, 1400), detected)),
      sessionDirProvider.overrideWithValue('/tmp/fastscan_crop'),
      pageProcessorProvider.overrideWithValue(
          ({required String rawPath, required Quad? quad, required PageFilter filter, required String outDir}) async {
        calls.add(quad);
        return '/p/new.jpg';
      }),
    ]);
    c.read(scanSessionProvider.notifier)
        .add(const ScanPage(id: 'a', rawPath: '/r/a.jpg', processedPath: '/p/a.jpg', quad: null));
    await t.binding.setSurfaceSize(const Size(500, 900));
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildAppTheme(), home: const CropScreen(pageId: 'a')),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('starts from detected quad and saves dragged corner', (t) async {
    await pumpCrop(t);
    final h = find.byKey(const Key('handle_0'));
    expect(h, findsOneWidget);
    await t.drag(h, const Offset(40, 30));
    await t.pumpAndSettle();
    await t.tap(find.text('Simpan tepi'));
    await t.pumpAndSettle();
    expect(calls, hasLength(1));
    final q = calls.single!;
    // TL bergeser ke kanan-bawah dari (100,100) dalam koordinat foto
    expect(q.tl.dx, greaterThan(110));
    expect(q.tl.dy, greaterThan(110));
    expect(q.br, detected.br);
    final p = c.read(scanSessionProvider).pages.single;
    expect(p.quad, q);
    expect(p.processedPath, '/p/new.jpg');
  });

  testWidgets('Auto lagi restores detected quad', (t) async {
    await pumpCrop(t);
    await t.drag(find.byKey(const Key('handle_2')), const Offset(-60, -60));
    await t.pumpAndSettle();
    await t.tap(find.text('Auto lagi'));
    await t.pumpAndSettle();
    await t.tap(find.text('Simpan tepi'));
    await t.pumpAndSettle();
    expect(calls.single, detected);
  });

  testWidgets('fresh crop without detection starts inset from the photo border', (t) async {
    calls.clear();
    c = ProviderContainer(overrides: [
      photoInfoProvider.overrideWith((ref, path) async => const PhotoInfo(Size(1000, 1400), null)),
      sessionDirProvider.overrideWithValue('/tmp/fastscan_crop'),
      pageProcessorProvider.overrideWithValue(
          ({required String rawPath, required Quad? quad, required PageFilter filter, required String outDir}) async {
        calls.add(quad);
        return '/p/new.jpg';
      }),
    ]);
    c.read(scanSessionProvider.notifier)
        .add(const ScanPage(id: 'a', rawPath: '/r/a.jpg', processedPath: '/p/a.jpg', quad: null));
    await t.binding.setSurfaceSize(const Size(500, 900));
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildAppTheme(), home: const CropScreen(pageId: 'a', fresh: true)),
    ));
    await t.pumpAndSettle();
    expect(find.text('Atur tepi halaman 1'), findsOneWidget);
    await t.tap(find.text('Simpan · lanjut'));
    await t.pumpAndSettle();
    final q = calls.single!;
    expect(q.tl.dx, closeTo(60, 0.5)); // 6% × 1000
    expect(q.tl.dy, closeTo(70, 0.5)); // 5% × 1400
    expect(q.br.dx, closeTo(940, 0.5));
  });

  testWidgets('saving the crop deletes the previous processed image (no leftover files)', (t) async {
    final dir = Directory.systemTemp.createTempSync('fastscan_crop_old_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final old = File('${dir.path}/old.jpg')..writeAsBytesSync([1]);
    final raw = File('${dir.path}/raw.jpg')..writeAsBytesSync([1]);
    c = ProviderContainer(overrides: [
      photoInfoProvider.overrideWith((ref, path) async => PhotoInfo(const Size(1000, 1400), detected)),
      sessionDirProvider.overrideWithValue(dir.path),
      pageProcessorProvider.overrideWithValue(
          ({required String rawPath, required Quad? quad, required PageFilter filter, required String outDir}) async =>
              '${dir.path}/new.jpg'),
    ]);
    c.read(scanSessionProvider.notifier)
        .add(ScanPage(id: 'a', rawPath: raw.path, processedPath: old.path, quad: null));
    await t.binding.setSurfaceSize(const Size(500, 900));
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildAppTheme(), home: const CropScreen(pageId: 'a')),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Simpan tepi'));
    await t.pumpAndSettle();
    expect(old.existsSync(), isFalse);
    expect(raw.existsSync(), isTrue); // foto mentah tetap (untuk atur tepi lagi)
  });
}
