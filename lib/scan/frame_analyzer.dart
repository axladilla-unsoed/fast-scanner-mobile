import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../domain/quad.dart';
import 'cv_util.dart';

class FrameResult {
  const FrameResult({required this.quad, required this.sharpness});
  final Quad? quad;
  final double sharpness;
}

/// Varian Laplacian (makin besar makin tajam), di dalam kotak pembatas [roi]
/// bila diberikan, selain itu seluruh gambar. [gray] harus 1 kanal.
double sharpness(cv.Mat gray, Quad? roi) {
  var src = gray;
  if (roi != null) {
    final xs = roi.pts.map((p) => p.dx), ys = roi.pts.map((p) => p.dy);
    final x0 = math.max(0, xs.reduce(math.min).floor());
    final y0 = math.max(0, ys.reduce(math.min).floor());
    final x1 = math.min(gray.cols, xs.reduce(math.max).ceil());
    final y1 = math.min(gray.rows, ys.reduce(math.max).ceil());
    if (x1 - x0 > 8 && y1 - y0 > 8) {
      src = gray.region(cv.Rect(x0, y0, x1 - x0, y1 - y0));
    }
  }
  final lap = cv.laplacian(src, cv.MatType.CV_64F);
  final (_, std) = cv.meanStdDev(lap);
  return std.val1 * std.val1;
}

/// Mencari tepi dokumen. Berlapis, yang pertama berhasil dipakai:
/// 1. garis tepi (Canny) — latar gelap/kontras;
/// 2. daerah terang menyatu — latar bertekstur (kain) yang menenggelamkan garis tepi;
/// 3. daerah netral (tanpa warna) dari [chroma] — latar terang berwarna (marmer, kayu muda).
/// [chroma]: |U−128|+|V−128| (lihat [chromaOf]), ukuran sama dengan [gray]; opsional.
Quad? findDocumentQuad(cv.Mat gray, {cv.Mat? chroma}) =>
    _edgeQuad(gray) ?? _brightQuad(gray) ?? (chroma == null ? null : _neutralQuad(gray, chroma));

/// Kekuatan warna per piksel dari gambar BGR (0 = abu-abu netral).
cv.Mat chromaOf(cv.Mat bgr) {
  final ch = cv.split(cv.cvtColor(bgr, cv.COLOR_BGR2YUV));
  final mid = cv.Mat.zeros(bgr.rows, bgr.cols, cv.MatType.CV_8UC1)..setTo(cv.Scalar.all(128));
  return cv.add(cv.absDiff(ch[1], mid), cv.absDiff(ch[2], mid));
}

Quad? _edgeQuad(cv.Mat gray) {
  final blurred = cv.gaussianBlur(gray, (5, 5), 0);
  final edges = cv.canny(blurred, 50, 150);
  final kernel = cv.getStructuringElement(cv.MORPH_RECT, (3, 3));
  final dil = cv.dilate(edges, kernel);
  final (contours, _) = cv.findContours(dil, cv.RETR_EXTERNAL, cv.CHAIN_APPROX_SIMPLE);
  final minArea = gray.rows * gray.cols * 0.20;

  final candidates = contours.toList()
    ..sort((a, b) => cv.contourArea(b).compareTo(cv.contourArea(a)));
  for (final c in candidates.take(5)) {
    if (cv.contourArea(c) < minArea) break;
    final approx = cv.approxPolyDP(c, 0.02 * cv.arcLength(c, true), true);
    if (approx.length == 4 && cv.isContourConvex(approx) && _touchingSides(approx.toList(), gray.cols, gray.rows) < 2) {
      return Quad.ordered(approx.toList().map((p) => Offset(p.x.toDouble(), p.y.toDouble())).toList());
    }
  }
  return null;
}

/// Analisis satu frame kamera (bidang Y dari YUV420). Frame diperkecil ke sisi
/// panjang 640 px untuk kecepatan; quad dikembalikan dalam koordinat frame asli.
///
/// [u]/[v] (opsional, YUV420: setengah resolusi, [uvRowStride]/[uvPixelStride]) dipakai
/// untuk mengenali kertas netral di latar terang berwarna.
FrameResult analyzeYuv(Uint8List yPlane, int width, int height, int rowStride,
    {Uint8List? u, Uint8List? v, int uvRowStride = 0, int uvPixelStride = 1}) {
  final full = cv.Mat.zeros(height, width, cv.MatType.CV_8UC1);
  final dst = full.data;
  if (rowStride == width) {
    dst.setRange(0, width * height, yPlane);
  } else {
    for (var r = 0; r < height; r++) {
      dst.setRange(r * width, r * width + width, yPlane, r * rowStride);
    }
  }
  final scale = 640 / math.max(width, height);
  final small = scale < 1
      ? cv.resize(full, ((width * scale).round(), (height * scale).round()), interpolation: cv.INTER_AREA)
      : full;
  final s = scale < 1 ? scale : 1.0;
  final chroma = (u == null || v == null) ? null : _chromaFromUv(u, v, width, height, uvRowStride, uvPixelStride, small);
  final q = findDocumentQuad(small, chroma: chroma);
  final sharp = sharpness(small, q);
  return FrameResult(quad: q?.scale(1 / s, 1 / s), sharpness: sharp);
}

