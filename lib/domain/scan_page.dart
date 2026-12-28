import 'quad.dart';

enum PageFilter { original, grayscale, document }

/// Satu halaman hasil jepret. Gambar disimpan sebagai file, bukan di memori.
class ScanPage {
  const ScanPage({
    required this.id,
    required this.rawPath,
    required this.processedPath,
    required this.quad,
    this.rotation = 0,
    this.stitched = false,
  });

  final String id;

  /// Foto asli dari kamera (untuk crop ulang / ganti filter).
  final String rawPath;

  /// JPG hasil luruskan + filter, siap diekspor.
  final String processedPath;

  /// Tepi dokumen dalam koordinat [rawPath]; null = seluruh foto.
  final Quad? quad;

  /// 0, 90, 180, atau 270 derajat searah jarum jam.
  final int rotation;

  /// Hasil jahitan Mode Presisi ([rawPath] = gambar jahitan).
  final bool stitched;

  ScanPage copyWith({String? processedPath, Quad? quad, int? rotation}) => ScanPage(
        id: id,
        rawPath: rawPath,
        processedPath: processedPath ?? this.processedPath,
        quad: quad ?? this.quad,
        rotation: rotation ?? this.rotation,
        stitched: stitched,
      );
}
