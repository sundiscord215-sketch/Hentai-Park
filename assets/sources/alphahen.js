/* Alpha-Hen (alpha-hen.com) — Thai-subbed hentai anime, WordPress "ezme" theme.
 * Selectors confirmed on the live site 2026-12-09 (home, /lang/subthai/, pagination, series page, watch page).
 * Playback: the watch page embeds /watch_video/<token>/ which redirects to a stream host, so the app opens
 * the watch page in its web player (webVideo). Not yet run inside the app. */
(function () {
  const ORIGIN = 'https://www.alpha-hen.com';
  const SLUG = /^[^/?#\s]{1,300}$/;
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const decode = (s) => { try { return decodeURIComponent(s); } catch (_) { return s; } };
  const slugOf = (value) => {
    const s = String(value ?? '');
    if (!SLUG.test(s)) throw missing();
    return s;
  };
  const seg = (href) => {
    try {
      const u = new URL(href, ORIGIN);
      if (u.hostname.replace(/^www\./, '') !== 'alpha-hen.com') return [];
      return u.pathname.split('/').filter(Boolean);
    } catch (_) { return []; }
  };
  const FEEDS = {
    latest: '', subthai: '/lang/subthai', raw: '/lang/raw',
  };

  Park.register({
    key: 'alphahen', name: 'Alpha-Hen', version: '0.0.1', minAppVersion: '0.13.6',
    type: 'video', category: 'anime', color: '#F59E0B', language: 'th',
    description: 'อนิเมะ H ซับไทย (alpha-hen.com)',
    homepage: ORIGIN,
    domains: ['alpha-hen.com', 'www.alpha-hen.com'],
    linkPatterns: ['https?://(?:www\\.)?alpha-hen\\.com/([^/?#]+)/?$'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'auto' },
    defaultFeed: 'latest',
    feeds: [
      { key: 'latest', label: 'ล่าสุด' },
      { key: 'subthai', label: 'ซับไทย' },
      { key: 'raw', label: 'ไม่มีซับ' },
    ],
    searchHint: 'พิมพ์ชื่อเรื่อง (อย่างน้อย 3 ตัวอักษร)',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      for (const card of doc.querySelectorAll('.ez-card')) {
        const a = card.querySelector('a.ez-card-link, a[href]');
        const s = seg(a?.getAttribute('href') || '');
        if (s.length !== 1) continue;
        const id = s[0];
        if (seen.has(id)) continue;
        seen.add(id);
        const img = card.querySelector('img');
        items.push({
          id, mediaKind: 'video',
          title: text(card.querySelector('.ez-card-title')) || img?.getAttribute('alt') || decode(id),
          cover: absolute(img?.getAttribute('data-src') || img?.getAttribute('src')),
          coverAspect: 5 / 7,
        });
      }
      let total = 0;
      for (const a of doc.querySelectorAll('.pagination a.page-link')) {
        const m = /\/page\/(\d+)/.exec(a.getAttribute('href') || '');
        if (m) total = Math.max(total, Number(m[1]));
      }
      const hasNext = doc.querySelector('.pagination a.next') != null || (total > 0 && page < total);
      return { items, page, hasNext, totalPages: total || undefined };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 20000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return doc;
    },

    async feed(key, { page = 1 } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      const base = FEEDS[key] ?? '';
      const path = (n > 1 ? `${base}/page/${n}/` : (base ? `${base}/` : '/'));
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
      const doc = await this.page(`/${id}/`);
      const title = text(doc.querySelector('h1')) || text(doc.querySelector('title'));
      if (!title) throw missing();
      const cover = doc.querySelector('meta[property="og:image"]')?.getAttribute('content') || '';
      const description = doc.querySelector('meta[property="og:description"]')?.getAttribute('content') || '';
      const chapters = [];
      const seen = new Set();
      for (const a of doc.querySelectorAll('a[href*="/watch/"]')) {
        const s = seg(a.getAttribute('href'));
        if (s.length !== 2 || s[0] !== 'watch' || seen.has(s[1])) continue;
        seen.add(s[1]);
        const label = /ตอนที่[-\s]*(\d+)/.exec(decode(s[1]));
        chapters.push({ id: s[1], title: (/-th-/.test(s[1]) ? 'ซับไทย ' : '') + (label ? 'ตอนที่ ' + label[1] : decode(s[1])) });
      }
      chapters.reverse();
      const tags = [];
      for (const a of doc.querySelectorAll('a[href*="/category/"]')) {
        const name = text(a);
        if (name && !tags.some((t) => t.name === name)) tags.push({ name });
      }
      return {
        id, title, cover: absolute(cover), description, url: ORIGIN + '/' + id + '/',
        chapters: chapters.length ? chapters : null, tags, mediaKind: 'video',
      };
    },

    async webVideo(value, episodeId) {
      let ep = episodeId && episodeId !== '_' ? String(episodeId) : '';
      if (!ep) {
        const d = await this.detail(value);
        ep = d.chapters?.[0]?.id || '';
      }
      if (!ep || !SLUG.test(ep)) throw missing();
      const watch = `${ORIGIN}/watch/${ep}/`;
      let url = watch;
      try {
        const html = await this.http.text(watch, { timeout: 20000, headers: { Referer: ORIGIN + '/' } });
        const m = html.match(/<iframe[^>]+src=["']([^"']*\/watch_video\/[^"']+)["']/i);
        if (m) url = absolute(m[1]) || watch;
      } catch (_) {}
      return {
        url,
        navigationDomains: ['alpha-hen.com', 'stream-aph.xyz'],
        frameDomains: ['stream-aph.xyz'],
      };
    },
  });
})();
