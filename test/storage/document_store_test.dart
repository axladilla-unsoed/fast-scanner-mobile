import 'dart:io';

import 'package:fastscan/storage/document_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory base;
  late DocumentStore store;
  setUp(() {
    base = Directory.systemTemp.createTempSync('fastscan_docs_');
    store = DocumentStore(baseDir: () async => base);
  });
  tearDown(() => base.deleteSync(recursive: true));

  Future<File> doc(String name, [int n = 10]) async =>
      File('${(await store.scansDir()).path}/$name')..writeAsBytesSync(List.filled(n, 1));

  test('delete removes the given files only', () async {
    final a = await doc('a.pdf'), b = await doc('b.jpg'), c = await doc('c.pdf');
    final list = await store.list();
    await store.delete(list.where((d) => d.name != 'c.pdf').toList());
    expect(a.existsSync() || b.existsSync(), isFalse);
    expect(c.existsSync(), isTrue);
    expect((await store.list()).map((d) => d.name), ['c.pdf']);
  });

  test('rename keeps the extension and returns the new doc', () async {
    await doc('scan_1.pdf');
    final d = (await store.list()).single;
    final r = await store.rename(d, '  Ujian Algoritma  ');
    expect(r.name, 'Ujian Algoritma.pdf');
    expect(File(r.path).existsSync(), isTrue);
    expect(File(d.path).existsSync(), isFalse);
  });

  test('rename replaces characters not allowed in file names', () async {
    await doc('x.jpg');
    final r = await store.rename((await store.list()).single, 'a/b:c?');
    expect(r.name, 'a_b_c_.jpg');
  });

  test('rename rejects empty and duplicate names; same name is a no-op', () async {
    await doc('a.pdf');
    await doc('b.pdf');
    final a = (await store.list()).firstWhere((d) => d.name == 'a.pdf');
    expect(() => store.rename(a, '   '), throwsA(isA<RenameError>().having((e) => e.message, 'msg', 'Nama tidak boleh kosong')));
    expect(() => store.rename(a, 'b'),
        throwsA(isA<RenameError>().having((e) => e.message, 'msg', 'Nama sudah dipakai dokumen lain')));
    expect((await store.rename(a, 'a')).path, a.path);
  });

  test('totalBytes sums document sizes', () {
    final docs = [
      SavedDoc(path: '/x/a.pdf', pages: 1, bytes: 1400000, created: DateTime(2026)),
      SavedDoc(path: '/x/b.pdf', pages: 1, bytes: 900000, created: DateTime(2026)),
    ];
    expect(totalBytes(docs), 2300000);
  });
}
