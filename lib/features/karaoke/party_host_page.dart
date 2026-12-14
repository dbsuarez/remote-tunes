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
  select { padding:10px; border-radius:12px; background:rgba(0,0,0,.35); color:var(--ink); border:1px solid var(--line); font-size:15px; min-height:44px; }
  .rename { display:flex; gap:8px; margin-top:6px; }
  .rename input { flex:1; }
  .leacts { display:grid; grid-template-columns:1fr 1fr; gap:10px; margin:18px 0; }
  .leacts button:first-child { grid-column:1 / -1; min-height:54px; }
  .back { background:transparent; border:0; box-shadow:none; color:var(--dim); font-weight:700; padding:6px 2px; min-height:40px; }
  @media (prefers-reduced-motion: reduce) { button { transition:none; } .set button.sw::after { transition:none; } }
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
<main>
  <div class="now" id="now"></div>
  <div class="bar"><button id="play">Pause</button><button id="skip">Skip to next</button></div>

  <section id="tQueue">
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
    $('sub').textContent = j.guests + (j.guests === 1 ? ' guest' : ' guests') + ' joined' + (j.fair ? ' • fair queue' : '');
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
  // Drawn again only when something changed: the page asks every 2 seconds, and a list being picked from would close.
  var shownSettings = null;
  function drawSettings(st) {
    var now = JSON.stringify(st || null);
    if (now === shownSettings) return;
    shownSettings = now;
    var box = $('settings'); box.textContent = '';
    if (!st) { box.appendChild(el('p', 'sub', 'The settings are on the main phone only.')); return; }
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
    if ('volume' in st) stepper('Volume', 'How loud the songs play.', st.volume + '%', 'volume', Math.max(0, st.volume - 10), Math.min(100, st.volume + 10));
    if ('key' in st) stepper('Key of this song', 'Lower or higher for the one singing now.', (st.key > 0 ? '+' : '') + st.key, 'key', -1, 1);
    function toggle(name, label, help) {
      var r = row(label, help), b = el('button', 'sw' + (st[name] ? '' : ' off'), st[name] ? 'On' : 'Off');
      b.id = 'set-' + name; b.setAttribute('role', 'switch'); b.setAttribute('aria-checked', !!st[name]); b.setAttribute('aria-label', label);
      b.onclick = function () { setting(name, !st[name]); };
      r.appendChild(b);
    }
    var lim = row('Songs per person', 'How many songs one singer can have waiting.'), pick = el('select');
    pick.id = 'set-limit';
    [-1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10].forEach(function (n) {
      var o = el('option', '', n < 0 ? 'No limit' : String(n)); o.value = String(n); if (n === st.limit) o.selected = true; pick.appendChild(o);
    });
    pick.onchange = function () { setting('limit', parseInt(pick.value, 10)); };
    lim.appendChild(pick);
    toggle('fair', 'Fair queue', 'Everyone gets a turn before anyone sings twice. Off: first come, first served.');
    toggle('locked', 'Lock the room', 'No new guests can join. Those already here can go on.');
    toggle('scoring', 'Score the songs', 'Guests who are not singing give a score.');
    toggle('quiet', 'Quiet hours', 'Softer songs from ' + st.quietTimes + '.');
    toggle('youtube', 'YouTube songs', 'Guests can add karaoke videos from YouTube.');
    toggle('photos', 'Photo collage', 'The main phone takes 4 pictures of the singer during each song and shows them together at the end.');
    if (st.photos) toggle('keepPhotos', 'Keep the photos', 'Saved in RemoteTunes/Party photos on the main phone, a folder for each party. Off: guests can still get them during the party.');
    if (st.photos) toggle('guestOldPhotos', 'Guests see earlier parties\' photos', 'Off: only this party\'s.');
    toggle('guestSounds', 'Guest sounds', 'Guests can cheer or applaud from their page while someone sings.');
    if (st.guestSounds) toggle('guestBoo', 'Boo too', 'Adds a Boo button for the guests.');
    toggle('guestsRemove', 'Guests can remove their songs', '');
    toggle('guestsStop', 'Guests can stop their own turn', '');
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
      if (s.number) row.appendChild(el('span', 'num', pad(s.number)));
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
        row.appendChild(el('span', 'num', pad(s.number))); row.appendChild(t); row.appendChild(b);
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
        row.appendChild(el('span', 'num', pad(s.number))); row.appendChild(t); row.appendChild(b);
        b.onclick = function () { act('hadd', { number: s.number }); b.textContent = 'Added'; b.disabled = true; };
        box.appendChild(row);
      });
      if (!(j.songs || []).length) box.appendChild(el('p', 'sub', 'Nothing found.'));
    }).catch(function () { say('The main phone cannot be reached.'); });
  }

  function online(ok) { var c = $('conn'); c.className = 'conn' + (ok ? '' : ' wait'); c.textContent = ok ? 'Connected' : 'Reconnecting'; }
  function poll() { api('hstate').then(function (j) { online(true); if (j.error) say(j.error); else render(j); }).catch(function () { online(false); say('The main phone cannot be reached.'); }); }
  poll();
  setInterval(poll, 2000);
})();
</script>
</body>
</html>
''';
