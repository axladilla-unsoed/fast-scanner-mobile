import 'dart:io';

import 'package:fastscan/domain/presisi_pieces.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fastscan_pieces_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String file(String n) => (File('${dir.path}/$n.jpg')..writeAsBytesSync([1, 2, 3])).path;

  test('canStitch from 2 pieces, isFull at 4', () {
    final p = PresisiPieces();
    expect(p.canStitch, isFalse);
    p.add(file('a'));
    expect(p.canStitch, isFalse);
    p.add(file('b'));
    expect(p.canStitch, isTrue);
    expect(p.isFull, isFalse);
    p
      ..add(file('c'))
      ..add(file('d'));
    expect(p.isFull, isTrue);
    expect(p.count, 4);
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
}
