/// Ukuran kertas PDF dalam point (1 pt = 1/72 inci).
enum PaperSize {
  a4(595.28, 841.89, 'A4', 'A4 · 210×297'),
  f4(609.45, 935.43, 'F4', 'F4 · 215×330');

  const PaperSize(this.widthPt, this.heightPt, this.shortName, this.label);

  final double widthPt;
  final double heightPt;
  final String shortName;
  final String label;
}
