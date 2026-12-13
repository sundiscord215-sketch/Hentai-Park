/// Shared player controls for web players whose <video> sits inside (nested, cross-origin) frames.
///
/// Injected into every frame at document start. The frame that holds the big <video> draws the same
/// control layer as the Anifume plugin (tap to show/hide, back/forward 10 s, play/pause, draggable
/// seek bar, fullscreen request). Frames talk through postMessage; the top frame exposes the usual
/// `window.__pkState` / `window.__pkCmd` / `window.__pkPlay` that the web player page polls.
const frameUiScript = r'''
(function(){
  if (window.__pkfu) return;
  window.__pkfu = 1;
  var isTop = window === window.top;
  var P = '#A56BFF', D = '#1C1C1E';

  // ---------- messaging between frames ----------
  function kids(){
    var r = [];
    try {
      var f = document.getElementsByTagName('iframe');
      for (var i = 0; i < f.length; i++) { try { if (f[i].contentWindow) r.push(f[i].contentWindow); } catch (e) {} }
    } catch (e) {}
    return r;
  }
  function down(m){ kids().forEach(function(w){ try { w.postMessage(m, '*'); } catch (e) {} }); }
  var dbgMap = {};
  function emit(k, v){
    if (isTop) {
      if (k === 'state') window.__pkState = v; else if (k === 'cmd') window.__pkCmd = v; else if (k === 'dbg') dbgMap[v.h] = v;
    } else {
      try { window.parent.postMessage({ pkfu: 1, dir: 'up', k: k, v: v }, '*'); } catch (e) {}
    }
  }
  window.addEventListener('message', function(e){
    var d = e.data;
    if (!d || d.pkfu !== 1) return;
    if (d.dir === 'down') { handle(d); down(d); }
    else if (d.dir === 'up') { if (isTop) { if (d.k === 'state') window.__pkState = d.v; else if (d.k === 'cmd') window.__pkCmd = d.v; else if (d.k === 'dbg' && d.v) dbgMap[d.v.h] = d.v; } else { try { window.parent.postMessage(d, '*'); } catch (x) {} } }
  });

  if (isTop) {
    window.__pkCmd = '';
    window.__pkState = null;
    dbgMap[location.host] = { h: location.host, vn: 0, s: 0, rs: -1, jw: 0, w: window.innerWidth, b: 0, c: 0, cv: 'top' };
    window.__pkPlay = function(){ var m = { pkfu: 1, dir: 'down', k: 'play' }; handle(m); down(m); };
    // Keep the host page invisible from the first paint; only the player frame is shown.
    try {
      var hide = document.createElement('style');
      hide.textContent = 'html,body{background:#000!important}body *{visibility:hidden!important}iframe.__pkf,#__pkdbg{visibility:visible!important}';
      (document.head || document.documentElement).appendChild(hide);
      setTimeout(function(){ try { hide.remove(); } catch (e) {} }, 25000);
    } catch (e) {}
  }

  // ---------- the frame that owns the video ----------
  var ui = {}, shown = false, drag = false, hideTimer = null, built = false, autoDone = false;

  function video(){
    var vs = document.querySelectorAll('video'), best = null;
    for (var i = 0; i < vs.length; i++) {
      var v = vs[i];
      if (!best || (v.videoWidth * v.videoHeight) > (best.videoWidth * best.videoHeight) || (!best.currentSrc && v.currentSrc)) best = v;
    }
    return best;
  }
  function bigEnough(){
    var sw = (window.screen && window.screen.width) || 0;
    return window.innerWidth >= 240 && (sw === 0 || window.innerWidth >= sw * 0.7 || window.innerWidth >= window.innerHeight);
  }
  var userPaused = false, autoTry = 0, lastAuto = 0, tickN = 0;
  function kick(){
    try { if (window.jwplayer && window.jwplayer().play) window.jwplayer().play(true); } catch (e) {}
    var sels = ['.jw-icon-display', '.jw-display-icon-container', '.jw-display-icon-display', '.jwplayer .jw-media', '.plyr__control--overlaid', '.vjs-big-play-button', 'button[aria-label*="lay" i]', '.play-button', '.btn-play'];
    for (var i = 0; i < sels.length; i++) {
      var el = null;
      try { el = document.querySelector(sels[i]); } catch (e) {}
      if (el) { try { el.click(); } catch (e) {} try { fire(el); } catch (e) {} break; }
    }
    if (ui.layer) {
      var pe = ui.layer.style.pointerEvents;
      ui.layer.style.pointerEvents = 'none';
      var c = null;
      try { c = document.elementFromPoint(window.innerWidth / 2, window.innerHeight / 2); } catch (e) {}
      ui.layer.style.pointerEvents = pe || 'auto';
      if (c && c !== document.body && c !== document.documentElement) { try { c.click(); } catch (e) {} }
    }
  }
  function playIt(){
    var v = video();
    if (v && (v.currentSrc || v.src)) {
      try { v.muted = false; var r = v.play(); if (r && r.catch) r.catch(function(){}); } catch (e) {}
    } else {
      kick();
    }
  }
  function handle(d){
    if (d.k === 'play' && built) playIt();
  }
  function fmt(t){ if (!isFinite(t)) t = 0; t = Math.floor(t); var m = Math.floor(t / 60), s = t % 60; return (m < 10 ? '0' : '') + m + ':' + (s < 10 ? '0' : '') + s; }
  function mk(tag, css, html){ var e = document.createElement(tag); e.style.cssText = css; if (html) e.innerHTML = html; return e; }
  function icon(kind){
    if (kind === 'play') return '<svg width="30" height="30" viewBox="0 0 24 24"><path d="M8 5v14l11-7z" fill="' + D + '"/></svg>';
    if (kind === 'pause') return '<svg width="30" height="30" viewBox="0 0 24 24"><rect x="6" y="5" width="4" height="14" rx="1" fill="' + D + '"/><rect x="14" y="5" width="4" height="14" rx="1" fill="' + D + '"/></svg>';
    var back = kind === 'back';
    return '<svg width="44" height="44" viewBox="0 0 24 24" fill="none" stroke="#F2F2F7" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">' +
      (back ? '<path d="M4 12a8 8 0 1 0 2.4-5.7"/><path d="M4 4v4h4"/>' : '<path d="M20 12a8 8 0 1 1-2.4-5.7"/><path d="M20 4v4h-4"/>') +
      '<text x="12" y="15.5" text-anchor="middle" font-size="8" font-weight="700" fill="#F2F2F7" stroke="none" font-family="sans-serif">10</text></svg>';
  }
  function hasSrc(){ var v = video(); return !!v && !!(v.currentSrc || v.src) && v.readyState > 0; }
  function setShown(on){
    if (on && !hasSrc()) on = false;
    shown = on;
    if (ui.spin && on) ui.spin.style.display = 'none';
    ui.box.style.opacity = on ? '1' : '0';
    ui.box.style.visibility = on ? 'visible' : 'hidden';
    clearTimeout(hideTimer);
    var vv = video();
    if (on) hideTimer = setTimeout(function(){ if (!drag) setShown(false); }, vv && !vv.paused ? 2000 : 3500);
  }
  function bump(){ if (shown) setShown(true); }
  function btn(html, css, fn){
    var b = mk('div', 'pointer-events:auto;display:flex;align-items:center;justify-content:center;' + css, html);
    b.addEventListener('click', function(e){ e.stopPropagation(); fn(); bump(); });
    return b;
  }
  function build(){
    built = true;
    var st = document.createElement('style');
    st.textContent = '@keyframes __pkspin{to{transform:rotate(360deg)}}' +
      '.jw-controls,.jw-controlbar,.jw-display,.jw-display-container,.jw-controls-backdrop,.jw-title,.jw-nextup-container,.jw-settings-menu,.jw-logo,.jw-rightclick,.jw-preview,.jw-spinner,.jw-error{display:none!important}';
    (document.head || document.documentElement).appendChild(st);
    ui.layer = mk('div', 'position:fixed;left:0;top:0;width:100vw;height:100vh;z-index:2147483647;pointer-events:auto;background:transparent;-webkit-tap-highlight-color:transparent;font-family:sans-serif;');
    ui.layer.addEventListener('click', function(){ setShown(!shown); });
    ui.spin = mk('div', 'position:absolute;left:50%;top:50%;width:44px;height:44px;margin:0;box-sizing:border-box;translate:-50% -50%;border:4px solid rgba(255,255,255,.25);border-top-color:' + P + ';border-radius:50%;animation:__pkspin .9s linear infinite;pointer-events:none;display:none;');
    ui.layer.appendChild(ui.spin);
    ui.box = mk('div', 'position:absolute;left:0;top:0;right:0;bottom:0;opacity:0;visibility:hidden;transition:opacity .2s;background:transparent;');
    var mid = mk('div', 'position:absolute;left:0;right:0;top:50%;transform:translateY(-50%);display:flex;align-items:center;justify-content:center;gap:34px;');
    mid.appendChild(btn(icon('back'), 'width:56px;height:56px;', function(){ var v = video(); if (v) v.currentTime = Math.max(0, v.currentTime - 10); }));
    ui.play = btn(icon('pause'), 'width:52px;height:52px;border-radius:50%;background:' + P + ';opacity:.92;', function(){ var v = video(); if (v) { if (v.paused) { userPaused = false; playIt(); } else { userPaused = true; v.pause(); } } else { playIt(); } });
    mid.appendChild(ui.play);
    mid.appendChild(btn(icon('fwd'), 'width:56px;height:56px;', function(){ var v = video(); if (v) v.currentTime = v.currentTime + 10; }));
    ui.box.appendChild(mid);
    var bot = mk('div', 'position:absolute;left:12px;right:12px;bottom:6px;display:flex;align-items:center;gap:10px;color:#F2F2F7;font-size:12px;');
    ui.cur = mk('span', 'min-width:38px;', '00:00');
    ui.bar = mk('div', 'flex:1;height:44px;display:flex;align-items:center;pointer-events:auto;touch-action:none;');
    var track = mk('div', 'flex:1;height:4px;background:#48484A;border-radius:2px;position:relative;');
    ui.fill = mk('div', 'height:4px;width:0;background:' + P + ';border-radius:2px;');
    ui.knob = mk('div', 'position:absolute;top:-5px;left:0;width:14px;height:14px;margin-left:-7px;border-radius:50%;background:' + P + ';');
    track.appendChild(ui.fill); track.appendChild(ui.knob); ui.bar.appendChild(track);
    function ratio(e){
      var r = track.getBoundingClientRect();
      var x = (e.touches && e.touches[0] ? e.touches[0].clientX : (e.changedTouches && e.changedTouches[0] ? e.changedTouches[0].clientX : e.clientX));
      return Math.max(0, Math.min(1, (x - r.left) / r.width));
    }
    var last = 0;
    function paint(q){ var v = video(); ui.fill.style.width = (q * 100) + '%'; ui.knob.style.left = (q * 100) + '%'; if (v && v.duration) ui.cur.textContent = fmt(q * v.duration); }
    ui.bar.addEventListener('touchstart', function(e){ e.stopPropagation(); drag = true; clearTimeout(hideTimer); last = ratio(e); paint(last); }, { passive: true });
    ui.bar.addEventListener('touchmove', function(e){ e.stopPropagation(); if (drag) { last = ratio(e); paint(last); } }, { passive: true });
    ui.bar.addEventListener('touchend', function(e){ e.stopPropagation(); if (!drag) return; drag = false; var v = video(); if (v && v.duration) v.currentTime = last * v.duration; setShown(true); }, { passive: true });
    ui.bar.addEventListener('click', function(e){ e.stopPropagation(); var v = video(); if (v && v.duration) v.currentTime = ratio(e) * v.duration; bump(); });
    ui.dur = mk('span', 'min-width:38px;text-align:right;', '00:00');
    bot.appendChild(ui.cur); bot.appendChild(ui.bar); bot.appendChild(ui.dur);
    bot.appendChild(btn('<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="#F2F2F7" stroke-width="2" stroke-linecap="round"><path d="M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5"/></svg>', 'width:44px;height:44px;', function(){ emit('cmd', 'fs'); }));
    ui.box.appendChild(bot);
    ui.layer.appendChild(ui.box);
    (document.body || document.documentElement).appendChild(ui.layer);
    setShown(true);
  }
  function bigChild(){
    var f = document.getElementsByTagName('iframe');
    for (var i = 0; i < f.length; i++) {
      try {
        if (f[i].offsetWidth >= window.innerWidth * 0.6 && f[i].offsetHeight >= window.innerHeight * 0.5 && getComputedStyle(f[i]).display !== 'none') return true;
      } catch (e) {}
    }
    return false;
  }
  function dx(){
    try {
      var st = '';
      try { st = window.jwplayer && window.jwplayer().getState ? window.jwplayer().getState() : '-'; } catch (e) { st = 'err'; }
      var ic = document.querySelector('.jw-icon-display,.jw-display-icon-container') ? 1 : 0;
      var v = video();
      return 'st:' + st + ' ic' + ic + ' at' + autoTry + (userPaused ? ' up' : '') + (v ? ' p' + (v.paused ? 1 : 0) + ' m' + (v.muted ? 1 : 0) : '');
    } catch (e) { return ''; }
  }
  function tick(){
    try {
      tickN++;
      var v = video();
      var jw = !!document.querySelector('.jwplayer');
      var child = bigChild();
      var vis = !!v && v.offsetWidth >= window.innerWidth * 0.6;
      var candidate = !child && bigEnough() && (vis || jw);
      if (tickN % 4 === 1) emit('dbg', { h: location.host, vn: document.getElementsByTagName('video').length, s: v && (v.currentSrc || v.src) ? 1 : 0, rs: v ? v.readyState : -1, jw: jw ? 1 : 0, w: window.innerWidth, b: built ? 1 : 0, c: child ? 1 : 0, cv: coverCode, x: dx() });
      if (built && !candidate) {
        try { ui.layer.remove(); } catch (e) {}
        built = false; ui = {};
        return;
      }
      if (!built) {
        if (!candidate) return;
        build();
      }
      var ready = !!v && v.readyState >= 3;
      if (!hasSrc() && shown) setShown(false);
      ui.spin.style.display = (ready || shown) ? 'none' : 'block';
      if (v) {
        if (!drag) {
          ui.cur.textContent = fmt(v.currentTime);
          var q = v.duration ? Math.min(1, v.currentTime / v.duration) : 0;
          ui.fill.style.width = (q * 100) + '%'; ui.knob.style.left = (q * 100) + '%';
        }
        ui.dur.textContent = fmt(v.duration);
        ui.play.innerHTML = icon(v.paused ? 'play' : 'pause');
        if (!v.paused) autoTry = 99;
      } else {
        ui.play.innerHTML = icon('play');
      }
      if (!userPaused && autoTry < 6 && Date.now() - lastAuto > 1500 && (!v || v.paused)) {
        autoTry++; lastAuto = Date.now(); playIt();
      }
      emit('state', { ql: 0, ex: v ? 1 : 0, ui: shown, src: v ? (v.currentSrc || v.src || '') : '', rs: v ? v.readyState : -1, ns: v ? v.networkState : -1, err: v && v.error ? v.error.code : 0, paused: v ? v.paused : true, t: v ? v.currentTime : 0 });
    } catch (e) {}
  }
  setInterval(tick, 400);
  var tried = {}, lastSwitch = 0;
  function failover(){
    try {
      var pe = document.getElementById('pop-error');
      if (!pe) return;
      var shown = pe.classList.contains('in') || getComputedStyle(pe).display === 'block';
      if (!shown || Date.now() - lastSwitch < 4000) return;
      var order = ['sv-s3', 'sv-sb', 'sv-ab', 'sv-d2'];
      var pick = null;
      for (var i = 0; i < order.length && !pick; i++) { var li = document.getElementById(order[i]); if (li && !tried[order[i]]) pick = li; }
      if (!pick) { var all = document.querySelectorAll('.list-servers li.btn-sv'); for (var j = 0; j < all.length && !pick; j++) if (!tried[all[j].id]) pick = all[j]; }
      if (!pick) return;
      lastSwitch = Date.now();
      tried[pick.id] = 1;
      try { if (window.jQuery) window.jQuery('#pop-error').modal('hide'); } catch (e) {}
      pe.style.display = 'none';
      pick.click();
    } catch (e) {}
  }
  setInterval(failover, 700);
  var coverN = 0, coverFn = false, coverClicks = 0, coverCode = '';
  function fire(el){
    try {
      var r = el.getBoundingClientRect(), x = r.left + r.width / 2, y = r.top + r.height / 2;
      ['pointerdown', 'mousedown', 'pointerup', 'mouseup', 'click'].forEach(function(t){
        el.dispatchEvent(new MouseEvent(t, { bubbles: true, cancelable: true, view: window, clientX: x, clientY: y }));
      });
    } catch (e) {}
  }
  function cover(){
    try {
      if (coverN > 60) return;
      var hasFn = typeof window.startPlayEmbed === 'function';
      var cov = document.querySelector('.embed-lazy-cover,[class*="lazy-cover"],[id*="lazy-cover"]');
      if (!hasFn && !cov) return;
      coverN++;
      if (hasFn && !coverFn) {
        coverFn = true;
        var st = document.createElement('style');
        st.textContent = '#vast-ad-overlay{display:none!important}';
        (document.head || document.documentElement).appendChild(st);
        window.showVastAd = function(){ try { window.startActualPlayback(); } catch (e) {} };
        // Remember which servers were tried (the page's own order is: main, OK, Abyss, GD).
        ['loadMovieServer', 'loadServer', 'loadEpisodeServer'].forEach(function(fn){
          var f0 = window[fn];
          if (typeof f0 !== 'function') return;
          window[fn] = function(){
            for (var i = arguments.length - 1; i >= 0; i--) { if (typeof arguments[i] === 'string' && /^[a-z0-9]{2,3}$/i.test(arguments[i])) { tried['sv-' + arguments[i]] = 1; break; } }
            return f0.apply(this, arguments);
          };
        });
        try { window.startPlayEmbed(); } catch (e) {}
      }
      var vis = cov && cov.offsetWidth > 0 && getComputedStyle(cov).display !== 'none' && getComputedStyle(cov).visibility !== 'hidden';
      if (vis && coverClicks < 8) {
        coverClicks++;
        fire(cov);
        var pb = cov.querySelector('button,svg,[class*="play"]');
        if (pb) fire(pb);
      }
      coverCode = (hasFn ? 'F' : 'f') + (cov ? (vis ? 'V' : 'h') : 'x') + coverClicks;
      emit('dbg', { h: location.host, cv: coverCode, vn: 0, s: 0, rs: -1, jw: 0, w: window.innerWidth, b: 0, c: 0 });
    } catch (e) {}
  }
  setInterval(cover, 300);
})();
''';
