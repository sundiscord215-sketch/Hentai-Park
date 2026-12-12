import 'package:flutter/foundation.dart';

import '../../core/storage.dart';

/// Custom build: locally starred actresses (name used for search + photo).
class ActressStars extends ChangeNotifier {
  ActressStars._();
  static final instance = ActressStars._();

  final _store = JsonStore('actress_stars.json');
  final List<Map<String, String>> _items = [];
  bool _loaded = false;

  List<Map<String, String>> get items => List.unmodifiable(_items);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final data = await _store.load();
    if (data is List) {
      for (final e in data) {
        if (e is Map) {
          _items.add({
            for (final entry in e.entries)
              entry.key.toString(): entry.value?.toString() ?? '',
          });
        }
      }
      notifyListeners();
    }
  }

  bool has(String keyword) => _items.any((e) => e['keyword'] == keyword);

  void toggle({
    required String keyword,
    required String title,
    required String cover,
    String subtitle = '',
  }) {
    final index = _items.indexWhere((e) => e['keyword'] == keyword);
    if (index >= 0) {
      _items.removeAt(index);
    } else {
      _items.insert(0, {
        'keyword': keyword,
        'title': title,
        'subtitle': subtitle,
        'cover': cover,
      });
    }
    _store.save(_items);
    notifyListeners();
  }
}
