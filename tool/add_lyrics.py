"""Puts words on a MIDI file that has none: each syllable on a note of the sung melody, so the words light up in time.

    python tool/add_lyrics.py song.mid lyrics.txt [--track N] [--out song.kar]

lyrics.txt: one sung line per line, an empty line between verses. Mark syllables with a hyphen where the guess would be
wrong ("be-lieve", "ev-ery"); a word with "_" after it is held over the next note too. Lines starting with # are left out.

The melody is the track that plays one note at a time the most (or --track N, counted from 0). The notes are split into
phrases where the melody rests; each line of words starts at the start of a phrase where it can, and a syllable takes one
note (left-over notes in a phrase are held). Each syllable lights 300 ms after its note starts (--delay), which matched the
sound on a phone (the melody played on "Voice Oohs" fades in). The result is a .kar file (the original music, plus a track of words) and a
list of where each line landed, to check by ear in the app.
"""
import argparse
import re
import struct
import sys


def read_var(d, j):
    v = 0
    while True:
        c = d[j]
        j += 1
        v = (v << 7) | (c & 127)
        if c < 128:
            return v, j


def var_bytes(v):
    out = [v & 127]
    v >>= 7
    while v:
        out.append((v & 127) | 128)
        v >>= 7
    return bytes(reversed(out))


def tracks_of(b):
    if b[:4] != b'MThd':
        sys.exit('That is not a MIDI file.')
    fmt, ntr, div = struct.unpack('>HHH', b[8:14])
    if div & 0x8000:
        sys.exit('This MIDI file counts time in frames; it is not supported.')
    i = 8 + struct.unpack('>I', b[4:8])[0]
    out = []
    for _ in range(ntr):
        if b[i:i + 4] != b'MTrk':
            sys.exit('The MIDI file is damaged.')
        ln = struct.unpack('>I', b[i + 4:i + 8])[0]
        out.append(b[i + 8:i + 8 + ln])
        i += 8 + ln
    return fmt, div, out


def notes_of(d):
    """(start tick, end tick, pitch) of every note of a track, in order."""
    j = tick = rs = 0
    on = {}
    notes = []
    while j < len(d):
        dt, j = read_var(d, j)
        tick += dt
        s = d[j]
        if s == 0xFF:
            ln, j = read_var(d, j + 2)
            j += ln
            continue
        if s in (0xF0, 0xF7):
            ln, j = read_var(d, j + 1)
            j += ln
            continue
        if s >= 0x80:
            rs = s
            j += 1
        k = rs & 0xF0
        if k in (0xC0, 0xD0):
            j += 1
            continue
        a, v = d[j], d[j + 1]
        j += 2
        key = (rs & 15, a)
        if k == 0x90 and v > 0:
            on[key] = len(notes)
            notes.append([tick, None, a])
        elif k in (0x80, 0x90) and key in on:
            notes[on.pop(key)][1] = tick
    for n in notes:
        if n[1] is None:
            n[1] = n[0]
    notes.sort()
    return notes


def melody_track(tracks):
    best, best_score = None, 0
    for t, d in enumerate(tracks):
        notes = notes_of(d)
        if not notes:
            continue
        starts = {}
        for n in notes:
            starts[n[0]] = starts.get(n[0], 0) + 1
        chords = sum(1 for c in starts.values() if c > 1)
        single = len(notes) - chords
        if chords > len(notes) * 0.05:
            continue
        # A sung line sits around the middle of the keyboard; a bass line (also one note at a time) is far lower.
        mean = sum(n[2] for n in notes) / len(notes)
        if not 50 <= mean <= 84:
            single *= 0.1
        if single > best_score:
            best, best_score = t, single
    return best





def syllables(word):
    """A guess at a word's syllables; hyphens written in the word win."""
    if '-' in word.strip('-'):
        return [p for p in word.split('-') if p]
    core = re.sub(r"[^A-Za-z']", '', word)
    groups = re.findall(r'[aeiouy]+', core.lower())
    n = len(groups)
    if core.lower().endswith('e') and n > 1 and not core.lower().endswith(('le', 'ee', 'ye')):
        n -= 1
    if n <= 1:
        return [word]
    # Cut before the consonant that leads each new vowel group.
    cuts = []
    vowel_at = [m.start() for m in re.finditer(r'[aeiouy]+', word.lower())]
    for v in vowel_at[1:n]:
        c = v - 1 if v - 1 > 0 and word[v - 1].lower() not in 'aeiouy' else v
        cuts.append(c)
    parts, last = [], 0
    for c in cuts:
        if c > last:
            parts.append(word[last:c])
            last = c
    parts.append(word[last:])
    return [p for p in parts if p]


