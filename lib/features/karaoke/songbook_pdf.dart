/// The printed songbook: a PDF (A4) of all the songs with their numbers, three columns to a page, a band at each letter. Written by
/// hand, with the letters every PDF reader has of its own (Helvetica), so that it needs no library and no font.
library;

import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

/// A song of the book. (A record: it goes to another isolate.)
typedef BookSong = ({int number, String title, String artist});

enum BookOrder {
  title('By title'),
  artist('By artist');

  const BookOrder(this.label);
  final String label;
}

const _accents = {
  'a': 'àáâãäåāăą', 'c': 'çćčĉċ', 'd': 'ďđ', 'e': 'èéêëēĕėęě', 'g': 'ĝğġģ', 'h': 'ĥħ', 'i': 'ìíîïĩīĭįı', 'j': 'ĵ', 'k': 'ķ', 'l': 'ĺļľłŀ', //
  'n': 'ñńņňŋ', 'o': 'òóôõöøōŏő', 'r': 'ŕŗř', 's': 'śŝşšș', 't': 'ţťŧț', 'u': 'ùúûüũūŭůűų', 'w': 'ŵ', 'y': 'ýÿŷ', 'z': 'źżž',
};
final _bare = {
  for (final e in _accents.entries)
    for (final c in e.value.split('')) c: e.key,
};

/// What a name is sorted by: small letters without accents, from its first letter or digit.
String bookKey(String s) {
  final plain = s.toLowerCase().split('').map((c) => _bare[c] ?? c).join();
  final from = plain.indexOf(RegExp('[a-z0-9]'));
  return from < 0 ? plain : plain.substring(from);
}

/// The letter a name stands under (# for digits and all else).
String bookLetter(String s) {
  final k = bookKey(s);
  return k.isNotEmpty && RegExp('[a-z]').hasMatch(k[0]) ? k[0].toUpperCase() : '#';
}

/// The songs a book is made of, in its order.
List<BookSong> bookSongs(Iterable<BookSong> songs, {BookOrder order = BookOrder.title, String letter = '', String artist = ''}) {
  final a = bookKey(artist.trim());
  final keyed = [
    for (final s in songs)
      if (letter.isEmpty || bookLetter(order == BookOrder.title ? s.title : s.artist) == letter)
        if (a.isEmpty || bookKey(s.artist).contains(a)) (s, bookKey(s.title), bookKey(s.artist)),
  ];
  keyed.sort((x, y) {
    if (order == BookOrder.artist) {
      // Those without an artist come last.
      if (x.$3.isEmpty != y.$3.isEmpty) return x.$3.isEmpty ? 1 : -1;
      final c = x.$3.compareTo(y.$3);
      if (c != 0) return c;
    }
    final t = x.$2.compareTo(y.$2);
    if (t != 0) return t;
    final c = x.$3.compareTo(y.$3);
    return c != 0 ? c : x.$1.number.compareTo(y.$1.number);
  });
  return [for (final k in keyed) k.$1];
}

/// About how many pages a book of that many songs has.
int bookPages(int songs) => songs == 0 ? 0 : (songs / 122).ceil();

/// Makes the book of [songs], which are in their order already (see [bookSongs]).
({Uint8List bytes, int pages}) songbookPdf(List<BookSong> songs, {required String name, BookOrder order = BookOrder.title}) =>
    _Book(name: name, order: order).make(songs);

/// The places of the characters above 127 that are not where Unicode has them.
const _windows = {
  0x20AC: 0x80, 0x201A: 0x82, 0x0192: 0x83, 0x201E: 0x84, 0x2026: 0x85, 0x2020: 0x86, 0x2021: 0x87, 0x02C6: 0x88, 0x2030: 0x89, 0x0160: 0x8A, 0x2039: 0x8B, //
  0x0152: 0x8C, 0x017D: 0x8E, 0x2018: 0x91, 0x2019: 0x92, 0x201C: 0x93, 0x201D: 0x94, 0x2022: 0x95, 0x2013: 0x96, 0x2014: 0x97, 0x02DC: 0x98, 0x2122: 0x99, //
  0x0161: 0x9A, 0x203A: 0x9B, 0x0153: 0x9C, 0x017E: 0x9E, 0x0178: 0x9F,
};

