"""Merges loose karaoke archives into one numbered folder, ready for tool/build_song_pack.dart.

  python tool/consolidate_songs.py <numbered folder (kept as is)> <extracted folder(s) to add> --out <staging folder>

- Files already named "NNNNNN - Title - Artist.mid" in the first folder keep their numbers.
- Everything in the other folders: exact copies are dropped, songs the first folder already has are dropped,
  a title that appears twice keeps the larger file, the rest get the next numbers, with a clean "Title - Artist" name.
- Writes report.txt in the staging folder (what was left out, which names could not be split).
"""
import argparse, collections, hashlib, os, re, shutil, unicodedata

EXT = ('.mid', '.kar', '.midi')

def norm(s):
    s = os.path.splitext(s)[0].lower().replace('_', ' ')
    s = re.sub(r'\([^)]*\)|\[[^\]]*\]', '', s)
    s = re.sub(r"[^a-z0-9 ]+", ' ', unicodedata.normalize('NFKD', s))
    s = re.sub(r'\b(the|a|an)\b', ' ', s)
    return ' '.join(sorted(s.split()))

def walk(root):
    for dp, _, fs in os.walk(root):
        for f in sorted(fs):
            if f.lower().endswith(EXT):
                yield os.path.join(dp, f)

def sha(p):
    return hashlib.sha1(open(p, 'rb').read()).hexdigest()

def tidy(s):
    s = s.replace('_', ' ')
    s = re.sub(r'\s+', ' ', s).strip(' -')
    return s

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('base'); ap.add_argument('extra', nargs='+'); ap.add_argument('--out', required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    report = []
    hub = {}      # norm key -> number
    artists = set()
    top = 0
    seen_sha = {}
    for p in walk(a.base):
        name = os.path.basename(p)
        m = re.match(r'^\s*(\d+)\s*-\s*(.+?)\.[^.]+$', name)
        if not m: report.append('base file without number, skipped: ' + name); continue
        n = int(m.group(1)); top = max(top, n)
        rest = m.group(2); cut = rest.rfind(' - ')
        if cut > 0: artists.add(rest[cut + 3:].strip().lower())
        hub[norm(rest)] = n
        seen_sha[sha(p)] = n
        shutil.copyfile(p, os.path.join(a.out, name))
    print('kept', len(hub), 'numbered songs; last number', top)

    cands = {}   # norm key -> (size, path)
    dropped_same = dropped_hub = dropped_twin = 0
    for root in a.extra:
        for p in walk(root):
            h = sha(p)
            if h in seen_sha: dropped_same += 1; continue
            seen_sha[h] = -1
            key = norm(os.path.basename(p))
            if key in hub: dropped_hub += 1; continue
            size = os.path.getsize(p)
            if key in cands:
                dropped_twin += 1
                if size > cands[key][0]: cands[key] = (size, p)
                continue
            cands[key] = (size, p)

    unsplit = 0
    n = top
    for key, (size, p) in sorted(cands.items(), key=lambda kv: tidy(os.path.splitext(os.path.basename(kv[1][1]))[0]).lower()):
        stem = tidy(os.path.splitext(os.path.basename(p))[0])
        stem = re.sub(r'\s*\((\d+|english)\)$', '', stem, flags=re.I)  # "NAME (715689)", "Name (4)" style tails
        title, artist = stem, ''
        parts = stem.split(' - ')
        if len(parts) == 2:
            l, r = parts[0].strip(), parts[1].strip()
            if r.lower() in artists and l.lower() not in artists: title, artist = l, r
            elif l.lower() in artists and r.lower() not in artists: title, artist = r, l
            elif os.path.basename(os.path.dirname(p)).lower() == l.lower(): title, artist = r, l   # folder per artist
            else: unsplit += 1; report.append('assumed "Artist - Title": ' + os.path.basename(p)); title, artist = r, l
        elif len(parts) > 2:
            unsplit += 1; report.append('assumed "Artist - Title": ' + os.path.basename(p)); artist, title = parts[0].strip(), ' - '.join(parts[1:]).strip()
        else:
            report.append('no artist in the name: ' + os.path.basename(p))
        title = re.sub(r'[\/:*?"<>|]', '', title).strip(); artist = re.sub(r'[\/:*?"<>|]', '', artist).strip()
        n += 1
        ext = os.path.splitext(p)[1].lower()
        out = f'{n:06d} - {title}' + (f' - {artist}' if artist else '') + ext
        shutil.copyfile(p, os.path.join(a.out, out))
    summary = (f'exact copies dropped: {dropped_same}\nalready in the numbered folder: {dropped_hub}\n'
               f'same title twice (kept the larger): {dropped_twin}\nnew songs added: {n - top} (numbers {top + 1}..{n})\n'
               f'names where "Artist - Title" was assumed: {unsplit}')
    print(summary)
    open(os.path.join(a.out, 'report.txt'), 'w', encoding='utf-8').write(summary + '\n\n' + '\n'.join(report) + '\n')

main()
