import 'package:flutter/foundation.dart';

import 'og_sources.dart';

/// Custom build: the app is split into a general area and an NSFW area.
/// Every page that lists content (home, history, downloads, starred) shows only the
/// area that is currently selected. The app always starts in the general area.
enum Section { general, nsfw, og }

class Sections {
  Sections._();

  /// Sources that belong to the general area. Everything else is NSFW.
  /// Add normal manga / anime source keys here when they are installed.
  static const generalSources = <String>{
    'gomangax',
    'upmanga',
    'nekopost',
    'anifume',
    'overmovies',
  };

  static final current = ValueNotifier<Section>(Section.general);

  static Section of(String source) =>
      generalSources.contains(source) ? Section.general : Section.nsfw;

  /// Whether [source] belongs to the area that is selected right now.
  static bool showing(String source) {
    if (ogOnlySources.contains(source)) return current.value == Section.og;
    return current.value == Section.og || of(source) == current.value;
  }
}

/// Lets the home page switch the bottom navigation tab (downloads, starred).
class ShellNav {
  ShellNav._();
  static void Function(int tab)? goTab;
}
