"""Builds the staging folder for the song pack from several sources (see tool/build_song_pack.dart for the next step).

  python tool/merge_songbook.py --main <numbered folder, numbers kept> --add <folder or .zip> [--add ...] --out <staging> --start 100000

- Songs of --main are copied as they are (their numbers stay).
- Each --add source in turn: a song whose name (title and artist, ignoring case, punctuation, spaces and "the") is already in the
  staging is skipped; the rest get the next numbers from --start, named "NNNNNN - Title - Artist.ext", the new ones of a source in title order.
- Writes report.txt, skipped.csv and songs.csv in the staging folder.
"""
import argparse, csv, os, re, shutil, sys, unicodedata, zipfile

EXT = ('.mid', '.kar', '.midi')
NUM = re.compile(r'^\s*(\d+)\s*-\s*(.*)$', re.S)

def norm(s):
    s = unicodedata.normalize('NFKD', s).encode('ascii', 'ignore').decode().lower().replace('&', ' and ')
    s = re.sub(r"[^a-z0-9 ]+", ' ', s)
    s = re.sub(r'\bthe\b', ' ', s)
    return ' '.join(s.split())

def words(s):
    return ' '.join(sorted(norm(s).split()))

def stem_of(name):
    return os.path.splitext(name)[0]

def clean(s):
    return re.sub(r'\s+', ' ', re.sub(r'[\\/:*?"<>|]', '', s.replace('_', ' '))).strip(' -')

def sources(spec):
    """(name, reader, parent folder name) for each song file of a folder or zip."""
    if spec.lower().endswith('.zip'):
        z = zipfile.ZipFile(spec)
        for n in sorted(z.namelist()):
            if n.lower().endswith(EXT):
                yield os.path.basename(n), (lambda n=n, z=z: z.read(n)), os.path.basename(os.path.dirname(n))
    else:
        for dp, _, fs in os.walk(spec):
            for f in sorted(fs):
                if f.lower().endswith(EXT):
                    p = os.path.join(dp, f)
                    yield f, (lambda p=p: open(p, 'rb').read()), os.path.basename(dp)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--main', required=True); ap.add_argument('--add', action='append', default=[])
    ap.add_argument('--out', required=True); ap.add_argument('--start', type=int, default=100000)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    seen, seenw, artists = set(), set(), set()
    songs, skipped, notes = [], [], []
    top = 0
    # the main set, as it is
    for name, read, _ in sources(a.main):
        m = NUM.match(stem_of(name))
        if not m: notes.append('main file without number, left out: ' + name); continue
        num = int(m.group(1)); top = max(top, num)
        rest = m.group(2); cut = rest.rfind(' - ')
        if cut > 0: artists.add(rest[cut + 3:].strip().lower())
        seen.add(norm(rest)); seenw.add(words(rest))
        shutil.copyfile(os.path.join(a.main, name), os.path.join(a.out, name)) if os.path.exists(os.path.join(a.main, name)) else open(os.path.join(a.out, name), 'wb').write(read())
        songs.append((num, rest, 'main'))
    print('main:', len(songs), 'songs, highest number', top, flush=True)
    nxt = a.start
    if top >= nxt: sys.exit(f'--start {nxt} is not above the highest number {top}')
    for spec in a.add:
        label = os.path.basename(spec)
        items = []
        for name, read, parent in sources(spec):
            m = NUM.match(stem_of(name))
            text = m.group(2) if m else stem_of(name)
            k, w = norm(text), words(text)
            if k in seen: skipped.append((label, name, 'same name')); continue
            if w in seenw: skipped.append((label, name, 'same words, other order')); continue
            seen.add(k); seenw.add(w)
            items.append((text, bool(m), name, read, parent))
        for item in items:   # artists known so far help to split "A - B" names that have no number
            pass
        def split(text, numbered, parent):
            t = re.sub(r'\s+', ' ', text.replace('_', ' ')).strip(' -')
            parts = t.split(' - ')
            if numbered:   # "Title - Artist", the artist is the last part
                cut = t.rfind(' - ')
                return (t[:cut], t[cut + 3:]) if cut > 0 else (t, '')
            if len(parts) == 2:
                l, r = parts[0].strip(), parts[1].strip()
                if r.lower() in artists and l.lower() not in artists: return l, r
                if l.lower() in artists and r.lower() not in artists: return r, l
                if parent.lower() == l.lower(): return r, l
                notes.append('assumed "Artist - Title": ' + t); return r, l
            if len(parts) > 2:
                notes.append('assumed "Artist - Title": ' + t); return ' - '.join(parts[1:]).strip(), parts[0].strip()
            notes.append('no artist in the name: ' + t); return t, ''
        rows = []
        for text, numbered, name, read, parent in items:
            title, artist = split(text, numbered, parent)
            rows.append((clean(title), clean(artist), os.path.splitext(name)[1].lower(), read, name))
        rows.sort(key=lambda r: (r[0].lower(), r[1].lower()))
        added = 0
        for title, artist, ext, read, name in rows:
            out = f'{nxt:06d} - {title}' + (f' - {artist}' if artist else '') + ext
            open(os.path.join(a.out, out), 'wb').write(read())
            songs.append((nxt, f'{title} - {artist}' if artist else title, label))
            nxt += 1; added += 1
        print(f'{label}: added {added}, skipped {sum(1 for s in skipped if s[0] == label)}', flush=True)
    with open(os.path.join(a.out, 'skipped.csv'), 'w', encoding='utf-8', newline='') as f:
        csv.writer(f).writerows([('source', 'file', 'why')] + skipped)
    with open(os.path.join(a.out, 'songs.csv'), 'w', encoding='utf-8', newline='') as f:
        csv.writer(f).writerows([('number', 'title - artist', 'source')] + sorted(songs))
    summary = f'songs: {len(songs)}; numbers up to {nxt - 1}; skipped: {len(skipped)}'
    open(os.path.join(a.out, 'report.txt'), 'w', encoding='utf-8').write(summary + '\n\n' + '\n'.join(notes) + '\n')
    print(summary)

main()
