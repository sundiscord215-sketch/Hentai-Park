import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../core/localization.dart';
import '../nav.dart';
import '../theme.dart';
import 'hub_style.dart';
import 'taimanin_proxy.dart';

/// Taimanin viewers (RPGX / TABA / Otogi). The viewers and their data stay on the user's PC
/// (taimanin_server.py); this page only stores the PC's LAN address and opens the viewers.
class TaimaninPage extends StatefulWidget {
  const TaimaninPage({super.key});

  @override
  State<TaimaninPage> createState() => _TaimaninPageState();
}

class _TaimaninPageState extends State<TaimaninPage> {
  final _address = TextEditingController();

  static const _viewers = <(String, String)>[
    ('rpgx', 'RPGX Viewer'),
    ('taba', 'TABA Viewer'),
    ('otogi', 'Otogi'),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final saved = await TaimaninServer.loadSaved();
    if (mounted && _address.text.isEmpty) _address.text = saved;
  }

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  Future<void> _open(String route, String title) async {
    final upstream = TaimaninServer.parse(_address.text);
    if (upstream == null) {
      context.toast(tr('地址无效，只接受局域网 IP，例如 192.168.1.5:8890'));
      return;
    }
    await TaimaninServer.save('${upstream.host}:${upstream.port}');
    if (!mounted) return;
    await Nav.push(
      context,
      TaimaninViewerPage(upstream: upstream, route: route, title: title),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: HubStyle.bg,
    appBar: AppBar(
      backgroundColor: HubStyle.bg,
      foregroundColor: Colors.white,
    ),
    body: ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        const HubTitle('TAIMANIN'),
        const SizedBox(height: 16),
        TextField(
          controller: _address,
          keyboardType: TextInputType.url,
          autocorrect: false,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            labelText: tr('电脑地址'),
            hintText: '192.168.1.5:8890',
            helperText: tr('在电脑上运行 Taimanin 服务后，填写它显示的地址，例如 192.168.1.5:8890'),
            helperMaxLines: 3,
            labelStyle: const TextStyle(color: Colors.white70),
            hintStyle: const TextStyle(color: Colors.white30),
            helperStyle: const TextStyle(color: Colors.white54),
            enabledBorder: const OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white),
              borderRadius: BorderRadius.zero,
            ),
            focusedBorder: const OutlineInputBorder(
              borderSide: BorderSide(color: HubStyle.purple),
              borderRadius: BorderRadius.zero,
            ),
          ),
        ),
        const SizedBox(height: 20),
        GridView.count(
          crossAxisCount: 2,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.25,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (var i = 0; i < _viewers.length; i++)
              HubCard(
                index: i + 1,
                icon: Icons.auto_stories_outlined,
                title: _viewers[i].$2,
                onTap: () => unawaited(_open(_viewers[i].$1, _viewers[i].$2)),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Opens one viewer inside the app. The WebView only ever talks to a loopback proxy.
class TaimaninViewerPage extends StatefulWidget {
  const TaimaninViewerPage({
    super.key,
    required this.upstream,
    required this.route,
    required this.title,
  });

  final Uri upstream;
  final String route;
  final String title;

  @override
  State<TaimaninViewerPage> createState() => _TaimaninViewerPageState();
}

class _TaimaninViewerPageState extends State<TaimaninViewerPage> {
  late final TaimaninProxy _proxy = TaimaninProxy(widget.upstream);
  InAppWebViewController? _controller;
  Uri? _start;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    // The viewers are desktop-style pages: show them sideways and full screen.
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]),
    );
    unawaited(
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
    );
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      final url = await _proxy.start(widget.route);
      if (mounted) setState(() => _start = url);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    unawaited(_proxy.close());
    unawaited(SystemChrome.setPreferredOrientations(const []));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  bool _insideProxy(Uri? uri) =>
      uri != null &&
      _start != null &&
      uri.scheme == 'http' &&
      uri.host == _start!.host &&
      uri.port == _start!.port;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final controller = _controller;
      if (controller != null && await controller.canGoBack()) {
        await controller.goBack();
      } else if (mounted) {
        Navigator.of(context).pop();
      }
    },
    child: Scaffold(
      backgroundColor: HubStyle.bg,
      appBar: AppBar(
        backgroundColor: HubStyle.bg,
        foregroundColor: Colors.white,
        title: Text(widget.title),
        toolbarHeight: 40,
      ),
      body: _failed
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('无法连接电脑，请确认电脑已开机、服务正在运行，并且与手机在同一 Wi-Fi'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: () {
                        // The WebView is rebuilt (fresh load) when the error view goes away.
                        _controller = null;
                        setState(() => _failed = false);
                        if (_start == null) unawaited(_open());
                      },
                      child: Text(tr('重试')),
                    ),
                  ],
                ),
              ),
            )
          : _start == null
          ? const Center(child: CircularProgressIndicator())
          : InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri.uri(_start!)),
              initialSettings: InAppWebViewSettings(
                useShouldOverrideUrlLoading: true,
                mediaPlaybackRequiresUserGesture: false,
              ),
              onWebViewCreated: (c) => _controller = c,
              shouldOverrideUrlLoading: (_, action) async =>
                  _insideProxy(action.request.url?.uriValue)
                  ? NavigationActionPolicy.ALLOW
                  : NavigationActionPolicy.CANCEL,
              onReceivedError: (_, request, error) {
                if ((request.isForMainFrame ?? false) && mounted) {
                  setState(() => _failed = true);
                }
              },
              onReceivedHttpError: (_, request, response) {
                if ((request.isForMainFrame ?? false) &&
                    (response.statusCode ?? 0) >= 500 &&
                    mounted) {
                  setState(() => _failed = true);
                }
              },
            ),
    ),
  );
}
