/* ToonGod (toongod.org) — English manhwa on the Madara WordPress theme, with an uncensored / mature section.
 * Selectors were confirmed on the live site on 2026-12-18 (home, /webtoons/ lists, search, genre lists, series page, reader).
 * NOT run inside the app yet. */
(function () {
  const ORIGIN = 'https://www.toongod.org';
  const SLUG = /^[A-Za-z0-9%._~-]{1,300}$/;

  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');
  const pageNo = (v) => Math.max(1, Math.floor(Number(v) || 1));
  const slugOf = (value) => {
    const s = String(value ?? '');
    if (!SLUG.test(s)) throw missing();
    return s;
  };
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try {
      const url = new URL(raw, ORIGIN);
      if (url.protocol !== 'https:' && url.protocol !== 'http:') return '';
      url.protocol = 'https:';
      return url.href;
    } catch (_) { return ''; }
  };
  const imgUrl = (img) => {
    if (!img) return '';
    for (const attr of ['data-src', 'data-lazy-src', 'data-original', 'src']) {
      const url = absolute(img.getAttribute(attr));
      if (url && !/\/themes\/madara\/images\/dflazy/.test(url)) return url;
    }
    const first = String(img.getAttribute('data-srcset') || img.getAttribute('srcset') || '').trim().split(/\s+/)[0];
    return absolute(first);
  };
  const segments = (href) => {
    try {
      const url = new URL(href, ORIGIN);
      return url.hostname.replace(/^www\./, '') === 'toongod.org' ? url.pathname.split('/').filter(Boolean) : [];
    } catch (_) { return []; }
  };
  // Series URL: /webtoon/<slug>/ . Chapter URL: /webtoon/<slug>/<chapter-slug>/ .
  const workSlug = (href) => {
    const seg = segments(href);
    return seg[0] === 'webtoon' && seg.length === 2 && SLUG.test(seg[1]) ? seg[1] : '';
  };

  const GENRES = [['uncensored', 'Uncensored'], ['mature', 'Mature'], ['smut', 'Smut'], ['ecchi', 'Ecchi'], ['harem', 'Harem'], ['romance', 'Romance'],
    ['drama', 'Drama'], ['comedy', 'Comedy'], ['action', 'Action'], ['adventure', 'Adventure'], ['fantasy', 'Fantasy'], ['historical', 'Historical'],
    ['horror', 'Horror'], ['martial-arts', 'Martial Arts'], ['mystery', 'Mystery'], ['psychological', 'Psychological'], ['school-life', 'School Life'],
    ['sci-fi', 'Sci-Fi'], ['slice-of-life', 'Slice of Life'], ['supernatural', 'Supernatural'], ['thriller', 'Thriller'], ['bl', 'BL'], ['gl', 'GL']]
    .map(([value, label]) => ({ value, label }));
  const FILTERS = [{ key: 'genre', label: 'หมวดหมู่', type: 'select', default: '', values: [{ value: '', label: 'ทั้งหมด' }, ...GENRES] }];
  const genreOf = (o) => (o && GENRES.some((g) => g.value === o.genre) ? o.genre : '');
  const ORDER = { latest: 'latest', trending: 'trending', popular: 'views', top: 'rating', new: 'new-manga' };

  Park.register({
    key: 'toongod', name: 'ToonGod', version: '0.1.0', minAppVersion: '0.9.2',
    type: 'comic', category: 'doujin', color: '#E11D48',
    description: 'Manhwa ภาษาอังกฤษ รวมหมวด Uncensored (toongod.org)',
    homepage: ORIGIN, language: 'en',
    domains: ['toongod.org'],
    linkPatterns: ['https?://(?:www\\.)?toongod\\.org/webtoon/([A-Za-z0-9%._~-]+)'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'browser', origin: ORIGIN, vpnHint: true },
    imageNetwork: { mode: 'browser', origin: ORIGIN, domains: ['toongod.org', 'tngcdn.com'] },
    defaultFeed: 'latest',
    feeds: [
      { key: 'latest', label: 'ล่าสุด', options: FILTERS },
      { key: 'trending', label: 'มาแรง', options: FILTERS },
      { key: 'popular', label: 'ยอดนิยม', options: FILTERS },
      { key: 'new', label: 'เรื่องใหม่', options: FILTERS },
    ],
    searchFilters: FILTERS,
    searchHint: 'ค้นหาจากชื่อเรื่อง',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      for (const card of doc.querySelectorAll('.page-item-detail, .c-tabs-item__content')) {
        const anchor = card.querySelector('.post-title a[href], h3 a[href]');
        const id = workSlug(anchor ? anchor.getAttribute('href') : '');
        if (!id || seen.has(id)) continue;
        seen.add(id);
        items.push({
          id, title: text(anchor), cover: imgUrl(card.querySelector('.item-thumb img, .tab-thumb img, img')),
          mediaKind: 'comic', language: 'en',
        });
      }
      const next = !!doc.querySelector('a.nextpostslink, a.next, link[rel="next"]') ||
        [...doc.querySelectorAll('.wp-pagenavi a, a.page-numbers')].some((a) => Number(text(a)) === page + 1);
      return { items, page, hasNext: items.length > 0 && next };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 20000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (!doc.querySelector('body')) throw bad();
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return doc;
    },

    async feed(key, { page: p = 1, options } = {}) {
      const n = pageNo(p);
      const order = ORDER[key] || 'latest';
      const genre = genreOf(options);
      const base = genre ? `/webtoon-genre/${genre}/` : '/webtoons/';
      try {
        return this.parseList(await this.page(`${base}${n > 1 ? `page/${n}/` : ''}?m_orderby=${order}`), n);
      } catch (e) {
        if (n > 1 && e && e.code === 'NOT_FOUND') return { items: [], page: n, hasNext: false };
        throw e;
      }
    },

    async search({ keyword = '', page: p = 1, filters } = {}) {
      const n = pageNo(p);
      const q = String(keyword).trim();
      if (!q) return this.feed('latest', { page: n, options: filters });
      try {
        return this.parseList(await this.page(`${n > 1 ? `/page/${n}/` : '/'}?s=${encodeURIComponent(q)}&post_type=wp-manga`), n);
      } catch (e) {
        if (n > 1 && e && e.code === 'NOT_FOUND') return { items: [], page: n, hasNext: false };
        throw e;
      }
    },

    async detail(value) {
      const id = slugOf(value);
      const doc = await this.page(`/webtoon/${id}/`);
      const heading = doc.querySelector('.post-title h1');
      if (!heading) throw missing();
      for (const badge of heading.querySelectorAll('span')) badge.remove();

      const rows = {};
      for (const row of doc.querySelectorAll('.post-content_item')) {
        const label = text(row.querySelector('.summary-heading'));
        if (label) rows[label.toLowerCase()] = row.querySelector('.summary-content');
      }
      const tags = [...doc.querySelectorAll('.genres-content a[href]')].map((a) => ({ name: text(a) })).filter((t) => t.name);
      const authors = [...doc.querySelectorAll('.author-content a')].map((a) => ({ name: text(a), keyword: text(a) })).filter((t) => t.name);

      let anchors = [...doc.querySelectorAll('li.wp-manga-chapter > a[href]')];
      if (!anchors.length) {
        try {
          const res = await this.http.request({ url: `${ORIGIN}/webtoon/${id}/ajax/chapters/`, method: 'POST',
            headers: { Referer: `${ORIGIN}/webtoon/${id}/`, 'X-Requested-With': 'XMLHttpRequest' }, timeout: 20000 });
          this.http.ensureOk?.(res);
          anchors = [...Park.html.parse(String(res.body)).querySelectorAll('li.wp-manga-chapter > a[href]')];
        } catch (_) { /* Reported as a parse failure below. */ }
      }
      const chapters = [];
      const seen = new Set();
      for (const a of anchors) {
        const seg = segments(a.getAttribute('href'));
        if (seg[0] !== 'webtoon' || seg[1] !== id || seg.length < 3) continue;
        const cid = seg.slice(2).join('/');
        if (seen.has(cid) || !seg.slice(2).every((s) => SLUG.test(s))) continue;
        seen.add(cid);
        chapters.push({ id: cid, title: text(a) });
      }
      if (!chapters.length) throw bad();
      chapters.reverse(); // The site lists newest first; the reader expects first chapter first.

      const summary = doc.querySelector('.description-summary .summary__content, .summary__content, .description-summary');
      return {
        id, title: text(heading), url: `${ORIGIN}/webtoon/${id}/`,
        cover: imgUrl(doc.querySelector('.summary_image img')),
        mediaKind: 'comic', language: 'en',
        description: text(summary),
        status: text(rows['status']) || undefined,
        tags: [
          ...(authors.length ? [{ namespace: 'author', label: 'ผู้แต่ง', tags: authors }] : []),
          ...(tags.length ? [{ namespace: 'genre', label: 'หมวด', tags }] : []),
        ],
        chapters: chapters.length > 1 ? chapters : null,
        singleChapterId: chapters.length === 1 ? chapters[0].id : null,
      };
    },

    async chapter(id, chapterId) {
      const slug = slugOf(id);
      const parts = String(chapterId ?? '').split('/').filter(Boolean);
      if (!parts.length || parts.length > 3 || !parts.every((s) => SLUG.test(s))) throw missing();
      const doc = await this.page(`/webtoon/${slug}/${parts.join('/')}/`);
      const urls = [];
      for (const img of doc.querySelectorAll('.reading-content img')) {
        const url = imgUrl(img);
        if (url && !urls.includes(url)) urls.push(url);
      }
      if (!urls.length) throw bad();
      return { pages: urls.map((url) => ({ url, headers: { Referer: ORIGIN + '/' } })) };
    },
  });
})();
