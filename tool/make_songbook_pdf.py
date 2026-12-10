"""Makes the printed songbook (a PDF) from a folder of numbered song files ("000145 - Title - Artist.mid").

  python tool/make_songbook_pdf.py <songs folder> <output folder> [--title "Songbook name"]

Writes songbook_by_title.pdf and songbook_by_artist.pdf: three columns of table rows (number in a yellow cell, title, artist), a purple
band for each letter, bookmarks for the letters. Only the file names are read; the songs themselves are not opened.
"""
import argparse, os, re, sys, unicodedata

from reportlab.lib.pagesizes import A4
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

EXT = ('.mid', '.kar', '.midi')
FONTS = r'C:\Windows\Fonts'

def fonts():
    """Arial (all the letters of the names) when it is there, else the PDF's own Helvetica."""
    try:
        pdfmetrics.registerFont(TTFont('Body', os.path.join(FONTS, 'arial.ttf')))
        pdfmetrics.registerFont(TTFont('Bold', os.path.join(FONTS, 'arialbd.ttf')))
        pdfmetrics.registerFont(TTFont('Mono', os.path.join(FONTS, 'consola.ttf')))
        return 'Body', 'Bold', 'Mono'
    except Exception:
        return 'Helvetica', 'Helvetica-Bold', 'Courier'

def read_songs(folder):
    songs = []
    for dp, _, fs in os.walk(folder):
        for f in fs:
            if not f.lower().endswith(EXT): continue
            m = re.match(r'^\s*(\d+)\s*-\s*(.+)$', os.path.splitext(f)[0])
            if not m: continue
            rest = m.group(2).strip(); cut = rest.rfind(' - ')
            title, artist = (rest[:cut].strip(), rest[cut + 3:].strip()) if cut > 0 else (rest, '')
            songs.append((int(m.group(1)), title, artist))
    return songs

def sortkey(s):
    s = unicodedata.normalize('NFKD', s).encode('ascii', 'ignore').decode().lower()
    return re.sub(r'^[^a-z0-9]+', '', s) or s

def letter(s):
    k = sortkey(s)[:1].upper()
    return k if k.isalpha() else '#'

def fit(text, font, size, width):
    if pdfmetrics.stringWidth(text, font, size) <= width: return text
    while text and pdfmetrics.stringWidth(text + '…', font, size) > width: text = text[:-1]
    return text.rstrip() + '…'

