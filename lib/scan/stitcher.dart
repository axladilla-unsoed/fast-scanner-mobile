import 'dart:math' as math;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:opencv_dart/opencv_dart.dart' as cv;

/// Mode Presisi: jahit 2–4 potongan dekat satu halaman jadi satu gambar.
/// Algoritma dari spike `spikes/stitching/stitch.py` (branch spike/stitching).

const int kDetectEdge = 1600; // fitur dicari di salinan sisi 1600 px
const double kLoweRatio = 0.75;
const double kRansacPx = 3.0;
const int kMinInliers = 100;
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

/// [pairA]/[pairB]: nomor potongan (mulai 1) yang sambungannya gagal.
class StitchFail extends StitchResult {
  const StitchFail(this.pairA, this.pairB, this.inliers, this.reason);
  final int pairA, pairB, inliers;
  final String reason;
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
    if (H == null) return (homs: null, inliers: inliers, fail: StitchFail(i + 1, i + 2, n, why));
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
