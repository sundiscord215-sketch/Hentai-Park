/* Telegram — browsing only. The app opens the real Telegram Web K page (siteBrowse, full screen) with this source's own
 * session. The user logs in inside the page (phone number or QR code); the app never reads or stores credentials
 * and this plugin never calls a Telegram API. */
(function () {
  const ORIGIN = 'https://web.telegram.org';
  const item = (id, title, subtitle) => ({ id, title, subtitle, cover: '', coverAspect: 1, mediaKind: 'video', language: '' });
  const HOME = 'h~home';

  Park.register({
    key: 'telegram', name: 'Telegram', version: '0.1.0', minAppVersion: '0.13.6',
    type: 'video', category: 'other', color: '#229ED9',
    description: 'เปิด Telegram Web K เต็มจอ ล็อกอินเองครั้งเดียว',
    homepage: ORIGIN + '/k/', language: 'en',
    domains: ['web.telegram.org', 'telegram.org', 't.me'],
    siteBrowse: true, siteImmersive: true, exclusiveSession: true,
    defaultFeed: 'start',
    feeds: [{ key: 'start', label: 'ทางลัด' }],
    searchFilters: [],
    searchHint: 'เปิดจากหน้า Telegram โดยตรง',

    async feed() {
      return { items: [item(HOME, 'Telegram Web', 'เปิดแชตและช่องของฉัน')], page: 1, hasNext: false };
    },
    async search() { return this.feed(); },
    async detail(value) {
      if (String(value ?? '') !== HOME) throw Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
      return { id: HOME, title: 'Telegram Web', cover: '', coverAspect: 1, url: ORIGIN + '/k/', description: '', mediaKind: 'video', language: '', tags: [], chapters: null };
    },
  });
})();
