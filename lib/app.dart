import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import 'domain/scan_session.dart';
import 'theme/app_theme.dart';
import 'ui/camera_screen.dart';
import 'ui/done_screen.dart';
import 'ui/home_screen.dart';
import 'ui/review_screen.dart';

final _navKey = GlobalKey<NavigatorState>();

class FastScanApp extends ConsumerWidget {
  const FastScanApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'FastScan',
      navigatorKey: _navKey,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: HomeScreen(
        onScan: () => _Flow(ref).startScan(),
        onOpen: (d) => OpenFilex.open(d.path),
        onShare: (d) => _share(d.path),
      ),
    );
  }
}

Future<void> _share(String path) =>
    SharePlus.instance.share(ShareParams(files: [XFile(path)]));

/// Alur layar: Home → Kamera ⇄ Halaman → Selesai.
class _Flow {
  _Flow(this.ref);
  final WidgetRef ref;

  NavigatorState get _nav => _navKey.currentState!;

  void startScan({bool replace = false}) {
    ref.read(scanSessionProvider.notifier).reset();
    final route = _cameraRoute();
    replace ? _nav.pushReplacement(route) : _nav.push(route);
  }

  Route<void> _cameraRoute() => MaterialPageRoute(
        builder: (_) => CameraScreen(
          onDone: () => _nav.pushReplacement(_reviewRoute()),
          onCancel: () => ref.read(scanSessionProvider).pages.isEmpty
              ? _nav.pop()
              : _nav.pushReplacement(_reviewRoute()),
        ),
      );

  Route<void> _reviewRoute() => MaterialPageRoute(
        builder: (_) => ReviewScreen(
          onAddMore: () => _nav.pushReplacement(_cameraRoute()),
          onSaved: (o) => _nav.pushReplacement(MaterialPageRoute(
            builder: (_) => DoneScreen(
              outcome: o,
              onOpen: () => OpenFilex.open(o.path),
              onShare: () => _share(o.path),
              onScanAgain: () => startScan(replace: true),
              onHome: () => _nav.popUntil((r) => r.isFirst),
            ),
          )),
        ),
      );
}
