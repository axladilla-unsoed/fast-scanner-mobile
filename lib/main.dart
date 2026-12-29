import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'scan/camera_pipeline.dart';
import 'storage/settings_store.dart';
import 'storage/temp_cleaner.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemOrientationLock().portrait(); // semua layar tegak; kamera Presisi saja yang landscape
  final tmp = await getTemporaryDirectory();
  final docs = await getApplicationDocumentsDirectory();
  final session = Directory('${tmp.path}/session')..createSync(recursive: true);
  cleanTempOnStart(tmp, session); // sisa sesi lama (app ditutup di tengah scan)
  final store = SettingsStore(docs.path);
  final settings = await store.load();
  runApp(ProviderScope(
    overrides: [
      sessionDirProvider.overrideWithValue(session.path),
      settingsStoreProvider.overrideWithValue(store),
      initialSettingsProvider.overrideWithValue(settings),
    ],
    child: const FastScanApp(),
  ));
}
