import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import '../theme.dart';

/// Floating download button for Telegram Web K. It only shows while the media viewer is open, reads the
/// opened photo/video through the page itself (Telegram serves files through its own service worker, so the
/// app cannot fetch them directly) and hands the bytes to [TelegramSaver] chunk by chunk.
const telegramDownloadScript = r'''
(function () {
  if (window.__tgdl) return;
  window.__tgdl = 1;
  var CH = 524288;
  var sleep = function (ms) { return new Promise(function (r) { setTimeout(r, ms); }); };
  function mk(css, text) {
    var d = document.createElement('div');
    d.style.cssText = css;
    d.textContent = text;
    return d;
  }
  var base = 'position:fixed;right:12px;z-index:2147483647;min-width:46px;height:46px;padding:0 10px;border-radius:23px;' +
    'background:rgba(0,0,0,.72);color:#fff;font:600 14px sans-serif;display:none;align-items:center;justify-content:center;' +
    'box-shadow:0 2px 8px rgba(0,0,0,.5)';
  var btn = mk(base + ';bottom:96px', '\u2B07');      // saves the item open in the viewer
  var qbtn = mk(base + ';bottom:150px', '');           // queue status, tap to stop
  var busy = false, running = false, stop = false, queue = [];

  function viewer() { return document.querySelector('.media-viewer-whole'); }
  function target() {
    var root = viewer();
    if (!root) return null;
    var vids = root.querySelectorAll('video');
    for (var i = 0; i < vids.length; i++) {
      var s = vids[i].currentSrc || vids[i].src;
      if (s) return { el: vids[i], src: s, video: true };
    }
    var imgs = root.querySelectorAll('img'), best = null, area = 0;
    for (var j = 0; j < imgs.length; j++) {
      var im = imgs[j];
      if (im.closest('.media-viewer-topbar, .media-viewer-buttons, .avatar')) continue;
      var a = (im.naturalWidth || 0) * (im.naturalHeight || 0);
      if (im.src && a > area) { area = a; best = im; }
    }
    return best ? { el: best, src: best.currentSrc || best.src, video: false, area: area } : null;
  }
  function b64(u8) {
    var s = '';
    for (var i = 0; i < u8.length; i += 32768) s += String.fromCharCode.apply(null, u8.subarray(i, i + 32768));
    return btoa(s);
  }
  function ext(mime, video) {
    mime = (mime || '').toLowerCase();
    if (mime.indexOf('png') >= 0) return 'png';
    if (mime.indexOf('webp') >= 0) return 'webp';
    if (mime.indexOf('gif') >= 0) return 'gif';
    if (mime.indexOf('jpeg') >= 0 || mime.indexOf('jpg') >= 0) return 'jpg';
    if (mime.indexOf('webm') >= 0) return 'webm';
    if (mime.indexOf('quicktime') >= 0) return 'mov';
    if (mime.indexOf('mp4') >= 0) return 'mp4';
    return video ? 'mp4' : 'jpg';
  }
  function send(id, seq, bytes, done, e) {
    return window.flutter_inappwebview.callHandler('tgdl', id, seq, b64(bytes), done, e);
  }
  async function run(t, onPct) {
    var id = 'd' + Date.now().toString(36), start = 0, total = 0, seq = 0, e = t.video ? 'mp4' : 'jpg';
    while (true) {
      var end = start + CH - 1;
      if (total) end = Math.min(end, total - 1);
      var r = await fetch(t.src, { headers: { Range: 'bytes=' + start + '-' + end } });
      if (r.status !== 206 && r.status !== 200) throw new Error('HTTP ' + r.status);
      if (seq === 0) e = ext(r.headers.get('Content-Type'), t.video);
      var cr = r.headers.get('Content-Range'), m = cr && /\/(\d+)$/.exec(cr);
      if (m) total = +m[1];
      var buf = new Uint8Array(await r.arrayBuffer());
      var whole = r.status === 200;
      if (whole && !total) total = buf.length;
      start += buf.length;
      var done = whole || buf.length === 0 || (total > 0 && start >= total) || (!total && buf.length < CH);
      var ok = await send(id, seq++, buf, done, e);
      if (ok !== 'ok') throw new Error('save');
      if (total && onPct) onPct(Math.min(99, Math.floor(start * 100 / total)));
      if (done) break;
    }
  }

  // Manual button inside the viewer (single item).
  btn.addEventListener('click', async function (ev) {
    ev.stopPropagation(); ev.preventDefault();
    if (busy || running) return;
    busy = true;
    try {
      var t = target();
      if (!t) throw new Error('no media');
      await run(t, function (p) { btn.textContent = p + '%'; });
      btn.textContent = '\u2714';
    } catch (x) { fail(x); btn.textContent = '\u2716'; }
    setTimeout(function () { btn.textContent = '\u2B07'; busy = false; }, 2500);
  }, true);

  // Real taps in Telegram K are touch events on handhelds; fire both kinds so the viewer opens either way.
  function fire(el, type, cls) {
    try { el.dispatchEvent(new cls(type, { bubbles: true, cancelable: true, view: window })); } catch (_) {}
  }
  function tap(el) {
    fire(el, 'touchstart', window.TouchEvent || Event);
    fire(el, 'touchend', window.TouchEvent || Event);
  }
  function click(el) {
    fire(el, 'mousedown', MouseEvent); fire(el, 'mouseup', MouseEvent); fire(el, 'click', MouseEvent);
  }
  async function openViewer(el) {
    tap(el);
    for (var i = 0; i < 6 && !viewer(); i++) await sleep(150);
    if (!viewer()) { click(el); for (var k = 0; k < 10 && !viewer(); k++) await sleep(150); }
    return !!viewer();
  }
  async function closeViewer() {
    for (var n = 0; n < 3 && viewer(); n++) {
      document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', code: 'Escape', keyCode: 27, which: 27, bubbles: true }));
      await sleep(500);
      if (!viewer()) break;
      var back = document.querySelector('.media-viewer-topbar-left button');
      if (back) { tap(back); click(back); await sleep(500); }
    }
  }
  async function waitMedia() {
    var last = -1, same = 0, t = null;
    for (var i = 0; i < 40; i++) {
      await sleep(300);
      t = target();
      if (!t) continue;
      if (t.video) return t;
      if (t.area === last) same++; else { same = 0; last = t.area; }
      if (same >= 2 && i >= 3) return t;
    }
    return t;
  }

  function fail(x) {
    var msg = String(x && x.message ? x.message : x);
    window.__tgdlErr = msg;
    var hint = msg.indexOf('HTTP') === 0 ? 'ดึงไฟล์ไม่ได้ ' + msg : msg === 'save' ? 'ส่งไฟล์เข้าแอปไม่ได้' :
      msg === 'open' ? 'เปิดตัวดูสื่อไม่ได้' : msg === 'media' || msg === 'no media' ? 'ไม่พบไฟล์ในตัวดู' : 'ผิดพลาด: ' + msg;
    qbtn.textContent = '\u2716 ' + hint;
    qbtn.__flash = true; qbtn.style.display = 'flex';
    setTimeout(function () { qbtn.__flash = false; refreshQ(); }, 8000);
  }
  function setBadge(job, text) { job.badge.textContent = text; }
  function refreshQ() {
    var left = queue.length + (running ? 1 : 0);
    qbtn.style.display = left > 0 || qbtn.__flash ? 'flex' : 'none';
  }
  async function pump() {
    if (running) return;
    running = true; stop = false;
    var okCount = 0, failCount = 0, total = queue.length, lastErr = false;
    while (queue.length && !stop) {
      var job = queue.shift(), idx = total - queue.length;
      qbtn.textContent = idx + '/' + total;
      refreshQ();
      try {
        setBadge(job, '\u23F3');
        if (!viewer()) { if (!(await openViewer(job.el))) throw new Error('open'); }
        var t = await waitMedia();
        if (!t) throw new Error('media');
        await run(t, function (p) { setBadge(job, p + '%'); qbtn.textContent = idx + '/' + total + ' \u00B7 ' + p + '%'; });
        setBadge(job, '\u2714'); job.state = 'done'; okCount++;
      } catch (x) {
        fail(x); lastErr = true;
        setBadge(job, '\u2716'); job.state = 'err'; failCount++;
      }
      await closeViewer();
      await sleep(300);
    }
    queue.forEach(function (j) { setBadge(j, '\u2B07'); j.state = ''; });
    queue = [];
    running = false;
    if (!lastErr) {
      qbtn.textContent = (stop ? '\u23F9 ' : '\u2714 ') + okCount + (failCount ? ' / \u2716 ' + failCount : '');
      qbtn.__flash = true; refreshQ();
      setTimeout(function () { qbtn.__flash = false; refreshQ(); }, 4000);
    }
  }
  qbtn.addEventListener('click', function (ev) {
    ev.stopPropagation(); ev.preventDefault();
    if (running) stop = true;
  }, true);

  function decorate() {
    var sel = '.bubble .album-item-media, .bubble .attachment.media-container, .bubble .attachment > .media-container';
    var els = document.querySelectorAll(sel);
    for (var i = 0; i < els.length; i++) {
      var el = els[i];
      if (el.__pktg) continue;
      if (!el.querySelector('img, video, canvas')) continue;
      if (el.closest('.sticker, .document, .media-sticker-wrapper')) continue;
      el.__pktg = 1;
      if (getComputedStyle(el).position === 'static') el.style.position = 'relative';
      var badge = mk('position:absolute;top:4px;left:4px;z-index:5;min-width:30px;height:30px;padding:0 6px;border-radius:15px;' +
        'background:rgba(0,0,0,.65);color:#fff;font:600 13px sans-serif;display:flex;align-items:center;justify-content:center', '\u2B07');
      (function (el, badge) {
        var job = { el: el, badge: badge, state: '' };
        var last = 0;
        var on = function (ev) {
          ev.stopPropagation();
          if (ev.type === 'touchstart' || ev.type === 'pointerdown' || ev.type === 'mousedown' || ev.type === 'mouseup') return;
          var now = Date.now();
          if (now - last < 600) return;
          last = now;
          if (job.state === 'queued' || job.state === 'run') return;
          job.state = 'queued'; setBadge(job, '\u23F3');
          queue.push(job); refreshQ(); pump();
        };
        ['pointerdown', 'mousedown', 'mouseup', 'touchstart', 'touchend', 'click'].forEach(function (n) {
          badge.addEventListener(n, on, true);
        });
      })(el, badge);
      el.appendChild(badge);
    }
  }
  document.documentElement.appendChild(btn);
  document.documentElement.appendChild(qbtn);
  setInterval(function () {
    btn.style.display = viewer() && !running ? 'flex' : 'none';
    decorate();
  }, 800);
})();
''';

