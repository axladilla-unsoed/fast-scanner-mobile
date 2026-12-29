import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fastscan/domain/quad.dart';
import 'package:fastscan/scan/frame_analyzer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../test_helpers.dart';

void main() {
  test('sharp image scores much higher than blurred', () {
    final s = sharpness(gray(syntheticDoc()), null);
    final b = sharpness(gray(syntheticDoc(blur: true)), null);
    expect(s, greaterThan(3 * b));
  });

  test('sharpness inside roi ignores the background', () {
    final g = gray(syntheticDoc());
    final roi = Quad.ordered(syntheticCorners());
    expect(sharpness(g, roi), greaterThan(0));
  });

  test('finds 4-corner quad of tilted paper within 3% of truth', () {
    final q = findDocumentQuad(gray(syntheticDoc()));
    expect(q, isNotNull);
    final truth = Quad.ordered(syntheticCorners());
    expect(truth.shiftRatio(q!), lessThan(0.03));
  });

  test('finds quad at other tilt angles', () {
    for (final deg in <double>[-15, 0, 20]) {
      final q = findDocumentQuad(gray(syntheticDoc(rotDeg: deg)));
      expect(q, isNotNull, reason: 'rot $deg');
      expect(Quad.ordered(syntheticCorners(rotDeg: deg)).shiftRatio(q!), lessThan(0.03), reason: 'rot $deg');
    }
  });

  test('white paper on white table (7 levels apart): found accurately, not a wrong guess', () {
    final q = findDocumentQuad(gray(syntheticDoc(lowContrast: true)));
    expect(q, isNotNull);
    expect(Quad.ordered(syntheticCorners()).shiftRatio(q!), lessThan(0.03));
  });

  test('returns null for empty frame', () {
    final m = cv.Mat.zeros(480, 640, cv.MatType.CV_8UC1)..setTo(cv.Scalar.all(90));
    expect(findDocumentQuad(m), isNull);
  });

  test('analyzeYuv handles row stride and returns quad in frame coordinates', () {
    const w = 1280, h = 960, stride = 1344;
    final g = gray(syntheticDoc());
    final y = Uint8List(stride * h);
    final src = g.data;
    for (var r = 0; r < h; r++) {
      y.setRange(r * stride, r * stride + w, src, r * w);
    }
    final res = analyzeYuv(y, w, h, stride);
    expect(res.quad, isNotNull);
    expect(Quad.ordered(syntheticCorners()).shiftRatio(res.quad!), lessThan(0.03));
    expect(res.sharpness, greaterThan(0));
  });

  // ---------- latar sulit (issue: hanya latar sangat gelap yang terdeteksi) ----------
  final truth = Quad.ordered(syntheticCorners());

  test('finds paper on coarse woven fabric (texture swamps the edges)', () {
    final q = findDocumentQuad(gray(docOn(Backdrop.fabric)));
    expect(q, isNotNull);
    expect(truth.shiftRatio(q!), lessThan(0.03));
  });

  test('finds paper on light warm marble using color (brightness alone is ambiguous)', () {
    final bgr = docOn(Backdrop.marble);
    final q = findDocumentQuad(gray(bgr), chroma: chromaOf(bgr));
    expect(q, isNotNull);
    expect(truth.shiftRatio(q!), lessThan(0.03));
  });

  test('dark backdrop still uses the original edge detector result', () {
    final q = findDocumentQuad(gray(docOn(Backdrop.dark)));
    expect(truth.shiftRatio(q!), lessThan(0.03));
  });

  test('plain textured backdrop without paper returns null', () {
    final bg = docOn(Backdrop.fabric);
    final empty = cv.Mat.zeros(bg.rows, bg.cols, cv.MatType.CV_8UC3);
    cv.randu(empty, cv.Scalar.all(60), cv.Scalar.all(190));
    expect(findDocumentQuad(gray(empty), chroma: chromaOf(empty)), isNull);
  });

  test('analyzeYuv uses the U/V planes: marble frame with color planes finds the paper', () {
    final bgr = docOn(Backdrop.marble);
    final p = toYuv420(bgr);
    final res = analyzeYuv(p.y, bgr.cols, bgr.rows, bgr.cols, u: p.u, v: p.v, uvRowStride: bgr.cols, uvPixelStride: 2);
    expect(res.quad, isNotNull);
    expect(truth.shiftRatio(res.quad!), lessThan(0.03));
  });

  // foto asli pemilik (struk) — privat, tidak ikut repo
  const priv = 'test/fixtures/private';
  final skipPriv = File('$priv/detect_marble.png').existsSync() ? false : 'foto privat tidak ada';
  // kotak struk (x0, y0, x1, y1) di foto 718×1600, diukur manual
  const boxes = {
    'bag': (80, 345, 570, 1440),
    'marble': (50, 165, 670, 1480),
    'fabric': (100, 455, 575, 1365),
  };
  for (final e in boxes.entries) {
    test('real photo: receipt on ${e.key} is detected (IoU ≥ 0.85)', skip: skipPriv, () {
      final bgr = cv.imread('$priv/detect_${e.key}.png');
      final s = 640 / math.max(bgr.cols, bgr.rows);
      final small = cv.resize(bgr, ((bgr.cols * s).round(), (bgr.rows * s).round()), interpolation: cv.INTER_AREA);
      final q = findDocumentQuad(gray(small), chroma: chromaOf(small));
      expect(q, isNotNull);
      final xs = q!.pts.map((p) => p.dx / s), ys = q.pts.map((p) => p.dy / s);
      final (bx0, by0, bx1, by1) = e.value;
      final ix0 = math.max(xs.reduce(math.min), bx0.toDouble()), iy0 = math.max(ys.reduce(math.min), by0.toDouble());
      final ix1 = math.min(xs.reduce(math.max), bx1.toDouble()), iy1 = math.min(ys.reduce(math.max), by1.toDouble());
      final inter = math.max(0.0, ix1 - ix0) * math.max(0.0, iy1 - iy0);
      final a1 = (xs.reduce(math.max) - xs.reduce(math.min)) * (ys.reduce(math.max) - ys.reduce(math.min));
      final a2 = ((bx1 - bx0) * (by1 - by0)).toDouble();
      expect(inter / (a1 + a2 - inter), greaterThanOrEqualTo(0.85));
    });
  }
}
