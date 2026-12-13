/* MangaDex (mangadex.org) — public REST API https://api.mangadex.org (documented at api.mangadex.org/docs).
 * Written from the public documentation; the site's bot check blocked live inspection, so NOT run yet. */
(function () {
  const API = 'https://api.mangadex.org';
  const HOME = 'https://mangadex.org';
  const SIZE = 20;
  const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');
  const uuid = (v) => { const s = String(v ?? ''); if (!UUID.test(s)) throw missing(); return s.toLowerCase(); };
  const page = (v) => Math.max(1, Math.floor(Number(v) || 1));
  const LANGS = [
    { value: 'en', label: 'English' }, { value: 'th', label: 'ไทย' }, { value: 'ja', label: '日本語' },
    { value: 'zh', label: '中文 (简)' }, { value: 'zh-hk', label: '中文 (繁)' }, { value: 'ko', label: '한국어' },
    { value: 'id', label: 'Indonesia' }, { value: 'vi', label: 'Tiếng Việt' }, { value: 'es', label: 'Español' },
    { value: 'pt-br', label: 'Português (BR)' }, { value: 'fr', label: 'Français' }, { value: 'ru', label: 'Русский' },
  ];
  const RATINGS = ['safe', 'suggestive', 'erotica'];
  const FILTERS = [
    { key: 'lang', label: 'ภาษาที่แปล', type: 'select', default: 'en', values: LANGS },
    {
      key: 'sort', label: 'เรียงตาม', type: 'select', default: 'followedCount',
      values: [
        { value: 'followedCount', label: 'ยอดติดตาม' }, { value: 'latestUploadedChapter', label: 'อัปเดตล่าสุด' },
        { value: 'createdAt', label: 'เรื่องใหม่' }, { value: 'rating', label: 'คะแนน' },
      ],
    },
    {
      key: 'demographic', label: 'กลุ่มผู้อ่าน', type: 'select', default: '',
      values: [{ value: '', label: 'ทั้งหมด' }, { value: 'shounen', label: 'Shounen' }, { value: 'shoujo', label: 'Shoujo' }, { value: 'seinen', label: 'Seinen' }, { value: 'josei', label: 'Josei' }],
    },
    {
      key: 'status', label: 'สถานะ', type: 'select', default: '',
      values: [{ value: '', label: 'ทั้งหมด' }, { value: 'ongoing', label: 'กำลังออก' }, { value: 'completed', label: 'จบแล้ว' }, { value: 'hiatus', label: 'พักการแปล' }],
    },
  ];
  const known = (list, v, d) => (list.some((x) => x.value === v) ? v : d);
  const norm = (f) => ({
    lang: known(LANGS, f && f.lang, 'en'),
    sort: known(FILTERS[1].values, f && f.sort, 'followedCount'),
    demographic: known(FILTERS[2].values, (f && f.demographic) || '', ''),
    status: known(FILTERS[3].values, (f && f.status) || '', ''),
  });
  const title = (t) => {
    if (!t || typeof t !== 'object') return '';
    return String(t.en || t['ja-ro'] || t.ja || Object.values(t)[0] || '');
  };
  const rel = (m, type) => (m.relationships || []).filter((r) => r.type === type);
  const coverOf = (m) => {
    const c = rel(m, 'cover_art')[0];
    const file = c && c.attributes && c.attributes.fileName;
    return file ? `https://uploads.mangadex.org/covers/${m.id}/${file}.512.jpg` : '';
  };
  const ratingQuery = RATINGS.map((r) => `contentRating[]=${r}`).join('&');
  const q = (v) => encodeURIComponent(v);

  Park.register({
    key: 'mangadex', name: 'MangaDex', version: '0.0.2', minAppVersion: '0.9.2',
    type: 'comic', category: 'other', color: '#FF6740',
    description: 'มังงะหลายภาษา (mangadex.org)',
    homepage: HOME, language: 'en',
    domains: ['mangadex.org'],
    network: { mode: 'browser', origin: 'https://mangadex.org', vpnHint: true },
    linkPatterns: ['https?://(?:www\\.)?mangadex\\.org/title/([0-9a-f-]{36})'],
    defaultFeed: 'popular',
    feeds: [
      { key: 'popular', label: 'ยอดนิยม', options: FILTERS },
      { key: 'latest', label: 'อัปเดตล่าสุด', options: FILTERS },
      { key: 'new', label: 'เรื่องใหม่', options: FILTERS },
    ],
    searchFilters: FILTERS,
    searchHint: 'ค้นหาจากชื่อเรื่อง',

    async list(f, n, keyword, sortOverride) {
      const o = norm(f);
      const sort = sortOverride || o.sort;
      const order = sort === 'rating' ? 'order[rating]=desc' : `order[${sort}]=desc`;
      let url = `${API}/manga?limit=${SIZE}&offset=${(n - 1) * SIZE}&includes[]=cover_art&${ratingQuery}`
        + `&availableTranslatedLanguage[]=${q(o.lang)}&hasAvailableChapters=true&${order}`;
      if (keyword) url += `&title=${q(keyword)}`;
      if (o.demographic) url += `&publicationDemographic[]=${o.demographic}`;
      if (o.status) url += `&status[]=${o.status}`;
      const data = await this.http.json(url, { timeout: 20000 });
      const rows = Array.isArray(data.data) ? data.data : [];
      const items = rows.map((m) => ({
        id: m.id, title: title(m.attributes && m.attributes.title) || m.id, cover: coverOf(m),
        mediaKind: 'comic', language: o.lang,
      }));
      const total = Number(data.total) || 0;
      return { items, page: n, hasNext: n * SIZE < total && rows.length > 0 };
    },

    async feed(key, { page: p = 1, options } = {}) {
      const sort = key === 'latest' ? 'latestUploadedChapter' : key === 'new' ? 'createdAt' : 'followedCount';
      return this.list(options, page(p), '', sort);
    },

    async search({ keyword = '', page: p = 1, filters } = {}) {
      const kw = String(keyword).trim();
      return this.list(filters, page(p), kw, kw ? 'relevance' : null);
    },

    async detail(value) {
      const id = uuid(value);
      const res = await this.http.json(`${API}/manga/${id}?includes[]=cover_art&includes[]=author&includes[]=artist`, { timeout: 20000 });
      const m = res.data;
      if (!m || !m.attributes) throw missing();
      const a = m.attributes;
      const lang = known(LANGS, (a.availableTranslatedLanguages || [])[0], 'en');
      const chapters = await this.chapters(id, a.availableTranslatedLanguages || []);
      const desc = a.description || {};
      const names = (type) => {
        const out = [];
        for (const r of rel(m, type)) {
          const n = r.attributes && r.attributes.name;
          if (n && !out.some((t) => t.name === n)) out.push({ name: String(n), keyword: String(n) });
        }
        return out;
      };
      const people = [...names('author'), ...names('artist').filter((t) => !names('author').some((x) => x.name === t.name))];
      const genres = (a.tags || []).map((t) => String((t.attributes && t.attributes.name && t.attributes.name.en) || '')).filter(Boolean).map((name) => ({ name }));
      return {
        id, title: title(a.title) || id, url: `${HOME}/title/${id}`, cover: coverOf(m),
        mediaKind: 'comic', language: lang,
        description: String(desc.en || desc.th || Object.values(desc)[0] || '').trim(),
        tags: [
          ...(people.length ? [{ namespace: 'author', label: 'ผู้แต่ง', tags: people }] : []),
          ...(genres.length ? [{ namespace: 'genre', label: 'หมวด', tags: genres }] : []),
        ],
        chapters: chapters.length ? chapters : null,
      };
    },

    /** Chapters of every language the work has, oldest first; the language is in the title. */
    async chapters(id, langs) {
      const wanted = langs.length ? langs : ['en'];
      const out = [];
      for (let offset = 0; offset < 3000; offset += 500) {
        const url = `${API}/manga/${id}/feed?limit=500&offset=${offset}&${ratingQuery}&includeExternalUrl=0`
          + wanted.map((l) => `&translatedLanguage[]=${q(l)}`).join('')
          + '&order[volume]=asc&order[chapter]=asc';
        const data = await this.http.json(url, { timeout: 20000 });
        const rows = Array.isArray(data.data) ? data.data : [];
        for (const c of rows) {
          const a = c.attributes || {};
          if (a.externalUrl || !(a.pages > 0)) continue;
          const no = a.chapter ? `ตอนที่ ${a.chapter}` : 'Oneshot';
          const vol = a.volume ? `เล่ม ${a.volume} ` : '';
          out.push({ id: c.id, title: `${vol}${no}${a.title ? ' ' + a.title : ''}${wanted.length > 1 ? ' [' + (a.translatedLanguage || '') + ']' : ''}`.trim() });
        }
        if (rows.length < 500) break;
      }
      return out;
    },

    async chapter(workId, chapterId) {
      const cid = uuid(chapterId);
      const data = await this.http.json(`${API}/at-home/server/${cid}`, { timeout: 20000 });
      const base = String(data.baseUrl || '');
      const ch = data.chapter || {};
      if (!/^https:\/\//.test(base) || !ch.hash || !Array.isArray(ch.data) || !ch.data.length) throw bad();
      return { pages: ch.data.map((f) => ({ url: `${base}/data/${ch.hash}/${f}` })) };
    },
  });
})();
