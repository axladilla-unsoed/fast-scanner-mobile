import 'dart:io';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/paper_size.dart';
import '../domain/scan_page.dart';
import 'page_bytes.dart';

/// Satu halaman PDF per [ScanPage], urutan sesuai sesi; gambar di-fit
/// (contain) ke kertas [size] tanpa margin, di tengah.
/// [dpi] menentukan resolusi maksimum gambar per halaman (tidak pernah diperbesar).
Future<File> exportPdf(List<ScanPage> pages, PaperSize size, String outPath, {int dpi = 200}) async {
  final maxEdge = targetLongEdge(size, dpi);
  final doc = pw.Document(compress: true, title: outPath.split('/').last);
  final format = PdfPageFormat(size.widthPt, size.heightPt, marginAll: 0);
  for (final p in pages) {
    final image = pw.MemoryImage(pageJpegBytes(p, maxLongEdge: maxEdge)); // JPEG disematkan apa adanya
    doc.addPage(pw.Page(
      pageFormat: format,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)),
    ));
  }
  final file = File(outPath);
  await file.writeAsBytes(await doc.save(), flush: true);
  return file;
}
