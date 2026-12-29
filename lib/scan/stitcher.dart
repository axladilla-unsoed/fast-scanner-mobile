import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:opencv_dart/opencv_dart.dart' as cv;

import 'cv_util.dart';

export 'cv_util.dart' show matBytes;

/// Mode Presisi: jahit 2 potongan dekat atau lebih satu halaman jadi satu gambar.
/// Algoritma dari spike `spikes/stitching/stitch.py` (branch spike/stitching).

const int kDetectEdge = 1600; // fitur dicari di salinan sisi 1600 px
const double kLoweRatio = 0.75;
const double kRansacPx = 3.0;
/// Titik cocok minimum per sambungan. Data nyata: pasangan benar ≥ 93 (struk berisi jarang),
/// pasangan tak berhubungan yang lolos cek bentuk ≤ ±24 → 60 memberi jarak aman ke dua arah.
const int kMinInliers = 60;
const int kStitchLongEdge = 7000;
const double _kMinScale = 0.6, _kMaxScale = 1.6;

sealed class StitchResult {
  const StitchResult();
}

class StitchOk extends StitchResult {
  const StitchOk(this.path, this.inliers);
  final String path;
  final List<int> inliers;
}

/// Penyebab kegagalan, untuk pesan yang bisa dipahami pengguna.
enum StitchFailKind { overlap, shape, memory, unreadable, unknown }

/// [pairA]/[pairB]: nomor potongan (mulai 1) yang sambungannya gagal.
/// [reason]: detail teknis (hanya ditampilkan di "Detail" & log).
class StitchFail extends StitchResult {
  const StitchFail(this.pairA, this.pairB, this.inliers, this.reason, {this.kind = StitchFailKind.unknown});
  final int pairA, pairB, inliers;
  final String reason;
  final StitchFailKind kind;
}

/// Homografi 3×3 baris-mayor.
typedef Mat3 = List<double>;

/// [homs] memetakan tiap potongan ke potongan tengah (null bila gagal).
/// [inliers] per pasangan berurutan (potongan i ↔ i+1).
typedef Registration = ({List<Mat3>? homs, List<int> inliers, StitchFail? fail});

typedef _Feat = (List<(double, double)> pts, cv.Mat des);

_Feat _features(cv.Mat gray, cv.SIFT sift) {
  final s = math.min(1.0, kDetectEdge / math.max(gray.cols, gray.rows));
  final small = s < 1
      ? cv.resize(gray, ((gray.cols * s).round(), (gray.rows * s).round()), interpolation: cv.INTER_AREA)
      : gray;
  final (kp, des) = sift.detectAndCompute(small, cv.Mat.empty());
  return ([for (final k in kp) (k.x / s, k.y / s)], des);
}

/// Pasangan titik a→b lolos uji rasio Lowe.
(List<(double, double)>, List<(double, double)>) _match(_Feat a, _Feat b) {
  final src = <(double, double)>[], dst = <(double, double)>[];
  if (a.$2.isEmpty || b.$2.isEmpty || a.$1.length < 2 || b.$1.length < 2) return (src, dst);
  final knn = cv.BFMatcher.create(type: cv.NORM_L2).knnMatch(a.$2, b.$2, 2);
  for (final m in knn) {
    if (m.length < 2) continue;
    final x = m[0], y = m[1];
    if (x.distance < kLoweRatio * y.distance) {
      src.add(a.$1[x.queryIdx]);
      dst.add(b.$1[x.trainIdx]);
    }
  }
  return (src, dst);
}

cv.Mat _ptsMat(List<(double, double)> p) =>
    cv.Mat.fromVec(cv.VecPoint2f.fromList([for (final q in p) cv.Point2f(q.$1, q.$2)]));

