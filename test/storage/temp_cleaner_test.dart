import 'dart:io';

import 'package:fastscan/storage/temp_cleaner.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('cleanTempOnStart empties the session folder and stray camera photos, keeps the rest', () {
    final tmp = Directory.systemTemp.createTempSync('fastscan_tmp_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final session = Directory('${tmp.path}/session')..createSync();
    File('${session.path}/page_1.jpg').writeAsBytesSync(List.filled(1000, 1));
    File('${session.path}/stitch_1.jpg').writeAsBytesSync(List.filled(1000, 1));
    File('${tmp.path}/CAP123.jpg').writeAsBytesSync(List.filled(500, 1)); // foto kamera mentah
    final keepDir = Directory('${tmp.path}/share_plus')..createSync();
    final keep = File('${keepDir.path}/x.pdf')..writeAsBytesSync([1]);
    final note = File('${tmp.path}/notes.txt')..writeAsStringSync('x');

    final freed = cleanTempOnStart(tmp, session);

    expect(session.existsSync(), isTrue);
    expect(session.listSync(), isEmpty);
    expect(File('${tmp.path}/CAP123.jpg').existsSync(), isFalse);
    expect(keep.existsSync(), isTrue);
    expect(note.existsSync(), isTrue);
    expect(freed, 2500);
  });

  test('missing folders are not an error', () {
    final tmp = Directory.systemTemp.createTempSync('fastscan_tmp_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    expect(cleanTempOnStart(tmp, Directory('${tmp.path}/nope')), 0);
  });
}
