import 'dart:io';

/// Potongan Mode Presisi yang belum dijahit (foto mentah, urutan jepret).
/// Tanpa batas atas: pengguna menekan Jahit bila sudah cukup.
class PresisiPieces {
  final _paths = <String>[];

  List<String> get paths => List.unmodifiable(_paths);
  int get count => _paths.length;
  bool get canStitch => _paths.length >= 2;

  void add(String path) => _paths.add(path);

  /// Buang potongan terakhir (berkas dihapus). Null bila kosong.
  String? removeLast() {
    if (_paths.isEmpty) return null;
    final p = _paths.removeLast();
    _delete(p);
    return p;
  }

  /// Buang semua potongan (berkas dihapus) — setelah jahit, batal, atau ganti mode.
  void discardAll() {
    _paths.forEach(_delete);
    _paths.clear();
  }

  static void _delete(String p) {
    try {
      File(p).deleteSync();
    } catch (_) {}
  }
}
