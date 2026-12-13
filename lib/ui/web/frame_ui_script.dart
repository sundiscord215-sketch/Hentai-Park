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
  function emit(k, v){
    if (isTop) {
      if (k === 'state') window.__pkState = v; else if (k === 'cmd') window.__pkCmd = v;
    } else {
      try { window.parent.postMessage({ pkfu: 1, dir: 'up', k: k, v: v }, '*'); } catch (e) {}
    }
  }
  window.addEventListener('message', function(e){
    var d = e.data;
    if (!d || d.pkfu !== 1) return;
    if (d.dir === 'down') { handle(d); down(d); }
    else if (d.dir === 'up') { if (isTop) { if (d.k === 'state') window.__pkState = d.v; else if (d.k === 'cmd') window.__pkCmd = d.v; } else { try { window.parent.postMessage(d, '*'); } catch (x) {} } }
  });

  if (isTop) {
    window.__pkCmd = '';
    window.__pkState = null;
    window.__pkPlay = function(){ var m = { pkfu: 1, dir: 'down', k: 'play' }; handle(m); down(m); };
    // Keep the host page invisible from the first paint; only the player frame is shown.
    try {
      var hide = document.createElement('style');
      hide.textContent = 'html,body{background:#000!important}body *{visibility:hidden!important}iframe.__pkf{visibility:visible!important}';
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
  function playIt(){
    var v = video();
    if (!v) return;
    try { v.muted = false; var r = v.play(); if (r && r.catch) r.catch(function(){}); } catch (e) {}
    try { if (v.paused && window.jwplayer) window.jwplayer().play(true); } catch (e) {}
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
  function setShown(on){
    shown = on;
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
    ui.spin = mk('div', 'position:absolute;left:50%;top:50%;width:44px;height:44px;margin:-22px 0 0 -22px;border:4px solid rgba(255,255,255,.25);border-top-color:' + P + ';border-radius:50%;animation:__pkspin .9s linear infinite;pointer-events:none;display:none;');
    ui.layer.appendChild(ui.spin);
    ui.box = mk('div', 'position:absolute;left:0;top:0;right:0;bottom:0;opacity:0;visibility:hidden;transition:opacity .2s;background:transparent;');
    var mid = mk('div', 'position:absolute;left:0;right:0;top:50%;transform:translateY(-50%);display:flex;align-items:center;justify-content:center;gap:34px;');
    mid.appendChild(btn(icon('back'), 'width:56px;height:56px;', function(){ var v = video(); if (v) v.currentTime = Math.max(0, v.currentTime - 10); }));
    ui.play = btn(icon('pause'), 'width:52px;height:52px;border-radius:50%;background:' + P + ';opacity:.92;', function(){ var v = video(); if (v) { if (v.paused) playIt(); else v.pause(); } });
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
  function tick(){
    try {
      var v = video();
      if (!built) {
        if (!v || !bigEnough()) return;
        build();
      }
      var ready = !!v && v.readyState >= 3;
      ui.spin.style.display = ready ? 'none' : 'block';
      if (v) {
        if (!drag) {
          ui.cur.textContent = fmt(v.currentTime);
          var q = v.duration ? Math.min(1, v.currentTime / v.duration) : 0;
          ui.fill.style.width = (q * 100) + '%'; ui.knob.style.left = (q * 100) + '%';
        }
        ui.dur.textContent = fmt(v.duration);
        ui.play.innerHTML = icon(v.paused ? 'play' : 'pause');
        if (!autoDone && v.readyState >= 2) { autoDone = true; if (v.paused) playIt(); }
      }
      emit('state', { ql: 0, ex: v ? 1 : 0, ui: shown, src: v ? (v.currentSrc || v.src || '') : '', rs: v ? v.readyState : -1, ns: v ? v.networkState : -1, err: v && v.error ? v.error.code : 0, paused: v ? v.paused : true, t: v ? v.currentTime : 0 });
    } catch (e) {}
  }
  setInterval(tick, 400);
})();
''';
