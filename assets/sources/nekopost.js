/* Nekopost (nekopost.net) — Thai manga. Checked on the live site 2026-12-13:
 * POST /api/project/latest {type:'m',paging}, POST /api/project/search {projectType:'m',keyword,status:0,paging},
 * POST /api/project/detail2 {pid}, POST /api/handler/cinfo {p,c} (answer is CryptoJS passphrase AES, "Salted__"),
 * page images https://www.osemocphoto.com/collectManga/<pid>/<chapterId>/<name>. NOT run inside the app yet. */
(function () {
  const ORIGIN = 'https://www.nekopost.net';
  const IMG = 'https://www.osemocphoto.com/collectManga/';
  const PASS = 'AeyTest';
  const SIZE = 20;
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');
  const num = (v) => { const s = String(v ?? ''); if (!/^\d{1,12}$/.test(s)) throw missing(); return s; };
  const page = (v) => Math.max(1, Math.floor(Number(v) || 1));

  // ---- minimal MD5 / AES-256-CBC decrypt over byte arrays (the response is CryptoJS passphrase format) ----
  const md5 = (bytes) => {
    const K = [], S = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];
    for (let i = 0; i < 64; i++) K[i] = Math.floor(Math.abs(Math.sin(i + 1)) * 4294967296) >>> 0;
    const n = bytes.length, total = (((n + 8) >> 6) + 1) << 6, m = new Uint8Array(total);
    m.set(bytes); m[n] = 0x80;
    const bits = n * 8;
    for (let i = 0; i < 4; i++) m[total - 8 + i] = (bits >>> (8 * i)) & 255;
    m[total - 4] = Math.floor(bits / 4294967296) & 255;
    let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
    for (let o = 0; o < total; o += 64) {
      const M = [];
      for (let i = 0; i < 16; i++) M[i] = m[o + 4 * i] | (m[o + 4 * i + 1] << 8) | (m[o + 4 * i + 2] << 16) | (m[o + 4 * i + 3] << 24);
      let A = a0, B = b0, C = c0, D = d0;
      for (let i = 0; i < 64; i++) {
        let F, g;
        if (i < 16) { F = (B & C) | (~B & D); g = i; }
        else if (i < 32) { F = (D & B) | (~D & C); g = (5 * i + 1) % 16; }
        else if (i < 48) { F = B ^ C ^ D; g = (3 * i + 5) % 16; }
        else { F = C ^ (B | ~D); g = (7 * i) % 16; }
        F = (F + A + K[i] + M[g]) | 0;
        A = D; D = C; C = B;
        const s = S[(i >> 4) * 4 + (i % 4)];
        B = (B + ((F << s) | (F >>> (32 - s)))) | 0;
      }
      a0 = (a0 + A) | 0; b0 = (b0 + B) | 0; c0 = (c0 + C) | 0; d0 = (d0 + D) | 0;
    }
    const out = new Uint8Array(16);
    [a0, b0, c0, d0].forEach((v, i) => { for (let j = 0; j < 4; j++) out[i * 4 + j] = (v >>> (8 * j)) & 255; });
    return out;
  };
  const SBOX = new Uint8Array(256), INV = new Uint8Array(256);
  (function () {
    let p = 1, q = 1;
    do {
      p = p ^ ((p << 1) & 255) ^ (p & 0x80 ? 0x1b : 0);
      q ^= q << 1; q ^= q << 2; q ^= q << 4; q &= 255; if (q & 0x80) q ^= 0x09;
      const x = q ^ ((q << 1) | (q >> 7)) ^ ((q << 2) | (q >> 6)) ^ ((q << 3) | (q >> 5)) ^ ((q << 4) | (q >> 4));
      SBOX[p] = (x ^ 0x63) & 255;
    } while (p !== 1);
    SBOX[0] = 0x63;
    for (let i = 0; i < 256; i++) INV[SBOX[i]] = i;
  })();
  const xt = (x) => ((x << 1) ^ (x & 0x80 ? 0x1b : 0)) & 255;
  const mul = (x, y) => { let r = 0; while (y) { if (y & 1) r ^= x; x = xt(x); y >>= 1; } return r; };
  const expand = (key) => {
    const nk = key.length / 4, rounds = nk + 6, w = [];
    for (let i = 0; i < nk; i++) w[i] = [key[4 * i], key[4 * i + 1], key[4 * i + 2], key[4 * i + 3]];
    let rc = 1;
    for (let i = nk; i < 4 * (rounds + 1); i++) {
      let t = w[i - 1].slice();
      if (i % nk === 0) { t = [SBOX[t[1]] ^ rc, SBOX[t[2]], SBOX[t[3]], SBOX[t[0]]]; rc = xt(rc); }
      else if (nk > 6 && i % nk === 4) t = t.map((b) => SBOX[b]);
      w[i] = w[i - nk].map((b, j) => b ^ t[j]);
    }
    return { w, rounds };
  };
  const decryptBlock = (blk, ks) => {
    const s = Array.from(blk);
    const add = (r) => { for (let c = 0; c < 4; c++) for (let j = 0; j < 4; j++) s[4 * c + j] ^= ks.w[4 * r + c][j]; };
    add(ks.rounds);
    for (let r = ks.rounds - 1; r >= 0; r--) {
      const t = s.slice();
      for (let c = 0; c < 4; c++) for (let j = 0; j < 4; j++) s[4 * ((c + j) % 4) + j] = t[4 * c + j]; // inverse shift rows
      for (let i = 0; i < 16; i++) s[i] = INV[s[i]];
      add(r);
      if (r > 0) {
        for (let c = 0; c < 4; c++) {
          const a = s.slice(4 * c, 4 * c + 4);
          s[4 * c] = mul(a[0], 14) ^ mul(a[1], 11) ^ mul(a[2], 13) ^ mul(a[3], 9);
          s[4 * c + 1] = mul(a[0], 9) ^ mul(a[1], 14) ^ mul(a[2], 11) ^ mul(a[3], 13);
          s[4 * c + 2] = mul(a[0], 13) ^ mul(a[1], 9) ^ mul(a[2], 14) ^ mul(a[3], 11);
          s[4 * c + 3] = mul(a[0], 11) ^ mul(a[1], 13) ^ mul(a[2], 9) ^ mul(a[3], 14);
        }
      }
    }
    return s;
  };
  const b64 = (str) => {
    const T = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    const clean = str.replace(/[^A-Za-z0-9+/]/g, '');
    const out = [];
    let buf = 0, bits = 0;
    for (const ch of clean) { buf = (buf << 6) | T.indexOf(ch); bits += 6; if (bits >= 8) { bits -= 8; out.push((buf >> bits) & 255); buf &= (1 << bits) - 1; } }
    return Uint8Array.from(out);
  };
  const utf8 = (bytes) => {
    let out = '';
    for (let i = 0; i < bytes.length;) {
      const c = bytes[i++];
      if (c < 0x80) out += String.fromCharCode(c);
      else if (c < 0xe0) out += String.fromCharCode(((c & 31) << 6) | (bytes[i++] & 63));
      else if (c < 0xf0) { out += String.fromCharCode(((c & 15) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63)); }
      else { const cp = (((c & 7) << 18) | ((bytes[i++] & 63) << 12) | ((bytes[i++] & 63) << 6) | (bytes[i++] & 63)) - 0x10000; out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 1023)); }
    }
    return out;
  };
  const decryptSalted = (b64text, pass) => {
    const raw = b64(b64text);
    if (raw.length < 32 || utf8(raw.slice(0, 8)) !== 'Salted__') throw bad();
    const salt = raw.slice(8, 16), data = raw.slice(16);
    const pw = Uint8Array.from(Array.from(pass).map((c) => c.charCodeAt(0)));
    const keyiv = [];
    let prev = new Uint8Array(0);
    while (keyiv.length < 48) {
      const inp = new Uint8Array(prev.length + pw.length + salt.length);
      inp.set(prev); inp.set(pw, prev.length); inp.set(salt, prev.length + pw.length);
      prev = md5(inp);
      keyiv.push(...prev);
    }
    const ks = expand(Uint8Array.from(keyiv.slice(0, 32)));
    let iv = keyiv.slice(32, 48);
    const out = [];
    for (let o = 0; o + 16 <= data.length; o += 16) {
      const blk = data.slice(o, o + 16);
      const d = decryptBlock(blk, ks);
      for (let i = 0; i < 16; i++) out.push(d[i] ^ iv[i]);
      iv = Array.from(blk);
    }
    const pad = out[out.length - 1];
    if (!pad || pad > 16) throw bad();
    return utf8(Uint8Array.from(out.slice(0, out.length - pad)));
  };

  const GENRES = [
    ['action', 'Action'], ['adventure', 'Adventure'], ['comedy', 'Comedy'], ['drama', 'Drama'],
    ['fantasy', 'Fantasy'], ['gender_blender', 'Gender Bender'], ['gourmet', 'Gourmet'], ['harem', 'Harem'],
    ['horror', 'Horror'], ['isekai', 'Isekai'], ['mystery', 'Mystery'], ['reincarnate', 'Reincarnate'],
    ['romance', 'Romance'], ['sci_fi', 'Sci-Fi'], ['school_life', 'School Life'], ['second_life', 'Second Life'],
    ['seinen', 'Seinen'], ['shoujo', 'Shoujo'], ['shounen', 'Shounen'], ['slice_of_life', 'Slice of Life'],
    ['sport', 'Sport'], ['trap', 'Trap'], ['yaoi', 'Yaoi (วาย)'], ['yuri', 'Yuri'],
  ];
  const TYPES = [
    { value: 'all', label: 'ทั้งหมด' },
    { value: 'm', label: 'มังงะ' },
    { value: 'c', label: 'คอมมิค / เว็บตูน' },
    { value: 'n', label: 'นิยาย' },
    { value: 'f', label: 'นิยายต้นฉบับ' },
  ];
  const STATUSES = [
    { value: '0', label: 'ทั้งหมด' }, { value: '1', label: 'กำลังออก' }, { value: '2', label: 'จบแล้ว' },
  ];
  const SPECIAL = [
    { value: 'm', label: 'Mature' }, { value: 'i', label: 'Intense' }, { value: 'v', label: 'Violent' },
    { value: 'g', label: 'Glue' }, { value: 'r', label: 'Religion' },
  ];
  const AIS = [
    { value: '', label: 'ทั้งหมด' }, { value: 'ai', label: 'ใช้ AI' }, { value: 'non_ai', label: 'ยังไม่มีผลตรวจ' },
  ];
  const ORDERS = [
    { value: 'updateDate', label: 'อัปเดตล่าสุด' }, { value: 'createDesc', label: 'มาใหม่' }, { value: 'random', label: 'สุ่ม' },
  ];
  const FILTERS = [
    { key: 'type', label: 'ประเภท', type: 'select', default: 'all', values: TYPES },
    { key: 'status', label: 'สถานะ', type: 'select', default: '0', values: STATUSES },
    { key: 'order', label: 'เรียงตาม', type: 'select', default: 'updateDate', values: ORDERS },
    { key: 'ai', label: 'ผลตรวจ AI', type: 'select', default: '', values: AIS },
    { key: 'special', label: 'แท็กเนื้อหา', type: 'multi', values: SPECIAL },
    { key: 'genre', label: 'แท็ก / หมวดหมู่', type: 'multi', values: GENRES.map(([value, label]) => ({ value, label })) },
  ];
  const oneOf = (list, v, d) => (list.some((x) => x.value === String(v ?? '')) ? String(v) : d);
  const many = (list, v) => {
    const known = new Set(list.map((x) => x.value));
    return (Array.isArray(v) ? v : v ? [v] : []).map(String).filter((g) => known.has(g));
  };
  const pick = (opts) => {
    const o = opts || {};
    return {
      type: oneOf(TYPES, o.type, 'all'),
      status: Number(oneOf(STATUSES, o.status, '0')),
      order: oneOf(ORDERS, o.order, 'updateDate'),
      ai: oneOf(AIS, o.ai, ''),
      special: many(SPECIAL, o.special),
      genre: many(GENRES.map(([value]) => ({ value })), o.genre),
    };
  };
  const isNovelType = (t) => t === 'n' || t === 'f';
  const kindOf = (t) => (isNovelType(t) ? 'novel' : 'comic');
  const cover = (pid, ver) => `${IMG}${pid}/${pid}_cover.jpg${Number(ver) > 0 ? '?ver=' + Number(ver) : ''}`;
  const headers = { Referer: ORIGIN + '/', Origin: ORIGIN };

  Park.register({
    key: 'nekopost', name: 'Nekopost', version: '0.0.6', minAppVersion: '0.9.2',
    type: 'comic', category: 'other', color: '#F59E0B',
    description: 'มังงะ คอมมิค นิยายแปลไทย (nekopost.net)',
    homepage: ORIGIN, language: 'th',
    domains: ['nekopost.net', 'www.nekopost.net', 'osemocphoto.com', 'www.osemocphoto.com', 'fs.osemocphoto.com'],
    linkPatterns: ['https?://(?:www\\.)?nekopost\\.net/(?:manga|comic|novel)/(\\d+)'],
    imageHeaders: { Referer: ORIGIN + '/' },
    defaultFeed: 'latest',
    feeds: [
      { key: 'latest', label: 'อัปเดตล่าสุด', options: FILTERS },
      { key: 'random', label: 'สุ่มเรื่อง', options: FILTERS },
      { key: 'browse', label: 'เลือกตามหมวด', options: FILTERS },
    ],
    searchFilters: FILTERS,
    searchHint: 'ค้นหาจากชื่อเรื่อง ผู้แต่ง หรือกลุ่มแปล',

    async post(path, json) {
      const res = await this.http.request({ url: ORIGIN + path, method: 'POST', json, headers, timeout: 20000 });
      if (!res.ok) throw bad();
      return res;
    },

    async feed(key, { page: p = 1, options } = {}) {
      const f = pick(options);
      if (key === 'random') f.order = 'random';
      return this.search({ keyword: '', page: p, filters: f, order: f.order });
    },

    async search({ keyword = '', page: p = 1, filters, order } = {}) {
      const n = page(p);
      const f = pick(filters);
      const body = {
        keyword: String(keyword).trim(), genre: f.genre, projectType: f.type === 'all' ? '' : f.type,
        status: f.status, specialType: f.special, orderBy: order || f.order, aiFlag: f.ai, aiLevel: [],
        paging: { pageNo: n, pageSize: SIZE },
      };
      const res = await this.post('/api/project/search', body);
      const rows = (res.json() || {}).listProject || [];
      const seen = new Set();
      const items = [];
      for (const r of rows) {
        const id = String(r.pid ?? '');
        if (!/^\d+$/.test(id) || seen.has(id)) continue;
        seen.add(id);
        const kind = kindOf(r.projectType);
        items.push({
          id, title: String(r.projectName || id), cover: cover(id, r.coverVersion),
          mediaKind: kind, language: 'thai',
        });
      }
      return { items, page: n, hasNext: rows.length >= SIZE };
    },

    async detail(value) {
      const id = num(value);
      const res = await this.post('/api/project/detail2', { pid: Number(id) });
      const info = (res.json() || {}).projectInfo;
      const proj = info && info.Project;
      if (!proj || !proj.projectName) throw missing();
      const list = Array.isArray(info.ListChapter) ? info.ListChapter : [];
      const chapters = list
        .filter((c) => c && c.ChapterID && (c.Status === undefined || c.Status === 1))
        .map((c) => ({ id: String(c.ChapterID), title: `ตอนที่ ${c.ChapterNo}${c.ChapterName ? ' ' + c.ChapterName : ''}`.trim() }))
        .reverse();
      const groups = [];
      for (const name of [proj.editorName, ...list.map((c) => c && c.ProviderName)]) {
        const g = String(name || '').trim();
        if (g && !groups.some((t) => t.name === g)) groups.push({ name: g, keyword: g });
      }
      const people = [];
      for (const [label, name] of [['ผู้แต่ง', proj.authorName], ['ผู้วาด', proj.artistName]]) {
        if (name && !people.some((t) => t.name === name)) people.push({ name: String(name) });
      }
      return {
        id, title: String(proj.projectName), url: `${ORIGIN}/${{ c: 'comic', n: 'novel', f: 'novel' }[proj.projectType] || 'manga'}/${id}`,
        cover: cover(id, proj.coverVersion), mediaKind: kindOf(proj.projectType), language: 'thai',
        description: String(proj.info || '').trim(),
        tags: [
          ...(people.length ? [{ namespace: 'author', label: 'ผู้แต่ง', tags: people }] : []),
          ...(groups.length ? [{ namespace: 'group', label: 'กลุ่มแปล', tags: groups }] : []),
        ],
        chapters: chapters.length ? chapters : null,
      };
    },

    async cinfo(workId, chapterId) {
      const pid = num(workId), cid = num(chapterId);
      const res = await this.http.request({
        url: ORIGIN + '/api/handler/cinfo', method: 'POST', json: { p: Number(pid), c: Number(cid) }, headers, timeout: 20000,
      });
      if (!res.ok) throw bad();
      try { return { pid, cid, data: JSON.parse(decryptSalted(String(res.body || '').trim(), PASS)) }; } catch (_) { throw bad(); }
    },

    async textChapter(workId, chapterId) {
      const { data } = await this.cinfo(workId, chapterId);
      const html = String(data.novelContent || '');
      if (!html.trim()) throw bad();
      const paragraphs = html
        .replace(/<\s*br\s*\/?>/gi, '\n')
        .split(/<\/(?:p|div|h[1-6]|li|blockquote)>/i)
        .flatMap((part) => Park.html.unescape(part.replace(/<[^>]*>/g, '').replace(/&nbsp;/g, ' ')).split(/\n+/))
        .map((t) => t.replace(/[\u00a0\u200b]/g, ' ').trim())
        .filter(Boolean);
      if (!paragraphs.length) throw bad();
      const no = String(data.chapterNo ?? '').trim();
      return { title: String(data.chapterName || (no ? `ตอนที่ ${no}` : '')), paragraphs };
    },

    async chapter(workId, chapterId) {
      const { pid, cid, data } = await this.cinfo(workId, chapterId);
      const items = Array.isArray(data.pageItem) ? data.pageItem.slice() : [];
      if (!items.length) throw bad();
      items.sort((a, b) => Number(a.pageNo) - Number(b.pageNo));
      const base = `${IMG}${pid}/${cid}/`;
      const pages = [];
      for (const it of items) {
        const name = String(it.pageName ?? it.fileName ?? '');
        if (!name) continue;
        const url = /^https:\/\//.test(name) ? name : base + name.replace(/^\/+/, '');
        pages.push({ url, headers: { Referer: ORIGIN + '/' } });
      }
      if (!pages.length) throw bad();
      return { pages };
    },
  });
})();
