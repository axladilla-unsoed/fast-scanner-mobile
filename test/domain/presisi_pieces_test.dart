import 'dart:io';

import 'package:fastscan/domain/presisi_pieces.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fastscan_pieces_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String file(String n) => (File('${dir.path}/$n.jpg')..writeAsBytesSync([1, 2, 3])).path;

  test('canStitch from 2 pieces, no upper limit', () {
    final p = PresisiPieces();
    expect(p.canStitch, isFalse);
    p.add(file('a'));
    expect(p.canStitch, isFalse);
    p.add(file('b'));
    expect(p.canStitch, isTrue);
    for (final n in ['c', 'd', 'e', 'f', 'g']) {
      p.add(file(n));
    }
    expect(p.count, 7);
    expect(p.canStitch, isTrue);
  });

  test('removeLast deletes only the last file', () {
    final p = PresisiPieces()
      ..add(file('a'))
      ..add(file('b'));
    final gone = p.removeLast();
    expect(gone, endsWith('b.jpg'));
    expect(File(gone!).existsSync(), isFalse);
    expect(File(p.paths.single).existsSync(), isTrue);
    expect(PresisiPieces().removeLast(), isNull);
  });

  test('discardAll deletes files and empties', () {
    final a = file('a'), b = file('b');
    final p = PresisiPieces()
      ..add(a)
      ..add(b)
      ..discardAll();
    expect(p.count, 0);
    expect(File(a).existsSync() || File(b).existsSync(), isFalse);
  });

  test('paths is read-only', () {
    final p = PresisiPieces()..add(file('a'));
    expect(() => p.paths.add('x'), throwsUnsupportedError);
  });

  test('replaceAt swaps one piece in place and deletes the old file', () {
    final a = file('a'), b = file('b'), c = file('c'), n = file('n');
    final p = PresisiPieces()
      ..add(a)
      ..add(b)
      ..add(c);
    p.replaceAt(1, n);
    expect(p.paths, [a, n, c]);
    expect(File(b).existsSync(), isFalse);
  });
}
