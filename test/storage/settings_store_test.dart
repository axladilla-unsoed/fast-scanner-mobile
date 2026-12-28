import 'dart:io';

import 'package:fastscan/scan/capture_gate.dart';
import 'package:fastscan/storage/settings_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fastscan_set_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('defaults when no file: auto mode, 200 DPI', () async {
    final s = await SettingsStore(dir.path).load();
    expect(s.mode, CaptureMode.auto);
    expect(s.dpi, 200);
  });

  test('save then load round-trips', () async {
    final store = SettingsStore(dir.path);
    await store.save(const AppSettings(mode: CaptureMode.manual, dpi: 300));
    final s = await SettingsStore(dir.path).load();
    expect(s.mode, CaptureMode.manual);
    expect(s.dpi, 300);
  });

  test('corrupt or unknown values fall back to defaults', () async {
    File('${dir.path}/settings.json').writeAsStringSync('{"mode":"zoom","dpi":999');
    expect((await SettingsStore(dir.path).load()).dpi, 200);
    File('${dir.path}/settings.json').writeAsStringSync('{"mode":"zoom","dpi":999}');
    final s = await SettingsStore(dir.path).load();
    expect(s.mode, CaptureMode.auto);
    expect(s.dpi, 200);
  });

  test('400 and 500 DPI round-trip; unknown 600 falls back to 200', () async {
    final store = SettingsStore(dir.path);
    await store.save(const AppSettings(dpi: 500));
    expect((await SettingsStore(dir.path).load()).dpi, 500);
    await store.save(const AppSettings(dpi: 400));
    expect((await SettingsStore(dir.path).load()).dpi, 400);
    File('${dir.path}/settings.json').writeAsStringSync('{"mode":"auto","dpi":600}');
    expect((await SettingsStore(dir.path).load()).dpi, 200);
  });

  test('presisi mode and presisiInfoSeen round-trip; old files default presisiInfoSeen=false', () async {
    final store = SettingsStore(dir.path);
    await store.save(const AppSettings(mode: CaptureMode.presisi, presisiInfoSeen: true));
    final s = await SettingsStore(dir.path).load();
    expect(s.mode, CaptureMode.presisi);
    expect(s.presisiInfoSeen, isTrue);
    File('${dir.path}/settings.json').writeAsStringSync('{"mode":"auto","dpi":200}');
    expect((await SettingsStore(dir.path).load()).presisiInfoSeen, isFalse);
  });

  test('copyWith changes one field', () {
    const a = AppSettings();
    expect(a.copyWith(dpi: 150).dpi, 150);
    expect(a.copyWith(dpi: 150).mode, CaptureMode.auto);
  });
}
