import 'package:flutter/material.dart';

/// Custom build: dark + purple "template" look used by the category hub.
class HubStyle {
  static const bg = Color(0xFF1C1C1E);
  static const panel = Color(0xFF242426);
  static const purple = Color(0xFFA56BFF);
}

class HubTitle extends StatelessWidget {
  const HubTitle(this.text, {super.key, this.size = 44});
  final String text;
  final double size;
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: text),
        const TextSpan(
          text: '.',
          style: TextStyle(color: HubStyle.purple),
        ),
      ],
    ),
    style: TextStyle(
      color: Colors.white,
      fontSize: size,
      fontWeight: FontWeight.w600,
      height: 1,
    ),
  );
}

/// Outlined numbered card (.01, .02 ...) as in the template.
class HubCard extends StatelessWidget {
  const HubCard({
    super.key,
    required this.index,
    required this.icon,
    required this.title,
    this.subtitle = '',
    required this.onTap,
  });
  final int index;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      decoration: BoxDecoration(border: Border.all(color: Colors.white)),
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              child: Text(
                '.${index.toString().padLeft(2, '0')}',
                style: const TextStyle(
                  color: HubStyle.bg,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 22, 8, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 28, color: HubStyle.purple),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Container(width: 16, height: 2, color: HubStyle.purple),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
