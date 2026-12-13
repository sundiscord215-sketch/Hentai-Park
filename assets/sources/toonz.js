/* Toonz (toonz.to) — manga / manhwa in English. Checked on the live site 2026-12-13 (Next.js app, behind a Cloudflare check):
 * list pages /<type>/<most-popular|trending|top-rated|most-favorited>?page=N (HTML cards, 50 per page),
 * GET /api/search?q=kw (no paging), series page /<type>/<slug> (has data-comic-id),
 * GET /api/comics/<comicId>/chapters (all chapters), page images /uploads/chapters/<comicId>/<chapterId>/001.webp ...
 * NOT run inside the app yet. */
(function () {
  const ORIGIN = 'https://toonz.to';
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const page = (v) => Math.max(1, Math.floor(Number(v) || 1));
  const TYPES = [{ value: 'manhwa', label: 'Manhwa (เกาหลี)' }, { value: 'manga', label: 'Manga (ญี่ปุ่น)' }];
  const GENRES = ['action', 'adventure', 'comedy', 'drama', 'fantasy', 'harem', 'horror', 'isekai', 'mystery', 'romance', 'sci-fi',
    'school-life', 'seinen', 'shoujo', 'shounen', 'slice-of-life', 'supernatural', 'martial-arts', 'regression', 'system', 'hunters',
    'cultivation', 'dungeons', 'historical', 'psychological', 'tragedy', 'sports', 'josei', 'gender-bender', 'ecchi', 'full-color',
    'webtoon', 'reincarnation', 'mature', 'smut', 'hentai', 'adult'];
  const label = (slug) => slug.split('-').map((w) => w.charAt(0).toUpperCase() + w.slice(1)).join(' ');
  const SORTS = [
    { value: 'popular', label: 'ยอดนิยม' }, { value: 'trending', label: 'กำลังมาแรง' },
    { value: 'top', label: 'คะแนนสูงสุด' }, { value: 'favorited', label: 'ถูกใจมากที่สุด' },
  ];
  const FILTERS = [
    { key: 'sort', label: 'เรียงตาม', type: 'select', default: 'popular', values: SORTS },
    { key: 'genre', label: 'หมวดหมู่', type: 'select', default: '',
      values: [{ value: '', label: 'ทั้งหมด' }, ...GENRES.map((g) => ({ value: g, label: label(g) }))] },
  ];
  const genreOf = (o) => (o && GENRES.includes(o.genre) ? o.genre : '');
  const typeOf = (o) => (o && o.type === 'manga' ? 'manga' : 'manhwa');
  const RESERVED = new Set(['top-rated', 'most-popular', 'trending', 'most-favorited', 'browse']);
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const parseId = (value) => {
    const m = /^(manga|manhwa)~([a-z0-9][a-z0-9-]{0,200})$/.exec(String(value ?? ''));
    if (!m) throw missing();
    return { type: m[1], slug: m[2] };
  };

  Park.register({
    key: 'toonz', name: 'Toonz', version: '0.0.4', minAppVersion: '0.9.2',
    type: 'comic', category: 'other', color: '#8B5CF6',
    description: 'Manhwa / Manga ภาษาอังกฤษ (toonz.to)',
    homepage: ORIGIN, language: 'en',
    domains: ['toonz.to'],
    linkPatterns: ['https?://(?:www\\.)?toonz\\.to/(manga|manhwa)/([a-z0-9-]+)'],
    imageHeaders: { Referer: ORIGIN + '/' },
    defaultFeed: 'manhwa',
    feeds: [
      { key: 'manhwa', label: 'Manhwa', options: FILTERS },
      { key: 'manga', label: 'Manga', options: FILTERS },
    ],
    searchHint: 'ค้นหาจากชื่อเรื่อง',

    async getHtml(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 25000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return { html, doc };
    },

    /** Covers the site lists in the page's structured data, keyed by link name and by title. */
    listedCovers(doc) {
      const bySlug = new Map();
      const byName = new Map();
      for (const node of doc.querySelectorAll('script[type="application/ld+json"]')) {
        let data;
        try { data = JSON.parse(node.textContent || ''); } catch (_) { continue; }
        const stack = [data];
        while (stack.length) {
          const v = stack.pop();
          if (Array.isArray(v)) { stack.push(...v); continue; }
          if (!v || typeof v !== 'object') continue;
          if (v.image && (v.url || v.name) && typeof v.image === 'string') {
            const img = absolute(v.image);
            const m = /\/(?:manga|manhwa)\/([a-z0-9-]+)\/?$/.exec(String(v.url || ''));
            if (m && img) bySlug.set(m[1], img);
            if (v.name && img) byName.set(String(v.name).trim().toLowerCase(), img);
          }
          for (const k of Object.keys(v)) if (v[k] && typeof v[k] === 'object') stack.push(v[k]);
        }
      }
      return { bySlug, byName };
    },

    async feed(key, { page: p = 1, options } = {}) {
      const n = page(p);
      const type = key === 'manga' ? 'manga' : 'manhwa';
      const sort = SORTS.some((x) => x.value === (options && options.sort)) ? options.sort : 'popular';
      const seg = { popular: 'most-popular', trending: 'trending', top: 'top-rated', favorited: 'most-favorited' }[sort];
      const genre = genreOf(options);
      let doc;
      try {
        doc = (await this.getHtml(genre ? `/genre/${genre}?page=${n}` : `/${type}/${seg}?page=${n}`)).doc;
      } catch (e) {
        // Past the last page the site answers 404: that is the end of the list, not an error.
        if (n > 1 && e && e.code === 'NOT_FOUND') return { items: [], page: n, hasNext: false };
        throw e;
      }
      const covers = this.listedCovers(doc);
      const byId = new Map();
      for (const a of doc.querySelectorAll('a[href]')) {
        const m = /^\/(manga|manhwa)\/([a-z0-9-]+)\/?$/.exec(a.getAttribute('href') || '');
        if (!m || RESERVED.has(m[2])) continue;
        const id = `${m[1]}~${m[2]}`;
        const entry = byId.get(id) || { id, title: '', cover: '', mediaKind: 'comic', language: 'en' };
        const img = a.querySelector('img') || (a.parentElement && a.parentElement.querySelector('img'));
        if (img && !entry.cover) entry.cover = absolute(img.getAttribute('src') || img.getAttribute('data-src'));
        const t = text(a) || String(a.getAttribute('aria-label') || '').trim();
        if (t && !entry.title) entry.title = t;
        byId.set(id, entry);
      }
      const items = [...byId.values()].filter((x) => x.title && (!genre || x.id.startsWith(type + '~'))).map((x) => {
        const slug = x.id.split('~')[1];
        // Links may end in a short random code that the cover file name leaves out.
        const base = slug.replace(/-[a-z0-9]{5}$/, '');
        const cover = x.cover || covers.bySlug.get(slug) || covers.bySlug.get(base)
          || covers.byName.get(x.title.toLowerCase()) || absolute(`/uploads/covers/${base}_thumb.webp`);
        return { ...x, cover };
      });
      return { items, page: n, hasNext: byId.size >= 20 };
    },

    async search({ keyword = '', page: p = 1 } = {}) {
      const n = page(p);
      const q = String(keyword).trim();
      if (!q) return this.feed('popular', { page: n });
      if (n > 1) return { items: [], page: n, hasNext: false };
      const data = await this.http.json(`${ORIGIN}/api/search?q=${encodeURIComponent(q)}`, { timeout: 25000, headers: { Referer: ORIGIN + '/' } });
      const rows = Array.isArray(data.results) ? data.results : [];
      const items = rows
        .filter((r) => (r.type === 'manga' || r.type === 'manhwa') && /^[a-z0-9-]+$/.test(String(r.slug || '')))
        .map((r) => ({
          id: `${r.type}~${r.slug}`, title: String(r.title || r.slug), cover: r.cover_thumb ? absolute('/uploads/' + r.cover_thumb) : '',
          mediaKind: 'comic', language: 'en',
          authors: Array.isArray(r.authors) ? r.authors.map(String) : [],
        }));
      return { items, page: n, hasNext: false };
    },

    async detail(value) {
      const { type, slug } = parseId(value);
      const { html, doc } = await this.getHtml(`/${type}/${slug}`);
      const title = text(doc.querySelector('h1'));
      const comic = /data-comic-id="(\d+)"/.exec(html);
      if (!title || !comic) throw missing();
      const comicId = comic[1];
      const meta = doc.querySelector('meta[name="description"]');
      const og = doc.querySelector('meta[property="og:image"]');
      const genres = [];
      for (const a of doc.querySelectorAll('a[href^="/genre/"]')) {
        const name = text(a);
        if (name && !/^genres?$/i.test(name) && !genres.some((t) => t.name === name)) genres.push({ name });
      }
      const authors = [];
      for (const a of doc.querySelectorAll('a[href^="/author/"]')) {
        const name = text(a);
        if (name && !authors.some((t) => t.name === name)) authors.push({ name, keyword: name });
      }
      const themes = [];
      const aka = [];
      try {
        for (const box of doc.querySelectorAll('div[hidden]')) {
          for (const p of box.querySelectorAll('p')) {
            const row = p.nextElementSibling;
            const names = row ? [...row.querySelectorAll('span[title]')].map((e) => text(e)).filter(Boolean) : [];
            if (names.length) themes.push({ name: text(p), tags: names.map((name) => ({ name })) });
          }
          const first = box.firstElementChild;
          if (first && !box.querySelector('p') && !box.querySelector('span[title]')) {
            const spans = [...first.children].filter((e) => e.tagName === 'SPAN').map((e) => text(e)).filter(Boolean);
            if (spans.length > 1 && spans.length === first.children.length && !aka.length) for (const name of spans) aka.push({ name });
          }
        }
      } catch (_) { /* optional extras */ }
      const data = await this.http.json(`${ORIGIN}/api/comics/${comicId}/chapters`, { timeout: 25000, headers: { Referer: ORIGIN + '/' } });
      const rows = Array.isArray(data.chapters) ? data.chapters : [];
      const chapters = rows
        .filter((c) => c && c.id && Number(c.pageCount) > 0)
        .map((c) => ({
          id: `${comicId}.${c.id}.${Number(c.pageCount)}`,
          title: `ตอนที่ ${Number(c.chapterNumber)}${c.title ? ' ' + c.title : ''}`,
        }))
        .reverse();
      return {
        id: `${type}~${slug}`, title, url: `${ORIGIN}/${type}/${slug}`,
        cover: absolute(og ? og.getAttribute('content') : `/uploads/covers/${slug.replace(/-[a-z0-9]{5}$/, '')}.webp`),
        mediaKind: 'comic', language: 'en',
        description: String(meta ? meta.getAttribute('content') || '' : '').trim(),
        tags: [
          ...(authors.length ? [{ namespace: 'author', label: 'ผู้แต่ง', tags: authors }] : []),
          ...(genres.length ? [{ namespace: 'genre', label: 'หมวด', tags: genres }] : []),
          ...themes.map((g) => ({ namespace: 'theme', label: g.name, tags: g.tags })),
          ...(aka.length ? [{ namespace: 'aka', label: 'ชื่ออื่น', tags: aka }] : []),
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
      for (const e of ['webp', 'jpg', 'png']) {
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
