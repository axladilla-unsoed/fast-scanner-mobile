import 'dart:io';

import 'package:fastscan/domain/paper_size.dart';
import 'package:fastscan/domain/scan_page.dart';
import 'package:fastscan/export/page_bytes.dart';
import 'package:fastscan/export/pdf_exporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv_dart.dart' as cv;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fastscan_dpi_'));
  tearDown(() => dir.deleteSync(recursive: true));

  ScanPage page(String id, int w, int h, {int rotation = 0}) {
    final p = '${dir.path}/$id.jpg';
    cv.imwrite(p, cv.Mat.zeros(h, w, cv.MatType.CV_8UC1)..setTo(cv.Scalar.all(200)));
    return ScanPage(id: id, rawPath: p, processedPath: p, quad: null, rotation: rotation);
  }

  String pdfText(File f) => String.fromCharCodes(f.readAsBytesSync());

  test('jpegSize reads width/height from the JPEG header', () {
    final p = page('a', 1234, 2345);
    expect(jpegSize(File(p.processedPath).readAsBytesSync()), (w: 1234, h: 2345));
  });

  test('jpegSize returns null for non-JPEG bytes', () {
    final f = File('${dir.path}/x.txt')..writeAsStringSync('halo');
    expect(jpegSize(f.readAsBytesSync()), isNull);
  });

  test('targetLongEdge follows paper height × DPI', () {
    expect(targetLongEdge(PaperSize.a4, 150), 1754);
    expect(targetLongEdge(PaperSize.a4, 200), 2339);
    expect(targetLongEdge(PaperSize.a4, 300), 3508);
    expect(targetLongEdge(PaperSize.f4, 300), 3898);
    expect(targetLongEdge(null, 300), 3508); // JPG: setara A4
    expect(targetLongEdge(PaperSize.a4, 400), 4677);
    expect(targetLongEdge(PaperSize.f4, 500), 6496);
  });

  test('500 DPI export never upscales a 3000 px page', () async {
    final f = await exportPdf([page('a', 2100, 3000)], PaperSize.a4, '${dir.path}/o.pdf', dpi: 500);
    expect(pdfText(f), contains(RegExp(r'/Height\s+3000\b')));
  });

  test('nativeDpi is page long edge over paper height in inches', () {
    expect(nativeDpi(2339, PaperSize.a4), 200);
    expect(nativeDpi(3898, PaperSize.f4), 300);
  });

  test('150 DPI export downsizes a big page to 1754 px tall', () async {
    final f = await exportPdf([page('a', 2400, 3400)], PaperSize.a4, '${dir.path}/o.pdf', dpi: 150);
    expect(pdfText(f), contains(RegExp(r'/Height\s+1754\b')));
  });

  test('300 DPI export never upscales a smaller page', () async {
    final f = await exportPdf([page('a', 1400, 2000)], PaperSize.a4, '${dir.path}/o.pdf', dpi: 300);
    expect(pdfText(f), contains(RegExp(r'/Height\s+2000\b')));
    expect(pdfText(f), contains(RegExp(r'/Width\s+1400\b')));
  });

  test('rotation and downsizing combine', () async {
    final f = await exportPdf([page('a', 2400, 3400, rotation: 90)], PaperSize.a4, '${dir.path}/o.pdf', dpi: 150);
    expect(pdfText(f), contains(RegExp(r'/Width\s+1754\b')));
  });
}
