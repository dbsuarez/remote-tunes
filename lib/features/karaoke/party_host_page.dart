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
  :root { color-scheme: dark; --bg:#10161b; --card:#1a232b; --ink:#eef3f6; --dim:#8da0ad; --accent:#ff2d95; --ok:#2ec4b6; --warn:#ff6b6b; }
  * { box-sizing: border-box; }
  body { margin:0; font-family: system-ui, sans-serif; background:var(--bg); color:var(--ink); }
  header { padding:14px 16px; background:var(--card); position:sticky; top:0; z-index:2; }
  h1 { margin:0; font-size:18px; color:var(--accent); letter-spacing:.06em; }
  .sub { color:var(--dim); font-size:13px; margin-top:2px; }
  main { padding:12px 16px 80px; max-width:560px; margin:0 auto; }
  h2 { font-size:14px; letter-spacing:.08em; text-transform:uppercase; color:var(--dim); margin:20px 0 6px; }
  input { width:100%; padding:12px 14px; border-radius:12px; border:1px solid #2b3945; background:#0d1216; color:var(--ink); font-size:16px; }
  button { border:0; border-radius:10px; padding:10px 14px; background:var(--ok); color:#04201d; font-weight:700; font-size:15px; }
  button.pink { background:var(--accent); color:#fff; }
  button.ghost { background:transparent; color:var(--dim); border:1px solid #2b3945; }
  button.danger { background:transparent; color:var(--warn); border:1px solid #7a3a34; }
  button:disabled { opacity:.5; }
  .now { background:var(--card); border-radius:14px; padding:14px; }
  .now b { display:block; font-size:18px; }
  .now small { color:var(--dim); }
  .bar { display:flex; gap:10px; margin-top:12px; }
  .bar button { flex:1; padding:14px; font-size:16px; }
  .row { display:flex; align-items:center; gap:8px; padding:10px 0; border-bottom:1px solid #202c35; }
  .row .t { flex:1; min-width:0; }
  .row .t b, .row .t span { display:block; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .row .t span { color:var(--dim); font-size:13px; }
  .num { color:var(--accent); font-variant-numeric: tabular-nums; font-size:13px; }
  .row button { padding:8px 10px; }
  .toast { position:fixed; left:12px; right:12px; bottom:16px; max-width:536px; margin:0 auto; padding:14px 16px; border-radius:14px; background:#3a1d1d; color:#ffd2cc; border:1px solid #7a3a34; font-weight:600; z-index:5; }
  .board .row b { font-size:16px; }
  .rank { width:24px; font-weight:800; color:var(--dim); }
  nav { display:flex; gap:6px; margin-top:10px; }
  nav button { flex:1; padding:9px 4px; background:transparent; color:var(--dim); border:1px solid #2b3945; font-size:14px; }
  nav button.on { background:var(--accent); color:#fff; border-color:var(--accent); }
  section[hidden] { display:none; }
  .set { display:flex; align-items:center; gap:10px; padding:12px 0; border-bottom:1px solid #202c35; }
  .set .t { flex:1; min-width:0; }
  .set .t span { display:block; color:var(--dim); font-size:13px; margin-top:2px; }
  .set button { min-width:48px; min-height:44px; }
  .set .val { min-width:52px; text-align:center; font-weight:800; font-variant-numeric: tabular-nums; }
  .set button.off { background:transparent; color:var(--dim); border:1px solid #2b3945; }
  select { padding:10px; border-radius:10px; background:#0d1216; color:var(--ink); border:1px solid #2b3945; font-size:15px; min-height:44px; }
</style>
</head>
<body>
<header><h1>HOST</h1><div class="sub" id="sub">Running the party from here</div>
  <nav><button class="on" data-tab="tQueue">Queue</button><button data-tab="tAdd">Add</button><button data-tab="tLists">Playlists</button><button data-tab="tBoard">Scores</button><button data-tab="tSet">Settings</button></nav>
</header>
<main>
  <div class="now" id="now"></div>
  <div class="bar"><button class="pink" id="play">Pause</button><button id="skip">Skip to next</button></div>

  <section id="tQueue">
    <h2>Coming up</h2>
    <div id="queue"></div>
    <p><button id="savequeue" hidden>Save the queue as a playlist</button> <button class="danger" id="clear">Clear the queue</button></p>
  </section>

  <section id="tAdd" hidden>
    <h2>Add a song</h2>
    <input id="q" placeholder="Search a title, an artist or a number" type="search">
    <div id="results"></div>
  </section>

  <section id="tLists" hidden>
    <h2>Playlists</h2>
    <div id="lists"></div>
    <p class="sub" id="listsHelp">Add all puts a playlist in the queue: as listed, shuffled, or A–Z. Save file keeps it on this phone (in Download): in this phone's karaoke, Playlists, Import playlists.</p>
  </section>

  <section id="tSet" hidden>
    <h2>Settings</h2>
    <div id="settings"></div>
  </section>

  <section id="tBoard" hidden>
    <h2>Leaderboard</h2>
    <div class="board" id="board"></div>
  </section>
</main>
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
    }).catch(function () { say('The main phone cannot be reached.'); });
  }

  // The playlist whose Add all is asking for the order, and what was last drawn.
  var ordering = null, last = null;
  function render(j) {
    last = j;
    var now = $('now'); now.textContent = '';
    if (j.now) {
      now.appendChild(el('small', '', 'Now singing' + (j.now.singer ? ': ' + j.now.singer : '')));
      now.appendChild(el('b', '', j.now.title));
      $('play').textContent = j.now.playing ? 'Pause' : 'Play';
    } else {
      now.appendChild(el('small', '', 'Nobody is singing.'));
      $('play').textContent = 'Play';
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
      var row = el('div', 'row'), t = el('div', 't'), b = el('button', '', 'Add all'), f = el('button', 'ghost', 'Save file');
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
      f.onclick = function () { download(l.id); };
      lb.appendChild(row);
    });
    if (j.said) say(j.said);
    $('savequeue').hidden = !('lists' in j) || !j.queue.length;
    if (j.savedId) download(j.savedId);
    drawSettings(j.settings);
    var board = $('board'); board.textContent = '';
    if (!j.board.length) board.appendChild(el('p', 'sub', 'Nobody has been scored yet.'));
    j.board.forEach(function (b, i) {
      var row = el('div', 'row'), t = el('div', 't');
      row.appendChild(el('span', 'rank', String(i + 1)));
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
      var r = row(label, help), b = el('button', st[name] ? '' : 'off', st[name] ? 'On' : 'Off');
      b.id = 'set-' + name;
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
    if (st.photos) toggle('keepPhotos', 'Keep the photos', 'Saved in RemoteTunes/Party photos on the main phone. Off: gone once shown.');
    toggle('guestsRemove', 'Guests can remove their songs', '');
    toggle('guestsStop', 'Guests can stop their own turn', '');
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

  function poll() { api('hstate').then(function (j) { if (j.error) say(j.error); else render(j); }).catch(function () { say('The main phone cannot be reached.'); }); }
  poll();
  setInterval(poll, 2000);
})();
</script>
</body>
</html>
''';
