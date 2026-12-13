/* Doujin-LC (doujin-lc.net) — Thai-translated doujin on the Madara WordPress theme.
 * Selectors were confirmed against the live site on 2026-12-07 (home, search, detail, reader).
 * Nothing here has been run inside the app; see the status notes delivered with this file. */
(function () {
  const ORIGIN = 'https://doujin-lc.net';
  const SLUG = /^[A-Za-z0-9%._~-]{1,400}$/;

  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const bad = () => Park.error('PARSE', 'เว็บส่งข้อมูลที่อ่านไม่ได้');

  const slugOf = (value) => {
    const s = String(value ?? '');
    if (!SLUG.test(s)) throw missing();
    return s;
  };
  // Chapter ids are the path below /doujin/<slug>/, e.g. "chapter-1/xyz".
  const chapterPath = (value) => {
    const parts = String(value ?? '').split('/').filter(Boolean);
    if (!parts.length || parts.length > 3 || !parts.every((p) => SLUG.test(p))) throw missing();
    return parts.join('/');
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
      if (url) return url;
    }
    const first = String(img.getAttribute('data-srcset') || img.getAttribute('srcset') || '').trim().split(/\s+/)[0];
    return absolute(first);
  };
  const segments = (href) => {
    try {
      const url = new URL(href, ORIGIN);
      return url.hostname.replace(/^www\./, '') === 'doujin-lc.net' ? url.pathname.split('/').filter(Boolean) : [];
    } catch (_) { return []; }
  };
  // Work URL shape: /doujin/<slug>/ . Chapter URL shape: /doujin/<slug>/<a>/<b>/ (see detail()).
  const workSlug = (href) => {
    const seg = segments(href);
    return seg[0] === 'doujin' && seg.length === 2 && SLUG.test(seg[1]) ? seg[1] : '';
  };
  const decode = (s) => { try { return decodeURIComponent(s); } catch (_) { return s; } };

  const GENRES = [['นมใหญ่', 'นมใหญ่'], ['ครอบครัว', 'ครอบครัว'], ['ฮาเร็ม', 'ฮาเร็ม'], ['ลักหลับ', 'ลักหลับ'], ['พี่สาว-น้องสาว', 'พี่สาว-น้องสาว'], ['โรตจิต', 'โรตจิต'], ['รุมโทรม', 'รุมโทรม'], ['นมเล็ก', 'นมเล็ก'], ['หูสัตว์', 'หูสัตว์'], ['ลุงอ้วน', 'ลุงอ้วน'], ['สาวแว่น', 'สาวแว่น'], ['ภาพสี', 'ภาพสี'], ['ข่มขืน', 'ข่มขืน'], ['ahegao', 'ahegao'], ['anal', 'anal'], ['bbw', 'bbw'], ['big-breasts', 'big breasts'], ['blowjob', 'blowjob'], ['cheating', 'cheating'], ['comedy', 'comedy'], ['condom', 'condom'], ['cowgirl', 'cowgirl'], ['dilf', 'dilf'], ['drama', 'drama'], ['ecchi', 'ecchi'], ['fantasy', 'fantasy'], ['full-color', 'full color'], ['futanari', 'futanari'], ['gloves', 'gloves'], ['group', 'group'], ['gyaru', 'gyaru'], ['handjob', 'handjob'], ['harem', 'harem'], ['hentai', 'hentai'], ['ntr', 'ntr'], ['incest', 'incest'], ['daughter', 'daughter'], ['school-uniform', 'school uniform'], ['nurse', 'nurse'], ['maid', 'maid'], ['milf', 'milf'], ['tanlines', 'tanlines'], ['small-breasts', 'small breasts'], ['lolicon', 'lolicon'], ['shotacon', 'shotacon'], ['yuri', 'yuri'], ['yaoi', 'yaoi'], ['demon-girl', 'demon girl'], ['stockings', 'stockings'], ['rape', 'rape'], ['netorare', 'netorare'], ['uncensored', 'uncensored'], ['sex-toys', 'sex toys'], ['impregnation', 'impregnation'], ['nakadashi', 'nakadashi'], ['romance', 'romance'], ['yandere', 'yandere']].map(([value, label]) => ({ value, label }));
  const FILTERS = [{ key: 'genre', label: 'แท็ก (เลือกได้หลายอัน)', type: 'multi', values: GENRES }];
  const genresOf = (o) => (Array.isArray(o && o.genre) ? o.genre : o && o.genre ? [o.genre] : []).filter((g) => GENRES.some((x) => x.value === g));
  const genreQuery = (genres) => genres.map((g) => `&genre%5B%5D=${encodeURIComponent(g)}`).join('') + (genres.length > 1 ? '&op=1' : '');

  Park.register({
    key: 'doujinlc', name: 'Doujin-LC', version: '0.1.0', minAppVersion: '0.9.2',
    type: 'comic', category: 'doujin', color: '#F0508C',
    description: 'โดจินแปลไทย (doujin-lc.net)',
    homepage: ORIGIN, language: 'th',
    domains: ['doujin-lc.net'],
    linkPatterns: ['https?://(?:www\\.)?doujin-lc\\.net/doujin/([A-Za-z0-9%._~-]+)'],
    imageHeaders: { Referer: ORIGIN + '/' },
    network: { mode: 'browser', origin: 'https://doujin-lc.net', vpnHint: true },
    imageNetwork: { mode: 'browser', origin: 'https://doujin-lc.net', domains: ['doujin-lc.net'] },
    defaultFeed: 'latest',
    feeds: [
      { key: 'latest', label: 'ล่าสุด', options: FILTERS },
      { key: 'popular', label: 'ยอดนิยม', options: FILTERS },
    ],
    searchFilters: FILTERS,
    searchHint: 'ค้นหาจากชื่อเรื่อง หรือพิมพ์ tag:ชื่อแท็ก (กดจากแท็กในหน้ารายละเอียดได้)',

    parseList(doc, page) {
      const items = [];
      const seen = new Set();
      for (const card of doc.querySelectorAll('.page-item-detail, .c-tabs-item__content')) {
        const anchor = card.querySelector('.post-title a[href]');
        const id = workSlug(anchor?.getAttribute('href') || '');
        if (!id || seen.has(id)) continue;
        seen.add(id);
        const genres = [...card.querySelectorAll('.mg_genres a, .post-content_item .genres a')].map(text).filter(Boolean);
        items.push({
          id, title: text(anchor), cover: imgUrl(card.querySelector('.item-thumb img, .tab-thumb img, img')),
          rating: Number(text(card.querySelector('.score, .total_votes'))) || undefined,
          tags: genres.length ? genres : undefined,
          mediaKind: 'comic', language: 'thai',
        });
      }
      const pager = doc.querySelector('.wp-pagenavi, .pagination, .nav-links');
      const next = !!doc.querySelector('a.nextpostslink, a.next, link[rel="next"]') ||
        [...(pager?.querySelectorAll('a') || [])].some((a) => Number(text(a)) === page + 1);
      return { items, page, hasNext: items.length > 0 && next };
    },

    async page(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 15000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (!doc.querySelector('body')) throw bad();
      return doc;
    },

    async feed(key, { page = 1, options } = {}) {
      const n = Math.max(1, Math.floor(Number(page) || 1));
      const genres = genresOf(options);
      if (genres.length) {
        const order = key === 'popular' ? '&m_orderby=views' : '&m_orderby=latest';
        return this.parseList(await this.page(`${n > 1 ? `/page/${n}/` : '/'}?s=&post_type=wp-manga${genreQuery(genres)}${order}`), n);
      }
      let path;
      if (key === 'popular') {
        // Madara's own search endpoint with an empty keyword and view-count ordering.
        path = `${n > 1 ? `/page/${n}/` : '/'}?s=&post_type=wp-manga&m_orderby=views`;
      } else {
        path = n > 1 ? `/page/${n}/` : '/';
      }
      return this.parseList(await this.page(path), n);
    },

    async search({ keyword = '', page = 1, filters } = {}) {
      const query = String(keyword).trim();
      const n = Math.max(1, Math.floor(Number(page) || 1));
      if (!query) return this.feed('latest', { page: n, options: filters });
      const genres = genresOf(filters);
      if (genres.length && !/^tag:/i.test(query)) {
        return this.parseList(await this.page(`${n > 1 ? `/page/${n}/` : '/'}?s=${encodeURIComponent(query)}&post_type=wp-manga${genreQuery(genres)}`), n);
      }
      if (/^tag:/i.test(query)) {
        const slug = query.slice(4).trim().replace(/^"(.*)"$/, '$1');
        if (!slug) return { items: [], page: n, hasNext: false };
        const path = `/doujin-genre/${encodeURIComponent(decode(slug))}/${n > 1 ? `page/${n}/` : ''}`;
        return this.parseList(await this.page(path), n);
      }
      const path = `${n > 1 ? `/page/${n}/` : '/'}?s=${encodeURIComponent(query)}&post_type=wp-manga`;
      return this.parseList(await this.page(path), n);
    },

    async detail(value) {
      const id = slugOf(value);
      const doc = await this.page(`/doujin/${id}/`);
      const heading = doc.querySelector('.post-title h1');
      if (!heading) throw missing();
      for (const badge of heading.querySelectorAll('span')) badge.remove();

      const rows = {};
      for (const row of doc.querySelectorAll('.post-content_item')) {
        const label = text(row.querySelector('.summary-heading'));
        if (label) rows[label.toLowerCase()] = row.querySelector('.summary-content');
      }
      const tags = [...doc.querySelectorAll('.genres-content a[href]')].map((a) => {
        const slug = segments(a.getAttribute('href')).pop() || '';
        const name = text(a);
        return { name, keyword: 'tag:' + decode(slug), searchTerm: undefined };
      }).filter((t) => t.name && t.keyword.length > 4);

      let anchors = [...doc.querySelectorAll('li.wp-manga-chapter > a[href]')];
      if (!anchors.length) {
        // Madara loads the list lazily on some installs; the standard endpoint returns the same markup.
        try {
          const res = await this.http.request({ url: `${ORIGIN}/doujin/${id}/ajax/chapters/`, method: 'POST',
            headers: { Referer: `${ORIGIN}/doujin/${id}/`, 'X-Requested-With': 'XMLHttpRequest' }, timeout: 15000 });
          this.http.ensureOk?.(res);
          anchors = [...Park.html.parse(String(res.body)).querySelectorAll('li.wp-manga-chapter > a[href]')];
        } catch (_) { /* Reported as a parse failure below. */ }
      }
      const chapters = [];
      const seen = new Set();
      for (const a of anchors) {
        const seg = segments(a.getAttribute('href'));
        if (seg[0] !== 'doujin' || seg[1] !== id || seg.length < 3) continue;
        const cid = seg.slice(2).join('/');
        if (seen.has(cid) || !seg.slice(2).every((s) => SLUG.test(s))) continue;
        seen.add(cid);
        chapters.push({ id: cid, title: text(a) });
      }
      if (!chapters.length) throw bad();
      chapters.reverse(); // The site lists newest first; the reader expects first chapter first.

      const summary = doc.querySelector('.description-summary .summary__content, .summary__content, .description-summary');
      return {
        id, title: text(heading), url: `${ORIGIN}/doujin/${id}/`,
        cover: imgUrl(doc.querySelector('.summary_image img')),
        mediaKind: 'comic', language: 'thai', authors: [],
        description: text(summary),
        status: text(rows['status']) || undefined,
        tags: tags.length ? [{ namespace: 'genre', label: 'แท็ก', tags }] : [],
        chapters: chapters.length > 1 ? chapters : null,
        singleChapterId: chapters.length === 1 ? chapters[0].id : null,
      };
    },

    async imagePages(workId, chapterId) {
      const id = slugOf(workId);
      const path = chapterPath(chapterId);
      const doc = await this.page(`/doujin/${id}/${path}/`);
      const urls = [];
      for (const img of doc.querySelectorAll('.reading-content img')) {
        const url = imgUrl(img);
        if (url && !urls.includes(url)) urls.push(url);
      }
      // A trailing banner is hosted under the site's own uploads folder; keep it only
      // when the chapter is too short to tell it from a real page.
      const last = urls[urls.length - 1];
      if (urls.length >= 5 && last && /^https:\/\/doujin-lc\.net\/wp-content\/uploads\//.test(last)) urls.pop();
      if (!urls.length) throw bad();
      return urls.map((url) => ({ url, headers: { Referer: `${ORIGIN}/` } }));
    },

    async chapter(id, chapterId) {
      const cid = chapterId || '';
      if (!cid) throw missing();
      return { pages: await this.imagePages(id, cid) };
    },
  });
})();