/// Homografi src→dst + jumlah inlier; null bila tidak wajar untuk kertas datar.
(Mat3?, int, String) _homography(List<(double, double)> src, List<(double, double)> dst, int w, int h) {
  if (src.length < 8) return (null, src.length, 'titik cocok terlalu sedikit');
  final mask = cv.Mat.empty();
  final hm = cv.findHomography(_ptsMat(src), _ptsMat(dst),
      method: cv.USAC_MAGSAC, ransacReprojThreshold: kRansacPx, mask: mask, maxIters: 20000, confidence: 0.999);
  if (hm.isEmpty) return (null, 0, 'homografi tidak ditemukan');
  var n = 0;
  for (var i = 0; i < mask.rows; i++) {
    if (mask.at<int>(i, 0) != 0) n++;
  }
  final H = mat3FromCv(hm);
  if (n < kMinInliers) return (null, n, 'hanya $n titik cocok (butuh ≥$kMinInliers)');
  final sx = math.sqrt(H[0] * H[0] + H[3] * H[3]) / H[8].abs();
  final sy = math.sqrt(H[1] * H[1] + H[4] * H[4]) / H[8].abs();
  if (sx < _kMinScale || sx > _kMaxScale || sy < _kMinScale || sy > _kMaxScale) {
    return (null, n, 'skala tidak wajar (${sx.toStringAsFixed(2)}/${sy.toStringAsFixed(2)})');
  }
  final c = projectPts(H, [(0, 0), (w.toDouble(), 0), (w.toDouble(), h.toDouble()), (0, h.toDouble())]);
  if (!cv.isContourConvex2f(cv.VecPoint2f.fromList([for (final p in c) cv.Point2f(p.$1, p.$2)]))) {
    return (null, n, 'bentuk potongan tidak wajar');
  }
  return (H, n, '');
}

/// Cocokkan potongan berurutan (i ↔ i+1) dan rantai semuanya ke potongan tengah.
Registration registerPieces(List<cv.Mat> gray) {
  if (gray.length < 2) {
    return (homs: null, inliers: const <int>[], fail: const StitchFail(1, 1, 0, 'butuh minimal 2 potongan'));
  }
  final sift = cv.SIFT.create(nfeatures: 8000);
  final feats = [for (final g in gray) _features(g, sift)];
  final pair = <Mat3>[]; // pair[i]: potongan i → potongan i+1
  final inliers = <int>[];
  for (var i = 0; i + 1 < gray.length; i++) {
    final (src, dst) = _match(feats[i], feats[i + 1]);
    final (H, n, why) = _homography(src, dst, gray[i].cols, gray[i].rows);
    inliers.add(n);
    if (H == null) {
      final kind = why.contains('skala') || why.contains('bentuk') ? StitchFailKind.shape : StitchFailKind.overlap;
      return (homs: null, inliers: inliers, fail: StitchFail(i + 1, i + 2, n, why, kind: kind));
    }
    pair.add(H);
  }
  final ref = gray.length ~/ 2;
  final homs = <Mat3>[];
  for (var i = 0; i < gray.length; i++) {
    var H = mat3Identity();
    if (i < ref) {
      for (var j = i; j < ref; j++) {
        H = mat3Mul(pair[j], H);
      }
    } else {
      for (var j = i; j > ref; j--) {
        H = mat3Mul(mat3Inv(pair[j - 1]), H);
      }
    }
    homs.add(H);
  }
  return (homs: homs, inliers: inliers, fail: null);
}

// ---------- komposisi ----------

/// [canvasFromRef]: koordinat potongan tengah → koordinat [image].
typedef Composite = ({cv.Mat image, Mat3 canvasFromRef});

const _kSeamScale = 4; // jalur sambungan dicari di resolusi 1/4

cv.Mat _cvMat3(Mat3 m) => cv.Mat.fromList(3, 3, cv.MatType.CV_64FC1, m);

/// Tempel potongan berwarna [color] (sudah diregistrasi: [homs] → potongan tengah) ke satu kanvas.
/// Kanvas diputar sehingga potongan pertama di atas; tiap piksel diambil dari SATU potongan
/// (tanpa campur → tidak ada goresan ganda), sambungan lewat ruang kosong, nada disamakan.
@visibleForTesting
Composite composePieces(List<cv.Mat> color, List<Mat3> homs) =>
    _compose([for (final c in color) (c.cols, c.rows)], (i) => color[i], homs);

