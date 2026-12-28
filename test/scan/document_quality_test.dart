import 'dart:io';
import 'dart:ui';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/scan/image_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../test_helpers.dart';

/// Statistik piksel pada kotak relatif (fx0..fx1, fy0..fy1) gambar 1 kanal.
({double mean, double darkFrac}) region(cv.Mat g, double fx0, double fy0, double fx1, double fy1, {int dark = 160}) {
  final x0 = (g.cols * fx0).round(), x1 = (g.cols * fx1).round();
  final y0 = (g.rows * fy0).round(), y1 = (g.rows * fy1).round();
  final d = g.data;
  var sum = 0, n = 0, dk = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final v = d[y * g.cols + x];
      sum += v;
      n++;
      if (v < dark) dk++;
    }
  }
  return (mean: sum / n, darkFrac: dk / n);
}

void main() {
  late Directory dir;
  late cv.Mat out;
  final truth = Quad.ordered(syntheticCorners());

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('fastscan_q_');
    // seperti foto kamera: noise sensor kuat + kompresi JPEG
    final raw = '${dir.path}/real.jpg';
    cv.imwrite(raw, realisticDoc(noise: 14), params: cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, 85]));
    final p = await processCapture(rawPath: raw, quad: truth, filter: PageFilter.document, outDir: dir.path);
    out = cv.imread(p, flags: cv.IMREAD_GRAYSCALE);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  test('blank paper has no salt noise (dark specks < 0.5%)', () {
    final top = region(out, 0.05, 0.015, 0.95, 0.05);
    final right = region(out, 0.92, 0.10, 0.96, 0.90);
    expect(top.darkFrac, lessThan(0.005), reason: 'margin atas');
    expect(right.darkFrac, lessThan(0.005), reason: 'margin kanan');
  });

  test('shadowed side of the paper becomes as white as the lit side', () {
    final left = region(out, 0.04, 0.015, 0.10, 0.05);
    final rightSide = region(out, 0.90, 0.015, 0.96, 0.05);
    expect(left.mean, greaterThan(235));
    expect(rightSide.mean, greaterThan(235));
  });

  test('text strokes stay dark and unbroken', () {
    // baris teks ke-7 (t = 7/15), 15%..60% lebar: tiap kolom harus punya piksel < 80
    final y0 = (out.rows * (7 / 15 - 0.012)).round(), y1 = (out.rows * (7 / 15 + 0.012)).round();
    final x0 = (out.cols * 0.15).round(), x1 = (out.cols * 0.60).round();
    final d = out.data;
    var solid = 0;
    for (var x = x0; x < x1; x++) {
      var mn = 255;
      for (var y = y0; y < y1; y++) {
        final v = d[y * out.cols + x];
        if (v < mn) mn = v;
      }
      if (mn < 80) solid++;
    }
    expect(solid / (x1 - x0), greaterThan(0.97));
  });

  test('quad slightly outside the paper leaves no dark band at the border', () async {
    final c = truth.pts.fold(Offset.zero, (a, p) => a + p) / 4;
    final loose = Quad.ordered(truth.pts.map((p) => c + (p - c) * 1.02).toList());
    final raw = '${dir.path}/real2.png';
    cv.imwrite(raw, realisticDoc(seed: 2));
    final p = await processCapture(rawPath: raw, quad: loose, filter: PageFilter.document, outDir: dir.path);
    final g = cv.imread(p, flags: cv.IMREAD_GRAYSCALE);
    for (final (name, r) in [
      ('kiri', region(g, 0, 0.1, 0.01, 0.9)),
      ('kanan', region(g, 0.99, 0.1, 1, 0.9)),
      ('atas', region(g, 0.1, 0, 0.9, 0.006)),
      ('bawah', region(g, 0.1, 0.994, 0.9, 1)),
    ]) {
      expect(r.mean, greaterThan(200), reason: 'tepi $name');
    }
  });
}
