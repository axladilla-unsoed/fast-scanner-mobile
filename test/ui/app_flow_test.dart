import 'dart:async';

import 'package:fastscan/app.dart';
import 'package:fastscan/scan/camera_pipeline.dart';
import 'package:fastscan/scan/capture_gate.dart';
import 'package:fastscan/storage/document_store.dart';
import 'package:fastscan/ui/camera_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _IdleSource implements FrameSource {
  @override
  Future<void> init() async {}
  @override
  Stream<FrameReading> readings() => const Stream.empty();
  @override
  Size get uprightSize => const Size(1080, 1920);
  @override
  Widget preview() => const SizedBox();
  @override
  Future<String> takePicture() async => '';
  @override
  Future<void> setTorch(bool on) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets('Scan opens camera, Batal with no pages returns home', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        documentListProvider.overrideWith((_) async => <SavedDoc>[]),
        frameSourceProvider.overrideWithValue(_IdleSource()),
        sessionDirProvider.overrideWithValue('/tmp/fastscan_app'),
      ],
      child: const FastScanApp(),
    ));
    await t.pumpAndSettle();
    await t.tap(find.text('Scan'));
    await t.pumpAndSettle();
    expect(find.byType(CameraScreen), findsOneWidget);
    await t.tap(find.text('✕ Batal'));
    await t.pumpAndSettle();
    expect(find.byType(CameraScreen), findsNothing);
    expect(find.text('Belum ada dokumen.'), findsOneWidget);
  });
}
