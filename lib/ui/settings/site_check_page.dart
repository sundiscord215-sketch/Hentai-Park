import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../engine/http_service.dart';

/// Developer tool: checks how a website would behave inside the app and writes a plain-text report.
/// Nothing is sent anywhere; the report has no cookies or tokens and every link is stripped of its query.
class SiteCheckPage extends StatefulWidget {
  const SiteCheckPage({super.key});

  @override
  State<SiteCheckPage> createState() => _SiteCheckPageState();
}

class _Resp {
  _Resp(this.status, this.headers, this.body, this.ms, {this.error});
  final int status;
  final Map<String, String> headers;
  final String body;
  final int ms;
  final String? error;
}

class _Chain {
  _Chain(this.last, this.hops, this.finalUri);
  final _Resp last;
  final List<String> hops;
  final Uri finalUri;
}

class _SiteCheckPageState extends State<SiteCheckPage> {
  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  static const _adWords = [
    'doubleclick',
    'googlesyndication',
    'adservice',
    'adserver',
    'popads',
    'popcash',
    'exoclick',
    'juicyads',
    'trafficjunky',
    'histats',
    'banner',
    'casino',
    'lotto',
    'slot',
    'bet',
    'ads.',
    '.ads',
    'adsterra',
    'propeller',
    'tracker',
  ];

  final _url = TextEditingController();
  bool _running = false;
  String _phase = '';
  String _report = '';
  Uri? _webUri;
  InAppWebViewController? _c;
  Completer<void>? _done;
  Timer? _timer;
  int _left = 0;

  // Data collected while the page runs in the web view.
  final _hostCount = <String, int>{};
  final _kindCount = <String, int>{};
  final _media = <String>[];
  final _webErrors = <String>[];
  int _blockedNav = 0;
  int _popups = 0;
  int _resources = 0;
  Stopwatch _sw = Stopwatch();
  int? _loadMs;
  int? _firstMediaMs;
  bool _played = false;
  final _frameHosts = <String>{};

  String get _mobileUa => '${HttpService.instance.userAgent}';

  @override
  void dispose() {
    _timer?.cancel();
    _url.dispose();
    super.dispose();
  }

  // ---------- helpers ----------

  static String _clean(String raw) {
    final u = Uri.tryParse(raw);
    if (u == null || u.host.isEmpty) return '(ลิงก์ไม่ถูกต้อง)';
    var path = u.path;
    if (path.length > 90) path = '${path.substring(0, 90)}…';
    return '${u.scheme}://${u.host}$path';
  }

  static String _domain(String host) {
    final p = host.split('.');
    return p.length <= 2 ? host : p.sublist(p.length - 2).join('.');
  }

  static bool _isAd(String host) {
    final h = host.toLowerCase();
    return _adWords.any(h.contains);
  }

  static String _kind(String path) {
    final m = RegExp(r'\.([a-z0-9]{2,5})$', caseSensitive: false)
        .firstMatch(path);
    final e = (m?.group(1) ?? '').toLowerCase();
    if (e == 'js' || e == 'mjs') return 'สคริปต์';
    if (e == 'css') return 'สไตล์';
    if (['png', 'jpg', 'jpeg', 'gif', 'webp', 'svg', 'ico', 'avif'].contains(e)) {
      return 'รูป';
    }
    if (['woff', 'woff2', 'ttf', 'otf'].contains(e)) return 'ฟอนต์';
    if (e == 'm3u8' || e == 'ts' || e == 'm4s') return 'วิดีโอ (HLS)';
    if (e == 'mp4' || e == 'webm' || e == 'mkv') return 'วิดีโอ (ไฟล์)';
    if (e == 'vtt' || e == 'srt' || e == 'ass') return 'ซับไตเติล';
    return 'อื่นๆ/หน้า/API';
  }

