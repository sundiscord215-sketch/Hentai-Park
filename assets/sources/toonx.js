/* Toonx (toonx.to) — adult comics in English, sister site of Toonz. Checked on the live site 2026-12-13:
 * list pages /adult/browse?sort=<popular|latest|newest>&page=N and /genre/<slug>?page=N (24 cards, <a href="/comic/<slug>">),
 * search = /adult/browse?search=kw&page=N, series page /comic/<slug> (data-comic-id, /genre/ and /author/ links, og:image),
 * GET /api/comics/<comicId>/chapters, page images /uploads/chapters/<comicId>/<chapterId>/001.jpg (extension differs per title).
 * NOT run inside the app yet. */
(function () {
  const ORIGIN = 'https://toonx.to';
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const page = (v) => Math.max(1, Math.floor(Number(v) || 1));
  const SORTS = [{ value: 'popular', label: 'ยอดนิยม' }, { value: 'latest', label: 'อัปเดตล่าสุด' }, { value: 'newest', label: 'เรื่องใหม่' }];
  const GENRES = ['big-penis', 'blowjob', 'group', 'anal', 'dark-skin', 'big-ass', '3d', 'cartoon', 'milf', 'nakadashi', 'incest',
    'cheating', 'interracial', 'anime', 'ahegao', 'glasses', 'hairy', 'ffm-threesome', 'yuri', 'muscle', 'furry', 'mother', 'femdom',
    'futanari', 'stockings', 'defloration', 'double-penetration', 'bondage', 'impregnation', 'vanilla', 'bikini', 'dilf', 'monster',
    'cunnilingus', 'condom', 'paizuri', 'netorare', 'shemale', 'gangbang', 'huge-breasts', 'elf'];
  const label = (slug) => slug.split('-').map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join(' ');
  const FILTERS = [
    { key: 'sort', label: 'เรียงตาม', type: 'select', default: 'popular', values: SORTS },
    { key: 'genre', label: 'แท็ก / หมวดหมู่', type: 'select', default: '',
      values: [{ value: '', label: 'ทั้งหมด' }, ...GENRES.map((g) => ({ value: g, label: label(g) }))] },
  ];
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const slugOf = (value) => {
    const m = /^([a-z0-9][a-z0-9-]{0,200})$/.exec(String(value ?? ''));
    if (!m) throw missing();
    return m[1];
  };

  Park.register({
    key: 'toonx', name: 'Toonx', version: '0.0.1', minAppVersion: '0.9.2',
    type: 'comic', category: 'doujin', color: '#EF4444',
    description: 'คอมมิคผู้ใหญ่ภาษาอังกฤษ (toonx.to)',
    homepage: ORIGIN, language: 'en',
    domains: ['toonx.to'],
    linkPatterns: ['https?://(?:www\\.)?toonx\\.to/comic/([a-z0-9-]+)'],
    imageHeaders: { Referer: ORIGIN + '/' },
    defaultFeed: 'browse',
    feeds: [{ key: 'browse', label: 'เรียกดู', options: FILTERS }],
    searchFilters: FILTERS,
    searchHint: 'ค้นหาจากชื่อเรื่อง',

    async getHtml(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 25000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return { html, doc };
    },

    cards(doc) {
      const byId = new Map();
      for (const a of doc.querySelectorAll('a[href^="/comic/"]')) {
        const m = /^\/comic\/([a-z0-9-]+)\/?$/.exec(a.getAttribute('href') || '');
        if (!m) continue;
        const entry = byId.get(m[1]) || { id: m[1], title: '', cover: '', mediaKind: 'comic', language: 'en' };
        const img = a.querySelector('img');
        if (img && !entry.cover) entry.cover = absolute(img.getAttribute('src') || img.getAttribute('data-src'));
        const t = text(a);
        if (t && !entry.title) entry.title = t;
        byId.set(m[1], entry);
      }
      return [...byId.values()].filter((x) => x.title);
    },

    async list(path, n) {
      let doc;
      try {
        doc = (await this.getHtml(path)).doc;
      } catch (e) {
        if (n > 1 && e && e.code === 'NOT_FOUND') return { items: [], page: n, hasNext: false };
        throw e;
      }
      const items = this.cards(doc);
      return { items, page: n, hasNext: items.length >= 20 };
    },

    async feed(key, { page: p = 1, options } = {}) { return this.search({ keyword: '', page: p, filters: options }); },

    async search({ keyword = '', page: p = 1, filters } = {}) {
      const n = page(p);
      const f = filters || {};
      const sort = SORTS.some((x) => x.value === f.sort) ? f.sort : 'popular';
      const genre = GENRES.includes(f.genre) ? f.genre : '';
      const q = String(keyword).trim();
      if (q) return this.list(`/adult/browse?search=${encodeURIComponent(q)}&sort=${sort}&page=${n}`, n);
      if (genre) return this.list(`/genre/${genre}?page=${n}`, n);
      return this.list(`/adult/browse?sort=${sort}&page=${n}`, n);
    },

    async detail(value) {
      const slug = slugOf(value);
      const { html, doc } = await this.getHtml(`/comic/${slug}`);
      const title = text(doc.querySelector('h1'));
      const comic = /data-comic-id="(\d+)"/.exec(html);
      if (!title || !comic) throw missing();
      const comicId = comic[1];
      const meta = doc.querySelector('meta[name="description"]');
      const og = doc.querySelector('meta[property="og:image"]');
      const genres = [];
      for (const a of doc.querySelectorAll('a[href^="/genre/"]')) {
        const name = text(a);
        if (name && !genres.some((t) => t.name === name)) genres.push({ name });
      }
      const authors = [];
      for (const a of doc.querySelectorAll('a[href^="/author/"]')) {
        const name = text(a);
        if (name && !authors.some((t) => t.name === name)) authors.push({ name, keyword: name });
      }
      const data = await this.http.json(`${ORIGIN}/api/comics/${comicId}/chapters`, { timeout: 25000, headers: { Referer: ORIGIN + '/' } });
      const rows = Array.isArray(data.chapters) ? data.chapters : [];
      const chapters = rows
        .filter((c) => c && c.id && Number(c.pageCount) > 0)
        .map((c) => ({
          id: `${comicId}.${c.id}.${Number(c.pageCount)}`,
          title: `ตอนที่ ${c.chapterNumber}${c.title ? ' ' + c.title : ''}`,
        }))
        .reverse();
      return {
        id: slug, title, url: `${ORIGIN}/comic/${slug}`,
        cover: absolute(og ? og.getAttribute('content') : `/uploads/covers/${slug}.webp`),
        mediaKind: 'comic', language: 'en',
        description: String(meta ? meta.getAttribute('content') || '' : '').trim(),
        tags: [
          ...(authors.length ? [{ namespace: 'author', label: 'ผู้แต่ง', tags: authors }] : []),
          ...(genres.length ? [{ namespace: 'genre', label: 'หมวด', tags: genres }] : []),
        ],
        chapters: chapters.length ? chapters : null,
      };
    },

    async exists(url) {
      try {
        const res = await this.http.request({ url, method: 'HEAD', timeout: 15000, headers: { Referer: ORIGIN + '/' } });
        return res.status === 200;
      } catch (_) { return false; }
    },

    /** The page count in the chapter list is often wrong, so find the last real page file. */
    async chapter(workId, chapterId) {
      const m = /^(\d{1,10})\.(\d{1,12})\.(\d{1,4})$/.exec(String(chapterId ?? ''));
      if (!m) throw missing();
      const dir = `${ORIGIN}/uploads/chapters/${m[1]}/${m[2]}/`;
      const name = (i, ext) => String(i).padStart(3, '0') + '.' + ext;
      let ext = '';
      for (const e of ['jpg', 'webp', 'png']) {
        if (await this.exists(dir + name(1, e))) { ext = e; break; }
      }
      if (!ext) throw missing();
      const hint = Math.max(1, Number(m[3]));
      let last;
      if (await this.exists(dir + name(hint, ext)) && !(await this.exists(dir + name(hint + 1, ext)))) {
        last = hint;
      } else {
        let lo = 1, hi = 2;
        while (hi < 2000 && await this.exists(dir + name(hi, ext))) { lo = hi; hi *= 2; }
        while (lo < hi - 1) {
          const mid = (lo + hi) >> 1;
          if (await this.exists(dir + name(mid, ext))) lo = mid; else hi = mid;
        }
        last = lo;
      }
      const pages = [];
      for (let i = 1; i <= last; i++) pages.push({ url: dir + name(i, ext), headers: { Referer: ORIGIN + '/' } });
      if (!pages.length) throw bad();
      return { pages };
    },
  });
})();
