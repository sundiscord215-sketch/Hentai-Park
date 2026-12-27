import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../../core/models.dart';
import '../../core/storage.dart';
import '../../library/downloads.dart';
import '../theme.dart';

/// Makes Telegram Web's own "Download" work inside the app. In a normal browser Telegram hands the finished file
/// to the browser as a blob link on a hidden `<a download>`; the app's WebView ignores that, so nothing happens.
/// This script catches that link, reads the blob and sends it to [TelegramSaver] chunk by chunk.
const telegramDownloadScript = r'''
(function () {
  if (window.__tgdl) return;
  window.__tgdl = 1;
  var CH = 524288;
  var pill = document.createElement('div');
  pill.style.cssText = 'position:fixed;right:12px;bottom:96px;z-index:2147483647;max-width:80vw;padding:10px 14px;' +
    'border-radius:23px;background:rgba(0,0,0,.78);color:#fff;font:600 14px sans-serif;display:none;' +
    'box-shadow:0 2px 8px rgba(0,0,0,.5);pointer-events:none';
  document.documentElement.appendChild(pill);
  var hideTimer = null;
  function say(text, ms) {
    pill.textContent = text;
    pill.style.display = 'block';
    clearTimeout(hideTimer);
    if (ms) hideTimer = setTimeout(function () { pill.style.display = 'none'; }, ms);
  }
  function b64(u8) {
    var s = '';
    for (var i = 0; i < u8.length; i += 32768) s += String.fromCharCode.apply(null, u8.subarray(i, i + 32768));
    return btoa(s);
  }
  function extOf(name, mime) {
    var m = /\.([A-Za-z0-9]{2,5})$/.exec(name || '');
    if (m) return m[1].toLowerCase();
    mime = (mime || '').toLowerCase();
    if (mime.indexOf('png') >= 0) return 'png';
    if (mime.indexOf('webp') >= 0) return 'webp';
    if (mime.indexOf('gif') >= 0) return 'gif';
    if (mime.indexOf('jpeg') >= 0) return 'jpg';
    if (mime.indexOf('webm') >= 0) return 'webm';
    if (mime.indexOf('quicktime') >= 0) return 'mov';
    if (mime.indexOf('mp4') >= 0) return 'mp4';
    return 'bin';
  }
  var busy = false, pending = [];
  async function save(href, name) {
    if (busy) { pending.push([href, name]); say('อยู่ในคิว ' + pending.length + ' ไฟล์'); return; }
    busy = true;
    try {
      say('เริ่มดึงไฟล์…');
      var resp = await fetch(href);
      if (!resp.ok) throw new Error('HTTP ' + resp.status);
      var blob = await resp.blob();
      var ext = extOf(name, blob.type), id = 'd' + Date.now().toString(36), total = blob.size, seq = 0, pos = 0;
      if (!total) throw new Error('empty');
      while (pos < total) {
        var end = Math.min(total, pos + CH);
        var buf = new Uint8Array(await blob.slice(pos, end).arrayBuffer());
        pos = end;
        var ok = await window.flutter_inappwebview.callHandler('tgdl', id, seq++, b64(buf), pos >= total, ext, name || '');
        if (ok !== 'ok') throw new Error(ok === 'type' ? 'type' : 'save');
        say('กำลังบันทึกในแอป ' + Math.floor(pos * 100 / total) + '%');
      }
      say('\u2714 บันทึกในแอปแล้ว (หน้าดาวน์โหลด)', 4000);
    } catch (x) {
      var m = String(x && x.message ? x.message : x);
      window.__tgdlErr = m;
      say('\u2716 ' + (m === 'type' ? 'ชนิดไฟล์นี้ยังไม่รองรับ' : m === 'save' ? 'ส่งไฟล์เข้าแอปไม่ได้' : 'ผิดพลาด: ' + m), 8000);
    }
    busy = false;
    var next = pending.shift();
    if (next) save(next[0], next[1]);
  }
  function isBlobDownload(a) {
    return a && a.tagName === 'A' && a.hasAttribute('download') && !!a.href;
  }
  say('\u2714 ตัวช่วยบันทึกในแอปพร้อมแล้ว', 3000);
  var origClick = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (isBlobDownload(this)) { save(this.href, this.getAttribute('download') || ''); return; }
    return origClick.apply(this, arguments);
  };
  var origDispatch = EventTarget.prototype.dispatchEvent;
  EventTarget.prototype.dispatchEvent = function (ev) {
    if (ev && ev.type === 'click' && isBlobDownload(this)) { save(this.href, this.getAttribute('download') || ''); return true; }
    return origDispatch.apply(this, arguments);
  };
  document.addEventListener('click', function (ev) {
    var a = ev.target && ev.target.closest ? ev.target.closest('a[download]') : null;
    if (isBlobDownload(a)) { ev.preventDefault(); ev.stopPropagation(); save(a.href, a.getAttribute('download') || ''); }
  }, true);
})();
''';

