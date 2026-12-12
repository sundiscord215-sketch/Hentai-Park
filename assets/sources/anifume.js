/* Anifume (anifume.com) — Thai-subbed anime listing, custom CMS.
 * Confirmed on the live site 2026-12-12: list (/, /page/N), search (/search/<kw>, /search/<kw>/page/N),
 * series page (/<id>) with episode links (/<id>/<token>). The player is injected by the site's script on the
 * episode page, so playback opens the episode page in the app's web player (webVideo).
 * NOT confirmed: which hosts the player frame uses (frameDomains is empty — if the player stays blank,
 * the host has to be added). Not run in the app yet. */
(function () {
  const ORIGIN = 'https://anifume.com';
  const ID = /^\d{1,9}$/;
  // Injected into the episode page: keep only the player iframe, full screen, plus an overlay (back/forward 10s,
  // play/pause, seek bar, fullscreen). The app adds previous/next/download buttons below and calls
  // window.__pkPrev / __pkNext / __pkSrc. The player iframe is same-origin, so its <video> can be driven here.
  const PLAYER_SCRIPT = `(function(){
    var tries = 0, root = null, hideTimer = null, frame = null, ui = {};
    var num = function(t){ var m = /ตอนที่\\s*(\\d+)/.exec(t || ''); return m ? parseInt(m[1], 10) : null; };
    var cur = num(document.title);
    var eps = {};
    [].forEach.call(document.querySelectorAll('a[href]'), function(a){
      var n = num(a.textContent); if (n !== null && !eps[n]) eps[n] = a.href;
    });
    window.__pkPrev = function(){ if (cur !== null && eps[cur - 1]) location.href = eps[cur - 1]; };
    window.__pkNext = function(){ if (cur !== null && eps[cur + 1]) location.href = eps[cur + 1]; };
    window.__pkSrc = function(){ var v = video(); return v ? (v.currentSrc || v.src || '') : ''; };
    function video(){ try { return frame && frame.contentDocument.querySelector('video'); } catch (e) { return null; } }
    function fmt(t){ if (!isFinite(t)) t = 0; t = Math.floor(t); var m = Math.floor(t / 60), s = t % 60; return (m < 10 ? '0' : '') + m + ':' + (s < 10 ? '0' : '') + s; }
    function isFull(){ return !!(document.fullscreenElement || document.webkitFullscreenElement); }
    function show(){
      if (!root) return;
      root.style.visibility = 'visible'; root.style.opacity = '1';
      ui.top.style.display = isFull() ? 'flex' : 'none';
      clearTimeout(hideTimer);
      hideTimer = setTimeout(function(){ root.style.opacity = '0'; setTimeout(function(){ if (root.style.opacity === '0') root.style.visibility = 'hidden'; }, 300); }, 3500);
    }
    function mk(tag, css, txt){ var e = document.createElement(tag); e.style.cssText = css; if (txt) e.textContent = txt; return e; }
    function btn(label, css, fn){
      var b = mk('button', 'pointer-events:auto;border:0;color:#F2F2F7;font-size:26px;background:transparent;padding:6px 14px;' + css, label);
      b.addEventListener('click', function(e){ e.stopPropagation(); fn(); show(); });
      return b;
    }
    function build(){
      root = mk('div', 'position:fixed;left:0;top:0;width:100vw;height:100vh;z-index:2147483647;pointer-events:none;opacity:0;transition:opacity .25s;font-family:sans-serif;');
      root.className = '__pkbar';
      ui.top = mk('div', 'position:absolute;left:0;right:0;top:0;height:40px;background:rgba(28,28,30,.7);display:none;align-items:center;justify-content:space-between;padding:0 14px;color:#F2F2F7;font-size:13px;pointer-events:auto;');
      ui.top.appendChild(mk('span', '', document.title.replace(/\\s*-\\s*Anifume.*$/, '')));
      var tb = mk('span', 'display:flex;gap:8px;');
      if (cur !== null && eps[cur - 1]) tb.appendChild(btn('ก่อนหน้า', 'font-size:13px;border:1px solid #48484A;border-radius:6px;padding:4px 10px;', window.__pkPrev));
      if (cur !== null && eps[cur + 1]) tb.appendChild(btn('ตอนถัดไป', 'font-size:13px;background:#A56BFF;color:#1C1C1E;border-radius:6px;padding:4px 10px;', window.__pkNext));
      ui.top.appendChild(tb);
      root.appendChild(ui.top);
      var mid = mk('div', 'position:absolute;left:0;right:0;top:50%;transform:translateY(-50%);display:flex;align-items:center;justify-content:center;gap:34px;');
      mid.appendChild(btn('⟲10', '', function(){ var v = video(); if (v) v.currentTime = Math.max(0, v.currentTime - 10); }));
      ui.play = btn('⏸', 'width:56px;height:56px;border-radius:50%;background:#A56BFF;color:#1C1C1E;padding:0;', function(){ var v = video(); if (v) { if (v.paused) v.play(); else v.pause(); } });
      mid.appendChild(ui.play);
      mid.appendChild(btn('10⟳', '', function(){ var v = video(); if (v) v.currentTime = v.currentTime + 10; }));
      root.appendChild(mid);
      var bot = mk('div', 'position:absolute;left:12px;right:12px;bottom:10px;display:flex;align-items:center;gap:10px;color:#F2F2F7;font-size:12px;');
      ui.cur = mk('span', '', '00:00');
      ui.bar = mk('div', 'flex:1;height:22px;display:flex;align-items:center;pointer-events:auto;');
      var track = mk('div', 'flex:1;height:4px;background:#48484A;border-radius:2px;position:relative;');
      ui.fill = mk('div', 'height:4px;width:0;background:#A56BFF;border-radius:2px;');
      track.appendChild(ui.fill); ui.bar.appendChild(track);
      ui.bar.addEventListener('click', function(e){
        e.stopPropagation();
        var v = video(), r = track.getBoundingClientRect();
        if (v && v.duration) v.currentTime = Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)) * v.duration;
        show();
      });
      ui.dur = mk('span', '', '00:00');
      bot.appendChild(ui.cur); bot.appendChild(ui.bar); bot.appendChild(ui.dur);
      bot.appendChild(btn('⛶', 'font-size:20px;padding:0 4px;', function(){
        var d = document.documentElement;
        if (isFull()) { (document.exitFullscreen || document.webkitExitFullscreen).call(document); }
        else { (d.requestFullscreen || d.webkitRequestFullscreen).call(d); }
      }));
      root.appendChild(bot);
      document.body.appendChild(root);
      try { frame.contentDocument.addEventListener('touchstart', show, true); frame.contentDocument.addEventListener('click', show, true); } catch (e) {}
      document.addEventListener('fullscreenchange', show);
      document.addEventListener('webkitfullscreenchange', show);
      setInterval(function(){
        var v = video(); if (!v) return;
        ui.cur.textContent = fmt(v.currentTime); ui.dur.textContent = fmt(v.duration);
        ui.fill.style.width = (v.duration ? Math.min(100, v.currentTime / v.duration * 100) : 0) + '%';
        ui.play.textContent = v.paused ? '▶' : '⏸';
      }, 500);
      show();
    }
    function fit() {
      var list = document.querySelectorAll('iframe');
      for (var i = 0; i < list.length; i++) {
        if ((list[i].src || '').indexOf('/player/') >= 0) { frame = list[i]; break; }
      }
      if (!frame) { if (++tries < 150) setTimeout(fit, 300); else console.log('__pv:missing'); return; }
      var st = document.createElement('style');
      st.textContent = 'html,body{margin:0!important;padding:0!important;background:#000!important;overflow:hidden!important}' +
        'body *:not(.__pk):not(.__pk *):not(.__pkbar):not(.__pkbar *){visibility:hidden!important}' +
        'body>*:not(.__pk):not(.__pkbar){display:none!important}' +
        '.__pk{display:block!important;visibility:visible!important;position:static!important;margin:0!important;padding:0!important;width:auto!important;height:auto!important;max-width:none!important;float:none!important;transform:none!important;overflow:visible!important}' +
        'iframe.__pkf{position:fixed!important;left:0!important;top:0!important;width:100vw!important;height:100vh!important;border:0!important;z-index:2147483646!important;visibility:visible!important;display:block!important;background:#000!important}';
      document.head.appendChild(st);
      var n = frame.parentElement;
      while (n && n !== document.body) { n.classList.add('__pk'); n = n.parentElement; }
      frame.classList.add('__pk'); frame.classList.add('__pkf');
      frame.setAttribute('allowfullscreen', 'true');
      var sib = frame.parentElement ? frame.parentElement.children : [];
      for (var j = 0; j < sib.length; j++) { if (sib[j] !== frame) sib[j].style.setProperty('display', 'none', 'important'); }
      build();
      console.log('__pv:found');
    }
    fit();
  })();`;
  const TOKEN = /^[A-Za-z0-9_-]{4,80}$/;
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const idOf = (v) => { const s = String(v ?? ''); if (!ID.test(s)) throw missing(); return s; };
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const segs = (href) => {
    try { const u = new URL(href, ORIGIN); return u.hostname.replace(/^www\./, '') === 'anifume.com' ? u.pathname.split('/').filter(Boolean) : []; } catch (_) { return []; }
  };

  Park.register({
    key: 'anifume', name: 'Anifume', version: '0.0.7', minAppVersion: '0.13.6',
    type: 'video', category: 'anime', color: '#8B5CF6', language: 'th',
    description: 'อนิเมะซับไทย (anifume.com)',
    homepage: ORIGIN,
    domains: ['anifume.com', 'www.anifume.com'],
    linkPatterns: ['https?://(?:www\\.)?anifume\\.com/(\\d+)/?$'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'auto' },
    media: { mode: 'native', scope: 'session', origin: ORIGIN },
    defaultFeed: 'latest',
    feeds: [{ key: 'latest', label: 'ล่าสุด' }],
    searchHint: 'ใช้คำสั้นๆ เช่น sword หรือ one',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      for (const a of doc.querySelectorAll('a[href]')) {
        const s = segs(a.getAttribute('href') || '');
        const img = a.querySelector('img');
        if (!img || s.length !== 1 || !ID.test(s[0]) || seen.has(s[0])) continue;
        seen.add(s[0]);
        items.push({
          id: s[0], mediaKind: 'video', coverAspect: 4 / 5,
          title: (img.getAttribute('alt') || '').trim() || s[0],
          cover: absolute(img.getAttribute('data-src') || img.getAttribute('src')),
        });
      }
      let total = 0;
      for (const a of doc.querySelectorAll('a[href*="/page/"]')) {
        const m = /\/page\/(\d+)/.exec(a.getAttribute('href') || '');
        if (m) total = Math.max(total, Number(m[1]));
      }
      return { items, page, hasNext: total > page, totalPages: total || undefined };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 20000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return doc;
    },

    async feed(key, { page = 1 } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      return this.parseList(await this.page(n > 1 ? `/page/${n}` : '/'), n);
    },

    async search({ keyword = '', page = 1 } = {}) {
      const q = String(keyword).trim();
      const n = Math.max(1, Math.floor(Number(page) || 1));
      if (!q) return this.feed('latest', { page: n });
      const base = `/search/${encodeURIComponent(q)}`;
      return this.parseList(await this.page(n > 1 ? `${base}/page/${n}` : base), n);
    },

    async detail(value) {
      const id = idOf(value);
      const doc = await this.page(`/${id}`);
      const title = text(doc.querySelector('h1')) || text(doc.querySelector('title')).replace(/\s*-\s*Anifume\s*$/i, '');
      if (!title) throw missing();
      const cover = doc.querySelector('meta[property="og:image"]')?.getAttribute('content') || doc.querySelector('img')?.getAttribute('src') || '';
      const chapters = [];
      const seen = new Set();
      for (const a of doc.querySelectorAll('a[href]')) {
        const s = segs(a.getAttribute('href') || '');
        if (s.length !== 2 || s[0] !== id || !TOKEN.test(s[1]) || seen.has(s[1])) continue;
        seen.add(s[1]);
        const name = text(a).replace(/^.*?(ตอนที่\s*\d+.*)$/, '$1');
        chapters.push({ id: s[1], title: name || s[1] });
      }
      return {
        id, title, cover: absolute(cover), url: `${ORIGIN}/${id}`,
        chapters: chapters.length ? chapters : null, tags: [], mediaKind: 'video',
      };
    },

    // Resolve the real mp4 behind the site's embedded jwplayer page so the app can play it natively
    // (no site page, no ads). If anything is missing, fall back to the web player (UNSUPPORTED).
    async videos(value, episodeId) {
      const id = idOf(value);
      let ep = episodeId && episodeId !== '_' ? String(episodeId) : '';
      if (!ep) {
        const d = await this.detail(id);
        ep = d.chapters?.[0]?.id || '';
      }
      if (!ep || !TOKEN.test(ep)) throw missing();
      const pageUrl = `${ORIGIN}/${id}/${ep}`;
      const page = await this.http.text(pageUrl, { timeout: 20000, headers: { Referer: ORIGIN + '/' } });
      const clean = (t) => String(t).replace(/\\\//g, '/').replace(/&amp;/g, '&');
      const html = clean(page);
      const b64 = (raw) => {
        const A = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
        const t = String(raw).replace(/-/g, '+').replace(/_/g, '/').replace(/=+$/, '');
        let out = '', bits = 0, acc = 0;
        for (const ch of t) {
          const v = A.indexOf(ch);
          if (v < 0) return '';
          acc = (acc << 6) | v; bits += 6;
          if (bits >= 8) { bits -= 8; out += String.fromCharCode((acc >> bits) & 255); }
        }
        return out;
      };
      const frames = [];
      const add = (u) => { const a = absolute(u); if (a && !frames.includes(a)) frames.push(a); };
      // The site builds the player iframe from base64 text in an inline script, so look at the plain HTML
      // first and then at every base64-looking literal.
      const re = /<iframe[^>]+src=["']([^"']*\/player\/[^"']*)["']/gi;
      let m;
      while ((m = re.exec(html))) add(m[1]);
      const direct = /["'(]((?:https?:)?\/\/[^"'\s<>]*\/player\/[^"'\s<>]*|\/player\/[^"'\s<>]*)["')]/gi;
      while ((m = direct.exec(html))) add(m[1]);
      const lits = html.match(/[A-Za-z0-9+/_-]{16,}={0,2}/g) || [];
      for (const lit of lits.slice(0, 40)) {
        const dec = clean(b64(lit));
        if (!dec || /[^\x09\x0a\x0d\x20-\x7e]/.test(dec)) continue;
        const hit = dec.match(/(?:https?:)?\/\/[^"'\s<>]*\/player\/[^"'\s<>]*|\/player\/[^"'\s<>]*/);
        if (hit) add(hit[0]);
      }
      const results = [];
      for (const frame of frames.slice(0, 2)) {
        if (!frame) continue;
        let body = '';
        try { body = clean(await this.http.text(frame, { timeout: 20000, headers: { Referer: pageUrl } })); } catch (_) { continue; }
        const found = body.match(/https?:\/\/[^"'\s<>\\]+?\.mp4[^"'\s<>\\]*/i) || body.match(/\/\/[^"'\s<>\\]+?\.mp4[^"'\s<>\\]*/i);
        if (!found) continue;
        let url = found[0];
        if (url.startsWith('//')) url = 'https:' + url;
        url = url.replace(/^http:/, 'https:');
        results.push({
          url, quality: 720, label: results.length ? 'สำรอง' : 'หลัก',
          headers: { Referer: ORIGIN + '/' }, preferred: results.length === 0,
        });
      }
      if (!results.length) throw Park.error('UNSUPPORTED', 'เล่นผ่านหน้าเว็บในแอป');
      return results;
    },

    async webVideo(value, episodeId) {
      const id = idOf(value);
      let ep = episodeId && episodeId !== '_' ? String(episodeId) : '';
      if (!ep) {
        const d = await this.detail(id);
        ep = d.chapters?.[0]?.id || '';
      }
      if (!ep || !TOKEN.test(ep)) throw missing();
      return { url: `${ORIGIN}/${id}/${ep}`, navigationDomains: ['anifume.com'], frameDomains: [], script: PLAYER_SCRIPT };
    },
  });
})();
