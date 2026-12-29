import 'dart:io';

import 'package:fastscan/app.dart';
import 'package:fastscan/storage/document_store.dart';
import 'package:fastscan/theme/app_theme.dart';
import 'package:fastscan/ui/home_screen.dart';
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
    expect(find.byKey(const Key('appLogo')), findsOneWidget);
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

  group('document actions', () {
    late Directory base;
    late DocumentStore store;
    late List<String> opened, shared;

    Future<void> pumpHome(WidgetTester t, List<(String, int)> files) async {
      base = Directory.systemTemp.createTempSync('fastscan_home_');
      addTearDown(() => base.deleteSync(recursive: true));
      store = DocumentStore(baseDir: () async => base);
      final dir = await store.scansDir();
      var m = DateTime(2026, 12, 28, 9);
      for (final (name, n) in files) {
        File('${dir.path}/$name')
          ..writeAsBytesSync(List.filled(n, 1))
          ..setLastModifiedSync(m = m.subtract(const Duration(hours: 1)));
      }
      opened = [];
      shared = [];
      await t.pumpWidget(ProviderScope(
        overrides: [documentStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: HomeScreen(onOpen: (d) => opened.add(d.name), onShare: (d) => shared.add(d.name)),
        ),
      ));
      await t.pumpAndSettle();
    }

    Future<void> more(WidgetTester t, String name) async {
      await t.tap(find.descendant(of: find.widgetWithText(Card, name), matching: find.byIcon(Icons.more_vert)));
      await t.pumpAndSettle();
    }

    List<String> names() => base.listSync(recursive: true).whereType<File>().map((f) => f.path.split('/').last).toList()
      ..sort();

    testWidgets('summary shows count and total size', (t) async {
      await pumpHome(t, [('a.pdf', 1400000), ('b.pdf', 900000)]);
      expect(find.text('2 dokumen · 2,3 MB di HP'), findsOneWidget);
    });

    testWidgets('tap opens; menu Bagikan shares', (t) async {
      await pumpHome(t, [('a.pdf', 10)]);
      await t.tap(find.text('a.pdf'));
      expect(opened, ['a.pdf']);
      await more(t, 'a.pdf');
      await t.tap(find.text('Bagikan'));
      await t.pumpAndSettle();
      expect(shared, ['a.pdf']);
    });

    testWidgets('Hapus asks for confirmation; Batal keeps, Hapus deletes', (t) async {
      await pumpHome(t, [('a.pdf', 10), ('b.pdf', 10)]);
      await more(t, 'a.pdf');
      await t.tap(find.text('Hapus'));
      await t.pumpAndSettle();
      expect(find.text('Hapus dokumen?'), findsOneWidget);
      await t.tap(find.text('Batal'));
      await t.pumpAndSettle();
      expect(names(), ['a.pdf', 'b.pdf']);
      await more(t, 'a.pdf');
      await t.tap(find.text('Hapus'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Hapus'));
      await t.pumpAndSettle();
      expect(names(), ['b.pdf']);
      expect(find.text('a.pdf'), findsNothing);
      expect(find.text('Dokumen dihapus'), findsOneWidget);
    });

    testWidgets('Ganti nama renames; duplicate name shows error', (t) async {
      await pumpHome(t, [('a.pdf', 10), ('b.pdf', 10)]);
      await more(t, 'a.pdf');
      await t.tap(find.text('Ganti nama'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'b');
      await t.tap(find.text('Simpan'));
      await t.pumpAndSettle();
      expect(find.text('Nama sudah dipakai dokumen lain'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Ujian Algoritma');
      await t.tap(find.text('Simpan'));
      await t.pumpAndSettle();
      expect(names(), ['Ujian Algoritma.pdf', 'b.pdf']);
      expect(find.text('Ujian Algoritma.pdf'), findsOneWidget);
    });

    testWidgets('long press selects; Semua + Hapus deletes all after confirm', (t) async {
      await pumpHome(t, [('a.pdf', 10), ('b.pdf', 10), ('c.jpg', 10)]);
      await t.longPress(find.text('a.pdf'));
      await t.pumpAndSettle();
      expect(find.text('1 dipilih'), findsOneWidget);
      await t.tap(find.text('b.pdf')); // di mode pilih: ketuk = centang, bukan buka
      await t.pumpAndSettle();
      expect(find.text('2 dipilih'), findsOneWidget);
      expect(opened, isEmpty);
      await t.tap(find.text('Semua'));
      await t.pumpAndSettle();
      expect(find.text('3 dipilih'), findsOneWidget);
      await t.tap(find.byKey(const Key('selDelete')));
      await t.pumpAndSettle();
      expect(find.text('Hapus 3 dokumen?'), findsOneWidget);
      await t.tap(find.widgetWithText(FilledButton, 'Hapus'));
      await t.pumpAndSettle();
      expect(names(), isEmpty);
      expect(find.text('Belum ada dokumen.'), findsOneWidget);
    });

    testWidgets('selection mode can be cancelled with ✕', (t) async {
      await pumpHome(t, [('a.pdf', 10)]);
      await t.longPress(find.text('a.pdf'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('selCancel')));
      await t.pumpAndSettle();
      expect(find.text('1 dipilih'), findsNothing);
      expect(find.text('FastScan'), findsOneWidget);
    });
  });
}
