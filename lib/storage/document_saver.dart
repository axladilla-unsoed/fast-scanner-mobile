import 'dart:io';

import '../domain/file_namer.dart';
import '../domain/paper_size.dart';
import '../domain/scan_page.dart';
import '../export/jpg_exporter.dart';
import '../export/pdf_exporter.dart';

enum ExportFormat { pdf, jpg }

/// Menyimpan halaman ke [outDir]. PDF → satu file `<base>.pdf`;
/// JPG → `<base>_hal{n}.jpg`. Mengembalikan file-file yang ditulis.
Future<List<File>> saveDocument({
  required List<ScanPage> pages,
  required ExportFormat format,
  required PaperSize paper,
  required String base,
  required String outDir,
  int dpi = 200,
}) async {
  final safe = base.trim().isEmpty ? baseName(DateTime.now()) : base.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  return switch (format) {
    ExportFormat.pdf => [await exportPdf(pages, paper, '$outDir/$safe.pdf', dpi: dpi)],
    ExportFormat.jpg => exportJpgs(pages, outDir, DateTime.now(), base: safe, dpi: dpi),
  };
}

/// Hapus file sementara sesi (foto mentah + hasil proses). Galat diabaikan.
void deleteSessionFiles(List<ScanPage> pages) {
  for (final p in pages) {
    for (final path in {p.rawPath, p.processedPath}) {
      try {
        File(path).deleteSync();
      } catch (_) {}
    }
  }
}