/// [sizes] (lebar, tinggi) tiap potongan; [load] membaca potongan berwarna saat dibutuhkan saja,
/// sehingga hanya satu foto penuh di memori pada satu waktu (jumlah potongan bebas).
Composite _compose(List<(int, int)> sizes, cv.Mat Function(int i) load, List<Mat3> homs) {
  final n = sizes.length;
  List<(double, double)> cornersOf(int i, Mat3 H) {
    final w = sizes[i].$1.toDouble(), h = sizes[i].$2.toDouble();
    return projectPts(H, [(0, 0), (w, 0), (w, h), (0, h)]);
  }

  (double, double) center(List<(double, double)> c) =>
      (c.fold(0.0, (s, p) => s + p.$1) / c.length, c.fold(0.0, (s, p) => s + p.$2) / c.length);

  // 1. putar supaya potongan pertama di atas dan urutan memanjang ke bawah
  final c0 = center(cornersOf(0, homs[0])), cN = center(cornersOf(n - 1, homs[n - 1]));
  final dx = cN.$1 - c0.$1, dy = cN.$2 - c0.$2;
  final Mat3 rot = dy.abs() >= dx.abs()
      ? (dy >= 0 ? mat3Identity() : <double>[-1, 0, 0, 0, -1, 0, 0, 0, 1])
      : (dx > 0 ? <double>[0, -1, 0, 1, 0, 0, 0, 0, 1] /* searah jarum jam */ : <double>[0, 1, 0, -1, 0, 0, 0, 0, 1]);

  // 2. geser ke kanvas + batasi ukuran
  final all = [for (var i = 0; i < n; i++) ...cornersOf(i, mat3Mul(rot, homs[i]))];
  final minX = all.map((p) => p.$1).reduce(math.min), minY = all.map((p) => p.$2).reduce(math.min);
  final maxX = all.map((p) => p.$1).reduce(math.max), maxY = all.map((p) => p.$2).reduce(math.max);
  final s = math.min(1.0, kStitchLongEdge / math.max(maxX - minX, maxY - minY));
  final Mat3 canvasFromRef = mat3Mul(<double>[s, 0, -minX * s, 0, s, -minY * s, 0, 0, 1], rot);
  final W = ((maxX - minX) * s).floor(), H = ((maxY - minY) * s).floor();

  // 3. urut atas → bawah
  final order = List.generate(n, (i) => i)
    ..sort((a, b) => center(cornersOf(a, mat3Mul(canvasFromRef, homs[a])))
        .$2
        .compareTo(center(cornersOf(b, mat3Mul(canvasFromRef, homs[b]))).$2));

  final out = cv.Mat.zeros(H, W, cv.MatType.CV_8UC3)..setTo(cv.Scalar.all(255));
  var have = cv.Mat.zeros(H, W, cv.MatType.CV_8UC1);
  final kernel = cv.getStructuringElement(cv.MORPH_RECT, (9, 9));
  for (final i in order) {
    final M = _cvMat3(mat3Mul(canvasFromRef, homs[i]));
    final src = load(i);
    var warped = cv.warpPerspective(src, M, (W, H), flags: cv.INTER_CUBIC, borderValue: cv.Scalar.all(255));
    final ones = cv.Mat.zeros(src.rows, src.cols, cv.MatType.CV_8UC1)..setTo(cv.Scalar.all(255));
    final m = cv.erode(cv.warpPerspective(ones, M, (W, H), flags: cv.INTER_NEAREST), kernel); // buang tepi interpolasi
    final ov = cv.bitwiseAND(have, m);
    var take = cv.bitwiseAND(m, cv.bitwiseNOT(have));
    if (cv.countNonZero(ov) > 0) {
      warped = _matchTone(warped, out, ov);
      take = cv.bitwiseOR(take, cv.bitwiseAND(ov, _belowSeam(out, warped, ov)));
    }
    warped.copyTo(out, mask: take);
    have = cv.bitwiseOR(have, m);
  }
  return (image: out, canvasFromRef: canvasFromRef);
}

/// Salinan 1/[_kSeamScale] (INTER_NEAREST untuk masker) sebagai byte kontinu.
cv.Mat _small(cv.Mat m, int interp) =>
    cv.resize(m, (m.cols ~/ _kSeamScale, m.rows ~/ _kSeamScale), interpolation: interp);

