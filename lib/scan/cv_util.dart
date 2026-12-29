import 'dart:typed_data';

import 'package:opencv_dart/opencv_dart.dart' as cv;

/// Salinan byte piksel [m] milik Dart.
///
/// `Mat.data` hanyalah *view* ke memori native: bila Mat-nya (mis. hasil sementara
/// `resize(...)`) dibersihkan GC, view itu menunjuk memori yang sudah dibebaskan →
/// SIGSEGV acak (crash saat menjahit di HP). Selalu salin dulu lewat fungsi ini.
Uint8List matBytes(cv.Mat m) {
  final c = m.isContinuous ? m : m.clone();
  final out = Uint8List.fromList(c.data);
  // panggilan native sesudah penyalinan menjaga [c] tetap hidup selama disalin
  if (c.isEmpty) return Uint8List(0);
  return out;
}
