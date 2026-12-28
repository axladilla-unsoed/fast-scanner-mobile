import 'dart:io';

import '../domain/file_namer.dart';
import '../domain/scan_page.dart';
import 'page_bytes.dart';

/// Satu file JPG per halaman: `scan_YYYYMMDD_HHMMSS_hal{n}.jpg`
/// (atau `<base>_hal{n}.jpg` bila [base] diberikan).
Future<List<File>> exportJpgs(List<ScanPage> pages, String outDir, DateTime t, {String? base, int dpi = 200}) async {
  final maxEdge = targetLongEdge(null, dpi);
  final files = <File>[];
  for (var i = 0; i < pages.length; i++) {
    final f = File('$outDir/${base == null ? jpgName(t, i + 1) : '${base}_hal${i + 1}.jpg'}');
    await f.writeAsBytes(pageJpegBytes(pages[i], maxLongEdge: maxEdge), flush: true);
    files.add(f);
  }
  return files;
}