def read_lyrics(path):
    """Lines of syllables: [(syllable text, holds, first of a verse)]."""
    lines = []
    new_verse = True
    for raw in open(path, encoding='utf-8-sig').read().splitlines():
        line = raw.strip()
        if line.startswith('#'):
            continue
        if not line:
            new_verse = True
            continue
        out = []
        for w in line.split():
            hold = w.endswith('_')
            w = w.rstrip('_')
            parts = syllables(w)
            for i, p in enumerate(parts):
                last = i == len(parts) - 1
                out.append((p + (' ' if last else ''), 1 if (hold and last) else 0))
        if out:
            lines.append((out, new_verse))
            new_verse = False
    return lines


def place(lines, notes, div, gap_beats):
    """Picks a note for every syllable. Each line starts where the melody starts again after a rest; inside a line the
    syllables go note after note. A guessed syllable count that is a little off costs a held note or two syllables on one
    note in that line only, instead of pushing every later line out of place."""
    phrase_start = [True] + [notes[i][0] - notes[i - 1][1] >= gap_beats * div for i in range(1, len(notes))]
    sy = []
    for li, (line, _) in enumerate(lines):
        for k, (text, hold) in enumerate(line):
            sy.append((li, k == 0, hold))
    S, N = len(sy), len(notes)
    INF = float('inf')
    SKIP = 0.3   # a note no syllable starts on (held, or a part with no words)
    MERGE = 1.2  # a syllable on the same note as the one before
    LATE = 4     # a line that does not start where the melody starts again
    SPLIT = 0.8  # the melody rests inside a line
    prev = [INF] * N
    back = []
    for k in range(S):
        first, hold = sy[k][1], sy[k][2]
        cur = [INF] * N
        arg = [-1] * N
        best, best_m, arg_best = INF, -1, -1
        for n in range(N):
            if k == 0:
                cost, m = SKIP * n, -1
            else:
                # the best earlier note m < n (leaving a note free after a held syllable)
                lim = n - 1 - (1 if sy[k - 1][2] else 0)
                while best_m < lim:
                    best_m += 1
                    val = prev[best_m] - SKIP * best_m
                    if val < best:
                        best, arg_best = val, best_m
                cost, m = (best + SKIP * (n - 1), arg_best) if best < INF else (INF, -1)
                if not first and not sy[k - 1][2] and prev[n] + MERGE < cost:
                    cost, m = prev[n] + MERGE, n
            if cost == INF:
                continue
            if first and not phrase_start[n]:
                cost += LATE
            if not first and phrase_start[n] and m != n:
                cost += SPLIT
            cur[n], arg[n] = cost, m
        back.append(arg)
        prev = cur
    end = min(range(N), key=lambda n: prev[n] + SKIP * (N - 1 - n))
    if prev[end] == INF:
        sys.exit('The words could not be placed on this melody: check the track.')
    at = [0] * S
    n = end
    for k in range(S - 1, -1, -1):
        at[k] = n
        n = back[k][n]
    return at


def tempo_map(tracks):
    """(tick, microseconds per beat) of every tempo change, in order."""
    out = []
    for d in tracks:
        j = tick = rs = 0
        while j < len(d):
            dt, j = read_var(d, j)
            tick += dt
            s = d[j]
            if s == 0xFF:
                typ = d[j + 1]
                ln, j = read_var(d, j + 2)
                if typ == 0x51 and ln == 3:
                    out.append((tick, int.from_bytes(d[j:j + 3], 'big')))
                j += ln
            elif s in (0xF0, 0xF7):
                ln, j = read_var(d, j + 1)
                j += ln
            else:
                if s >= 0x80:
                    rs = s
                    j += 1
                j += 1 if (rs & 0xF0) in (0xC0, 0xD0) else 2
    out.sort()
    if not out or out[0][0] != 0:
        out.insert(0, (0, 500000))
    return out


