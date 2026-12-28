import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../domain/paper_size.dart';
import '../domain/scan_page.dart';
import '../scan/image_processor.dart' show kJpegQuality;

/// Lebar/tinggi dari header JPEG (marker SOF), tanpa decode. null = bukan JPEG.
({int w, int h})? jpegSize(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) return null;
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) {
      i++;
      continue;
    }
    final marker = b[i + 1];
    if (marker == 0xD8 || marker == 0x01 || marker == 0xFF || (marker >= 0xD0 && marker <= 0xD7)) {
      i += marker == 0xFF ? 1 : 2;
      continue;
    }
    final len = (b[i + 2] << 8) | b[i + 3];
    final isSof = marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC;
    if (isSof) {
      return (w: (b[i + 7] << 8) | b[i + 8], h: (b[i + 5] << 8) | b[i + 6]);
    }
    i += 2 + len;
  }
  return null;
}

/// Sisi panjang (px) halaman untuk [paper] pada [dpi]. JPG (paper null) = setara A4.
int targetLongEdge(PaperSize? paper, int dpi) => ((paper ?? PaperSize.a4).heightPt / 72 * dpi).round();

/// DPI yang benar-benar dimiliki halaman bila dicetak pada [paper].
int nativeDpi(int pageLongEdge, PaperSize? paper) =>
    (pageLongEdge / ((paper ?? PaperSize.a4).heightPt / 72)).round();

/// Byte JPG halaman: rotasi pengguna diterapkan, sisi panjang diperkecil ke
/// [maxLongEdge] bila lebih besar (tidak pernah diperbesar).
/// Tanpa rotasi & sudah cukup kecil: byte file apa adanya (tidak di-encode ulang).
Uint8List pageJpegBytes(ScanPage page, {int? maxLongEdge, int quality = kJpegQuality}) {
  final bytes = File(page.processedPath).readAsBytesSync();
  final size = jpegSize(bytes);
  final long = size == null ? null : math.max(size.w, size.h);
  final needResize = maxLongEdge != null && long != null && long > maxLongEdge;
  if (page.rotation % 360 == 0 && !needResize) return bytes;

  var m = cv.imdecode(bytes, cv.IMREAD_UNCHANGED);
  if (needResize) {
    final s = maxLongEdge / long;
    m = cv.resize(m, ((m.cols * s).round(), (m.rows * s).round()), interpolation: cv.INTER_AREA);
  }
  if (page.rotation % 360 != 0) {
    final code = switch (page.rotation % 360) {
      90 => cv.ROTATE_90_CLOCKWISE,
      180 => cv.ROTATE_180,
      _ => cv.ROTATE_90_COUNTERCLOCKWISE,
    };
    m = cv.rotate(m, code);
  }
  final (ok, out) = cv.imencode('.jpg', m, params: cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, quality]));
  if (!ok) throw StateError('Gagal encode halaman ${page.id}');
  return out;
}
