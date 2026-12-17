/* X (Twitter) — browsing only. The app opens the real x.com page (siteBrowse) with this source's own session, so the
 * main account is used as a normal web visitor and this plugin never calls an X API. Downloading is done by the
 * separate "xdl" source (the test account): the page's download button hands the tweet id over to it.
 * The user logs in inside the opened X page; the app keeps that session in this source's cookie jar only. */
(function () {
  const ORIGIN = 'https://x.com';
  const TWEET = /^\d{5,25}$/;
  const USER = /^[A-Za-z0-9_]{1,15}$/;
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const SHORTCUTS = [
    { id: 'h~home', title: 'ไทม์ไลน์ของฉัน', subtitle: 'หน้าแรกของไอดีหลัก', path: '/home' },
    { id: 'h~explore', title: 'สำรวจ', subtitle: 'เรื่องที่กำลังมาแรง', path: '/explore' },
    { id: 'h~bookmarks', title: 'บุ๊กมาร์ก', subtitle: 'โพสต์ที่บันทึกไว้', path: '/i/bookmarks' },
    { id: 'h~lists', title: 'ลิสต์', subtitle: 'ลิสต์ของฉัน', path: '/i/lists' },
  ];
  const item = (id, title, subtitle) => ({ id, title, subtitle, cover: '', coverAspect: 1, mediaKind: 'video', language: '' });
  /** Maps an id to the X address that the app opens. */
  const urlOf = (value) => {
    const raw = String(value ?? '');
    if (TWEET.test(raw)) return { url: ORIGIN + '/i/status/' + raw, title: 'โพสต์ ' + raw };
    const m = /^([thsu])~(.{1,300})$/.exec(raw);
    if (!m) throw missing();
    if (m[1] === 'h') {
      const s = SHORTCUTS.find((x) => x.id === raw);
      if (!s) throw missing();
      return { url: ORIGIN + s.path, title: s.title };
    }
    if (m[1] === 't') {
      if (!TWEET.test(m[2])) throw missing();
      return { url: ORIGIN + '/i/status/' + m[2], title: 'โพสต์ ' + m[2] };
    }
    if (m[1] === 'u') {
      if (!USER.test(m[2])) throw missing();
      return { url: ORIGIN + '/' + m[2] + '/media', title: '@' + m[2] };
    }
    let q = '';
    try { q = decodeURIComponent(m[2]); } catch (_) { throw missing(); }
    if (!q.trim()) throw missing();
    return { url: ORIGIN + '/search?q=' + encodeURIComponent(q) + '&src=typed_query&f=video', title: 'ค้นหา: ' + q };
  };

  Park.register({
    key: 'x', name: 'X (Twitter)', version: '0.1.0', minAppVersion: '0.13.6',
    type: 'video', category: 'other', color: '#111111',
    description: 'ไถดูโพสต์และวิดีโอบน X ด้วยไอดีหลัก โหลดผ่านไอดีลอง (X Download)',
    homepage: ORIGIN, language: 'en',
    domains: ['x.com', 'twitter.com', 'twimg.com'],
    // The app opens the real X page for this source and keeps its session apart from the download account.
    siteBrowse: true, siteDownloadVia: 'xdl', exclusiveSession: true,
    linkPatterns: ['https?://(?:www\\.|mobile\\.)?(?:x|twitter)\\.com/(?:[A-Za-z0-9_]{1,15}|i(?:/web)?)/status(?:es)?/(\\d{5,25})'],
    defaultFeed: 'start',
    feeds: [{ key: 'start', label: 'ทางลัด' }],
    searchFilters: [],
    searchHint: 'ค้นหาบน X, วางลิงก์ทวีต หรือพิมพ์ @ชื่อผู้ใช้',

    async feed() {
      return { items: SHORTCUTS.map((s) => item(s.id, s.title, s.subtitle)), page: 1, hasNext: false };
    },

    async search({ keyword = '', page = 1 } = {}) {
      if (Math.max(1, Math.floor(Number(page) || 1)) > 1) return { items: [], page: 2, hasNext: false };
      const q = String(keyword).trim().slice(0, 200);
      if (!q) return this.feed();
      const link = /(?:x|twitter)\.com\/[^/\s?#]+\/status(?:es)?\/(\d{5,25})/i.exec(q) || /(?:x|twitter)\.com\/i\/(?:web\/)?status\/(\d{5,25})/i.exec(q);
      if (link) return { items: [item('t~' + link[1], 'โพสต์ ' + link[1], 'เปิดโพสต์จากลิงก์')], page: 1, hasNext: false };
      if (TWEET.test(q)) return { items: [item('t~' + q, 'โพสต์ ' + q, 'เปิดโพสต์จากเลขไอดี')], page: 1, hasNext: false };
      const user = /^@([A-Za-z0-9_]{1,15})$/.exec(q);
      if (user) return { items: [item('u~' + user[1], '@' + user[1], 'สื่อของบัญชีนี้'), item('s~' + encodeURIComponent(q), 'ค้นหา: ' + q, 'ผลวิดีโอ')], page: 1, hasNext: false };
      return { items: [item('s~' + encodeURIComponent(q), 'ค้นหา: ' + q, 'ผลค้นหาวิดีโอบน X')], page: 1, hasNext: false };
    },

    /** Minimal work record: the app opens `url` in the in-app site page (siteBrowse). */
    async detail(value) {
      const raw = String(value ?? '');
      const { url, title } = urlOf(raw);
      return { id: raw, title, cover: '', coverAspect: 1, url, description: '', mediaKind: 'video', language: '', tags: [], chapters: null };
    },
  });
})();
