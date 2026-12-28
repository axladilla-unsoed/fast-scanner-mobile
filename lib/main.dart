import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'scan/camera_pipeline.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final tmp = await getTemporaryDirectory();
  final session = Directory('${tmp.path}/session')..createSync(recursive: true);
  runApp(ProviderScope(
    overrides: [sessionDirProvider.overrideWithValue(session.path)],
    child: const FastScanApp(),
  ));
}
