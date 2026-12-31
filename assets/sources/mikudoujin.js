/* Miku-Doujin (miku-doujin.com) — Thai-translated doujin, same codebase family as neko-hentai.
 * Confirmed on the live site: list cards (.inz-col), /?page=N paging, detail page episode links /<slug>/ep-N/,
 * reader images (img.page-img under .manga-content, src, /uploads/).
 * Older single-episode works (roughly list page 135 onward) have no usable /ep-1/: images are on /<slug>/ (.manga-content img).
 * NOT confirmed: search (/search/?keyword=...; a test keyword returned no cards, and page 2 of search is unknown),
 * and the detail title selector (falls back to og:title / <title>). */
(function () {
  const ORIGIN = 'https://miku-doujin.com';
  const ID = /^[a-z0-9_-]{3,80}$/; // about one work in ten has a hyphen in its slug, and a few are full words
  const EP = /^ep-\d{1,5}$/;
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');
  const idOf = (v) => { const s = String(v ?? ''); if (!ID.test(s)) throw missing(); return s; };
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); if (!/^https?:$/.test(u.protocol)) return ''; u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const segs = (href) => {
    try { const u = new URL(href, ORIGIN); return u.hostname.replace(/^www\./, '') === 'miku-doujin.com' ? u.pathname.split('/').filter(Boolean) : []; } catch (_) { return []; }
  };
  const workId = (href) => { const s = segs(href); return s.length === 1 && ID.test(s[0]) ? s[0] : ''; };
  const decode = (s) => { try { return decodeURIComponent(s); } catch (_) { return s; } };
  const NAMESPACES = { artist: 'ศิลปิน', character: 'ตัวละคร', genre: 'ประเภท', language: 'ภาษา', category: 'หมวดหมู่' };

  const GENRES = ['Ahegao', 'NTR', 'SM', 'Uncensored', 'Yaoi', 'Yuri', 'ครอบครัว', 'คอมดี้', 'ซิสเตอร์', 'ดราม่า', 'ตำรวจ', 'นมปานกลาง',
    'นมเล็ก', 'นมใหญ่', 'นักเรียน', 'บังคับ', 'ปีศาจ นางฟ้า แวมไพร์', 'ผี-ซอมบี้', 'พยาบาล', 'พี่สาว น้องสาว', 'ฟุตะนาริ', 'ภาพสี', 'มิโกะ',
    'ลักหลับ', 'สลับร่าง ชาย หญิง', 'สะกดจิต', 'สาวกีฬา', 'สาวดุ้น', 'สาวผิวแทน', 'สาวมอนสเตอร์', 'สาวหูสัตว์', 'สาวออฟฟิศ', 'สาวเกล',
    'สาวแว่น', 'หนวด-สัตว์', 'หยุดเวลา', 'อาจารย์', 'ฮาร์ดคอร์', 'ฮาเร็ม', 'เมด สาวใช้ สาวคาเฟ่', 'เอลฟ์', 'แฟนตาซี', 'โซ', 'โดนรุม',
    'โรแมนติก', 'ไอดอล'];
  const FILTERS = [{ key: 'genre', label: 'แท็ก (เลือกได้หลายอัน)', type: 'multi', values: GENRES.map((g) => ({ value: g, label: g })) }];
  const PER = 12;
  const MAXPAGES = 40;
  const cache = new Map();

  Park.register({
    key: 'mikudoujin', name: 'Miku-Doujin', version: '0.1.1', minAppVersion: '0.9.2',
    type: 'comic', category: 'doujin', color: '#14B8A6',
    description: 'โดจินแปลไทย (miku-doujin.com)',
    homepage: ORIGIN, language: 'th',
    domains: ['miku-doujin.com'],
    linkPatterns: ['https?://(?:www\\.)?miku-doujin\\.com/([a-z0-9_-]{3,80})/?'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'browser', origin: 'https://miku-doujin.com', vpnHint: true },
    imageNetwork: { mode: 'browser', origin: 'https://miku-doujin.com', domains: ['miku-doujin.com'] },
    defaultFeed: 'latest',
    feeds: [{ key: 'latest', label: 'ล่าสุด', options: FILTERS }],
    searchFilters: FILTERS,
    searchHint: 'ค้นหาจากชื่อเรื่อง หรือพิมพ์ artist:ชื่อ / genre:ชื่อ / category:ชื่อ',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      for (const card of doc.querySelectorAll('.inz-col')) {
        // Banner ads reuse short slugs like /sexy365; real works always carry a title block.
        if (!card.querySelector('.inz-title, .inz-img-thumbnail')) continue;
        const a = card.querySelector('a[href]');
        const id = workId(a?.getAttribute('href') || '');
        if (!id || seen.has(id)) continue;
        seen.add(id);
        const img = card.querySelector('img');
        items.push({
          id, title: text(card.querySelector('.inz-title')) || img?.getAttribute('alt') || text(a),
          cover: absolute(img?.getAttribute('data-src') || img?.getAttribute('src')),
          mediaKind: 'comic', language: 'thai',
        });
      }
      // Genre/search pages carry a <select> of page URLs (12 cards per page); the home page may not.
      let total = 0;
      for (const o of doc.querySelectorAll('select option')) {
        const m = /[?&]page=(\d+)/.exec(o.getAttribute('value') || '');
        if (m) total = Math.max(total, Number(m[1]));
      }
      if (total) return { items, page, hasNext: page < total, totalPages: total };
      return { items, page, hasNext: items.length >= 10 };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 15000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return doc;
    },

    genresOf(filters) {
      const raw = filters && filters.genre;
      return (Array.isArray(raw) ? raw : raw ? [raw] : []).filter((g) => GENRES.includes(g));
    },

    /** The site lists one genre at a time, so several tags are intersected here over each tag's newest pages. */
    async intersect(genres, n) {
      const key = [...genres].sort().join('|');
      let all = cache.get(key);
      if (!all) {
        const firsts = [];
        for (const g of genres) {
          const first = this.parseList(await this.page(`/genre/${encodeURIComponent(g)}/?page=1`), 1);
          firsts.push({ g, first, total: Math.min(first.totalPages || 1, MAXPAGES) });
        }
        const lists = [];
        for (const f of firsts) {
          const items = [...f.first.items];
          for (let from = 2; from <= f.total; from += 5) {
            const batch = [];
            for (let i = from; i < from + 5 && i <= f.total; i++) batch.push(this.page(`/genre/${encodeURIComponent(f.g)}/?page=${i}`).then((d) => this.parseList(d, i).items));
            for (const part of await Promise.all(batch)) items.push(...part);
          }
          lists.push({ total: f.first.totalPages || 1, items });
        }
        lists.sort((a, b) => a.total - b.total);
        const others = lists.slice(1).map((l) => new Set(l.items.map((x) => x.id)));
        all = lists[0].items.filter((x) => others.every((set) => set.has(x.id)));
        cache.set(key, all);
      }
      const from = (n - 1) * PER;
      return { items: all.slice(from, from + PER), page: n, hasNext: from + PER < all.length };
    },

    async feed(key, { page = 1, options } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      const genres = this.genresOf(options);
      if (genres.length > 1) return this.intersect(genres, n);
      if (genres.length === 1) return this.parseList(await this.page(`/genre/${encodeURIComponent(genres[0])}/?page=${n}`), n);
      return this.parseList(await this.page(`/?page=${n}`), n);
    },

    async search({ keyword = '', page = 1, filters } = {}) {
      const query = String(keyword).trim();
      const n = Math.max(1, Math.floor(Number(page) || 1));
      if (!query) return this.feed('latest', { page: n, options: filters });
      const m = /^(tag|genre|artist|character|category|language):(.+)$/i.exec(query);
      if (m) {
        const kind = m[1].toLowerCase() === 'tag' ? 'genre' : m[1].toLowerCase();
        const name = m[2].trim().replace(/^"(.*)"$/, '$1');
        if (!name) return { items: [], page: n, hasNext: false };
        return this.parseList(await this.page(`/${kind}/${encodeURIComponent(decode(name))}/?page=${n}`), n);
      }
      return this.parseList(await this.page(`/search/?keyword=${encodeURIComponent(query)}&page=${n}`), n);
    },

    async detail(value) {
      const id = idOf(value);
      const doc = await this.page(`/${id}/`);
      const og = doc.querySelector('meta[property="og:title"]')?.getAttribute('content') || '';
      const title = (og || text(doc.querySelector('title'))).replace(/\s*[|\-–—]\s*(?:MIKU|อ่านโดจิน|Miku)[^]*$/i, '').trim();
      if (!title) throw missing();
      const groups = new Map();
      const scope = doc.querySelector('.sr-card-body') || doc;
      for (const a of scope.querySelectorAll('a[href]')) {
        const s = segs(a.getAttribute('href'));
        if (s.length !== 2 || !NAMESPACES[s[0]]) continue;
        const name = text(a);
        if (!name) continue;
        if (!groups.has(s[0])) groups.set(s[0], []);
        const list = groups.get(s[0]);
        if (!list.some((t) => t.name === name)) list.push({ name, keyword: `${s[0]}:${decode(s[1])}` });
      }
      const chapters = [];
      const seen = new Set();
      for (const a of doc.querySelectorAll('a[href]')) {
        const s = segs(a.getAttribute('href'));
        if (s.length !== 2 || s[0] !== id || !EP.test(s[1]) || seen.has(s[1])) continue;
        seen.add(s[1]);
        chapters.push({ id: s[1], title: text(a) || s[1] });
      }
      if (!chapters.length) chapters.push({ id: 'ep-1', title });
      chapters.sort((a, b) => Number(a.id.slice(3)) - Number(b.id.slice(3)));
      const cover = doc.querySelector('img[src*="/uploads/thumbnail/"], img[data-src*="/uploads/thumbnail/"]');
      return {
        id, title, url: `${ORIGIN}/${id}/`,
        cover: absolute(cover?.getAttribute('data-src') || cover?.getAttribute('src')),
        mediaKind: 'comic', language: 'thai',
        authors: (groups.get('artist') || []).map((t) => t.name),
        description: '',
        tags: [...groups].map(([ns, tags]) => ({ namespace: ns, label: NAMESPACES[ns], tags })),
        chapters: chapters.length > 1 ? chapters : null,
        singleChapterId: chapters.length === 1 ? chapters[0].id : null,
      };
    },

    async chapter(workId, chapterId) {
      const id = idOf(workId);
      const ep = String(chapterId || '');
      if (!EP.test(ep)) throw missing();
      const collect = (doc, selector) => {
        const urls = [];
        for (const img of doc.querySelectorAll(selector)) {
          const url = absolute(img.getAttribute('data-src') || img.getAttribute('src'));
          if (url && !urls.includes(url)) urls.push(url);
        }
        return urls;
      };
      let urls = collect(await this.page(`/${id}/${ep}/`), 'img.page-img');
      // Older single-episode works answer /ep-1/ with an empty reader; their pages sit on the work page itself.
      if (!urls.length && ep === 'ep-1') {
        urls = collect(await this.page(`/${id}/`), '.manga-content img').filter((u) => /\/uploads\//.test(u) && !/\/uploads\/thumbnail\//.test(u));
      }
      if (!urls.length) throw bad();
      return { pages: urls.map((url) => ({ url, headers: { Referer: ORIGIN + '/' } })) };
    },
  });
})();
