/* Toonx (toonx.to) — adult comics in English, sister site of Toonz. Checked on the live site 2026-12-13:
 * list pages /adult/browse?sort=<popular|latest|newest>&page=N and /genre/<slug>?page=N (24 cards, <a href="/comic/<slug>">),
 * search = /adult/browse?search=kw&page=N, series page /comic/<slug> (data-comic-id, /genre/ and /author/ links, og:image),
 * GET /api/comics/<comicId>/chapters, page images /uploads/chapters/<comicId>/<chapterId>/001.jpg (extension differs per title).
 * NOT run inside the app yet. */
(function () {
  const ORIGIN = 'https://toonx.to';
  const ZORIGIN = 'https://toonz.to';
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
  const absolute = (value, base = ORIGIN) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, base); u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const RESERVED = new Set(['top-rated', 'most-popular', 'trending', 'most-favorited', 'browse']);
  const ZSORTS = [{ value: 'popular', label: 'Popular' }, { value: 'latest', label: 'Latest' }, { value: 'rating', label: 'Top rated' }, { value: 'new', label: 'New' }];
  const ZTYPES = [{ value: '', label: 'All' }, { value: 'manga', label: 'Manga' }, { value: 'manhwa', label: 'Manhwa' }, { value: 'manhua', label: 'Manhua' }];
  const ZGENRES = ['action', 'adventure', 'comedy', 'drama', 'fantasy', 'harem', 'horror', 'isekai', 'mystery', 'romance', 'sci-fi',
    'school-life', 'seinen', 'shoujo', 'shounen', 'slice-of-life', 'supernatural', 'martial-arts', 'regression', 'system', 'hunters',
    'cultivation', 'dungeons', 'historical', 'psychological', 'tragedy', 'sports', 'josei', 'gender-bender', 'ecchi', 'full-color',
    'webtoon', 'reincarnation', 'mature', 'smut', 'hentai'];
  const ZFILTERS = [
    { key: 'sort', label: 'เรียงตาม', type: 'select', default: 'popular', values: ZSORTS },
    { key: 'type', label: 'ประเภท', type: 'select', default: '', values: ZTYPES },
    { key: 'genre', label: 'แท็ก (รวมกับ Adult)', type: 'multi',
      values: ZGENRES.map((g) => ({ value: g, label: label(g) })) },
    { key: 'bl', label: 'เรื่อง BL / เกย์', type: 'select', default: '',
      values: [{ value: '', label: 'แสดง' }, { value: 'hide', label: 'ซ่อน' }] },
  ];
  /** Works listed on toonz.to carry ids like z~manhwa~slug; Toonx's own are plain slugs. */
  const parseId = (value) => {
    const z = /^z~(manga|manhwa|manhua)~([a-z0-9][a-z0-9-]{0,200})$/.exec(String(value ?? ''));
    if (z) return { origin: ZORIGIN, path: `/${z[1]}/${z[2]}`, slug: z[2], id: String(value) };
    const m = /^([a-z0-9][a-z0-9-]{0,200})$/.exec(String(value ?? ''));
    if (!m) throw missing();
    return { origin: ORIGIN, path: `/comic/${m[1]}`, slug: m[1], id: m[1] };
  };
  const slugOf = (value) => {
    const m = /^([a-z0-9][a-z0-9-]{0,200})$/.exec(String(value ?? ''));
    if (!m) throw missing();
    return m[1];
  };

  Park.register({
    key: 'toonx', name: 'Toonz Adult', version: '0.1.2', minAppVersion: '0.9.2',
    type: 'comic', category: 'doujin', color: '#EF4444',
    description: 'คอมมิคผู้ใหญ่ภาษาอังกฤษ (หมวด Adult ของ toonz.to)',
    homepage: ORIGIN, language: 'en',
    domains: ['toonx.to', 'toonz.to'],
    linkPatterns: ['https?://(?:www\\.)?toonx\\.to/comic/([a-z0-9-]+)'],
    imageHeaders: { Referer: ORIGIN + '/' },
    defaultFeed: 'adult',
    feeds: [
      { key: 'adult', label: 'Adult', options: ZFILTERS },
    ],
    searchFilters: ZFILTERS,
    searchHint: 'ค้นหาจากชื่อเรื่อง',

    async getHtml(path, origin = ORIGIN) {
      const html = await this.http.text(origin + path, { timeout: 25000, headers: { Referer: origin + '/' } });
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
        const img = a.querySelector('img') || (a.parentElement && a.parentElement.querySelector('img'));
        if (img && !entry.cover) entry.cover = absolute(img.getAttribute('src') || img.getAttribute('data-src'));
        const t = text(a) || String(a.getAttribute('aria-label') || '').trim();
        if (t && !entry.title) entry.title = t;
        byId.set(m[1], entry);
      }
      return [...byId.values()].filter((x) => x.title);
    },

    /** Covers the Toonz list pages put in their structured data (the cards themselves have no image tag). */
    listedCovers(doc) {
      const bySlug = new Map();
      const stack = [];
      for (const node of doc.querySelectorAll('script[type="application/ld+json"]')) {
        try { stack.push(JSON.parse(node.textContent || '')); } catch (_) { /* skip */ }
      }
      while (stack.length) {
        const v = stack.pop();
        if (Array.isArray(v)) { stack.push(...v); continue; }
        if (!v || typeof v !== 'object') continue;
        if (typeof v.image === 'string' && v.url) {
          const m = /\/(?:manga|manhwa|manhua)\/([a-z0-9-]+)\/?$/.exec(String(v.url));
          const img = absolute(v.image, ZORIGIN);
          if (m && img) bySlug.set(m[1], img);
        }
        for (const k of Object.keys(v)) if (v[k] && typeof v[k] === 'object') stack.push(v[k]);
      }
      return bySlug;
    },

    zcards(doc) {
      const covers = this.listedCovers(doc);
      const byId = new Map();
      for (const a of doc.querySelectorAll('a[href]')) {
        const m = /^\/(manga|manhwa|manhua)\/([a-z0-9-]+)\/?$/.exec(a.getAttribute('href') || '');
        if (!m || RESERVED.has(m[2])) continue;
        const id = `z~${m[1]}~${m[2]}`;
        const entry = byId.get(id) || { id, title: '', cover: '', mediaKind: 'comic', language: 'en' };
        const img = a.querySelector('img') || (a.parentElement && a.parentElement.querySelector('img'));
        if (img && !entry.cover) entry.cover = absolute(img.getAttribute('src') || img.getAttribute('data-src'), ZORIGIN);
        const t = text(a) || String(a.getAttribute('aria-label') || '').trim();
        if (t && !entry.title) entry.title = t;
        byId.set(id, entry);
      }
      const items = [...byId.values()].filter((x) => x.title).map((x) => {
        const slug = x.id.split('~')[2];
        const base = slug.replace(/-[a-z0-9]{5}$/, '');
        return { ...x, cover: x.cover || covers.get(slug) || covers.get(base) || absolute(`/uploads/covers/${base}_thumb.webp`, ZORIGIN) };
      });
      return items;
    },

    /** Slugs of every work tagged yaoi (the site has no "exclude tag" option), crawled once and kept for a while. */
    async blSlugs() {
      const now = Date.now();
      if (this._bl && now - this._bl.at < 6 * 3600 * 1000) return this._bl.set;
      const set = new Set();
      let fresh = true;
      for (let start = 1; start <= 61 && fresh; start += 4) {
        const batch = await Promise.all([0, 1, 2, 3].map(async (i) => {
          try { return this.zcards((await this.getHtml(`/genre/yaoi${start + i > 1 ? '?page=' + (start + i) : ''}`, ZORIGIN)).doc); } catch (_) { return []; }
        }));
        const before = set.size;
        for (const list of batch) for (const c of list) set.add(c.id.split('~')[2]);
        fresh = set.size > before;
      }
      if (set.size) this._bl = { at: now, set };
      return set;
    },

    async hideBl(result, f) {
      if (!f || f.bl !== 'hide' || !result || !Array.isArray(result.items)) return result;
      const set = await this.blSlugs();
      return { ...result, items: result.items.filter((x) => !set.has(String(x.id).split('~')[2])) };
    },

    /** toonz.to browse pages take genres=a,b (all must match), so adult + tags works there. */
    async feedZB(f, n, genres, kw = '') {
      const types = f.type ? [f.type] : ['manhwa', 'manga'];
      const sort = f.sort === 'latest' ? 'latest' : 'popular';
      const lists = [];
      for (const t of types) {
        try {
          const doc = (await this.getHtml(`/${t}/browse?genres=${['adult', ...genres].join(',')}&sort=${sort}&page=${n}${kw ? '&search=' + encodeURIComponent(kw) : ''}`, ZORIGIN)).doc;
          lists.push(this.zcards(doc));
        } catch (e) {
          if (e && e.code === 'NOT_FOUND') lists.push([]); else throw e;
        }
      }
      const items = [];
      const seen = new Set();
      for (let i = 0; lists.some((l) => i < l.length); i++) {
        for (const l of lists) if (i < l.length && !seen.has(l[i].id)) { seen.add(l[i].id); items.push(l[i]); }
      }
      return { items, page: n, hasNext: lists.some((l) => l.length >= 20) };
    },

    async feedZ(options, n) {
      const f = options || {};
      const genres = (Array.isArray(f.genre) ? f.genre : f.genre ? [f.genre] : []).filter((g) => ZGENRES.includes(g));
      if (genres.length) return this.hideBl(await this.feedZB(f, n, genres), f);
      const sort = ZSORTS.some((x) => x.value === f.sort) ? f.sort : 'popular';
      const type = ZTYPES.some((x) => x.value === f.type) ? f.type : '';
      const q = [];
      if (sort !== 'popular') q.push('sort=' + sort);
      if (type) q.push('type=' + type);
      if (n > 1) q.push('page=' + n);
      let doc;
      try {
        doc = (await this.getHtml('/genre/adult' + (q.length ? '?' + q.join('&') : ''), ZORIGIN)).doc;
      } catch (e) {
        if (n > 1 && e && e.code === 'NOT_FOUND') return { items: [], page: n, hasNext: false };
        throw e;
      }
      const items = this.zcards(doc);
      return this.hideBl({ items, page: n, hasNext: items.length >= 20 }, f);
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

    async feed(key, { page: p = 1, options } = {}) {
      return this.feedZ(options, page(p));
    },

    async searchZ(q, n) {
      let doc;
      try {
        doc = (await this.getHtml(`/search?q=${encodeURIComponent(q)}${n > 1 ? '&page=' + n : ''}`, ZORIGIN)).doc;
      } catch (e) {
        if (n > 1 && e && e.code === 'NOT_FOUND') return { items: [], page: n, hasNext: false };
        throw e;
      }
      const items = this.zcards(doc);
      return { items, page: n, hasNext: items.length >= 20 };
    },

    async search({ keyword = '', page: p = 1, filters } = {}) {
      const n = page(p);
      const f = filters || {};
      const kw = String(keyword).trim();
      const genres = (Array.isArray(f.genre) ? f.genre : f.genre ? [f.genre] : []).filter((g) => ZGENRES.includes(g));
      return kw || genres.length ? this.hideBl(await this.feedZB(f, n, genres, kw), f) : this.feedZ(f, n);
    },

    async detail(value) {
      const { origin, path, slug, id } = parseId(value);
      const { html, doc } = await this.getHtml(path, origin);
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
      const data = await this.http.json(`${origin}/api/comics/${comicId}/chapters`, { timeout: 25000, headers: { Referer: origin + '/' } });
      const rows = Array.isArray(data.chapters) ? data.chapters : [];
      const chapters = rows
        .filter((c) => c && c.id && Number(c.pageCount) > 0)
        .map((c) => ({
          id: `${comicId}.${c.id}.${Number(c.pageCount)}`,
          title: `ตอนที่ ${c.chapterNumber}${c.title ? ' ' + c.title : ''}`,
        }))
        .reverse();
      return {
        id, title, url: origin + path,
        cover: absolute(og ? og.getAttribute('content') : '', origin),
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

    async exists(url, origin = ORIGIN) {
      try {
        const res = await this.http.request({ url, method: 'HEAD', timeout: 15000, headers: { Referer: origin + '/' } });
        return res.status === 200;
      } catch (_) { return false; }
    },

    /** The page count in the chapter list is often wrong, so find the last real page file. */
    async chapter(workId, chapterId) {
      const m = /^(\d{1,10})\.(\d{1,12})\.(\d{1,4})$/.exec(String(chapterId ?? ''));
      if (!m) throw missing();
      const { origin } = parseId(workId);
      const dir = `${origin}/uploads/chapters/${m[1]}/${m[2]}/`;
      // The site names page files differently per work, per chapter and even per page: 001.webp, 001.jpg, or a page
      // cut into pieces (001-01.webp, 001-02.webp ...). The page count in the chapter list is not reliable.
      const pad = (i, w) => String(i).padStart(w, '0');
      const exts = ['webp', 'jpg', 'png'];
      let lastExt = '';
      const order = () => (lastExt ? [lastExt, ...exts.filter((e) => e !== lastExt)] : exts);
      const probePage = async (p) => {
        const P = pad(p, 3);
        for (const e of order()) {
          if (await this.exists(`${dir}${P}.${e}`, origin)) { lastExt = e; return [`${dir}${P}.${e}`]; }
        }
        for (const e of order()) {
          if (await this.exists(`${dir}${P}-01.${e}`, origin)) {
            lastExt = e;
            const urls = [`${dir}${P}-01.${e}`];
            for (let q = 2; q < 60 && await this.exists(`${dir}${P}-${pad(q, 2)}.${e}`, origin); q++) urls.push(`${dir}${P}-${pad(q, 2)}.${e}`);
            return urls;
          }
        }
        return [];
      };
      const pages = [];
      let misses = 0;
      for (let p = 1; p <= 500 && misses < 2; p += 4) {
        const batch = await Promise.all([0, 1, 2, 3].map((i) => probePage(p + i)));
        for (const urls of batch) {
          if (!urls.length) { misses++; continue; }
          if (misses) { misses = 0; }
          for (const url of urls) pages.push({ url, headers: { Referer: origin + '/' } });
        }
        if (batch[3] && !batch[3].length && batch[2] && !batch[2].length) break;
      }
      if (!pages.length) throw missing();
      if (!pages.length) throw bad();
      return { pages };
    },
  });
})();
