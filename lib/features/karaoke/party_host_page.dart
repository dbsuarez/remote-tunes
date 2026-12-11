/// The host's page: opened from a link only the host has (the QR in the host panel), on a second phone, to run the party while the
/// main phone stays on the TV. It shows what is singing and the queue, with the buttons to pause, skip, move and add songs.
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
</style>
</head>
<body>
<header><h1>HOST</h1><div class="sub" id="sub">Running the party from here</div></header>
<main>
  <div class="now" id="now"></div>
  <div class="bar"><button class="pink" id="play">Pause</button><button id="skip">Skip to next</button></div>

  <h2>Coming up</h2>
  <div id="queue"></div>
  <p><button class="danger" id="clear">Clear the queue</button></p>

  <h2>Add a song</h2>
  <input id="q" placeholder="Search a title, an artist or a number" type="search">
  <div id="results"></div>

  <h2>Leaderboard</h2>
  <div class="board" id="board"></div>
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

  function render(j) {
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
      var x = el('button', 'danger', '✕'); x.onclick = function () { act('hremove', { index: i }); };
      row.appendChild(x);
      box.appendChild(row);
    });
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
