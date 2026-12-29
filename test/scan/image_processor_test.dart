import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/scan/image_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../test_helpers.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fastscan_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String writeRaw(cv.Mat m, [String name = 'raw.jpg']) {
    final p = '${dir.path}/$name';
    cv.imwrite(p, m);
    return p;
  }

  test('warp output is upright rectangle with aspect ≈ 210/297 ±5%', () async {
    final raw = writeRaw(syntheticDoc());
    final out = await processCapture(rawPath: raw, quad: null, filter: PageFilter.original, outDir: dir.path);
    final m = cv.imread(out);
    expect(m.cols / m.rows, closeTo(210 / 297, 210 / 297 * 0.05));
  });

  test('uses given quad instead of detecting', () async {
    final raw = writeRaw(syntheticDoc());
    // quad persegi 400×400 di kiri atas
    final q = Quad.ordered(const [Offset(10, 10), Offset(410, 10), Offset(410, 410), Offset(10, 410)]);
    final out = await processCapture(rawPath: raw, quad: q, filter: PageFilter.original, outDir: dir.path);
    final m = cv.imread(out);
    expect(m.cols, closeTo(m.rows, 2));
  });

  test('falls back to whole photo when no document is found', () async {
    final raw = writeRaw(cv.Mat.zeros(600, 800, cv.MatType.CV_8UC3)..setTo(cv.Scalar.all(120)));
    final out = await processCapture(rawPath: raw, quad: null, filter: PageFilter.original, outDir: dir.path);
    final m = cv.imread(out);
    expect(m.cols / m.rows, closeTo(800 / 600, 0.01));
  });

  test('bakes exif orientation', () async {
    final im = img.Image(width: 1600, height: 1200);
    img.fill(im, color: img.ColorRgb8(120, 120, 120));
    im.exif.imageIfd.orientation = 6; // tampil diputar 90° → potret
    final p = '${dir.path}/exif.jpg';
    File(p).writeAsBytesSync(img.encodeJpg(im));
    final out = await processCapture(rawPath: p, quad: null, filter: PageFilter.original, outDir: dir.path);
    final m = cv.imread(out);
    expect(m.cols, lessThan(m.rows));
  });

  test('page longer than kLongEdge (6500) is downscaled; a 12 MP photo page is kept', () async {
    expect(kLongEdge, 6500);
    final big = writeRaw(syntheticDoc(w: 14000, h: 10500)); // kertas ±7000 px → diperkecil
    final mb = cv.imread(await processCapture(rawPath: big, quad: null, filter: PageFilter.document, outDir: dir.path));
    expect(math.max(mb.cols, mb.rows), 6500);
    final raw = writeRaw(syntheticDoc(w: 8000, h: 6000)); // kertas ±4100 px → tidak diperkecil
    final m = cv.imread(await processCapture(rawPath: raw, quad: null, filter: PageFilter.document, outDir: dir.path));
    expect(math.max(m.cols, m.rows), greaterThan(3900));
  });

  test('document and grayscale filters write single-channel jpg; original keeps color', () async {
    final raw = writeRaw(syntheticDoc());
    for (final (f, ch) in [(PageFilter.document, 1), (PageFilter.grayscale, 1), (PageFilter.original, 3)]) {
      final out = await processCapture(rawPath: raw, quad: null, filter: f, outDir: dir.path);
      expect(cv.imread(out, flags: cv.IMREAD_UNCHANGED).channels, ch, reason: f.name);
    }
  });

  test('pickSharpest keeps the sharpest photo and deletes the others', () {
    final blur1 = writeRaw(syntheticDoc(blur: true), 'b1.jpg');
    final sharp = writeRaw(syntheticDoc(), 's.jpg');
    final blur2 = writeRaw(syntheticDoc(blur: true, rotDeg: 9), 'b2.jpg');
    expect(pickSharpest([blur1, sharp, blur2]), sharp);
    expect(File(sharp).existsSync(), isTrue);
    expect(File(blur1).existsSync() || File(blur2).existsSync(), isFalse);
  });

  test('pickSharpest with one photo returns it untouched', () {
    final only = writeRaw(syntheticDoc(), 'only.jpg');
    expect(pickSharpest([only]), only);
    expect(File(only).existsSync(), isTrue);
  });

  test('pickSharpest skips unreadable files', () {
    final ok = writeRaw(syntheticDoc(), 'ok.jpg');
    expect(pickSharpest(['${dir.path}/missing.jpg', ok]), ok);
  });

  test('each call writes a new file', () async {
    final raw = writeRaw(syntheticDoc());
    final a = await processCapture(rawPath: raw, quad: null, filter: PageFilter.document, outDir: dir.path);
    final b = await processCapture(rawPath: raw, quad: null, filter: PageFilter.grayscale, outDir: dir.path);
    expect(a, isNot(b));
    expect(File(a).existsSync() && File(b).existsSync(), isTrue);
  });

  test('auto crop finds the paper on a marble table (photo path uses color too)', () {
    final p = writeRaw(docOn(Backdrop.marble));
    final (w, h, q) = inspectPhoto(p);
    expect(q, isNotNull);
    expect(Quad.ordered(syntheticCorners()).shiftRatio(q!.scale(1280 / w, 960 / h)), lessThan(0.03));
  });
}
