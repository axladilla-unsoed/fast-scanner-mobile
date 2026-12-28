import 'package:fastscan/domain/file_namer.dart';
import 'package:fastscan/domain/paper_size.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t = DateTime(2026, 12, 28, 9, 5, 7);

  test('pdf name is scan_YYYYMMDD_HHMMSS.pdf with zero padding', () {
    expect(pdfName(t), 'scan_20261228_090507.pdf');
  });

  test('jpg name carries 1-based page number', () {
    expect(jpgName(t, 1), 'scan_20261228_090507_hal1.jpg');
    expect(jpgName(t, 12), 'scan_20261228_090507_hal12.jpg');
  });

  test('baseName has no extension', () => expect(baseName(t), 'scan_20261228_090507'));

  test('A4 is 210×297 mm in points', () {
    expect(PaperSize.a4.widthPt, closeTo(210 / 25.4 * 72, 0.01));
    expect(PaperSize.a4.heightPt, closeTo(297 / 25.4 * 72, 0.01));
  });

  test('F4 is 215×330 mm in points', () {
    expect(PaperSize.f4.widthPt, closeTo(215 / 25.4 * 72, 0.01));
    expect(PaperSize.f4.heightPt, closeTo(330 / 25.4 * 72, 0.01));
  });

  test('labels match prototype copy', () {
    expect(PaperSize.a4.label, 'A4 · 210×297');
    expect(PaperSize.f4.label, 'F4 · 215×330');
    expect(PaperSize.f4.shortName, 'F4');
  });
}
