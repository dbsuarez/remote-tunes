/// The page guests open from the QR code: their name, a search for songs and a songbook to leaf through, the list of what is coming. Plain HTML and
/// JavaScript, served by the phone itself (nothing is loaded from the internet).
library;

const partyPage = r'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Karaoke</title>
<style>
  :root { color-scheme: dark; --bg:#10161b; --card:#1a232b; --ink:#eef3f6; --dim:#8da0ad; --accent:#2ec4b6; --warn:#ff6b6b; }
  [hidden] { display:none !important; }
  * { box-sizing: border-box; }
  body { margin:0; font-family: system-ui, sans-serif; background:var(--bg); color:var(--ink); }
  header { padding:14px 16px; background:var(--card); position:sticky; top:0; z-index:2; }
  h1 { margin:0; font-size:18px; }
  .sub { color:var(--dim); font-size:13px; margin-top:2px; }
  main { padding:12px 16px 130px; max-width:560px; margin:0 auto; }
  input { width:100%; padding:12px 14px; border-radius:12px; border:1px solid #2b3945; background:#0d1216; color:var(--ink); font-size:16px; }
  button { border:0; border-radius:10px; padding:10px 14px; background:var(--accent); color:#04201d; font-weight:700; font-size:15px; }
  button.ghost { background:transparent; color:var(--dim); border:1px solid #2b3945; }
  .row { display:flex; align-items:center; gap:10px; padding:10px 0; border-bottom:1px solid #202c35; }
  .row .t { flex:1; min-width:0; }
  .row .t b, .row .t span { display:block; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .row .t span { color:var(--dim); font-size:13px; }
  .num { color:var(--accent); font-variant-numeric: tabular-nums; font-size:13px; width:6ch; flex:none; text-align:right; }
  .now { background:var(--card); border-radius:14px; padding:12px 14px; margin:12px 0; }
  .now small { color:var(--dim); display:block; }
  .ready { background:#ffc107; color:#000; border-radius:14px; padding:12px 14px; margin:12px 0; text-align:center; animation:pulse 1.2s ease-in-out infinite alternate; }
  .ready b { font-size:1.3em; display:block; }
  @keyframes pulse { from { transform:scale(1); } to { transform:scale(1.03); } }
  #mine { margin-top:10px; }
  #stopask small { margin-bottom:8px; }
  #stopyes { background:var(--warn); color:#2b0505; }
  textarea { width:100%; margin:8px 0; padding:10px; border-radius:12px; border:1px solid #2b3945; background:#0d1216; color:var(--ink); font:14px system-ui, sans-serif; }
  .menu hr { border:0; border-top:1px solid #34444f; margin:6px 4px; }
  .row.gone { opacity:.5; }
  .msg { color:var(--warn); min-height:20px; margin:8px 0; font-size:14px; }
  .msg.ok { color:var(--accent); }
  .toast { position:fixed; left:12px; right:12px; bottom:84px; max-width:536px; margin:0 auto; padding:14px 16px; border-radius:14px; background:#3a1d1d; color:#ffd2cc; border:1px solid #7a3a34; font-size:16px; font-weight:600; box-shadow:0 6px 24px rgba(0,0,0,.5); z-index:5; }
  .toast.ok { background:#10372f; color:#baf5e8; border-color:#1f6f5e; }
  .yt { display:flex; gap:8px; margin:8px 0; }
  .yt > * { flex:1; text-align:center; }
  a.go { border-radius:10px; padding:10px 14px; background:#ff4040; color:#fff; font-weight:700; font-size:15px; text-decoration:none; }
  .row img { width:80px; height:45px; object-fit:cover; border-radius:8px; background:#202c35; flex:none; }
  /* A video's name is long and its picture takes room: two lines for it. */
  .row.video { gap:8px; }
  .row.video img { width:64px; height:36px; }
  .row.video .t b { white-space:normal; display:-webkit-box; -webkit-box-orient:vertical; -webkit-line-clamp:2; font-size:14px; }
  /* Small buttons of a song: a star to save it, a plus to reserve it. */
  .row button.star, .row button.add { width:42px; height:42px; padding:0; flex:none; line-height:1; }
  button.star { font-size:17px; }
  button.add { font-size:24px; }
  button.add.done { font-size:18px; }
  button.star.on { color:#ffd43b; border-color:#ffd43b; background:rgba(255,212,59,.16); }
  .favbar { display:flex; align-items:center; justify-content:space-between; gap:10px; position:relative; margin:10px 0 2px; }
  .menu { position:absolute; right:0; top:100%; margin-top:6px; min-width:220px; padding:6px; border-radius:14px; background:#22303a; border:1px solid #34444f; box-shadow:0 10px 30px rgba(0,0,0,.6); z-index:4; }
  .menu button { display:flex; gap:10px; width:100%; padding:13px 12px; background:transparent; color:var(--ink); font-weight:500; text-align:left; }
  .menu button::before { content:''; width:16px; flex:none; color:var(--accent); }
  .menu button.on { color:var(--accent); font-weight:700; }
  .menu button.on::before { content:'✓'; }
  button.done { background:#1f6f5e; color:#baf5e8; }
  button:disabled { opacity:.7; }
  /* The two halves of the page, at the bottom where the thumb is. */
  nav { position:fixed; left:0; right:0; bottom:0; z-index:3; display:flex; background:var(--card); border-top:1px solid #2b3945; padding-bottom:env(safe-area-inset-bottom); }
  nav button { flex:1; display:flex; flex-direction:column; align-items:center; gap:3px; padding:9px 0 11px; border-radius:0; background:transparent; color:var(--dim); font-size:13px; }
  nav button.on { color:var(--accent); }
  nav svg, #maintabs svg { width:24px; height:24px; flex:none; fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
  nav .badge { display:inline-block; min-width:18px; margin-left:6px; padding:1px 5px; border-radius:9px; background:#2b3945; color:var(--ink); font-size:12px; }
  nav .badge.hot { background:#ffd43b; color:#2b2300; }
  .tabs { display:flex; gap:8px; margin:10px 0; }
  .tabs button { flex:1; background:var(--card); color:var(--dim); }
  .tabs button.on { background:var(--accent); color:#04201d; }
  /* Icons only; the open one also says its name, as a phone has no pointer to hover for a tooltip. */
  #share button, #carry button { margin:6px 2px 0 0; }
  #maintabs button { display:flex; align-items:center; justify-content:center; gap:8px; min-height:46px; padding:10px; }
  #maintabs button.on { flex:2; }
  #maintabs button:not(.on) span { display:none; }
  #letters { display:flex; gap:6px; overflow-x:auto; padding:8px 0; }
  #letters button { padding:8px 12px; min-width:40px; background:var(--card); color:var(--ink); }
  #letters button.on { background:var(--accent); color:#04201d; }
  .pager { display:flex; align-items:center; justify-content:space-between; gap:10px; margin:12px 0; color:var(--dim); font-size:14px; }
  .pager button { background:var(--card); color:var(--ink); }
  .pager button:disabled { opacity:.35; }
  .alert { margin-top:10px; padding:12px 14px; border-radius:12px; background:#5c1f1f; color:#ffe1dc; font-size:15px; font-weight:700; }
  .alert.wait { background:#4a3a12; color:#ffe9b0; }
  #extras .end { color:var(--dim); font-size:13px; flex:none; }
  #extras .place { width:26px; text-align:center; font-weight:700; color:var(--dim); flex:none; }
  #extras .place.p1 { color:#ffd54f; } #extras .place.p2 { color:#cfd8dc; } #extras .place.p3 { color:#ffab73; }
  #qr { width:210px; max-width:70%; margin:10px auto; }
  #qr svg { display:block; width:100%; height:auto; border-radius:10px; }
  #joinurl { word-break:break-all; text-align:center; }
  #invite p { text-align:center; }
  .favbtns { display:flex; gap:8px; }
  #older .row .t span { white-space:normal; }
  h2 { font-size:14px; letter-spacing:.08em; text-transform:uppercase; color:var(--dim); margin:18px 0 4px; }
</style>
</head>
<body>
<header><h1 id="party">Karaoke</h1><div class="sub" id="sub">Join and pick your songs</div><div class="alert" id="alert" role="alert" hidden></div></header>
<main>
  <section id="join">
    <p>Your name, so everyone knows whose song is next.</p>
    <input id="name" maxlength="20" placeholder="Your name" autocomplete="nickname">
    <p><button id="go">Join</button></p>
    <div class="msg" id="joinmsg"></div>
  </section>
  <section id="app" hidden>
   <div class="ready" id="ready" hidden><b>Get ready!</b>Your song is next.</div>
   <div id="overview" hidden>
    <div class="favbar" id="mebar"><span class="sub">Singing as <b id="mename"></b></span><button class="ghost" id="rename">Change name</button></div>
    <div class="now"><div id="now"></div>
      <div id="mine" hidden><button class="ghost" id="stop">Stop my turn</button>
        <div id="stopask" hidden><small>The next song will play. There is no score for this one.</small><button id="stopyes">Yes, stop</button> <button class="ghost" id="stopno">Keep singing</button></div>
      </div>
    </div>
    <div id="reportbox" hidden><button class="ghost" id="report">Something wrong with this song?</button></div>
    <div class="now" id="reasons" hidden><small>What is wrong?</small><div id="reasonlist"></div></div>
    <div class="now" id="vote" hidden>
      <small>Give the singer a score</small>
      <input id="score" type="range" min="0" max="100" value="80">
      <p><b id="scoreval">80</b> <button id="send">Send score</button></p>
      <div class="msg ok" id="votemsg"></div>
    </div>
    <div class="now" id="last" hidden></div>
    <h2>Coming up</h2>
    <div id="queue"></div>
    <div id="extras"></div>
    <div class="now" id="invite" hidden><small>Bring a friend: they scan this, on the same Wi-Fi</small><div id="qr"></div><p class="sub" id="joinurl"></p><p><button id="sharelink" hidden>Share the link</button> <button class="ghost" id="copylink">Copy the link</button></p></div>
   </div>
   <div id="songs">
    <div class="now" id="welcome" hidden><b id="welcometext"></b><p class="sub" id="welcomelist"></p><button id="welcomeyes">Add them</button> <button class="ghost" id="welcomeno">Not mine</button></div>
    <div class="tabs" id="maintabs"><button id="tab-search" title="Search" aria-label="Search" class="on"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L21 21"/></svg><span>Search</span></button><button id="tab-book" title="Songbook" aria-label="Songbook"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 6C10 4.5 6.500 4 3 4v14.500c3.500 0 7 .5 9 2 2-1.500 5.500-2 9-2V4c-3.500 0-7 .5-9 2zM12 6v14.500"/></svg><span>Songbook</span></button><button id="tab-fav" title="Saved" aria-label="Saved"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3l2.800 5.700 6.200.9-4.500 4.400 1.100 6.200L12 17.300 6.400 20.200l1.100-6.200L3 9.600l6.200-.9z"/></svg><span>Saved</span></button><button id="tab-yt" title="YouTube" aria-label="YouTube" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="2.500" y="5" width="19" height="14" rx="4"/><path d="M10 9l5 3-5 3z" fill="currentColor"/></svg><span>YouTube</span></button></div>
    <div id="searchbox"><input id="q" placeholder="Search a title, an artist or a number" type="search"></div>
    <div id="bookbox" hidden>
      <div class="tabs"><button id="by-title" class="on">By title</button><button id="by-artist">By artist</button></div>
      <div id="letters"></div>
    </div>
    <div id="ytbox" hidden>
      <input id="yq" placeholder="Search a song, or paste a YouTube link" type="search">
      <div class="yt"><button id="ygo" hidden>Search here</button><a class="go" id="yopen" target="_blank" rel="noopener" href="https://www.youtube.com/results?search_query=karaoke">Find it on YouTube</a></div>
      <div class="sub">On YouTube, open the video, tap <b>Share</b>, then <b>Copy link</b>. Come back and paste it in the box above.</div>
    </div>
    <div class="sub" id="quota"></div>
    <div class="msg" id="msg"></div>
    <div id="results"></div>
    <div id="bookrows" hidden></div>
    <div id="favbox" hidden>
      <div class="tabs" id="favtabs" hidden><button id="favmine" class="on">Mine</button><button id="favshared">Shared</button></div>
      <div class="favbar" id="favbar"><span class="sub" id="favcount"></span><span class="favbtns"><button class="ghost" id="favsort" aria-haspopup="menu" aria-expanded="false"></button><button class="ghost" id="favmore" aria-haspopup="menu" aria-expanded="false">Share ⋮</button></span><div class="menu" id="favmenu" role="menu" hidden></div><div class="menu" id="moremenu" role="menu" hidden></div></div>
      <div class="now" id="share" hidden><b>Share my list</b><p class="sub" id="sharetext"></p><input id="sharename" maxlength="40" placeholder="A name for the list"><p><button id="shareall">Share with everyone</button> <button class="ghost" id="sharehost">Give to the host</button> <button class="ghost" id="shareclose">Close</button></p></div>
      <div class="now" id="older" hidden><b>Your lists the host keeps</b><p class="sub">Saved songs of yours from other days (the host keeps them under your name).</p><div id="olderrows"></div><button class="ghost" id="olderclose">Close</button></div>
      <div class="now" id="carry" hidden><small id="carrytext"></small><textarea id="carrybox" rows="6"></textarea><button id="carrygo"></button> <button class="ghost" id="carryclose">Close</button></div>
      <div id="favrows"></div>
      <div id="sharedrows" hidden></div>
    </div>
    <div id="ytrows" hidden></div>
    <div class="pager" id="pager" hidden><button id="prev">Previous</button><span id="pageinfo"></span><button id="next">Next</button></div>
   </div>
   <nav>
    <button id="nav-overview"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h9"/></svg><span>Overview<b class="badge" id="badge" hidden></b></span></button>
    <button id="nav-songs"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 18V5l11-2v13"/><circle cx="6.500" cy="18" r="2.500"/><circle cx="17.500" cy="16" r="2.500"/></svg><span>Songs</span></button>
   </nav>
  </section>
</main>
<div class="toast" id="toast" role="status" aria-live="polite" hidden></div>
<script>
(function () {
  var room = new URLSearchParams(location.search).get('r') || '';
  // The guest's pass, kept in this browser. Without a party code it is the same at every party; a pass kept under a code
  // (from before the code was turned off) is tried too, so the guest goes on under the same name.
  var tokenKey = room ? 'party-token-' + room : 'party-token';
  var token = localStorage.getItem(tokenKey) || '';
  var oldTokens = [];
  if (!room) { try { for (var i = 0; i < localStorage.length; i++) { var k = localStorage.key(i); if (k && k.indexOf('party-token-') === 0 && localStorage.getItem(k)) oldTokens.push(k); } } catch (e) {} }
  function keepToken(t) { token = t; try { localStorage.setItem(tokenKey, t); } catch (e) {} }
  var $ = function (id) { return document.getElementById(id); };
  function api(path, body) {
    var url = '/api/' + path + (path.indexOf('?') < 0 ? '?' : '&') + 'r=' + encodeURIComponent(room);
    var opt = body ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : {};
    // A phone that moved to another network can leave a request hanging: give up on it, and say so.
    var stop = window.AbortController ? new AbortController() : null, late = null;
    if (stop) { opt.signal = stop.signal; late = setTimeout(function () { stop.abort(); }, 8000); }
    return fetch(url, opt).then(function (r) { return r.json().then(function (j) {
      clearTimeout(late); j.status = r.status;
      if (j.gone) notice('gone'); else notice('');
      return j;
    }); }).catch(function (e) { clearTimeout(late); misses++; if (body || misses >= 2) notice('away'); throw e; });
  }
  // What is wrong with the party itself stays at the top until it is right again (a toast would be missed).
  var problem = '', misses = 0;
  function notice(what) {
    if (what !== 'away') misses = 0;
    if (what === problem) return;
    var was = problem; problem = what;
    var a = $('alert'); a.hidden = !what; a.className = 'alert' + (what === 'away' ? ' wait' : '');
    a.textContent = what === 'gone' ? 'The party has a new code. Scan the QR code on the screen again to go on.'
      : what === 'away' ? 'The karaoke cannot be reached. Check that your Wi-Fi is the same as before. Trying again…' : '';
    if (what === 'gone') { $('app').hidden = true; $('join').hidden = true; }
    else if (was === 'gone') show(!!token);
    if (what) { try { if (navigator.vibrate) navigator.vibrate([80, 60, 80]); } catch (e) {} }
  }
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined) e.textContent = text; return e; }
  var toastTimer = null;
  // The answer shows at the bottom of the screen, where it is seen wherever the page is scrolled to, and goes away by itself.
  function say(text, ok) {
    var m = $('msg'); m.textContent = text || ''; m.className = 'msg' + (ok ? ' ok' : '');
    var t = $('toast'); clearTimeout(toastTimer);
    if (!text) { t.hidden = true; return; }
    t.textContent = text; t.className = 'toast' + (ok ? ' ok' : ''); t.hidden = false;
    toastTimer = setTimeout(function () { t.hidden = true; }, ok ? 3500 : 6000);
    try { if (navigator.vibrate) navigator.vibrate(ok ? 30 : [60, 40, 60]); } catch (e) {}
  }
  function pad(n) { return String(n).padStart(6, '0'); }

  // The two halves: what is going on, and the songs. Each keeps its place when the other is looked at.
  var part = 'songs', places = { overview: 0, songs: 0 }, who = '';
  function half(which) {
    if (which !== part) { places[part] = window.scrollY; }
    var same = which === part; part = which;
    $('overview').hidden = which !== 'overview'; $('songs').hidden = which !== 'songs';
    $('nav-overview').className = which === 'overview' ? 'on' : ''; $('nav-songs').className = which === 'songs' ? 'on' : '';
    window.scrollTo(0, same ? 0 : places[which]);
    try { sessionStorage.setItem('party-half', which); } catch (e) {}
  }
  $('nav-overview').onclick = function () { half('overview'); extras(false); };
  // Another name (one that was theirs at another address is free again once that page is gone).
  $('rename').onclick = function () {
    var name = (window.prompt('Your name', who) || '').trim();
    if (!name || name === who) return;
    api('rename', { token: token, name: name }).then(function (j) {
      if (!j.ok) return say(j.error || 'Could not change it.');
      who = j.name; $('mename').textContent = who; say('You are ' + who + ' now.', true); refresh();
      // Saved songs kept under that name come back (when this phone has none yet).
      if (!favList().length) { setSavedId(''); savedOn = false; startSaved(); }
    }).catch(function () { say('The host cannot be reached. Try again.'); });
  };
  // Below the queue: songs to try, the most sung, the top scores, what was played lately, and the QR code to bring a friend.
  var extrasAt = 0;
  function extras(force) {
    if (!token || (!force && Date.now() - extrasAt < 60000)) return;
    extrasAt = Date.now();
    api('overview?token=' + encodeURIComponent(token)).then(function (j) {
      if (j.error) return;
      var box = $('extras'); box.textContent = '';
      (j.sections || []).forEach(function (sec) {
        box.appendChild(el('h2', '', sec.heading));
        sec.rows.forEach(function (r) {
          var row = el('div', 'row'), t = el('div', 't');
          if (sec.ranked) row.appendChild(el('span', 'place' + (r.n <= 3 ? ' p' + r.n : ''), String(r.n)));
          else row.appendChild(el('span', 'num', r.shown || pad(r.n)));
          t.appendChild(el('b', '', r.title)); t.appendChild(el('span', '', r.sub));
          row.appendChild(t);
          if (r.end) row.appendChild(el('span', 'end', r.end));
          if (!sec.ranked && r.n > 0) { var b = el('button'); addLook(b, ''); b.onclick = function () { reserve({ number: r.n, title: r.title, artist: r.sub }, b); }; row.appendChild(b); }
          box.appendChild(row);
        });
      });
      $('invite').hidden = !j.join;
      if (j.join) { $('qr').innerHTML = j.qr || ''; $('joinurl').textContent = j.join; invite = j.join; }
    }).catch(function () {});
  }
  var invite = '';
  $('sharelink').hidden = !navigator.share;
  $('sharelink').onclick = function () { navigator.share({ title: document.title, text: 'Join the karaoke: pick your songs here', url: invite }).catch(function () {}); };
  $('copylink').onclick = function () {
    var box = el('textarea'); box.value = invite; box.readOnly = true; box.style.position = 'fixed'; box.style.opacity = '0'; document.body.appendChild(box);
    box.select(); box.setSelectionRange(0, invite.length);
    var ok = false; try { ok = document.execCommand('copy'); } catch (e) {}
    document.body.removeChild(box);
    say(ok ? 'Copied. Paste it in a message to your friend.' : 'Hold the address above and choose Copy.', ok);
  };
  $('nav-songs').onclick = function () { half('songs'); };
  try { half(sessionStorage.getItem('party-half') === 'overview' ? 'overview' : 'songs'); } catch (e) { half('songs'); }

  function show(joined) { $('join').hidden = joined; $('app').hidden = !joined; if (joined) startSaved(); }

  $('go').onclick = function () {
    var name = $('name').value.trim();
    if (!name) { $('joinmsg').textContent = 'Type your name first.'; return; }
    api('join', { name: name }).then(function (j) {
      if (j.token) { keepToken(j.token); who = j.name; $('sub').textContent = 'Singing as ' + who; show(true); refresh(); }
      else { $('joinmsg').textContent = j.error || 'Could not join.'; }
    }).catch(function () { $('joinmsg').textContent = 'The host cannot be reached.'; });
  };

  // How a song is named to the host: by its number, or by its video.
  function ref(s, more) { var r = more || {}; r.token = token; if (s.video) r.video = s.video; else r.number = s.number; return r; }
  // The Reserve button is a plus: dots while it is sent, a tick when it is done.
  function addLook(btn, look) {
    if (!btn) return;
    btn.disabled = look !== ''; btn.className = 'add' + (look === 'done' ? ' done' : '');
    btn.textContent = look === 'busy' ? '…' : look === 'done' ? '✓' : '+';
    btn.title = look === 'busy' ? 'Reserving…' : look === 'done' ? 'Reserved' : 'Reserve'; btn.setAttribute('aria-label', btn.title);
  }
  function reserve(s, btn, again) {
    addLook(btn, 'busy');
    api('reserve', ref(s)).then(function (j) {
      // A video saved at another party: this host is told of it first.
      if (j.status === 404 && s.video && !again) {
        return api('ytlink', { token: token, url: 'https://www.youtube.com/watch?v=' + s.video }).then(function (l) {
          if (l.error) { say(l.error); addLook(btn, ''); return; }
          return reserve(s, btn, true);
        });
      }
      if (j.ok) {
        countFav(s);
        say('Reserved: ' + j.title + (j.position === 1 ? ' (next)' : ' (number ' + j.position + ')'), true);
        addLook(btn, 'done'); setTimeout(function () { addLook(btn, ''); }, 4000);
        refresh();
      } else {
        say(j.error || 'Could not reserve.');
        addLook(btn, '');
      }
    }).catch(function () {
      say('The host cannot be reached. Try again.');
      addLook(btn, '');
    });
  }
  function remove(s) { api('remove', ref(s)).then(function () { refresh(); }); }
  // A duet: the lines are shared out with the friend named (empty: sung alone again).
  function duet(s) {
    var name = prompt('Sing "' + s.title + '" with whom? Leave it empty to sing it alone.', s.with || '');
    if (name === null) return;
    api('duet', ref(s, { with: name.trim() })).then(function (j) { if (j.error) say(j.error); else refresh(); });
  }

  $('score').oninput = function () { $('scoreval').textContent = $('score').value; };
  $('send').onclick = function () {
    api('vote', { token: token, score: parseInt($('score').value, 10) }).then(function (j) {
      $('votemsg').textContent = j.ok ? 'Thanks! You can change it until the song ends.' : (j.error || 'Could not send.');
    });
  };

  function songRows(box, songs) {
    songs.forEach(function (s) {
      var row = el('div', s.video ? 'row video' : s.gone ? 'row gone' : 'row'), t = el('div', 't'), b = el('button');
      addLook(b, '');
      var star = el('button', 'ghost star');
      function paint() {
        var on = !!favs()[favKey(s)];
        star.textContent = on ? '★' : '☆'; star.className = 'ghost star' + (on ? ' on' : '');
        star.title = on ? 'Take out of favourites' : 'Favourite'; star.setAttribute('aria-pressed', on);
      }
      paint();
      star.onclick = function () { toggleFav(s); paint(); say(favs()[favKey(s)] ? 'Added to favourites' : 'Taken out of favourites', true); dropFromSaved(row, s); };
      t.appendChild(el('b', '', s.title)); t.appendChild(el('span', '', s.gone ? 'Not at this party' + (s.artist ? ' · ' + s.artist : '') : s.artist + (s.alt && !s.shown ? (s.artist ? ' · ' : '') + s.alt : '')));
      if (s.video) { var pic = el('img'); pic.alt = ''; pic.loading = 'lazy'; pic.src = 'https://i.ytimg.com/vi/' + s.video + '/mqdefault.jpg'; row.appendChild(pic); }
      else if (!s.gone) row.appendChild(el('span', 'num', s.shown || pad(s.number)));
      row.appendChild(t); row.appendChild(star); if (!s.gone) row.appendChild(b);
      b.onclick = function () { reserve(s, b); };
      box.appendChild(row);
    });
  }

  var timer = null;
  $('q').oninput = function () { clearTimeout(timer); timer = setTimeout(search, 250); };
  function search() {
    var q = $('q').value.trim();
    var box = $('results'); box.textContent = '';
    if (!q) return;
    api('songs?q=' + encodeURIComponent(q)).then(function (j) {
      box.textContent = '';
      songRows(box, j.songs || []);
      if (!(j.songs || []).length) box.appendChild(el('p', 'sub', j.error || 'Nothing found.'));
    }).catch(function () { box.textContent = ''; box.appendChild(el('p', 'msg', 'The karaoke cannot be reached. Try again.')); });
  }

  // YouTube songs: those sung here before, a search (with the host's key), or a link copied from YouTube.
  var now_ = 'search', ytTurn = 0, ytOn = false;
  function ytShow(songs, empty) {
    var box = $('ytrows'); box.textContent = '';
    songRows(box, songs);
    if (!songs.length && empty) box.appendChild(el('p', 'sub', empty));
  }
  function ytLink(t) { return /(youtu\.be\/|youtube\.com\/(watch|shorts|live|embed))/.test(t); }
  function ytAsk(path, body) {
    var turn = ++ytTurn; ytShow([], 'Looking…');
    body.token = token;
    api(path, body).then(function (j) { if (turn === ytTurn) ytShow(j.songs || [], j.error || 'Nothing found.'); })
      .catch(function () { if (turn === ytTurn) ytShow([], 'The karaoke cannot be reached. Try again.'); });
  }
  function ytTyped() {
    var q = $('yq').value.trim();
    $('yopen').href = 'https://www.youtube.com/results?search_query=' + encodeURIComponent((/karaoke/i.test(q) || ytLink(q) ? (ytLink(q) ? 'karaoke' : q) : q + ' karaoke').trim());
    if (ytLink(q)) return ytAsk('ytlink', { url: q });
    var turn = ++ytTurn;
    api('yt?q=' + encodeURIComponent(q)).then(function (j) {
      if (turn === ytTurn) ytShow(j.songs || [], q ? 'Not sung here before.' : 'YouTube songs sung at this party are kept here.');
    }).catch(function () {});
  }
  var ytTimer = null;
  $('yq').oninput = function () { clearTimeout(ytTimer); ytTimer = setTimeout(ytTyped, 400); };
  $('ygo').onclick = function () {
    var q = $('yq').value.trim();
    if (!q) return say('Type a song first.');
    clearTimeout(ytTimer);
    if (ytLink(q)) ytAsk('ytlink', { url: q }); else ytAsk('ytfind', { q: q });
  };

  // The songbook: by title or by artist, a letter at a time, a page at a time.
  var book = { by: 'title', letter: 'A', page: 0, pages: 1, open: false };
  function mode(which) {
    book.open = which === 'book';
    $('tab-search').className = which === 'search' ? 'on' : ''; $('tab-book').className = which === 'book' ? 'on' : ''; $('tab-fav').className = which === 'fav' ? 'on' : '';
    $('searchbox').hidden = which !== 'search'; $('results').hidden = which !== 'search';
    $('bookbox').hidden = which !== 'book'; $('bookrows').hidden = which !== 'book'; $('pager').hidden = which !== 'book';
    $('favbox').hidden = which !== 'fav'; favMenu(false); $('carry').hidden = true; $('share').hidden = true; $('older').hidden = true;
    $('tab-yt').className = which === 'yt' ? 'on' : ''; $('ytbox').hidden = which !== 'yt'; $('ytrows').hidden = which !== 'yt'; now_ = which;
    if (which === 'yt') ytTyped();
    if (which === 'book') leaf();
    if (which === 'fav') favSide(false);
  }
  // Favourites stay on this phone (in the browser), by song number, or by video.
  function favKey(s) { return s.video ? 'v:' + s.video : s.gone ? 't:' + s.title + '|' + s.artist : s.number; }
  function favs() { try { return JSON.parse(localStorage.getItem('party-favs') || '{}'); } catch (e) { return {}; } }
  function toggleFav(s) {
    var f = favs();
    var k = favKey(s);
    if (f[k]) delete f[k]; else f[k] = { number: s.number, shown: s.shown, video: s.video, title: s.title, artist: s.artist, at: Date.now(), times: 0, gone: s.gone, was: s.was };
    putFavs(f); keepSaved();
  }
  // A saved song that is reserved counts one more, for the order "Most reserved".
  function countFav(s) {
    var f = favs(), k = favKey(s);
    if (!f[k]) return;
    f[k].times = (f[k].times || 0) + 1;
    putFavs(f); keepSaved();
  }
  function putFavs(f) { try { localStorage.setItem('party-favs', JSON.stringify(f)); } catch (e) {} }
  function favList() { var f = favs(); return Object.keys(f).map(function (k) { return f[k]; }); }
  function reshow() { if (now_ === 'fav') showFavs(); }
  // A song taken out of favourites on the Saved tab leaves the list at once (the others stay where they are).
  function dropFromSaved(row, s) {
    if (now_ !== 'fav' || favs()[favKey(s)] || !row.parentNode) return;
    row.parentNode.removeChild(row);
    var left = $('favrows').querySelectorAll('.row').length;
    if (!left) return showFavs();
    $('favcount').textContent = left + (left === 1 ? ' song' : ' songs');
  }

  // The host keeps a copy of the saved songs: this browser has them only for the address the host has now.
  var savedOn = false, savedTimer = null;
  function savedId() { return localStorage.getItem('party-fav-id') || ''; }
  function setSavedId(id) { try { localStorage.setItem('party-fav-id', id); } catch (e) {} }
  function newId() { var s = ''; while (s.length < 20) s += Math.floor(Math.random() * 36).toString(36); return s; }
  function keepSaved() {
    clearTimeout(savedTimer);
    if (!token || !savedId()) return;
    savedTimer = setTimeout(function () { api('savedkeep', { token: token, id: savedId(), songs: favList().slice(0, 300) }).catch(function () {}); }, 1500);
  }
  function startSaved() {
    if (savedOn) return;
    savedOn = true;
    if (savedId()) { matchFavs().then(keepSaved, function () {}); return; }
    // The first time at this address: are there songs kept under this name?
    api('savedfind', { token: token }).then(function (j) {
      if (j.error) { savedOn = false; return; }
      var more = (j.songs || []).filter(function (s) { return !favList().some(function (x) { return x.title === s.title && (x.artist || '') === (s.artist || ''); }); });
      function done(id) { setSavedId(id); $('welcome').hidden = true; matchFavs().then(keepSaved, function () {}); }
      if (!more.length) return done(j.id || newId());
      // Only one list under this name and only one guest of it here: given back without a question.
      if (j.sure) { addSongs(more); done(j.id); say('Your saved songs are back.', true); return; }
      $('welcometext').textContent = 'Are these your saved songs?';
      $('welcomelist').textContent = more.slice(0, 3).map(function (s) { return s.title; }).join(', ') + (more.length > 3 ? ' and ' + (more.length - 3) + ' more' : '');
      $('welcome').hidden = false;
      $('welcomeyes').onclick = function () { addSongs(more); done(j.id); say('Your saved songs are back.', true); };
      $('welcomeno').onclick = function () { done(newId()); };
    }).catch(function () { savedOn = false; });
  }
  // Songs of another host: in the list at once, without a number until this host has said which it is.
  function addSongs(songs) {
    var f = favs(), now = Date.now(), added = 0;
    var have = {}; favList().forEach(function (s) { have[(s.title + '|' + s.artist).toLowerCase()] = true; });
    songs.forEach(function (s, i) {
      var name = (s.title + '|' + s.artist).toLowerCase();
      if (s.video ? f['v:' + s.video] : have[name]) return;
      if (Object.keys(f).length >= 300) return;
      var one = { video: s.video, title: s.title, artist: s.artist || '', at: s.at || now - i, times: s.times || 0 };
      if (!s.video) { one.gone = true; one.was = s.number || 0; have[name] = true; }
      f[favKey(one)] = one; added++;
    });
    putFavs(f); reshow();
    return added;
  }
  // Asks the host for the numbers of the saved songs: at another host, or with another song pack, they are not the same.
  function matchFavs() {
    var list = favList().filter(function (s) { return !s.video && s.title; });
    if (!list.length) return Promise.resolve(0);
    var ask = list.map(function (s) { return { number: s.number || s.was || 0, title: s.title, artist: s.artist || '' }; });
    return api('savedmatch', { token: token, songs: ask }).then(function (j) {
      if (!j.numbers || j.numbers.length !== list.length) return 0;
      var f = favs(), missing = 0, found = [];
      list.forEach(function (s, i) { var k = favKey(s); if (f[k]) { found.push([f[k], j.numbers[i], j.shown && j.shown[i]]); delete f[k]; } });
      found.forEach(function (x) {
        var s = x[0], n = x[1];
        if (x[2]) s.shown = x[2]; else delete s.shown;
        if (n) { s.number = n; delete s.gone; delete s.was; } else { s.was = s.number || s.was || 0; delete s.number; s.gone = true; missing++; }
        f[favKey(s)] = s;
      });
      putFavs(f); reshow();
      return missing;
    });
  }

  // Lists shared with everyone here, and given to the host.
  var sharing = null;
  function shareOpen() {
    $('share').hidden = false;
    $('sharehost').hidden = !sharing || !sharing.host;
    $('sharetext').textContent = 'Everyone here can look through it and pick from it. Or give it to the host, as a playlist.';
    if (!$('sharename').value) $('sharename').value = (who ? who + "'s" : 'My') + ' favorites';
  }
  function shareSend(to) {
    var list = favList().filter(function (s) { return !s.gone; });
    if (orders[order][1]) list.sort(orders[order][1]);
    ['shareall', 'sharehost'].forEach(function (b) { $(b).disabled = true; });
    api('sharelist', { token: token, to: to, name: $('sharename').value, songs: list.slice(0, 300).map(function (s) { return { number: s.number, video: s.video, title: s.title, artist: s.artist }; }) }).then(function (j) {
      if (!j.ok) return say(j.error || 'Could not share it.');
      $('share').hidden = true;
      say(to === 'host' ? 'Given to the host.' : 'Shared with everyone here.', true); refresh();
      if (to !== 'host') favSide(true);
    }).catch(function () { say('The host cannot be reached. Try again.'); }).then(function () { ['shareall', 'sharehost'].forEach(function (b) { $(b).disabled = false; }); });
  }
  $('shareall').onclick = function () { shareSend('all'); };
  $('sharehost').onclick = function () { shareSend('host'); };
  $('shareclose').onclick = function () { $('share').hidden = true; };
  function favSide(shared) {
    $('favmine').className = shared ? '' : 'on'; $('favshared').className = shared ? 'on' : '';
    $('favbar').hidden = shared; $('favrows').hidden = shared; $('sharedrows').hidden = !shared; $('carry').hidden = true; $('share').hidden = true; $('older').hidden = true;
    if (shared) sharedLists(); else showFavs();
  }
  $('favmine').onclick = function () { favSide(false); };
  $('favshared').onclick = function () { favSide(true); };
  function sharedLists() {
    api('shared?token=' + encodeURIComponent(token)).then(function (j) {
      var box = $('sharedrows'); box.textContent = '';
      (j.lists || []).forEach(function (l) {
        var row = el('div', 'row'), t = el('div', 't'), b = el('button', '', 'Open');
        t.appendChild(el('b', '', l.name)); t.appendChild(el('span', '', (l.mine ? 'You' : l.by) + ' · ' + l.count + (l.count === 1 ? ' song' : ' songs')));
        row.appendChild(t);
        if (l.mine) {
          var x = el('button', 'ghost', 'Stop');
          x.title = 'Stop sharing it';
          x.onclick = function () { api('unshare', { token: token, id: l.id }).then(function (r) { say(r.ok ? 'Not shared any more.' : r.error, !!r.ok); sharedLists(); refresh(); }).catch(function () {}); };
          row.appendChild(x);
        }
        b.onclick = function () { sharedSongs(l); };
        row.appendChild(b); box.appendChild(row);
      });
      if (!(j.lists || []).length) box.appendChild(el('p', 'sub', j.error || 'No one shares a list now.'));
    }).catch(function () { say('The karaoke cannot be reached. Try again.'); });
  }
  function sharedSongs(l) {
    api('shared?token=' + encodeURIComponent(token) + '&id=' + encodeURIComponent(l.id)).then(function (j) {
      if (j.error) { say(j.error); return sharedLists(); }
      var box = $('sharedrows'); box.textContent = '';
      var bar = el('div', 'favbar'), back = el('button', 'ghost', '‹ Lists'), all = el('button', 'ghost', '★ Save all');
      var songs = (j.songs || []).filter(function (s) { return ytOn || !s.video; });
      back.onclick = sharedLists;
      all.onclick = function () {
        var n = addSongs(songs);
        if (!n) return say('You have all of those already.', true);
        keepSaved(); matchFavs().then(function () { sharedSongs(l); say('Saved ' + n + (n === 1 ? ' song.' : ' songs.'), true); }).catch(function () {});
      };
      bar.appendChild(back); if (!l.mine) bar.appendChild(all); box.appendChild(bar);
      box.appendChild(el('h2', '', j.name)); songRows(box, songs);
    }).catch(function () { say('The karaoke cannot be reached. Try again.'); });
  }

  // To take the songs to another party: as text to copy, and to paste there.
  function carry(how) {
    var box = $('carrybox'), go = $('carrygo');
    $('carry').hidden = false; box.readOnly = how === 'copy';
    if (how === 'copy') {
      $('carrytext').textContent = 'Copy this and keep it, in your notes or a message to yourself. At another party, open Saved and choose "Add copied songs".';
      box.value = favList().sort(byTitle).map(function (s) { return [s.title, s.artist || '-'].concat(s.video ? ['https://youtu.be/' + s.video] : []).map(function (x) { return String(x).replace(/[|\n]+/g, ' ').trim(); }).join(' | '); }).join('\n');
      go.textContent = 'Copy';
      go.onclick = function () {
        box.focus(); box.select(); box.setSelectionRange(0, box.value.length);
        var ok = false; try { ok = document.execCommand('copy'); } catch (e) {}
        say(ok ? 'Copied. Now paste it where you keep it.' : 'Hold the text above and choose Copy.', ok);
      };
    } else {
      $('carrytext').textContent = 'Paste the songs you copied at the other party.';
      box.value = ''; go.textContent = 'Add';
      go.onclick = function () {
        var songs = [];
        box.value.split('\n').forEach(function (line) {
          var p = line.split('|').map(function (x) { return x.trim(); });
          if (p.length < 2 || !p[0]) return;
          var v = /youtu\.be\/([\w-]{11})/.exec(p[2] || '');
          songs.push({ title: p[0].slice(0, 200), artist: p[1] === '-' ? '' : p[1].slice(0, 200), video: v ? v[1] : undefined });
        });
        if (!songs.length) return say('There are no songs in that text.');
        var n = addSongs(songs);
        if (!n) return say('You have those already.', true);
        keepSaved(); $('carry').hidden = true;
        matchFavs().then(function (missing) { say('Added ' + n + (n === 1 ? ' song.' : ' songs.') + (missing ? ' Not at this party: ' + missing + '.' : ''), true); }).catch(function () {});
      };
    }
  }
  $('carryclose').onclick = function () { $('carry').hidden = true; };
  // The orders of the saved songs. The choice stays on this phone, but for a shuffle, which is for now only.
  function words(a, b) { return String(a || '').localeCompare(String(b || ''), undefined, { sensitivity: 'base', numeric: true }); }
  function byTitle(a, b) { return words(a.title, b.title) || words(a.artist, b.artist) || (a.number || 0) - (b.number || 0); }
  var orders = {
    title: ['Title A–Z', byTitle],
    artist: ['Artist A–Z', function (a, b) { return words(a.artist, b.artist) || byTitle(a, b); }],
    recent: ['Recently added', function (a, b) { return (b.at || 0) - (a.at || 0) || byTitle(a, b); }],
    often: ['Most reserved', function (a, b) { return (b.times || 0) - (a.times || 0) || byTitle(a, b); }],
    mix: ['Shuffle', null]
  };
  var order = localStorage.getItem('party-favsort');
  if (!order || !Object.prototype.hasOwnProperty.call(orders, order)) order = 'title';
  function favMenu(open) { $('favmenu').hidden = !open; $('favsort').setAttribute('aria-expanded', open); if (!open) { $('moremenu').hidden = true; $('favmore').setAttribute('aria-expanded', false); } }
  Object.keys(orders).forEach(function (k) {
    var b = el('button', '', orders[k][0]); b.setAttribute('role', 'menuitemradio'); b.id = 'sort-' + k;
    b.onclick = function () {
      order = k;
      if (k !== 'mix') { try { localStorage.setItem('party-favsort', k); } catch (e) {} }
      favMenu(false); showFavs();
    };
    $('favmenu').appendChild(b);
  });
  [['share', 'Share my list'], ['copy', 'Copy my songs'], ['add', 'Add copied songs'], ['older', 'My lists the host keeps']].forEach(function (x) {
    var b = el('button', '', x[1]); b.setAttribute('role', 'menuitem'); b.id = 'carry-' + x[0];
    b.onclick = function () { favMenu(false); panels(); if (x[0] === 'share') shareOpen(); else if (x[0] === 'older') olderOpen(); else carry(x[0]); };
    $('moremenu').appendChild(b);
  });
  function panels() { $('carry').hidden = true; $('share').hidden = true; $('older').hidden = true; }
  $('favsort').onclick = function () { var open = $('favmenu').hidden; favMenu(false); favMenu(open); };
  $('favmore').onclick = function () { var open = $('moremenu').hidden; favMenu(false); $('moremenu').hidden = !open; $('favmore').setAttribute('aria-expanded', open); };
  // The lists kept under this name on other days (each address the host had is a new start for this browser).
  function olderOpen() {
    $('older').hidden = false;
    var box = $('olderrows'); box.textContent = ''; box.appendChild(el('p', 'sub', 'Looking…'));
    api('savedlists', { token: token, id: savedId() }).then(function (j) {
      box.textContent = '';
      var lists = j.lists || [];
      lists.forEach(function (l) {
        var row = el('div', 'row'), t = el('div', 't'), n = l.songs.length;
        t.appendChild(el('b', '', new Date(l.at).toLocaleDateString() + ' · ' + n + (n === 1 ? ' song' : ' songs') + (l.here ? ' (this phone)' : '')));
        t.appendChild(el('span', '', l.songs.slice(0, 3).map(function (s) { return s.title; }).join(', ') + (n > 3 ? '…' : '')));
        row.appendChild(t);
        if (!l.here) {
          var b = el('button', '', 'Add');
          b.onclick = function () {
            var added = addSongs(l.songs);
            if (!added) return say('You have all of those already.', true);
            keepSaved(); b.disabled = true; b.textContent = '✓';
            matchFavs().then(function (missing) { say('Added ' + added + (added === 1 ? ' song.' : ' songs.') + (missing ? ' Not at this party: ' + missing + '.' : ''), true); }).catch(function () {});
          };
          row.appendChild(b);
        }
        box.appendChild(row);
      });
      if (!lists.length) box.appendChild(el('p', 'sub', j.error || 'The host keeps no lists under your name.'));
    }).catch(function () { box.textContent = ''; say('The karaoke cannot be reached. Try again.'); });
  }
  $('olderclose').onclick = function () { $('older').hidden = true; };
  document.addEventListener('click', function (e) { if (!$('favbar').contains(e.target)) favMenu(false); });
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape') favMenu(false); });
  function showFavs() {
    var box = $('favrows'); box.textContent = '';
    var list = favList();
    // Saved videos wait out of sight at a party without YouTube songs.
    if (!ytOn) list = list.filter(function (s) { return !s.video; });
    if (orders[order][1]) list.sort(orders[order][1]);
    else for (var i = list.length - 1; i > 0; i--) { var r = Math.floor(Math.random() * (i + 1)), x = list[i]; list[i] = list[r]; list[r] = x; }
    Object.keys(orders).forEach(function (k) { $('sort-' + k).className = k === order ? 'on' : ''; $('sort-' + k).setAttribute('aria-checked', k === order); });
    $('favsort').textContent = '⇅ ' + orders[order][0] + ' ▾';
    $('favcount').textContent = list.length + (list.length === 1 ? ' song' : ' songs');
    $('carry-copy').hidden = !list.length; $('carry-share').hidden = !list.length || !sharing;
    songRows(box, list);
    if (!list.length) box.appendChild(el('p', 'sub', 'Tap ☆ on a song to keep it here. Songs from another day or party: tap Share ⋮ above.'));
  }
  $('tab-yt').onclick = function () { mode('yt'); };
  $('tab-fav').onclick = function () { mode('fav'); };
  $('tab-search').onclick = function () { mode('search'); };
  $('tab-book').onclick = function () { mode('book'); };
  function by(which) { book.by = which; book.letter = ''; book.page = 0; $('by-title').className = which === 'title' ? 'on' : ''; $('by-artist').className = which === 'artist' ? 'on' : ''; leaf(); }
  $('by-title').onclick = function () { by('title'); };
  $('by-artist').onclick = function () { by('artist'); };
  $('prev').onclick = function () { if (book.page > 0) { book.page--; leaf(true); } };
  $('next').onclick = function () { if (book.page < book.pages - 1) { book.page++; leaf(true); } };
  function leaf(scroll) {
    api('browse?by=' + book.by + '&letter=' + encodeURIComponent(book.letter) + '&page=' + book.page).then(function (j) {
      if (j.error) { say(j.error); return; }
      book.pages = j.pages || 1;
      var letters = j.letters || [];
      // The first time (or after switching), open at the first letter that has songs.
      if (!book.letter && letters.length) { book.letter = letters[0]; return leaf(); }
      var strip = $('letters'); strip.textContent = '';
      letters.forEach(function (l) {
        var b = el('button', l === book.letter ? 'on' : '', l);
        b.onclick = function () { book.letter = l; book.page = 0; leaf(); };
        strip.appendChild(b);
      });
      var box = $('bookrows'); box.textContent = '';
      songRows(box, j.songs || []);
      if (!(j.songs || []).length) box.appendChild(el('p', 'sub', 'No songs here.'));
      $('pageinfo').textContent = 'Page ' + (book.page + 1) + ' of ' + book.pages + ' · ' + j.total + ' songs';
      $('prev').disabled = book.page <= 0; $('next').disabled = book.page >= book.pages - 1;
      if (scroll) window.scrollTo({ top: $('tab-book').getBoundingClientRect().top + window.scrollY - 70 });
    }).catch(function () { say('The karaoke cannot be reached. Try again.'); });
  }

  // A guest puts their own songs in the order they want (never ahead of other people's turns, only among their own).
  function move(s, dir) {
    api('move', ref(s, { dir: dir })).then(function (j) {
      if (j.error) say(j.error); else refresh();
    });
  }

  // The one who sings can give up the turn (asked twice, as it cannot be undone).
  function stopAsk(open) { $('stop').hidden = open; $('stopask').hidden = !open; }
  $('stop').onclick = function () { stopAsk(true); };
  $('stopno').onclick = function () { stopAsk(false); };
  $('stopyes').onclick = function () {
    $('stopyes').disabled = true;
    api('stop', { token: token }).then(function (j) {
      $('mine').hidden = true; say(j.ok ? 'Stopped. The next song is coming.' : (j.error || 'Could not stop it.'), !!j.ok); refresh();
    }).catch(function () { say('The host cannot be reached. Try again.'); }).then(function () { $('stopyes').disabled = false; stopAsk(false); });
  };

  var reasonsOpen = false;
  $('report').onclick = function () {
    reasonsOpen = !reasonsOpen; $('reasons').hidden = !reasonsOpen;
    var box = $('reasonlist'); box.textContent = '';
    ['Wrong words', 'Out of time', 'Bad sound', 'Wrong song', 'Other'].forEach(function (r) {
      var b = el('button', 'ghost', r); b.style.margin = '4px 6px 4px 0';
      b.onclick = function () {
        api('report', { token: token, reason: r }).then(function (j) {
          reasonsOpen = false; $('reasons').hidden = true;
          say(j.ok ? 'Thanks, the host will fix it.' : (j.error || 'Could not send.'), !!j.ok);
        });
      };
      box.appendChild(b);
    });
  };

  function refresh() {
    if (!token) return;
    api('state?token=' + encodeURIComponent(token)).then(function (j) {
      if (j.error) { if (j.status === 401) { token = ''; localStorage.removeItem(tokenKey); show(false); } return; }
      if (j.party) { $('party').textContent = j.party; document.title = j.party; }
      if (j.me) { who = j.me; $('mename').textContent = who; }
      // What is sung is in the heading too, for those who are looking for songs.
      $('sub').textContent = j.now ? '♪ ' + j.now.title + (j.now.singer ? ' · ' + j.now.singer : '') : (who ? 'Singing as ' + who : '');
      // Called to get ready (this guest's song is next and this one is ending): in sight on every tab, with a buzz once.
      var ready = !!j.ready;
      if (ready && $('ready').hidden) { try { if (navigator.vibrate) navigator.vibrate([200, 100, 200, 100, 200]); } catch (e) {} }
      $('ready').hidden = !ready;
      var now = $('now'); now.textContent = '';
      if (j.now) { now.appendChild(el('small', '', 'Now singing' + (j.now.singer ? ': ' + j.now.singer : ''))); now.appendChild(el('b', '', j.now.title)); }
      else now.appendChild(el('small', '', 'Nobody is singing yet.'));
      var canStop = !!(j.now && j.now.canStop);
      if (!canStop) stopAsk(false);
      $('mine').hidden = !canStop;
      $('reportbox').hidden = !j.now; if (!j.now) { reasonsOpen = false; $('reasons').hidden = true; }
      var vote = $('vote');
      var canVote = !!(j.now && j.now.canVote);
      if (canVote && vote.hidden) { $('votemsg').textContent = ''; if (j.now.myVote !== null && j.now.myVote !== undefined) { $('score').value = j.now.myVote; $('scoreval').textContent = j.now.myVote; } }
      vote.hidden = !canVote;
      // How many wait; yellow when there is a singer to give a score to.
      var toVote = canVote && (j.now.myVote === null || j.now.myVote === undefined), badge = $('badge');
      badge.hidden = !toVote && !j.queue.length; badge.textContent = toVote ? 'Score!' : j.queue.length; badge.className = 'badge' + (toVote ? ' hot' : '');
      var last = $('last'); last.textContent = '';
      if (j.last && !j.now) { last.hidden = false; last.appendChild(el('small', '', 'Last song: ' + j.last.title + ' (' + j.last.singer + ')')); last.appendChild(el('b', '', j.last.score + ' - ' + j.last.tier)); last.appendChild(el('small', '', j.last.line)); }
      else last.hidden = true;
      $('tab-yt').hidden = !j.youtube; $('ygo').hidden = !(j.youtube && j.youtube.search);
      var shares = JSON.stringify(sharing); sharing = j.sharing || null;
      $('favtabs').hidden = !sharing || !sharing.lists; $('favshared').textContent = 'Shared' + (sharing && sharing.lists ? ' (' + sharing.lists + ')' : '');
      if (shares !== JSON.stringify(sharing) && now_ === 'fav') { if ($('favtabs').hidden) favSide(false); else if ($('sharedrows').hidden) showFavs(); }
      var had = ytOn; ytOn = !!j.youtube;
      if (had !== ytOn && now_ === 'fav') showFavs();
      if (!j.youtube && now_ === 'yt') mode('search');
      // How many songs of this guest wait, against the limit, in view next to the search box.
      var mine = j.queue.filter(function (x) { return x.mine; }).length;
      $('quota').textContent = (j.limit !== undefined && j.limit >= 0) ? ('Your songs waiting: ' + mine + ' of ' + j.limit + (mine >= j.limit ? ' (full: wait for one to be sung)' : '')) : '';
      var box = $('queue'); box.textContent = '';
      if (!j.queue.length) box.appendChild(el('p', 'sub', 'No songs reserved yet.'));
      j.queue.forEach(function (s, i) {
        var row = el('div', 'row'), t = el('div', 't');
        t.appendChild(el('b', '', (i + 1) + '. ' + s.title)); t.appendChild(el('span', '', s.singer || 'Host'));
        row.appendChild(t);
        if (s.mine) {
          var up = el('button', 'ghost', '↑'), down = el('button', 'ghost', '↓');
          up.title = 'Sing it earlier'; down.title = 'Sing it later';
          up.onclick = function () { move(s, -1); }; down.onclick = function () { move(s, 1); };
          row.appendChild(up); row.appendChild(down);
        }
        if (s.mine) { var d = el('button', 'ghost', s.with ? 'Duet ✓' : 'Duet'); d.title = 'Sing it with someone'; d.onclick = function () { duet(s); }; row.appendChild(d); }
        if (s.mine && j.canRemove !== false) { var x = el('button', 'ghost', 'Remove'); x.onclick = function () { remove(s); }; row.appendChild(x); }
        box.appendChild(row);
      });
    }).catch(function () {});
  }

  // A pass from before the code was turned off: the first the host still knows is taken (and the old ones are let go).
  function tryOld() {
    var k = oldTokens.shift();
    if (!k) { if (token) { show(true); refresh(); } else show(false); return; }
    var t = localStorage.getItem(k);
    api('state?token=' + encodeURIComponent(t)).then(function (j) {
      if (j.error) { if (j.status === 401) localStorage.removeItem(k); return tryOld(); }
      keepToken(t); oldTokens.forEach(function (o) { localStorage.removeItem(o); }); localStorage.removeItem(k);
      show(true); refresh();
    }).catch(function () { tryOld(); });
  }
  if (oldTokens.length) tryOld(); else if (token) { show(true); refresh(); } else show(false);
  setInterval(function () { refresh(); if (part === 'overview') extras(false); }, 3000);
  if (part === 'overview') extras(true);
})();
</script>
</body>
</html>
''';
