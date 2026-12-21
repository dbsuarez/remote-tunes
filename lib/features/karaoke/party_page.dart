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
  :root { color-scheme: dark; --bg:#06080b; --glass:rgba(255,255,255,.055); --glass2:rgba(255,255,255,.1); --line:rgba(255,255,255,.11); --ink:#f2f6f9; --dim:#98a8b4; --accent:#41d9e3; --accent2:#1fb0c2; --pink:#ff4fa3; --warn:#ff6b6b; --gold:#ffd43b; }
  [hidden] { display:none !important; }
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  html { background:var(--bg); }
  /* Teal above, dark in the middle, magenta below: the light of a karaoke room. */
  body { margin:0; min-height:100vh; font-family: system-ui, -apple-system, 'Segoe UI', Roboto, sans-serif; color:var(--ink);
    background: radial-gradient(120% 60% at 0% 0%, rgba(20,110,120,.55), transparent 60%), radial-gradient(120% 60% at 100% 100%, rgba(120,20,100,.55), transparent 60%), var(--bg);
    background-attachment: fixed; }
  header { padding:12px 16px 10px; position:sticky; top:0; z-index:2; background:rgba(6,10,13,.72); backdrop-filter:blur(14px); -webkit-backdrop-filter:blur(14px); border-bottom:1px solid var(--line); }
  .brand { display:flex; align-items:center; gap:10px; max-width:560px; margin:0 auto; }
  .brand svg { width:30px; height:30px; flex:none; }
  .bt { flex:1; min-width:0; }
  h1 { margin:0; font-size:19px; font-weight:800; letter-spacing:.02em; background:linear-gradient(90deg,#5ee9f0,#b98cff 60%,#ff6fb5); -webkit-background-clip:text; background-clip:text; color:transparent; white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .sub { color:var(--dim); font-size:13px; margin-top:2px; }
  .bt .sub { white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .conn { flex:none; font-size:11px; font-weight:800; letter-spacing:.08em; text-transform:uppercase; padding:5px 10px; border-radius:99px; color:#5ee08a; background:rgba(46,204,113,.1); border:1px solid rgba(46,204,113,.35); }
  .conn::before { content:'●'; margin-right:5px; }
  .conn.wait { color:#ffd166; background:rgba(255,209,102,.1); border-color:rgba(255,209,102,.4); }
  .conn.lost { color:#ff7b7b; background:rgba(255,107,107,.1); border-color:rgba(255,107,107,.4); }
  main { padding:12px 16px 120px; max-width:560px; margin:0 auto; }
  input { width:100%; padding:13px 14px; border-radius:14px; border:1px solid var(--line); background:rgba(0,0,0,.35); color:var(--ink); font-size:16px; outline:none; }
  input:focus { border-color:var(--accent); box-shadow:0 0 0 3px rgba(65,217,227,.18); }
  input[type=range] { padding:0; border:0; background:transparent; box-shadow:none; accent-color:var(--pink); height:36px; }
  button, a.btn { border:0; border-radius:12px; padding:11px 16px; min-height:44px; background:linear-gradient(180deg,#5ce6ee,var(--accent2)); color:#032226; font-weight:800; font-size:15px; box-shadow:inset 0 1px 0 rgba(255,255,255,.35), 0 4px 14px rgba(0,0,0,.3); cursor:pointer; text-decoration:none; display:inline-flex; align-items:center; justify-content:center; gap:6px; transition:transform .08s ease, filter .15s; }
  button:active, a.btn:active { transform:scale(.96); filter:brightness(1.1); }
  button.ghost { background:var(--glass); color:var(--ink); border:1px solid var(--line); box-shadow:none; font-weight:600; }
  button:disabled { opacity:.45; transform:none; }
  .card, .now { background:var(--glass); border:1px solid var(--line); border-radius:18px; padding:14px 16px; margin:12px 0; }
  .now small { color:var(--dim); display:block; font-size:12px; letter-spacing:.04em; }
  .now b { font-size:17px; }
  #now b { display:block; font-size:20px; margin-top:2px; }
  .ready { background:linear-gradient(135deg,#ffd43b,#ff9f1c); color:#241600; border-radius:18px; padding:14px; margin:12px 0; text-align:center; font-weight:600; box-shadow:0 8px 30px rgba(255,180,40,.35); animation:pulse 1.2s ease-in-out infinite alternate; }
  .ready b { font-size:1.35em; display:block; }
  @keyframes pulse { from { transform:scale(1); } to { transform:scale(1.03); } }
  #mine { margin-top:10px; }
  /* The melody of the song being sung, as on the TV: a note, the percent and a bar; each tap one step louder. */
  .melbtn { display:inline-flex; flex-direction:column; align-items:stretch; gap:6px; }
  .melbtn .mellab { font-weight:700; }
  .melbar { display:block; height:8px; border-radius:4px; background:rgba(255,255,255,.15); overflow:hidden; }
  .melbar i { display:block; height:100%; width:0; background:var(--gold); transition:width .25s; }
  .melbtn.off .mellab { color:var(--dim); }
  #padmelody { justify-content:center; padding:6px 12px; }
  #padmelody .mellab { white-space:nowrap; }
  /* Held, the button opens the levels (no text selection or the phone's own menu on a long press). */
  #padmelody { -webkit-touch-callout:none; -webkit-user-select:none; user-select:none; touch-action:manipulation; }
  .melpick { display:flex; gap:6px; margin-top:12px; }
  .melpick[hidden] { display:none; }
  .melpick button { flex:1 1 0; min-width:0; min-height:48px; padding:6px 4px; font-size:15px; }
  /* Me: the guest's name opens one sheet with everything about them (name, melody, vibrate); nothing of it elsewhere. */
  #meopen { width:100%; justify-content:flex-start; gap:10px; padding:10px 14px; }
  #meopen .who { flex:1; min-width:0; text-align:left; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  #meopen .chev { color:var(--dim); font-size:20px; }
  #meopen svg { width:22px; height:22px; flex:none; fill:none; stroke:var(--accent); stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
  .sheetwrap { position:fixed; inset:0; z-index:50; background:rgba(0,0,0,.6); display:flex; align-items:flex-end; }
  .sheet { width:100%; max-width:560px; margin:0 auto; background:#10161b; border:1px solid var(--line); border-bottom:0; border-radius:22px 22px 0 0; padding:16px 18px calc(22px + env(safe-area-inset-bottom)); box-shadow:0 -10px 40px rgba(0,0,0,.5); }
  .sheethead { display:flex; align-items:center; justify-content:space-between; margin-bottom:4px; }
  .sheethead b { font-size:18px; }
  .setrow { display:flex; align-items:center; justify-content:space-between; gap:12px; padding:14px 0; border-top:1px solid var(--line); }
  .setname { flex:1; min-width:0; font-size:16px; }
  #namerow .setname { flex:none; color:var(--dim); }
  #namerow b { flex:1; min-width:0; font-size:16px; text-align:right; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  #nameedit input { flex:1; min-width:0; }
  /* One kind of control for every yes-or-no: a switch. */
  button.switch { flex:none; width:52px; min-height:30px; height:30px; padding:0; border-radius:99px; background:rgba(255,255,255,.16); box-shadow:none; position:relative; justify-content:flex-start; transition:background .15s; }
  button.switch i { position:absolute; top:3px; left:3px; width:24px; height:24px; border-radius:50%; background:#fff; transition:transform .15s; }
  button.switch[aria-checked="true"] { background:var(--accent2); }
  button.switch[aria-checked="true"] i { transform:translateX(22px); }
  button.switch:active { transform:none; }
  button:focus-visible, input:focus-visible { outline:3px solid var(--accent); outline-offset:2px; }
  @media (prefers-reduced-motion: reduce) { button.switch, button.switch i { transition:none; } }
  #stopask small { margin-bottom:8px; }
  #stopyes { background:linear-gradient(180deg,#ff7b7b,#e04848); color:#fff; }
  textarea { width:100%; margin:8px 0; padding:10px; border-radius:14px; border:1px solid var(--line); background:rgba(0,0,0,.35); color:var(--ink); font:14px system-ui, sans-serif; }
  /* Lists of songs: one glass panel, a row each. */
  .list { background:var(--glass); border:1px solid var(--line); border-radius:18px; padding:2px 12px; margin:10px 0; }
  .list:empty { display:none; }
  .list > p { margin:12px 2px; }
  .row { display:flex; align-items:center; gap:10px; padding:11px 0; border-bottom:1px solid rgba(255,255,255,.07); }
  .row:last-child { border-bottom:0; }
  .row .t { flex:1; min-width:0; }
  .row .t b, .row .t span { display:block; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .row .t b { font-size:15.5px; }
  .row .t span { color:var(--dim); font-size:13px; margin-top:1px; }
  .row button { min-height:40px; padding:8px 11px; }
  .num { color:#7fdcff; font-variant-numeric: tabular-nums; font-size:12px; font-weight:700; flex:none; min-width:calc(6ch + 16px); text-align:center; padding:3px 7px; border-radius:7px; border:1px solid rgba(80,170,255,.45); background:rgba(40,120,255,.12); }
  .row.gone { opacity:.5; }
  .msg { color:var(--warn); min-height:0; margin:6px 0; font-size:14px; }
  .msg:empty { display:none; }
  .msg.ok { color:var(--accent); }
  .toast { position:fixed; left:12px; right:12px; bottom:96px; max-width:536px; margin:0 auto; padding:14px 16px; border-radius:16px; background:rgba(70,22,22,.92); color:#ffd2cc; border:1px solid #7a3a34; font-size:16px; font-weight:600; box-shadow:0 10px 30px rgba(0,0,0,.55); z-index:6; backdrop-filter:blur(10px); }
  .toast.ok { background:rgba(12,60,52,.92); color:#baf5e8; border-color:#1f6f5e; }
  .yt { display:flex; gap:8px; margin:8px 0; }
  .yt > * { flex:1; text-align:center; }
  a.go { border-radius:12px; padding:11px 14px; background:linear-gradient(180deg,#ff5a5a,#d92b2b); color:#fff; font-weight:800; font-size:15px; text-decoration:none; display:flex; align-items:center; justify-content:center; }
  .row img { width:80px; height:45px; object-fit:cover; border-radius:8px; background:#202c35; flex:none; }
  .row.video { gap:8px; }
  .row.video img { width:64px; height:36px; }
  .row.video .t b { white-space:normal; display:-webkit-box; -webkit-box-orient:vertical; -webkit-line-clamp:2; font-size:14px; }
  /* Small buttons of a song: a star to save it, a plus to reserve it. */
  .row button.star, .row button.add { width:44px; height:44px; min-height:44px; padding:0; flex:none; line-height:1; border-radius:12px; }
  button.star { font-size:18px; }
  button.add { font-size:24px; background:linear-gradient(180deg,#ffb347,#ff8a00); color:#2a1500; }
  button.add.done { font-size:18px; }
  button.star.on { color:var(--gold); border-color:var(--gold); background:rgba(255,212,59,.16); }
  button.done { background:linear-gradient(180deg,#3fcf8e,#1f9a63); color:#04140c; }
  .favbar { display:flex; align-items:center; justify-content:space-between; gap:10px; position:relative; margin:10px 0 2px; }
  .menu { position:absolute; right:0; top:100%; margin-top:6px; min-width:230px; padding:6px; border-radius:16px; background:rgba(28,38,46,.97); border:1px solid var(--line); box-shadow:0 14px 40px rgba(0,0,0,.6); z-index:4; }
  .menu button { display:flex; justify-content:flex-start; gap:10px; width:100%; padding:13px 12px; background:transparent; color:var(--ink); font-weight:500; text-align:left; box-shadow:none; }
  .menu button::before { content:''; width:16px; flex:none; color:var(--accent); }
  .menu button.on { color:var(--accent); font-weight:700; }
  .menu button.on::before { content:'✓'; }
  .menu hr { border:0; border-top:1px solid var(--line); margin:6px 4px; }
  /* The parts of the page, in a bar that floats above the bottom, where the thumb is. */
  nav { position:fixed; left:10px; right:10px; bottom:calc(10px + env(safe-area-inset-bottom)); max-width:540px; margin:0 auto; z-index:3; display:flex; gap:4px; padding:6px; border-radius:24px; background:rgba(20,26,32,.82); border:1px solid var(--line); backdrop-filter:blur(16px); -webkit-backdrop-filter:blur(16px); box-shadow:0 10px 30px rgba(0,0,0,.5); }
  nav button { flex:1; display:flex; flex-direction:column; align-items:center; gap:3px; min-height:54px; padding:7px 0 6px; border-radius:18px; background:transparent; color:var(--dim); font-size:12px; font-weight:600; box-shadow:none; }
  nav button.on { color:var(--accent); background:rgba(65,217,227,.12); border:1px solid rgba(65,217,227,.3); }
  .pager { display:flex; align-items:center; justify-content:space-between; gap:12px; margin:14px 0 6px; }
  .pager button { min-width:96px; }
  .pager button[disabled] { opacity:.35; }
  .src { display:inline-flex; vertical-align:-3px; margin-right:6px; color:var(--dim); }
  .src svg { width:17px; height:17px; fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
  .src.tv { color:var(--accent); }
  nav svg, #maintabs svg { width:24px; height:24px; flex:none; fill:none; stroke:currentColor; stroke-width:2; stroke-linecap:round; stroke-linejoin:round; }
  nav .badge { display:inline-block; min-width:18px; margin-left:4px; padding:1px 5px; border-radius:9px; background:rgba(255,255,255,.14); color:var(--ink); font-size:11px; }
  nav .badge.hot { background:var(--gold); color:#2b2300; }
  .tabs { display:flex; gap:4px; margin:10px 0; padding:4px; border-radius:16px; background:rgba(0,0,0,.3); border:1px solid var(--line); }
  .tabs button { flex:1; background:transparent; color:var(--dim); box-shadow:none; border-radius:12px; font-weight:700; }
  .tabs button.on { background:rgba(255,255,255,.13); color:var(--ink); box-shadow:inset 0 1px 0 rgba(255,255,255,.12); }
  /* Icons only; the open one also says its name, as a phone has no pointer to hover for a tooltip. */
  #share button, #carry button { margin:6px 2px 0 0; }
  #maintabs button { display:flex; align-items:center; justify-content:center; gap:8px; min-height:46px; padding:10px 6px; }
  #maintabs button.on { flex:2.2; color:var(--accent); }
  #maintabs button:not(.on) span { display:none; }
  #letters { display:flex; gap:6px; overflow-x:auto; padding:8px 0; scrollbar-width:none; }
  #letters button { padding:8px 12px; min-width:42px; background:var(--glass); color:var(--ink); border:1px solid var(--line); box-shadow:none; }
  #letters button.on { background:linear-gradient(180deg,#5ce6ee,var(--accent2)); color:#032226; }
  .pager { display:flex; align-items:center; justify-content:space-between; gap:10px; margin:12px 0; color:var(--dim); font-size:14px; }
  .pager button { background:var(--glass); color:var(--ink); border:1px solid var(--line); box-shadow:none; }
  .pager button:disabled { opacity:.35; }
  .alert { max-width:560px; margin:10px auto 0; padding:12px 14px; border-radius:14px; background:#5c1f1f; color:#ffe1dc; font-size:15px; font-weight:700; }
  .alert.wait { background:#4a3a12; color:#ffe9b0; }
  #extras .end { color:var(--dim); font-size:13px; flex:none; }
  #extras .place { width:26px; text-align:center; font-weight:800; color:var(--dim); flex:none; }
  #extras .place.p1 { color:#ffd54f; } #extras .place.p2 { color:#cfd8dc; } #extras .place.p3 { color:#ffab73; }
  #extras h2 { margin-top:22px; }
  #qr { width:210px; max-width:70%; margin:10px auto; }
  #qr svg { display:block; width:100%; height:auto; border-radius:12px; }
  #joinurl { word-break:break-all; text-align:center; }
  #invite p { text-align:center; }
  .favbtns { display:flex; gap:8px; }
  #older .row .t span { white-space:normal; }
  h2 { font-size:12px; letter-spacing:.12em; text-transform:uppercase; color:var(--dim); margin:20px 2px 6px; font-weight:800; }
  /* Joining: one card in the middle. */
  #join { margin-top:8vh; }
  #join .card { padding:22px 18px; text-align:center; }
  #join .card b { font-size:22px; display:block; margin-bottom:6px; }
  #join p { color:var(--dim); }
  #go { width:100%; margin-top:12px; min-height:52px; font-size:17px; }
  .search { position:relative; }
  .search svg { position:absolute; left:14px; top:50%; width:20px; height:20px; margin-top:-10px; fill:none; stroke:var(--accent); stroke-width:2.4; stroke-linecap:round; pointer-events:none; }
  /* The search box stands out: a coloured border, a lighter inside. */
  .search input { padding-left:44px; border:2px solid rgba(65,217,227,.6); background:rgba(255,255,255,.08); }
  .search input::placeholder { color:#b9c3d6; }
  /* The keypad: a number shown like a karaoke machine's, the keys under it. */
  .lcd { margin:10px 0 8px; padding:14px 10px; border-radius:18px; text-align:center; font:700 44px/1 ui-monospace, 'SFMono-Regular', Menlo, Consolas, monospace; letter-spacing:.14em; color:#6ff0ff; text-shadow:0 0 12px rgba(80,230,255,.7); background:linear-gradient(180deg,rgba(0,20,30,.85),rgba(0,10,16,.9)); border:1px solid rgba(80,230,255,.3); box-shadow:inset 0 2px 14px rgba(0,0,0,.6); font-variant-numeric:tabular-nums; }
  .lcd i { font-style:normal; opacity:.22; }
  .padsong { min-height:46px; text-align:center; margin:2px 0 10px; }
  .padsong b { display:block; font-size:17px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .padsong span { color:var(--dim); font-size:13px; }
  .keys { display:grid; grid-template-columns:repeat(3,1fr); gap:10px; }
  .keys button { min-height:62px; font-size:26px; font-weight:700; border-radius:16px; color:var(--ink); background:linear-gradient(180deg,rgba(255,255,255,.12),rgba(255,255,255,.04)); border:1px solid var(--line); box-shadow:inset 0 1px 0 rgba(255,255,255,.12), 0 4px 10px rgba(0,0,0,.35); }
  .keys button.clr { color:#ff6b6b; font-size:17px; font-weight:800; }
  .keys button.back { font-size:22px; }
  .padact { display:flex; gap:10px; margin-top:12px; }
  /* The singer's own song, while they sing it: key and speed, each with a step down, what it is now, and a step up. */
  .padtune { display:grid; grid-template-columns:1fr 1fr; gap:10px; margin-top:12px; }
  .tune { display:flex; align-items:center; gap:6px; padding:6px; border-radius:16px; background:var(--glass); border:1px solid var(--line); }
  .tune button { flex:none; width:48px; min-width:48px; min-height:48px; padding:0; font-size:22px; }
  .tune span { flex:1; min-width:0; text-align:center; line-height:1.15; }
  .tune small { display:block; color:var(--dim); font-size:11px; letter-spacing:.06em; text-transform:uppercase; }
  .tune b { font-variant-numeric:tabular-nums; font-size:17px; }
  /* Melody, Save and RESERVE: three of the same size. */
  .padact button { flex:1 1 0; min-width:0; min-height:58px; font-size:16px; }
  #padres { background:linear-gradient(180deg,#ffb347,#ff8a00); color:#2a1500; letter-spacing:.04em; }
  #padstar.on { color:var(--gold); border-color:var(--gold); background:rgba(255,212,59,.16); }
  /* Sounds: big pads to cheer the singer on. */
  .pads { display:grid; grid-template-columns:repeat(auto-fit,minmax(96px,1fr)); gap:12px; margin-top:12px; }
  .snd:disabled { opacity:1; }
  .snd.idle { opacity:.4; filter:saturate(.4); }
  .snd .cool { color:#fff; text-shadow:0 2px 10px rgba(0,0,0,.6); }
  #sndnow { text-align:center; }
  #sndnow b { display:block; font-size:22px; margin-top:4px; }
  .padsong span { display:block; }
  #quota { margin:8px 4px; }
  button.link { background:transparent; border:0; box-shadow:none; color:var(--dim); font-weight:600; font-size:13.5px; padding:6px 4px; min-height:36px; text-decoration:underline; text-underline-offset:3px; }
  .scorebar { display:flex; align-items:center; gap:14px; margin:6px 0 0; }
  #scoreval { font-size:34px; font-weight:800; min-width:2.2ch; color:var(--pink); font-variant-numeric:tabular-nums; }
  .scorebar button { flex:1; }
  #queue .row button { min-width:40px; padding:6px 9px; font-size:14px; }
  #queue .row button.x { color:var(--warn); }
  /* The guest's own song: the title has the whole first line; their name and the buttons share the second. */
  #queue .row.mine .t span.by { display:flex; align-items:center; gap:6px; margin-top:6px; white-space:normal; overflow:visible; }
  #queue .row.mine .by .who { flex:1; min-width:0; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  #queue .row.mine .by button { flex:none; color:var(--ink); }
  #queue .row.mine .by button.x { color:var(--warn); }
  #extras .row { padding:11px 12px; margin:6px 0; background:var(--glass); border:1px solid var(--line); border-radius:14px; }
  #extras .row:last-child { border-bottom:1px solid var(--line); }
  .snd { position:relative; overflow:hidden; flex-direction:column; min-height:128px; border-radius:22px; color:#fff; font-size:15px; letter-spacing:.06em; text-transform:uppercase; border:1px solid rgba(255,255,255,.14); }
  .snd .ico { font-size:42px; line-height:1; filter:drop-shadow(0 3px 6px rgba(0,0,0,.4)); }
  .snd.cheer { background:linear-gradient(160deg,#2b7bd6,#163f78); }
  .snd.applause { background:linear-gradient(160deg,#2fa36b,#14553a); }
  .snd.boo { background:linear-gradient(160deg,#9a3a4e,#4d1624); }
  .snd .cool { position:absolute; inset:0; display:flex; align-items:center; justify-content:center; background:rgba(0,0,0,.55); font-size:30px; font-weight:800; }
  .snd.hit { animation:hit .35s ease; }
  @keyframes hit { 0% { transform:scale(1); } 40% { transform:scale(1.06); filter:brightness(1.35); } 100% { transform:scale(1); } }
  /* Photos: the collages, a tap opens one large with Download. */
  .photos { display:grid; grid-template-columns:repeat(2,1fr); gap:10px; }
  .photo { margin:0; border-radius:14px; overflow:hidden; background:var(--glass); border:1px solid var(--line); padding:0; min-height:0; display:block; text-align:left; box-shadow:none; color:var(--ink); font-weight:500; }
  .photo img { display:block; width:100%; aspect-ratio:4/3; object-fit:cover; background:#111a20; }
  .photo span { display:block; padding:7px 9px 9px; font-size:12.5px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .photo span small { display:block; color:var(--dim); font-size:11.5px; }
  details.party { margin:10px 0; background:var(--glass); border:1px solid var(--line); border-radius:16px; padding:2px 12px; }
  details.party summary { padding:12px 2px; font-weight:700; cursor:pointer; }
  details.party .photos { padding-bottom:12px; }
  .viewer { position:fixed; inset:0; z-index:8; background:rgba(0,0,0,.92); display:flex; flex-direction:column; align-items:center; justify-content:center; padding:16px; gap:12px; }
  .viewer img { max-width:100%; max-height:72vh; border-radius:12px; box-shadow:0 10px 40px rgba(0,0,0,.6); }
  .viewer .vname { color:var(--ink); text-align:center; }
  .viewer .vbar { display:flex; gap:10px; }
  .empty { text-align:center; color:var(--dim); padding:26px 10px; }
  .empty b { display:block; color:var(--ink); font-size:16px; margin-bottom:4px; }
  /* Back to the top: once a long list was scrolled down more than a screen, above the bar at the bottom. */
  button.totop { position:fixed; right:max(16px, calc(50vw - 270px)); bottom:calc(96px + env(safe-area-inset-bottom)); z-index:4; width:50px; height:50px; min-width:0; min-height:50px; padding:0; border-radius:50%; display:flex; align-items:center; justify-content:center; background:rgba(20,26,32,.92); color:var(--ink); border:1px solid var(--line); box-shadow:0 8px 22px rgba(0,0,0,.55); backdrop-filter:blur(12px); -webkit-backdrop-filter:blur(12px); opacity:0; pointer-events:none; transform:translateY(10px); transition:opacity .2s, transform .2s; }
  button.totop.on { opacity:1; pointer-events:auto; transform:none; }
  button.totop svg { width:24px; height:24px; fill:none; stroke:currentColor; stroke-width:2.4; stroke-linecap:round; stroke-linejoin:round; }
  @media (prefers-reduced-motion: reduce) { .ready, .snd.hit { animation:none; } button, a.btn { transition:none; } button.totop { transition:none; } }
</style>
</head>
<body>
<header>
  <div class="brand">
    <svg viewBox="0 0 32 32" aria-hidden="true"><defs><linearGradient id="mic" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#5ee9f0"/><stop offset="1" stop-color="#ff6fb5"/></linearGradient></defs><rect x="11" y="3" width="10" height="16" rx="5" fill="url(#mic)"/><path d="M7 14a9 9 0 0 0 18 0M16 23v6M11 29h10" fill="none" stroke="url(#mic)" stroke-width="2.4" stroke-linecap="round"/></svg>
    <div class="bt"><h1 id="party">Karaoke</h1><div class="sub" id="sub">Join and pick your songs</div></div>
    <span class="conn" id="conn" role="status">Connected</span>
  </div>
  <div class="alert" id="alert" role="alert" hidden></div>
</header>
<main>
  <section id="join">
    <div class="card">
      <b>Join the party</b>
      <p>Your name, so everyone knows whose song is next.</p>
      <input id="name" maxlength="20" placeholder="Your name" autocomplete="nickname">
      <button id="go">Join</button>
      <div class="msg" id="joinmsg"></div>
    </div>
  </section>
  <div class="sheetwrap" id="mesheet" hidden><div class="sheet" role="dialog" aria-modal="true" aria-labelledby="metitle">
    <div class="sheethead"><b id="metitle">Me</b><button class="ghost" id="meclose" aria-label="Close">✕</button></div>
    <div class="setrow" id="namerow"><span class="setname">Name</span><b id="mename2"></b><button class="ghost" id="rename">Edit</button></div>
    <form class="setrow" id="nameedit" hidden><input id="namefield" maxlength="30" autocomplete="nickname" placeholder="Your name" aria-label="Your name"><button id="namesave">Save</button></form>
    <div class="setrow" id="melodyrow"><span class="setname" id="mellabel">Sing my songs with the melody</span><button class="switch" id="melsw" role="switch" aria-labelledby="mellabel"><i></i></button></div>
    <div class="setrow" id="vibrow"><span class="setname" id="viblabel">Vibrate when I'm next</span><button class="switch" id="vibsw" role="switch" aria-labelledby="viblabel"><i></i></button></div>
  </div></div>
  <section id="app" hidden>
   <div class="ready" id="ready" hidden><b>Get ready!</b>Your song is next.</div>
   <div id="overview" hidden>
    <div class="favbar" id="mebar"><button class="ghost" id="meopen" aria-haspopup="dialog"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="8" r="4"/><path d="M4 21c0-4.400 3.600-7 8-7s8 2.600 8 7"/></svg><span class="who">Singing as <b id="mename"></b></span><span class="chev" aria-hidden="true">›</span></button></div>
    <div class="now"><div id="now"></div>
      <div id="mine" hidden><button class="ghost" id="stop">Stop my turn</button>
        <div id="stopask" hidden><small>The next song will play. There is no score for this one.</small><button id="stopyes">Yes, stop</button> <button class="ghost" id="stopno">Keep singing</button></div>
      </div>
    </div>
    <div id="reportbox" hidden><button class="link" id="report">Something wrong with this song?</button></div>
    <div class="now" id="reasons" hidden><small>What is wrong?</small><div id="reasonlist"></div></div>
    <div class="now" id="vote" hidden>
      <small>Give the singer a score</small>
      <input id="score" type="range" min="0" max="100" value="80">
      <div class="scorebar"><b id="scoreval">80</b><button id="send">Send score</button></div>
      <div class="msg ok" id="votemsg"></div>
    </div>
    <div class="now" id="last" hidden></div>
    <h2>Coming up</h2>
    <div class="list" id="queue"></div>
    <div id="extras"></div>
    <div class="now" id="invite" hidden><small>Bring a friend: they scan this, on the same Wi-Fi</small><div id="qr"></div><p class="sub" id="joinurl"></p><p><button id="sharelink" hidden>Share the link</button> <button class="ghost" id="copylink">Copy the link</button></p></div>
   </div>
   <div id="songs">
    <div class="now" id="welcome" hidden><b id="welcometext"></b><p class="sub" id="welcomelist"></p><button id="welcomeyes">Add them</button> <button class="ghost" id="welcomeno">Not mine</button></div>
    <div class="tabs" id="maintabs"><button id="tab-search" title="Search" aria-label="Search" class="on"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L21 21"/></svg><span>Search</span></button><button id="tab-pad" title="Keypad" aria-label="Keypad"><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="4" y="3" width="4" height="4" rx="1"/><rect x="10" y="3" width="4" height="4" rx="1"/><rect x="16" y="3" width="4" height="4" rx="1"/><rect x="4" y="10" width="4" height="4" rx="1"/><rect x="10" y="10" width="4" height="4" rx="1"/><rect x="16" y="10" width="4" height="4" rx="1"/><rect x="10" y="17" width="4" height="4" rx="1"/></svg><span>Keypad</span></button><button id="tab-book" title="Songbook" aria-label="Songbook"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 6C10 4.5 6.500 4 3 4v14.500c3.500 0 7 .5 9 2 2-1.500 5.500-2 9-2V4c-3.500 0-7 .5-9 2zM12 6v14.500"/></svg><span>Songbook</span></button><button id="tab-fav" title="Saved" aria-label="Saved"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 3l2.800 5.700 6.200.9-4.500 4.400 1.100 6.200L12 17.300 6.400 20.200l1.100-6.200L3 9.600l6.200-.9z"/></svg><span>Saved</span></button><button id="tab-yt" title="YouTube" aria-label="YouTube" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="2.500" y="5" width="19" height="14" rx="4"/><path d="M10 9l5 3-5 3z" fill="currentColor"/></svg><span>YouTube</span></button></div>
    <div id="searchbox"><div class="search"><svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="10.5" cy="10.5" r="6.5"/><path d="M15.5 15.5L21 21"/></svg><input id="q" placeholder="Search a title, an artist or a number" type="search"></div></div>
    <div id="padbox" hidden>
      <div class="lcd" id="lcd" aria-live="polite"><i>000000</i></div>
      <div class="padsong" id="padsong"><span>Type the number of a song</span></div>
      <div class="keys" id="keys"></div>
      <div class="padtune" id="padtune" hidden><div class="tune"><button class="ghost" id="keydown" aria-label="Key lower">−</button><span><small>Key</small><b id="keyval">0</b></span><button class="ghost" id="keyup" aria-label="Key higher">+</button></div><div class="tune"><button class="ghost" id="tempodown" aria-label="Slower">−</button><span><small>Speed</small><b id="tempoval">100%</b></span><button class="ghost" id="tempoup" aria-label="Faster">+</button></div></div>
      <div class="melpick" id="melpick" role="group" aria-label="Melody level" hidden><button data-l="0">Off</button><button data-l="25">25%</button><button data-l="50">50%</button><button data-l="75">75%</button><button data-l="100">100%</button></div>
      <div class="padact"><button class="ghost melbtn" id="padmelody" disabled><span class="mellab">♪ Melody</span><span class="melbar"><i></i></span></button><button class="ghost" id="padstar" disabled>☆ Save</button><button id="padres" disabled>RESERVE</button></div>
    </div>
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
    <div class="list" id="results"></div>
    <div class="list" id="bookrows" hidden></div>
    <div id="favbox" hidden>
      <div class="tabs" id="favtabs" hidden><button id="favmine" class="on">Mine</button><button id="favshared">Shared</button></div>
      <div class="favbar" id="favbar"><span class="sub" id="favcount"></span><span class="favbtns"><button class="ghost" id="favsort" aria-haspopup="menu" aria-expanded="false"></button><button class="ghost" id="favmore" aria-haspopup="menu" aria-expanded="false">Share ⋮</button></span><div class="menu" id="favmenu" role="menu" hidden></div><div class="menu" id="moremenu" role="menu" hidden></div></div>
      <div class="now" id="share" hidden><b>Share my list</b><p class="sub" id="sharetext"></p><input id="sharename" maxlength="40" placeholder="A name for the list"><p><button id="shareall">Share with everyone</button> <button class="ghost" id="sharehost">Give to the host</button> <button class="ghost" id="shareclose">Close</button></p></div>
      <div class="now" id="older" hidden><b>Your lists the host keeps</b><p class="sub">Saved songs of yours from other days (the host keeps them under your name).</p><div id="olderrows"></div><button class="ghost" id="olderclose">Close</button></div>
      <div class="now" id="carry" hidden><small id="carrytext"></small><textarea id="carrybox" rows="6"></textarea><button id="carrygo"></button> <button class="ghost" id="carryclose">Close</button></div>
      <div class="list" id="favrows"></div>
      <div class="list" id="sharedrows" hidden></div>
    </div>
    <div class="list" id="ytrows" hidden></div>
    <div class="pager" id="pager" hidden><button id="prev">Previous</button><span id="pageinfo"></span><button id="next">Next</button></div>
   </div>
   <div id="sounds" hidden>
    <div class="now" id="sndnow"><small>Cheer them on</small><b id="sndwho">Nobody is singing</b></div>
    <p class="sub" id="sndnote">The sound plays at the party, over the song.</p>
    <div class="pads">
      <button class="snd cheer" id="snd-cheer" data-sound="cheer"><span class="ico">👏</span>Cheers</button>
      <button class="snd applause" id="snd-applause" data-sound="applause"><span class="ico">🙌</span>Applause</button>
      <button class="snd boo" id="snd-boo" data-sound="boo" hidden><span class="ico">👎</span>Boo</button>
    </div>
   </div>
   <div id="mp3s" hidden>
    <input id="mq" placeholder="Search an MP3: a song or who sings it" type="search">
    <p class="sub" id="mp3count"></p>
    <p class="sub" id="mp3note">Songs to listen to, with their words when they have them. They play in their turn, and are not scored.</p>
    <p class="sub" id="mp3keys" hidden></p>
    <div class="list" id="mp3rows"></div>
    <div class="pager" id="mp3pager" hidden><button id="mp3back">‹ Back</button><span class="sub" id="mp3pageno"></span><button id="mp3next">Next ›</button></div>
   </div>
   <div id="photos" hidden>
    <h2>This party</h2>
    <div class="photos" id="photosnow"></div>
    <div id="photosold"></div>
   </div>
   <nav>
    <button id="nav-overview"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 6h16M4 12h16M4 18h9"/></svg><span>Party<b class="badge" id="badge" hidden></b></span></button>
    <button id="nav-songs"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M9 18V5l11-2v13"/><circle cx="6.500" cy="18" r="2.500"/><circle cx="17.500" cy="16" r="2.500"/></svg><span>Songs</span></button>
    <button id="nav-sounds" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 10v4h4l5 4V6L8 10zM16.500 8.500a5 5 0 0 1 0 7M19 6a8.500 8.500 0 0 1 0 12"/></svg><span>Sounds</span></button>
    <button id="nav-mp3s" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 14v-2a9 9 0 0 1 18 0v2"/><rect x="2.500" y="14" width="4.500" height="7" rx="2"/><rect x="17" y="14" width="4.500" height="7" rx="2"/></svg><span>MP3s</span></button>
    <button id="nav-photos" hidden><svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3" y="6" width="18" height="14" rx="3"/><circle cx="12" cy="13" r="3.500"/><path d="M8.500 6l1.500-2.500h4L15.500 6"/></svg><span>Photos</span></button>
   </nav>
  </section>
</main>
<div class="viewer" id="viewer" hidden><img id="viewimg" alt=""><div class="vname" id="viewname"></div><div class="vbar"><a class="btn" id="viewdl" download>Download</a><button class="ghost" id="viewclose">Close</button></div></div>
<button class="totop" id="totop" aria-label="Back to the top" title="Back to the top" tabindex="-1" aria-hidden="true"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 19V5M5 12l7-7 7 7"/></svg></button>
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
    var c = $('conn'); c.className = 'conn' + (what === 'away' ? ' wait' : what === 'gone' ? ' lost' : '');
    c.textContent = what === 'away' ? 'Reconnecting' : what === 'gone' ? 'New code' : 'Connected';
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
  // (and, when the host has them on, the sounds to cheer with and the photos of the party).
  var halves = ['overview', 'songs', 'sounds', 'mp3s', 'photos'];
  var part = 'songs', places = { overview: 0, songs: 0, sounds: 0, mp3s: 0, photos: 0 }, who = '';
  function half(which) {
    if (which !== part) { places[part] = window.scrollY; }
    var same = which === part; part = which;
    halves.forEach(function (h) { $(h).hidden = which !== h; $('nav-' + h).className = which === h ? 'on' : ''; });
    window.scrollTo(0, same ? 0 : places[which]);
    try { sessionStorage.setItem('party-half', which); } catch (e) {}
    if (which === 'photos') loadPhotos();
    if (which === 'mp3s') findMp3s();
  }
  $('nav-overview').onclick = function () { half('overview'); extras(false); };
  // Another name (one that was theirs at another address is free again once that page is gone).
  $('rename').onclick = function () { nameEditing(true); };
  $('nameedit').onsubmit = function (e) {
    e.preventDefault();
    var name = $('namefield').value.trim();
    if (!name || name === who) return nameEditing(false);
    $('namesave').disabled = true;
    api('rename', { token: token, name: name }).then(function (j) {
      $('namesave').disabled = false;
      if (!j.ok) return say(j.error || 'Could not change it.');
      who = j.name; $('mename').textContent = who; nameEditing(false); showMe(); say('You are ' + who + ' now.', true); refresh();
      // Saved songs kept under that name come back (when this phone has none yet).
      if (!favList().length) { setSavedId(''); savedOn = false; startSaved(); }
    }).catch(function () { $('namesave').disabled = false; say('The host cannot be reached. Try again.'); });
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
  $('nav-sounds').onclick = function () { half('sounds'); };
  $('nav-photos').onclick = function () { half('photos'); };
  $('nav-mp3s').onclick = function () { half('mp3s'); };
  // Where an MP3 plays from: the TV's own copy, a song of the host's Library, or a file of the host's phone (sent to the TV over
  // Wi-Fi when there is one).
  var srcIcons = {
    tv: ['On the TV', '<rect x="2.500" y="4" width="19" height="13" rx="2"/><path d="M8 21h8M12 17v4"/>'],
    phone: ["On the host's phone", '<rect x="7" y="2.500" width="10" height="19" rx="2.500"/><path d="M11 18.500h2"/>'],
    library: ["In the host's music Library", '<path d="M9 18V5l11-2v13"/><circle cx="6.500" cy="18" r="2.500"/><circle cx="17.500" cy="16" r="2.500"/>']
  };
  function srcMark(src) {
    var i = srcIcons[src]; if (!i) return null;
    var s = el('span', 'src ' + src); s.title = i[0]; s.setAttribute('aria-label', i[0]);
    s.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true">' + i[1] + '</svg>';
    return s;
  }
  function titled(tag, src, text) { var b = el(tag, ''); var m = srcMark(src); if (m) b.appendChild(m); b.appendChild(document.createTextNode(text)); return b; }
  // The MP3s tab: the host's MP3s by the words typed (all of them, by title, before anything is typed), each with Reserve.
  var mp3Timer = null, mp3Asked = 0, mp3Page = 1;
  function findMp3s(top) {
    var asked = ++mp3Asked, q = $('mq').value.trim();
    api('mp3s?q=' + encodeURIComponent(q) + '&page=' + mp3Page).then(function (j) {
      if (asked !== mp3Asked) return;
      var box = $('mp3rows'); box.textContent = '';
      var songs = j.songs || [];
      var total = j.total || 0, found = j.found || 0;
      $('mp3count').textContent = !q ? total + (total === 1 ? ' MP3' : ' MP3s') : found + ' of ' + total + ' MP3s';
      // Page buttons: 50 a page, shown only when there is more than one page.
      mp3Page = j.page || 1; var pages = j.pages || 1;
      $('mp3pager').hidden = pages < 2;
      $('mp3pageno').textContent = 'Page ' + mp3Page + ' of ' + pages;
      $('mp3back').disabled = mp3Page <= 1; $('mp3next').disabled = mp3Page >= pages;
      if (top) $('mq').scrollIntoView({ block: 'start' });
      // What the marks mean: only those that show.
      var seen = {}; songs.forEach(function (s) { seen[s.src] = true; });
      var keys = $('mp3keys'); keys.textContent = '';
      ['tv', 'phone', 'library'].forEach(function (k) { if (!seen[k]) return; var m = srcMark(k); keys.appendChild(m); keys.appendChild(document.createTextNode(srcIcons[k][0] + '   ')); });
      keys.hidden = !Object.keys(seen).length;
      if (!songs.length) { box.appendChild(el('p', 'sub', q ? 'No MP3 has those words.' : 'The host has no MP3s.')); return; }
      songs.forEach(function (s) {
        var row = el('div', 'row'), t = el('div', 't'), b = el('button');
        t.appendChild(titled('b', s.src, s.title)); if (s.artist) t.appendChild(el('span', '', s.artist));
        addLook(b, ''); b.onclick = function () { reserve(s, b); };
        row.appendChild(t); row.appendChild(b); box.appendChild(row);
      });
    }).catch(function () {});
  }
  $('mq').oninput = function () { clearTimeout(mp3Timer); mp3Page = 1; mp3Timer = setTimeout(findMp3s, 250); };
  $('mp3back').onclick = function () { if (mp3Page > 1) { mp3Page--; findMp3s(true); } };
  $('mp3next').onclick = function () { mp3Page++; findMp3s(true); };
  var wasHalf = 'songs'; try { wasHalf = sessionStorage.getItem('party-half') || 'songs'; } catch (e) {}
  // Sounds and Photos show once the host is known to have them on (see refresh).
  half(wasHalf === 'overview' ? 'overview' : 'songs');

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
  function ref(s, more) { var r = more || {}; r.token = token; if (s.video) r.video = s.video; else if (s.mp3) r.mp3 = s.mp3; else r.number = s.number; return r; }
  // The Reserve button is a plus: dots while it is sent, a tick when it is done.
  function addLook(btn, look) {
    if (!btn) return;
    btn.disabled = look !== ''; btn.className = 'add' + (look === 'done' ? ' done' : '');
    btn.textContent = look === 'busy' ? '…' : look === 'done' ? '✓' : '+';
    btn.title = look === 'busy' ? 'Reserving…' : look === 'done' ? 'Reserved' : 'Reserve'; btn.setAttribute('aria-label', btn.title);
  }
  // Sing without the guide melody: this guest's choice, sent with each song they reserve (kept on this phone).
  function melodyOff() { try { return localStorage.getItem('party-melody-off') === '1'; } catch (e) { return false; } }
  // Vibrate when this guest is next (kept on this phone; on unless turned off).
  function vibrateNext() { try { return localStorage.getItem('party-vibrate-next') !== '0'; } catch (e) { return true; } }
  function keep(key, value) { try { localStorage.setItem(key, value); } catch (e) {} }
  // Me: one sheet for what is about this guest. It opens from their name on the Party tab.
  function showMe() {
    $('mename2').textContent = who || '';
    $('melsw').setAttribute('aria-checked', !melodyOff());
    $('vibsw').setAttribute('aria-checked', vibrateNext());
    // A phone that cannot vibrate (an iPhone) is not offered it.
    $('vibrow').hidden = !navigator.vibrate;
  }
  function nameEditing(on) { $('namerow').hidden = on; $('nameedit').hidden = !on; if (on) { $('namefield').value = who || ''; $('namefield').focus(); $('namefield').select(); } }
  function meOpen(open) { $('mesheet').hidden = !open; nameEditing(false); if (open) { showMe(); $('meclose').focus(); } else $('meopen').focus(); }
  $('meopen').onclick = function () { meOpen(true); };
  $('meclose').onclick = function () { meOpen(false); };
  $('mesheet').onclick = function (e) { if (e.target === $('mesheet')) meOpen(false); };
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape' && !$('mesheet').hidden) meOpen(false); });
  $('melsw').onclick = function () { keep('party-melody-off', melodyOff() ? '0' : '1'); showMe(); };
  $('vibsw').onclick = function () { var on = !vibrateNext(); keep('party-vibrate-next', on ? '1' : '0'); showMe(); if (on) { try { navigator.vibrate(60); } catch (e) {} } };
  var melodyChoice = true, melodyNow = null;
  // The one who sings makes the melody one step louder (0, 25, 50, 75, 100 % and round again), there and then.
  // A tap: one step louder (after the loudest, off). [level]: that level, from the row a hold opens.
  function melodyTap(level) {
    if (melodyNow === null) return;
    melodyBtns(function (b) { b.disabled = true; });
    var ask = { token: token };
    if (typeof level === 'number') ask.level = level;
    api('melody', ask).then(function (j) {
      if (j.error) say(j.error); else { melodyNow = j.melody; showMelody(); }
      refresh();
    }).catch(function () { say('The host cannot be reached. Try again.'); }).then(showMelody);
  }
  function melodyBtns(f) { f($('padmelody')); [].forEach.call($('melpick').querySelectorAll('button'), f); }
  // Held: a row with Off, 25, 50, 75 and 100%, the one now filled in; a tap on one sets it and closes the row.
  function showMelPick(open) {
    var row = $('melpick');
    if (open !== undefined) row.hidden = !open || melodyNow === null;
    if (melodyNow === null) row.hidden = true;
    [].forEach.call(row.querySelectorAll('button'), function (b) {
      var l = parseInt(b.getAttribute('data-l'), 10), now = l === melodyNow;
      b.className = now ? '' : 'ghost';
      b.disabled = melodyNow === null;
      b.setAttribute('aria-pressed', now ? 'true' : 'false');
    });
  }
  [].forEach.call($('melpick').querySelectorAll('button'), function (b) {
    b.onclick = function () { showMelPick(false); melodyTap(parseInt(b.getAttribute('data-l'), 10)); };
  });
  (function () {
    var mb = $('padmelody'), timer = null, held = false;
    mb.addEventListener('pointerdown', function () {
      if (mb.disabled) return;
      held = false;
      clearTimeout(timer);
      timer = setTimeout(function () {
        held = true;
        showMelPick(true);
        try { if (navigator.vibrate) navigator.vibrate(15); } catch (e) {}
      }, 450);
    });
    ['pointerup', 'pointerleave', 'pointercancel'].forEach(function (e) { mb.addEventListener(e, function () { clearTimeout(timer); }); });
    mb.addEventListener('contextmenu', function (e) { e.preventDefault(); });
    // The click that ends a hold does not also step the melody.
    mb.onclick = function () { if (held) { held = false; return; } showMelPick(false); melodyTap(); };
    // A tap anywhere else closes the row.
    document.addEventListener('pointerdown', function (e) {
      var row = $('melpick');
      if (!row.hidden && !row.contains(e.target) && !mb.contains(e.target)) row.hidden = true;
    });
  })();
  // The melody button is always there (Melody, Save, RESERVE): its bar shows how loud, no number.
  // Grey while it cannot be changed: not this guest's turn, or a song with no melody found.
  function showMelody() {
    var b = $('padmelody'), on = melodyNow !== null;
    b.disabled = !on;
    b.querySelector('.melbar i').style.width = (on ? melodyNow : 0) + '%';
    b.className = 'ghost melbtn' + (on && melodyNow > 0 ? '' : ' off');
    b.title = !on ? 'The melody can be changed while you sing a song that has one.' : (melodyNow > 0 ? 'Melody ' + melodyNow + '%: tap for louder (after the loudest it goes off)' : 'Melody off: tap to have it') + ', or hold to choose.';
    b.setAttribute('aria-label', on ? 'Melody ' + melodyNow + '%, tap for louder, hold to choose' : 'Melody, while you sing');
    showMelPick();
  }
  // The singer's key and speed, while they sing (null: not their turn, or the host does not let singers change them).
  var tuneNow = null;
  function showTune() {
    $('padtune').hidden = !tuneNow;
    if (!tuneNow) return;
    var k = tuneNow.key, t = tuneNow.tempo;
    $('keyval').textContent = k > 0 ? '+' + k : String(k);
    $('tempoval').textContent = (100 + t) + '%';
    $('keydown').disabled = k <= -tuneNow.keyLimit; $('keyup').disabled = k >= tuneNow.keyLimit;
    $('tempodown').disabled = t <= -tuneNow.tempoLimit; $('tempoup').disabled = t >= tuneNow.tempoLimit;
  }
  function tune(what, d) {
    if (!tuneNow) return;
    api('tune', { token: token, what: what, d: d }).then(function (j) {
      if (j.error) say(j.error); else if (tuneNow) { tuneNow.key = j.key; tuneNow.tempo = j.tempo; showTune(); }
    }).catch(function () {});
  }
  $('keydown').onclick = function () { tune('key', -1); };
  $('keyup').onclick = function () { tune('key', 1); };
  $('tempodown').onclick = function () { tune('tempo', -1); };
  $('tempoup').onclick = function () { tune('tempo', 1); };
  function reserve(s, btn, again) {
    addLook(btn, 'busy');
    return api('reserve', ref(s, melodyChoice && !s.video && !s.mp3 && melodyOff() ? { melody: false } : null)).then(function (j) {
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
        return true;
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
    $('tab-pad').className = which === 'pad' ? 'on' : ''; $('padbox').hidden = which !== 'pad';
    // Search or keypad: the one this guest likes is where the songs open next time.
    if (which === 'search' || which === 'pad') { try { localStorage.setItem('party-find', which); } catch (e) {} }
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
  $('tab-pad').onclick = function () { mode('pad'); };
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

  // The keypad: a song by its number, as on the karaoke machine. The song shows as soon as the number is one.
  var typed = '', padSong = null, padTurn = 0, padTimer = null;
  function norm(n) { return String(n || '').replace(/^0+/, ''); }
  function padShow() {
    var shown = typed.slice(-6), zeros = 6 - shown.length;
    var lcd = $('lcd'); lcd.textContent = '';
    if (zeros) lcd.appendChild(el('i', '', '000000'.slice(0, zeros)));
    if (shown) lcd.appendChild(document.createTextNode(shown));
    var box = $('padsong'); box.textContent = '';
    if (padSong) { box.appendChild(el('b', '', padSong.title)); box.appendChild(el('span', '', padSong.artist || '')); }
    else box.appendChild(el('span', '', !typed ? 'Type the number of a song' : padTurn < 0 ? 'No song has that number.' : 'Looking…'));
    $('padres').disabled = !padSong; $('padstar').disabled = !padSong;
    var on = !!(padSong && favs()[favKey(padSong)]);
    $('padstar').textContent = on ? '★ Saved' : '☆ Save'; $('padstar').className = 'ghost' + (on ? ' on' : '');
  }
  function padLook() {
    padSong = null;
    clearTimeout(padTimer);
    if (!typed) { padShow(); return; }
    var turn = ++padTurn, want = norm(typed);
    padShow();
    padTimer = setTimeout(function () {
      api('songs?q=' + encodeURIComponent(typed)).then(function (j) {
        if (turn !== padTurn) return;
        padSong = (j.songs || []).filter(function (s) { return !s.video && (norm(s.shown) === want || norm(s.number) === want); })[0] || null;
        if (!padSong) padTurn = -1;
        padShow();
      }).catch(function () { if (turn === padTurn) say('The karaoke cannot be reached. Try again.'); });
    }, 220);
  }
  // The screen shows what is typed here (with this guest's name) and says each digit, as its own keypad does, while nobody sings.
  function padTell(d) { if (!singing) api('digit', { token: token, d: d, typed: typed }).catch(function () {}); }
  function padKey(k) {
    if (k === 'clr') typed = '';
    else if (k === 'back') typed = typed.slice(0, -1);
    else typed = (typed + k).slice(-6);
    padTell(/^[0-9]$/.test(k) ? k : '');
    try { if (navigator.vibrate) navigator.vibrate(12); } catch (e) {}
    padLook();
  }
  ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'clr', '0', 'back'].forEach(function (k) {
    var b = el('button', k === 'clr' ? 'clr' : k === 'back' ? 'back' : '', k === 'clr' ? 'CLR' : k === 'back' ? '⌫' : k);
    if (k === 'back') b.setAttribute('aria-label', 'Delete a digit');
    b.id = 'key-' + k;
    b.onclick = function () { padKey(k); };
    $('keys').appendChild(b);
  });
  $('padres').onclick = function () {
    if (!padSong) return;
    $('padres').disabled = true;
    reserve(padSong, null).then(function (ok) { if (ok) { typed = ''; padTell(''); padLook(); } else padShow(); }, function () { padShow(); });
  };
  $('padstar').onclick = function () {
    if (!padSong) return;
    toggleFav(padSong); padShow();
    say(favs()[favKey(padSong)] ? 'Added to favourites' : 'Taken out of favourites', true);
  };
  // A keyboard types on the keypad too (Enter reserves).
  document.addEventListener('keydown', function (e) {
    if (now_ !== 'pad' || part !== 'songs' || $('app').hidden || /INPUT|TEXTAREA/.test((e.target || {}).tagName || '')) return;
    if (/^[0-9]$/.test(e.key)) { padKey(e.key); e.preventDefault(); }
    else if (e.key === 'Backspace') { padKey('back'); e.preventDefault(); }
    else if (e.key === 'Escape') padKey('clr');
    else if (e.key === 'Enter' && padSong) $('padres').click();
  });

  // Sounds: a cheer for the one singing, played at the party. A few seconds apart for each guest.
  var singing = false, coolUntil = 0, coolTimer = null;
  function soundLook() {
    var left = Math.ceil((coolUntil - Date.now()) / 1000);
    Array.prototype.forEach.call(document.querySelectorAll('.snd'), function (b) {
      b.disabled = !singing || left > 0; b.classList.toggle('idle', !singing);
      var c = b.querySelector('.cool');
      if (left > 0) { if (!c) { c = el('span', 'cool'); b.appendChild(c); } c.textContent = left; }
      else if (c) b.removeChild(c);
    });
    $('sndnote').textContent = !singing ? 'Nobody is singing now. The sounds wake up when the next song starts.' : 'The sound plays at the party, over the song.';
    clearTimeout(coolTimer);
    if (left > 0) coolTimer = setTimeout(soundLook, 250);
  }
  Array.prototype.forEach.call(document.querySelectorAll('.snd'), function (b) {
    b.onclick = function () {
      var sound = b.getAttribute('data-sound');
      b.classList.remove('hit'); void b.offsetWidth; b.classList.add('hit');
      try { if (navigator.vibrate) navigator.vibrate(25); } catch (e) {}
      api('sound', { token: token, sound: sound }).then(function (j) {
        if (j.wait) coolUntil = Date.now() + j.wait * 1000;
        if (j.error && j.status !== 429) say(j.error);
        soundLook();
      }).catch(function () { say('The karaoke cannot be reached. Try again.'); });
    };
  });

  // Photos: this party's collages (and earlier parties', when the host lets everyone see them). A tap opens one, to keep it.
  var photosAt = 0, photosShown = '';
  function photoUrl(q, keep) { return '/api/photo?token=' + encodeURIComponent(token) + '&' + q + '&r=' + encodeURIComponent(room) + (keep ? '&dl=1' : ''); }
  function when(ms) { var d = new Date(ms); return d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }); }
  function photoTile(q, name, note) {
    var b = el('button', 'photo'), pic = el('img'), cap = el('span', '', name);
    pic.loading = 'lazy'; pic.alt = name; pic.src = photoUrl(q);
    if (note) cap.appendChild(el('small', '', note));
    b.appendChild(pic); b.appendChild(cap);
    b.onclick = function () { view(q, name); };
    return b;
  }
  function view(q, name) {
    $('viewimg').src = photoUrl(q); $('viewname').textContent = name; $('viewdl').href = photoUrl(q, true);
    $('viewer').hidden = false;
  }
  $('viewclose').onclick = function () { $('viewer').hidden = true; };
  $('viewer').onclick = function (e) { if (e.target === $('viewer')) $('viewer').hidden = true; };
  function loadPhotos() {
    if (!token) return;
    photosAt = Date.now();
    api('photos?token=' + encodeURIComponent(token)).then(function (j) {
      if (j.error) return;
      var key = JSON.stringify(j);
      if (key === photosShown) return;
      photosShown = key;
      var box = $('photosnow'); box.textContent = '';
      (j.now || []).forEach(function (p) {
        box.appendChild(photoTile('id=' + p.id, (p.singer ? p.singer + ' · ' : '') + p.title, when(p.at)));
      });
      if (!(j.now || []).length) {
        var e = el('div', 'empty'); e.style.gridColumn = '1 / -1';
        e.appendChild(el('b', '', 'No photos yet'));
        e.appendChild(document.createTextNode('When the photo collage is on, each song ends with 4 pictures of the singer. They show up here.'));
        box.appendChild(e);
      }
      var old = $('photosold'); old.textContent = '';
      var earlier = j.earlier || [];
      if (earlier.length) old.appendChild(el('h2', '', 'Earlier parties'));
      earlier.forEach(function (party) {
        var d = el('details', 'party'), sum = el('summary', '', (party.at ? new Date(party.at).toLocaleDateString([], { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' }) : 'Before') + ' · ' + party.photos.length + (party.photos.length === 1 ? ' photo' : ' photos'));
        var grid = el('div', 'photos');
        d.appendChild(sum); d.appendChild(grid);
        // The pictures are asked for only when the party is opened.
        d.addEventListener('toggle', function () {
          if (!d.open || grid.childNodes.length) return;
          party.photos.forEach(function (p) { grid.appendChild(photoTile('f=' + encodeURIComponent(p.f), p.title)); });
        });
        old.appendChild(d);
      });
    }).catch(function () {});
  }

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
      if (ready && $('ready').hidden && vibrateNext()) { try { if (navigator.vibrate) navigator.vibrate([200, 100, 200, 100, 200]); } catch (e) {} }
      $('ready').hidden = !ready;
      var now = $('now'); now.textContent = '';
      if (j.now) { now.appendChild(el('small', '', (j.now.src ? 'Now playing' : 'Now singing') + (j.now.singer ? ': ' + j.now.singer : ''))); now.appendChild(titled('b', j.now.src, j.now.title)); }
      else now.appendChild(el('small', '', 'Nobody is singing yet.'));
      melodyChoice = j.melodyChoice !== false;
      $('melodyrow').hidden = !melodyChoice;
      melodyNow = j.now && typeof j.now.melody === 'number' ? j.now.melody : null;
      showMelody();
      tuneNow = j.now && j.now.tune ? j.now.tune : null;
      showTune();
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
      // Sounds and photos, as the host has them.
      $('nav-sounds').hidden = !j.sounds; $('snd-boo').hidden = !(j.sounds && j.sounds.boo);
      $('nav-photos').hidden = !j.photos;
      $('nav-mp3s').hidden = !j.mp3s;
      if (wasHalf && (wasHalf === 'sounds' && j.sounds || wasHalf === 'photos' && j.photos || wasHalf === 'mp3s' && j.mp3s)) half(wasHalf);
      wasHalf = '';
      if ((part === 'sounds' && !j.sounds) || (part === 'photos' && !j.photos) || (part === 'mp3s' && !j.mp3s)) half('songs');
      singing = !!j.now; soundLook();
      $('sndwho').textContent = j.now ? (j.now.singer ? j.now.singer + ' · ' : '') + j.now.title : 'Nobody is singing';
      if (part === 'photos' && Date.now() - photosAt > 15000) loadPhotos();
      // How many songs of this guest wait, against the limit, in view next to the search box.
      var mine = j.queue.filter(function (x) { return x.mine; }).length;
      $('quota').textContent = (j.limit !== undefined && j.limit >= 0) ? ('Your songs waiting: ' + mine + ' of ' + j.limit + (mine >= j.limit ? ' (full: wait for one to be sung)' : '')) : '';
      var box = $('queue'); box.textContent = '';
      if (!j.queue.length) box.appendChild(el('p', 'sub', 'No songs reserved yet.'));
      j.queue.forEach(function (s, i) {
        var row = el('div', s.mine ? 'row mine' : 'row'), t = el('div', 't');
        t.appendChild(titled('b', s.src, (i + 1) + '. ' + s.title));
        if (!s.mine) t.appendChild(el('span', '', s.singer || 'Host'));
        else {
          // One's own song: the name, then the buttons on the same line (the title keeps the whole line above).
          var by = el('span', 'by'); by.appendChild(el('span', 'who', s.singer || 'Host'));
          var up = el('button', 'ghost', '↑'), down = el('button', 'ghost', '↓');
          up.title = 'Sing it earlier'; down.title = 'Sing it later';
          up.setAttribute('aria-label', 'Sing ' + s.title + ' earlier'); down.setAttribute('aria-label', 'Sing ' + s.title + ' later');
          up.onclick = function () { move(s, -1); }; down.onclick = function () { move(s, 1); };
          by.appendChild(up); by.appendChild(down);
          var d = el('button', 'ghost', s.with ? 'Duet ✓' : 'Duet'); d.title = 'Sing it with someone'; d.onclick = function () { duet(s); }; by.appendChild(d);
          if (j.canRemove !== false) { var x = el('button', 'ghost x', '✕'); x.title = 'Remove'; x.setAttribute('aria-label', 'Remove ' + s.title); x.onclick = function () { remove(s); }; by.appendChild(x); }
          t.appendChild(by);
        }
        row.appendChild(t);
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
  try { if (localStorage.getItem('party-find') === 'pad') mode('pad'); } catch (e) {}
  padShow();
  if (oldTokens.length) tryOld(); else if (token) { show(true); refresh(); } else show(false);
  setInterval(function () { refresh(); if (part === 'overview') extras(false); }, 3000);
  if (part === 'overview') extras(true);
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
