import '../../core/models.dart';
import '../../core/storage.dart';
import '../../engine/source_manager.dart';

/// Custom build: makes the actress list open fast.
/// - pages are fetched once per session and shared (so they can be preloaded),
/// - the first pages are also kept on disk and shown instantly next time.
class ActressCache {
  ActressCache._();
  static final instance = ActressCache._();

  static const _source = 'missav';
  static const _feed = 'actresses';
  static const _perPage = 24;
  static const _keepPages = 3;

  final _store = JsonStore('actress_cache.json');
  final _pages = <int, Future<WorkPage>>{};
  final List<Map<String, String>> items = [];
  int pages = 0;
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final data = await _store.load();
      if (data is Map && data['items'] is List) {
        for (final e in data['items'] as List) {
          if (e is Map) {
            items.add({
              for (final entry in e.entries)
                entry.key.toString(): entry.value?.toString() ?? '',
            });
          }
        }
        pages = (data['pages'] as num?)?.toInt() ?? 0;
      }
    } catch (_) {
      items.clear();
      pages = 0;
    }
  }

  /// One shared request per page; a failed request can be retried.
  Future<WorkPage> page(int n) {
    final existing = _pages[n];
    if (existing != null) return existing;
    final future = SourceManager.instance.feed(_source, _feed, page: n);
    _pages[n] = future;
    future.catchError((Object _) {
      _pages.remove(n);
      return WorkPage(items: const [], page: n);
    });
    return future;
  }

  /// Start loading in the background (page 1 and 2) without waiting.
  void warm() {
    load().then((_) {
      page(1).then((_) {}, onError: (Object _) {});
      if (items.isEmpty) {
        page(2).then((_) {}, onError: (Object _) {});
      }
    });
  }

  /// Remember the first pages on disk for the next launch.
  void remember(List<Map<String, String>> list, int pageCount) {
    if (pageCount > _keepPages) return;
    items
      ..clear()
      ..addAll(list.take(_keepPages * _perPage));
    pages = pageCount;
    _store.save({'pages': pages, 'items': items});
  }
}
