/* AnimeRuka (animeruka.com) — Thai-subbed / dubbed anime, WordPress "DooPlay" theme.
 * Confirmed on the live site 2026-12-12: list (/anime/, /anime/page/N/, article.item), search (/?s=kw,
 * .result-item), series page (/anime/<slug>/, .se-c .episodios li a -> /ep/<slug>/), players are iframes
 * on other hosts (animemami.xyz, abyssplayer.com, ok.ru) chosen on the episode page.
 * Playback therefore opens the episode page in the app's web player (webVideo). Not run in the app yet;
 * the frame host list may need extending if a player stays blank. */
(function () {
  const ORIGIN = 'https://animeruka.com';
  const SERVERS = ['หลัก', 'สำรอง 1', 'สำรอง 2'];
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
    key: 'animeruka', name: 'AnimeRuka', version: '0.0.6', minAppVersion: '0.13.6',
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

    async feed(key, { page = 1 } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      const get = FEEDS[key] ?? '';
      const path = (n > 1 ? `/anime/page/${n}/` : '/anime/') + (get ? `?get=${get}` : '');
      return this.parseList(await this.page(path), n);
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
          const base = (seasons.length > 1 && label ? label + ' · ' : '') + (name || s[1]);
          // One row per server (the main one often stalls on a bot check, so the others are offered too).
          SERVERS.forEach((sv, i) => chapters.push({ id: i === 0 ? s[1] : `${s[1]}~${i + 1}`, title: `${base} · ${sv}` }));
        }
      });
      const tags = [];
      for (const a of doc.querySelectorAll('.sgeneros a')) {
        const name = text(a);
        if (name && !tags.some((t) => t.name === name)) tags.push({ name });
      }
      return {
        id, title, cover: absolute(cover), description, url: `${ORIGIN}/anime/${id}/`,
        chapters: chapters.length ? chapters : null, tags, mediaKind: 'video',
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
      const m = /^(.+)~([1-3])$/.exec(ep);
      if (m) { ep = m[1]; only = Number(m[2]); }
      if (!ep) {
        const d = await this.detail(value);
        ep = d.chapters?.[0]?.id || '';
      }
      if (!ep || !SLUG.test(ep)) throw missing();
      // Open only the player embed (no site banners/menus). Falls back to the episode page if it can't be resolved.
      const page = `${ORIGIN}/ep/${ep}/`;
      const fallback = {
        url: page,
        navigationDomains: ['animeruka.com'],
        frameDomains: ['animemami.xyz', 'abyssplayer.com', 'player.abyssplayer.com', 'ok.ru'],
      };
      try {
        const html = await this.http.text(page, { timeout: 20000, headers: { Referer: ORIGIN + '/' } });
        const post = /data-post=['"](\d+)['"]/.exec(html)?.[1];
        if (!post) return fallback;
        for (const nume of only ? [only] : [1, 2, 3]) {
          try {
            const r = await this.http.json(`${ORIGIN}/wp-json/dooplayer/v2/${post}/tv/${nume}`, { timeout: 15000, headers: { Referer: page } });
            const u = new URL(String(r?.embed_url || ''));
            if (u.protocol !== 'https:' || u.port) continue;
            const host = u.hostname.split('.').slice(-2).join('.');
            return { url: u.href, referer: ORIGIN + '/', embedFrame: true, navigationDomains: [host, 'animeruka.com'], frameDomains: [host, 'animemami.xyz', 'abyssplayer.com', 'ok.ru'] };
          } catch (e) { /* try next player */ }
        }
      } catch (e) { /* fall through */ }
      return fallback;
    },
  });
})();