def make(path, rows, name, subtitle):
    """rows: (heading letter, number, title, artist), already in order. Three columns of table rows like a printed songbook:
    the number in a yellow cell, the title in bold, the artist small and grey, a purple band at each letter."""
    from reportlab.lib.utils import simpleSplit
    body, bold, mono = fonts()
    w, h = A4
    margin, gap, top, bottom = 30, 8, 58, 28
    colw = (w - 2 * margin - 2 * gap) / 3
    wc, wt = 36, 84              # the number cell, the title cell; the artist gets the rest
    wa = colw - wc - wt
    ts, as_, ns = 7.0, 6.0, 9.0  # title, artist and number sizes
    tl, al = 8.4, 7.2
    pad = 3.5
    yellow, band, line_c = (1.0, 0.92, 0.23), (0.23, 0.03, 0.40), (0.78, 0.78, 0.78)
    c = canvas.Canvas(path, pagesize=A4)
    c.setTitle(f'{name} - {subtitle}'); c.setAuthor('RemoteTunes')
    state = {'page': 1, 'col': 0, 'y': h - top}

    def pill(x, y, text, fill, fs=11, padx=9, height=21):
        tw = pdfmetrics.stringWidth(text, bold, fs)
        c.setFillColorRGB(*fill); c.roundRect(x, y, tw + 2 * padx, height, 6, stroke=0, fill=1)
        c.setFillColorRGB(1, 1, 1); c.setFont(bold, fs); c.drawString(x + padx, y + (height - fs) / 2 + 1.5, text)
        return tw + 2 * padx

    def head():
        c.setFont(bold, 15); c.setFillGray(0.1); c.drawString(margin, h - 34, name)
        pw = pill(0, -100, str(state['page']), (0.12, 0.45, 0.55))   # measured off the page
        x = w - margin - pw
        pill(x, h - 40, str(state['page']), (0.12, 0.45, 0.55))
        pill(x - 8 - (pdfmetrics.stringWidth(subtitle, bold, 11) + 18), h - 40, subtitle, (0.93, 0.35, 0.32))

    def next_col():
        state['col'] += 1; state['y'] = h - top
        if state['col'] == 3:
            c.showPage(); state['page'] += 1; state['col'] = 0; head()

    head()

    def room(height):
        if state['y'] - height < bottom: next_col()

    def x0(): return margin + state['col'] * (colw + gap)

    cur = None
    for letter_, num, main, second in rows:
        tlines = simpleSplit(main, bold, ts, wt - 2 * pad) or ['']
        alines = simpleSplit(second, body, as_, wa - 2 * pad) or [''] if second else ['']
        rowh = max(len(tlines) * tl, len(alines) * al, ns) + 2 * pad
        rowh = min(rowh, 70)
        tlines, alines = tlines[:int((rowh - 2 * pad) / tl + 1e-6)], alines[:int((rowh - 2 * pad) / al + 1e-6)]
        if letter_ != cur:
            cur = letter_
            room(20 + rowh)           # a band is never left alone at the bottom
            x = x0(); y = state['y']
            c.setFillColorRGB(*band); c.rect(x, y - 20, colw, 20, stroke=0, fill=1)
            c.setFillColorRGB(1, 1, 1); c.setFont(bold, 11); c.drawCentredString(x + colw / 2, y - 14, cur if cur != '#' else '0~9')
            c.bookmarkPage(f'p{state["page"]}-{cur}-{state["col"]}', fit='XYZ', left=x, top=y)
            c.addOutlineEntry(cur if cur != '#' else '0~9', f'p{state["page"]}-{cur}-{state["col"]}', level=0)
            state['y'] -= 20
        room(rowh)
        x = x0(); y = state['y']
        c.setFillColorRGB(*yellow); c.rect(x, y - rowh, wc, rowh, stroke=0, fill=1)
        c.setStrokeColorRGB(*line_c); c.setLineWidth(0.6)
        c.rect(x, y - rowh, wc, rowh, stroke=1, fill=0); c.rect(x + wc, y - rowh, wt, rowh, stroke=1, fill=0); c.rect(x + wc + wt, y - rowh, wa, rowh, stroke=1, fill=0)
        c.setFillGray(0.1); c.setFont(bold, ns); c.drawCentredString(x + wc / 2, y - rowh / 2 - ns * 0.35, str(num))
        ty = y - rowh / 2 + (len(tlines) * tl) / 2 - tl + 2.2
        c.setFont(bold, ts); c.setFillGray(0.0)
        for ln in tlines:
            c.drawString(x + wc + pad, ty, ln); ty -= tl
        ay = y - rowh / 2 + (len(alines) * al) / 2 - al + 1.8
        c.setFont(body, as_); c.setFillGray(0.42)
        for ln in alines:
            c.drawString(x + wc + wt + pad, ay, ln); ay -= al
        state['y'] -= rowh
    c.showPage(); c.save()
    return state['page']

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('songs'); ap.add_argument('out'); ap.add_argument('--title', default='Karaoke Songbook')
    a = ap.parse_args()
    songs = read_songs(a.songs)
    if not songs: sys.exit('No numbered song files in ' + a.songs)
    os.makedirs(a.out, exist_ok=True)
    by_title = sorted(songs, key=lambda s: (sortkey(s[1]), sortkey(s[2]), s[0]))
    rows = [(letter(t), n, t, ar) for n, t, ar in by_title]
    p1 = make(os.path.join(a.out, 'songbook_by_title.pdf'), rows, a.title, 'Full Songlist')
    by_artist = sorted(songs, key=lambda s: (sortkey(s[2] or '~'), sortkey(s[1]), s[0]))
    rows = [(letter(ar or '#'), n, t, ar) for n, t, ar in by_artist]
    p2 = make(os.path.join(a.out, 'songbook_by_artist.pdf'), rows, a.title, 'By Artist')
    print(f'{len(songs)} songs: songbook_by_title.pdf ({p1} pages), songbook_by_artist.pdf ({p2} pages) in {a.out}')

main()