/// The text in the characters of the book's letters, one unit each: an accent they do not have is dropped, and anything else is a "?".
String _text(String s) {
  final out = StringBuffer();
  for (final r in s.runes) {
    if (r < 32 || (r >= 0x7F && r < 0xA0)) continue;
    if (r < 256) {
      out.writeCharCode(r);
    } else if (_windows[r] case final w?) {
      out.writeCharCode(w);
    } else {
      final c = String.fromCharCode(r), b = _bare[c.toLowerCase()];
      out.write(b == null ? '?' : (c == c.toLowerCase() ? b : b.toUpperCase()));
    }
  }
  return out.toString();
}

class _Book {
  _Book({required this.name, required this.order});

  final String name;
  final BookOrder order;

  static const _w = 595.28, _h = 841.89;
  static const _margin = 30.0, _gap = 8.0, _top = 58.0, _bottom = 28.0;
  static const _col = (_w - 2 * _margin - 2 * _gap) / 3;

  // The number, the title; the artist gets the rest.
  static const _wc = 36.0, _wt = 84.0, _wa = _col - _wc - _wt;
  static const _pad = 3.5;

  final _pages = <StringBuffer>[];
  final _marks = <({String letter, int page, double x, double y})>[];
  StringBuffer _out = StringBuffer();
  int _column = 0;
  double _y = 0;

  double get _x => _margin + _column * (_col + _gap);

  static double _width(String s, bool bold, double size) {
    final w = bold ? _boldWidths : _widths;
    var sum = 0;
    for (final c in s.codeUnits) {
      sum += w[c - 32];
    }
    return sum * size / 1000;
  }

  static String _n(double v) => v.toStringAsFixed(2);

  static String _quoted(String s) => s.replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');

  void _write(String s, double x, double y, double size, {bool bold = false}) => _out.write('BT /${bold ? 'B' : 'R'} ${_n(size)} Tf ${_n(x)} ${_n(y)} Td (${_quoted(s)}) Tj ET\n');

  void _page() {
    _out = StringBuffer();
    _pages.add(_out);
    _column = 0;
    _y = _h - _top;
    _out.write('0.1 g\n');
    _write(_clip(_text(name), 330, 15), _margin, _h - 34, 15, bold: true);
    final number = '${_pages.length}';
    var right = _w - _margin;
    for (final (text, colour) in [(number, '0.12 0.45 0.55'), (order == BookOrder.title ? 'All Songs' : 'By Artist', '0.93 0.35 0.32')]) {
      final w = _width(text, true, 11) + 18;
      _out.write('$colour rg ${_n(right - w)} ${_n(_h - 40)} ${_n(w)} 21 re f 1 g\n');
      _write(text, right - w + 9, _h - 33.5, 11, bold: true);
      right -= w + 8;
    }
  }

  static String _clip(String s, double width, double size) {
    if (_width(s, true, size) <= width) return s;
    while (s.isNotEmpty && _width('$s\x85', true, size) > width) {
      s = s.substring(0, s.length - 1);
    }
    return '${s.trimRight()}\x85';
  }

  /// The text in lines no wider than [width].
  static List<String> _lines(String s, bool bold, double size, double width) {
    final out = <String>[];
    var line = '';
    for (var word in s.split(' ')) {
      if (word.isEmpty) continue;
      final longer = line.isEmpty ? word : '$line $word';
      if (_width(longer, bold, size) <= width) {
        line = longer;
        continue;
      }
      if (line.isNotEmpty) out.add(line);
      // A word wider than the cell is cut.
      while (_width(word, bold, size) > width && word.length > 1) {
        var n = word.length - 1;
        while (n > 1 && _width(word.substring(0, n), bold, size) > width) {
          n--;
        }
        out.add(word.substring(0, n));
        word = word.substring(n);
      }
      line = word;
    }
    if (line.isNotEmpty) out.add(line);
    return out;
  }

