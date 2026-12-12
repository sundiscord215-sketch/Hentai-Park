import 'package:flutter/material.dart';

import '../nav.dart';
import '../settings/settings_page.dart';

/// Wraps a list page so it opens on its own: no bottom bar, only a More (settings) button at the
/// bottom right.
class StandalonePage extends StatelessWidget {
  const StandalonePage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: child,
    floatingActionButton: FloatingActionButton.small(
      tooltip: 'More',
      onPressed: () => Nav.push(context, const SettingsPage()),
      child: const Icon(Icons.person_outline_rounded),
    ),
  );
}