def later(tick, ms, tempos, div):
    """The tick [ms] milliseconds after [tick] (the tempo may change in between)."""
    left = ms * 1000.0
    i = max(k for k in range(len(tempos)) if tempos[k][0] <= tick)
    while left > 0:
        us = tempos[i][1] / div  # microseconds per tick here
        nxt = tempos[i + 1][0] if i + 1 < len(tempos) else None
        room = (nxt - tick) * us if nxt is not None else float('inf')
        if left <= room:
            return tick + round(left / us)
        left -= room
        tick, i = nxt, i + 1
    return tick


def kar(fmt, div, tracks, lines, at, notes, title, delay_ms=0, artist=''):
    events = [(0, 0x01, b'@KMIDI KARAOKE FILE'), (0, 0x01, b'@V0100'), (0, 0x01, ('@T' + title).encode('latin-1', 'replace'))]
    if artist:
        events.append((0, 0x01, ('@T' + artist).encode('latin-1', 'replace')))
    tempos = tempo_map(tracks)
    k = 0
    for li, (line, verse) in enumerate(lines):
        for i, (text, _) in enumerate(line):
            tick = notes[at[k]][0]
            if delay_ms:
                tick = later(tick, delay_ms, tempos, div)
            mark = ('\\' if verse else '/') if i == 0 and li > 0 else ''
            events.append((tick, 0x01, (mark + text).encode('latin-1', 'replace')))
            k += 1
    body = b''
    last = 0
    body += var_bytes(0) + b'\xff\x03' + var_bytes(5) + b'Words'
    for tick, typ, data in events:
        body += var_bytes(tick - last) + bytes([0xFF, typ]) + var_bytes(len(data)) + data
        last = tick
    body += var_bytes(0) + b'\xff\x2f\x00'
    words = b'MTrk' + struct.pack('>I', len(body)) + body
    rest = b''.join(b'MTrk' + struct.pack('>I', len(t)) + t for t in tracks)
    first, others = rest[:8 + len(tracks[0])], rest[8 + len(tracks[0]):]
    # Type 1: the words go second, where karaoke players look for them.
    return b'MThd' + struct.pack('>IHHH', 6, 1, len(tracks) + 1, div) + first + words + others


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('midi')
    ap.add_argument('lyrics')
    ap.add_argument('--track', type=int)
    ap.add_argument('--gap', type=float, default=0.2, help='a rest of this many beats lets a new line start (default 0.2)')
    ap.add_argument('--delay', type=int, default=300, help='light each syllable this many milliseconds after its note starts (default 300: a sung melody played on a soft sound fades in and is heard late; 0 for none)')
    ap.add_argument('--title', default='', help='the song\'s title (default: from a file named "Artist - Title.mid")')
    ap.add_argument('--artist', default='')
    ap.add_argument('--out')
    a = ap.parse_args()
    b = open(a.midi, 'rb').read()
    fmt, div, tracks = tracks_of(b)
    if fmt == 0:
        sys.exit('This MIDI file has all its parts in one track (type 0); it is not supported yet.')
    t = a.track if a.track is not None else melody_track(tracks)
    if t is None:
        sys.exit('No track plays one note at a time; give the melody with --track N.')
    notes = notes_of(tracks[t])
    lines = read_lyrics(a.lyrics)
    if not lines:
        sys.exit('The lyrics file has no lines.')
    at = place(lines, notes, div, a.gap)
    stem = re.sub(r'\.(mid|midi|kar)$', '', a.midi.replace('\\', '/').split('/')[-1], flags=re.I)
    named = stem.split(' - ', 1) if ' - ' in stem else ['', stem]
    title = a.title or named[1].strip()
    artist = a.artist or named[0].strip()
    out = a.out or re.sub(r'\.(mid|midi|kar)$', '', a.midi, flags=re.I) + '.kar'
    open(out, 'wb').write(kar(fmt, div, tracks, lines, at, notes, title, a.delay, artist))
    print(f'Melody: track {t}, {len(notes)} notes. {sum(len(l) for l, _ in lines)} syllables on {len(lines)} lines.')
    k = 0
    for line, verse in lines:
        beat = notes[at[k]][0] / div
        if verse:
            print()
        print(f'  beat {beat:6.1f}  ' + ''.join(s for s, _ in line).strip())
        k += len(line)
    print(f'\nSaved {out}')


if __name__ == '__main__':
    main()
