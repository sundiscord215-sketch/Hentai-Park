import 'dart:async';
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/localization.dart';
import '../../core/models.dart';
import '../../engine/cookie_store.dart';
import '../../engine/desktop_shutdown.dart';
import '../../engine/domains.dart';
import '../../engine/http_service.dart';
import '../../engine/source_manager.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets/error_view.dart';
import 'telegram_download.dart';
import 'x_quick_download.dart';

/// 在应用内浏览插件声明域内的原站页面（如排行榜商品页），使用该源的 Cookie 分区。
/// 离开声明域的链接不在此页打开，由用户选择是否交给系统浏览器。
class SourceWebPage extends StatefulWidget {
  const SourceWebPage({super.key, required this.source, required this.url});
  final String source;
  final Uri url;

  @override
  State<SourceWebPage> createState() => _SourceWebPageState();
}

class _SourceWebPageState extends State<SourceWebPage> {
  final _keepAlive = InAppWebViewKeepAlive();
  InAppWebViewController? _controller;
  TelegramSaver? _saver;
  void Function()? _unregister;
  double _progress = 0;
  String _title = '';
  bool _ready = false, _failed = false, _closed = false;

  bool _allowed(Uri? uri) {
    final manifest = SourceManager.instance.manifest(widget.source);
    if (_closed || uri == null || manifest == null) return false;
    if (!httpsDomainAddressAllowed(uri, declaredDomains(manifest.json))) {
      return false;
    }
    try {
      CookieStore.instance.checkBrowserUri(uri, widget.source);
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    _unregister = CookieStore.instance.registerBrowserSession((
      partition,
    ) async {
      if (partition != widget.source || !mounted) return;
      _closed = true;
      setState(() => _failed = true);
      await _controller?.stopLoading();
    });
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    if (!_allowed(widget.url)) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    try {
      CookieStore.instance.trackBrowserUri(widget.url, widget.source);
      if (SourceManager.instance.manifest(widget.source)?.exclusiveSession ==
          true) {
        await CookieStore.instance.replaceBrowserSession(
          widget.url,
          partition: widget.source,
        );
      } else {
        await CookieStore.instance.restoreToWebView(
          widget.url,
          partition: widget.source,
        );
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (mounted && !_closed) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _closed = true;
    _saver?.dispose();
    _unregister?.call();
    PendingDisposals.instance.add(
      InAppWebViewController.disposeKeepAlive(_keepAlive),
    );
    super.dispose();
  }

  Future<void> _external(Uri uri) async {
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened && mounted) context.toast(tr('无法打开原站'));
  }

  /// Hands the tweet that is open to the download source (a separate account) and opens its page.
  Future<void> _download(String via) async {
    final current = await _controller?.getUrl();
    final text = (current ?? WebUri.uri(widget.url)).toString();
    final match = RegExp(r'/status(?:es)?/(\d{5,25})').firstMatch(text);
    if (match == null) {
      if (mounted) context.toast('เปิดโพสต์ที่มีวิดีโอก่อน แล้วค่อยกดโหลด');
      return;
    }
    if (!mounted) return;
    await Nav.openRef(context, via, match.group(1)!);
  }

  var _diagShown = false;

  /// Runs the button script again after every page load (it guards against double install), then, a few
  /// seconds later, checks that buttons appeared and says why when they did not (shown once).
  Future<void> _injectButtons(InAppWebViewController c) async {
    try {
      await c.evaluateJavascript(source: xDownloadButtonScript);
      await Future<void>.delayed(const Duration(seconds: 7));
      if (!mounted || _closed || _diagShown) return;
      final r = await c.evaluateJavascript(source: xDownloadButtonCheck);
      if (r is String && r != 'ok' && mounted) {
        _diagShown = true;
        context.toast(r);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final via =
        SourceManager.instance.manifest(widget.source)?.siteDownloadVia ?? '';
    final name =
        SourceManager.instance.manifest(widget.source)?.name ?? widget.source;
    final immersive =
        SourceManager.instance.manifest(widget.source)?.siteImmersive ?? false;
    return PopScope(
      canPop: !immersive,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final c = _controller;
        if (c != null && await c.canGoBack()) {
          await c.goBack();
        } else if (mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
      appBar: immersive ? null : AppBar(
        title: Text(_title.isEmpty ? name : _title, maxLines: 1),
        actions: [
          if (via.isNotEmpty)
            IconButton(
              tooltip: 'โหลดวิดีโอ',
              icon: const Icon(Icons.download_rounded),
              onPressed: () => _download(via),
            ),
          IconButton(
            tooltip: tr('刷新'),
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _controller?.reload(),
          ),
          IconButton(
            tooltip: tr('在浏览器中打开'),
            icon: const Icon(Icons.open_in_browser_rounded),
            onPressed: () async {
              final current = await _controller?.getUrl();
              await _external(current?.uriValue ?? widget.url);
            },
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(3),
          child: _progress < 1 && !_failed
              ? LinearProgressIndicator(value: _progress, minHeight: 3)
              : const SizedBox(height: 3),
        ),
      ),
      body: _wrap(
        via,
        _failed
          ? SourceErrorView(
              source: widget.source,
              error: SourceError('NETWORK', '浏览器请求失败'),
              onRetry: () {
                if (_closed) return;
                setState(() {
                  _failed = false;
                  _ready = false;
                });
                unawaited(_prepare());
              },
            )
          : !_ready
          ? const Center(child: CircularProgressIndicator())
          : InAppWebView(
              keepAlive: _keepAlive,
              initialUrlRequest: URLRequest(url: WebUri.uri(widget.url)),
              initialSettings: InAppWebViewSettings(
                userAgent: HttpService.instance.userAgent,
                useShouldOverrideUrlLoading: true,
              ),
              initialUserScripts: UnmodifiableListView([
                if (widget.source == 'telegram')
                  UserScript(
                    source: telegramDownloadScript,
                    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
                    forMainFrameOnly: true,
                  ),
                if (via.isNotEmpty)
                  UserScript(
                    source: xDownloadButtonScript,
                    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
                    forMainFrameOnly: true,
                  ),
              ]),
              onWebViewCreated: (c) {
                _controller = c;
                if (widget.source == 'telegram') {
                  final saver = _saver ??= TelegramSaver(context);
                  c.addJavaScriptHandler(
                    handlerName: 'tgdl',
                    callback: (args) => saver.handle(args),
                  );
                }
                if (via.isEmpty) return;
                c.addJavaScriptHandler(
                  handlerName: 'pkdl',
                  callback: (args) async {
                    final id = args.isEmpty ? '' : args.first.toString();
                    if (!RegExp(r'^\d{5,25}$').hasMatch(id) || !mounted) {
                      return 'err';
                    }
                    return quickDownloadTweet(context, via, id);
                  },
                );
              },
              onTitleChanged: (_, title) {
                if (mounted) setState(() => _title = title ?? '');
              },
              onProgressChanged: (_, p) {
                if (mounted) setState(() => _progress = p / 100);
              },
              shouldOverrideUrlLoading: (_, action) async {
                final uri = action.request.url?.uriValue;
                if (!action.isForMainFrame || _allowed(uri)) {
                  if (uri != null && action.isForMainFrame) {
                    CookieStore.instance.trackBrowserUri(uri, widget.source);
                  }
                  return NavigationActionPolicy.ALLOW;
                }
                if (uri != null &&
                    (uri.scheme == 'https' || uri.scheme == 'http') &&
                    mounted) {
                  context.toast(
                    tr('该链接不属于此站点'),
                    action: SnackBarAction(
                      label: tr('在浏览器中打开'),
                      onPressed: () => _external(uri),
                    ),
                  );
                }
                return NavigationActionPolicy.CANCEL;
              },
              onLoadStop: (c, url) async {
                final uri = url?.uriValue;
                if (uri == null || !_allowed(uri)) return;
                if (via.isNotEmpty) unawaited(_injectButtons(c));
                await CookieStore.instance.importFromWebView(
                  uri,
                  partition: widget.source,
                );
              },
            ),
      ),
    ),
    );
  }

  /// Custom build, site sources with a download source (X): the page fills the screen; only a tiny floating
  /// button remains, and it opens a menu with the actions the app bar used to hold.
  Widget _wrap(String via, Widget child) {
    final manifest = SourceManager.instance.manifest(widget.source);
    if (!(manifest?.siteImmersive ?? false)) return child;
    return SafeArea(
      child: Stack(
        children: [
          Positioned.fill(child: child),
          if (_progress < 1 && !_failed)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(value: _progress, minHeight: 2),
            ),
          Positioned(
            top: 2,
            left: 2,
            child: Material(
              color: Colors.black54,
              shape: const CircleBorder(),
              child: PopupMenuButton<String>(
                tooltip: 'เมนู',
                padding: EdgeInsets.zero,
                iconSize: 16,
                constraints: const BoxConstraints(),
                icon: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.more_horiz, size: 16, color: Colors.white),
                ),
                onSelected: (v) async {
                  switch (v) {
                    case 'back':
                      final c = _controller;
                      if (c != null && await c.canGoBack()) {
                        await c.goBack();
                      } else if (mounted) {
                        Navigator.of(context).pop();
                      }
                    case 'reload':
                      await _controller?.reload();
                    case 'open':
                      final current = await _controller?.getUrl();
                      await _external(current?.uriValue ?? widget.url);
                    case 'download':
                      await _download(via);
                    case 'exit':
                      if (mounted) Navigator.of(context).pop();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'back', child: Text('ย้อนกลับ')),
                  const PopupMenuItem(value: 'reload', child: Text('รีเฟรช')),
                  if (via.isNotEmpty)
                    const PopupMenuItem(
                      value: 'download',
                      child: Text('โหลดโพสต์ที่เปิดอยู่'),
                    ),
                  const PopupMenuItem(
                    value: 'open',
                    child: Text('เปิดในเบราว์เซอร์'),
                  ),
                  PopupMenuItem(
                    value: 'exit',
                    child: Text('ออกจากหน้า ${manifest?.name ?? ''}'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
