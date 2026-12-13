/* 4HD / Overmovies (4hd.me) — Thai-dubbed / Thai-subbed movies and series, WordPress + DooPlay theme.
 * Checked on the live site 2026-12-13:
 *  - lists: /movies/ , /tvshows/ (+ /page/N/), genre: /genre/<thai-slug>/page/N/ (48 cards <article class="item">),
 *  - search: /?s=kw (+ /page/N/?s=kw), results in <div class="result-item">,
 *  - series page lists episodes in .episodios li (link /episodes/<slug>/),
 *  - the player is an iframe (4hd.player-247.com) that answers 403 unless the page itself embeds it, so the movie/episode
 *    page is opened in the app's web player (webVideo); no direct media link is used.
 * NOT run inside the app yet. */
(function () {
  const ORIGIN = 'https://4hd.me';
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบเนื้อหา');
  const text = (node) => Park.html.text(node).replace(/\s+/g, ' ').trim();
  const page = (v) => Math.max(1, Math.floor(Number(v) || 1));
  const GENRES = ['กีฬา', 'ครอบครัว', 'จินตนาการ', 'ดนตรี', 'ตลก', 'นิยายวิทยาศาสตร์', 'บู๊', 'ประวัติศาสตร์', 'ผจญ', 'ระทึกขวัญ',
    'ลึกลับ', 'สงคราม', 'สยองขวัญ', 'สารคดี', 'หนังชีวิต', 'หนังรักโรแมนติก', 'อาชญากรรม', 'เพลง', 'แอนนิเมชั่น'];
  const GENRE_LABELS = {
    'กีฬา': 'กีฬา (Sport)', 'ครอบครัว': 'ครอบครัว (Family)', 'จินตนาการ': 'จินตนาการ (Fantasy)', 'ดนตรี': 'ดนตรี (Music)',
    'ตลก': 'ตลก (Comedy)', 'นิยายวิทยาศาสตร์': 'ไซไฟ (Sci-Fi)', 'บู๊': 'บู๊ (Action)', 'ประวัติศาสตร์': 'ประวัติศาสตร์ (History)',
    'ผจญ': 'ผจญภัย (Adventure)', 'ระทึกขวัญ': 'ระทึกขวัญ (Thriller)', 'ลึกลับ': 'ลึกลับ (Mystery)', 'สงคราม': 'สงคราม (War)',
    'สยองขวัญ': 'สยองขวัญ (Horror)', 'สารคดี': 'สารคดี (Documentary)', 'หนังชีวิต': 'หนังชีวิต (Drama)',
    'หนังรักโรแมนติก': 'รักโรแมนติก (Romance)', 'อาชญากรรม': 'อาชญากรรม (Crime)', 'เพลง': 'เพลง (Song)', 'แอนนิเมชั่น': 'แอนนิเมชั่น (Animation)',
  };
  const YEARS = []; for (let y = 2026; y >= 2000; y--) YEARS.push(String(y));
  const FILTERS = [
    { key: 'sort', label: 'เรียงตาม', type: 'select', default: 'trending',
      values: [{ value: 'trending', label: 'ยอดนิยม' }, { value: 'ratings', label: 'คะแนนสูงสุด' }] },
    { key: 'genre', label: 'หมวดหมู่ (ใช้แทนการเรียง)', type: 'select', default: '',
      values: [{ value: '', label: 'ทั้งหมด' }, ...GENRES.map((g) => ({ value: g, label: GENRE_LABELS[g] || g }))] },
    { key: 'year', label: 'ปี (ใช้แทนการเรียง)', type: 'select', default: '',
      values: [{ value: '', label: 'ทั้งหมด' }, ...YEARS.map((y) => ({ value: y, label: y }))] },
  ];
  const ASPECT = 2 / 3;

  /** Path segments of WordPress posts are stored percent-encoded; keep one canonical form. */
  const canon = (seg) => {
    let s = String(seg || '');
    try { s = decodeURIComponent(s); } catch (_) { /* keep as is */ }
    s = s.replace(/\/+$/, '');
    if (!s || s.includes('/')) return '';
    return encodeURIComponent(s);
  };
  const segOf = (href, kind) => {
    const raw = String(href || '').replace(/^https?:\/\/(?:www\.)?4hd\.me/i, '');
    const m = new RegExp('^/' + kind + '/([^/?#]+)/?').exec(raw);
    return m ? canon(m[1]) : '';
  };
  const parseId = (value) => {
    const m = /^([mt])~([A-Za-z0-9%._-]{1,400})$/.exec(String(value ?? ''));
    if (!m) throw missing();
    return { kind: m[1] === 'm' ? 'movies' : 'tvshows', seg: m[2], id: String(value) };
  };
  const epOf = (value) => {
    const m = /^[A-Za-z0-9%._-]{1,400}$/.exec(String(value ?? ''));
    if (!m) throw missing();
    return m[0];
  };
  /** The app appends ~N (N = chosen server tab, 1-based) to the episode id; '_' means the whole movie. */
  const splitEp = (value) => {
    const m = /^(_|[A-Za-z0-9%._-]{1,400}?)(?:~(\d{1,2}))?$/.exec(String(value ?? '_'));
    if (!m) throw missing();
    return { ep: m[1] === '_' ? '' : m[1], server: m[2] ? Math.max(0, Number(m[2]) - 1) : 0 };
  };
  const absolute = (value) => {
    const raw = String(value || '').trim();
    if (!raw || raw.startsWith('data:')) return '';
    try { const u = new URL(raw, ORIGIN); u.protocol = 'https:'; return u.href; } catch (_) { return ''; }
  };
  const imgOf = (root) => {
    const img = root && root.querySelector('img');
    return img ? absolute(img.getAttribute('data-src') || img.getAttribute('data-lazy-src') || img.getAttribute('src')) : '';
  };

  // Injected into the movie / episode page: pick the chosen player option, then show only the player iframe, full screen.
  // The app looks for iframe.__pkf to know the player is ready.
  const playerScript = (want) => `(function(){
    var want = ${Number(want) || 0}, tries = 0, clicked = false, before = '';
    function opts(){ return Array.prototype.slice.call(document.querySelectorAll('li.dooplay_player_option')).filter(function(o){ return o.getAttribute('data-nume') !== 'trailer'; }); }
    function frame(){ return document.querySelector('#dooplay_player_response iframe, .dooplay_player iframe, iframe[src*="player-247"]'); }
    function apply(f){
      try {
        document.documentElement.style.background = '#000';
        document.body.style.background = '#000';
        document.documentElement.style.cssText += ';overflow:hidden!important;height:100%!important;';
        document.body.style.cssText += ';overflow:hidden!important;height:100%!important;margin:0!important;padding:0!important;';
        // Hide everything that is not the player's own branch, at every level.
        var n = f;
        while (n && n !== document.documentElement) {
          var par = n.parentElement;
          if (!par) break;
          for (var i = 0; i < par.children.length; i++) {
            var c = par.children[i];
            if (c !== n && c.tagName !== 'SCRIPT' && c.tagName !== 'STYLE') c.style.setProperty('display', 'none', 'important');
          }
          if (par !== document.body) par.style.cssText += ';position:static!important;transform:none!important;overflow:visible!important;max-height:none!important;margin:0!important;padding:0!important;border:0!important;background:#000!important;';
          n = par;
        }
        f.classList.add('__pkf');
        f.setAttribute('allowfullscreen', 'true');
        f.setAttribute('allow', 'autoplay; fullscreen; picture-in-picture; encrypted-media');
        f.style.cssText = 'position:fixed;top:0;left:0;width:100vw;height:100vh;border:0;z-index:2147483647;background:#000;';
      } catch (e) {}
    }
    // Reload the player page without its 3-second pre-roll: the page is fetched from the 4hd.me
    // origin (the player only answers to it) and the ad step is skipped. If anything fails the
    // original iframe is left as it was.
    function patch(f){
      var src = f.getAttribute('src') || '';
      if (!/player-247\\.com/.test(src) || f.__pkPatched) return;
      f.__pkPatched = true;
      if (typeof fetch !== 'function') return;
      // Stop the original (ad-carrying) load right away; restore it if the patched page cannot be built.
      try { f.setAttribute('src', 'about:blank'); } catch (e) {}
      var restore = function(){ try { if (!f.srcdoc) f.setAttribute('src', src); } catch (e) {} };
      fetch(src, { credentials: 'omit' }).then(function(r){ return r.ok ? r.text() : Promise.reject(); }).then(function(h){
        if (h.indexOf('showVastAd') < 0 || h.indexOf('startPlayEmbed') < 0) { restore(); return; }
        var base = src.split('/').slice(0, 3).join('/') + '/';
        var inj = '<style>#vast-ad-overlay{display:none!important}</style><scr' + 'ipt>window.showVastAd=function(){startActualPlayback();};setTimeout(function(){try{startPlayEmbed();}catch(e){}},300);</scr' + 'ipt>';
        h = h.replace(/<head[^>]*>/i, function(m){ return m + '<base href="' + base + '">'; });
        h = h.replace(/<\\/body>/i, function(){ return inj + '</body>'; });
        f.removeAttribute('src');
        f.srcdoc = h;
      }).catch(restore);
    }
    function go(){
      tries++;
      var o = opts(), t = o[want] || o[0], f = frame();
      if (t && !clicked && (want > 0 || !f)) {
        clicked = true; before = f ? (f.getAttribute('src') || '') : '';
        try { t.click(); } catch (e) {}
        setTimeout(go, 800);
        return;
      }
      if (f && clicked && before && (f.getAttribute('src') || '') === before && tries < 12) { setTimeout(go, 500); return; }
      if (!f) { if (tries < 80) setTimeout(go, 500); return; }
      apply(f);
      patch(f);
    }
    go();
  })();`;

  Park.register({
    key: 'overmovies', name: '4HD Movies', version: '0.1.3', minAppVersion: '0.13.6',
    type: 'video', category: 'other', color: '#0EA5E9',
    description: 'หนังและซีรีส์พากย์ไทย/ซับไทย (4hd.me)',
    homepage: ORIGIN, language: 'th',
    domains: ['4hd.me', 'www.4hd.me', 'image.tmdb.org'],
    linkPatterns: ['https?://(?:www\\.)?4hd\\.me/(?:movies|tvshows)/([^/?#]+)'],
    imageHeaders: { Referer: ORIGIN + '/' },
    defaultFeed: 'movies',
    feeds: [
      { key: 'movies', label: 'หนัง', options: FILTERS },
      { key: 'tvshows', label: 'ซีรีส์', options: FILTERS },
    ],
    searchFilters: [],
    searchHint: 'ค้นหาหนังหรือซีรีส์',

    async getHtml(path) {
      const html = await this.http.text(ORIGIN + path, { timeout: 25000, headers: { Referer: ORIGIN + '/' } });
      const doc = Park.html.parse(html);
      if (/Just a moment/i.test(doc.title || '')) throw Park.error('CLOUDFLARE', 'เว็บขอให้ยืนยันตัวตน (Cloudflare)');
      return doc;
    },

    hasNext(doc, n) {
      for (const a of doc.querySelectorAll('a[href*="/page/"]')) {
        const m = /\/page\/(\d+)/.exec(a.getAttribute('href') || '');
        if (m && Number(m[1]) > n) return true;
      }
      return false;
    },

    cards(doc) {
      const items = [];
      const seen = new Set();
      for (const art of doc.querySelectorAll('article.item')) {
        const a = art.querySelector('a[href]');
        const href = a ? a.getAttribute('href') : '';
        const seg = segOf(href, 'movies') || segOf(href, 'tvshows');
        if (!seg) continue;
        const tv = !!segOf(href, 'tvshows');
        const id = (tv ? 't~' : 'm~') + seg;
        if (seen.has(id)) continue;
        const title = text(art.querySelector('.data h3') || art.querySelector('.title') || art.querySelector('h3') || a);
        if (!title) continue;
        seen.add(id);
        const year = text(art.querySelector('.data span'));
        const rating = parseFloat(text(art.querySelector('.rating')));
        items.push({
          id, title, cover: imgOf(art), coverAspect: ASPECT, mediaKind: 'video', language: 'th',
          subtitle: year || undefined, rating: rating > 0 ? Math.round(rating * 10) / 10 : undefined, badge: tv ? 'ซีรีส์' : undefined,
        });
      }
      return items;
    },

    /** Poster lists (trending / genre / year) mix films and series; three source pages are read per app page and filtered. */
    async feed(key, { page: p = 1, options } = {}) {
      const n = page(p);
      const o = options || {};
      const genre = GENRES.includes(o.genre) ? o.genre : '';
      const year = YEARS.includes(o.year) ? o.year : '';
      const base = genre ? `/genre/${encodeURIComponent(genre)}/` : year ? `/release/${year}/` : o.sort === 'ratings' ? '/ratings/' : '/trending/';
      const want = key === 'tvshows' ? 't~' : 'm~';
      const per = 3;
      const nums = [];
      for (let i = 0; i < per; i++) nums.push((n - 1) * per + 1 + i);
      const docs = await Promise.all(nums.map(async (k) => {
        try {
          return await this.getHtml(k > 1 ? `${base}page/${k}/` : base);
        } catch (e) {
          if (k > 1 && e && e.code === 'NOT_FOUND') return null;
          throw e;
        }
      }));
      const items = [];
      const seen = new Set();
      for (const d of docs) {
        if (!d) continue;
        for (const it of this.cards(d)) if (it.id.startsWith(want) && !seen.has(it.id)) { seen.add(it.id); items.push(it); }
      }
      const last = docs[per - 1];
      return { items, page: n, hasNext: !!last && this.hasNext(last, nums[per - 1]) };
    },

    async search({ keyword = '', page: p = 1 } = {}) {
      const q = String(keyword).trim();
      const n = page(p);
      if (!q) return this.feed('movies', { page: n });
      let doc;
      try {
        doc = await this.getHtml(`${n > 1 ? `/page/${n}/` : '/'}?s=${encodeURIComponent(q)}`);
      } catch (e) {
        if (n > 1 && e && e.code === 'NOT_FOUND') return { items: [], page: n, hasNext: false };
        throw e;
      }
      const items = [];
      const seen = new Set();
      for (const r of doc.querySelectorAll('.result-item')) {
        const a = r.querySelector('.title a') || r.querySelector('a[href]');
        const href = a ? a.getAttribute('href') : '';
        const seg = segOf(href, 'movies') || segOf(href, 'tvshows');
        if (!seg) continue;
        const tv = !!segOf(href, 'tvshows');
        const id = (tv ? 't~' : 'm~') + seg;
        const title = text(r.querySelector('.title') || a);
        if (!title || seen.has(id)) continue;
        seen.add(id);
        items.push({ id, title, cover: imgOf(r), coverAspect: 1, mediaKind: 'video', language: 'th', badge: tv ? 'ซีรีส์' : undefined });
      }
      return { items, page: n, hasNext: this.hasNext(doc, n) };
    },

    /** Names of the player options (audio / subtitle versions) on a movie or episode page. */
    serverNames(doc) {
      const names = [];
      for (const li of doc.querySelectorAll('li.dooplay_player_option')) {
        if (li.getAttribute('data-nume') === 'trailer') continue;
        const name = text(li.querySelector('.title')) || text(li);
        names.push(name && !/youtube/i.test(name) ? name : `เซิร์ฟเวอร์ ${names.length + 1}`);
      }
      return names;
    },

    async detail(value) {
      const { kind, seg, id } = parseId(value);
      const doc = await this.getHtml(`/${kind}/${seg}/`);
      const title = text(doc.querySelector('h1'));
      if (!title) throw missing();
      const poster = imgOf(doc.querySelector('.poster'));
      const og = doc.querySelector('meta[property="og:image"]');
      const cover = poster || absolute(((og && og.getAttribute('content')) || '').trim());
      const desc = text(doc.querySelector('.wp-content'));
      const genres = [];
      for (const a of doc.querySelectorAll('.sgeneros a')) {
        const name = text(a);
        if (name && !genres.some((g) => g.name === name)) genres.push({ name });
      }
      let chapters = null;
      let servers = [];
      if (kind === 'tvshows') {
        const eps = [];
        const seen = new Set();
        for (const li of doc.querySelectorAll('.episodios li')) {
          const a = li.querySelector('a[href]');
          const ep = a ? segOf(a.getAttribute('href'), 'episodes') : '';
          if (!ep || seen.has(ep)) continue;
          seen.add(ep);
          const num = text(li.querySelector('.numerando'));
          const m = /^(\d+)\s*-\s*(\d+)$/.exec(num);
          const label = text(a);
          eps.push({ id: ep, title: m ? `ซีซั่น ${m[1]} ตอนที่ ${m[2]}${label && !/^Episode\s*\d+$/i.test(label) ? ' ' + label : ''}` : label || ep });
        }
        chapters = eps.length ? eps : null;
        if (eps.length) {
          try { servers = this.serverNames(await this.getHtml(`/episodes/${eps[0].id}/`)); } catch (_) { /* default version only */ }
        }
      } else {
        servers = this.serverNames(doc);
      }
      return {
        id, title, cover, coverAspect: ASPECT, url: `${ORIGIN}/${kind}/${seg}/`,
        description: desc, mediaKind: 'video', language: 'th',
        tags: genres.length ? [{ namespace: 'genre', label: 'หมวด', tags: genres }] : [],
        chapters,
        episodeServers: servers.length > 1 ? servers : undefined,
      };
    },

    async webVideo(value, episodeId) {
      const { kind, seg } = parseId(value);
      const { ep: given, server } = splitEp(episodeId);
      let url = `${ORIGIN}/${kind}/${seg}/`;
      if (kind === 'tvshows') {
        let ep = given;
        if (!ep) {
          const d = await this.detail(value);
          ep = d.chapters && d.chapters[0] ? d.chapters[0].id : '';
        }
        if (!ep) throw missing();
        url = `${ORIGIN}/episodes/${epOf(ep)}/`;
      }
      return { url, navigationDomains: ['4hd.me'], frameDomains: ['player-247.com'], lightPage: true, script: playerScript(server) };
    },
  });
})();
