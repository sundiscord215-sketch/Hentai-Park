import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../engine/source_manager.dart';
import '../../library/download_selection.dart';
import '../../library/downloads.dart';
import '../theme.dart';

/// Adds a small round download button on every video of an X page (custom build).
/// The page script only reports the tweet id; the app resolves the files with the download source.
const xDownloadButtonScript = r'''
(function () {
  if (window.__pkdl) return;
  window.__pkdl = 1;
  var ID = /\/status\/(\d{5,25})/;
  var st = document.createElement('style');
  st.textContent = '.pkdl{position:absolute;top:8px;right:8px;width:34px;height:34px;border-radius:50%;background:rgba(0,0,0,.68);border:1px solid rgba(255,255,255,.45);display:flex;align-items:center;justify-content:center;z-index:60;cursor:pointer;padding:0;margin:0;color:#fff}.pkdl svg{width:18px;height:18px;fill:none;stroke:#fff;stroke-width:2;stroke-linecap:round;stroke-linejoin:round;pointer-events:none}.pkdl.busy{opacity:.55}.pkdl.ok{background:#1d9bf0;border-color:#1d9bf0}.pkdl.err{background:#f4212e;border-color:#f4212e}';
  (document.head || document.documentElement).appendChild(st);
  var NS = 'http://www.w3.org/2000/svg';
  var ICON = ['M12 4v11', 'M7 11l5 5 5-5', 'M5 20h14'];
  var CHECK = ['M5 12l5 5 9-10'];
  var CROSS = ['M6 6l12 12', 'M18 6L6 18'];
  function setIcon(el, paths) {
    while (el.firstChild) el.removeChild(el.firstChild);
    var svg = document.createElementNS(NS, 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    for (var i = 0; i < paths.length; i++) {
      var p = document.createElementNS(NS, 'path');
      p.setAttribute('d', paths[i]);
      svg.appendChild(p);
    }
    el.appendChild(svg);
  }
  function tweetId(article) {
    var t = article.querySelector('a[href*="/status/"] time');
    var a = t && t.closest('a');
    if (!a) a = article.querySelector('a[href*="/status/"]');
    var m = a && ID.exec(a.getAttribute('href') || '');
    return m ? m[1] : '';
  }
  function attach(vp) {
    if (vp.querySelector('.pkdl')) return;
    var art = vp.closest('article');
    var id = art ? tweetId(art) : (ID.exec(location.pathname) || [])[1] || '';
    if (!id) return;
    if (getComputedStyle(vp).position === 'static') vp.style.position = 'relative';
    var b = document.createElement('div');
    b.className = 'pkdl';
    b.setAttribute('role', 'button');
    b.setAttribute('aria-label', 'download');
    setIcon(b, ICON);
    b.addEventListener('click', function (e) {
      e.stopPropagation();
      e.preventDefault();
      if (b.classList.contains('busy')) return;
      b.className = 'pkdl busy';
      var h = window.flutter_inappwebview;
      var call = h && h.callHandler ? h.callHandler('pkdl', id) : Promise.resolve('err');
      call.then(function (r) {
        var ok = r === 'ok';
        b.className = 'pkdl ' + (ok ? 'ok' : 'err');
        setIcon(b, ok ? CHECK : CROSS);
      }, function () {
        b.className = 'pkdl err';
        setIcon(b, CROSS);
      }).then(function () {
        setTimeout(function () { b.className = 'pkdl'; setIcon(b, ICON); }, 3000);
      });
    }, true);
    vp.appendChild(b);
  }
  var timer = 0;
  function scan() {
    timer = 0;
    try {
      var list = document.querySelectorAll('[data-testid="videoPlayer"]');
      for (var i = 0; i < list.length; i++) attach(list[i]);
      var vids = document.querySelectorAll('article video');
      for (var j = 0; j < vids.length; j++) {
        var v = vids[j];
        if (v.closest('[data-testid="videoPlayer"]')) continue;
        if (v.parentElement) attach(v.parentElement);
      }
    } catch (e) {
      window.__pkdlErr = String(e && e.message || e);
    }
  }
  function later() { if (!timer) timer = setTimeout(scan, 300); }
  new MutationObserver(later).observe(document.documentElement, { childList: true, subtree: true });
  setInterval(scan, 2000);
  scan();
})();
''';

/// Page self-check used after a page load: returns 'ok' or a short reason when no button appeared.
const xDownloadButtonCheck = r'''
(function () {
  if (!window.__pkdl) return 'สคริปต์ปุ่มโหลดยังไม่ทำงาน';
  if (window.__pkdlErr) return 'สคริปต์ผิดพลาด: ' + window.__pkdlErr;
  var v = document.querySelectorAll('video').length;
  var b = document.querySelectorAll('.pkdl').length;
  if (v > 0 && b === 0) return 'พบวิดีโอ ' + v + ' อัน แต่ปุ่มยังไม่ขึ้น';
  return 'ok';
})();
''';

/// Resolves the tweet's videos with [via] (the download account) and queues the best quality straight away.
/// Returns 'ok' or an error message for the page button.
Future<String> quickDownloadTweet(
  BuildContext context,
  String via,
  String id,
) async {
  try {
    final manager = SourceManager.instance;
    final detail = await manager.detail(via, id);
    final episodes = detail.videoEpisodes;
    final sources = await manager.videos(
      via,
      detail.id,
      episodeId: episodes.first.id,
    );
    if (sources.isEmpty) {
      if (context.mounted) context.toast('ทวีตนี้ไม่มีไฟล์วิดีโอให้โหลด');
      return 'err';
    }
    final picked = sources.firstWhere(
      (s) => s.preferred,
      orElse: () => sources.first,
    );
    final item = detail.toItem();
    if (DownloadManager.instance.hasRestoreFailure(item.uid)) {
      if (context.mounted) {
        context.toast('บันทึกการโหลดเดิมเสีย ไปจัดการที่หน้าดาวน์โหลด');
      }
      return 'err';
    }
    if (DownloadManager.instance.task(item.uid)?.isVideo == true) {
      await DownloadManager.instance.pauseAndWait(item.uid);
    }
    DownloadManager.instance.enqueueVideo(
      item,
      episodes,
      quality: picked.quality,
      selection: DownloadSelection.pick(
        sources,
        picked,
        episodeId: episodes.first.id,
      ),
    );
    if (context.mounted) context.toast('เริ่มโหลดแล้ว · ${picked.label}');
    return 'ok';
  } catch (e) {
    if (context.mounted) {
      context.toast(e is SourceError ? e.message : 'โหลดไม่สำเร็จ ลองใหม่อีกครั้ง');
    }
    return 'err';
  }
}
