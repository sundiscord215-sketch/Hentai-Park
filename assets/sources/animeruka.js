/* AnimeRuka (animeruka.com) — Thai-subbed / dubbed anime, WordPress "DooPlay" theme.
 * Confirmed on the live site 2026-12-12: list (/anime/, /anime/page/N/, article.item), search (/?s=kw,
 * .result-item), series page (/anime/<slug>/, .se-c .episodios li a -> /ep/<slug>/), players are iframes
 * on other hosts (animemami.xyz, abyssplayer.com, ok.ru) chosen on the episode page.
 * Playback therefore opens the episode page in the app's web player (webVideo). Not run in the app yet;
 * the frame host list may need extending if a player stays blank. */
(function () {
  const ORIGIN = 'https://animeruka.com';

  // Injected into the real episode page: pick the server, then hide everything except the player and
  // stretch it to the whole screen (no banners, menus or scrolling).
  function playerScript(n) {
    return `(function () {
  var N = ${n}, tries = 0, picked = false, firstSrc = null;
  var css = document.createElement('style');
  css.textContent = 'body>*:not(.__pv_keep){display:none!important}.__pv_hide{display:none!important}' +
    '.__pv_anc{position:static!important;transform:none!important;margin:0!important;padding:0!important;' +
    'width:100%!important;height:100%!important;max-width:none!important;overflow:visible!important;float:none!important;filter:none!important}' +
    '.__pv_if{position:fixed!important;top:0!important;left:0!important;width:100vw!important;height:100vh!important;' +
    'border:0!important;z-index:2147483647!important;background:#000!important}' +
    'html,body{background:#000!important;margin:0!important;padding:0!important;overflow:hidden!important}';
  function frame() {
    var list = document.querySelectorAll('#dooplay_player_content iframe, .source-box iframe, #playcontainer iframe, iframe');
    for (var i = 0; i < list.length; i++) { if (list[i].src && /^https:/.test(list[i].src)) return list[i]; }
    return null;
  }
  function layout(f) {
    f.setAttribute('allowfullscreen', '');
    f.setAttribute('allow', 'autoplay; fullscreen; encrypted-media');
    f.classList.add('__pv_if');
    var a = f.parentElement;
    while (a && a !== document.body) {
      var sib = a.parentElement ? a.parentElement.children : [];
      for (var k = 0; k < sib.length; k++) { if (sib[k] !== a && sib[k] !== css) sib[k].classList.add('__pv_hide'); }
      a.classList.add('__pv_anc');
      if (a.parentElement === document.body) a.classList.add('__pv_keep');
      a = a.parentElement;
    }
  }
  var timer = setInterval(function () {
    tries++;
    if (tries > 100) { console.log('__pv:missing'); clearInterval(timer); return; }
    if (!document.querySelector('#playeroptionsul') && !frame()) return;
    if (!css.parentNode) document.documentElement.appendChild(css);
    var f = frame();
    if (N > 1 && !picked) {
      var opts = document.querySelectorAll('#playeroptionsul li[data-nume]');
      if (opts.length >= N && f) { firstSrc = f.src; opts[N - 1].click(); picked = true; console.log('__pv:picked'); }
      return;
    }
    if (f && (!picked || f.src !== firstSrc)) { layout(f); console.log('__pv:found'); clearInterval(timer); }
  }, 300);
})();`;
  }

  const SERVERS = ['หลัก', 'สำรอง 1', 'สำรอง 2', 'เต็มหน้า'];
  const SLUG = /^[^/?#\s]{1,300}$/;
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const slugOf = (value) => { const s = String(value ?? ''); if (!SLUG.test(s)) throw missing(); return s; };
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const segs = (href) => {
    try { const u = new URL(href, ORIGIN); return u.hostname.replace(/^www\./, '') === 'animeruka.com' ? u.pathname.split('/').filter(Boolean) : []; } catch (_) { return []; }
  };
  const FEEDS = { latest: '', movies: 'movies', anime: 'anime' };

  Park.register({
    key: 'animeruka', name: 'AnimeRuka', version: '0.0.12', minAppVersion: '0.13.6',
    type: 'video', category: 'anime', color: '#EF4444', language: 'th',
    description: 'อนิเมะซับไทย/พากย์ไทย (animeruka.com)',
    homepage: ORIGIN,
    domains: ['animeruka.com', 'www.animeruka.com'],
    linkPatterns: ['https?://(?:www\\.)?animeruka\\.com/anime/([^/?#]+)/?$'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'auto' },
    media: { mode: 'native', scope: 'session', origin: ORIGIN },
    defaultFeed: 'latest',
    feeds: [
      { key: 'latest', label: 'ทั้งหมด' },
      { key: 'anime', label: 'อนิเมะ' },
      { key: 'movies', label: 'เดอะมูฟวี่' },
    ],
    searchHint: 'พิมพ์ชื่อเรื่อง',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      const add = (a, img, title) => {
        const s = segs(a?.getAttribute('href') || '');
        if (s.length !== 2 || s[0] !== 'anime' || seen.has(s[1])) return;
        seen.add(s[1]);
        items.push({
          id: s[1], mediaKind: 'video', coverAspect: 2 / 3,
          title: title || img?.getAttribute('alt') || s[1],
          cover: absolute((img?.getAttribute('data-src') || img?.getAttribute('src') || '').replace(/-\d+x\d+(\.\w+)$/, '$1')),
        });
      };
      for (const card of doc.querySelectorAll('article.item')) {
        add(card.querySelector('a[href]'), card.querySelector('img'), text(card.querySelector('.movie-title')));
      }
      for (const card of doc.querySelectorAll('.result-item')) {
        add(card.querySelector('.title a, a[href]'), card.querySelector('img'), text(card.querySelector('.title a')));
      }
      const hasNext = doc.querySelector('.pagination a.arrow_pag, .pagination a.next, a.next') != null
        || [...doc.querySelectorAll('.pagination a, .resppages a')].some((a) => /\/page\/(\d+)/.test(a.getAttribute('href') || '') && Number(/\/page\/(\d+)/.exec(a.getAttribute('href'))[1]) > page);
      return { items, page, hasNext };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 20000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return doc;
    },

    // Temporary diagnostics: show what the app actually received when no works could be read.
    emptyError(doc) {
      const body = text(doc.querySelector('body')).slice(0, 160);
      return Park.error('PARSE', `อ่านรายการไม่ได้ · หน้า: ${text(doc.querySelector('title')) || '(ไม่มีชื่อ)'} · ${body || '(ว่าง)'}`);
    },

    async feed(key, { page = 1 } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      const get = FEEDS[key] ?? '';
      const path = (n > 1 ? `/anime/page/${n}/` : '/anime/') + (get ? `?get=${get}` : '');
      const doc = await this.page(path);
      const r = this.parseList(doc, n);
      if (!r.items.length && n === 1) throw this.emptyError(doc);
      return r;
    },

    async search({ keyword = '', page = 1 } = {}) {
      const q = String(keyword).trim();
      const n = Math.max(1, Math.floor(Number(page) || 1));
      if (!q) return this.feed('latest', { page: n });
      const path = (n > 1 ? `/page/${n}/` : '/') + `?s=${encodeURIComponent(q)}`;
      return this.parseList(await this.page(path), n);
    },

    async detail(value) {
      const id = slugOf(value);
      const doc = await this.page(`/anime/${id}/`);
      const title = text(doc.querySelector('.sheader .data h1, h1')) || text(doc.querySelector('title'));
      if (!title) throw missing();
      const cover = doc.querySelector('.poster img')?.getAttribute('src') || doc.querySelector('meta[property="og:image"]')?.getAttribute('content') || '';
      const description = text(doc.querySelector('#info .wp-content, .wp-content'));
      const seasons = [...doc.querySelectorAll('.se-c')];
      const chapters = [];
      const seen = new Set();
      seasons.forEach((season, i) => {
        const label = text(season.querySelector('.se-t')) || (seasons.length > 1 ? `S${i + 1}` : '');
        for (const a of season.querySelectorAll('.episodios li a, ul li a[href*="/ep/"]')) {
          const s = segs(a.getAttribute('href') || '');
          if (s.length !== 2 || s[0] !== 'ep' || seen.has(s[1])) continue;
          seen.add(s[1]);
          const name = text(a.closest('li')?.querySelector('.episodiotitle a')) || text(a);
          const short = /ตอนที่\s*[\d.]+/.exec(name || '')?.[0] || name || s[1];
          chapters.push({ id: s[1], title: (seasons.length > 1 && label ? label + ' · ' : '') + short });
        }
      });
      const tags = [];
      for (const a of doc.querySelectorAll('.sgeneros a')) {
        const name = text(a);
        if (name && !tags.some((t) => t.name === name)) tags.push({ name });
      }
      return {
        id, title, cover: absolute(cover), description, url: `${ORIGIN}/anime/${id}/`,
        chapters: chapters.length ? chapters : null, episodeServers: SERVERS, tags, mediaKind: 'video',
      };
    },

    // No direct media is resolved: the players are embedded from other hosts that refuse to open outside
    // the site. Declaring `videos` (always UNSUPPORTED) keeps the native episode list and makes the app fall
    // back to webVideo for playback.
    async videos() {
      throw Park.error('UNSUPPORTED', 'เล่นผ่านหน้าเว็บในแอป');
    },

    async webVideo(value, episodeId) {
      let ep = episodeId && episodeId !== '_' ? String(episodeId) : '';
      let only = 0;
      const m = /^(.+)~([1-4])$/.exec(ep);
      if (m) { ep = m[1]; only = Number(m[2]); }
      if (!ep) {
        const d = await this.detail(value);
        ep = d.chapters?.[0]?.id || '';
      }
      if (!ep || !SLUG.test(ep)) throw missing();
      const page = `${ORIGIN}/ep/${ep}/`;
      return {
        url: page,
        navigationDomains: ['animeruka.com'],
        frameDomains: ['animemami.xyz', 'abyssplayer.com', 'abyss.to', 'ok.ru', 'player24k.com'],
        thirdPartyCookies: true,
    openFrames: true,
        script: only === 4 ? undefined : playerScript(only || 1),
      };
    },
  });
})();
