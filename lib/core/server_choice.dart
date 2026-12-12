import 'package:flutter/foundation.dart';

/// Which player server (0 = main, 1 = backup 1, ...) is used for sources that list several per episode.
class ServerChoice {
  ServerChoice._();
  static final Map<String, ValueNotifier<int>> _map = {};
  static ValueNotifier<int> of(String source) =>
      _map.putIfAbsent(source, () => ValueNotifier<int>(0));
}
