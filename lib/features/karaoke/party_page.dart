/// The page guests open from the QR code: their name, a search for songs and a songbook to leaf through, the list of what is coming. Plain HTML and
/// JavaScript, served by the phone itself (nothing is loaded from the internet).
library;

const partyPage = r'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Karaoke</title>
<style>
  :root { color-scheme: dark; --bg:#10161b; --card:#1a232b; --ink:#eef3f6; --dim:#8da0ad; --accent:#2ec4b6; --warn:#ff6b6b; }
  [hidden] { display:none !important; }
  * { box-sizing: border-box; }
  body { margin:0; font-family: system-ui, sans-serif; background:var(--bg); color:var(--ink); }
  header { padding:14px 16px; background:var(--card); position:sticky; top:0; z-index:2; }
  h1 { margin:0; font-size:18px; }
  .sub { color:var(--dim); font-size:13px; margin-top:2px; }
  main { padding:12px 16px 80px; max-width:560px; margin:0 auto; }
  input { width:100%; padding:12px 14px; border-radius:12px; border:1px solid #2b3945; background:#0d1216; color:var(--ink); font-size:16px; }
  button { border:0; border-radius:10px; padding:10px 14px; background:var(--accent); color:#04201d; font-weight:700; font-size:15px; }
  button.ghost { background:transparent; color:var(--dim); border:1px solid #2b3945; }
  .row { display:flex; align-items:center; gap:10px; padding:10px 0; border-bottom:1px solid #202c35; }
  .row .t { flex:1; min-width:0; }
  .row .t b, .row .t span { display:block; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .row .t span { color:var(--dim); font-size:13px; }
  .num { color:var(--accent); font-variant-numeric: tabular-nums; font-size:13px; }
  .now { background:var(--card); border-radius:14px; padding:12px 14px; margin:12px 0; }
  .now small { color:var(--dim); display:block; }
  .msg { color:var(--warn); min-height:20px; margin:8px 0; font-size:14px; }
  .msg.ok { color:var(--accent); }
  .toast { position:fixed; left:12px; right:12px; bottom:16px; max-width:536px; margin:0 auto; padding:14px 16px; border-radius:14px; background:#3a1d1d; color:#ffd2cc; border:1px solid #7a3a34; font-size:16px; font-weight:600; box-shadow:0 6px 24px rgba(0,0,0,.5); z-index:5; }
  .toast.ok { background:#10372f; color:#baf5e8; border-color:#1f6f5e; }
  .yt { display:flex; gap:8px; margin:8px 0; }
  .yt > * { flex:1; text-align:center; }
  a.go { border-radius:10px; padding:10px 14px; background:#ff4040; color:#fff; font-weight:700; font-size:15px; text-decoration:none; }
  .row img { width:80px; height:45px; object-fit:cover; border-radius:8px; background:#202c35; flex:none; }
  button.star { font-size:24px; line-height:1; padding:6px 10px; }
  button.star.on { color:#ffd43b; border-color:#ffd43b; background:rgba(255,212,59,.16); }
  .favbar { display:flex; align-items:center; justify-content:space-between; gap:10px; position:relative; margin:10px 0 2px; }
  .menu { position:absolute; right:0; top:100%; margin-top:6px; min-width:220px; padding:6px; border-radius:14px; background:#22303a; border:1px solid #34444f; box-shadow:0 10px 30px rgba(0,0,0,.6); z-index:4; }
  .menu button { display:flex; gap:10px; width:100%; padding:13px 12px; background:transparent; color:var(--ink); font-weight:500; text-align:left; }
  .menu button::before { content:''; width:16px; flex:none; color:var(--accent); }
  .menu button.on { color:var(--accent); font-weight:700; }
  .menu button.on::before { content:'✓'; }
  button.done { background:#1f6f5e; color:#baf5e8; }
  button:disabled { opacity:.7; }
  .tabs { display:flex; gap:8px; margin:10px 0; }
  .tabs button { flex:1; background:var(--card); color:var(--dim); }
  .tabs button.on { background:var(--accent); color:#04201d; }
  /* Icons only; the open one also says its name, as a phone has no pointer to hover for a tooltip. */
  #maintabs button { display:flex; align-items:center; justify-content:center; gap:8px; min-height:46px; padding:10px; }
  #maintabs button.on { flex:2; }
  #maintabs svg { width:24px; height:24px; flex:none; fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
  #maintabs button:not(.on) span { display:none; }
  #letters { display:flex; gap:6px; overflow-x:auto; padding:8px 0; }
  #letters button { padding:8px 12px; min-width:40px; background:var(--card); color:var(--ink); }
  #letters button.on { background:var(--accent); color:#04201d; }
  .pager { display:flex; align-items:center; justify-content:space-between; gap:10px; margin:12px 0; color:var(--dim); font-size:14px; }
  .pager button { background:var(--card); color:var(--ink); }
  .pager button:disabled { opacity:.35; }
  .alert { margin-top:10px; padding:12px 14px; border-radius:12px; background:#5c1f1f; color:#ffe1dc; font-size:15px; font-weight:700; }
  .alert.wait { background:#4a3a12; color:#ffe9b0; }
  h2 { font-size:14px; letter-spacing:.08em; text-transform:uppercase; color:var(--dim); margin:18px 0 4px; }
</style>
</head>
<body>
<header><h1>Karaoke</h1><div class="sub" id="sub">Join and pick your songs</div><div class="alert" id="alert" role="alert" hidden></div></header>
<main>
  <section id="join">
    <p>Your name, so everyone knows whose song is next.</p>
    <input id="name" maxlength="20" placeholder="Your name" autocomplete="nickname">
    <p><button id="go">Join</button></p>
    <div class="msg" id="joinmsg"></div>
  </section>
  <section id="app" hidden>
    <div class="now" id="now"></div>
    <div id="reportbox" hidden><button class="ghost" id="report">Something wrong with this song?</button></div>
    <div class="now" id="reasons" hidden><small>What is wrong?</small><div id="reasonlist"></div></div>
    <div class="now" id="vote" hidden>
      <small>Give the singer a score</small>
      <input id="score" type="range" min="0" max="100" value="80">
      <p><b id="scoreval">80</b> <button id="send">Send score</button></p>
      <div class="msg ok" id="votemsg"></div>
    </div>
    <div class="now" id="last" hidden></div>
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
      <div class="favbar" id="favbar"><span class="sub" id="favcount"></span><button class="ghost" id="favsort" aria-haspopup="menu" aria-expanded="false"></button><div class="menu" id="favmenu" role="menu" hidden></div></div>
      <div id="favrows"></div>
    </div>
    <div id="ytrows" hidden></div>
    <div class="pager" id="pager" hidden><button id="prev">Previous</button><span id="pageinfo"></span><button id="next">Next</button></div>
    <h2>Coming up</h2>
    <div id="queue"></div>
  </section>
</main>
<div class="toast" id="toast" role="status" aria-live="polite" hidden></div>
<script>
(function () {
  var room = new URLSearchParams(location.search).get('r') || '';
  var token = localStorage.getItem('party-token-' + room) || '';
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

  function show(joined) { $('join').hidden = joined; $('app').hidden = !joined; }

  $('go').onclick = function () {
    var name = $('name').value.trim();
    if (!name) { $('joinmsg').textContent = 'Type your name first.'; return; }
    api('join', { name: name }).then(function (j) {
      if (j.token) { token = j.token; localStorage.setItem('party-token-' + room, token); $('sub').textContent = 'Singing as ' + j.name; show(true); refresh(); }
      else { $('joinmsg').textContent = j.error || 'Could not join.'; }
    }).catch(function () { $('joinmsg').textContent = 'The host cannot be reached.'; });
  };

  // How a song is named to the host: by its number, or by its video.
  function ref(s, more) { var r = more || {}; r.token = token; if (s.video) r.video = s.video; else r.number = s.number; return r; }
  function reserve(s, btn) {
    if (btn) { btn.disabled = true; btn.textContent = 'Reserving…'; }
    api('reserve', ref(s)).then(function (j) {
      if (j.ok) {
        countFav(s);
        say('Reserved: ' + j.title + (j.position === 1 ? ' (next)' : ' (number ' + j.position + ')'), true);
        if (btn) { btn.textContent = 'Reserved ✓'; btn.className = 'done'; setTimeout(function () { btn.disabled = false; btn.textContent = 'Reserve'; btn.className = ''; }, 4000); }
        refresh();
      } else {
        say(j.error || 'Could not reserve.');
        if (btn) { btn.disabled = false; btn.textContent = 'Reserve'; }
      }
    }).catch(function () {
      say('The host cannot be reached. Try again.');
      if (btn) { btn.disabled = false; btn.textContent = 'Reserve'; }
    });
  }
  function remove(s) { api('remove', ref(s)).then(function () { refresh(); }); }

  $('score').oninput = function () { $('scoreval').textContent = $('score').value; };
  $('send').onclick = function () {
    api('vote', { token: token, score: parseInt($('score').value, 10) }).then(function (j) {
      $('votemsg').textContent = j.ok ? 'Thanks! You can change it until the song ends.' : (j.error || 'Could not send.');
    });
  };

  function songRows(box, songs) {
    songs.forEach(function (s) {
      var row = el('div', 'row'), t = el('div', 't'), b = el('button', '', 'Reserve');
      var star = s.video ? null : el('button', 'ghost star');
      function paint() {
        var on = !!favs()[s.number];
        star.textContent = on ? '★' : '☆'; star.className = 'ghost star' + (on ? ' on' : '');
        star.title = on ? 'Take out of favourites' : 'Favourite'; star.setAttribute('aria-pressed', on);
      }
      if (star) paint();
      if (star) star.onclick = function () { toggleFav(s); paint(); say(favs()[s.number] ? 'Added to favourites' : 'Taken out of favourites', true); };
      t.appendChild(el('b', '', s.title)); t.appendChild(el('span', '', s.artist));
      if (s.video) { var pic = el('img'); pic.alt = ''; pic.loading = 'lazy'; pic.src = 'https://i.ytimg.com/vi/' + s.video + '/mqdefault.jpg'; row.appendChild(pic); }
      else row.appendChild(el('span', 'num', pad(s.number)));
      row.appendChild(t); if (star) row.appendChild(star); row.appendChild(b);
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
  var now_ = 'search', ytTurn = 0;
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
    $('favbox').hidden = which !== 'fav'; favMenu(false);
    $('tab-yt').className = which === 'yt' ? 'on' : ''; $('ytbox').hidden = which !== 'yt'; $('ytrows').hidden = which !== 'yt'; now_ = which;
    if (which === 'yt') ytTyped();
    if (which === 'book') leaf();
    if (which === 'fav') showFavs();
  }
  // Favourites stay on this phone (in the browser), by song number.
  function favs() { try { return JSON.parse(localStorage.getItem('party-favs') || '{}'); } catch (e) { return {}; } }
  function toggleFav(s) {
    var f = favs();
    if (f[s.number]) delete f[s.number]; else f[s.number] = { number: s.number, title: s.title, artist: s.artist, at: Date.now(), times: 0 };
    localStorage.setItem('party-favs', JSON.stringify(f));
  }
  // A saved song that is reserved counts one more, for the order "Most reserved".
  function countFav(s) {
    var f = favs();
    if (s.video || !f[s.number]) return;
    f[s.number].times = (f[s.number].times || 0) + 1;
    try { localStorage.setItem('party-favs', JSON.stringify(f)); } catch (e) {}
  }
  // The orders of the saved songs. The choice stays on this phone, but for a shuffle, which is for now only.
  function words(a, b) { return String(a || '').localeCompare(String(b || ''), undefined, { sensitivity: 'base', numeric: true }); }
  function byTitle(a, b) { return words(a.title, b.title) || words(a.artist, b.artist) || a.number - b.number; }
  var orders = {
    title: ['Title A–Z', byTitle],
    artist: ['Artist A–Z', function (a, b) { return words(a.artist, b.artist) || byTitle(a, b); }],
    recent: ['Recently added', function (a, b) { return (b.at || 0) - (a.at || 0) || byTitle(a, b); }],
    often: ['Most reserved', function (a, b) { return (b.times || 0) - (a.times || 0) || byTitle(a, b); }],
    mix: ['Shuffle', null]
  };
  var order = localStorage.getItem('party-favsort');
  if (!order || !Object.prototype.hasOwnProperty.call(orders, order)) order = 'title';
  function favMenu(open) { $('favmenu').hidden = !open; $('favsort').setAttribute('aria-expanded', open); }
  Object.keys(orders).forEach(function (k) {
    var b = el('button', '', orders[k][0]); b.setAttribute('role', 'menuitemradio'); b.id = 'sort-' + k;
    b.onclick = function () {
      order = k;
      if (k !== 'mix') { try { localStorage.setItem('party-favsort', k); } catch (e) {} }
      favMenu(false); showFavs();
    };
    $('favmenu').appendChild(b);
  });
  $('favsort').onclick = function () { favMenu($('favmenu').hidden); };
  document.addEventListener('click', function (e) { if (!$('favbar').contains(e.target)) favMenu(false); });
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape') favMenu(false); });
  function showFavs() {
    var box = $('favrows'); box.textContent = '';
    var list = Object.keys(favs()).map(function (k) { return favs()[k]; });
    if (orders[order][1]) list.sort(orders[order][1]);
    else for (var i = list.length - 1; i > 0; i--) { var r = Math.floor(Math.random() * (i + 1)), x = list[i]; list[i] = list[r]; list[r] = x; }
    Object.keys(orders).forEach(function (k) { $('sort-' + k).className = k === order ? 'on' : ''; $('sort-' + k).setAttribute('aria-checked', k === order); });
    $('favsort').textContent = '⇅ ' + orders[order][0] + ' ▾';
    $('favcount').textContent = list.length + (list.length === 1 ? ' song' : ' songs');
    $('favbar').hidden = list.length < 2;
    songRows(box, list);
    if (!list.length) box.appendChild(el('p', 'sub', 'Tap ☆ on a song to keep it here.'));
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
      if (j.error) { if (j.status === 401) { token = ''; localStorage.removeItem('party-token-' + room); show(false); } return; }
      var now = $('now'); now.textContent = '';
      if (j.now) { now.appendChild(el('small', '', 'Now singing' + (j.now.singer ? ': ' + j.now.singer : ''))); now.appendChild(el('b', '', j.now.title)); }
      else now.appendChild(el('small', '', 'Nobody is singing yet.'));
      $('reportbox').hidden = !j.now; if (!j.now) { reasonsOpen = false; $('reasons').hidden = true; }
      var vote = $('vote');
      var canVote = !!(j.now && j.now.canVote);
      if (canVote && vote.hidden) { $('votemsg').textContent = ''; if (j.now.myVote !== null && j.now.myVote !== undefined) { $('score').value = j.now.myVote; $('scoreval').textContent = j.now.myVote; } }
      vote.hidden = !canVote;
      var last = $('last'); last.textContent = '';
      if (j.last && !j.now) { last.hidden = false; last.appendChild(el('small', '', 'Last song: ' + j.last.title + ' (' + j.last.singer + ')')); last.appendChild(el('b', '', j.last.score + ' - ' + j.last.tier)); last.appendChild(el('small', '', j.last.line)); }
      else last.hidden = true;
      $('tab-yt').hidden = !j.youtube; $('ygo').hidden = !(j.youtube && j.youtube.search);
      if (!j.youtube && now_ === 'yt') mode('search');
      // How many songs of this guest wait, against the limit, always in view next to the search box.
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
        if (s.mine && j.canRemove !== false) { var x = el('button', 'ghost', 'Remove'); x.onclick = function () { remove(s); }; row.appendChild(x); }
        box.appendChild(row);
      });
    }).catch(function () {});
  }

  if (token) { show(true); refresh(); } else show(false);
  setInterval(refresh, 3000);
})();
</script>
</body>
</html>
''';
