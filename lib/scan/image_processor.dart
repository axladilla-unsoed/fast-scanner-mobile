import 'dart:io';
import 'dart:math' as math;

import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../domain/quad.dart';
import '../domain/scan_page.dart';
import 'frame_analyzer.dart';

const int kLongEdge = 6500; // F4 @ 500 DPI; ekspor menurunkan sesuai DPI pilihan
const int kJpegQuality = 72;

/// Bagian tiap sisi yang dibuang setelah diluruskan.
const double kInset = 0.012;

int _seq = 0;

/// Memproses foto mentah menjadi JPG halaman: orientasi EXIF diterapkan
/// (cv.imread), diluruskan sesuai [quad] (koordinat foto; null = deteksi
/// otomatis, gagal = seluruh foto), difilter, diperkecil ke sisi panjang
/// [kLongEdge], disimpan di [outDir]. Mengembalikan path file baru.
Future<String> processCapture({
  required String rawPath,
  required Quad? quad,
  required PageFilter filter,
  required String outDir,
}) async {
  final src = cv.imread(rawPath); // IMREAD_COLOR menerapkan orientasi EXIF
  final q = quad ?? _detectOnPhoto(src);
  var page = q == null ? src : _inset(_warp(src, q), kInset);

  final longEdge = math.max(page.cols, page.rows);
  if (longEdge > kLongEdge) {
    final s = kLongEdge / longEdge;
    page = cv.resize(page, ((page.cols * s).round(), (page.rows * s).round()), interpolation: cv.INTER_AREA);
  }

  final out = switch (filter) {
    PageFilter.original => page,
    PageFilter.grayscale => cv.cvtColor(page, cv.COLOR_BGR2GRAY),
    PageFilter.document => _documentFilter(cv.cvtColor(page, cv.COLOR_BGR2GRAY)),
  };

  final path = '$outDir/page_${DateTime.now().microsecondsSinceEpoch}_${_seq++}.jpg';
  cv.imwrite(path, out, params: cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, kJpegQuality]));
  return path;
}

/// Jepret beruntun: kembalikan foto paling tajam (varian Laplacian pada salinan
/// sisi 1000 px), hapus sisanya. File yang tidak terbaca dilewati.
String pickSharpest(List<String> paths) {
  if (paths.length == 1) return paths.first;
  String? best;
  var bestScore = -1.0;
  for (final p in paths) {
    final m = cv.imread(p, flags: cv.IMREAD_GRAYSCALE);
    if (m.isEmpty) continue;
    final s = math.min(1.0, 1000 / math.max(m.cols, m.rows));
    final small = s < 1 ? cv.resize(m, ((m.cols * s).round(), (m.rows * s).round()), interpolation: cv.INTER_AREA) : m;
    final score = sharpness(small, null);
    if (score > bestScore) {
      bestScore = score;
      best = p;
    }
  }
  best ??= paths.first;
  for (final p in paths) {
    if (p != best) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
  }
  return best;
}

/// Ukuran foto (orientasi EXIF diterapkan) + tepi hasil deteksi otomatis.
(int w, int h, Quad? quad) inspectPhoto(String path) {
  final m = cv.imread(path);
  return (m.cols, m.rows, _detectOnPhoto(m));
}

/// Deteksi di salinan kecil (sisi panjang 1000 px), lalu skala balik.
Quad? _detectOnPhoto(cv.Mat bgr) {
  final s = math.min(1.0, 1000 / math.max(bgr.cols, bgr.rows));
  final small = s < 1 ? cv.resize(bgr, ((bgr.cols * s).round(), (bgr.rows * s).round()), interpolation: cv.INTER_AREA) : bgr;
  final q = findDocumentQuad(cv.cvtColor(small, cv.COLOR_BGR2GRAY), chroma: chromaOf(small));
  return q?.scale(1 / s, 1 / s);
}

cv.Mat _warp(cv.Mat src, Quad q) {
  final size = q.rectSize;
  final w = math.max(1, size.width.round()), h = math.max(1, size.height.round());
  final from = cv.VecPoint.fromList(q.pts.map((p) => cv.Point(p.dx.round(), p.dy.round())).toList());
  final to = cv.VecPoint.fromList([cv.Point(0, 0), cv.Point(w - 1, 0), cv.Point(w - 1, h - 1), cv.Point(0, h - 1)]);
  final m = cv.getPerspectiveTransform(from, to);
  return cv.warpPerspective(src, m, (w, h));
}

/// Buang [frac] tiap sisi: sisa latar/bayangan di tepi kertas tidak ikut.
cv.Mat _inset(cv.Mat m, double frac) {
  final dx = (m.cols * frac).round(), dy = (m.rows * frac).round();
  if (m.cols - 2 * dx < 16 || m.rows - 2 * dy < 16) return m;
  return m.region(cv.Rect(dx, dy, m.cols - 2 * dx, m.rows - 2 * dy)).clone();
}

/// Normalisasi latar: perkiraan terang kertas (dilate → median, teks hilang)
/// lalu gray ÷ latar → bayangan & gradasi cahaya hilang, kertas putih rata.
/// Lalu tarik kontras: ≤ [_lo] hitam, ≥ [_hi] putih (noise kertas ikut putih).
/// Tanpa threshold biner → tidak ada bintik, goresan tidak patah.
const double _lo = 90, _hi = 225;
cv.Mat _documentFilter(cv.Mat gray) {
  var k = (math.max(gray.cols, gray.rows) / 40).round();
  k = math.max(15, k | 1);
  final bg = cv.medianBlur(cv.dilate(gray, cv.getStructuringElement(cv.MORPH_RECT, (k, k))), 21);
  final norm = cv.divide(gray, bg, scale: 255);
  const alpha = 255 / (_hi - _lo);
  // convertTo memotong (saturate) ke 0..255; convertScaleAbs justru memantulkan nilai negatif.
  return norm.convertTo(cv.MatType.CV_8UC1, alpha: alpha, beta: -_lo * alpha);
}
