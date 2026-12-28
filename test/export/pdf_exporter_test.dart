import 'dart:io';
import 'dart:typed_data';

import 'package:fastscan/domain/paper_size.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/export/jpg_exporter.dart';
import 'package:fastscan/export/pdf_exporter.dart';
import 'package:fastscan/scan/image_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../test_helpers.dart';

int pageCount(Uint8List pdf) => RegExp(r'/Type\s*/Page(?![s\w])').allMatches(String.fromCharCodes(pdf)).length;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fastscan_pdf_'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// JPG polos w×h dengan id unik.
  ScanPage plain(String id, {int w = 600, int h = 800, int rotation = 0}) {
    final p = '${dir.path}/$id.jpg';
    cv.imwrite(p, cv.Mat.zeros(h, w, cv.MatType.CV_8UC3)..setTo(cv.Scalar.all(200)));
    return ScanPage(id: id, rawPath: p, processedPath: p, quad: null, rotation: rotation);
  }

  test('pdf has one page per scan page', () async {
    final f = await exportPdf([plain('a'), plain('b'), plain('c')], PaperSize.a4, '${dir.path}/o.pdf');
    expect(pageCount(f.readAsBytesSync()), 3);
  });

  test('pages keep session order', () async {
    final pages = [plain('w1', w: 300, h: 400), plain('w2', w: 500, h: 400), plain('w3', w: 700, h: 400)];
    final s = String.fromCharCodes((await exportPdf(pages, PaperSize.a4, '${dir.path}/o.pdf')).readAsBytesSync());
    final widths = RegExp(r'/Width\s+(\d+)').allMatches(s).map((m) => m.group(1)).toList();
    expect(widths, ['300', '500', '700']);
  });

  test('A4 page mediabox is 595.28x841.89', () async {
    final s = String.fromCharCodes((await exportPdf([plain('a')], PaperSize.a4, '${dir.path}/a.pdf')).readAsBytesSync());
    expect(s, contains(RegExp(r'/MediaBox\s*\[\s*0\s+0\s+595\.28\s+841\.89\s*\]')));
  });

  test('F4 page mediabox is 609.45x935.43', () async {
    final s = String.fromCharCodes((await exportPdf([plain('a')], PaperSize.f4, '${dir.path}/f.pdf')).readAsBytesSync());
    expect(s, contains(RegExp(r'/MediaBox\s*\[\s*0\s+0\s+609\.45\s+935\.43\s*\]')));
  });

  test('applies 90deg rotation', () async {
    final s = String.fromCharCodes(
        (await exportPdf([plain('r', w: 600, h: 800, rotation: 90)], PaperSize.a4, '${dir.path}/r.pdf'))
            .readAsBytesSync());
    expect(s, contains(RegExp(r'/Width\s+800')));
    expect(s, contains(RegExp(r'/Height\s+600')));
  });

  test('average size under 1 MB per page for photo-like input', () async {
    final raw = '${dir.path}/raw.jpg';
    cv.imwrite(raw, syntheticDoc(w: 4000, h: 3000));
    final pages = <ScanPage>[];
    for (var i = 0; i < 5; i++) {
      final out = await processCapture(rawPath: raw, quad: null, filter: PageFilter.document, outDir: dir.path);
      pages.add(ScanPage(id: '$i', rawPath: raw, processedPath: out, quad: null));
    }
    final f = await exportPdf(pages, PaperSize.a4, '${dir.path}/big.pdf');
    expect(f.lengthSync(), lessThan(5 * 1024 * 1024));
  });

  test('exports 40 pages', () async {
    final pages = [for (var i = 0; i < 40; i++) plain('p$i', w: 120, h: 160)];
    final f = await exportPdf(pages, PaperSize.f4, '${dir.path}/40.pdf');
    expect(pageCount(f.readAsBytesSync()), 40);
  });

  test('jpg export uses custom base name when given', () async {
    final files = await exportJpgs([plain('a'), plain('b')], dir.path, DateTime(2026), base: 'kwitansi');
    expect(files.map((f) => f.uri.pathSegments.last), ['kwitansi_hal1.jpg', 'kwitansi_hal2.jpg']);
  });

  test('jpg export names files _hal1.._halN in order and applies rotation', () async {
    final t = DateTime(2026, 12, 28, 9, 5, 7);
    final files = await exportJpgs([plain('a'), plain('b', rotation: 90)], dir.path, t);
    expect(files.map((f) => f.uri.pathSegments.last), ['scan_20261228_090507_hal1.jpg', 'scan_20261228_090507_hal2.jpg']);
    final second = cv.imread(files[1].path);
    expect((second.cols, second.rows), (800, 600));
  });
}
