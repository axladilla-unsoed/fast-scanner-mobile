import 'dart:io';
import 'dart:typed_data';

import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../domain/scan_page.dart';
import '../scan/image_processor.dart' show kJpegQuality;

/// Byte JPG halaman dengan rotasi pengguna diterapkan.
/// Tanpa rotasi: byte file apa adanya (tidak di-decode ulang).
Uint8List pageJpegBytes(ScanPage page) {
  final bytes = File(page.processedPath).readAsBytesSync();
  if (page.rotation % 360 == 0) return bytes;
  final code = switch (page.rotation % 360) {
    90 => cv.ROTATE_90_CLOCKWISE,
    180 => cv.ROTATE_180,
    _ => cv.ROTATE_90_COUNTERCLOCKWISE,
  };
  final m = cv.imdecode(bytes, cv.IMREAD_UNCHANGED);
  final r = cv.rotate(m, code);
  final (ok, out) = cv.imencode('.jpg', r, params: cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, kJpegQuality]));
  if (!ok) throw StateError('Gagal encode halaman ${page.id}');
  return out;
}