/// Receives the chunks sent by [telegramDownloadScript], assembles the file and saves it to the gallery.
class TelegramSaver {
  TelegramSaver(this.context);
  final BuildContext context;
  static const _exts = {'mp4', 'webm', 'mov', 'jpg', 'png', 'webp', 'gif'};
  static const _maxBytes = 3 * 1024 * 1024 * 1024;
  final _files = <String, RandomAccessFile>{};
  final _paths = <String, String>{};
  final _sizes = <String, int>{};

  Future<String> handle(List<dynamic> args) async {
    try {
      if (args.length < 5) return 'err';
      final id = args[0].toString();
      final seq = int.tryParse(args[1].toString()) ?? -1;
      final done = args[3] == true;
      final ext = args[4].toString();
      if (!RegExp(r'^d[a-z0-9]{4,20}$').hasMatch(id) || !_exts.contains(ext)) {
        return 'err';
      }
      final bytes = base64Decode(args[2].toString());
      if (seq == 0) {
        final dir = await getTemporaryDirectory();
        final path = '${dir.path}/tg_$id.$ext';
        _paths[id] = path;
        _files[id] = await File(path).open(mode: FileMode.write);
        _sizes[id] = 0;
      }
      final file = _files[id];
      if (file == null) return 'err';
      final size = (_sizes[id] ?? 0) + bytes.length;
      if (size > _maxBytes) {
        await _drop(id);
        return 'err';
      }
      _sizes[id] = size;
      await file.writeFrom(bytes);
      if (done) await _finish(id, ext);
      return 'ok';
    } catch (_) {
      return 'err';
    }
  }

