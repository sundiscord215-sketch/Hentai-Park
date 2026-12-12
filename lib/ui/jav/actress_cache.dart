import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/storage.dart';
import '../../engine/source_manager.dart';

class ActressEntry {
  const ActressEntry({
    required this.keyword,
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.search,
  });

  /// Name used for the aggregate search (the main Japanese name).
  final String keyword;

  /// Japanese name shown under the photo.
  final String title;

  /// English name shown under the Japanese one.
  final String subtitle;
  final String cover;

  /// Lower-cased text the search box matches against (all names and aliases).
  final String search;
}

/// Custom build: the actress list.
/// - ~900 of the most popular actresses ship inside the app, so the list and the search work
///   instantly and offline,
/// - the app then quietly loads the following pages from MissAV in the background and keeps them
///   on disk, so the list keeps growing the more the app is used.
class ActressCache extends ChangeNotifier {
  ActressCache._();
  static final instance = ActressCache._();

  static const _source = 'missav';
  static const _feed = 'actresses';

  /// Pages already covered by the bundled list.
  static const _bundledPages = 42;
  static const _pause = Duration(seconds: 3);

  final _store = JsonStore('actress_extra.json');
  final List<ActressEntry> all = [];
  final _seen = <String>{};
  final List<List<String>> _extra = [];
  int _nextPage = _bundledPages + 1;
  bool _loaded = false;
  bool _started = false;
  bool _done = false;
  Future<void>? _loading;

  bool get finished => _done;
  int get nextPage => _nextPage;

  static String _primary(String name) =>
      name.split(RegExp(r'[（(]')).first.trim();

  ActressEntry _entry(String jp, String en, String cover) {
    final title = _primary(jp);
    return ActressEntry(
      keyword: title.isEmpty ? jp : title,
      title: title.isEmpty ? jp : title,
      subtitle: en,
      cover: cover,
      search: '$jp $en'.toLowerCase(),
    );
  }

  bool _add(String jp, String en, String cover) {
    if (jp.isEmpty || !_seen.add(jp)) return false;
    all.add(_entry(jp, en, cover));
    return true;
  }

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final text = await rootBundle.loadString('assets/data/actresses.txt');
      for (final line in text.split('\n')) {
        final parts = line.trim().split('|');
        if (parts.length < 3) continue;
        _add(
          parts[0],
          parts[1],
          'https://d.surrit.com/actress/${parts[2]}-t.jpg',
        );
      }
    } catch (_) {}
    try {
      final data = await _store.load();
      if (data is Map) {
        _nextPage = (data['next'] as num?)?.toInt() ?? _nextPage;
        if (_nextPage <= _bundledPages) _nextPage = _bundledPages + 1;
        _done = data['done'] == true;
        final items = data['items'];
        if (items is List) {
          for (final e in items) {
            if (e is List && e.length >= 3) {
              final row = [for (final v in e) v?.toString() ?? ''];
              if (_add(row[0], row[1], row[2])) _extra.add(row);
            }
          }
        }
      }
    } catch (_) {
      _extra.clear();
    }
    _loaded = true;
    notifyListeners();
  }

  /// Start the quiet background loading of the next pages (once per app run).
  void startBackground() {
    if (_started) return;
    _started = true;
    load().then((_) => _crawl());
  }

  Future<void> _crawl() async {
    if (_done) return;
    await Future<void>.delayed(const Duration(seconds: 8));
    var unsaved = 0;
    var errors = 0;
    while (!_done) {
      try {
        final page = await SourceManager.instance.feed(
          _source,
          _feed,
          page: _nextPage,
        );
        errors = 0;
        if (page.items.isEmpty) {
          _done = true;
        } else {
          var added = false;
          for (final item in page.items) {
            final jp = item.title.trim();
            if (_add(jp, item.subtitle.trim(), item.cover)) {
              _extra.add([jp, item.subtitle.trim(), item.cover]);
              added = true;
            }
          }
          _nextPage += 1;
          if (!page.hasNext) _done = true;
          if (added) {
            unsaved += 1;
            notifyListeners();
          }
        }
        if (unsaved >= 5 || (_done && unsaved > 0)) {
          unsaved = 0;
          _save();
        }
      } catch (_) {
        errors += 1;
        await Future<void>.delayed(
          errors >= 5 ? const Duration(minutes: 5) : const Duration(seconds: 30),
        );
        continue;
      }
      await Future<void>.delayed(_pause);
    }
    _save();
  }

  void _save() {
    if (!_loaded) return;
    _store.save({'next': _nextPage, 'done': _done, 'items': _extra});
  }
}