  void _room(double height) {
    if (_y - height >= _bottom) return;
    if (_column == 2) {
      _page();
    } else {
      _column++;
      _y = _h - _top;
    }
  }

  ({Uint8List bytes, int pages}) make(List<BookSong> songs) {
    _page();
    String? letter;
    for (final s in songs) {
      final at = bookLetter(order == BookOrder.title ? s.title : s.artist);
      var title = _lines(_text(s.title), true, 7, _wt - 2 * _pad);
      var artist = _lines(_text(s.artist), false, 6, _wa - 2 * _pad);
      if (title.length > 7) title = title.sublist(0, 7);
      if (artist.length > 8) artist = artist.sublist(0, 8);
      var row = 9.0;
      if (title.length * 8.4 > row) row = title.length * 8.4;
      if (artist.length * 7.2 > row) row = artist.length * 7.2;
      row += 2 * _pad;
      if (at != letter) {
        letter = at;
        _room(20 + row); // a band is never left alone at the bottom
        final shown = at == '#' ? '0~9' : at;
        _marks.add((letter: shown, page: _pages.length - 1, x: _x, y: _y));
        _out.write('0.23 0.03 0.4 rg ${_n(_x)} ${_n(_y - 20)} ${_n(_col)} 20 re f 1 g\n');
        _write(shown, _x + (_col - _width(shown, true, 11)) / 2, _y - 14, 11, bold: true);
        _y -= 20;
      }
      _room(row);
      final x = _x, low = _y - row;
      _out.write('1 0.92 0.23 rg 0.78 G 0.6 w ${_n(x)} ${_n(low)} ${_n(_wc)} ${_n(row)} re B\n');
      _out.write('${_n(x + _wc)} ${_n(low)} ${_n(_wt)} ${_n(row)} re ${_n(x + _wc + _wt)} ${_n(low)} ${_n(_wa)} ${_n(row)} re S 0 g\n');
      final number = '${s.number}';
      _write(number, x + (_wc - _width(number, true, 9)) / 2, _y - row / 2 - 3.15, 9, bold: true);
      var y = _y - row / 2 + title.length * 4.2 - 6.2;
      for (final l in title) {
        _write(l, x + _wc + _pad, y, 7, bold: true);
        y -= 8.4;
      }
      if (artist.isNotEmpty) _out.write('0.42 g\n');
      y = _y - row / 2 + artist.length * 3.6 - 5.4;
      for (final l in artist) {
        _write(l, x + _wc + _wt + _pad, y, 6);
        y -= 7.2;
      }
      _y = low;
    }
    return (bytes: _file(), pages: _pages.length);
  }

