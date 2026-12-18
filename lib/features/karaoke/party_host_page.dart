/// The host's page: opened from a link only the host has (the QR in the host panel), on a second phone, to run the party while the
/// main phone stays on the TV. It shows what is singing and the queue, with the buttons to pause, skip, move and add songs, and the
/// settings worth changing mid-party (volume, key, the room's rules).
/// Plain HTML and JavaScript, served by the phone itself.
library;

const partyHostPage = r'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Karaoke host</title>
<style>
  :root { color-scheme: dark; --bg:#06080b; --glass:rgba(255,255,255,.055); --line:rgba(255,255,255,.11); --ink:#f2f6f9; --dim:#98a8b4; --accent:#ff4fa3; --ok:#41d9e3; --warn:#ff6b6b; }
  [hidden] { display:none !important; }
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  html { background:var(--bg); }
  body { margin:0; min-height:100vh; font-family: system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif; color:var(--ink);
    background: radial-gradient(120% 60% at 0% 0%, rgba(20,110,120,.5), transparent 60%), radial-gradient(120% 60% at 100% 100%, rgba(130,20,100,.6), transparent 60%), var(--bg);
    background-attachment: fixed; }
  header { padding:12px 16px 10px; position:sticky; top:0; z-index:2; background:rgba(6,10,13,.72); backdrop-filter:blur(14px); -webkit-backdrop-filter:blur(14px); border-bottom:1px solid var(--line); }
  .brand { display:flex; align-items:center; gap:10px; max-width:560px; margin:0 auto; }
  .brand svg { width:30px; height:30px; flex:none; }
  .brand > div { flex:1; min-width:0; }
  h1 { margin:0; font-size:19px; font-weight:800; letter-spacing:.06em; background:linear-gradient(90deg,#ff6fb5,#b98cff 55%,#5ee9f0); -webkit-background-clip:text; background-clip:text; color:transparent; }
  .sub { color:var(--dim); font-size:13px; margin-top:2px; }
  .conn { flex:none; font-size:11px; font-weight:800; letter-spacing:.08em; text-transform:uppercase; padding:5px 10px; border-radius:99px; color:#5ee08a; background:rgba(46,204,113,.1); border:1px solid rgba(46,204,113,.35); }
  .conn::before { content:'●'; margin-right:5px; }
  .conn.wait { color:#ffd166; background:rgba(255,209,102,.1); border-color:rgba(255,209,102,.4); }
  main { padding:12px 16px 120px; max-width:560px; margin:0 auto; }
  h2 { font-size:12px; letter-spacing:.12em; text-transform:uppercase; color:var(--dim); margin:22px 2px 6px; font-weight:800; }
  input { width:100%; padding:13px 14px; border-radius:14px; border:1px solid var(--line); background:rgba(0,0,0,.35); color:var(--ink); font-size:16px; outline:none; }
  input:focus { border-color:var(--accent); box-shadow:0 0 0 3px rgba(255,79,163,.2); }
  button { border:0; border-radius:12px; padding:10px 14px; min-height:44px; background:linear-gradient(180deg,#5ce6ee,#1fb0c2); color:#032226; font-weight:800; font-size:15px; box-shadow:inset 0 1px 0 rgba(255,255,255,.35), 0 4px 14px rgba(0,0,0,.3); cursor:pointer; transition:transform .08s ease, filter .15s; }
  button:active { transform:scale(.96); filter:brightness(1.1); }
  button.pink { background:linear-gradient(180deg,#ff7cbc,#e0287f); color:#fff; }
  button.ghost { background:var(--glass); color:var(--ink); border:1px solid var(--line); box-shadow:none; font-weight:600; }
  button.danger { background:rgba(255,107,107,.08); color:var(--warn); border:1px solid rgba(255,107,107,.4); box-shadow:none; }
  button:disabled { opacity:.4; transform:none; }
  .now { background:var(--glass); border:1px solid var(--line); border-radius:20px; padding:16px; }
  .now small { color:var(--dim); font-size:12px; letter-spacing:.04em; }
  .now b { display:block; font-size:21px; margin-top:2px; }
  /* The big buttons of the song being sung, like a karaoke remote's. */
  .bar { display:grid; grid-template-columns:1fr 1fr; gap:10px; margin-top:12px; }
  .bar button { min-height:64px; font-size:16px; border-radius:18px; letter-spacing:.04em; }
  #play { background:linear-gradient(180deg,#4fdc84,#1f9a54); color:#03170b; }
  #skip { background:linear-gradient(180deg,#ffb347,#ff8a00); color:#2a1500; }
  .list { background:var(--glass); border:1px solid var(--line); border-radius:18px; padding:2px 12px; margin:8px 0; }
  .list:empty { display:none; }
  .list > p { margin:12px 2px; }
  .row { display:flex; align-items:center; gap:8px; padding:11px 0; border-bottom:1px solid rgba(255,255,255,.07); }
  .row:last-child { border-bottom:0; }
  .row .t { flex:1; min-width:0; }
  .row .t b, .row .t span { display:block; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .row .t span { color:var(--dim); font-size:13px; margin-top:1px; }
  .num { color:#7fdcff; font-variant-numeric: tabular-nums; font-size:12px; font-weight:700; flex:none; min-width:calc(6ch + 16px); text-align:center; padding:3px 7px; border-radius:7px; border:1px solid rgba(80,170,255,.45); background:rgba(40,120,255,.12); }
  .row button { min-height:40px; padding:8px 11px; }
  .toast { position:fixed; left:12px; right:12px; bottom:96px; max-width:536px; margin:0 auto; padding:14px 16px; border-radius:16px; background:rgba(70,22,22,.92); color:#ffd2cc; border:1px solid #7a3a34; font-weight:600; z-index:5; box-shadow:0 10px 30px rgba(0,0,0,.55); backdrop-filter:blur(10px); }
  .board .row b { font-size:16px; }
  .rank { width:26px; text-align:center; font-weight:800; color:var(--dim); flex:none; }
  .rank.p1 { color:#ffd54f; } .rank.p2 { color:#cfd8dc; } .rank.p3 { color:#ffab73; }
  /* The parts of the page, in a bar that floats above the bottom, where the thumb is. */
  nav { position:fixed; left:10px; right:10px; bottom:calc(10px + env(safe-area-inset-bottom)); max-width:540px; margin:0 auto; z-index:3; display:flex; gap:4px; padding:6px; border-radius:24px; background:rgba(20,26,32,.82); border:1px solid var(--line); backdrop-filter:blur(16px); -webkit-backdrop-filter:blur(16px); box-shadow:0 10px 30px rgba(0,0,0,.5); }
  nav button { flex:1; display:flex; flex-direction:column; align-items:center; gap:3px; min-height:54px; padding:7px 0 6px; border-radius:18px; background:transparent; color:var(--dim); font-size:12px; font-weight:600; box-shadow:none; }
  nav button.on { color:var(--accent); background:rgba(255,79,163,.12); border:1px solid rgba(255,79,163,.35); }
  nav svg { width:24px; height:24px; fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
  section[hidden] { display:none; }
  .set { display:flex; align-items:center; gap:10px; padding:13px 0; border-bottom:1px solid rgba(255,255,255,.07); }
  .set:last-child { border-bottom:0; }
  .set .t { flex:1; min-width:0; }
  .set .t span { display:block; color:var(--dim); font-size:13px; margin-top:2px; }
  .set button { min-width:48px; min-height:44px; }
  .set .val { min-width:56px; text-align:center; font-weight:800; font-variant-numeric: tabular-nums; font-size:17px; }
  /* A switch, not a word: on is lit. */
  .set button.sw { width:58px; min-width:58px; height:34px; min-height:34px; padding:0; border-radius:99px; position:relative; background:linear-gradient(180deg,#ff7cbc,#e0287f); font-size:0; }
  .set button.sw::after { content:''; position:absolute; top:4px; left:28px; width:26px; height:26px; border-radius:50%; background:#fff; box-shadow:0 2px 6px rgba(0,0,0,.4); transition:left .15s; }
  .set button.sw.off { background:rgba(255,255,255,.12); border:1px solid var(--line); }
  .set button.sw.off::after { left:4px; background:#cdd6dd; }
  .groups { display:grid; grid-template-columns:repeat(3,1fr); gap:4px; margin:8px 0 10px; padding:4px; border-radius:16px; background:rgba(0,0,0,.3); border:1px solid var(--line); }
  .groups button { background:transparent; color:var(--dim); box-shadow:none; border-radius:12px; font-weight:700; font-size:13px; min-height:40px; padding:6px 4px; }
  .groups button.on { background:rgba(255,255,255,.13); color:var(--ink); box-shadow:inset 0 1px 0 rgba(255,255,255,.12); }
  .set select { max-width:46%; }
  .set.wide { flex-wrap:wrap; }
  .set.wide .chips { width:100%; justify-content:flex-start; }
  .chips { display:flex; gap:6px; flex-wrap:wrap; justify-content:flex-end; }
  .chips button { min-width:0; min-height:38px; padding:6px 12px; background:rgba(255,255,255,.08); color:var(--dim); box-shadow:none; border:1px solid var(--line); }
  .chips button.on { background:linear-gradient(180deg,#ff7cbc,#e0287f); color:#fff; border-color:transparent; }
  .vids { max-height:300px; overflow:auto; }
  .vids .row.on b { color:#ff7cbc; }
  select { padding:10px; border-radius:12px; background:rgba(0,0,0,.35); color:var(--ink); border:1px solid var(--line); font-size:15px; min-height:44px; }
  .rename { display:flex; gap:8px; margin-top:6px; }
  .rename input { flex:1; }
  .leacts { display:grid; grid-template-columns:1fr 1fr; gap:10px; margin:18px 0; }
  .leacts button:first-child { grid-column:1 / -1; min-height:54px; }
  .back { background:transparent; border:0; box-shadow:none; color:var(--dim); font-weight:700; padding:6px 2px; min-height:40px; }
  /* The passkey, asked at the plain address (or when the party changed): over everything until it is right. */
  .login { position:fixed; inset:0; z-index:20; display:flex; align-items:center; justify-content:center; padding:24px; background:radial-gradient(120% 60% at 0% 0%, rgba(20,110,120,.5), transparent 60%), radial-gradient(120% 60% at 100% 100%, rgba(130,20,100,.6), transparent 60%), var(--bg); }
  .login .card { width:100%; max-width:380px; background:var(--glass); border:1px solid var(--line); border-radius:22px; padding:22px; }
  .login h2 { margin:0 0 6px; font-size:20px; letter-spacing:0; text-transform:none; color:var(--ink); }
  .login input { margin:16px 0 12px; text-align:center; font-size:30px; letter-spacing:.4em; font-variant-numeric:tabular-nums; }
  .login button { width:100%; min-height:52px; }
  .login .err { color:var(--warn); min-height:20px; margin-top:10px; font-size:14px; }
  .warnbox { border-color:rgba(255,209,102,.45); background:rgba(255,209,102,.08); margin-bottom:12px; }
  .warnbox p { margin:0 0 10px; }
  /* Back to the top: once a long list was scrolled down more than a screen, above the bar at the bottom. */
  button.totop { position:fixed; right:max(16px, calc(50vw - 270px)); bottom:calc(96px + env(safe-area-inset-bottom)); z-index:4; width:50px; height:50px; min-width:0; min-height:50px; padding:0; border-radius:50%; display:flex; align-items:center; justify-content:center; background:rgba(20,26,32,.92); color:var(--ink); border:1px solid var(--line); box-shadow:0 8px 22px rgba(0,0,0,.55); backdrop-filter:blur(12px); -webkit-backdrop-filter:blur(12px); opacity:0; pointer-events:none; transform:translateY(10px); transition:opacity .2s, transform .2s; }
  button.totop.on { opacity:1; pointer-events:auto; transform:none; }
  button.totop svg { width:24px; height:24px; fill:none; stroke:currentColor; stroke-width:2.4; stroke-linecap:round; stroke-linejoin:round; }
  @media (prefers-reduced-motion: reduce) { button { transition:none; } .set button.sw::after { transition:none; } button.totop { transition:none; } }
</style>
</head>
<body>
<header>
  <div class="brand">
    <svg viewBox="0 0 32 32" aria-hidden="true"><defs><linearGradient id="mic" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ff6fb5"/><stop offset="1" stop-color="#5ee9f0"/></linearGradient></defs><rect x="11" y="3" width="10" height="16" rx="5" fill="url(#mic)"/><path d="M7 14a9 9 0 0 0 18 0M16 23v6M11 29h10" fill="none" stroke="url(#mic)" stroke-width="2.4" stroke-linecap="round"/></svg>
    <div><h1>HOST</h1><div class="sub" id="sub">Running the party from here</div></div>
    <span class="conn" id="conn">Connected</span>
  </div>
</header>
<div class="login" id="login" hidden>
  <div class="card">
    <h2>Host passkey</h2>
    <div class="sub">Type the six-digit passkey to run the party from this phone. This phone keeps it, so next time the page opens by itself, even for a new party.</div>
    <input id="pass" type="password" inputmode="numeric" pattern="[0-9]*" maxlength="6" autocomplete="off" aria-label="Host passkey">
    <button class="pink" id="passgo">Open</button>
    <div class="err" id="passmsg" role="alert"></div>
    <div class="sub">It is 000000 until the host changes it (on this page, under Settings).</div>
  </div>
</div>
<main>
  <div class="now warnbox" id="plainnote" hidden><p>The host passkey is still 000000, so any guest could open this page. Choose your own.</p><button class="ghost" id="plaingo">Change the passkey</button></div>
  <div class="now" id="now"></div>
  <div class="bar"><button id="play">Pause</button><button id="skip">Skip to next</button></div>

  <section id="tQueue">
    <div id="gifts" hidden></div>
    <h2>Coming up</h2>
    <div class="list" id="queue"></div>
    <p><button id="savequeue" hidden>Save the queue as a playlist</button> <button class="danger" id="clear">Clear the queue</button></p>
  </section>

  <section id="tAdd" hidden>
    <h2>Add a song</h2>
    <input id="q" placeholder="Search a title, an artist or a number" type="search">
    <div class="list" id="results"></div>
  </section>

  <section id="tLists" hidden>
    <h2>Playlists</h2>
    <div class="list" id="lists"></div>
    <p class="sub" id="listsHelp">Add all puts a playlist in the queue: as listed, shuffled, or A–Z. Edit renames it, changes its songs, saves it as a new one, keeps it as a file on this phone (in Download) or deletes it.</p>
    <div id="listedit" hidden>
      <button class="back" id="leback">‹ All playlists</button>
      <div class="now"><small>Playlist name</small><div class="rename"><input id="lename" maxlength="80"><button id="lerename">Rename</button></div></div>
      <h2 id="lecount">Songs</h2>
      <div class="list" id="lesongs"></div>
      <h2>Add songs to it</h2>
      <input id="leq" placeholder="Search a title, an artist or a number" type="search">
      <div class="list" id="leresults"></div>
      <div class="leacts"><button id="leall">Add all to the queue</button><button class="ghost" id="lecopy">Save as new</button><button class="ghost" id="lefile">Save file</button><button class="danger" id="ledelete">Delete playlist</button></div>
    </div>
  </section>

  <section id="tSet" hidden>
    <h2>Settings</h2>
    <div class="now" id="passbox"><small>Host passkey: opens this page at the plain address, for every party on the main phone or TV</small><div class="rename"><input id="newpass" type="password" inputmode="numeric" pattern="[0-9]*" maxlength="6" autocomplete="off" placeholder="Six new digits" aria-label="New host passkey"><button id="savepass">Change</button></div></div>
    <div class="groups" id="groups"></div>
    <div class="list" id="settings"></div>
  </section>

  <section id="tBoard" hidden>
    <h2>Leaderboard</h2>
    <div class="list board" id="board"></div>
  </section>
</main>
<nav>
  <button class="on" data-tab="tQueue"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h9"/></svg>Queue</button>
  <button data-tab="tAdd"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L21 21M10.5 7.5v6M7.5 10.5h6"/></svg>Add</button>
  <button data-tab="tLists"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 18V5l11-2v13"/><circle cx="6.500" cy="18" r="2.500"/><circle cx="17.500" cy="16" r="2.500"/></svg>Playlists</button>
  <button data-tab="tBoard"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M8 21h8M12 17v4M7 4h10v5a5 5 0 0 1-10 0zM7 6H4a3 3 0 0 0 3 4M17 6h3a3 3 0 0 1-3 4"/></svg>Scores</button>
  <button data-tab="tSet"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 7h10M18 7h2M4 17h4M12 17h8"/><circle cx="16" cy="7" r="2"/><circle cx="10" cy="17" r="2"/></svg>Settings</button>
</nav>
<button class="totop" id="totop" aria-label="Back to the top" title="Back to the top" tabindex="-1" aria-hidden="true"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 19V5M5 12l7-7 7 7"/></svg></button>
<div class="toast" id="toast" hidden></div>
<script>
(function () {
  var qs = new URLSearchParams(location.search);
  var room = qs.get('r') || '', key = qs.get('k') || '';
  var $ = function (id) { return document.getElementById(id); };
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined) e.textContent = text; return e; }
  function pad(n) { return String(n).padStart(6, '0'); }
  function api(path, body) {
    var url = '/api/' + path + (path.indexOf('?') < 0 ? '?' : '&') + 'r=' + encodeURIComponent(room) + '&k=' + encodeURIComponent(key);
    var opt = body ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : {};
    return fetch(url, opt).then(function (r) { return r.json().then(function (j) { j.status = r.status; return j; }); });
  }
  var toastTimer = null;
  function say(text) {
    var t = $('toast'); clearTimeout(toastTimer);
    if (!text) { t.hidden = true; return; }
    t.textContent = text; t.hidden = false;
    toastTimer = setTimeout(function () { t.hidden = true; }, 4000);
  }
  function act(path, body) {
    return api(path, body || {}).then(function (j) {
      if (j.error) say(j.error); else render(j);
      return j;
    }).catch(function () { say('The main phone cannot be reached.'); return { error: true }; });
  }

  // The playlist whose Add all is asking for the order, and what was last drawn.
  var ordering = null, last = null;
  function render(j) {
    last = j;
    var now = $('now'); now.textContent = '';
    if (j.now) {
      now.appendChild(el('small', '', 'Now singing' + (j.now.singer ? ': ' + j.now.singer : '')));
      now.appendChild(el('b', '', j.now.title));
      $('play').textContent = j.now.playing ? '❚❚  Pause' : '▶  Play';
    } else {
      now.appendChild(el('small', '', 'Nobody is singing.'));
      $('play').textContent = '▶  Play';
    }
    $('play').disabled = !j.now; $('skip').disabled = !j.now;
    $('plainnote').hidden = !j.plainPasskey;
    $('sub').textContent = j.guests + (j.guests === 1 ? ' guest' : ' guests') + ' joined' + (j.fair ? ' • fair queue' : '');
    // Lists guests gave the host.
    var gifts = $('gifts'); gifts.textContent = ''; gifts.hidden = !(j.gifts && j.gifts.length);
    if (j.gifts && j.gifts.length) {
      gifts.appendChild(el('h2', '', 'Lists given to you'));
      var glist = el('div', 'list');
      j.gifts.forEach(function (g) {
        var row = el('div', 'row'), t = el('div', 't');
        t.appendChild(el('b', '', g.name)); t.appendChild(el('span', '', g.by + ' • ' + g.songs + (g.songs === 1 ? ' song' : ' songs')));
        row.appendChild(t);
        var yes = el('button', '', j.tvAlone ? 'Add to the queue' : 'Keep it'); yes.onclick = function () { act('hgift', { id: g.id, take: true }); };
        var no = el('button', 'ghost', 'No, thanks'); no.onclick = function () { act('hgift', { id: g.id, take: false }); };
        row.appendChild(yes); row.appendChild(no);
        glist.appendChild(row);
      });
      gifts.appendChild(glist);
    }
    var box = $('queue'); box.textContent = '';
    if (!j.queue.length) box.appendChild(el('p', 'sub', 'No songs reserved.'));
    j.queue.forEach(function (s, i) {
      var row = el('div', 'row'), t = el('div', 't');
      t.appendChild(el('b', '', (i + 1) + '. ' + s.title)); t.appendChild(el('span', '', s.singer));
      row.appendChild(t);
      if (i > 0) {
        var first = el('button', 'ghost', 'Next'); first.title = 'Play next'; first.onclick = function () { act('hnext', { index: i }); };
        var up = el('button', 'ghost', '↑'); up.onclick = function () { act('hup', { index: i }); };
        row.appendChild(first); row.appendChild(up);
      }
      var d = el('button', 'ghost', s.with ? 'Duet ✓' : 'Duet'); d.title = 'Sing it with someone';
      d.onclick = function () { var n = prompt('Who sings "' + s.title + '" with them? Leave it empty to sing it alone.', s.with || ''); if (n !== null) act('hduet', { index: i, with: n.trim() }); };
      row.appendChild(d);
      var x = el('button', 'danger', '✕'); x.onclick = function () { act('hremove', { index: i }); };
      row.appendChild(x);
      box.appendChild(row);
    });
    var lists = j.lists || [];
    var lb = $('lists'); lb.textContent = '';
    if (!lists.length) lb.appendChild(el('p', 'sub', 'lists' in j ? 'No playlists yet. Save the queue as one.' : 'Playlists are on the main phone only.'));
    lists.forEach(function (l) {
      var row = el('div', 'row'), t = el('div', 't'), b = el('button', '', 'Add all'), f = el('button', 'ghost', 'Edit');
      t.appendChild(el('b', '', l.name)); t.appendChild(el('span', '', l.count + ' song' + (l.count === 1 ? '' : 's')));
      row.appendChild(t); row.appendChild(f); row.appendChild(b);
      // Add all asks in which order: the buttons of the row give way to the choices (kept while the page is redrawn).
      b.onclick = function () { ordering = l.id; render(last); };
      if (ordering === l.id) {
        row.textContent = '';
        row.appendChild(t);
        [['As listed', 'listed'], ['Shuffle', 'shuffle'], ['A–Z', 'az']].forEach(function (o) {
          var c = el('button', o[1] === 'listed' ? '' : 'ghost', o[0]);
          c.onclick = function () { ordering = null; act('haddlist', { id: l.id, order: o[1] }); };
          row.appendChild(c);
        });
        var no = el('button', 'ghost', '✕'); no.title = 'Cancel'; no.onclick = function () { ordering = null; render(last); };
        row.appendChild(no);
      }
      f.onclick = function () { act('hlist', { id: l.id }); };
      lb.appendChild(row);
    });
    // A playlist open to change it (until Back, or it is deleted).
    if (j.open) drawEditor(j.open);
    $('lists').hidden = !!editing; $('listsHelp').hidden = !!editing; $('listedit').hidden = !editing;
    if (j.said) say(j.said);
    $('savequeue').hidden = !('lists' in j) || !j.queue.length;
    if (j.savedId) download(j.savedId);
    drawSettings(j.settings);
    var board = $('board'); board.textContent = '';
    if (!j.board.length) board.appendChild(el('p', 'sub', 'Nobody has been scored yet.'));
    j.board.forEach(function (b, i) {
      var row = el('div', 'row'), t = el('div', 't');
      row.appendChild(el('span', 'rank' + (i < 3 ? ' p' + (i + 1) : ''), String(i + 1)));
      t.appendChild(el('b', '', b.name)); t.appendChild(el('span', '', b.sung + ' song' + (b.sung === 1 ? '' : 's') + ' • best ' + b.best));
      row.appendChild(t); row.appendChild(el('b', 'num', String(b.average)));
      board.appendChild(row);
    });
  }

  // The settings worth changing mid-party. Each change goes to the main phone at once (and is kept there).
  function setting(name, value) { act('hset', { name: name, value: value }); }
  // The settings come in groups, one shown at a time (a long list was too much on a phone).
  var groups = [['now', 'Now playing'], ['bg', 'Background'], ['flow', 'Party flow'], ['score', 'Scoring'], ['queue', 'Queue & guests'], ['photo', 'Photos & sounds'], ['sound', 'TV sound']];
  var group = localStorage.getItem('host-group') || 'now';
  // Drawn again only when something changed: the page asks every 2 seconds, and a list being picked from would close.
  var shownSettings = null, lastSettings = null;
  function clock(m) { var h = Math.floor(m / 60), mm = m % 60; return (h % 12 || 12) + ':' + (mm < 10 ? '0' : '') + mm + (h < 12 ? ' AM' : ' PM'); }
  function drawSettings(st) {
    var now = JSON.stringify(st || null) + group;
    if (now === shownSettings) return;
    shownSettings = now; lastSettings = st;
    var tabs = $('groups'); tabs.textContent = '';
    tabs.hidden = !st;
    // The TV's sound settings: only on a TV's own party.
    if (group === 'sound' && !(st && st.tvSound)) group = 'now';
    groups.forEach(function (g) {
      if (g[0] === 'sound' && !(st && st.tvSound)) return;
      var b = el('button', g[0] === group ? 'on' : '', g[1]);
      b.id = 'group-' + g[0];
      b.onclick = function () { group = g[0]; localStorage.setItem('host-group', group); drawSettings(lastSettings); };
      tabs.appendChild(b);
    });
    var box = $('settings'); box.textContent = '';
    if (!st) { box.appendChild(el('p', 'sub', 'The settings are on the main phone only.')); return; }
    var choices = st.choices || {};
    function row(label, help) {
      var r = el('div', 'set'), t = el('div', 't');
      t.appendChild(el('b', '', label)); if (help) t.appendChild(el('span', '', help));
      r.appendChild(t); box.appendChild(r); return r;
    }
    function stepper(label, help, shown, name, down, up) {
      var r = row(label, help);
      var minus = el('button', 'ghost', '−'), plus = el('button', 'ghost', '+');
      minus.id = 'set-' + name + '-down'; plus.id = 'set-' + name + '-up';
      minus.onclick = function () { setting(name, down); }; plus.onclick = function () { setting(name, up); };
      r.appendChild(minus); r.appendChild(el('span', 'val', shown)); r.appendChild(plus);
    }
    function toggle(name, label, help) {
      if (!(name in st)) return;
      var r = row(label, help), b = el('button', 'sw' + (st[name] ? '' : ' off'), st[name] ? 'On' : 'Off');
      b.id = 'set-' + name; b.setAttribute('role', 'switch'); b.setAttribute('aria-checked', !!st[name]); b.setAttribute('aria-label', label);
      b.onclick = function () { setting(name, !st[name]); };
      r.appendChild(b);
    }
    // A list to pick from: [value, shown] pairs.
    function select(name, label, help, options) {
      var r = row(label, help), pick = el('select');
      pick.id = 'set-' + name; pick.setAttribute('aria-label', label);
      options.forEach(function (o) {
        var opt = el('option', '', o[1]); opt.value = String(o[0]); if (o[0] === st[name]) opt.selected = true; pick.appendChild(opt);
      });
      pick.onchange = function () { setting(name, typeof options[0][0] === 'number' ? parseInt(pick.value, 10) : pick.value); };
      r.appendChild(pick);
    }
    function numbers(name, label, help, show) {
      if (!choices[name]) return;
      select(name, label, help, choices[name].map(function (n) { return [n, show(n)]; }));
    }
    function chips(name, label, help) {
      if (!choices[name]) return;
      var r = row(label, help), box2 = el('div', 'chips');
      r.className = 'set wide';
      choices[name].forEach(function (c) {
        var b = el('button', c[0] === st[name] ? 'on' : '', c[1]);
        b.id = 'set-' + name + '-' + c[0];
        b.onclick = function () { setting(name, c[0]); };
        box2.appendChild(b);
      });
      r.appendChild(box2);
    }
    if (group === 'now') {
      if ('volume' in st) stepper('Volume', 'How loud the songs play.', st.volume + '%', 'volume', Math.max(0, st.volume - 10), Math.min(100, st.volume + 10));
      if ('key' in st) stepper('Key of this song', 'Lower or higher for the one singing now.', (st.key > 0 ? '+' : '') + st.key, 'key', -1, 1);
      if ('tempo' in st) stepper('Speed of this song', 'Slower or faster for the one singing now.', (st.tempo > 0 ? '+' : '') + st.tempo + '%', 'tempo', -1, 1);
      // The melody: each click one step louder, 0, 25, 50, 75, 100 % and round again.
      if ('melody' in st) {
        var mr = row('Melody of this song', 'How loud the instrument that plays the tune is. 0%: the singer carries the tune alone.');
        var mb = el('button', 'sw' + (st.melody > 0 ? '' : ' off'), st.melody + '%');
        mb.id = 'set-melody'; mb.setAttribute('aria-label', 'Melody ' + st.melody + '%, click for louder');
        mb.onclick = function () { setting('melody', [0, 25, 50, 75, 100].filter(function (l) { return l > st.melody; })[0] || 0); };
        mr.appendChild(mb);
      }
      if (!('key' in st) && !('tempo' in st)) box.appendChild(el('p', 'sub', 'The key, the speed and the melody can be changed while a karaoke song plays.'));
    } else if (group === 'bg') {
      var bg = st.background;
      if (!bg) { box.appendChild(el('p', 'sub', 'The background is chosen on the main phone.')); return; }
      var r = row('Behind the words', bg.kind === 'other' ? 'A picture chosen on the main phone.' : ''), c = el('div', 'chips');
      r.className = 'set wide';
      [['video', 'Video'], ['colors', 'Colours'], ['camera', 'Camera']].forEach(function (k) {
        var b = el('button', bg.kind === k[0] ? 'on' : '', k[1]);
        b.id = 'set-bg-' + k[0];
        b.onclick = function () {
          if (k[0] === 'video') {
            if (!bg.videos.length) return say('Put videos in RemoteTunes/BGV on the main phone.');
            setting('background', { kind: 'video', video: bg.video || bg.videos[0] });
          } else setting('background', { kind: k[0] });
        };
        c.appendChild(b);
      });
      r.appendChild(c);
      var nx = row('Another video', bg.video ? 'Now: ' + bg.video.replace(/\.[^.]+$/, '') : 'One from the rotation, now.'), nb = el('button', 'ghost', 'Next');
      nb.id = 'set-bg-next'; nb.onclick = function () { setting('nextVideo', true); };
      nx.appendChild(nb);
      toggle('bgvRotate', 'Rotate the BGV', 'The videos in RemoteTunes/BGV take turns behind the words.');
      if (st.bgvRotate) numbers('bgvEvery', 'Change', 'How long a video stays.', function (n) { return n === 0 ? 'Each song' : n < 60 ? n + ' s' : n / 60 + ' min'; });
      if (bg.videos.length) {
        box.appendChild(el('h3', 'sub', 'Videos in RemoteTunes/BGV'));
        var list = el('div', 'vids');
        bg.videos.forEach(function (v, i) {
          var vr = el('div', 'row' + (v === bg.video ? ' on' : '')), t = el('div', 't'), b = el('button', 'ghost', v === bg.video ? 'Showing' : 'Show');
          t.appendChild(el('b', '', v.replace(/\.[^.]+$/, '')));
          b.id = 'bgv-' + i; b.disabled = v === bg.video;
          b.onclick = function () { setting('background', { kind: 'video', video: v }); };
          vr.appendChild(t); vr.appendChild(b); list.appendChild(vr);
        });
        box.appendChild(list);
      }
    } else if (group === 'flow') {
      if (st.tvAlone) toggle('closeAppAfter', 'Close the app when the party is over', 'On the TV: once the recap is closed (or counted down), the TV goes to its home screen. Off: back to the start screen.');
      toggle('announce', 'Announce the next singer', 'Before each song the stage shows "Next up: singer, song".');
      if (st.announce) toggle('announceSpeak', 'Say it aloud', 'A voice reads the announcement.');
      toggle('tvSounds', 'Voice and sounds on the TV', 'With a TV, the announcement, the spoken numbers and the score sounds come from it. Off: from the main phone.');
      toggle('countdown', 'Countdown', 'So the singer knows when to start.');
      if (st.countdown) chips('countStyle', 'How it counts', 'Dots: as on a karaoke machine, dots above the first line go out one a second. 3-2-1: big numbers above the words.');
      if (st.countdown) toggle('countToWords', 'Count to the first word', 'The count ends when the singing starts. Off: a 3-2-1 comes before the music starts.');
      if (st.countdown) toggle('countBreaks', 'Count after long breaks', 'The count also comes before the words return after a stretch of music.');
      toggle('instrumentalTimer', 'Instrumental timer', 'While only music plays, a ring in the corner counts down the seconds until the words.');
      if (st.instrumentalTimer) chips('ringStyle', 'How the timer looks', 'Stage: in the words\' colour, outlined like the dots and the numbers. Classic: the cyan ring on a dark disc.');
      toggle('getReady', 'Call the next singer', 'Near the end of a song the next singer is told to get ready.');
      if (st.getReady) numbers('getReadySeconds', 'Call them', 'This long before the song ends.', function (n) { return n + ' s before'; });
      toggle('breakCard', 'The song again in a long break', 'The song\'s name, the singer and who is next show again until the words come back.');
      if (st.instrumentalTimer || st.breakCard || (st.countdown && st.countBreaks)) numbers('breakSeconds', 'A long break is', 'This long without words, or more.', function (n) { return n + ' s'; });
      chips('duetTurns', 'Duet turns', 'How the two singers share the words.');
    } else if (group === 'score') {
      toggle('scoring', 'Score the songs', 'Guests who are not singing give a score from 0 to 100.');
      toggle('autoScore', 'Auto score when no one votes', 'Otherwise no score is shown.');
      if (st.autoScore) chips('scoreLevel', 'How generous the auto score is', 'Easy 85 to 99, Normal 80 to 99, Hard 60 to 89.');
      numbers('endAfterWords', 'Music after the last words', 'How long the music plays on before it fades out.', function (n) { return n === 0 ? 'To the end' : n + ' s'; });
      numbers('scoreDelay', 'Score shows after', 'How long after the song ends the score card comes.', function (n) { return n === 0 ? 'At once' : n + ' s'; });
      chips('scoreStyle', 'How the score shows', 'Rolling digits: as on a karaoke machine, the digits spin and stop one by one. Count up: the number counts up from 00.');
      numbers('scoreCountMs', 'How long the score takes', 'How long the digits spin, or the number takes to count up, before the score stands.', function (n) { return ({ 0: 'With the drum roll', 2400: 'Quick', 4000: 'Slow', 6000: 'Slower' })[n] || (n / 1000) + ' s'; });
      numbers('melodyOn', 'Melody when on', 'How loud the guide melody is when it is turned on (the MELODY key, a singer who wants it). Steps: each press one step louder.', function (n) { return n === 0 ? 'Steps' : n + '%'; });
      numbers('confetti', 'Confetti', 'How much falls after a score of 70 and up.', function (n) { return ({ 0: 'Off', 30: 'A little', 70: 'Usual', 150: 'Lots' })[n] || 'A storm'; });
      if (st.confetti) numbers('confettiMs', 'Confetti for', 'How long it keeps falling.', function (n) { return (n / 1000) + ' s'; });
      if (st.confetti) toggle('confettiAlways', 'Confetti for every score', 'Not only for 70 and up: everyone gets some.');
      toggle('topVotedOnly', 'Top scores: from guests only', 'Off: scores the app makes up count too.');
    } else if (group === 'sound') {
      var snd = st.tvSound;
      box.appendChild(el('p', 'sub', 'For music that crackles on the TV. A change is used at once, or from the next song when one is on. Then press Try it and listen.'));
      snd.items.forEach(function (it) {
        var off = (snd.unused || []).indexOf(it.name) >= 0;
        var r = row(it.label + (off ? ' (not used with these)' : ''), it.help), pick = el('select');
        pick.id = 'set-snd-' + it.name; pick.setAttribute('aria-label', it.label);
        it.choices.forEach(function (c) {
          var tag = c[0] === snd.suggested[it.name] ? ' (suggested)' : c[0] === snd.before[it.name] ? ' (before)' : '';
          var opt = el('option', '', c[1] + tag); opt.value = String(c[0]); if (c[0] === snd.values[it.name]) opt.selected = true; pick.appendChild(opt);
        });
        pick.onchange = function () { setting('snd.' + it.name, typeof it.choices[0][0] === 'number' ? parseInt(pick.value, 10) : pick.value); };
        r.appendChild(pick);
      });
      box.appendChild(el('p', 'sub', snd.lagMs === 0 ? 'Auto: Android picks how much is kept ready; the words on the TV do not wait.' : 'The music comes about ' + snd.lagMs + ' ms after it is made; the words on the TV wait for it.'));
      var sb = el('div', 'chips'), sr = row('Try it', 'A busy part (piano, strings, bass and drums) plays on the TV at once.');
      sr.className = 'set wide';
      [['try', snd.trying ? 'Play again' : 'Try it'], ['stop', 'Stop'], ['suggested', 'Suggested values'], ['before', 'As before']].forEach(function (a) {
        var b = el('button', a[0] === 'try' ? 'on' : '', a[1]);
        b.id = 'snd-' + a[0];
        b.onclick = function () { setting('snd.' + a[0], true); };
        sb.appendChild(b);
      });
      sr.appendChild(sb);
    } else if (group === 'queue') {
      select('limit', 'Songs per person', 'How many songs one singer can have waiting.', [-1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(function (n) { return [n, n < 0 ? 'No limit' : String(n)]; }));
      toggle('fair', 'Fair queue', 'Everyone gets a turn before anyone sings twice. Off: first come, first served.');
      numbers('cooldown', 'Cooldown', 'Seconds to wait after singing before reserving again.', function (n) { return n === 0 ? 'None' : n + ' s'; });
      toggle('preventDuplicates', 'Prevent duplicates', 'A singer cannot reserve the same song twice.');
      toggle('allowFirst', 'Allow FIRST', 'The host can put a song at the front of the queue.');
      toggle('shareLists', 'Guests can share lists', 'With each other, or with you: you are asked before one becomes a playlist.');
      toggle('locked', 'Lock the room', 'No new guests can join. Those already here can go on.');
      toggle('youtube', 'YouTube songs', 'Guests can add karaoke videos from YouTube.');
      toggle('guestsRemove', 'Guests can remove their songs', '');
      toggle('guestsStop', 'Guests can stop their own turn', '');
      toggle('singerMelody', 'Singers can change the melody', 'On their phone: how loud while they sing, and with it or without when they reserve.');
      toggle('singerTune', 'Singers can change the key and speed', 'On their phone, of the song they sing: up to 4 half steps higher or lower, and up to 15% faster or slower.');
      toggle('quiet', 'Quiet hours', 'Softer songs from ' + st.quietTimes + '.');
      if (st.quiet) {
        var times = []; for (var m = 0; m < 1440; m += 30) times.push([m, clock(m)]);
        select('quietFrom', 'Quiet from', '', times);
        select('quietTo', 'Quiet until', '', times);
        numbers('quietVolume', 'Volume in quiet hours', 'Of the usual volume.', function (n) { return n + '%'; });
        toggle('quietNoSongs', 'No new songs from guests', 'The songs waiting are still sung, and the host can still add songs.');
      }
    } else {
      toggle('photos', 'Photo collage', 'The main phone takes 4 pictures of the singer during each song and shows them together at the end.');
      if (st.photos) toggle('keepPhotos', 'Keep the photos', 'Saved in RemoteTunes/Party photos on the main phone, a folder for each party. Off: guests can still get them during the party.');
      if (st.photos) toggle('collageText', 'Text on the collage', 'A strip under the pictures: the song, who sang it, the date and the app\'s name.');
      if (st.photos && st.collageText) {
        var lr = row('Lines of the text', ''), lc = el('div', 'chips');
        lr.className = 'set wide';
        var lines = [['collageSong', 'Song'], ['collageSinger', 'Who sang'], ['collageDate', 'Date'], ['collageApp', 'Party name']];
        var count = lines.filter(function (l) { return st[l[0]]; }).length;
        lines.forEach(function (l) {
          var b = el('button', st[l[0]] ? 'on' : '', l[1]);
          b.id = 'set-' + l[0];
          b.disabled = st[l[0]] && count === 1;
          b.onclick = function () { setting(l[0], !st[l[0]]); };
          lc.appendChild(b);
        });
        lr.appendChild(lc);
      }
      if (st.photos) toggle('guestOldPhotos', 'Guests see earlier parties\' photos', 'Off: only this party\'s.');
      toggle('guestSounds', 'Guest sounds', 'Guests can cheer or applaud from their page while someone sings.');
      if (st.guestSounds) toggle('guestBoo', 'Boo too', 'Adds a Boo button for the guests.');
    }
  }

  // Changing a playlist: its name, its songs (up, down, out, more), a copy under a new name, a file, or gone.
  var editing = null;
  function drawEditor(l) {
    var fresh = !editing || editing.id !== l.id;
    editing = l;
    if (fresh || document.activeElement !== $('lename')) $('lename').value = l.name;
    if (fresh) { $('leq').value = ''; $('leresults').textContent = ''; }
    $('lecount').textContent = l.songs.length + (l.songs.length === 1 ? ' song' : ' songs');
    var box = $('lesongs'); box.textContent = '';
    if (!l.songs.length) box.appendChild(el('p', 'sub', 'No songs in it yet. Add some below.'));
    l.songs.forEach(function (s, i) {
      var row = el('div', 'row'), t = el('div', 't');
      if (s.number) row.appendChild(el('span', 'num', s.shown || pad(s.number)));
      t.appendChild(el('b', '', s.title)); t.appendChild(el('span', '', s.artist || ''));
      row.appendChild(t);
      var up = el('button', 'ghost', '↑'), down = el('button', 'ghost', '↓'), x = el('button', 'danger', '✕');
      up.title = 'Earlier'; down.title = 'Later'; x.title = 'Take it out'; up.disabled = i === 0; down.disabled = i === l.songs.length - 1;
      up.onclick = function () { act('hlistmove', { id: l.id, index: i, dir: -1 }); };
      down.onclick = function () { act('hlistmove', { id: l.id, index: i, dir: 1 }); };
      x.onclick = function () { act('hlistremove', { id: l.id, index: i }); };
      row.appendChild(up); row.appendChild(down); row.appendChild(x);
      box.appendChild(row);
    });
    window.scrollTo(0, fresh ? 0 : window.scrollY);
  }
  $('leback').onclick = function () { editing = null; render(last); };
  $('lerename').onclick = function () { if (editing) act('hlistrename', { id: editing.id, name: $('lename').value }); };
  $('leall').onclick = function () { if (editing) act('haddlist', { id: editing.id, order: 'listed' }); };
  $('lefile').onclick = function () { if (editing) download(editing.id); };
  $('lecopy').onclick = function () {
    if (!editing) return;
    var name = prompt('Name the new playlist', editing.name + ' (copy)');
    if (name && name.trim()) act('hlistcopy', { id: editing.id, name: name.trim() });
  };
  $('ledelete').onclick = function () {
    if (!editing || !confirm('Delete "' + editing.name + '"? This cannot be undone.')) return;
    act('hlistdelete', { id: editing.id }).then(function (j) { if (!j.error) { editing = null; render(last); } });
  };
  var leTimer = null;
  $('leq').oninput = function () { clearTimeout(leTimer); leTimer = setTimeout(leSearch, 250); };
  function leSearch() {
    var q = $('leq').value.trim(), box = $('leresults'); box.textContent = '';
    if (!q || !editing) return;
    api('songs?q=' + encodeURIComponent(q)).then(function (j) {
      (j.songs || []).forEach(function (s) {
        var row = el('div', 'row'), t = el('div', 't'), b = el('button', '', 'Add');
        t.appendChild(el('b', '', s.title)); t.appendChild(el('span', '', s.artist));
        row.appendChild(el('span', 'num', s.shown || pad(s.number))); row.appendChild(t); row.appendChild(b);
        b.onclick = function () { act('hlistadd', { id: editing.id, number: s.number }).then(function (r) { if (!r.error) { b.textContent = 'Added'; b.disabled = true; } }); };
        box.appendChild(row);
      });
      if (!(j.songs || []).length) box.appendChild(el('p', 'sub', 'Nothing found.'));
    }).catch(function () { say('The main phone cannot be reached.'); });
  }

  // A playlist as a file on this phone: the browser keeps it (in Download).
  function download(id) {
    var a = document.createElement('a');
    a.href = '/api/hlistfile?id=' + encodeURIComponent(id) + '&r=' + encodeURIComponent(room) + '&k=' + encodeURIComponent(key);
    a.download = '';
    document.body.appendChild(a); a.click(); a.remove();
  }
  $('savequeue').onclick = function () {
    var name = prompt('Name the playlist', 'Party ' + new Date().toLocaleDateString());
    if (name && name.trim()) act('hsavequeue', { name: name.trim() });
  };
  // The tabs: one part of the page at a time (what is singing stays above them).
  Array.prototype.forEach.call(document.querySelectorAll('nav button'), function (b) {
    b.onclick = function () {
      Array.prototype.forEach.call(document.querySelectorAll('nav button'), function (x) { x.classList.toggle('on', x === b); $(x.dataset.tab).hidden = x !== b; });
      window.scrollTo(0, 0);
    };
  });
  $('play').onclick = function () { act('hplay'); };
  $('skip').onclick = function () { act('hstop'); };
  $('clear').onclick = function () { if (confirm('Clear the whole queue?')) act('hclear'); };

  var timer = null;
  $('q').oninput = function () { clearTimeout(timer); timer = setTimeout(search, 250); };
  function search() {
    var q = $('q').value.trim();
    var box = $('results'); box.textContent = '';
    if (!q) return;
    api('songs?q=' + encodeURIComponent(q)).then(function (j) {
      (j.songs || []).forEach(function (s) {
        var row = el('div', 'row'), t = el('div', 't'), b = el('button', '', 'Add');
        t.appendChild(el('b', '', s.title)); t.appendChild(el('span', '', s.artist));
        row.appendChild(el('span', 'num', s.shown || pad(s.number))); row.appendChild(t); row.appendChild(b);
        b.onclick = function () { act('hadd', { number: s.number }); b.textContent = 'Added'; b.disabled = true; };
        box.appendChild(row);
      });
      if (!(j.songs || []).length) box.appendChild(el('p', 'sub', 'Nothing found.'));
    }).catch(function () { say('The main phone cannot be reached.'); });
  }

  function online(ok) { var c = $('conn'); c.className = 'conn' + (ok ? '' : ' wait'); c.textContent = ok ? 'Connected' : 'Reconnecting'; }
  function poll() {
    if (!key || !$('login').hidden) return;
    api('hstate').then(function (j) {
      online(true);
      // A new party (a new code and key) or a link from before: the passkey opens it again.
      if (j.status === 403) return needPass();
      if (j.error) say(j.error); else render(j);
    }).catch(function () { online(false); say('The main phone cannot be reached.'); });
  }

  // The host passkey: kept on this phone once it was right, so the plain address opens by itself for every party.
  var passStore = 'host-pass', signing = false;
  function keptPass() { try { return localStorage.getItem(passStore) || ''; } catch (e) { return ''; } }
  function keepPass(p) { try { if (p) localStorage.setItem(passStore, p); else localStorage.removeItem(passStore); } catch (e) {} }
  function askPass(msg) {
    $('login').hidden = false; $('passmsg').textContent = msg || ''; $('pass').value = '';
    setTimeout(function () { $('pass').focus(); }, 50);
  }
  function signIn(pass, quiet) {
    if (signing) return;
    signing = true;
    fetch('/api/hlogin', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ pass: pass }) })
      .then(function (r) { return r.json().then(function (j) { j.status = r.status; return j; }); })
      .then(function (j) {
        signing = false;
        if (j.k) {
          key = j.k; room = j.r; keepPass(pass);
          $('login').hidden = true;
          if (location.search) history.replaceState(null, '', '/host');
          poll();
          return;
        }
        // The kept one no longer works (the host changed it): asked again, without blame.
        if (quiet && j.status === 403) { keepPass(''); askPass('The passkey was changed. Type the new one.'); } else askPass(j.error);
      })
      .catch(function () { signing = false; online(false); askPass('The main phone cannot be reached.'); });
  }
  function needPass() { var p = keptPass(); if (p) signIn(p, true); else askPass(); }
  function typedPass() {
    var p = $('pass').value.trim();
    if (!/^[0-9]{6}$/.test(p)) { $('passmsg').textContent = 'The passkey is six digits.'; return; }
    signIn(p, false);
  }
  $('passgo').onclick = typedPass;
  $('pass').onkeydown = function (e) { if (e.key === 'Enter') typedPass(); };
  $('savepass').onclick = function () {
    var p = $('newpass').value.trim();
    if (!/^[0-9]{6}$/.test(p)) return say('The passkey is six digits.');
    act('hset', { name: 'passkey', value: p }).then(function (j) { if (!j.error) { keepPass(p); $('newpass').value = ''; } });
  };
  $('plaingo').onclick = function () { document.querySelector('nav button[data-tab="tSet"]').click(); $('newpass').focus(); };

  if (key) poll(); else needPass();
  setInterval(poll, 2000);
  // Back to the top: shown once scrolled down more than a screen (every tab: the lists can be long).
  (function () {
    var b = document.getElementById('totop'), on = false;
    function look() {
      var want = window.scrollY > Math.max(600, window.innerHeight);
      if (want === on) return;
      on = want;
      b.classList.toggle('on', on); b.tabIndex = on ? 0 : -1; b.setAttribute('aria-hidden', on ? 'false' : 'true');
    }
    window.addEventListener('scroll', look, { passive: true });
    b.onclick = function () {
      var calm = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      window.scrollTo({ top: 0, behavior: calm ? 'auto' : 'smooth' });
      b.blur(); // (it hides at the top: the focus does not stay on it)
    };
    look();
  })();
})();
</script>
</body>
</html>
''';
