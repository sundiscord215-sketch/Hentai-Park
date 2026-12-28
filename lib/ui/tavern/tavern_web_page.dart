import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../kit/kit.dart';
import '../nav.dart';
import '../theme.dart';

/// 第三方 AI 互动小说网站的入口列表；在应用内浏览器打开，API 密钥只在对方页面填写。
class TavernWebListPage extends StatelessWidget {
  const TavernWebListPage({super.key});

  static const _sites = <(String, String, String)>[
    ('Storio', 'ผู้ช่วยแต่งนิยายเชิงโต้ตอบ/นิยายภาพ บนเว็บ', 'https://storioai.com'),
    (
      'AI Visual Novel Engine',
      'นิยายภาพ AI ใช้คีย์ Gemini ของตัวเอง',
      'https://freeopenagi.pages.dev/',
    ),
    (
      'AI Roleplay Studio',
      'โรลเพลย์ ใช้คีย์ฟรีจาก Google AI Studio เก็บในเบราว์เซอร์',
      'https://jefri88.itch.io/bot-roleplay',
    ),
    ('LlamaGen', 'สร้าง/อ่านนิยายภาพ AI พร้อมภาพอนิเมะ', 'https://llamagen.ai/solutions/ai-visual-novel-generator'),
    ('Saylo', 'แชทเรื่องราว/โรลเพลย์บนเบราว์เซอร์', 'https://saylo.ai'),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('เว็บนิยาย AI')),
    body: ListView(
      padding: const EdgeInsets.all(Gap.page),
      children: [
        Text(
          'เว็บของบุคคลที่สาม ความเสถียรและนโยบายเนื้อหาแตกต่างกัน ถ้าต้องใส่ API คีย์ ให้ใส่ในหน้าเว็บของเขาเอง และควรใช้คีย์ที่จำกัดวงเงินได้',
          style: context.text.bodySmall?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Gap.m),
        for (final (name, note, url) in _sites)
          Card(
            child: ListTile(
              title: Text(name),
              subtitle: Text(note),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: () =>
                  Nav.push(context, TavernWebPage(title: name, url: url)),
            ),
          ),
      ],
    ),
  );
}

class TavernWebPage extends StatefulWidget {
  const TavernWebPage({super.key, required this.title, required this.url});
  final String title;
  final String url;
  @override
  State<TavernWebPage> createState() => _TavernWebPageState();
}

class _TavernWebPageState extends State<TavernWebPage> {
  InAppWebViewController? _controller;
  double _progress = 0;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final c = _controller;
      if (c != null && await c.canGoBack()) {
        await c.goBack();
      } else if (context.mounted) {
        Navigator.of(context).pop();
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'โหลดใหม่',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _controller?.reload(),
          ),
        ],
        bottom: _progress < 1
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _progress, minHeight: 2),
              )
            : null,
      ),
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri(widget.url)),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          mediaPlaybackRequiresUserGesture: false,
          allowsInlineMediaPlayback: true,
        ),
        onWebViewCreated: (c) => _controller = c,
        onProgressChanged: (_, value) {
          if (mounted) setState(() => _progress = value / 100);
        },
      ),
    ),
  );
}
