import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/document_saver.dart' show deleteSessionFiles;

import 'quad.dart';
import 'scan_page.dart';

export 'scan_page.dart' show PageFilter;

class ScanSession {
  const ScanSession({this.pages = const [], this.filter = PageFilter.document, this.firstShotAt});

  final List<ScanPage> pages;
  final PageFilter filter;

  /// Waktu jepretan pertama, untuk stopwatch "Total waktu".
  final DateTime? firstShotAt;

  ScanSession copyWith({List<ScanPage>? pages, PageFilter? filter, DateTime? firstShotAt}) => ScanSession(
        pages: pages ?? this.pages,
        filter: filter ?? this.filter,
        firstShotAt: firstShotAt ?? this.firstShotAt,
      );
}

class ScanSessionNotifier extends Notifier<ScanSession> {
  @override
  ScanSession build() => const ScanSession();

  void add(ScanPage page, {DateTime? at}) => state = state.copyWith(
        pages: [...state.pages, page],
        firstShotAt: state.firstShotAt ?? at ?? DateTime.now(),
      );

  void remove(String id) => state = state.copyWith(pages: state.pages.where((p) => p.id != id).toList());

  /// Memindahkan halaman di [from] sehingga berakhir di indeks [to].
  void reorder(int from, int to) {
    final list = [...state.pages];
    final p = list.removeAt(from);
    list.insert(to.clamp(0, list.length), p);
    state = state.copyWith(pages: list);
  }

  void rotate(String id) => _update(id, (p) => p.copyWith(rotation: (p.rotation + 90) % 360));

  void setQuad(String id, Quad q) => _update(id, (p) => p.copyWith(quad: q));

  void replace(ScanPage page) => _update(page.id, (_) => page);

  void setFilter(PageFilter f) => state = state.copyWith(filter: f);

  /// Mulai sesi baru; berkas halaman yang belum disimpan ikut dihapus.
  void reset() {
    deleteSessionFiles(state.pages);
    state = const ScanSession();
  }

  void _update(String id, ScanPage Function(ScanPage) fn) =>
      state = state.copyWith(pages: [for (final p in state.pages) p.id == id ? fn(p) : p]);
}

final scanSessionProvider = NotifierProvider<ScanSessionNotifier, ScanSession>(ScanSessionNotifier.new);