/// Receives the chunks sent by [telegramDownloadScript] and files the result in the app's downloads.
class TelegramSaver {
  TelegramSaver(this.context);
  final BuildContext context;
  static const _videoExts = {'mp4', 'webm', 'mov', 'mkv', 'm4v'};
  static const _imageExts = {'jpg', 'jpeg', 'png', 'webp', 'gif'};
  static const _maxBytes = 3 * 1024 * 1024 * 1024;
  final _files = <String, RandomAccessFile>{};
  final _paths = <String, String>{};
  final _sizes = <String, int>{};

  Future<String> handle(List<dynamic> args) async {
    try {
      if (args.length < 6) return 'err';
      final id = args[0].toString();
      final seq = int.tryParse(args[1].toString()) ?? -1;
      final done = args[3] == true;
      final ext = args[4].toString().toLowerCase();
      final name = args[5].toString();
      if (!RegExp(r'^d[a-z0-9]{4,20}$').hasMatch(id)) return 'err';
      if (!_videoExts.contains(ext) && !_imageExts.contains(ext)) return 'type';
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
      if (done) await _finish(id, ext, name);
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

  String _title(String name) {
    final base = p.basenameWithoutExtension(name).trim();
    if (base.isNotEmpty) return base;
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Telegram ${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
  }

  Future<void> _finish(String id, String ext, String name) async {
    final file = _files.remove(id);
    final path = _paths.remove(id);
    final size = _sizes.remove(id) ?? 0;
    await file?.close();
    if (path == null) return;
    final temp = File(path);
    try {
      final manager = DownloadManager.instance;
      final uid = 'tg${DateTime.now().millisecondsSinceEpoch}';
      final title = _title(name);
      if (_videoExts.contains(ext)) {
        final item = WorkItem({
          'id': uid,
          'title': title,
          'cover': '',
          'mediaKind': 'video',
        }, localSource);
        final episode = Chapter('1', title);
        final dir = manager.webVideoDirectory(item, episode);
        await dir.create(recursive: true);
        final target = File(p.join(dir.path, 'video.$ext'));
        await temp.copy(target.path);
        if (!manager.registerWebVideo(item, episode, target)) {
          throw const FileSystemException('register');
        }
      } else {
        final dir = Directory(
          p.join(manager.root.path, safeFileName(localSource), safeFileName(uid)),
        );
        final chapterDir = Directory(p.join(dir.path, safeFileName('_')));
        await chapterDir.create(recursive: true);
        final image = File(p.join(chapterDir.path, '0001.img'));
        await temp.copy(image.path);
        await File(p.join(chapterDir.path, 'pages.json')).writeAsString(
          jsonEncode({
            'title': title,
            'pages': [
              {'index': 0, 'file': '0001.img'},
            ],
          }),
        );
        final item = WorkItem({
          'id': uid,
          'title': title,
          'cover': image.uri.toString(),
          'pages': 1,
        }, localSource);
        await File(
          p.join(dir.path, 'work.json'),
        ).writeAsString(jsonEncode(item.toJson()));
        manager.addCompleted(
          DownloadTask(
            media: DownloadMedia.comic,
            item: item,
            chapters: [Chapter('_', title)],
            dir: dir.path,
            status: DownloadStatus.done,
            done: 1,
            total: 1,
            bytes: size,
            completed: {'_'},
          ),
        );
      }
    } catch (_) {
      if (context.mounted) context.toast('บันทึกไฟล์ไม่สำเร็จ');
    } finally {
      try {
        await temp.delete();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    for (final id in _files.keys.toList()) {
      await _drop(id);
    }
  }
}
