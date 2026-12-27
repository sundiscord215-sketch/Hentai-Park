/* Dark-Manga (dark-manga.com) — MangaStream-theme WordPress site (Thai manga).
 * Generated from one shared template. Selectors were confirmed on dark-manga.com (home, /manga/ list,
 * genre page, detail, ts_reader chapter data); the other sites using this theme are assumed to match. */
(function () {
  const ORIGIN = 'https://www.dark-manga.com';
  const SLUG = /^[A-Za-z0-9%._~-]{1,300}$/;
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');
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
    try { const u = new URL(href, ORIGIN); return u.hostname.replace(/^www\./, '') === 'dark-manga.com' ? u.pathname.split('/').filter(Boolean) : []; } catch (_) { return []; }
  };
  // A work lives at /<slug>/ (dark-manga) — chapters also live at /<slug>/ , so lists only take /manga/<slug> or root slugs.
  const workId = (href) => {
    const s = segs(href);
    if (s.length === 1 && SLUG.test(s[0]) && !['page', 'manga', 'genres', 'bookmark', 'wp-content'].includes(s[0])) return s[0];
    if (s.length === 2 && s[0] === 'manga' && SLUG.test(s[1])) return s[1];
    return '';
  };
  const decode = (s) => { try { return decodeURIComponent(s); } catch (_) { return s; } };

  Park.register({
    key: 'darkmanga', name: 'Dark-Manga', version: '0.0.1', minAppVersion: '0.9.2',
    type: 'comic', category: 'other', color: '#7A3FF2',
    description: 'มังงะแปลไทย (dark-manga.com)',
    homepage: ORIGIN, language: 'th',
    domains: ['dark-manga.com'],
    linkPatterns: [],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'auto' },
    defaultFeed: 'popular',
    feeds: [
      { key: 'popular', label: 'ยอดนิยม' },
      { key: 'update', label: 'อัปเดตล่าสุด' },
      { key: 'latest', label: 'มังงะใหม่' },
    ],
    searchHint: 'ค้นหาจากชื่อเรื่อง หรือพิมพ์ tag:ชื่อหมวด (เช่น tag:action)',

    parseList(doc, page) {
      const root = doc.querySelector('.postbody .listupd, .listupd') ? doc : doc;
      const items = [];
      const seen = new Set();
      // Prefer the main column; the sidebar "hot" block repeats the same works.
      const scope = doc.querySelector('.postbody') || doc;
      for (const card of scope.querySelectorAll('.listupd .bs .bsx, .bsx')) {
        const a = card.querySelector('a[href]');
        const id = workId(a?.getAttribute('href') || '');
        if (!id || seen.has(id)) continue;
        seen.add(id);
        items.push({
          id, title: text(card.querySelector('.tt')) || a.getAttribute('title') || text(a),
          cover: imgUrl(card.querySelector('img')),
          subtitle: text(card.querySelector('.epxs')) || undefined,
          rating: Number(text(card.querySelector('.numscore'))) || undefined,
          badge: text(card.querySelector('.type, .typename')) || undefined,
          mediaKind: 'comic', language: 'thai',
        });
      }
      const next = !!doc.querySelector('a.next.page-numbers, a.next, .hpage a.r, .pagination a.next, link[rel="next"]') ||
        [...doc.querySelectorAll('.pagination a, .hpage a')].some((x) => /หน้าถัดไป|ถัดไป|next/i.test(text(x)));
      return { items, page, hasNext: items.length > 0 && next };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 15000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return { doc, html };
    },

    async feed(key, { page = 1 } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      let path;
      if (key === 'latest') path = n > 1 ? `/page/${n}/` : '/';
      else path = `/manga/?page=${n}&order=${key === 'update' ? 'update' : 'popular'}`;
      return this.parseList((await this.page(path)).doc, n);
    },

    async search({ keyword = '', page = 1 } = {}) {
      const query = String(keyword).trim();
      const n = Math.max(1, Math.floor(Number(page) || 1));
      if (!query) return this.feed('popular', { page: n });
      if (/^tag:/i.test(query)) {
        const slug = query.slice(4).trim().replace(/^"(.*)"$/, '$1');
        if (!slug) return { items: [], page: n, hasNext: false };
        return this.parseList((await this.page(`/genres/${encodeURIComponent(decode(slug))}/${n > 1 ? `page/${n}/` : ''}`)).doc, n);
      }
      return this.parseList((await this.page(`/page/${n}/?s=${encodeURIComponent(query)}`)).doc, n);
    },

    async detail(value) {
      const id = slugOf(value);
      // Works may live at /<slug>/ or /manga/<slug>/ depending on the install.
      let doc;
      for (const path of [`/${id}/`, `/manga/${id}/`]) {
        try { const r = await this.page(path); if (r.doc.querySelector('#chapterlist, h1.entry-title')) { doc = r.doc; this.base = path; break; } } catch (e) { if (e.code && e.code !== 'NOT_FOUND') throw e; }
      }
      if (!doc) throw missing();
      const heading = doc.querySelector('h1.entry-title');
      if (!heading) throw missing();
      const chapters = [];
      const seen = new Set();
      for (const li of doc.querySelectorAll('#chapterlist li')) {
        const a = li.querySelector('a[href]');
        const s = segs(a?.getAttribute('href') || '');
        const cid = s[s.length - 1];
        if (!cid || !SLUG.test(cid) || seen.has(cid)) continue;
        seen.add(cid);
        chapters.push({ id: cid, title: text(li.querySelector('.chapternum')) || text(a) });
      }
      if (!chapters.length) throw bad();
      chapters.reverse();
      const tags = [...doc.querySelectorAll('.mgen a[href]')].map((a) => ({
        name: text(a), keyword: 'tag:' + decode(segs(a.getAttribute('href')).pop() || ''),
      })).filter((t) => t.name && t.keyword.length > 4);
      const info = {};
      for (const row of doc.querySelectorAll('.infox .fmed, .tsinfo .imptdt')) {
        const label = text(row.querySelector('b, .imptdt-title')) || '';
        const value = text(row).replace(label, '').trim();
        if (label) info[label] = value;
      }
      const authors = String(info['ผู้แต่ง'] || info['Author'] || '').split(/[,،、]/).map((s) => s.trim()).filter(Boolean);
      return {
        id, title: text(heading), url: ORIGIN + (this.base || `/${id}/`),
        cover: imgUrl(doc.querySelector('.thumb img, .infoanime img')), mediaKind: 'comic', language: 'thai',
        authors, description: text(doc.querySelector('.entry-content[itemprop="description"], .entry-content-single, .entry-content')),
        status: info['สถานะ'] || undefined,
        tags: tags.length ? [{ namespace: 'genre', label: 'หมวด', tags }] : [],
        chapters: chapters.length > 1 ? chapters : null,
        singleChapterId: chapters.length === 1 ? chapters[0].id : null,
      };
    },

    async chapter(workId, chapterId) {
      const cid = slugOf(chapterId || '');
      const { doc, html } = await this.page(`/${cid}/`);
      let images = [];
      const m = /ts_reader\.run\((\{[\s\S]*?\})\)\s*;?\s*<\/script>/.exec(html);
      if (m) {
        let data;
        try { data = JSON.parse(m[1]); } catch (_) { throw bad(); }
        const source = (data.sources || []).find((s) => Array.isArray(s.images) && s.images.length) || {};
        images = (source.images || []).map(absolute).filter(Boolean);
      }
      if (!images.length) images = [...doc.querySelectorAll('#readerarea img')].map(imgUrl).filter(Boolean);
      if (!images.length) throw bad();
      return { pages: images.map((url) => ({ url, headers: { Referer: ORIGIN + '/' } })) };
    },
  });
})();
