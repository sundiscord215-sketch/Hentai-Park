/* Anifume (anifume.com) — Thai-subbed anime listing, custom CMS.
 * Confirmed on the live site 2026-12-12: list (/, /page/N), search (/search/<kw>, /search/<kw>/page/N),
 * series page (/<id>) with episode links (/<id>/<token>). The player is injected by the site's script on the
 * episode page, so playback opens the episode page in the app's web player (webVideo).
 * NOT confirmed: which hosts the player frame uses (frameDomains is empty — if the player stays blank,
 * the host has to be added). Not run in the app yet. */
(function () {
  const ORIGIN = 'https://anifume.com';
  const ID = /^\d{1,9}$/;
  // Injected into the episode page: keep only the player iframe, full screen, with our own overlay
  // (tap to show/hide, back/forward 10s, play/pause, draggable seek bar, fullscreen request).
  // The app polls window.__pkState and window.__pkCmd (no JS bridge exists) and adds the episode buttons.
  const PLAYER_SCRIPT = `(function(){
    var tries = 0, hideTimer = null, frame = null, ui = {}, shown = false, drag = false;
    var P = '#A56BFF', D = '#1C1C1E';
    window.__pkCmd = '';
    window.__pkState = null;
    window.__pkPlay = function(){
      try { var w = frame.contentWindow; if (w && w.jwplayer) { w.jwplayer().play(true); } } catch (e) {}
      try { var d = frame.contentDocument.querySelector('.jw-icon-display'); if (d && !video()) d.click(); } catch (e) {}
      var v = video(); if (v) { try { v.muted = false; var r = v.play(); if (r && r.catch) r.catch(function(){}); } catch (e) {} } };
    window.__pkSrc = function(){ var v = video(); return v ? (v.currentSrc || v.src || '') : ''; };
    function jw(){ try { var w = frame && frame.contentWindow; return w && w.jwplayer ? w.jwplayer() : null; } catch (e) { return null; } }
    function levels(){ try { var j = jw(); var l = j && j.getQualityLevels ? j.getQualityLevels() : null; return l && l.length ? l : []; } catch (e) { return []; } }
    function curLevel(){ try { var j = jw(); return j && j.getCurrentQuality ? j.getCurrentQuality() : 0; } catch (e) { return 0; } }
    function closeMenu(){ if (ui.menu) { ui.menu.remove(); ui.menu = null; } }
    function toggleMenu(){
      if (ui.menu) { closeMenu(); return; }
      var l = levels(); if (l.length < 2) return;
      var cur = curLevel();
      ui.menu = mk('div', 'position:absolute;right:12px;bottom:56px;background:rgba(28,28,30,.96);border:1px solid #48484A;border-radius:8px;overflow:hidden;pointer-events:auto;');
      l.forEach(function(lv, i){
        var row = mk('div', 'padding:10px 18px;font-size:13px;color:' + (i === cur ? P : '#F2F2F7') + ';');
        row.textContent = lv.label || ('Q' + i);
        row.addEventListener('click', function(e){ e.stopPropagation(); try { jw().setCurrentQuality(i); } catch (x) {} closeMenu(); bump(); });
        ui.menu.appendChild(row);
      });
      ui.box.appendChild(ui.menu);
    }
    function video(){ try { return frame && frame.contentDocument.querySelector('video'); } catch (e) { return null; } }
    function fmt(t){ if (!isFinite(t)) t = 0; t = Math.floor(t); var m = Math.floor(t / 60), s = t % 60; return (m < 10 ? '0' : '') + m + ':' + (s < 10 ? '0' : '') + s; }
    function mk(tag, css, html){ var e = document.createElement(tag); e.style.cssText = css; if (html) e.innerHTML = html; return e; }
    function icon(kind){
      if (kind === 'play') return '<svg width="30" height="30" viewBox="0 0 24 24"><path d="M8 5v14l11-7z" fill="' + D + '"/></svg>';
      if (kind === 'pause') return '<svg width="30" height="30" viewBox="0 0 24 24"><rect x="6" y="5" width="4" height="14" rx="1" fill="' + D + '"/><rect x="14" y="5" width="4" height="14" rx="1" fill="' + D + '"/></svg>';
      var back = kind === 'back';
      return '<svg width="44" height="44" viewBox="0 0 24 24" fill="none" stroke="#F2F2F7" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">' +
        (back ? '<path d="M4 12a8 8 0 1 0 2.4-5.7"/><path d="M4 4v4h4"/>' : '<path d="M20 12a8 8 0 1 1-2.4-5.7"/><path d="M20 4v4h-4"/>') +
        '<text x="12" y="15.5" text-anchor="middle" font-size="8" font-weight="700" fill="#F2F2F7" stroke="none" font-family="sans-serif">10</text></svg>';
    }
    function setShown(on){
      shown = on;
      ui.box.style.opacity = on ? '1' : '0';
      ui.box.style.visibility = on ? 'visible' : 'hidden';
      clearTimeout(hideTimer);
      if (!on) closeMenu();
      var vv = video(); if (on) hideTimer = setTimeout(function(){ if (!drag && !ui.menu) setShown(false); }, vv && !vv.paused ? 2000 : 3500);
    }
    function bump(){ if (shown) setShown(true); }
    function btn(html, css, fn){
      var b = mk('div', 'pointer-events:auto;display:flex;align-items:center;justify-content:center;' + css, html);
      b.addEventListener('click', function(e){ e.stopPropagation(); fn(); bump(); });
      return b;
    }
    function build(){
      var st = document.createElement('style');
      st.textContent = '@keyframes __pkspin{to{transform:rotate(360deg)}}';
      document.head.appendChild(st);
      ui.layer = mk('div', 'position:fixed;left:0;top:0;width:100vw;height:100vh;z-index:2147483647;pointer-events:auto;background:transparent;-webkit-tap-highlight-color:transparent;font-family:sans-serif;');
      ui.layer.className = '__pkbar';
      ui.layer.addEventListener('click', function(){ setShown(!shown); });
      ui.spin = mk('div', 'position:absolute;left:50%;top:50%;width:44px;height:44px;margin:-22px 0 0 -22px;border:4px solid rgba(255,255,255,.25);border-top-color:' + P + ';border-radius:50%;animation:__pkspin .9s linear infinite;pointer-events:none;display:none;');
      ui.layer.appendChild(ui.spin);
      ui.box = mk('div', 'position:absolute;left:0;top:0;right:0;bottom:0;opacity:0;visibility:hidden;transition:opacity .2s;background:transparent;');
      ui.box.className = '__pkbar';
      var mid = mk('div', 'position:absolute;left:0;right:0;top:50%;transform:translateY(-50%);display:flex;align-items:center;justify-content:center;gap:34px;');
      mid.appendChild(btn(icon('back'), 'width:56px;height:56px;', function(){ var v = video(); if (v) v.currentTime = Math.max(0, v.currentTime - 10); }));
      ui.play = btn(icon('pause'), 'width:52px;height:52px;border-radius:50%;background:' + P + ';opacity:.92;', function(){ var v = video(); if (v) { if (v.paused) window.__pkPlay(); else v.pause(); } });
      mid.appendChild(ui.play);
      mid.appendChild(btn(icon('fwd'), 'width:56px;height:56px;', function(){ var v = video(); if (v) v.currentTime = v.currentTime + 10; }));
      ui.box.appendChild(mid);
      var bot = mk('div', 'position:absolute;left:12px;right:12px;bottom:6px;display:flex;align-items:center;gap:10px;color:#F2F2F7;font-size:12px;');
      ui.cur = mk('span', 'min-width:38px;', '00:00');
      ui.bar = mk('div', 'flex:1;height:44px;display:flex;align-items:center;pointer-events:auto;touch-action:none;');
      var track = mk('div', 'flex:1;height:4px;background:#48484A;border-radius:2px;position:relative;');
      ui.fill = mk('div', 'height:4px;width:0;background:' + P + ';border-radius:2px;');
      ui.knob = mk('div', 'position:absolute;top:-5px;left:0;width:14px;height:14px;margin-left:-7px;border-radius:50%;background:' + P + ';');
      track.appendChild(ui.fill); track.appendChild(ui.knob); ui.bar.appendChild(track);
      function ratio(e){ var r = track.getBoundingClientRect(); var x = (e.touches && e.touches[0] ? e.touches[0].clientX : (e.changedTouches && e.changedTouches[0] ? e.changedTouches[0].clientX : e.clientX)); return Math.max(0, Math.min(1, (x - r.left) / r.width)); }
      var last = 0;
      function paint(q){ var v = video(); ui.fill.style.width = (q * 100) + '%'; ui.knob.style.left = (q * 100) + '%'; if (v && v.duration) ui.cur.textContent = fmt(q * v.duration); }
      ui.bar.addEventListener('touchstart', function(e){ e.stopPropagation(); drag = true; clearTimeout(hideTimer); last = ratio(e); paint(last); }, { passive: true });
      ui.bar.addEventListener('touchmove', function(e){ e.stopPropagation(); if (drag) { last = ratio(e); paint(last); } }, { passive: true });
      ui.bar.addEventListener('touchend', function(e){ e.stopPropagation(); if (!drag) return; drag = false; var v = video(); if (v && v.duration) v.currentTime = last * v.duration; setShown(true); }, { passive: true });
      ui.bar.addEventListener('click', function(e){ e.stopPropagation(); var v = video(); if (v && v.duration) v.currentTime = ratio(e) * v.duration; bump(); });
      ui.dur = mk('span', 'min-width:38px;text-align:right;', '00:00');
      bot.appendChild(ui.cur); bot.appendChild(ui.bar); bot.appendChild(ui.dur);
      ui.q = btn('HD', 'min-width:44px;height:44px;font-size:13px;display:none;', function(){ toggleMenu(); });
      bot.appendChild(ui.q);
      bot.appendChild(btn('<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#F2F2F7" stroke-width="2" stroke-linecap="round"><path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/></svg>', 'width:44px;height:44px;', function(){ window.__pkCmd = 'fs'; }));
      ui.box.appendChild(bot);
      ui.layer.appendChild(ui.box);
      document.body.appendChild(ui.layer);
      setShown(true);
      setInterval(tick, 400);
    }
    function tick(){
      try {
        var fd = frame.contentDocument;
        if (fd && fd.head && !fd.getElementById('__pkcss')) {
          var cs = fd.createElement('style'); cs.id = '__pkcss';
          cs.textContent = '.jw-controls,.jw-controlbar,.jw-display,.jw-display-container,.jw-controls-backdrop,.jw-title,.jw-nextup-container,.jw-settings-menu,.jw-logo,.jw-rightclick,.jw-preview,.jw-spinner,.jw-error{display:none!important}';
          fd.head.appendChild(cs);
        }
      } catch (e) {}
      var lv = levels();
      if (ui.q) {
        ui.q.style.display = lv.length > 1 ? 'flex' : 'none';
        var c0 = lv[curLevel()];
        if (lv.length > 1 && c0 && c0.label) ui.q.textContent = c0.label;
      }
      var v = video();
      var ready = !!v && v.readyState >= 3;
      ui.spin.style.display = ready || !v ? (v ? 'none' : 'block') : 'block';
      if (v) {
        if (!drag) {
          ui.cur.textContent = fmt(v.currentTime);
          var q = v.duration ? Math.min(1, v.currentTime / v.duration) : 0;
          ui.fill.style.width = (q * 100) + '%'; ui.knob.style.left = (q * 100) + '%';
        }
        ui.dur.textContent = fmt(v.duration);
        ui.play.innerHTML = icon(v.paused ? 'play' : 'pause');
      }
      window.__pkState = { ql: lv.length, ex: v ? 1 : 0, ui: shown, src: v ? (v.currentSrc || v.src || '') : '', rs: v ? v.readyState : -1, ns: v ? v.networkState : -1, err: v && v.error ? v.error.code : 0, paused: v ? v.paused : true, t: v ? v.currentTime : 0 };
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
        'iframe.__pkf{position:fixed!important;left:0!important;top:0!important;width:100vw!important;height:100vh!important;border:0!important;z-index:2147483646!important;visibility:visible!important;display:block!important;background:#000!important;pointer-events:none!important}';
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
    key: 'anifume', name: 'Anifume', version: '0.0.12', minAppVersion: '0.13.6',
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
