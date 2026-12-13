/* Neko Hentai (neko-hentai.net) — Thai-translated doujin, custom layout.
 * Confirmed on the live site: list cards (.item-grid), ?page=N paging, /genre/<tag>/ and /category/<name>/,
 * detail page (h1, a.post-tag, episode links /<id>-<hash>/ep-N/), reader images (data-src under /uploads/.../e-N/).
 * NOT confirmed: the search result markup (a test keyword returned no result cards), so search is best-effort. */
(function () {
  const ORIGIN = 'https://neko-hentai.net';
  const ID = /^\d{1,9}-[0-9a-f]{12}$/;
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
    try { const u = new URL(href, ORIGIN); return u.hostname.replace(/^www\./, '') === 'neko-hentai.net' ? u.pathname.split('/').filter(Boolean) : []; } catch (_) { return []; }
  };
  const workId = (href) => { const s = segs(href); return s.length === 1 && ID.test(s[0]) ? s[0] : ''; };
  const decode = (s) => { try { return decodeURIComponent(s); } catch (_) { return s; } };
  const bgUrl = (el) => {
    const m = /url\(\s*['"]?([^'")]+)['"]?\s*\)/.exec(el?.getAttribute('style') || '');
    return m ? absolute(m[1]) : '';
  };
  const TAGS = '22|Ahegao;74|Anal;744|Anthology;582|BBW;355|Big ass;159|Big breasts;272|Big penis;250|Bikini;152|Blackmail;7|Blowjob;142|Bondage;151|Bunny girl;199|Catgirl;39|Cheating;323|Chikan;190|Color;207|Condom;666|Cosplay;322|Cowgirl;180|Creampie;155|Crossdressing;192|Cunnilingus;290|Dark skin;115|Daughter;304|DILF;63|Double penetration;293|Drugs;381|Elf;153|Exhibitionism;233|Facial;287|Females only;224|Femdom;163|Footjob;570|Full color;24|Futanari;148|Glasses;263|Gloves;202|Group;356|Gyaru;164|Handjob;215|Harem;720|Idol;11|Impregnation;285|Incest;12|Kemonomimi;289|Kissing;268|Lactation;329|Lolicon;170|Maid;273|Males only;149|MILF;173|Mind control;203|Monster girl;441|Mother;238|Nakadashi;292|Netorare;40|NTR;618|Nurse;660|Office lady;346|Oppai loli;156|Paizuri;278|Pantyhose;145|Pregnant;326|Rape;144|Schoolgirl uniform;165|Sex toys;307|Shotacon;286|Sister;366|Sleeping;141|Small breasts;251|Sole female;252|Sole male;211|Stockings;330|Swimsuit;357|Tanlines;249|Teacher;267|Tentacles;481|Time stop;154|Tomboy;196|Tsundere;288|Twins;245|Twintails;671|Ugly bastard;30|Uncensored;764|Uncle;246|Vanilla;332|Virginity;232|X-ray;175|Yandere;6|Yaoi;218|Yuri;575|Zombie'.split(';').map((x) => { const i = x.indexOf('|'); return { value: x.slice(0, i), label: x.slice(i + 1) }; });
  const FILTERS = [{ key: 'tags', label: 'แท็ก (เลือกได้หลายอัน)', type: 'multi', values: TAGS }];
  const tagsOf = (o) => (Array.isArray(o && o.tags) ? o.tags : o && o.tags ? [o.tags] : []).filter((v) => TAGS.some((t) => t.value === String(v)));
  const filterPath = (tags, n) => '/filter/?' + tags.map((t, i) => `filter%5B${i}%5D=${t}`).join('&') + (n > 1 ? `&page=${n}` : '');
  const NAMESPACES = { genre: 'ประเภท', artist: 'ศิลปิน', category: 'หมวดหมู่', year: 'ปี' };

  Park.register({
    key: 'nekohentai', name: 'Neko Hentai', version: '0.1.0', minAppVersion: '0.9.2',
    type: 'comic', category: 'doujin', color: '#F59E0B',
    description: 'โดจินแปลไทย (neko-hentai.net)',
    homepage: ORIGIN, language: 'th',
    domains: ['neko-hentai.net'],
    linkPatterns: ['https?://(?:www\\.)?neko-hentai\\.net/(\\d{1,9}-[0-9a-f]{12})'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'auto' },
    defaultFeed: 'latest',
    feeds: [
      { key: 'latest', label: 'ล่าสุด', options: FILTERS },
      { key: 'doujinshi', label: 'โดจินชิ', options: FILTERS },
      { key: 'manga', label: 'มังงะ', options: FILTERS },
    ],
    searchFilters: FILTERS,
    searchHint: 'ค้นหาจากชื่อเรื่อง หรือพิมพ์ tag:ชื่อแท็ก / artist:ชื่อศิลปิน',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      for (const card of doc.querySelectorAll('.item-grid')) {
        const a = card.querySelector('a[href]');
        const id = workId(a?.getAttribute('href') || '');
        if (!id || seen.has(id)) continue;
        seen.add(id);
        items.push({
          id, title: text(card.querySelector('.title')) || text(a),
          cover: bgUrl(card.querySelector('.poster')) || absolute(card.querySelector('img')?.getAttribute('data-src') || card.querySelector('img')?.getAttribute('src')),
          mediaKind: 'comic', language: 'thai',
        });
      }
      const hasNext = [...doc.querySelectorAll('a')].some((a) => /^(?:Next|ถัดไป)/i.test(text(a)) && /[?&]page=\d+/.test(a.getAttribute('href') || '') && !/page=0\b/.test(a.getAttribute('href') || ''));
      return { items, page, hasNext: items.length > 0 && hasNext };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 15000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return { doc, html };
    },

    async feed(key, { page = 1, options } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      const tags = tagsOf(options);
      if (tags.length) return this.parseList((await this.page(filterPath(tags, n))).doc, n);
      const base = key === 'doujinshi' ? '/category/doujinshi/' : key === 'manga' ? '/category/manga/' : '/';
      return this.parseList((await this.page(`${base}?page=${n}`)).doc, n);
    },

    async search({ keyword = '', page = 1, filters } = {}) {
      const query = String(keyword).trim();
      const n = Math.max(1, Math.floor(Number(page) || 1));
      if (!query) return this.feed('latest', { page: n, options: filters });
      const m = /^(tag|genre|artist|category):(.+)$/i.exec(query);
      if (m) {
        const kind = m[1].toLowerCase() === 'tag' ? 'genre' : m[1].toLowerCase();
        const name = m[2].trim().replace(/^"(.*)"$/, '$1');
        if (!name) return { items: [], page: n, hasNext: false };
        return this.parseList((await this.page(`/${kind}/${encodeURIComponent(decode(name))}/?page=${n}`)).doc, n);
      }
      return this.parseList((await this.page(`/search/?s=${encodeURIComponent(query)}&page=${n}`)).doc, n);
    },

    async detail(value) {
      const id = idOf(value);
      const { doc } = await this.page(`/${id}/`);
      const heading = doc.querySelector('h1');
      if (!heading) throw missing();
      const groups = new Map();
      for (const a of doc.querySelectorAll('a.post-tag[href]')) {
        const s = segs(a.getAttribute('href'));
        const ns = NAMESPACES[s[0]] ? s[0] : '';
        const name = text(a);
        if (!ns || !name) continue;
        if (!groups.has(ns)) groups.set(ns, []);
        groups.get(ns).push({ name, keyword: `${ns}:${decode(s[1] || name)}` });
      }
      const chapters = [];
      const seen = new Set();
      for (const a of doc.querySelectorAll('a[href]')) {
        const s = segs(a.getAttribute('href'));
        if (s.length !== 2 || s[0] !== id || !EP.test(s[1]) || seen.has(s[1])) continue;
        seen.add(s[1]);
        chapters.push({ id: s[1], title: text(a) || s[1] });
      }
      if (!chapters.length) chapters.push({ id: 'ep-1', title: text(heading) });
      chapters.sort((a, b) => Number(a.id.slice(3)) - Number(b.id.slice(3)));
      const cover = doc.querySelector('.col-md-3 img.img-thumbnail, img.img-thumbnail');
      return {
        id, title: text(heading), url: `${ORIGIN}/${id}/`,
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
      const { doc } = await this.page(`/${id}/${ep}/`);
      const urls = [];
      for (const img of doc.querySelectorAll('img')) {
        const url = absolute(img.getAttribute('data-src') || img.getAttribute('src'));
        // Page images sit under /uploads/<group>/<..>/e-<n>/ ; avatars, logos and trackers do not.
        if (url && /\/uploads\/.+\/e-\d+\//.test(url) && !urls.includes(url)) urls.push(url);
      }
      if (!urls.length) throw bad();
      return { pages: urls.map((url) => ({ url, headers: { Referer: ORIGIN + '/' } })) };
    },
  });
})();
