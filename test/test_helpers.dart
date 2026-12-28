import 'dart:math' as math;
import 'dart:ui';

import 'package:opencv_dart/opencv_dart.dart' as cv;

/// Sudut kertas sintetis (TL, TR, BR, BL) dalam koordinat gambar.
List<Offset> syntheticCorners({int w = 1280, int h = 960, double rotDeg = 8, double scale = 0.55}) {
  final ph = h * scale * 1.25; // tinggi kertas
  final pw = ph * 210 / 297;
  final c = Offset(w / 2, h / 2);
  final a = rotDeg * math.pi / 180;
  Offset rot(double x, double y) =>
      Offset(c.dx + x * math.cos(a) - y * math.sin(a), c.dy + x * math.sin(a) + y * math.cos(a));
  return [rot(-pw / 2, -ph / 2), rot(pw / 2, -ph / 2), rot(pw / 2, ph / 2), rot(-pw / 2, ph / 2)];
}

/// Gambar BGR: latar gelap, kertas putih miring berisi garis-garis teks.
cv.Mat syntheticDoc({
  int w = 1280,
  int h = 960,
  bool blur = false,
  double rotDeg = 8,
  bool lowContrast = false,
}) {
  final bg = lowContrast ? 238.0 : 55.0;
  final mat = cv.Mat.zeros(h, w, cv.MatType.CV_8UC3)..setTo(cv.Scalar(bg, bg, bg));
  final corners = syntheticCorners(w: w, h: h, rotDeg: rotDeg);
  cv.Point p(Offset o) => cv.Point(o.dx.round(), o.dy.round());
  cv.fillPoly(mat, cv.VecVecPoint.fromList([corners.map(p).toList()]), cv.Scalar(245, 245, 245));
  // garis teks: interpolasi di dalam kertas
  Offset lerp(Offset a, Offset b, double t) => Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t);
  for (var i = 1; i < 14; i++) {
    final t = i / 15;
    final left = lerp(corners[0], corners[3], t);
    final right = lerp(corners[1], corners[2], t);
    cv.line(mat, p(lerp(left, right, 0.12)), p(lerp(left, right, i.isEven ? 0.65 : 0.88)), cv.Scalar(25, 25, 25),
        thickness: math.max(2, (h / 400).round()));
  }
  if (blur) {
    return cv.gaussianBlur(mat, (31, 31), 9);
  }
  return mat;
}

cv.Mat gray(cv.Mat bgr) => cv.cvtColor(bgr, cv.COLOR_BGR2GRAY);