  Future<void> _drop(String id) async {
    final file = _files.remove(id);
    final path = _paths.remove(id);
    _sizes.remove(id);
    try {
      await file?.close();
      if (path != null) await File(path).delete();
    } catch (_) {}
  }

  Future<void> _finish(String id, String ext) async {
    final file = _files.remove(id);
    final path = _paths.remove(id);
    _sizes.remove(id);
    await file?.close();
    if (path == null) return;
    try {
      var granted = await Gal.hasAccess(toAlbum: true);
      if (!granted) granted = await Gal.requestAccess(toAlbum: true);
      if (!granted) {
        if (context.mounted) context.toast('ไม่ได้รับสิทธิ์บันทึกลงแกลเลอรี');
        return;
      }
      if (const {'mp4', 'webm', 'mov'}.contains(ext)) {
        await Gal.putVideo(path, album: 'HentaiPark');
      } else {
        await Gal.putImage(path, album: 'HentaiPark');
      }
      if (context.mounted) context.toast('บันทึกลงแกลเลอรีแล้ว (อัลบั้ม HentaiPark)');
    } catch (_) {
      if (context.mounted) context.toast('บันทึกไฟล์ไม่สำเร็จ');
    } finally {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    for (final id in _files.keys.toList()) {
      await _drop(id);
    }
  }
}