  Uint8List _file() {
    final out = BytesBuilder(copy: false);
    final at = <int, int>{};
    void text(String s) => out.add(latin1.encode(s));
    void object(int n, String body, [List<int>? stream]) {
      at[n] = out.length;
      text('$n 0 obj\n$body\n');
      if (stream != null) {
        text('stream\n');
        out.add(stream);
        text('\nendstream\n');
      }
      text('endobj\n');
    }

    // 1 the catalogue, 2 the pages, 3 and 4 the letters, 5 the bookmarks, 6 about it; then two for each page, then the bookmarks.
    const first = 7;
    final marks = first + 2 * _pages.length;
    int page(int i) => first + 2 * i;
    text('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');
    object(1, '<< /Type /Catalog /Pages 2 0 R${_marks.isEmpty ? '' : ' /Outlines 5 0 R /PageMode /UseOutlines'} >>');
    object(2, '<< /Type /Pages /Count ${_pages.length} /Kids [${[for (var i = 0; i < _pages.length; i++) '${page(i)} 0 R'].join(' ')}] >>');
    object(3, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
    object(4, '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>');
    object(5, _marks.isEmpty ? '<< /Type /Outlines >>' : '<< /Type /Outlines /First $marks 0 R /Last ${marks + _marks.length - 1} 0 R /Count ${_marks.length} >>');
    object(6, '<< /Title (${_quoted(_plainTitle)}) /Producer (RemoteTunes) >>');
    for (var i = 0; i < _pages.length; i++) {
      final body = zlib.encode(latin1.encode(_pages[i].toString()));
      object(page(i), '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $_w $_h] /Resources << /Font << /R 3 0 R /B 4 0 R >> >> /Contents ${page(i) + 1} 0 R >>');
      object(page(i) + 1, '<< /Length ${body.length} /Filter /FlateDecode >>', body);
    }
    for (var i = 0; i < _marks.length; i++) {
      final m = _marks[i];
      object(marks + i, '<< /Title (${m.letter}) /Parent 5 0 R /Dest [${page(m.page)} 0 R /XYZ ${_n(m.x)} ${_n(m.y)} 0]${i > 0 ? ' /Prev ${marks + i - 1} 0 R' : ''}${i < _marks.length - 1 ? ' /Next ${marks + i + 1} 0 R' : ''} >>');
    }
    final count = marks + _marks.length;
    final table = out.length;
    text('xref\n0 $count\n0000000000 65535 f \n');
    for (var n = 1; n < count; n++) {
      text('${at[n]!.toString().padLeft(10, '0')} 00000 n \n');
    }
    text('trailer\n<< /Size $count /Root 1 0 R /Info 6 0 R >>\nstartxref\n$table\n%%EOF\n');
    return out.takeBytes();
  }

  String get _plainTitle => _text(name);
}

// How wide the characters 32 to 255 are, in thousandths of the size.
const _widths = [
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278,
  584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944,
  667, 667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333, 500,
  278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584, 350, 556, 350, 222, 556, 333, 1000, 556, 556, 333, 1000, 667, 333, 1000, 350, 611, 350,
  350, 222, 222, 333, 333, 350, 556, 1000, 333, 1000, 500, 333, 944, 350, 500, 667, 278, 333, 556, 556, 556, 556, 260, 556, 333, 737, 370, 556,
  584, 333, 737, 333, 400, 584, 333, 333, 333, 556, 537, 278, 333, 333, 365, 556, 834, 834, 834, 611, 667, 667, 667, 667, 667, 667, 1000, 722,
  667, 667, 667, 667, 278, 278, 278, 278, 722, 722, 778, 778, 778, 778, 778, 584, 778, 722, 722, 722, 722, 667, 667, 611, 556, 556, 556, 556,
  556, 556, 889, 500, 556, 556, 556, 556, 278, 278, 278, 278, 556, 556, 556, 556, 556, 556, 556, 584, 611, 556, 556, 556, 556, 500, 556, 500,
];
const _boldWidths = [
  278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333,
  584, 584, 584, 611, 975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944,
  667, 667, 611, 333, 278, 333, 584, 556, 333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611, 611, 611, 389, 556,
  333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584, 350, 556, 350, 278, 556, 500, 1000, 556, 556, 333, 1000, 667, 333, 1000, 350, 611, 350,
  350, 278, 278, 500, 500, 350, 556, 1000, 333, 1000, 556, 333, 944, 350, 500, 667, 278, 333, 556, 556, 556, 556, 280, 556, 333, 737, 370, 556,
  584, 333, 737, 333, 400, 584, 333, 333, 333, 611, 556, 278, 333, 333, 365, 556, 834, 834, 834, 611, 722, 722, 722, 722, 722, 722, 1000, 722,
  667, 667, 667, 667, 278, 278, 278, 278, 722, 722, 778, 778, 778, 778, 778, 584, 778, 722, 722, 722, 722, 667, 667, 611, 556, 556, 556, 556,
  556, 556, 889, 556, 556, 556, 556, 556, 278, 278, 278, 278, 611, 611, 611, 611, 611, 611, 611, 584, 611, 611, 611, 611, 611, 556, 611, 556,
];
