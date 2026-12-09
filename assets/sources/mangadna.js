/* MangaDNA (mangadna.com) — English manga/manhwa, custom (non-WordPress) layout.
 * Confirmed on the live site: list cards (.home-item), /manga/page/N?orderby=rating, detail
 * (.row-content-chapter, /manga-genre/<slug>), reader (.read-content img), /search?q=.
 * NOT confirmed: search pagination parameter, any orderby value other than "rating". */
(function () {
  const ORIGIN = 'https://mangadna.com';
  const SLUG = /^[A-Za-z0-9%._~-]{1,300}$/;
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'Not found');
  const bad = () => Park.error('PARSE', 'Unexpected response from the site');
  const slugOf = (v) => { const s = String(v ?? ''); if (!SLUG.test(s)) throw missing(); return s; };
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); if (!/^https?:$/.test(u.protocol)) return ''; u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const imgUrl = (img) => {
    if (!img) return '';
    for (const a of ['data-src', 'data-lazy-src', 'src']) { const u = absolute(img.getAttribute(a)); if (u) return u; }
    return '';
  };
  const segs = (href) => {
    try { const u = new URL(href, ORIGIN); return u.hostname.replace(/^www\./, '') === 'mangadna.com' ? u.pathname.split('/').filter(Boolean) : []; } catch (_) { return []; }
  };
  const workId = (href) => { const s = segs(href); return s.length === 2 && s[0] === 'manga' && SLUG.test(s[1]) ? s[1] : ''; };
  const decode = (s) => { try { return decodeURIComponent(s); } catch (_) { return s; } };

  Park.register({
    key: 'mangadna', name: 'MangaDNA', version: '0.0.1', minAppVersion: '0.9.2',
    type: 'comic', category: 'other', color: '#2C7BE5',
    description: 'English manga and manhwa (mangadna.com)',
    homepage: ORIGIN, language: 'en',
    domains: ['mangadna.com'],
    linkPatterns: ['https?://(?:www\\.)?mangadna\\.com/manga/([A-Za-z0-9%._~-]+)'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'auto' },
    defaultFeed: 'rating',
    feeds: [
      { key: 'rating', label: 'Top rated' },
      { key: 'all', label: 'All manga' },
    ],
    searchHint: 'Search by title, or type tag:genre-slug (for example tag:adult)',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      for (const card of doc.querySelectorAll('.home-item')) {
        const a = card.querySelector('.hcontent a[href], .hthumb a[href], a[href]');
        const id = workId(a?.getAttribute('href') || '');
        if (!id || seen.has(id)) continue;
        seen.add(id);
        items.push({
          id, title: text(card.querySelector('.htitle')) || text(a),
          cover: imgUrl(card.querySelector('.hthumb img, img')),
          mediaKind: 'comic', language: 'english',
        });
      }
      const pager = [...doc.querySelectorAll('.pagination a, a[href*="/page/"]')];
      const hasNext = pager.some((a) => /\/page\/(\d+)/.exec(a.getAttribute('href') || '')?.[1] == page + 1) ||
        pager.some((a) => /^(?:»|›|next)/i.test(text(a)));
      return { items, page, hasNext: items.length > 0 && hasNext };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 15000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'Cloudflare verification required');
      return doc;
    },

    async feed(key, { page = 1 } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      const path = `/manga/page/${n}${key === 'all' ? '' : '?orderby=rating'}`;
      return this.parseList(await this.page(path), n);
    },

    async search({ keyword = '', page = 1 } = {}) {
      const query = String(keyword).trim();
      const n = Math.max(1, Math.floor(Number(page) || 1));
      if (!query) return this.feed('rating', { page: n });
      if (/^tag:/i.test(query)) {
        const slug = query.slice(4).trim().replace(/^"(.*)"$/, '$1');
        if (!slug) return { items: [], page: n, hasNext: false };
        return this.parseList(await this.page(`/manga-genre/${encodeURIComponent(decode(slug))}${n > 1 ? `/page/${n}` : ''}`), n);
      }
      return this.parseList(await this.page(`/search?q=${encodeURIComponent(query)}${n > 1 ? `&page=${n}` : ''}`), n);
    },

    async detail(value) {
      const id = slugOf(value);
      const doc = await this.page(`/manga/${id}`);
      const heading = doc.querySelector('h1');
      if (!heading) throw missing();
      const chapters = [];
      const seen = new Set();
      for (const a of doc.querySelectorAll('.row-content-chapter li a[href]')) {
        const s = segs(a.getAttribute('href'));
        if (s[0] !== 'manga' || s[1] !== id || s.length !== 3 || !SLUG.test(s[2]) || seen.has(s[2])) continue;
        seen.add(s[2]);
        chapters.push({ id: s[2], title: text(a) });
      }
      if (!chapters.length) throw bad();
      chapters.reverse(); // site lists newest first
      const tags = [...doc.querySelectorAll('a[href*="/manga-genre/"]')].map((a) => ({
        name: text(a), keyword: 'tag:' + decode(segs(a.getAttribute('href')).pop() || ''),
      })).filter((t, i, all) => t.name && t.keyword.length > 4 && all.findIndex((x) => x.keyword === t.keyword) === i);
      const og = doc.querySelector('meta[property="og:image"]');
      return {
        id, title: text(heading), url: `${ORIGIN}/manga/${id}`,
        cover: imgUrl(doc.querySelector('.summary_image img')) || absolute(og?.getAttribute('content')),
        mediaKind: 'comic', language: 'english', authors: [],
        description: text(doc.querySelector('.summary_content_wrap .summary__content, .summary_content_wrap, .tab-summary')),
        tags: tags.length ? [{ namespace: 'genre', label: 'Genres', tags }] : [],
        chapters: chapters.length > 1 ? chapters : null,
        singleChapterId: chapters.length === 1 ? chapters[0].id : null,
      };
    },

    async chapter(workId, chapterId) {
      const id = slugOf(workId);
      const cid = slugOf(chapterId || '');
      const doc = await this.page(`/manga/${id}/${cid}`);
      const images = [];
      for (const img of doc.querySelectorAll('.read-content img')) {
        const url = imgUrl(img);
        if (url && !images.includes(url)) images.push(url);
      }
      if (!images.length) throw bad();
      return { pages: images.map((url) => ({ url, headers: { Referer: ORIGIN + '/' } })) };
    },
  });
})();