// ---------- cadangan untuk latar sulit ----------

const _kMinAreaFallback = 0.12, _kRectangular = 0.85;
final _k9 = cv.getStructuringElement(cv.MORPH_RECT, (9, 9));

/// Masker biner → kontur terbesar yang wajar sebagai kertas.
Quad? _quadFromMask(cv.Mat mask, int w, int h) {
  final m = cv.morphologyEx(cv.morphologyEx(mask, cv.MORPH_CLOSE, _k9), cv.MORPH_OPEN, _k9);
  final (contours, _) = cv.findContours(m, cv.RETR_EXTERNAL, cv.CHAIN_APPROX_SIMPLE);
  final list = contours.toList()..sort((a, b) => cv.contourArea(b).compareTo(cv.contourArea(a)));
  for (final c in list.take(3)) {
    final q = _plausibleQuad(c, w, h);
    if (q != null) return q;
  }
  return null;
}

/// Kontur → 4 sudut bila: cukup besar, hampir persegi (luas ≥ 85% segi empatnya),
/// cembung, dan tidak menempel ≥ 2 sisi foto (kertas harus utuh di dalam bingkai —
/// kalau menempel, biasanya kertas & latar menyatu).
Quad? _plausibleQuad(cv.VecPoint c, int w, int h) {
  final area = cv.contourArea(c);
  if (area < w * h * _kMinAreaFallback) return null;
  final hull = cv.VecPoint.fromMat(cv.convexHull(c));
  for (final eps in [0.02, 0.03, 0.04, 0.06]) {
    final ap = cv.approxPolyDP(hull, eps * cv.arcLength(hull, true), true);
    if (ap.length != 4) continue;
    if (!cv.isContourConvex(ap)) return null;
    final pts = ap.toList();
    if (_touchingSides(pts, w, h) >= 2) return null;
    if (area / cv.contourArea(ap) < _kRectangular) return null;
    return Quad.ordered(pts.map((p) => Offset(p.x.toDouble(), p.y.toDouble())).toList());
  }
  return null;
}

/// Kertas = daerah terang yang menyatu. Beberapa ambang: Otsu, lalu lebih terang.
Quad? _brightQuad(cv.Mat gray) {
  final b = cv.gaussianBlur(gray, (0, 0), 3);
  final (t, _) = cv.threshold(b, 0, 255, cv.THRESH_BINARY | cv.THRESH_OTSU);
  for (final thr in [t, (t + 255) / 2, (t + 3 * 255) / 4]) {
    final (_, mask) = cv.threshold(b, thr, 255, cv.THRESH_BINARY);
    final q = _quadFromMask(mask, gray.cols, gray.rows);
    if (q != null) return q;
  }
  return null;
}

/// Kertas = daerah netral (warna lemah) yang tidak gelap.
Quad? _neutralQuad(cv.Mat gray, cv.Mat chroma) {
  final c = cv.gaussianBlur(chroma, (0, 0), 3);
  final (t, _) = cv.threshold(c, 0, 255, cv.THRESH_BINARY | cv.THRESH_OTSU);
  if (t < 4) return null; // latar juga netral → tak bisa dibedakan dari warna
  final (_, neutral) = cv.threshold(c, t, 255, cv.THRESH_BINARY_INV);
  final yb = matBytes(cv.gaussianBlur(gray, (0, 0), 3));
  final sorted = Uint8List.fromList(yb)..sort();
  final (_, notDark) = cv.threshold(gray, sorted[sorted.length ~/ 2] * 0.8, 255, cv.THRESH_BINARY);
  return _quadFromMask(cv.bitwiseAND(neutral, notDark), gray.cols, gray.rows);
}

/// |U−128|+|V−128| dari bidang chroma YUV420, langsung pada ukuran [like] (dicuplik, murah).
cv.Mat _chromaFromUv(Uint8List u, Uint8List v, int w, int h, int rowStride, int pixStride, cv.Mat like) {
  final cw = like.cols, chh = like.rows;
  final out = Uint8List(cw * chh);
  final uvW = w ~/ 2, uvH = h ~/ 2;
  for (var r = 0; r < chh; r++) {
    final sy = (r * uvH ~/ chh).clamp(0, uvH - 1);
    for (var c = 0; c < cw; c++) {
      final sx = (c * uvW ~/ cw).clamp(0, uvW - 1);
      final k = sy * rowStride + sx * pixStride;
      if (k >= u.length || k >= v.length) continue;
      out[r * cw + c] = ((u[k] - 128).abs() + (v[k] - 128).abs()).clamp(0, 255);
    }
  }
  return cv.Mat.fromList(chh, cw, cv.MatType.CV_8UC1, out);
}

/// Jumlah sudut yang menempel tepi foto. ≥ 2 = kontur sebesar bingkai (tekstur latar,
/// atau kertas menyatu dengan latar) — bukan kertas yang utuh di dalam bingkai.
int _touchingSides(List<cv.Point> pts, int w, int h) {
  final m = math.max(5.0, 0.015 * math.min(w, h)); // morfologi menggeser tepi beberapa px
  return pts.where((p) => p.x < m || p.y < m || p.x > w - 1 - m || p.y > h - 1 - m).length;
}
