import 'dart:math' as math;
import 'dart:typed_data';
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

/// Seperti foto asli: kertas sintetis + bayangan dari kiri (kecerahan 55%→100%)
/// + noise sensor (σ ≈ [noise]).
cv.Mat realisticDoc({int w = 1280, int h = 960, double noise = 8, int seed = 1}) {
  final m = syntheticDoc(w: w, h: h);
  final d = m.data;
  final rnd = math.Random(seed);
  double gauss() => math.sqrt(-2 * math.log(rnd.nextDouble() + 1e-12)) * math.cos(2 * math.pi * rnd.nextDouble());
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final shade = 0.55 + 0.45 * x / (w - 1);
      final n = gauss() * noise;
      for (var c = 0; c < 3; c++) {
        final i = (y * w + x) * 3 + c;
        d[i] = (d[i] * shade + n).round().clamp(0, 255);
      }
    }
  }
  return m;
}

enum Backdrop { dark, marble, fabric }

/// Kertas putih netral (sedikit redup, ±225) pada latar yang menyulitkan:
/// marble = terang kekuningan (luma ±205) + urat; fabric = anyaman kasar berkontras tinggi.
cv.Mat docOn(Backdrop bd, {int w = 1280, int h = 960, int seed = 3}) {
  final rnd = math.Random(seed);
  final m = cv.Mat.zeros(h, w, cv.MatType.CV_8UC3);
  final d = m.data;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 3;
      switch (bd) {
        case Backdrop.dark:
          d[i] = d[i + 1] = d[i + 2] = 55;
        case Backdrop.marble:
          final v = (math.sin(x * 0.013 + y * 0.021 + math.sin(y * 0.004) * 4) * 14).round();
          d[i] = (172 + v).clamp(0, 255); // B
          d[i + 1] = (205 + v).clamp(0, 255); // G
          d[i + 2] = (226 + v).clamp(0, 255); // R
        case Backdrop.fabric:
          final weave = ((x ~/ 3) + (y ~/ 3)).isEven ? 45 : -45;
          final v = 120 + weave + rnd.nextInt(30);
          d[i] = (v - 15).clamp(0, 255);
          d[i + 1] = v.clamp(0, 255);
          d[i + 2] = (v + 10).clamp(0, 255);
      }
    }
  }
  final corners = syntheticCorners(w: w, h: h);
  cv.Point p(Offset o) => cv.Point(o.dx.round(), o.dy.round());
  cv.fillPoly(m, cv.VecVecPoint.fromList([corners.map(p).toList()]), cv.Scalar(226, 226, 226));
  Offset lerp(Offset a, Offset b, double t) => Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t);
  for (var i = 1; i < 14; i++) {
    final t = i / 15;
    final l = lerp(corners[0], corners[3], t), r = lerp(corners[1], corners[2], t);
    cv.line(m, p(lerp(l, r, 0.12)), p(lerp(l, r, i.isEven ? 0.65 : 0.88)), cv.Scalar(30, 30, 30), thickness: 3);
  }
  return m;
}

/// Bidang Y, U, V (NV21: VU berselang, pixelStride 2) dari gambar BGR, seperti frame kamera Android.
({Uint8List y, Uint8List u, Uint8List v}) toYuv420(cv.Mat bgr) {
  final yuv = cv.cvtColor(bgr, cv.COLOR_BGR2YUV);
  final w = bgr.cols, h = bgr.rows, src = Uint8List.fromList(yuv.data);
  final y = Uint8List(w * h), vu = Uint8List(w * h ~/ 2);
  for (var r = 0; r < h; r++) {
    for (var c = 0; c < w; c++) {
      final i = (r * w + c) * 3;
      y[r * w + c] = src[i];
      if (r.isEven && c.isEven) {
        final k = (r ~/ 2) * w + c; // baris chroma = w byte (VU VU ...)
        vu[k] = src[i + 2]; // V
        vu[k + 1] = src[i + 1]; // U
      }
    }
  }
  // tampilan bidang seperti CameraImage: U mulai di byte 1, V di byte 0, pixelStride 2, rowStride w
  return (y: y, u: Uint8List.sublistView(vu, 1), v: vu);
}
