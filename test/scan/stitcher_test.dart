import 'dart:io';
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

/// Foto asli (lembar jawaban) tidak ikut repo publik; tes yang memakainya dilewati bila tidak ada.
const _realDir = 'test/fixtures/presisi';
final _skipReal =
    File('$_realDir/p0.jpg').existsSync() ? false : 'foto asli tidak ada di $_realDir (privat, tidak ikut repo)';

final _skipReceipt =
    File('test/fixtures/private/receipt_p0.png').existsSync() ? false : 'foto struk privat tidak ada';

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
    expect(r.fail!.kind, StitchFailKind.overlap);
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

  test('real pieces from the spike (handwritten folio) register with ≥kMinInliers each', skip: _skipReal, () {
    final gray = [
      for (final p in ['p0', 'p1', 'p2']) cv.imread('test/fixtures/presisi/$p.jpg', flags: cv.IMREAD_GRAYSCALE),
    ];
    final r = registerPieces(gray);
    expect(r.fail, isNull, reason: r.fail?.reason);
    expect(r.inliers, everyElement(greaterThanOrEqualTo(kMinInliers)));
  });

  // ---------- Task 2: komposisi ----------
  cv.Mat color(cv.Mat g) => cv.cvtColor(g, cv.COLOR_GRAY2BGR);

  /// Hasil jahitan dikembalikan ke koordinat halaman asli, dibandingkan per pita 170 px:
  /// `.tone` = |rerata hasil − rerata asli| (undakan nada), `.abs` = rerata |selisih| (salah tempat kasar;
  /// pergeseran sub-piksel pada tepi huruf sudah memberi ±3–8, salah tempat memberi > 40).
  ({List<double> tone, List<double> abs}) bands(cv.Mat stitched, Mat3 canvasFromRef, Mat3 pageToRef) {
    final pageFromCanvas = mat3Inv(mat3Mul(canvasFromRef, pageToRef));
    final m = cv.Mat.fromList(3, 3, cv.MatType.CV_64FC1, pageFromCanvas);
    final back = cv.warpPerspective(cv.cvtColor(stitched, cv.COLOR_BGR2GRAY), m, (page.cols, page.rows),
        borderValue: cv.Scalar.all(0));
    final diff = cv.absDiff(back, page);
    final rs = [for (var y = 40; y + 170 < page.rows - 40; y += 170) cv.Rect(120, y, page.cols - 240, 170)];
    return (
      tone: [for (final r in rs) (cv.mean(back.region(r)).val1 - cv.mean(page.region(r)).val1).abs()],
      abs: [for (final r in rs) cv.mean(diff.region(r)).val1],
    );
  }

  String fmt(List<double> v) => v.map((e) => e.toStringAsFixed(1)).join(' ');

  test('a 20% darker piece is tone-matched: no band steps more than 4 levels', () {
    final pieces = [for (final c in cuts) color(c.$1)];
    pieces[2] = pieces[2].convertTo(cv.MatType.CV_8UC3, alpha: 0.8);
    final gray = [for (final c in cuts) c.$1];
    gray[2] = gray[2].convertTo(cv.MatType.CV_8UC1, alpha: 0.8);
    final r = registerPieces(gray);
    final out = composePieces(pieces, r.homs!);
    final b = bands(out.image, out.canvasFromRef, cuts[1].$2);
    expect(b.tone, everyElement(lessThan(4)), reason: fmt(b.tone));
    expect(b.abs, everyElement(lessThan(12)), reason: fmt(b.abs));
  });

  test('pieces in reverse order still stitch to the same page (rotated 180°)', () {
    final rev = [cuts[2], cuts[1], cuts[0]];
    final r = registerPieces([for (final c in rev) c.$1]);
    final out = composePieces([for (final c in rev) color(c.$1)], r.homs!);
    final fwd = composePieces([for (final c in cuts) color(c.$1)], registerPieces([for (final c in cuts) c.$1]).homs!);
    expect((out.image.rows - fwd.image.rows).abs() / fwd.image.rows, lessThan(0.01));
    expect((out.image.cols - fwd.image.cols).abs() / fwd.image.cols, lessThan(0.01));
    final b = bands(out.image, out.canvasFromRef, cuts[1].$2);
    expect(b.abs, everyElement(lessThan(12)), reason: fmt(b.abs));
    expect(b.tone, everyElement(lessThan(4)), reason: fmt(b.tone));
  });

  test('four long pieces: canvas long edge capped at kStitchLongEdge (7000)', () {
    final tall = syntheticPage(w: 4000, h: 9600, seed: 5);
    final starts = [0, 2200, 4400, 6600];
    final cs = [for (var i = 0; i < 4; i++) cut(tall, starts[i], starts[i] + 3000, seed: i)];
    final r = registerPieces([for (final c in cs) c.$1]);
    expect(r.fail, isNull, reason: r.fail?.reason);
    final out = composePieces([for (final c in cs) color(c.$1)], r.homs!);
    final long = math.max(out.image.cols, out.image.rows);
    expect(long, lessThanOrEqualTo(kStitchLongEdge));
    expect(long, greaterThan(6500));
  });

  test('six pieces (long page) stitch; canvas still capped at kStitchLongEdge', () {
    final tall = syntheticPage(w: 2400, h: 7800, seed: 7);
    final cs = [for (var i = 0; i < 6; i++) cut(tall, i * 1200, i * 1200 + 1800, seed: i)];
    final r = registerPieces([for (final c in cs) c.$1]);
    expect(r.fail, isNull, reason: r.fail?.reason);
    final out = composePieces([for (final c in cs) color(c.$1)], r.homs!);
    expect(math.max(out.image.cols, out.image.rows), lessThanOrEqualTo(kStitchLongEdge));
    expect(out.image.rows, greaterThan(out.image.cols * 2));
  });

  test('real receipt (sparse text on a bag) stitches: pair 2–3 has ±93 inliers', skip: _skipReceipt, () async {
    final dir = Directory.systemTemp.createTempSync('fastscan_rc_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final r = await stitchPieces([for (final i in [0, 1, 2]) 'test/fixtures/private/receipt_p$i.png'], '${dir.path}/r.jpg');
    expect(r, isA<StitchOk>(), reason: r is StitchFail ? r.reason : null);
    final m = cv.imread((r as StitchOk).path);
    // potongan 1600×718 bertumpuk ke bawah (latar tas ikut, dibuang saat Atur tepi)
    expect(m.rows, greaterThan(718 * 1.5));
  });

  group('stitchPieces (files)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('fastscan_stitch_'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('spike pieces (sideways landscape shots) become one upright portrait page', skip: _skipReal, () async {
      final r = await stitchPieces(
          [for (final p in ['p0', 'p1', 'p2']) 'test/fixtures/presisi/$p.jpg'], '${dir.path}/page.jpg');
      expect(r, isA<StitchOk>());
      final m = cv.imread((r as StitchOk).path);
      expect(m.isEmpty, isFalse);
      expect(m.rows, greaterThan(m.cols)); // tegak
      expect(r.inliers, everyElement(greaterThanOrEqualTo(kMinInliers)));
    });

    test('an unrelated piece returns StitchFail and writes no file', () async {
      final a = '${dir.path}/a.jpg', b = '${dir.path}/b.jpg';
      cv.imwrite(a, color(cuts[0].$1));
      cv.imwrite(b, color(syntheticPage(seed: 42).region(cv.Rect(0, 0, 2400, 1400))));
      final r = await stitchPieces([a, b], '${dir.path}/page.jpg');
      expect(r, isA<StitchFail>());
      expect(File('${dir.path}/page.jpg').existsSync(), isFalse);
    });
  });

  // ---------- crash: SIGSEGV saat menjahit (Mat.data = view memori native) ----------
  test('matBytes returns an owned copy that survives disposing the Mat', () {
    final m = cv.Mat.zeros(64, 64, cv.MatType.CV_8UC1)..setTo(cv.Scalar.all(77));
    final b = matBytes(m);
    m.dispose();
    for (var i = 0; i < 20; i++) {
      cv.Mat.zeros(64, 64, cv.MatType.CV_8UC1).setTo(cv.Scalar.all(3)); // pakai ulang memori lama
    }
    expect(b.length, 64 * 64);
    expect(b.every((v) => v == 77), isTrue);
  });

  test('stitcher never reads Mat.data directly (views can dangle after GC → SIGSEGV)', () {
    final src = File('lib/scan/stitcher.dart').readAsStringSync();
    final direct = RegExp(r'\)\.data\b|\b(?!m\b)\w+\.data\b').allMatches(src.replaceAll('matBytes', ''));
    expect(direct.map((m) => m.group(0)).toList(), isEmpty);
  });

  test('an unreadable piece file fails as unreadable (no crash)', () async {
    final dir = Directory.systemTemp.createTempSync('fastscan_bad_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final ok = '${dir.path}/a.jpg', bad = '${dir.path}/b.jpg';
    cv.imwrite(ok, color(cuts[0].$1));
    File(bad).writeAsStringSync('bukan gambar');
    final r = await stitchPieces([ok, bad], '${dir.path}/o.jpg');
    expect(r, isA<StitchFail>());
    expect((r as StitchFail).kind, StitchFailKind.unreadable);
    expect(r.pairB, 2);
  });
}
