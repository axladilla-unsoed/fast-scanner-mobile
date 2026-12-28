import 'dart:math' as math;
import 'dart:ui';

/// Empat sudut dokumen, selalu berurutan TL, TR, BR, BL.
class Quad {
  Quad._(this.pts);

  /// Mengurutkan 4 titik sembarang menjadi TL, TR, BR, BL.
  /// TL = min(x+y), BR = max(x+y), TR = min(y−x), BL = max(y−x).
  factory Quad.ordered(List<Offset> any) {
    if (any.length != 4) {
      throw ArgumentError.value(any.length, 'any', 'Quad butuh tepat 4 titik');
    }
    Offset pick(double Function(Offset) key, {required bool min}) =>
        any.reduce((a, b) => (min ? key(a) <= key(b) : key(a) >= key(b)) ? a : b);
    final tl = pick((p) => p.dx + p.dy, min: true);
    final br = pick((p) => p.dx + p.dy, min: false);
    final tr = pick((p) => p.dy - p.dx, min: true);
    final bl = pick((p) => p.dy - p.dx, min: false);
    return Quad._(List.unmodifiable([tl, tr, br, bl]));
  }

  final List<Offset> pts;

  Offset get tl => pts[0];
  Offset get tr => pts[1];
  Offset get br => pts[2];
  Offset get bl => pts[3];

  double get diagonal => (br - tl).distance;

  /// Rata-rata jarak antar-sudut yang bersesuaian, dibagi diagonal quad ini.
  double shiftRatio(Quad other) {
    var sum = 0.0;
    for (var i = 0; i < 4; i++) {
      sum += (pts[i] - other.pts[i]).distance;
    }
    return diagonal == 0 ? 0 : (sum / 4) / diagonal;
  }

  Quad scale(double sx, double sy) =>
      Quad._(List.unmodifiable(pts.map((p) => Offset(p.dx * sx, p.dy * sy))));

  /// Lebar & tinggi persegi panjang hasil luruskan: rata-rata sisi berhadapan.
  Size get rectSize => Size(
        ((tr - tl).distance + (br - bl).distance) / 2,
        ((bl - tl).distance + (br - tr).distance) / 2,
      );

  @override
  bool operator ==(Object other) =>
      other is Quad && List.generate(4, (i) => pts[i] == other.pts[i]).every((e) => e);

  @override
  int get hashCode => Object.hashAll(pts);

  @override
  String toString() => 'Quad(${pts.map((p) => '(${p.dx.toStringAsFixed(1)},${p.dy.toStringAsFixed(1)})').join(' ')})';
}

/// Dipakai oleh analyzer untuk keperluan geometri sederhana.
double polygonArea(List<Offset> p) {
  var a = 0.0;
  for (var i = 0; i < p.length; i++) {
    final j = (i + 1) % p.length;
    a += p[i].dx * p[j].dy - p[j].dx * p[i].dy;
  }
  return a.abs() / 2;
}

double clamp01(double v) => math.max(0, math.min(1, v));
