import 'package:flutter/material.dart';

import '../../core/localization.dart';
import '../../core/section.dart';
import 'hub_style.dart';

/// Two tabs (general / NSFW) that switch the area shown by every list page.
class SectionTabs extends StatelessWidget {
  const SectionTabs({super.key, this.dark = false});

  /// Use the fixed dark/purple colors of the hub home page.
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = dark ? HubStyle.purple : scheme.primary;
    final on = dark ? Colors.white : scheme.onSurface;
    final off = dark ? Colors.white54 : scheme.onSurfaceVariant;
    final line = dark ? const Color(0xFF3A3A3C) : scheme.outlineVariant;
    return ValueListenableBuilder<Section>(
      valueListenable: Sections.current,
      builder: (context, current, _) {
        Widget tab(Section s, String label) {
          final selected = current == s;
          return Expanded(
            child: InkWell(
              onTap: () => Sections.current.value = s,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(vertical: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: selected ? accent : line,
                      width: 2,
                    ),
                  ),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? on : off,
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          );
        }

        return Row(
          children: [
            tab(Section.general, tr('通用')),
            tab(Section.nsfw, 'NSFW'),
            tab(Section.og, 'OG'),
          ],
        );
      },
    );
  }
}
