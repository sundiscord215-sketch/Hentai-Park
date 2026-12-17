/* X video fetcher (xdl) — the "test" account used only to read a tweet's video files, so the main account is never touched.
 * The tweet is read with the web client's own GraphQL call (TweetResultByRestId) using this plugin's own cookie jar
 * (auth_token + ct0). The queryId and the bearer value are the public web-client constants (as used by common downloaders);
 * a required feature flag that is missing is added from X's own error message and the call is repeated.
 * Video files are plain mp4 variants on video.twimg.com; HLS is only a fallback when no mp4 exists.
 * NOT run against a live logged-in session yet (needs a real account) — only the shape of the answer is taken from the client. */
(function () {
  const ORIGIN = 'https://x.com';
  const API = ORIGIN + '/i/api/graphql/';
  const QID = '2ICDjqPd81tulZcYrtpTuQ';
  const BEARER = 'AAAAAAAAAAAAAAAAAAAAANRILgAAAAAAnNwIzUejRCOuH5E6I8xnZz4puTs%3D1Zv7ttfk8LF81IUq16cHjhLTvJu4FA33AGWWjCpTnA';
  const ID = /^\d{5,25}$/;
  const LOGIN = 'ต้องล็อกอินไอดีสำหรับโหลดก่อน (ตั้งค่าแหล่ง → X Download → บัญชี)';
  const missing = () => Park.error('NOT_FOUND', 'ไม่พบทวีตนี้');
  const validId = (value) => {
    const id = String(value ?? '');
    if (!ID.test(id)) throw missing();
    return id;
  };
  const FEATURES = {
    creator_subscriptions_tweet_preview_api_enabled: true,
    premium_content_api_read_enabled: false,
    communities_web_enable_tweet_community_results_fetch: true,
    c9s_tweet_anatomy_moderator_badge_enabled: true,
    responsive_web_grok_analyze_button_fetch_trends_enabled: false,
    responsive_web_grok_analyze_post_followups_enabled: false,
    responsive_web_jetfuel_frame: false,
    responsive_web_grok_share_attachment_enabled: false,
    articles_preview_enabled: true,
    responsive_web_edit_tweet_api_enabled: true,
    graphql_is_translatable_rweb_tweet_is_translatable_enabled: true,
    view_counts_everywhere_api_enabled: true,
    longform_notetweets_consumption_enabled: true,
    responsive_web_twitter_article_tweet_consumption_enabled: true,
    tweet_awards_web_tipping_enabled: false,
    responsive_web_grok_show_grok_translated_post: false,
    responsive_web_grok_analysis_button_from_backend: false,
    creator_subscriptions_quote_tweet_preview_enabled: false,
    freedom_of_speech_not_reach_fetch_enabled: true,
    standardized_nudges_misinfo: true,
    tweet_with_visibility_results_prefer_gql_limited_actions_policy_enabled: true,
    longform_notetweets_rich_text_read_enabled: true,
    longform_notetweets_inline_media_enabled: true,
    profile_label_improvements_pcf_label_in_post_enabled: true,
    rweb_tipjar_consumption_enabled: true,
    verified_phone_label_enabled: false,
    responsive_web_graphql_skip_user_profile_image_extensions_enabled: false,
    responsive_web_graphql_timeline_navigation_enabled: true,
    responsive_web_enhance_cards_enabled: false,
  };
  const EMPTY = { items: [], page: 1, hasNext: false };

  Park.register({
    key: 'xdl', name: 'X Download', version: '0.1.0', minAppVersion: '0.13.6',
    type: 'video', category: 'other', color: '#1D9BF0',
    description: 'ไอดีลองสำหรับดึงไฟล์วิดีโอจากทวีต X (ใช้ผ่านปุ่มโหลดในหน้า X)',
    homepage: ORIGIN, language: 'en',
    domains: ['x.com', 'twitter.com', 'twimg.com'],
    network: { mode: 'native' },
    media: { mode: 'native', scope: 'session', origin: 'https://video.twimg.com' },
    // The browser store holds one X session at a time; opening this plugin's login page swaps it in (the other one is restored from its own jar).
    exclusiveSession: true,
    defaultFeed: 'info',
    feeds: [{ key: 'info', label: 'ข้อมูล' }],
    searchFilters: [],
    searchHint: 'ใช้ปุ่มโหลดในหน้า X เท่านั้น',

    account: {
      type: 'cookies', title: 'ไอดี X สำหรับโหลด (ไอดีลอง)', required: false,
      hint: 'ล็อกอินไอดีลองในหน้าต่างของแอป ใช้เฉพาะดึงไฟล์วิดีโอ ไม่ใช้ไอดีหลัก เก็บไว้ในเครื่องเท่านั้น',
      loginUrl: ORIGIN + '/i/flow/login',
      loginDomains: ['accounts.google.com', 'appleid.apple.com'],
      cookieUrl: ORIGIN + '/', requiredCookies: ['auth_token', 'ct0'],
      fields: [
        { key: 'auth_token', label: 'auth_token', secret: true, hint: 'ค่า auth_token ของไอดีลอง' },
        { key: 'ct0', label: 'ct0', secret: true, hint: 'ค่า ct0 ของไอดีลอง' },
      ],
      async login(values) {
        const auth = String(values.auth_token || '').trim();
        const ct0 = String(values.ct0 || '').trim();
        if (!auth || !ct0) throw Park.error('LOGIN_REQUIRED', LOGIN);
        if (!/^[A-Fa-f0-9]{20,64}$/.test(auth) || !/^[A-Za-z0-9]{16,300}$/.test(ct0)) {
          throw Park.error('CONFIG', 'รูปแบบคุกกี้ X ไม่ถูกต้อง');
        }
        await this.cookies.set(ORIGIN + '/', { auth_token: auth, ct0 });
        const state = await this.check();
        if (state && state.invalid) {
          await this.cookies.clear(ORIGIN + '/');
          throw Park.error('LOGIN_REQUIRED', LOGIN);
        }
        const name = state && state.name ? state.name : 'X';
        this.store.set('account', { name });
        await this.store.flush();
        return { name };
      },
      async logout() {
        await this.cookies.clear(ORIGIN + '/');
        this.store.set('account', null);
        await this.store.flush();
      },
      async status() {
        const state = await this.check();
        if (!state) return { loggedIn: false, configured: false, name: '' };
        const saved = this.store.get('account') || {};
        const name = state.name || saved.name || '';
        return state.invalid
          ? { loggedIn: false, configured: true, name }
          : { loggedIn: true, configured: true, name };
      },
    },

    /** Cookies present and, when X answers clearly, whether it accepts them. Unclear answers keep the session (never lock the user out of a changed API). */
    async check() {
      const jar = await this.cookies.get(ORIGIN + '/');
      if (!jar.auth_token || !jar.ct0) return null;
      try {
        const res = await this.http.request({
          url: ORIGIN + '/i/api/1.1/account/settings.json',
          headers: this.headers(jar.ct0), timeout: 20000,
        });
        if (res.status === 401) return { invalid: true, name: '' };
        if (res.status === 403) {
          let code = 0;
          try { const e = res.json().errors; code = Number(e && e[0] && e[0].code) || 0; } catch (_) { /* unknown shape */ }
          if ([32, 89, 215].includes(code)) return { invalid: true, name: '' };
        }
        if (res.ok) {
          try {
            const screen = String(res.json().screen_name || '');
            if (/^[A-Za-z0-9_]{1,15}$/.test(screen)) return { name: '@' + screen };
          } catch (_) { /* name stays empty */ }
        }
      } catch (_) { /* network trouble is not a bad login */ }
      return { name: '' };
    },

    headers(ct0) {
      return {
        Authorization: 'Bearer ' + BEARER,
        'x-csrf-token': ct0,
        'x-twitter-auth-type': 'OAuth2Session',
        'x-twitter-client-language': 'en',
        'x-twitter-active-user': 'yes',
        Accept: 'application/json',
        Referer: ORIGIN + '/',
      };
    },

    /** The web client's current queryId, read from its script when the built-in one stops working. */
    async discoverQueryId() {
      try {
        const home = await this.http.text(ORIGIN + '/', { timeout: 25000 });
        const script = /https:\/\/abs\.twimg\.com\/responsive-web\/client-web[^"']*\/main\.[A-Za-z0-9]+\.js/.exec(home);
        if (!script) return '';
        const js = await this.http.text(script[0], { timeout: 45000 });
        const m = /queryId:"([A-Za-z0-9_-]{10,40})",operationName:"TweetResultByRestId"/.exec(js);
        return m ? m[1] : '';
      } catch (_) {
        return '';
      }
    },

    async call(id, qid, features, ct0) {
      return this.http.request({
        url: API + qid + '/TweetResultByRestId',
        params: {
          variables: JSON.stringify({ tweetId: id, withCommunity: false, includePromotedContent: false, withVoice: false }),
          features: JSON.stringify(features),
          fieldToggles: JSON.stringify({ withArticleRichContentState: false }),
        },
        headers: this.headers(ct0), timeout: 25000,
      });
    },

    /** Reads the tweet object. Adds feature flags that X says are missing, and finds a new queryId once if the old one is gone. */
    async tweet(value) {
      const id = validId(value);
      const jar = await this.cookies.get(ORIGIN + '/');
      if (!jar.auth_token || !jar.ct0) throw Park.error('LOGIN_REQUIRED', LOGIN);
      const features = { ...FEATURES };
      let qid = this.store.get('qid') || QID;
      let discovered = false;
      for (let attempt = 0; attempt < 5; attempt++) {
        const res = await this.call(id, qid, features, jar.ct0);
        let body = null;
        try { body = res.json(); } catch (_) { body = null; }
        const err = body && Array.isArray(body.errors) && body.errors[0] ? body.errors[0] : null;
        const msg = err ? String(err.message || '') : '';
        const need = /features cannot be null:\s*([A-Za-z0-9_,\s]+)/i.exec(msg);
        if (need) {
          for (const key of need[1].split(',')) {
            const name = key.trim();
            if (/^[A-Za-z0-9_]{3,120}$/.test(name)) features[name] = true;
          }
          continue;
        }
        if (res.status === 401) throw Park.error('LOGIN_REQUIRED', LOGIN);
        if (res.status === 429) throw Park.error('BLOCKED', 'X จำกัดการเรียกชั่วคราว ลองใหม่ภายหลัง');
        const result = body && body.data && body.data.tweetResult ? body.data.tweetResult.result : null;
        if (result) return result;
        if ((res.status === 404 || res.status === 400 || /query/i.test(msg)) && !discovered) {
          discovered = true;
          const found = await this.discoverQueryId();
          if (found && found !== qid) {
            qid = found;
            this.store.set('qid', found);
            await this.store.flush();
            continue;
          }
        }
        if (res.status === 403) throw Park.error('LOGIN_REQUIRED', LOGIN);
        if (body && body.data && body.data.tweetResult) throw missing();
        throw Park.error('HTTP', 'X ตอบกลับไม่ตรงรูปแบบ (HTTP {status})', { params: { status: res.status }, status: res.status });
      }
      throw Park.error('PARSE', 'อ่านข้อมูลทวีตจาก X ไม่สำเร็จ');
    },

    /** Unwraps visibility wrappers and refuses tombstones. */
    status_(result) {
      let r = result;
      if (!r) throw missing();
      if (r.__typename === 'TweetTombstone') throw Park.error('NOT_FOUND', 'ทวีตนี้ถูกลบหรือถูกซ่อน');
      if (r.__typename === 'TweetUnavailable') {
        const reason = String(r.reason || '');
        throw Park.error(/nsfw|sensitive|protected|login|age/i.test(reason) ? 'LOGIN_REQUIRED' : 'NOT_FOUND',
          /nsfw|sensitive|protected|login|age/i.test(reason) ? 'ไอดีลองดูทวีตนี้ไม่ได้ (เนื้อหาอ่อนไหวหรือบัญชีล็อก)' : 'ทวีตนี้ไม่พร้อมใช้งาน');
      }
      if (r.tweet) r = r.tweet;
      return r;
    },

    mediaOf(r) {
      const take = (t) => {
        const legacy = t && t.legacy;
        const list = (legacy && legacy.extended_entities && legacy.extended_entities.media) ||
          (legacy && legacy.entities && legacy.entities.media) || [];
        return list.filter((m) => m && (m.type === 'video' || m.type === 'animated_gif') && m.video_info);
      };
      let list = take(r);
      if (list.length) return list;
      const repost = r.legacy && r.legacy.retweeted_status_result && r.legacy.retweeted_status_result.result;
      if (repost) {
        const t = repost.tweet || repost;
        list = take(t);
        if (list.length) return list;
      }
      const quoted = r.quoted_status_result && r.quoted_status_result.result;
      if (quoted) list = take(quoted.tweet || quoted);
      return list;
    },

    variants(m) {
      const out = [];
      for (const v of (m.video_info && m.video_info.variants) || []) {
        const url = String(v && v.url || '');
        if (!/^https:\/\/[^/]*twimg\.com\//i.test(url)) continue;
        if (/video\/mp4/i.test(String(v.content_type || '')) || /\.mp4(?:\?|$)/i.test(url)) {
          const size = /\/(\d{2,5})x(\d{2,5})\//.exec(url);
          const side = size ? Math.min(Number(size[1]), Number(size[2])) : 0;
          const bitrate = Number(v.bitrate) || 0;
          out.push({ url, format: 'mp4', quality: side, bitrate, label: side ? side + 'P' : (bitrate ? Math.round(bitrate / 1000) + 'k' : 'MP4') });
        }
      }
      out.sort((a, b) => (b.quality - a.quality) || (b.bitrate - a.bitrate));
      if (!out.length) {
        const hls = ((m.video_info && m.video_info.variants) || []).find((v) => /mpegurl/i.test(String(v && v.content_type || '')) || /\.m3u8(?:\?|$)/.test(String(v && v.url || '')));
        if (hls && /^https:\/\/[^/]*twimg\.com\//i.test(String(hls.url))) out.push({ url: String(hls.url), format: 'hls', quality: 0, bitrate: 0, label: 'HLS' });
      }
      return out.map(({ bitrate, ...rest }, i) => (i === 0 ? { ...rest, preferred: true } : rest));
    },

    async feed() { return EMPTY; },
    async search() { return EMPTY; },

    async detail(value) {
      const id = validId(value);
      const r = this.status_(await this.tweet(id));
      const media = this.mediaOf(r);
      if (!media.length) throw Park.error('UNSUPPORTED', 'ทวีตนี้ไม่มีวิดีโอ');
      const legacy = r.legacy || {};
      const note = r.note_tweet && r.note_tweet.note_tweet_results && r.note_tweet.note_tweet_results.result;
      const raw = String((note && note.text) || legacy.full_text || '');
      const text = raw.replace(/https?:\/\/t\.co\/\w+/g, '').replace(/\s+/g, ' ').trim();
      const user = r.core && r.core.user_results && r.core.user_results.result;
      const name = String((user && user.core && user.core.name) || (user && user.legacy && user.legacy.name) || '');
      const screen = String((user && user.core && user.core.screen_name) || (user && user.legacy && user.legacy.screen_name) || '');
      const cover = String(media[0].media_url_https || '');
      const title = text ? text.slice(0, 120) : (screen ? '@' + screen : 'X ' + id);
      return {
        id, title,
        cover: /^https:\/\//i.test(cover) ? cover : '',
        coverAspect: 16 / 9,
        url: ORIGIN + '/i/status/' + id,
        description: text,
        authors: name || screen ? [name || '@' + screen] : [],
        mediaKind: 'video', language: '',
        tags: [],
        chapters: media.length > 1 ? media.map((_, i) => ({ id: String(i + 1), title: 'วิดีโอ ' + (i + 1) })) : null,
      };
    },

    async videos(value, episodeId) {
      const id = validId(value);
      const r = this.status_(await this.tweet(id));
      const media = this.mediaOf(r);
      if (!media.length) throw Park.error('UNSUPPORTED', 'ทวีตนี้ไม่มีวิดีโอ');
      const n = Math.floor(Number(episodeId));
      const m = media[n >= 1 && n <= media.length ? n - 1 : 0];
      const list = this.variants(m);
      if (!list.length) throw Park.error('UNSUPPORTED', 'ทวีตนี้ไม่มีไฟล์วิดีโอให้โหลด');
      return list;
    },
  });
})();