/// Samakan nada [piece] dengan [ref] di daerah [ov]. Beda eksposur kamera bersifat perkalian →
/// cukup penguatan dari persentil 50/95 (didominasi kertas); tinta (p5) terlalu peka terhadap
/// beda ketajaman antar potongan. Piksel jenuh (≥254, mis. tepi kosong) diabaikan.
cv.Mat _matchTone(cv.Mat piece, cv.Mat ref, cv.Mat ov) {
  final a = matBytes(_small(cv.cvtColor(piece, cv.COLOR_BGR2GRAY), cv.INTER_AREA));
  final b = matBytes(_small(cv.cvtColor(ref, cv.COLOR_BGR2GRAY), cv.INTER_AREA));
  final o = matBytes(_small(ov, cv.INTER_NEAREST));
  final va = <int>[], vb = <int>[];
  for (var k = 0; k < o.length; k++) {
    if (o[k] != 0 && a[k] < 254 && b[k] < 254) {
      va.add(a[k]);
      vb.add(b[k]);
    }
  }
  if (va.length < 50) return piece;
  va.sort();
  vb.sort();
  double pct(List<int> v, double q) => math.max(1, v[((v.length - 1) * q).round()]).toDouble();
  final gain = ((pct(vb, .5) / pct(va, .5) + pct(vb, .95) / pct(va, .95)) / 2).clamp(0.5, 2.0);
  if ((gain - 1).abs() < 0.005) return piece;
  return piece.convertTo(cv.MatType.CV_8UC3, alpha: gain);
}

/// Masker (ukuran kanvas) bagian di BAWAH jalur sambungan biaya minimum di daerah [ov].
/// Biaya = gelap(tinta) di kedua gambar + 2×selisihnya → jalur lewat ruang kosong yang cocok.
cv.Mat _belowSeam(cv.Mat upper, cv.Mat lower, cv.Mat ov) {
  final o = _small(ov, cv.INTER_NEAREST);
  final w = o.cols, h = o.rows;
  final od = matBytes(o);
  var x0 = w, x1 = -1, y0 = h, y1 = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (od[y * w + x] != 0) {
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
    }
  }
  final full = cv.Mat.zeros(ov.rows, ov.cols, cv.MatType.CV_8UC1);
  if (x1 < x0) return full;
  final bw = x1 - x0 + 1, bh = y1 - y0 + 1;
  cv.Mat blurGray(cv.Mat m) => cv.gaussianBlur(_small(cv.cvtColor(m, cv.COLOR_BGR2GRAY), cv.INTER_AREA), (0, 0), 1.5);
  final a = matBytes(blurGray(upper)), b = matBytes(blurGray(lower));

  // dynamic programming kiri → kanan, langkah ±1 baris
  final acc = Float64List(bw * bh);
  final back = Int8List(bw * bh);
  double cost(int x, int y) {
    final k = (y + y0) * w + (x + x0);
    if (od[k] == 0) return 1e7;
    final p = a[k], q = b[k];
    return (255 - p) + (255 - q) + 2.0 * (p - q).abs();
  }

  for (var y = 0; y < bh; y++) {
    acc[y * bw] = cost(0, y);
  }
  for (var x = 1; x < bw; x++) {
    for (var y = 0; y < bh; y++) {
      var best = acc[y * bw + x - 1], step = 0;
      if (y > 0 && acc[(y - 1) * bw + x - 1] < best) {
        best = acc[(y - 1) * bw + x - 1];
        step = -1;
      }
      if (y + 1 < bh && acc[(y + 1) * bw + x - 1] < best) {
        best = acc[(y + 1) * bw + x - 1];
        step = 1;
      }
      acc[y * bw + x] = best + cost(x, y);
      back[y * bw + x] = step;
    }
  }
  final path = Int32List(bw);
  var yb = 0;
  for (var y = 1; y < bh; y++) {
    if (acc[y * bw + bw - 1] < acc[yb * bw + bw - 1]) yb = y;
  }
  path[bw - 1] = yb;
  for (var x = bw - 1; x > 0; x--) {
    path[x - 1] = path[x] + back[path[x] * bw + x];
  }

  // masker kecil (di bawah jalur = 255) → perbesar ke kotak penuh
  final small = Uint8List(bw * bh);
  for (var x = 0; x < bw; x++) {
    for (var y = path[x] + 1; y < bh; y++) {
      small[y * bw + x] = 255;
    }
  }
  final fx0 = x0 * _kSeamScale, fy0 = y0 * _kSeamScale;
  final fw = math.min(bw * _kSeamScale, ov.cols - fx0), fh = math.min(bh * _kSeamScale, ov.rows - fy0);
  final big = cv.resize(cv.Mat.fromList(bh, bw, cv.MatType.CV_8UC1, small), (fw, fh), interpolation: cv.INTER_NEAREST);
  // semua yang di bawah kotak juga milik potongan bawah
  if (fy0 + fh < ov.rows) {
    full.region(cv.Rect(0, fy0 + fh, ov.cols, ov.rows - fy0 - fh)).setTo(cv.Scalar.all(255));
  }
  big.copyTo(full.region(cv.Rect(fx0, fy0, fw, fh)));
  return full;
}

