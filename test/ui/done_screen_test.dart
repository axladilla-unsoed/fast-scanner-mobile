import 'package:fastscan/domain/paper_size.dart';
import 'package:fastscan/storage/document_saver.dart';
import 'package:fastscan/theme/app_theme.dart';
import 'package:fastscan/ui/done_screen.dart';
import 'package:fastscan/ui/save_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<List<String>> pump(WidgetTester t, SaveOutcome o) async {
    final taps = <String>[];
    await t.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: DoneScreen(
        outcome: o,
        onOpen: () => taps.add('open'),
        onShare: () => taps.add('share'),
        onScanAgain: () => taps.add('again'),
        onHome: () => taps.add('home'),
      ),
    ));
    return taps;
  }

  testWidgets('shows file name, paper size, total time under target', (t) async {
    await pump(
        t,
        const SaveOutcome(
            path: '/d/scans/scan_20261228_090507.pdf',
            format: ExportFormat.pdf,
            paper: PaperSize.f4,
            pages: 3,
            bytes: 900000,
            dpi: 300,
            elapsed: Duration(milliseconds: 8240)));
    expect(find.text('Tersimpan'), findsOneWidget);
    expect(find.text('scan_20261228_090507.pdf · F4 · 300 DPI'), findsOneWidget);
    expect(find.textContaining('8,2 dtk'), findsOneWidget);
    expect(find.textContaining('di bawah target 15 dtk'), findsOneWidget);
  });

  testWidgets('warns when over 15 s and hides paper for JPG', (t) async {
    await pump(
        t,
        const SaveOutcome(
            path: '/d/scans/x_hal1.jpg',
            format: ExportFormat.jpg,
            paper: null,
            pages: 2,
            bytes: 500000,
            dpi: 200,
            elapsed: Duration(seconds: 21)));
    expect(find.text('x_hal1.jpg (+1 file) · 200 DPI'), findsOneWidget);
    expect(find.textContaining('di atas target 15 dtk'), findsOneWidget);
  });

  testWidgets('buttons call their callbacks', (t) async {
    final taps = await pump(
        t,
        const SaveOutcome(
            path: '/a.pdf', format: ExportFormat.pdf, paper: PaperSize.a4, pages: 1, bytes: 1, dpi: 200, elapsed: null));
    for (final label in ['Buka', 'Bagikan', 'Scan lagi', 'Ke daftar dokumen']) {
      await t.tap(find.text(label));
    }
    expect(taps, ['open', 'share', 'again', 'home']);
  });
}
