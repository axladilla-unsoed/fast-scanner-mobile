import 'dart:io';
import 'dart:ui';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/domain/scan_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _q = Quad.ordered(const [Offset(0, 0), Offset(10, 0), Offset(10, 10), Offset(0, 10)]);
ScanPage _p(String id) => ScanPage(id: id, rawPath: '/r/$id.jpg', processedPath: '/p/$id.jpg', quad: _q);

void main() {
  late ProviderContainer c;
  ScanSessionNotifier n() => c.read(scanSessionProvider.notifier);
  List<String> ids() => c.read(scanSessionProvider).pages.map((p) => p.id).toList();

  setUp(() {
    c = ProviderContainer();
    for (final id in ['a', 'b', 'c']) {
      n().add(_p(id));
    }
  });
  tearDown(() => c.dispose());

  test('add keeps capture order', () => expect(ids(), ['a', 'b', 'c']));

  test('reorder moves page 0 to index 2', () {
    n().reorder(0, 2);
    expect(ids(), ['b', 'c', 'a']);
  });

  test('reorder moves page 2 to index 0', () {
    n().reorder(2, 0);
    expect(ids(), ['c', 'a', 'b']);
  });

  test('rotate cycles 0→90→180→270→0', () {
    final seen = <int>[];
    for (var i = 0; i < 4; i++) {
      n().rotate('b');
      seen.add(c.read(scanSessionProvider).pages[1].rotation);
    }
    expect(seen, [90, 180, 270, 0]);
  });

  test('remove deletes by id and keeps order', () {
    n().remove('b');
    expect(ids(), ['a', 'c']);
  });

  test('setQuad replaces quad of one page only', () {
    final q2 = Quad.ordered(const [Offset(1, 1), Offset(9, 1), Offset(9, 9), Offset(1, 9)]);
    n().setQuad('a', q2);
    expect(c.read(scanSessionProvider).pages[0].quad, q2);
    expect(c.read(scanSessionProvider).pages[1].quad, _q);
  });

  test('default filter is document', () {
    expect(c.read(scanSessionProvider).filter, PageFilter.document);
  });

  test('setFilter changes filter', () {
    n().setFilter(PageFilter.grayscale);
    expect(c.read(scanSessionProvider).filter, PageFilter.grayscale);
  });

  test('reset clears pages and restores default filter', () {
    n().setFilter(PageFilter.original);
    n().reset();
    expect(c.read(scanSessionProvider).pages, isEmpty);
    expect(c.read(scanSessionProvider).filter, PageFilter.document);
  });

  test('reset deletes the files of pages that were never saved', () {
    final dir = Directory.systemTemp.createTempSync('fastscan_reset_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final raw = File('${dir.path}/raw.jpg')..writeAsBytesSync([1]);
    final pro = File('${dir.path}/pro.jpg')..writeAsBytesSync([1]);
    c.read(scanSessionProvider.notifier).add(ScanPage(id: 'x', rawPath: raw.path, processedPath: pro.path, quad: _q));
    c.read(scanSessionProvider.notifier).reset();
    expect(c.read(scanSessionProvider).pages, isEmpty);
    expect(raw.existsSync() || pro.existsSync(), isFalse);
  });
}