/// Jahit berkas potongan [paths] (urutan jepret) → JPEG di [outPath].
Future<StitchResult> stitchPieces(List<String> paths, String outPath) async {
  // abu-abu untuk pencocokan; warna dibaca ulang satu per satu saat menempel (hemat memori)
  final sw = Stopwatch()..start();
  final gray = <cv.Mat>[];
  for (var i = 0; i < paths.length; i++) {
    final g = cv.imread(paths[i], flags: cv.IMREAD_GRAYSCALE); // EXIF diterapkan
    if (g.isEmpty) {
      return StitchFail(i + 1, i + 1, 0, 'foto potongan ${i + 1} tidak bisa dibaca', kind: StitchFailKind.unreadable);
    }
    gray.add(g);
  }
  final tRead = sw.elapsedMilliseconds;
  final reg = registerPieces(gray);
  final tReg = sw.elapsedMilliseconds;
  if (reg.fail != null) {
    final f = reg.fail!;
    // ignore: avoid_print
    print('FASTSCAN_STITCH_DETAIL fail pair=${f.pairA}-${f.pairB} kind=${f.kind.name} inliers=${reg.inliers} '
        'reason="${f.reason}" read=${tRead}ms register=${tReg - tRead}ms');
    return f;
  }
  final sizes = [for (final g in gray) (g.cols, g.rows)];
  gray.clear();
  final out = _compose(sizes, (i) => cv.imread(paths[i]), reg.homs!);
  final tComp = sw.elapsedMilliseconds;
  cv.imwrite(outPath, out.image, params: cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, 90]));
  // ignore: avoid_print
  print('FASTSCAN_STITCH_DETAIL ok n=${paths.length} size=${out.image.cols}x${out.image.rows} read=${tRead}ms '
      'register=${tReg - tRead}ms compose=${tComp - tReg}ms write=${sw.elapsedMilliseconds - tComp}ms');
  return StitchOk(outPath, reg.inliers);
}

/// Untuk UI: jahit di isolate terpisah.
Future<StitchResult> stitchInIsolate(List<String> paths, String outPath) =>
    Isolate.run(() => stitchPieces(paths, outPath));

// ---------- matriks 3×3 kecil ----------

@visibleForTesting
Mat3 mat3Identity() => [1.0, 0, 0, 0, 1, 0, 0, 0, 1];

@visibleForTesting
Mat3 mat3FromCv(cv.Mat m) => [
      for (var r = 0; r < 3; r++)
        for (var c = 0; c < 3; c++) m.at<double>(r, c),
    ];

@visibleForTesting
Mat3 mat3Mul(Mat3 a, Mat3 b) => [
      for (var r = 0; r < 3; r++)
        for (var c = 0; c < 3; c++) a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c],
    ];

@visibleForTesting
Mat3 mat3Inv(Mat3 m) {
  final a = m[0], b = m[1], c = m[2], d = m[3], e = m[4], f = m[5], g = m[6], h = m[7], i = m[8];
  final A = e * i - f * h, B = -(d * i - f * g), C = d * h - e * g;
  final det = a * A + b * B + c * C;
  return [
    A / det, -(b * i - c * h) / det, (b * f - c * e) / det, //
    B / det, (a * i - c * g) / det, -(a * f - c * d) / det,
    C / det, -(a * h - b * g) / det, (a * e - b * d) / det,
  ];
}

@visibleForTesting
List<(double, double)> projectPts(Mat3 H, List<(double, double)> pts) => [
      for (final (x, y) in pts)
        (
          (H[0] * x + H[1] * y + H[2]) / (H[6] * x + H[7] * y + H[8]),
          (H[3] * x + H[4] * y + H[5]) / (H[6] * x + H[7] * y + H[8]),
        ),
    ];
