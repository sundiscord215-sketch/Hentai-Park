import '../../engine/challenge.dart';
import '../../engine/domains.dart';

/// Page navigation permissions, independent of plugin HTTP and Cookie access.
class WebPlaybackPolicy {
  WebPlaybackPolicy(
    this.url, {
    Iterable<String> navigationDomains = const [],
    Iterable<String> frameDomains = const [],
    this.referer,
    this.embedFrame = false,
    this.script,
    this.thirdPartyCookies = false,
    this.openFrames = false,
    this.lightPage = false,
    this.rewritePlayer,
    this.frameUi = false,
  }) : navigationDomains = {registrableDomain(url.host), ...navigationDomains},
       frameDomains = {...frameDomains} {
    if (!safeUri(url) ||
        [
          ...this.navigationDomains,
          ...this.frameDomains,
        ].any((domain) => !safeUri(Uri(scheme: 'https', host: domain)))) {
      throw const FormatException('Invalid web playback target');
    }
  }

  factory WebPlaybackPolicy.fromJson(Map<String, dynamic> json) =>
      WebPlaybackPolicy(
        Uri.parse(json['url'] as String),
        navigationDomains: (json['navigationDomains'] as List? ?? const [])
            .cast<String>(),
        frameDomains: (json['frameDomains'] as List? ?? const [])
            .cast<String>(),
        referer: _safeReferer(json['referer']),
        embedFrame: json['embedFrame'] == true && _safeReferer(json['referer']) != null,
        thirdPartyCookies: json['thirdPartyCookies'] == true,
        openFrames: json['openFrames'] == true,
        lightPage: json['lightPage'] == true,
        frameUi: json['frameUi'] == true,
        rewritePlayer: json['rewritePlayer'] is String &&
                (json['frameDomains'] as List? ?? const []).contains(json['rewritePlayer'])
            ? json['rewritePlayer'] as String
            : null,
        script: json['script'] is String && (json['script'] as String).length <= 20000
            ? json['script'] as String
            : null,
      );

  static String? _safeReferer(Object? value) {
    final uri = value is String ? Uri.tryParse(value) : null;
    return uri != null && safeUri(uri) ? uri.toString() : null;
  }

  /// Sent with the first page request (some embedded players refuse a missing Referer).
  final String? referer;

  /// Load the player inside a tiny page of the referer site (as the original site does), not as the top page.
  final bool embedFrame;

  /// Bundled-plugin script run in the page once it has loaded (e.g. to isolate the player).
  final String? script;

  /// Let embedded players (other sites inside the page) keep their cookies.
  final bool thirdPartyCookies;

  /// Allow embedded players to load nested https frames from any host.
  final bool openFrames;

  /// Skip images and fonts of the host page itself (the player is all that is needed), so it loads faster.
  final bool lightPage;

  /// Draw the shared player controls inside whichever frame holds the video, and keep the host page hidden.
  final bool frameUi;

  /// Frame domain whose player page is fetched by the app (with this site as referer) and returned without its pre-roll ad.
  final String? rewritePlayer;
  final Uri url;
  final Set<String> navigationDomains;
  final Set<String> frameDomains;

  static bool safeUri(Uri uri) =>
      uri.scheme == 'https' &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,63}$')
          .hasMatch(uri.host) &&
      !RegExp(r'(?:^|\.)(?:localhost|local|internal|test|invalid)$')
          .hasMatch(uri.host);

  bool allowsMainFrame(Uri uri) =>
      (embedFrame && (uri.scheme == 'about' || uri.scheme == 'data')) ||
      (safeUri(uri) && hostInDomains(uri.host, navigationDomains));

  bool allowsFrame(Uri uri) =>
      (openFrames && uri.scheme == 'https') ||
      challengeFrameNavigationAllowed(uri, isForMainFrame: false) ||
      (safeUri(uri) &&
          hostInDomains(uri.host, {...navigationDomains, ...frameDomains}));

  /// Android 的异步导航回调不会拦截子框架，必须同时使用原生正则规则。
  String get blockedFramePattern {
    if (openFrames) return r'^(?!(?:about:blank$|https://)).*';
    final domains = {
      ...navigationDomains,
      ...frameDomains,
    }.map(RegExp.escape).join('|');
    return '^(?!(?:about:blank\$|https://(?:(?:[a-z0-9-]+\\.)*(?:$domains)|challenges\\.cloudflare\\.com)(?::443)?(?:[/?#]|\$))).*';
  }
}
