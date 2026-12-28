import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../scan/capture_gate.dart';

const kDpiChoices = [150, 200, 300, 400, 500];

class AppSettings {
  const AppSettings({this.mode = CaptureMode.auto, this.dpi = 200});
  final CaptureMode mode;
  final int dpi;

  AppSettings copyWith({CaptureMode? mode, int? dpi}) => AppSettings(mode: mode ?? this.mode, dpi: dpi ?? this.dpi);
}

/// Pengaturan yang diingat (mode kamera, DPI) di `<dir>/settings.json`.
class SettingsStore {
  SettingsStore(this.dir);
  final String dir;

  File get _file => File('$dir/settings.json');

  Future<AppSettings> load() async {
    try {
      final j = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      final mode = CaptureMode.values.where((m) => m.name == j['mode']).firstOrNull ?? CaptureMode.auto;
      final dpi = kDpiChoices.contains(j['dpi']) ? j['dpi'] as int : 200;
      return AppSettings(mode: mode, dpi: dpi);
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> save(AppSettings s) async {
    Directory(dir).createSync(recursive: true);
    await _file.writeAsString(jsonEncode({'mode': s.mode.name, 'dpi': s.dpi}), flush: true);
  }
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() => ref.watch(initialSettingsProvider);

  void setMode(CaptureMode m) => _set(state.copyWith(mode: m));
  void setDpi(int d) => _set(state.copyWith(dpi: d));

  void _set(AppSettings s) {
    state = s;
    final store = ref.read(settingsStoreProvider);
    if (store != null) store.save(s);
  }
}

/// Di-override di main() dengan nilai hasil load(); default untuk tes.
final initialSettingsProvider = Provider<AppSettings>((_) => const AppSettings());

/// null = tidak menyimpan (tes).
final settingsStoreProvider = Provider<SettingsStore?>((_) => null);

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
