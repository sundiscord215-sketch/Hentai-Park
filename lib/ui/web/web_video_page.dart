import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

import '../../core/app_lock.dart';
import '../../core/app_log.dart';
import '../../core/app_visibility.dart';
import '../../core/localization.dart';
import '../../core/models.dart';
import '../../core/settings.dart';
import '../../core/storage.dart';
import '../../library/downloads.dart';
import '../../library/web_video_batch.dart';
import '../../engine/age_confirmation.dart';
import '../../engine/browser_interaction.dart';
import '../../engine/desktop_shutdown.dart';
import '../../engine/domains.dart';
import '../../engine/http_service.dart';
import '../../engine/platform_bridge.dart';
import '../../engine/source_manager.dart';
import '../../library/library.dart';
import '../../video/playback_release.dart';
import '../kit/immersive.dart';
import 'frame_ui_script.dart';
import '../nav.dart';
import '../theme.dart';
import '../video/video_controls.dart';
import '../video/video_layout.dart';
import '../widgets/content_translation.dart';
import '../widgets/error_view.dart';
import 'web_playback_policy.dart';

/// 独立临时浏览器会话；没有源 HTTP、Cookie 或下载桥接。
class WebVideoPage extends StatefulWidget {
  const WebVideoPage({super.key, required this.work, this.episodeId});
  final WorkDetail work;
  final String? episodeId;

  @override
  State<WebVideoPage> createState() => _WebVideoPageState();
}

