/* Go-Manga (go-mangax.com) — Thai manga/manhwa, WordPress "MangaReader" theme.
 * Confirmed on the live site 2026-12-12: list cards (.bsx), /manga/?order=update|popular&page=N,
 * search via /manga/?title=kw&page=N (the normal ?s= search is behind a Cloudflare challenge),
 * series page (h1.entry-title, #chapterlist li a), chapter images in ts_reader.run({...sources[0].images}).
 * NOT run inside the app yet. */
(function () {
  const ORIGIN = 'https://www.go-mangax.com';
  const HOST = 'go-mangax.com';
  const SEG = /^[^/?#\s]{1,400}$/;
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');
  const idOf = (v) => { const s = String(v ?? ''); if (!SEG.test(s)) throw missing(); return s; };
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); if (!/^https?:$/.test(u.protocol)) return ''; u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const segs = (href) => {
    try { const u = new URL(href, ORIGIN); return u.hostname.replace(/^www\./, '') === HOST ? u.pathname.split('/').filter(Boolean) : []; } catch (_) { return []; }
  };
  const RESERVED = new Set(['manga', 'genres', 'genre', 'page', 'bookmark', 'wp-content', 'wp-json', 'tag', 'author', 'category', 'type']);
  const ORDERS = { latest: 'update', popular: 'popular', newest: 'latest' };

  Park.register({
    key: 'gomangax', name: 'Go-Manga', version: '0.0.1', minAppVersion: '0.9.2',
    type: 'comic', category: 'other', color: '#F97316',
    description: 'มังงะ/มันฮวาแปลไทย (go-mangax.com)',
    homepage: ORIGIN, language: 'th',
    domains: ['go-mangax.com', 'www.go-mangax.com'],
    linkPatterns: ['https?://(?:www\\.)?go-mangax\\.com/([^/?#]+)/?$'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'browser', origin: ORIGIN, vpnHint: true },
    imageNetwork: { mode: 'browser', origin: ORIGIN, domains: ['go-mangax.com', 'www.go-mangax.com'] },
    defaultFeed: 'latest',
    feeds: [
      { key: 'latest', label: 'อัปเดตล่าสุด' },
      { key: 'popular', label: 'ยอดนิยม' },
      { key: 'newest', label: 'เรื่องใหม่' },
    ],
    searchHint: 'ค้นหาจากชื่อเรื่อง',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      for (const card of doc.querySelectorAll('.bsx')) {
        const a = card.querySelector('a[href]');
        const s = segs(a?.getAttribute('href') || '');
        if (s.length !== 1 || RESERVED.has(s[0]) || seen.has(s[0])) continue;
        seen.add(s[0]);
        const img = card.querySelector('img');
        items.push({
          id: s[0],
          title: (a.getAttribute('title') || text(card.querySelector('.tt')) || img?.getAttribute('alt') || '').trim(),
          cover: absolute(img?.getAttribute('data-src') || img?.getAttribute('data-lazy-src') || img?.getAttribute('src')),
          mediaKind: 'comic', language: 'thai',
        });
      }
      const hasNext = doc.querySelector('a.next, .hpage a.r, .pagination a.next') != null || (!doc.querySelector('.pagination') && items.length >= 18);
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
      const order = ORDERS[key] || 'update';
      return this.parseList(await this.page(`/manga/?order=${order}&page=${n}`), n);
    },

    async search({ keyword = '', page = 1 } = {}) {
      const q = String(keyword).trim();
      const n = Math.max(1, Math.floor(Number(page) || 1));
      if (!q) return this.feed('latest', { page: n });
      return this.parseList(await this.page(`/manga/?title=${encodeURIComponent(q)}&page=${n}`), n);
    },

    async detail(value) {
      const id = idOf(value);
      const doc = await this.page(`/${id}/`);
      const title = text(doc.querySelector('h1.entry-title')) || text(doc.querySelector('h1'));
      if (!title) throw missing();
      const coverEl = doc.querySelector('.thumb img');
      const cover = coverEl?.getAttribute('data-src') || coverEl?.getAttribute('src') || doc.querySelector('meta[property="og:image"]')?.getAttribute('content') || '';
      const description = text(doc.querySelector('.entry-content[itemprop="description"], .entry-content-single'));
      const genres = [];
      for (const a of doc.querySelectorAll('.mgen a, .seriestugenre a')) {
        const name = text(a);
        if (name && !genres.some((t) => t.name === name)) genres.push({ name });
      }
      const chapters = [];
      const seen = new Set();
      for (const a of doc.querySelectorAll('#chapterlist li a')) {
        const s = segs(a.getAttribute('href') || '');
        if (s.length !== 1 || seen.has(s[0])) continue;
        seen.add(s[0]);
        chapters.push({ id: s[0], title: text(a.querySelector('.chapternum')) || text(a) || s[0] });
      }
      chapters.reverse();
      return {
        id, title, url: `${ORIGIN}/${id}/`, cover: absolute(cover),
        mediaKind: 'comic', language: 'thai', description,
        tags: genres.length ? [{ namespace: 'genre', label: 'ประเภท', tags: genres }] : [],
        chapters: chapters.length ? chapters : null,
      };
    },

    async chapter(workId, chapterId) {
      const ch = idOf(chapterId);
      const html = await this.http.text(`${ORIGIN}/${ch}/`, { timeout: 20000, headers: { Referer: ORIGIN + '/' } });
      let urls = [];
      const m = /ts_reader\.run\((\{[^]*?\})\);/.exec(html);
      if (m) {
        try {
          const sources = JSON.parse(m[1]).sources || [];
          urls = (sources[0]?.images || []).map(absolute).filter(Boolean);
        } catch (_) { urls = []; }
      }
      if (!urls.length) {
        const doc = Park.html.parse(html);
        for (const img of doc.querySelectorAll('#readerarea img')) {
          const u = absolute(img.getAttribute('data-src') || img.getAttribute('src'));
          if (u && !urls.includes(u)) urls.push(u);
        }
      }
      if (!urls.length) throw bad();
      return { pages: urls.map((url) => ({ url, headers: { Referer: ORIGIN + '/' } })) };
    },
  });
})();
