import 'dart:io';

import '../domain/file_namer.dart';
import '../domain/scan_page.dart';
import 'page_bytes.dart';

/// Satu file JPG per halaman: `scan_YYYYMMDD_HHMMSS_hal{n}.jpg`.
Future<List<File>> exportJpgs(List<ScanPage> pages, String outDir, DateTime t) async {
  final files = <File>[];
  for (var i = 0; i < pages.length; i++) {
    final f = File('$outDir/${jpgName(t, i + 1)}');
    await f.writeAsBytes(pageJpegBytes(pages[i]), flush: true);
    files.add(f);
  }
  return files;
}