class _WebVideoPageState extends State<WebVideoPage>
    with WidgetsBindingObserver, RouteAware {
  static const _platform = MethodChannel('hentai_park/platform');
  static const _pauseHiddenMedia = r'''
    (() => {
      document.addEventListener('visibilitychange', () => {
        if (document.hidden) {
          document.querySelectorAll('video,audio').forEach(media => media.pause());
        }
      });
      document.addEventListener('play', event => {
        if (document.hidden && event.target instanceof HTMLMediaElement) {
          event.target.pause();
        }
      }, true);
    })();
  ''';
  WebPlaybackPolicy? _policy;
  InAppWebViewController? _controller;
  final Set<String> _loggedHosts = {};

  void _log(String outcome, {String stage = 'page', Uri? uri, int? status}) {
    final host = uri?.host ?? '';
    AppLog.debug({
      'event': 'web_video',
      'level': 'debug',
      'stage': stage,
      'outcome': outcome,
      if (host.isNotEmpty) 'host': host,
      if (status != null) 'status': status,
    });
  }
  InAppWebViewKeepAlive? _keepAlive;
  String? _androidProfile;
  WebViewEnvironment? _environment;
  Directory? _profileDirectory;
  Object? _error;
  double _progress = 0;
  bool _ready = false;
  bool _fullscreen = false;
  bool _found = false;
  bool _downloading = false;
  double? _dlProgress;
  bool _qualityLogged = false;
  String? _episode;
  bool _uiShown = false;
  bool _stalled = false;
  bool _srcLogged = false;
  bool _kicked = false;
  bool _autoPlayed = false;

  List<Chapter> get _chapters => widget.work.chapters ?? const <Chapter>[];

  int get _episodeIndex {
    final id = _episode ?? widget.episodeId;
    final i = id == null ? -1 : _chapters.indexWhere((c) => c.id == id);
    return i < 0 && _chapters.isNotEmpty ? 0 : i;
  }

  String get _episodeTitle {
    final i = _episodeIndex;
    return i >= 0 && i < _chapters.length ? _chapters[i].title : '';
  }

  void _step(int delta) {
    final i = _episodeIndex + delta;
    if (i < 0 || i >= _chapters.length) {
      context.toast(delta < 0 ? 'นี่คือตอนแรกแล้ว' : 'นี่คือตอนล่าสุดแล้ว');
      return;
    }
    _log('started', stage: 'open');
    _episode = _chapters[i].id;
    unawaited(_load());
  }
  Timer? _poll;
  final GlobalKey _webKey = GlobalKey();
  int _autoTaps = 0;
  bool _veil = true;
  DateTime? _tapClock;
  DateTime? _lastTap;
  ModalRoute<dynamic>? _route;
  bool _visible = true;
  Future<void> _routeClosing = Future.value();
  Map<String, dynamic>? _routePlayback;
  Timer? _restoreRetry;
  CancelToken? _loadRequest;
  Future<void> _playbackUpdates = Future.value();
  int _generation = 0;
  int _documentGeneration = 0;
  Timer? _accessPoll;
  bool _accessChecking = false;
  BrowserAccessDocument _accessDocument = BrowserAccessDocument();
  int? _httpError;

  void _resetAccess() {
    _restoreRetry?.cancel();
    _documentGeneration++;
    _accessPoll?.cancel();
    _accessPoll = null;
    _accessDocument = BrowserAccessDocument();
    _httpError = null;
  }

  void _checkAccess(InAppWebViewController c, InAppWebViewKeepAlive session) {
    _accessPoll?.cancel();
    final generation = _documentGeneration;
    final deadline = DateTime.now().add(const Duration(seconds: 45));
    bool current() =>
        _active(c, session) &&
        generation == _documentGeneration &&
        _error == null &&
        !AppLock.instance.locked &&
        (WidgetsBinding.instance.lifecycleState == null ||
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed);
    Future<void> inspect() async {
      if (!current() ||
          _accessChecking ||
          AppLock.instance.locked ||
          (WidgetsBinding.instance.lifecycleState != null &&
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed)) {
        return;
      }
      if (DateTime.now().isAfter(deadline)) {
        _accessPoll?.cancel();
        // 保留可见页面，让用户继续完成无法自动处理的验证。
        return;
      }
      _accessChecking = true;
      try {
        final url = (await c.getUrl())?.toString();
        final uri = Uri.tryParse(url ?? '');
        if (!current() || uri == null || !_policy!.allowsMainFrame(uri)) return;
        final manifest = SourceManager.instance.manifest(widget.work.source);
        final confirmation =
            manifest != null &&
                hostInDomains(uri.host, declaredDomains(manifest.json))
            ? AgeConfirmationConfig.fromNetwork(manifest.network)
            : null;
        final result = await _accessDocument.inspect(
          c,
          url: url!,
          current: current,
          confirmation: confirmation,
          confirmAdult: AppSettings.instance.adultConfirmed,
          httpError: _httpError,
        );
        if (!current()) return;
        if (result != BrowserAccessState.waiting) {
          _accessPoll?.cancel();
          if (result == BrowserAccessState.failed) _failed();
        }
      } catch (_) {
        // 不隐藏仍可由用户操作的验证页面，也不重复提交网页请求。
      } finally {
        _accessChecking = false;
      }
    }

    _accessPoll = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => unawaited(inspect()),
    );
    unawaited(inspect());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppLock.instance.addListener(_lockChanged);
    unawaited(_load());
  }

  Future<void> _release(
    InAppWebViewKeepAlive? session,
    dynamic id,
    WebViewEnvironment? environment,
    Directory? profile,
  ) async {
    try {
      if (session != null) {
        if (Platform.isAndroid && id is String) {
          await _platform.invokeMethod('releaseWebVideo', id);
        } else {
          await InAppWebViewController.disposeKeepAlive(session);
        }
      }
    } catch (_) {
      // 页面销毁时不得清除共享 Cookie 或默认 WebView 数据。
    }
    try {
      await environment?.dispose();
    } catch (_) {}
    try {
      if (profile != null && await profile.exists()) {
        await profile.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<void> _load() {
    return PendingDisposals.instance.watch(() async {
      if (!_visible) return;
      _loadRequest?.cancel('web video reloaded');
      final request = _loadRequest = CancelToken();
      final generation = ++_generation;
      _resetAccess();
      final old = _keepAlive;
      final oldEnvironment = _environment;
      final oldProfile = _profileDirectory;
      final id = _controller?.getViewId();
      _controller = null;
      _keepAlive = null;
      _androidProfile = null;
      _environment = null;
      _profileDirectory = null;
      _poll?.cancel();
      setState(() {
        _policy = null;
        _error = null;
        _ready = false;
        _found = false;
        _uiShown = false;
        _stalled = false;
        _srcLogged = false;
        _kicked = false;
        _qualityLogged = false;
        _autoPlayed = false;
        _progress = 0;
      });
      await _release(old, id, oldEnvironment, oldProfile);
      await _routeClosing;
      await PlaybackRelease.ready;
      if (!mounted || !_visible || generation != _generation) return;
      WebViewEnvironment? environment;
      Directory? profile;
      try {
        final target = await SourceManager.instance.webVideo(
          widget.work.source,
          widget.work.id,
          episodeId: _episode ?? widget.episodeId,
          cancelToken: request,
        );
        if (!mounted || !_visible || generation != _generation) return;
        final policy = WebPlaybackPolicy.fromJson(target);
        if (!Platform.isAndroid && !Platform.isIOS) {
          throw SourceError('UNSUPPORTED', '当前设备暂不支持应用内网页播放');
        }
        if (!mounted || !_visible || generation != _generation) {
          await _release(null, null, environment, profile);
          return;
        }
        setState(() {
          _environment = environment;
          _profileDirectory = profile;
          _policy = policy;
          _keepAlive = InAppWebViewKeepAlive();
          _androidProfile = Platform.isAndroid
              ? 'park_web_video_${const Uuid().v4()}'
              : null;
        });
      } catch (error) {
        await _release(null, null, environment, profile);
        if (!mounted || generation != _generation) return;
        setState(
          () => _error = error is FormatException
              ? SourceError('PARSE', '播放器地址无效')
              : error,
        );
      }
    }());
  }

  Future<void> _created(
    InAppWebViewController controller,
    WebPlaybackPolicy policy,
    InAppWebViewKeepAlive session,
  ) async {
    if (!mounted || !identical(session, _keepAlive)) {
      await _release(session, controller.getViewId(), null, null);
      return;
    }
    _controller = controller;
    try {
      if (Platform.isAndroid &&
          await _platform.invokeMethod<bool>('isolateWebVideo', {
                'id': controller.getViewId(),
                'profile': _androidProfile,
              }) !=
              true) {
        throw SourceError('UNSUPPORTED', '请更新 Android System WebView 后重试网页播放');
      }
      if (Platform.isIOS &&
          await MethodChannel(
                'com.pichillilorenzo/flutter_inappwebview_${controller.getViewId()}',
              ).invokeMethod<bool>('parkPrivateVideo') !=
              true) {
        throw SourceError('UNSUPPORTED', '当前设备暂不支持应用内网页播放');
      }
      if (!mounted || !identical(session, _keepAlive)) return;
      _ready = true;
      _log('ready', stage: 'open');
      if (policy.embedFrame && policy.referer != null) {
        final src = const HtmlEscape(HtmlEscapeMode.attribute).convert(
          policy.url.toString(),
        );
        await controller.loadData(
          data:
              '<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>'
              '<body style="margin:0;background:#000"><iframe src="$src" allowfullscreen '
              'allow="autoplay; fullscreen; encrypted-media" '
              'style="position:fixed;inset:0;width:100%;height:100%;border:0"></iframe></body></html>',
          baseUrl: WebUri(policy.referer!),
          historyUrl: WebUri(policy.referer!),
        );
      } else {
        await controller.loadUrl(
          urlRequest: URLRequest(
            url: WebUri(policy.url.toString()),
            headers: policy.referer == null
                ? null
                : {'Referer': policy.referer!},
          ),
        );
      }
      if (policy.script != null) _startPoll(controller, session);
      Library.instance.recordVisit(widget.work.toItem());
      _syncLifecycle();
    } catch (error) {
      if (mounted && identical(session, _keepAlive)) {
        setState(
          () => _error = error is SourceError
              ? error
              : SourceError('NETWORK', '浏览器请求失败'),
        );
      }
    }
  }


  /// Page-to-app messages can be unavailable, so ask the page directly whether the injected script finished.
  int _code(Map st) =>
      ((st['ex'] as num? ?? 0).toInt() * 100) +
      ((st['rs'] as num? ?? 0).toInt().clamp(0, 9) * 10) +
      (st['ns'] as num? ?? 0).toInt().clamp(0, 9);

  /// Returns the player page without its 3-second pre-roll ad, fetched with this site as referer.
  /// Any failure returns null so the page loads normally.
  Future<WebResourceResponse?> _rewritePlayer(
    WebPlaybackPolicy policy,
    WebResourceRequest request,
  ) async {
    try {
      final host = policy.rewritePlayer!;
      final uri = request.url;
      if (request.isForMainFrame == true ||
          (request.method ?? 'GET') != 'GET' ||
          uri.scheme != 'https' ||
          !hostInDomains(uri.host, {host}) ||
          !RegExp(r'^/(?:tv|mv|movie)/[^/]+(?:/[^/]+)?/?$').hasMatch(uri.path)) {
        return null;
      }
      _log('hit', stage: 'rewrite', uri: uri);
      final referer = policy.referer ?? '${policy.url.scheme}://${policy.url.host}/';
      final res = await Dio().getUri<String>(
        uri,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (s) => s == 200,
          sendTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          headers: {
            'Referer': referer,
            'Accept': 'text/html,application/xhtml+xml',
            'User-Agent': HttpService.instance.userAgent,
          },
        ),
      );
      var html = res.data ?? '';
      if (!html.contains('showVastAd') || !html.contains('startPlayEmbed')) {
        _log('missing', stage: 'rewrite', uri: uri);
        return null;
      }
      const inject =
          '<style>#vast-ad-overlay{display:none!important}</style>'
          '<script>(function(){var orig=window.startActualPlayback;'
          'window.startActualPlayback=function(){'
          'var ab=document.getElementById("sv-ab");'
          'if(ab){window.isPlayerStarted=true;try{showServers();}catch(e){}ab.click();}'
          'else if(orig){orig();}};'
          'window.showVastAd=function(){window.startActualPlayback();};'
          'setTimeout(function(){try{startPlayEmbed();}catch(e){}},300);})();</script>';
      final end = html.lastIndexOf(RegExp('</body>', caseSensitive: false));
      html = end < 0
          ? html + inject
          : html.replaceRange(end, end, inject);
      return WebResourceResponse(
        contentType: 'text/html',
        contentEncoding: 'utf-8',
        statusCode: 200,
        reasonPhrase: 'OK',
        data: Uint8List.fromList(utf8.encode(html)),
      );
    } catch (_) {
      _log('blocked', stage: 'rewrite');
      return null;
    }
  }

  /// Some players only start after a real touch. If nothing is playing a few
  /// seconds after the player is found, send one genuine tap to the middle of
  /// the video (at most twice), through Flutter's own pointer pipeline.
  Future<void> _autoTap(Object? st) async {
    final playing = st is Map && (st['paused'] == false || ((st['t'] as num? ?? 0) > 0));
    final now = DateTime.now();
    _tapClock ??= now;
    if (_veil && (playing || now.difference(_tapClock!) > const Duration(seconds: 25))) {
      if (mounted) setState(() => _veil = false);
    }
    if (playing) _autoTaps = 99;
    if (_autoTaps >= 2 || _fullscreen) return;
    final wait = Duration(seconds: _autoTaps == 0 ? 3 : 8);
    if (_autoTaps == 0 ? now.difference(_tapClock!) < wait : now.difference(_lastTap ?? _tapClock!) < wait) return;
    final box = _webKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final pos = box.localToGlobal(box.size.center(Offset.zero));
    _autoTaps++;
    _lastTap = now;
    final id = 7000 + _autoTaps;
    GestureBinding.instance.handlePointerEvent(PointerAddedEvent(position: pos, pointer: id));
    GestureBinding.instance.handlePointerEvent(PointerDownEvent(position: pos, pointer: id));
    await Future<void>.delayed(const Duration(milliseconds: 70));
    GestureBinding.instance.handlePointerEvent(PointerUpEvent(position: pos, pointer: id));
    _log('hit', stage: 'complete', status: _autoTaps);
  }

  void _startPoll(InAppWebViewController controller, InAppWebViewKeepAlive session) {
    _poll?.cancel();
    _autoTaps = 0;
    _tapClock = null;
    _lastTap = null;
    _veil = true;
    var ticks = 0;
    var mediaTries = 0;
    _srcLogged = false;
    _kicked = false;
    _poll = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
      ticks++;
      if (!_active(controller, session)) {
        timer.cancel();
        return;
      }
      try {
        if (!_found) {
          final r = await controller.evaluateJavascript(
            source: "document.querySelector('iframe.__pkf') ? 1 : 0",
          );
          if (!_active(controller, session)) return;
          if ('$r' == '1') {
            _log('hit', stage: 'open');
            setState(() {
              _found = true;
              _progress = 1;
            });
          } else if (ticks >= 40) {
            _log('missing', stage: 'open');
            setState(() => _found = true);
            timer.cancel();
          }
          return;
        }
        final raw = await controller.evaluateJavascript(
          source:
              "(function(){var c=window.__pkCmd||'';window.__pkCmd='';return JSON.stringify({c:c,s:window.__pkState||null})})()",
        );
        if (!_active(controller, session)) return;
        final data = jsonDecode('${raw ?? 'null'}');
        if (data is! Map) return;
        if (data['c'] == 'fs') _setFullscreen(!_fullscreen);
        final st = data['s'];
        if (_policy?.frameUi == true) await _autoTap(st);
        if (st is! Map) return;
        final shown = st['ui'] == true;
        if (shown != _uiShown) setState(() => _uiShown = shown);
        final ql = (st['ql'] as num? ?? 0).toInt();
        if (!_qualityLogged && ql > 0) {
          _qualityLogged = true;
          _log('ready', stage: 'page', status: ql);
        }
        final src = '${st['src'] ?? ''}';
        final ready = (st['rs'] as num? ?? 0) >= 2;
        mediaTries++;
        if (!_srcLogged && src.isNotEmpty) {
          _srcLogged = true;
          final uri = Uri.tryParse(src);
          if (uri != null && uri.host.isNotEmpty) _log('hit', stage: 'page', uri: uri);
        }
        if (!_autoPlayed && ready) {
          _autoPlayed = true;
          if (st['paused'] == true) {
            await controller.evaluateJavascript(
              source: 'window.__pkPlay && window.__pkPlay()',
            );
          }
        }
        if (ready || (st['t'] as num? ?? 0) > 0) {
          mediaTries = 0;
          _kicked = false;
          if (_stalled) setState(() => _stalled = false);
        } else if (mediaTries == 16 && !_kicked) {
          _kicked = true;
          _log('waiting', stage: 'page', status: _code(st));
          await controller.evaluateJavascript(
            source: 'window.__pkPlay && window.__pkPlay()',
          );
        } else if (mediaTries >= 32 && !_stalled) {
          _log('failure', stage: 'page', status: _code(st));
          setState(() => _stalled = true);
        }
      } catch (_) {}
    });
  }

  void _lockChanged() => _syncLifecycle();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (identical(route, _route)) return;
    Nav.routeObserver.unsubscribe(this);
    _route = route;
    _visible = route?.isCurrent ?? true;
    if (route is PageRoute<dynamic>) Nav.routeObserver.subscribe(this, route);
    _syncLifecycle();
  }

  @override
  void didPushNext() {
    _visible = false;
    _suspendRoute();
  }

  @override
  void didPopNext() {
    _visible = true;
    unawaited(
      PlatformBridge.applyVideoFullscreen(
        _fullscreen,
        keepNavigationBar:
            MediaQuery.orientationOf(context) == Orientation.portrait,
      ),
    );
    unawaited(_load());
  }

  @override
  void didPop() {
    _visible = false;
    _suspendRoute();
  }

  void _suspendRoute() {
    _loadRequest?.cancel('web video route covered');
    _generation++;
    _resetAccess();
    final controller = _controller;
    final session = _keepAlive;
    final environment = _environment;
    final profile = _profileDirectory;
    final id = controller?.getViewId();
    _controller = null;
    _keepAlive = null;
    _androidProfile = null;
    _environment = null;
    _profileDirectory = null;
    _policy = null;
    _ready = false;
    final previous = _routeClosing;
    _routeClosing = () async {
      await previous;
      try {
        final value = await controller
            ?.evaluateJavascript(
              source: '''
          (() => { function read(w) {
            try {
              const v = w.document.querySelector('video,audio');
              if (v) { const s = {position: v.currentTime, paused: v.paused}; v.pause(); return s; }
              for (let i = 0; i < w.frames.length; i++) { const s = read(w.frames[i]); if (s) return s; }
            } catch (_) {} return null;
          } return read(window); })();
        ''',
            )
            .timeout(const Duration(seconds: 2));
        if (value is Map) _routePlayback ??= value.cast<String, dynamic>();
      } catch (_) {
        // 跨域或原站自定义播放器不能读取位置时，仍必须释放网页会话。
      } finally {
        await _release(session, id, environment, profile);
      }
    }();
    PendingDisposals.instance.add(_routeClosing);
    PlaybackRelease.track(_routeClosing);
    if (mounted) setState(() {});
  }

  bool get _shouldPause =>
      !_visible ||
      _error != null ||
      AppLock.instance.locked ||
      !isAppVisible(WidgetsBinding.instance.lifecycleState);

  Future<void> _restoreRoutePlayback(
    InAppWebViewController controller, {
    int missingAttempts = 0,
  }) async {
    final state = _routePlayback;
    final document = _documentGeneration;
    bool current() =>
        mounted &&
        !_shouldPause &&
        identical(controller, _controller) &&
        identical(state, _routePlayback) &&
        document == _documentGeneration;
    if (state == null || !current()) return;
    try {
      _restoreRetry?.cancel();
      final result = await controller.evaluateJavascript(
        source:
            '''
          (() => {
            const state = ${jsonEncode(state)};
            function restore(w) {
              try {
                if (w.document.hidden) return 'waiting';
                const media = w.document.querySelector('video,audio');
                if (media) {
                  if (!media.readyState) return 'waiting';
                  media.currentTime = state.position;
                  if (state.paused) media.pause();
                  else if (media.paused) media.play().catch(() => {});
                  return media.paused === state.paused ? 'applied' : 'blocked';
                }
                for (let i = 0; i < w.frames.length; i++) {
                  const result = restore(w.frames[i]);
                  if (result) return result;
                }
              } catch (_) {}
              return null;
            }
            return restore(window);
          })();
        ''',
      );
      if (!current()) return;
      if (result == 'applied') {
        _routePlayback = null;
      } else if (result == 'waiting' ||
          result == null && missingAttempts < 30) {
        // 网页可能稍后才插入媒体；已有媒体的元数据可以更晚到达。
        _restoreRetry = Timer(const Duration(seconds: 1), () {
          _playbackUpdates = _playbackUpdates.then((_) async {
            if (current()) {
              await _restoreRoutePlayback(
                controller,
                missingAttempts: result == null ? missingAttempts + 1 : 0,
              );
            }
          });
        });
      }
    } catch (_) {}
  }

  void _syncLifecycle() {
    final controller = _controller;
    if (controller == null || !_ready) return;
    _playbackUpdates = _playbackUpdates.then((_) async {
      if (!mounted || !identical(controller, _controller) || !_ready) return;
      _restoreRetry?.cancel();
      final paused = _shouldPause;
      await _setPaused(controller, paused);
      if (!paused && mounted) await _restoreRoutePlayback(controller);
    });
  }

  Future<void> _setPaused(
    InAppWebViewController controller,
    bool paused,
  ) async {
    if (paused) {
      try {
        await controller.evaluateJavascript(
          source: '''
          (() => { function pause(w) {
            try { w.document.querySelectorAll('video,audio').forEach(v => v.pause());
              for (let i=0; i<w.frames.length; i++) pause(w.frames[i]); } catch (_) {}
          } pause(window); })();
        ''',
        );
      } catch (_) {}
    }
    try {
      if (paused) {
        if (Platform.isAndroid) await controller.pause();
        if (Platform.isIOS) {
          await controller.setAllMediaPlaybackSuspended(suspended: true);
        }
      } else if (Platform.isAndroid) {
        await controller.resume();
      } else if (Platform.isIOS) {
        await controller.setAllMediaPlaybackSuspended(suspended: false);
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncLifecycle();

  void _failed() {
    if (!mounted) return;
    _resetAccess();
    final controller = _controller;
    if (controller != null && _ready) unawaited(_setPaused(controller, true));
    setState(() => _error = SourceError('NETWORK', '浏览器请求失败'));
  }

  bool _active(
    InAppWebViewController controller,
    InAppWebViewKeepAlive session,
  ) =>
      mounted &&
      identical(_controller, controller) &&
      identical(_keepAlive, session);

  void _setFullscreen(bool value) {
    if (!mounted) return;
    final isolated = _policy?.script != null;
    setState(() => _fullscreen = value);
    if (isolated) {
      unawaited(
        SystemChrome.setPreferredOrientations(
          value
              ? const [
                  DeviceOrientation.landscapeLeft,
                  DeviceOrientation.landscapeRight,
                ]
              : const <DeviceOrientation>[],
        ),
      );
    }
    unawaited(
      PlatformBridge.applyVideoFullscreen(
        value,
        landscape: isolated && value,
        keepNavigationBar:
            !(isolated && value) &&
            MediaQuery.orientationOf(context) == Orientation.portrait,
      ),
    );
  }

  Future<void> _page(String fn) async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.evaluateJavascript(source: 'window.$fn && window.$fn()');
    } catch (_) {}
  }

  Future<void> _download() async {
    final c = _controller;
    final policy = _policy;
    if (c == null || policy == null || _downloading) return;
    final chapters = _chapters;
    final index = _episodeIndex;
    final episode = index >= 0 && index < chapters.length
        ? chapters[index]
        : Chapter(_episode ?? widget.episodeId ?? '_', widget.work.title);
    if (DownloadManager.instance.isChapterDownloaded(
      widget.work.toItem().uid,
      episode.id,
    )) {
      context.toast('ตอนนี้ดาวน์โหลดแล้ว');
      return;
    }
    if (WebVideoBatch.instance.running) {
      context.toast('กำลังดาวน์โหลดอยู่ รอให้เสร็จก่อน');
      return;
    }
    Uri? known;
    try {
      final raw = await c.evaluateJavascript(
        source: 'window.__pkSrc ? window.__pkSrc() : ""',
      );
      final uri = Uri.tryParse('${raw ?? ''}');
      if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
        known = uri;
      }
    } catch (_) {}
    if (known == null) {
      if (mounted) context.toast('ยังไม่พบไฟล์วิดีโอ ลองเล่นก่อนแล้วกดอีกครั้ง');
      return;
    }
    if (!mounted) return;
    setState(() {
      _downloading = true;
      _dlProgress = null;
    });
    context.toast('กำลังดาวน์โหลด…');
    final saved = await WebVideoBatch.instance.run(
      widget.work,
      [episode],
      knownId: episode.id,
      knownUri: known,
      knownReferer: '${policy.url.scheme}://${policy.url.host}/',
      onProgress: (i, n, f) {
        if (mounted) setState(() => _dlProgress = f);
      },
    );
    if (mounted) {
      setState(() {
        _downloading = false;
        _dlProgress = null;
      });
      context.toast(
        saved > 0
            ? 'บันทึกในแอปแล้ว ดูได้ที่หน้าดาวน์โหลด'
            : 'ดาวน์โหลดไม่สำเร็จ',
      );
    }
  }

  Widget _episodeBar() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
    child: Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _step(-1),
            icon: const Icon(Icons.skip_previous_rounded),
            label: const Text('ก่อนหน้า'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton.icon(
            onPressed: () => _step(1),
            icon: const Icon(Icons.skip_next_rounded),
            label: const Text('ตอนถัดไป'),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(
          tooltip: 'ดาวน์โหลด',
          onPressed: _downloading ? null : _download,
          icon: _downloading
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: _dlProgress,
                  ),
                )
              : const Icon(Icons.download_rounded),
        ),
      ],
    ),
  );

  @override
  void dispose() {
    _poll?.cancel();
    _loadRequest?.cancel('web video page closed');
    Nav.routeObserver.unsubscribe(this);
    _generation++;
    _resetAccess();
    WidgetsBinding.instance.removeObserver(this);
    AppLock.instance.removeListener(_lockChanged);
    final session = _keepAlive;
    final id = _controller?.getViewId();
    final closing = _release(session, id, _environment, _profileDirectory);
    PendingDisposals.instance.add(closing);
    PlaybackRelease.track(closing);
    if (_policy?.script != null) {
      unawaited(SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]));
    }
    unawaited(PlatformBridge.applyVideoFullscreen(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: ParkTheme.overlayStyle(
      _fullscreen ? Brightness.dark : Theme.of(context).brightness,
    ),
    child: ImmersiveRegion(
      enabled: _fullscreen,
      child: PopScope(
        canPop: !_fullscreen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _fullscreen) _setFullscreen(false);
        },
        child: _buildPage(context),
      ),
    ),
  );

  Widget _buildPage(BuildContext context) {
    final policy = _policy;
    final session = _keepAlive;
    return Scaffold(
      appBar: _fullscreen
          ? null
          : AppBar(
              title: ContentTranslation(
                text: widget.work.title,
                source: widget.work.source,
                builder: (value) =>
                    Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              actions: [
                TranslationControls(source: widget.work.source),
                if (policy != null)
                  IconButton(
                    tooltip: 'Chrome',
                    icon: const Icon(Icons.open_in_browser_rounded),
                    onPressed: () => launchUrl(
                      policy.url,
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                IconButton(
                  tooltip: tr('刷新'),
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _load,
                ),
              ],
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(3),
                child: _error == null && _progress < 1
                    ? LinearProgressIndicator(
                        value: _progress == 0 ? null : _progress,
                        minHeight: 3,
                      )
                    : const SizedBox(height: 3),
              ),
            ),
      body: SafeArea(
        top: !_fullscreen,
        child: VideoLayout(
          fullscreen: _fullscreen,
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (policy?.script != null) _episodeBar(),
              if (policy?.script != null && _episodeTitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    _episodeTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              VideoDetails(work: widget.work, showRelated: false),
            ],
          ),
          details: VideoDetails(work: widget.work, showHeader: false),
          player: Stack(
            fit: StackFit.expand,
            children: [
              if (policy != null && session != null)
                KeyedSubtree(
                  key: _webKey,
                  child: InAppWebView(
                  key: ValueKey(session),
                  keepAlive: session,
                  webViewEnvironment: _environment,
                  // 隔离校验完成后才允许联网。
                  initialUserScripts: UnmodifiableListView([
                    if (Platform.isAndroid)
                      UserScript(
                        source: _pauseHiddenMedia,
                        injectionTime:
                            UserScriptInjectionTime.AT_DOCUMENT_START,
                        forMainFrameOnly: false,
                      ),
                    if (policy.frameUi)
                      UserScript(
                        source: frameUiScript,
                        injectionTime:
                            UserScriptInjectionTime.AT_DOCUMENT_START,
                        forMainFrameOnly: false,
                      ),
                    if (policy.script != null)
                      UserScript(
                        source: policy.script!,
                        injectionTime: UserScriptInjectionTime.AT_DOCUMENT_END,
                        forMainFrameOnly: true,
                      ),
                    if (Platform.isAndroid || Platform.isIOS)
                      UserScript(
                        groupName: _androidProfile,
                        source: challengeDocumentScript,
                        injectionTime:
                            UserScriptInjectionTime.AT_DOCUMENT_START,
                      ),
                  ]),
                  initialSettings: InAppWebViewSettings(
                    userAgent: HttpService.instance.userAgent,
                    incognito: !Platform.isAndroid,
                    thirdPartyCookiesEnabled: policy.thirdPartyCookies,
                    javaScriptBridgeEnabled: false,
                    useShouldOverrideUrlLoading: true,
                    useOnLoadResource: true,
                    useShouldInterceptRequest:
                        Platform.isAndroid && policy.rewritePlayer != null,
                    contentBlockers: [
                      if (policy.lightPage && Platform.isAndroid)
                        ContentBlocker(
                          trigger: ContentBlockerTrigger(
                            urlFilter:
                                r'^https?://([^/]*\.)?(4hd\.me|tmdb\.org)/.*',
                            resourceType: [
                              ContentBlockerTriggerResourceType.IMAGE,
                              ContentBlockerTriggerResourceType.FONT,
                            ],
                          ),
                          action: ContentBlockerAction(
                            type: ContentBlockerActionType.BLOCK,
                          ),
                        ),
                    ],
                    regexToCancelSubFramesLoading: policy.blockedFramePattern,
                    supportMultipleWindows: true,
                    allowFileAccess: false,
                    allowContentAccess: false,
                    mixedContentMode:
                        MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
                    useOnDownloadStart: true,
                    disableDefaultErrorPage: true,
                    allowsInlineMediaPlayback: true,
                    mediaPlaybackRequiresUserGesture: policy.script == null && !policy.frameUi,
                  ),
                  shouldInterceptRequest: policy.rewritePlayer == null
                      ? null
                      : (c, request) => _rewritePlayer(policy, request),
                  onWebViewCreated: (c) => _created(c, policy, session),
                  onCreateWindow: (_, action) async => false,
                  onDownloadStarting: (_, request) async =>
                      DownloadStartResponse(
                        handled: true,
                        action: DownloadStartResponseAction.CANCEL,
                      ),
                  onPermissionRequest: (_, request) async {
                    final drm = request.resources.every(
                      (r) => r == PermissionResourceType.PROTECTED_MEDIA_ID,
                    );
                    _log(drm ? 'hit' : 'blocked', stage: 'credentials');
                    return PermissionResponse(
                      resources: request.resources,
                      action: drm
                          ? PermissionResponseAction.GRANT
                          : PermissionResponseAction.DENY,
                    );
                  },
                  shouldOverrideUrlLoading: (c, action) async {
                    final uri = Uri.tryParse(
                      action.request.url?.toString() ?? '',
                    );
                    final allowed =
                        _active(c, session) &&
                        _ready &&
                        uri != null &&
                        (action.isForMainFrame
                            ? policy.allowsMainFrame(uri)
                            : policy.allowsFrame(uri));
                    if (!allowed) _log('blocked', stage: 'navigation', uri: uri);
                    return allowed
                        ? NavigationActionPolicy.ALLOW
                        : NavigationActionPolicy.CANCEL;
                  },
                  onConsoleMessage: (c, message) {
                    if (!_active(c, session)) return;
                    final m = message.message;
                    if (m == '__pv:found') {
                      _log('ready', stage: 'open');
                      if (mounted && !_found) {
                        setState(() {
                          _found = true;
                          _progress = 1;
                        });
                      }
                    }
                    if (m == '__pv:picked') _log('hit', stage: 'open');
                    if (m == '__pv:missing') {
                      _log('missing', stage: 'open');
                      if (mounted && !_found) setState(() => _found = true);
                    }
                  },
                  onLoadResource: (c, resource) {
                    if (!_active(c, session)) return;
                    final uri = Uri.tryParse(resource.url?.toString() ?? '');
                    if (uri != null &&
                        RegExp(r'\.(mp4|m3u8)$', caseSensitive: false)
                            .hasMatch(uri.path)) {
                      _log('hit', stage: 'page', uri: uri);
                    }
                    if (uri != null &&
                        uri.host.isNotEmpty &&
                        _loggedHosts.add(uri.host)) {
                      _log('waiting', uri: uri);
                    }
                  },
                  onLoadStart: (c, url) async {
                    if (!_active(c, session)) return;
                    _log('started', uri: Uri.tryParse(url?.toString() ?? ''));
                    if (policy.script != null && _found && _ready) {
                      setState(() => _found = false);
                      _startPoll(c, session);
                    }
                    _resetAccess();
                    final uri = Uri.tryParse(url?.toString() ?? '');
                    if (!_ready ||
                        uri == null ||
                        !policy.allowsMainFrame(uri)) {
                      await c.stopLoading();
                      if (_ready && mounted) {
                        unawaited(_setPaused(c, true));
                        setState(
                          () => _error = SourceError('BLOCKED', '播放器跳转地址未获授权'),
                        );
                      }
                    }
                  },
                  onProgressChanged: (c, progress) {
                    if (_active(c, session) && !_found) {
                      setState(() => _progress = progress / 100);
                    }
                  },
                  onLoadStop: (c, url) {
                    if (_active(c, session)) {
                      _log('complete', uri: Uri.tryParse(url?.toString() ?? ''));
                      _syncLifecycle();
                      _checkAccess(c, session);
                    }
                  },
                  onReceivedError: (c, request, error) {
                    if (_active(c, session)) {
                      _log(
                        'failure',
                        stage: 'navigation',
                        uri: Uri.tryParse(request.url.toString()),
                      );
                    }
                    if (_active(c, session) && request.isForMainFrame == true) {
                      _failed();
                    }
                  },
                  onReceivedHttpError: (c, request, response) {
                    if (_active(c, session) && request.isForMainFrame == true) {
                      // CF 的挑战页使用 403/503，等待文档检查后再决定是否显示错误。
                      _httpError = response.statusCode;
                      _log(
                        'failure',
                        uri: request.url == null
                            ? null
                            : Uri.tryParse(request.url.toString()),
                        status: response.statusCode,
                      );
                    }
                  },
                  onRenderProcessGone: (c, detail) {
                    if (_active(c, session)) _failed();
                  },
                  onEnterFullscreen: (c) {
                    if (_active(c, session)) _setFullscreen(true);
                  },
                  onExitFullscreen: (c) {
                    if (_active(c, session)) _setFullscreen(false);
                  },
                ),
                ),
              if (policy != null && policy.frameUi && _found && _veil && _error == null && !_fullscreen)
                const Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ),
                ),
              if (policy != null && policy.script != null && !_found && _error == null)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
              if (policy != null && policy.script != null && _fullscreen && _found && _uiShown)
                Positioned(
                  top: 4,
                  right: 8,
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'ก่อนหน้า',
                        color: Colors.white70,
                        onPressed: () => _step(-1),
                        icon: const Icon(Icons.skip_previous_rounded),
                      ),
                      IconButton(
                        tooltip: 'ตอนถัดไป',
                        color: Colors.white70,
                        onPressed: () => _step(1),
                        icon: const Icon(Icons.skip_next_rounded),
                      ),
                    ],
                  ),
                ),
              if (_stalled && _error == null)
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black87,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'โหลดวิดีโอไม่สำเร็จ',
                            style: TextStyle(color: Colors.white),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _load,
                            child: const Text('ลองใหม่'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (_error != null)
                Positioned.fill(
                  child: ColoredBox(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    child: Center(
                      child: SourceErrorView(
                        source: widget.work.source,
                        error: _error!,
                        onRetry: _load,
                      ),
                    ),
                  ),
                ),
              if (policy == null && _error == null)
                const Center(child: CircularProgressIndicator()),
            ],
          ),
        ),
      ),
    );
  }
}
