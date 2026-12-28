import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../domain/quad.dart';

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

/// Mencari tepi dokumen: kontur 4 sudut, cembung, luas ≥ 20% gambar.
Quad? findDocumentQuad(cv.Mat gray) {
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
    if (approx.length == 4 && cv.isContourConvex(approx)) {
      return Quad.ordered(approx.toList().map((p) => Offset(p.x.toDouble(), p.y.toDouble())).toList());
    }
  }
  return null;
}

/// Analisis satu frame kamera (bidang Y dari YUV420). Frame diperkecil ke sisi
/// panjang 640 px untuk kecepatan; quad dikembalikan dalam koordinat frame asli.
FrameResult analyzeYuv(Uint8List yPlane, int width, int height, int rowStride) {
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
  final q = findDocumentQuad(small);
  final sharp = sharpness(small, q);
  return FrameResult(quad: q?.scale(1 / s, 1 / s), sharpness: sharp);
}
