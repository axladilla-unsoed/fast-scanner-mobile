import 'package:fastscan/app.dart';
import 'package:fastscan/storage/document_store.dart';
import 'package:fastscan/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('home empty shows hint and Scan button', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [documentListProvider.overrideWith((_) async => <SavedDoc>[])],
      child: const FastScanApp(),
    ));
    await t.pumpAndSettle();
    expect(find.text('FastScan'), findsOneWidget);
    expect(find.text('Belum ada dokumen.'), findsOneWidget);
    expect(find.widgetWithText(FloatingActionButton, 'Scan'), findsOneWidget);
  });

  testWidgets('home lists saved documents newest first with page count', (t) async {
    final docs = [
      SavedDoc(path: '/x/scan_20261228_090507.pdf', pages: 3, bytes: 1400000, created: DateTime(2026, 12, 28, 9, 5)),
      SavedDoc(path: '/x/scan_20261224_083015.pdf', pages: 1, bytes: 400000, created: DateTime(2026, 12, 24, 8, 30)),
    ];
    await t.pumpWidget(ProviderScope(
      overrides: [documentListProvider.overrideWith((_) async => docs)],
      child: const FastScanApp(),
    ));
    await t.pumpAndSettle();
    expect(find.text('scan_20261228_090507.pdf'), findsOneWidget);
    expect(find.textContaining('3 hlm'), findsOneWidget);
    expect(find.textContaining('1,4 MB'), findsOneWidget);
    expect(find.text('Belum ada dokumen.'), findsNothing);
  });

  test('theme is bright with blue accent', () {
    final th = buildAppTheme();
    expect(th.brightness, Brightness.light);
    expect(th.colorScheme.primary, const Color(0xFF1677FF));
    expect(th.scaffoldBackgroundColor, AppColors.bg);
  });

  test('formatBytes uses Indonesian decimal comma', () {
    expect(formatBytes(1400000), '1,4 MB');
    expect(formatBytes(400000), '400 KB');
  });
}