  Future<_Resp> _get(Uri u, {String? ua, String? referer}) async {
    final sw = Stopwatch()..start();
    try {
      final r = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 12),
          sendTimeout: const Duration(seconds: 10),
          followRedirects: false,
          validateStatus: (_) => true,
          responseType: ResponseType.plain,
        ),
      ).getUri<String>(
        u,
        options: Options(
          headers: {
            'User-Agent': ua ?? _mobileUa,
            'Accept': 'text/html,application/xhtml+xml,*/*;q=0.8',
            if (referer != null) 'Referer': referer,
          },
        ),
      );
      final h = <String, String>{
        for (final e in r.headers.map.entries)
          e.key.toLowerCase(): e.value.join(', '),
      };
      return _Resp(r.statusCode ?? 0, h, r.data ?? '', sw.elapsedMilliseconds);
    } on DioException catch (e) {
      return _Resp(0, const {}, '', sw.elapsedMilliseconds, error: e.type.name);
    } catch (e) {
      return _Resp(
        0,
        const {},
        '',
        sw.elapsedMilliseconds,
        error: e.runtimeType.toString(),
      );
    }
  }

  Future<_Chain> _follow(Uri start, {String? ua, String? referer}) async {
    var u = start;
    final hops = <String>[];
    var r = await _get(u, ua: ua, referer: referer);
    for (var i = 0; i < 6; i++) {
      final loc = r.headers['location'];
      if (r.status >= 300 && r.status < 400 && loc != null && loc.isNotEmpty) {
        final next = u.resolve(loc);
        hops.add('${r.status} → ${_clean(next.toString())}');
        u = next;
        r = await _get(u, ua: ua, referer: referer);
      } else {
        break;
      }
    }
    return _Chain(r, hops, u);
  }

  static String _statusText(_Resp r) =>
      r.status == 0 ? 'ล้มเหลว (${r.error ?? '?'})' : '${r.status}';

  static bool _looksCloudflare(_Resp r) =>
      r.headers.containsKey('cf-mitigated') ||
      r.body.contains('challenge-platform') ||
      r.body.contains('Just a moment') ||
      r.body.contains('cf-browser-verification');

  // ---------- run ----------

  Future<void> _run() async {
    final uri = Uri.tryParse(_url.text.trim());
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ใส่ลิงก์ที่ขึ้นต้นด้วย https://')),
      );
      return;
    }
    setState(() {
      _running = true;
      _report = '';
      _phase = 'ขั้นที่ 1: ตรวจด้วยคำขอเครือข่าย…';
    });
    try {
      final info = await PackageInfo.fromPlatform();
      final http = await _httpPhase(uri);
      if (!mounted) return;
      setState(() => _phase = 'ขั้นที่ 2: เปิดในแอป — ลองกดเล่นวิดีโอหนึ่งครั้งในกรอบด้านล่าง');
      final probe = await _webPhase(uri);
      final text = _compose(uri, info, http, probe);
      if (mounted) setState(() => _report = text);
    } catch (e) {
      if (mounted) setState(() => _report = 'ตรวจไม่สำเร็จ: ${e.runtimeType}');
    } finally {
      _timer?.cancel();
      if (mounted) {
        setState(() {
          _running = false;
          _webUri = null;
          _phase = '';
        });
      }
    }
  }

  // ---------- phase 1: network ----------

  Future<Map<String, Object?>> _httpPhase(Uri page) async {
    final out = <String, Object?>{};
    final lines = <String>[];
    final access = <String>[];

    final mobile = await _follow(page);
    final desk = await _follow(page, ua: _desktopUa);
    final r = mobile.last;
    final cf = _looksCloudflare(r) || _looksCloudflare(desk.last);
    access.add('หน้าหลัก (UA มือถือ): ${_statusText(r)} ใน ${r.ms} ms, ${r.body.length} ตัวอักษร');
    access.add('หน้าหลัก (UA คอมพิวเตอร์): ${_statusText(desk.last)}, ${desk.last.body.length} ตัวอักษร');
    if (mobile.hops.isNotEmpty) {
      access.add('redirect ${mobile.hops.length} ครั้ง: ${mobile.hops.join(' | ')}');
    } else {
      access.add('ไม่มี redirect');
    }
    final server = r.headers['server'];
    if (server != null) access.add('server: $server');
    access.add(cf ? 'พบสัญญาณ Cloudflare challenge/ตรวจบอท' : 'ไม่พบ challenge ของ Cloudflare');
    if (RegExp(r'age verification|ยืนยันอายุ|over 18|18\+|adult only', caseSensitive: false)
        .hasMatch(r.body)) {
      access.add('อาจมีหน้ายืนยันอายุ (เดาจากข้อความ)');
    }
    // Repeat the request a few times to see rate limiting.
    final codes = <int>[];
    for (var i = 0; i < 4; i++) {
      codes.add((await _get(page)).status);
    }
    access.add('เปิดซ้ำ 4 ครั้งติด: ${codes.join(', ')}${codes.any((c) => c == 429 || c == 403 || c == 503) ? '  ← อาจโดนจำกัด' : ''}');
    for (final h in ['x-frame-options', 'content-security-policy', 'access-control-allow-origin']) {
      final v = r.headers[h];
      if (v == null) continue;
      if (h == 'content-security-policy') {
        final m = RegExp(r'frame-ancestors[^;]*').firstMatch(v);
        if (m != null) access.add('CSP: ${m.group(0)}');
      } else {
        access.add('$h: $v');
      }
    }
    lines.addAll(access);
    out['access'] = lines.join('\n');
    out['cf'] = cf;
    out['mainOk'] = r.status == 200;

    // Structure of the main page.
    final html = r.body;
    final struct = <String>[];
    final markers = <String>[];
    for (final m in ['jwplayer', 'videojs', 'video-js', 'hls.js', 'plyr', 'dplayer', 'artplayer', 'flowplayer', 'clappr']) {
      if (html.toLowerCase().contains(m)) markers.add(m);
    }
    final videoTags = RegExp('<video', caseSensitive: false).allMatches(html).length;
    struct.add('ตัวเล่นที่พบในหน้า: ${markers.isEmpty ? 'ไม่พบ' : markers.join(', ')}; แท็ก <video> $videoTags อัน');
    final direct = RegExp(r'''https?:[^"'\s<>\\]+?\.(?:m3u8|mp4)''')
        .allMatches(html)
        .map((m) => _clean(m.group(0)!))
        .toSet()
        .take(5)
        .toList();
    struct.add('ลิงก์วิดีโอที่อยู่ในหน้าเลย: ${direct.isEmpty ? 'ไม่มี (น่าจะโหลดทีหลังด้วย JavaScript)' : direct.join(', ')}');
    final frames = RegExp(r'''<iframe[^>]+?(?:data-src|src)\s*=\s*["']([^"']+)["']''', caseSensitive: false)
        .allMatches(html)
        .map((m) => m.group(1)!)
        .where((s) => !s.startsWith('about:') && !s.startsWith('javascript:'))
        .map((s) => mobile.finalUri.resolve(s.startsWith('//') ? 'https:$s' : s))
        .where((u) => u.scheme == 'https')
        .map((u) => u.toString())
        .toSet()
        .take(4)
        .toList();
    struct.add('iframe ในหน้า (HTML ตรงๆ): ${frames.length} อัน');
    final scriptHosts = RegExp(r'''<script[^>]+src\s*=\s*["']([^"']+)["']''', caseSensitive: false)
        .allMatches(html)
        .map((m) => Uri.tryParse(m.group(1)!)?.host ?? '')
        .where((h) => h.isNotEmpty)
        .map(_domain)
        .toSet();
    if (scriptHosts.isNotEmpty) {
      struct.add('สคริปต์จากโดเมน: ${scriptHosts.take(10).join(', ')}');
    }
    out['struct'] = struct.join('\n');

    // Each iframe: can the app fetch it, and with which referer?
    final fr = <String>[];
    var iframeOk = false;
    var vast = false;
    var locked = false;
    for (final f in frames) {
      final fu = Uri.parse(f);
      final origin = '${page.scheme}://${page.host}/';
      final variants = <String, String?>{
        'ไม่มี Referer': null,
        'Referer เว็บหลัก': origin,
        'Referer หน้าเต็ม': mobile.finalUri.toString(),
      };
      final got = <String>[];
      _Resp? good;
      for (final e in variants.entries) {
        final rr = await _get(fu, referer: e.value);
        final denied = rr.body.contains('Domain Not Allowed');
        got.add('${e.key}=${_statusText(rr)}${denied ? ' (Domain Not Allowed)' : ''}');
        if (rr.status == 200 && good == null) good = rr;
        if (e.key == 'ไม่มี Referer' && rr.status != 200 && variants.length > 1) {
          locked = true;
        }
      }
      fr.add('• ${_clean(f)}\n    ${got.join(' / ')}');
      if (good != null) {
        iframeOk = true;
        final b = good.body.toLowerCase();
        final tags = <String>[
          if (b.contains('showvastad') || b.contains('vast-ad')) 'โฆษณา VAST ครอบก่อนเล่น',
          if (b.contains('jwplayer')) 'JW Player',
          if (b.contains('.m3u8')) 'อ้างถึง m3u8',
          if (b.contains('.mp4')) 'อ้างถึง mp4',
          if (b.contains('adblock')) 'ตรวจ adblock',
          if (b.contains('eval(function(p,a,c,k')) 'สคริปต์ถูกซ่อนรหัส (packer)',
        ];
        if (b.contains('showvastad') || b.contains('vast-ad')) vast = true;
        final nested = RegExp('<iframe', caseSensitive: false).allMatches(good.body).length;
        final xfo = good.headers['x-frame-options'];
        final acao = good.headers['access-control-allow-origin'];
        fr.add('    ตรวจเนื้อหา: ${tags.isEmpty ? 'ไม่พบสัญญาณพิเศษ' : tags.join(', ')}; iframe ซ้อน $nested; X-Frame-Options ${xfo ?? '-'}; CORS ${acao ?? '-'}');
      }
    }
    if (frames.isEmpty) fr.add('ไม่มี iframe ให้ทดสอบ (ตัวเล่นอาจถูกสร้างทีหลังด้วย JavaScript)');
    out['frames'] = fr.join('\n');
    out['iframeOk'] = iframeOk;
    out['vast'] = vast;
    out['locked'] = locked && iframeOk;
    return out;
  }

  // ---------- phase 2: web view ----------

  Future<Map<String, Object?>> _webPhase(Uri page) async {
    _hostCount.clear();
    _kindCount.clear();
    _media.clear();
    _webErrors.clear();
    _blockedNav = 0;
    _popups = 0;
    _resources = 0;
    _loadMs = null;
    _firstMediaMs = null;
    _played = false;
    _frameHosts.clear();
    _sw = Stopwatch()..start();
    _done = Completer<void>();
    _left = 45;
    if (mounted) setState(() => _webUri = page);
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      _left--;
      if (mounted) setState(() {});
      if (_left <= 0 && !(_done?.isCompleted ?? true)) _done?.complete();
    });
    await _done!.future;
    _timer?.cancel();
    Map<String, Object?> probe = {};
    try {
      final raw = await _c?.evaluateJavascript(source: _probeJs);
      if (raw is String) {
        final j = jsonDecode(raw);
        if (j is Map) probe = j.cast<String, Object?>();
      }
    } catch (_) {}
    return probe;
  }

  static const _probeJs = r'''(function(){try{
var fr=[].map.call(document.querySelectorAll('iframe'),function(f){return (f.src||f.getAttribute('data-src')||'').split('?')[0].slice(0,120)});
var vs=[].map.call(document.querySelectorAll('video'),function(v){return {src:(v.currentSrc||v.src||'').split('?')[0].slice(0,120),paused:v.paused,ready:v.readyState,w:v.videoWidth}});
var big=0;[].forEach.call(document.querySelectorAll('div,a'),function(e){var s=getComputedStyle(e);if(s.position==='fixed'&&parseInt(s.zIndex||0)>1000&&e.offsetWidth>innerWidth*0.5&&e.offsetHeight>innerHeight*0.5)big++;});
var ph={};try{performance.getEntriesByType('resource').forEach(function(r){try{var h=new URL(r.name).hostname.split('.').slice(-2).join('.');ph[h]=(ph[h]||0)+1}catch(e){}})}catch(e){}
return JSON.stringify({ph:ph,fr:fr,vs:vs,big:big,fs:!!document.fullscreenEnabled,jw:typeof window.jwplayer,vjs:typeof window.videojs,hls:typeof window.Hls,ua:navigator.userAgent,title:document.title.slice(0,60)});
}catch(e){return JSON.stringify({err:String(e)})}})()''';

  static const _hookJs = r'''(function(){try{
if(window.__sc)return;window.__sc=1;
function L(t,u){try{console.log('__sc:'+t+':'+String(u).split('?')[0].split('#')[0].slice(0,160)+'@'+location.host)}catch(e){}}
var xo=XMLHttpRequest.prototype.open;
XMLHttpRequest.prototype.open=function(m,u){try{L('x',new URL(u,location.href).href)}catch(e){}return xo.apply(this,arguments)};
var f=window.fetch;
if(f)window.fetch=function(i){try{L('f',new URL(typeof i==='string'?i:i.url,location.href).href)}catch(e){}return f.apply(this,arguments)};
document.addEventListener('loadstart',function(e){var t=e.target;if(t&&(t.tagName==='VIDEO'||t.tagName==='AUDIO'))L('m',t.currentSrc||t.src||'(blob)')},true);
document.addEventListener('play',function(e){L('p',(e.target&&e.target.currentSrc)||'')},true);
L('h','frame');
}catch(e){}})();''';

  void _onHook(String msg) {
    // Format: __sc:<type>:<url>@<frame host>
    final body = msg.substring(5);
    final t = body.isEmpty ? '' : body[0];
    final at = body.lastIndexOf('@');
    final frame = at > 0 ? body.substring(at + 1) : '';
    final url = at > 2 ? body.substring(2, at) : '';
    if (frame.isNotEmpty && _frameHosts.length < 20) _frameHosts.add(frame);
    if (t == 'p') {
      _played = true;
      return;
    }
    if (t == 'h') return;
    final u = Uri.tryParse(url);
    if (u != null && u.host.isNotEmpty) {
      _resources++;
      final d = _domain(u.host);
      _hostCount[d] = (_hostCount[d] ?? 0) + 1;
      final k = _kind(u.path);
      _kindCount[k] = (_kindCount[k] ?? 0) + 1;
    }
    final isMediaUrl = u != null &&
        RegExp(r'\.(m3u8|mp4|webm|mpd)$', caseSensitive: false).hasMatch(u.path);
    if (t == 'm' || isMediaUrl) {
      final ad = RegExp(r'/ad-?(?:s|playlists?)?/', caseSensitive: false).hasMatch(url) ||
          _isAd(u?.host ?? '');
      final label = ad
          ? '[โฆษณา] $url'
          : (t == 'm' ? '[ตัวเล่นวิดีโอ] $url' : url);
      if (!_media.contains(label) && _media.length < 12) {
        _media.add(label);
        _firstMediaMs ??= _sw.elapsedMilliseconds;
      }
    }
  }

  void _onResource(LoadedResource res) {
    final u = Uri.tryParse(res.url?.toString() ?? '');
    if (u == null || u.host.isEmpty) return;
    _resources++;
    final d = _domain(u.host);
    _hostCount[d] = (_hostCount[d] ?? 0) + 1;
    final k = _kind(u.path);
    _kindCount[k] = (_kindCount[k] ?? 0) + 1;
    if (RegExp(r'\.(m3u8|mp4|webm)$', caseSensitive: false).hasMatch(u.path)) {
      final c = _clean(u.toString());
      if (!_media.contains(c) && _media.length < 12) {
        _media.add(c);
        _firstMediaMs ??= _sw.elapsedMilliseconds;
      }
    }
  }

  // ---------- report ----------

  String _compose(
    Uri page,
    PackageInfo info,
    Map<String, Object?> http,
    Map<String, Object?> probe,
  ) {
    final b = StringBuffer();
    final cf = http['cf'] == true;
    // Only real stream links count: not ad playlists and not bare <video> elements.
    final directMedia = _media.where((u) {
      if (!u.startsWith('https://')) return false;
      final h = Uri.tryParse(u)?.host ?? '';
      return !_isAd(h);
    }).toList();
    final String verdict;
    if (cf) {
      verdict = 'ติด Cloudflare/ตรวจบอท — เปิดด้วยคำขอตรงๆ ไม่ได้ ต้องผ่านเว็บวิว (วัดได้จริง)';
    } else if (directMedia.isNotEmpty) {
      verdict = 'ดึงลิงก์วิดีโอตรงได้ (เจอ m3u8/mp4 ตอนเล่น) → ใช้ตัวเล่นของแอปได้ (วัดได้จริง แต่ยังไม่ทราบอายุลิงก์)';
    } else if (http['vast'] == true && http['iframeOk'] == true) {
      verdict = 'ตัดโฆษณาได้น่าจะได้ — ดึงหน้าตัวเล่นเองได้และมีโฆษณาครอบ (วัดได้จริง ผลตอนเล่นจริงต้องลอง)';
    } else if (http['iframeOk'] == true) {
      verdict = 'ดึงหน้าตัวเล่นได้ แต่ไม่เจอโฆษณาครอบหรือลิงก์ตรง → เล่นผ่านเว็บอย่างเดียว (วัดได้จริง)';
    } else {
      verdict = 'เล่นผ่านเว็บอย่างเดียว — ดึงหน้าตัวเล่นเองไม่ได้ หรือไม่มี iframe ให้ดึง';
    }
    b.writeln('รายงานเช็กเว็บ — ${_clean(page.toString())}');
    b.writeln('เวลา: ${DateTime.now().toIso8601String()}');
    b.writeln('แอป ${info.version}+${info.buildNumber} / ${Platform.operatingSystem} ${Platform.operatingSystemVersion}');
    b.writeln();
    b.writeln('สรุป: $verdict');
    if (http['locked'] == true) {
      b.writeln('หมายเหตุ: ตัวเล่นล็อกโดเมน — ต้องมี Referer ของเว็บหลักถึงจะตอบ');
    }
    b.writeln();
    b.writeln('== 1. การเข้าถึงเว็บ ==');
    b.writeln(http['access']);
    b.writeln();
    b.writeln('== 2. โครงสร้างหน้าและตัวเล่น ==');
    b.writeln(http['struct']);
    b.writeln('การดึงหน้า iframe ด้วยแอป (Referer 3 แบบ):');
    b.writeln(http['frames']);
    b.writeln();
    b.writeln('== 3. ในเว็บวิว (45 วินาทีหรือจนกดสรุป) ==');
    b.writeln('โหลดหน้าเสร็จใน: ${_loadMs == null ? 'ไม่เสร็จ' : '$_loadMs ms'}');
    b.writeln('เจอลิงก์วิดีโอครั้งแรกที่: ${_firstMediaMs == null ? 'ไม่เจอ (ไม่ได้กดเล่น หรือโหลดแบบซ่อน)' : '$_firstMediaMs ms'}');
    b.writeln('คำขอ XHR/fetch ที่จับได้ในทุกเฟรม: $_resources; เกิดการกดเล่นวิดีโอจริง: ${_played ? 'ใช่' : 'ไม่'}');
    b.writeln('เฟรมที่ทำงาน (โดเมน): ${_frameHosts.isEmpty ? '-' : _frameHosts.join(', ')}');
    if (_kindCount.isNotEmpty) {
      b.writeln('แยกตามชนิด: ${_kindCount.entries.map((e) => '${e.key} ${e.value}').join(', ')}');
    }
    final hosts = _hostCount.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    if (hosts.isNotEmpty) {
      b.writeln('โดเมนที่เรียกมากสุด:');
      for (final h in hosts.take(10)) {
        b.writeln('  ${h.key}  ×${h.value}${_isAd(h.key) ? '  ← น่าจะโฆษณา/ติดตาม (เดา)' : ''}');
      }
    }
    b.writeln('ลิงก์วิดีโอที่เจอ: ${_media.isEmpty ? 'ไม่มี' : ''}');
    for (final m in _media) {
      b.writeln('  $m');
    }
    b.writeln('ป็อปอัป/หน้าต่างใหม่ที่ถูกบล็อก: $_popups; เปลี่ยนหน้าไปโดเมนอื่นที่ถูกบล็อก: $_blockedNav');
    if (_webErrors.isNotEmpty) {
      b.writeln('ข้อผิดพลาด:');
      for (final e in _webErrors.take(10)) {
        b.writeln('  $e');
      }
    }
    if (probe.isNotEmpty && probe['err'] == null) {
      final ph = probe['ph'];
      if (ph is Map && ph.isNotEmpty) {
        final es = ph.entries.toList()
          ..sort((a, b) => (b.value as num).compareTo(a.value as num));
        b.writeln('ทรัพยากรของเพจหลัก (Performance API) แยกโดเมน:');
        for (final e in es.take(10)) {
          b.writeln('  ${e.key}  ×${e.value}${_isAd('${e.key}') ? '  ← น่าจะโฆษณา/ติดตาม (เดา)' : ''}');
        }
      }
      b.writeln('หัวข้อหน้า: ${probe['title']}');
      b.writeln('ตัวเล่นใน JS: jwplayer=${probe['jw']}, videojs=${probe['vjs']}, Hls=${probe['hls']}');
      b.writeln('เต็มจอได้ (fullscreenEnabled): ${probe['fs']}');
      b.writeln('overlay ใหญ่ทับหน้า (น่าจะโฆษณา/หน้าครอบ): ${probe['big']}');
      final fr = probe['fr'];
      if (fr is List) {
        b.writeln('iframe ตอนนี้ในหน้า: ${fr.length}');
        for (final f in fr.take(6)) {
          b.writeln('  $f');
        }
      }
      final vs = probe['vs'];
      if (vs is List && vs.isNotEmpty) {
        b.writeln('แท็ก <video>: ${vs.length}');
        for (final v in vs.take(4)) {
          b.writeln('  $v');
        }
      }
      b.writeln('WebView UA: ${probe['ua']}');
    }
    b.writeln();
    b.writeln('ที่ยังบอกไม่ได้จากเครื่องมือนี้: อายุลิงก์วิดีโอ, DRM, การดาวน์โหลดจริง, การเลื่อนข้ามในวิดีโอ');
    return b.toString();
  }

  // ---------- UI ----------

  Widget _webView() => InAppWebView(
                key: ValueKey(_webUri),
                initialUrlRequest: URLRequest(url: WebUri.uri(_webUri!)),
                initialUserScripts: UnmodifiableListView([
                  UserScript(
                    source: _hookJs,
                    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                    forMainFrameOnly: false,
                  ),
                ]),
                onConsoleMessage: (_, m) {
                  if (m.message.startsWith('__sc:')) _onHook(m.message);
                },
                initialSettings: InAppWebViewSettings(
                  userAgent: _mobileUa,
                  incognito: !Platform.isAndroid,
                  javaScriptBridgeEnabled: false,
                  useShouldOverrideUrlLoading: true,
                  useOnLoadResource: true,
                  supportMultipleWindows: true,
                  allowFileAccess: false,
                  allowContentAccess: false,
                  mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
                  useOnDownloadStart: true,
                  disableDefaultErrorPage: true,
                  allowsInlineMediaPlayback: true,
                ),
                onWebViewCreated: (c) => _c = c,
                onCreateWindow: (_, __) async {
                  _popups++;
                  return false;
                },
                onDownloadStarting: (_, __) async => DownloadStartResponse(
                  handled: true,
                  action: DownloadStartResponseAction.CANCEL,
                ),
                shouldOverrideUrlLoading: (c, action) async {
                  final uri = Uri.tryParse(action.request.url?.toString() ?? '');
                  if (uri == null || uri.scheme != 'https') {
                    if (uri == null || uri.scheme != 'about') _blockedNav++;
                    return uri?.scheme == 'about'
                        ? NavigationActionPolicy.ALLOW
                        : NavigationActionPolicy.CANCEL;
                  }
                  if (action.isForMainFrame &&
                      _domain(uri.host) != _domain(_webUri?.host ?? '')) {
                    _blockedNav++;
                    return NavigationActionPolicy.CANCEL;
                  }
                  return NavigationActionPolicy.ALLOW;
                },
                onLoadResource: (_, res) => _onResource(res),
                onLoadStop: (_, __) => _loadMs ??= _sw.elapsedMilliseconds,
                onReceivedError: (_, req, err) {
                  if (_webErrors.length < 20) {
                    _webErrors.add('${_clean(req.url.toString())} → ${err.description}');
                  }
                },
                onReceivedHttpError: (_, req, res) {
                  if (_webErrors.length < 20) {
                    _webErrors.add('${_clean(req.url.toString())} → HTTP ${res.statusCode}');
                  }
                },
              );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('เครื่องมือเช็กเว็บ'),
        actions: [
          if (_report.isNotEmpty)
            IconButton(
              tooltip: 'คัดลอกรายงาน',
              icon: const Icon(Icons.copy_rounded),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _report));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('คัดลอกรายงานแล้ว')),
                );
              },
            ),
        ],
      ),
      body: _webUri != null
          ? Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Row(
                    children: [
                      Expanded(child: Text(_phase, maxLines: 2, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: () {
                          if (!(_done?.isCompleted ?? true)) _done?.complete();
                        },
                        child: Text('สรุปผลเลย ($_left)'),
                      ),
                    ],
                  ),
                ),
                Expanded(child: _webView()),
              ],
            )
          : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'ใส่ลิงก์หน้าตอนหรือหน้าหนัง แอปจะตรวจและสรุปเป็นรายงานให้คัดลอก '
            'รายงานไม่มีคุกกี้หรือโทเคน ลิงก์ตัดส่วนหลัง ? ออก และไม่ถูกส่งไปไหนเอง',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _url,
            enabled: !_running,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'ลิงก์ (https://…)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _running ? null : _run,
                  child: const Text('เริ่มตรวจ'),
                ),
              ),
              if (_webUri != null) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      if (!(_done?.isCompleted ?? true)) _done?.complete();
                    },
                    child: Text('สรุปผลเลย ($_left)'),
                  ),
                ),
              ],
            ],
          ),
          if (_phase.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(_phase),
          ],
          if (_report.isNotEmpty) ...[
            const SizedBox(height: 16),
            SelectableText(
              _report,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _report));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('คัดลอกรายงานแล้ว')),
                );
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('คัดลอกรายงาน'),
            ),
          ],
        ],
      ),
    );
  }
}
