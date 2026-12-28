import 'dart:math' as math;

import 'package:fastscan/scan/stitcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

/// Halaman sintetis mirip dokumen: tekstur halus + baris tulisan acak.
cv.Mat syntheticPage({int w = 2400, int h = 3400, int seed = 1}) {
  final rnd = math.Random(seed);
  var m = cv.Mat.zeros(h, w, cv.MatType.CV_8UC1);
  cv.randu(m, cv.Scalar.all(150), cv.Scalar.all(255));
  m = cv.gaussianBlur(m, (0, 0), 3);
  const words = ['bilangan', 'adalah', 'runtutan', 'jadi', '2+(3:4)', 'hasil', 'cara', 'sisa', 'bagi'];
  for (var y = 90; y < h - 40; y += 70) {
    var x = 60 + rnd.nextInt(80);
    while (x < w - 300) {
      final word = words[rnd.nextInt(words.length)];
      cv.putText(m, word, cv.Point(x, y), cv.FONT_HERSHEY_SCRIPT_SIMPLEX, 1.4 + rnd.nextDouble() * 0.5, cv.Scalar.all(30),
          thickness: 3);
      x += 60 + word.length * 34 + rnd.nextInt(60);
    }
  }
  return m;
}

/// Potongan baris [y0, y1) dari [page], lalu diberi perspektif kecil (sudut digeser
/// [jitter] px). Mengembalikan gambar potongan + homografi page→potongan.
(cv.Mat, List<double>) cut(cv.Mat page, int y0, int y1, {double jitter = 30, int seed = 0}) {
  final rnd = math.Random(seed);
  final w = page.cols.toDouble(), h = (y1 - y0).toDouble();
  double j() => (rnd.nextDouble() * 2 - 1) * jitter;
  final src = [cv.Point2f(0, 0), cv.Point2f(w, 0), cv.Point2f(w, h), cv.Point2f(0, h)];
  final dst = [
    cv.Point2f(j().abs(), j().abs()),
    cv.Point2f(w - j().abs(), j().abs()),
    cv.Point2f(w - j().abs(), h - j().abs()),
    cv.Point2f(j().abs(), h - j().abs()),
  ];
  final warp = cv.getPerspectiveTransform2f(cv.VecPoint2f.fromList(src), cv.VecPoint2f.fromList(dst));
  final strip = page.region(cv.Rect(0, y0, page.cols, y1 - y0));
  final piece = cv.warpPerspective(strip, warp, (page.cols, y1 - y0), borderValue: cv.Scalar.all(255));
  final shift = <double>[1, 0, 0, 0, 1, -y0.toDouble(), 0, 0, 1];
  return (piece, mat3Mul(mat3FromCv(warp), shift));
}

void main() {
  final page = syntheticPage();
  final rows = [(0, 1400), (950, 2350), (1900, 3400)]; // tumpang tindih ±32%
  final cuts = [for (var i = 0; i < rows.length; i++) cut(page, rows[i].$1, rows[i].$2, seed: i)];

  test('three overlapping pieces register to the middle piece within 3 px', () {
    final r = registerPieces([for (final c in cuts) c.$1]);
    expect(r.fail, isNull);
    expect(r.homs, hasLength(3));
    expect(r.inliers, everyElement(greaterThanOrEqualTo(kMinInliers)));
    for (final i in [0, 2]) {
      // kebenaran: potongan i → halaman → potongan tengah
      final truth = mat3Mul(cuts[1].$2, mat3Inv(cuts[i].$2));
      final w = cuts[i].$1.cols.toDouble(), h = cuts[i].$1.rows.toDouble();
      final corners = [(0.0, 0.0), (w, 0.0), (w, h), (0.0, h)];
      final est = projectPts(r.homs![i], corners), want = projectPts(truth, corners);
      for (var k = 0; k < 4; k++) {
        final d = math.sqrt(math.pow(est[k].$1 - want[k].$1, 2) + math.pow(est[k].$2 - want[k].$2, 2));
        expect(d, lessThan(3), reason: 'potongan $i sudut $k meleset ${d.toStringAsFixed(1)} px');
      }
    }
  });

  test('an unrelated third piece fails pair 2–3 with too few inliers', () {
    final other = syntheticPage(seed: 99).region(cv.Rect(0, 0, 2400, 1500));
    final r = registerPieces([cuts[0].$1, cuts[1].$1, other]);
    expect(r.homs, isNull);
    expect(r.fail, isNotNull);
    expect((r.fail!.pairA, r.fail!.pairB), (2, 3));
    expect(r.fail!.inliers, lessThan(kMinInliers));
  });

  test('pieces with a gap (no overlap) fail instead of producing a page', () {
    final a = cut(page, 0, 1400).$1, b = cut(page, 1500, 2900, seed: 1).$1;
    final r = registerPieces([a, b]);
    expect(r.homs, isNull);
    expect((r.fail!.pairA, r.fail!.pairB), (1, 2));
  });

  test('a single piece is rejected (needs at least 2)', () {
    final r = registerPieces([cuts[0].$1]);
    expect(r.homs, isNull);
    expect(r.fail!.reason, contains('2'));
  });

  test('real pieces from the spike (handwritten folio) register with ≥100 inliers each', () {
    final gray = [
      for (final p in ['p0', 'p1', 'p2']) cv.imread('test/fixtures/presisi/$p.jpg', flags: cv.IMREAD_GRAYSCALE),
    ];
    final r = registerPieces(gray);
    expect(r.fail, isNull, reason: r.fail?.reason);
    expect(r.inliers, everyElement(greaterThanOrEqualTo(kMinInliers)));
  });
}
