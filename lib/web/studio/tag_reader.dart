/// Reads the tags of a song (title, artist, album, track, year, genre, the cover and the length) in the browser, where the phone's
/// tag reader cannot run. It reads only the parts of the file it needs, through [ReadBytes] (a slice of the file), so a library of
/// thousands of songs is not read whole. Handles MP3 (ID3v2.2, 2.3, 2.4), FLAC and M4A/MP4/AAC. Nothing here throws: a file it
/// does not understand just gives empty tags.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// A slice of the file, [start] up to [end] (less is returned near the end of the file).
typedef ReadBytes = Future<Uint8List> Function(int start, int end);

class LocalTags {
  const LocalTags({this.title = '', this.artist = '', this.album = '', this.genre = '', this.year, this.track, this.durationSeconds = 0, this.cover, this.coverMime = ''});

  final String title;
  final String artist;
  final String album;
  final String genre;
  final int? year;
  final int? track;
  final int durationSeconds;
  final Uint8List? cover;
  final String coverMime;

  LocalTags copyWith({int? durationSeconds}) => LocalTags(
        title: title,
        artist: artist,
        album: album,
        genre: genre,
        year: year,
        track: track,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        cover: cover,
        coverMime: coverMime,
      );
}

const _maxTag = 16 * 1024 * 1024;

/// The tags of the file whose name ends in [ext] (no dot) and is [size] bytes long.
Future<LocalTags> readLocalTags(ReadBytes read, int size, String ext) async {
  try {
    switch (ext.toLowerCase()) {
      case 'mp3':
        return await _mp3(read, size);
      case 'flac':
        return await _flac(read, size);
      case 'm4a':
      case 'mp4':
      case 'aac':
      case 'm4b':
        return await _mp4(read, size);
    }
  } catch (_) {}
  return const LocalTags();
}

// ---------------------------------------------------------------- helpers

int _be32(Uint8List b, int o) => (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];
int _le32(Uint8List b, int o) => b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
int _synch(Uint8List b, int o) => (b[o] << 21) | (b[o + 1] << 14) | (b[o + 2] << 7) | b[o + 3];

String _ascii(Uint8List b, int o, int n) => String.fromCharCodes(b.sublist(o, o + n));

String _clean(String s) => s.replaceAll('\u0000', ' ').trim();

int? _firstNumber(String s) {
  final m = RegExp(r'\d+').firstMatch(s);
  return m == null ? null : int.tryParse(m.group(0)!);
}

int? _yearOf(String s) {
  final m = RegExp(r'(\d{4})').firstMatch(s);
  final y = m == null ? null : int.tryParse(m.group(1)!);
  return y != null && y >= 1000 ? y : null;
}

String _genreOf(String s) {
  final t = s.replaceFirst(RegExp(r'^(\(\d+\))+'), '').trim();
  return RegExp(r'^\d+$').hasMatch(t) ? '' : t;
}

// ------------------------------------------------------------------- MP3

String _decodeText(int enc, Uint8List d) {
  switch (enc) {
    case 1:
      return _utf16(d, null);
    case 2:
      return _utf16(d, false);
    case 3:
      return utf8.decode(d, allowMalformed: true);
    default:
      return String.fromCharCodes(d);
  }
}

/// UTF-16: [little] null means "read it from the byte order mark".
String _utf16(Uint8List d, bool? little) {
  var o = 0;
  var le = little ?? true;
  if (d.length >= 2 && ((d[0] == 0xFF && d[1] == 0xFE) || (d[0] == 0xFE && d[1] == 0xFF))) {
    le = d[0] == 0xFF;
    o = 2;
  }
  final units = <int>[];
  for (; o + 1 < d.length; o += 2) {
    units.add(le ? d[o] | (d[o + 1] << 8) : (d[o] << 8) | d[o + 1]);
  }
  return String.fromCharCodes(units);
}

/// The text of a text frame, up to the first separator.
String _frameText(Uint8List d) {
  if (d.isEmpty) return '';
  final text = _decodeText(d[0], d.sublist(1));
  return _clean(text.split('\u0000').firstWhere((e) => e.trim().isNotEmpty, orElse: () => ''));
}

/// The end of a string that starts at [from] and ends with a null (two for the 16-bit encodings).
int _termEnd(Uint8List d, int from, int enc) {
  if (enc == 1 || enc == 2) {
    for (var i = from; i + 1 < d.length; i += 2) {
      if (d[i] == 0 && d[i + 1] == 0) return i + 2;
    }
    return d.length;
  }
  for (var i = from; i < d.length; i++) {
    if (d[i] == 0) return i + 1;
  }
  return d.length;
}

Uint8List _unsync(Uint8List b) {
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < b.length; i++) {
    out.addByte(b[i]);
    if (b[i] == 0xFF && i + 1 < b.length && b[i + 1] == 0) i++;
  }
  return out.toBytes();
}

Future<LocalTags> _mp3(ReadBytes read, int size) async {
  var title = '', artist = '', album = '', genre = '';
  int? year, track;
  Uint8List? cover;
  var coverMime = '';
  var coverType = 255;
  var tagEnd = 0;

  final h = await read(0, math.min(10, size));
  if (h.length >= 10 && _ascii(h, 0, 3) == 'ID3') {
    final ver = h[3];
    final flags = h[5];
    final tagSize = _synch(h, 6);
    tagEnd = 10 + tagSize;
    if (tagSize <= _maxTag && ver >= 2 && ver <= 4) {
      var body = await read(10, math.min(tagEnd, size));
      if (flags & 0x80 != 0 && ver < 4) body = _unsync(body);
      var pos = 0;
      if (flags & 0x40 != 0 && ver >= 3 && body.length >= 4) {
        // An extended header: skip it.
        pos = ver == 4 ? _synch(body, 0) : _be32(body, 0) + 4;
      }
      final idLen = ver == 2 ? 3 : 4;
      final headLen = ver == 2 ? 6 : 10;
      while (pos + headLen <= body.length) {
        if (body[pos] == 0) break;
        final id = _ascii(body, pos, idLen);
        final len = ver == 2
            ? (body[pos + 3] << 16) | (body[pos + 4] << 8) | body[pos + 5]
            : ver == 4
                ? _synch(body, pos + 4)
                : _be32(body, pos + 4);
        final start = pos + headLen;
        if (len < 0 || start + len > body.length) break;
        var data = body.sublist(start, start + len);
        // v2.4: a frame may begin with a data length indicator.
        if (ver == 4 && body[pos + 9] & 0x01 != 0 && data.length > 4) data = data.sublist(4);
        pos = start + len;
        switch (id) {
          case 'TIT2' || 'TT2':
            title = _frameText(data);
          case 'TPE1' || 'TP1':
            artist = _frameText(data);
          case 'TPE2' || 'TP2':
            if (artist.isEmpty) artist = _frameText(data);
          case 'TALB' || 'TAL':
            album = _frameText(data);
          case 'TRCK' || 'TRK':
            track = _firstNumber(_frameText(data));
          case 'TYER' || 'TYE' || 'TDRC':
            year ??= _yearOf(_frameText(data));
          case 'TCON' || 'TCO':
            genre = _genreOf(_frameText(data));
          case 'APIC' || 'PIC':
            if (data.length < 8) break;
            final enc = data[0];
            var o = 1;
            String mime;
            if (id == 'PIC') {
              final f = _ascii(data, 1, 3).toUpperCase();
              mime = f == 'PNG' ? 'image/png' : 'image/jpeg';
              o = 4;
            } else {
              final e = data.indexOf(0, 1);
              if (e < 0) break;
              mime = _ascii(data, 1, e - 1);
              o = e + 1;
            }
            if (o >= data.length) break;
            final type = data[o];
            o = _termEnd(data, o + 1, enc);
            if (o >= data.length) break;
            // The front cover (3) is best; else the first picture.
            if (cover == null || (type == 3 && coverType != 3)) {
              cover = Uint8List.fromList(data.sublist(o));
              coverType = type;
              coverMime = mime.contains('/') ? mime : (mime.toLowerCase().contains('png') ? 'image/png' : 'image/jpeg');
              if (coverMime == 'image/jpg') coverMime = 'image/jpeg';
            }
        }
      }
    }
  }

  return LocalTags(
    title: title,
    artist: artist,
    album: album,
    genre: genre,
    year: year,
    track: track,
    durationSeconds: await _mp3Seconds(read, size, tagEnd),
    cover: cover,
    coverMime: coverMime,
  );
}

const _mpeg1L3 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320];
const _mpeg2L3 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];

/// The length of an MP3 (Layer 3): exact when the file has a Xing/Info/VBRI header, else worked out from the first frame's bit rate.
Future<int> _mp3Seconds(ReadBytes read, int size, int tagEnd) async {
  final b = await read(tagEnd, math.min(tagEnd + 8192, size));
  for (var i = 0; i + 4 < b.length; i++) {
    if (b[i] != 0xFF || (b[i + 1] & 0xE0) != 0xE0) continue;
    final version = (b[i + 1] >> 3) & 3; // 3 = MPEG1, 2 = MPEG2, 0 = MPEG2.5
    final layer = (b[i + 1] >> 1) & 3; // 1 = Layer 3
    final br = b[i + 2] >> 4;
    final sr = (b[i + 2] >> 2) & 3;
    if (version == 1 || layer != 1 || br == 0 || br == 15 || sr == 3) continue;
    final mpeg1 = version == 3;
    final kbps = (mpeg1 ? _mpeg1L3 : _mpeg2L3)[br];
    final rate = (mpeg1 ? const [44100, 48000, 32000] : version == 2 ? const [22050, 24000, 16000] : const [11025, 12000, 8000])[sr];
    final mono = (b[i + 3] >> 6) == 3;
    final perFrame = mpeg1 ? 1152 : 576;
    final side = mpeg1 ? (mono ? 17 : 32) : (mono ? 9 : 17);
    final x = i + 4 + side;
    if (x + 12 <= b.length) {
      final tag = _ascii(b, x, 4);
      if ((tag == 'Xing' || tag == 'Info') && b[x + 7] & 1 != 0) return (_be32(b, x + 8) * perFrame / rate).round();
    }
    if (i + 36 + 18 <= b.length && _ascii(b, i + 36, 4) == 'VBRI') return (_be32(b, i + 36 + 14) * perFrame / rate).round();
    return ((size - tagEnd) * 8 / (kbps * 1000)).round();
  }
  return 0;
}

// ------------------------------------------------------------------ FLAC

Future<LocalTags> _flac(ReadBytes read, int size) async {
  final magic = await read(0, 4);
  if (magic.length < 4 || _ascii(magic, 0, 4) != 'fLaC') return const LocalTags();
  var title = '', artist = '', album = '', genre = '';
  int? year, track;
  var seconds = 0;
  Uint8List? cover;
  var coverMime = '';
  var coverType = 255;
  var pos = 4;
  var last = false;
  while (!last && pos + 4 <= size) {
    final hd = await read(pos, pos + 4);
    if (hd.length < 4) break;
    last = hd[0] & 0x80 != 0;
    final type = hd[0] & 0x7F;
    final len = (hd[1] << 16) | (hd[2] << 8) | hd[3];
    final start = pos + 4;
    pos = start + len;
    if (type == 0 && len >= 18) {
      final d = await read(start, start + 18);
      final rate = (d[10] << 12) | (d[11] << 4) | (d[12] >> 4);
      final total = ((d[13] & 0x0F) * 4294967296) + (d[14] << 24) + (d[15] << 16) + (d[16] << 8) + d[17];
      if (rate > 0) seconds = (total / rate).round();
    } else if (type == 4 && len <= _maxTag) {
      final d = await read(start, start + len);
      var o = 4 + _le32(d, 0);
      if (o + 4 > d.length) continue;
      final n = _le32(d, o);
      o += 4;
      for (var i = 0; i < n && o + 4 <= d.length; i++) {
        final l = _le32(d, o);
        o += 4;
        if (l < 0 || o + l > d.length) break;
        final kv = utf8.decode(d.sublist(o, o + l), allowMalformed: true);
        o += l;
        final eq = kv.indexOf('=');
        if (eq <= 0) continue;
        final k = kv.substring(0, eq).toUpperCase();
        final v = _clean(kv.substring(eq + 1));
        switch (k) {
          case 'TITLE':
            title = v;
          case 'ARTIST':
            artist = v;
          case 'ALBUMARTIST':
            if (artist.isEmpty) artist = v;
          case 'ALBUM':
            album = v;
          case 'GENRE':
            genre = v;
          case 'TRACKNUMBER':
            track = _firstNumber(v);
          case 'DATE' || 'YEAR':
            year ??= _yearOf(v);
        }
      }
    } else if (type == 6 && len <= _maxTag) {
      final d = await read(start, start + len);
      if (d.length < 32) continue;
      final pt = _be32(d, 0);
      final ml = _be32(d, 4);
      var o = 8 + ml;
      final mime = _ascii(d, 8, ml);
      final dl = _be32(d, o);
      o += 4 + dl + 16;
      final n = _be32(d, o);
      o += 4;
      if (n <= 0 || o + n > d.length) continue;
      if (cover == null || (pt == 3 && coverType != 3)) {
        cover = Uint8List.fromList(d.sublist(o, o + n));
        coverType = pt;
        coverMime = mime.isEmpty || mime == '-->' ? 'image/jpeg' : mime;
      }
    }
  }
  return LocalTags(title: title, artist: artist, album: album, genre: genre, year: year, track: track, durationSeconds: seconds, cover: cover, coverMime: coverMime);
}

// ------------------------------------------------------------------- MP4

/// The boxes between [start] and [end]: their type, and where their content starts and ends.
Future<List<({String type, int start, int end})>> _boxes(ReadBytes read, int start, int end) async {
  final out = <({String type, int start, int end})>[];
  var pos = start;
  while (pos + 8 <= end) {
    final h = await read(pos, math.min(pos + 16, end));
    if (h.length < 8) break;
    var len = _be32(h, 0);
    final type = String.fromCharCodes(h.sublist(4, 8));
    var head = 8;
    if (len == 1 && h.length >= 16) {
      len = _be32(h, 8) * 4294967296 + _be32(h, 12);
      head = 16;
    } else if (len == 0) {
      len = end - pos;
    }
    if (len < head) break;
    out.add((type: type, start: pos + head, end: math.min(pos + len, end)));
    pos += len;
  }
  return out;
}

Future<LocalTags> _mp4(ReadBytes read, int size) async {
  final top = await _boxes(read, 0, size);
  final moov = top.where((b) => b.type == 'moov').firstOrNull;
  if (moov == null) return const LocalTags();
  final inMoov = await _boxes(read, moov.start, moov.end);
  var seconds = 0;
  final mvhd = inMoov.where((b) => b.type == 'mvhd').firstOrNull;
  if (mvhd != null) {
    final d = await read(mvhd.start, math.min(mvhd.start + 32, mvhd.end));
    if (d.isNotEmpty) {
      if (d[0] == 1 && d.length >= 32) {
        final scale = _be32(d, 20);
        final dur = _be32(d, 24) * 4294967296 + _be32(d, 28);
        if (scale > 0) seconds = (dur / scale).round();
      } else if (d.length >= 20) {
        final scale = _be32(d, 12);
        if (scale > 0) seconds = (_be32(d, 16) / scale).round();
      }
    }
  }
  final udta = inMoov.where((b) => b.type == 'udta').firstOrNull;
  final metaIn = udta == null ? inMoov.where((b) => b.type == 'meta').firstOrNull : (await _boxes(read, udta.start, udta.end)).where((b) => b.type == 'meta').firstOrNull;
  if (metaIn == null) return LocalTags(durationSeconds: seconds);
  // "meta" starts with 4 bytes of version and flags.
  final ilst = (await _boxes(read, metaIn.start + 4, metaIn.end)).where((b) => b.type == 'ilst').firstOrNull;
  if (ilst == null || ilst.end - ilst.start > _maxTag) return LocalTags(durationSeconds: seconds);
  final d = await read(ilst.start, ilst.end);
  var title = '', artist = '', album = '', genre = '';
  int? year, track;
  Uint8List? cover;
  var coverMime = '';
  var pos = 0;
  while (pos + 8 <= d.length) {
    final len = _be32(d, pos);
    if (len < 8 || pos + len > d.length) break;
    final name = d.sublist(pos + 4, pos + 8);
    final key = String.fromCharCodes(name.map((c) => c == 0xA9 ? 0x40 : c)); // © -> @
    // Inside: a "data" box: size, "data", 1 byte version + 3 bytes type, 4 bytes locale, the value.
    if (len >= 24 && _ascii(d, pos + 12, 4) == 'data') {
      final kind = (d[pos + 17] << 8) | d[pos + 18];
      final v = d.sublist(pos + 24, pos + len);
      String text() => _clean(utf8.decode(v, allowMalformed: true));
      switch (key) {
        case '@nam':
          title = text();
        case '@ART':
          artist = text();
        case 'aART':
          if (artist.isEmpty) artist = text();
        case '@alb':
          album = text();
        case '@gen':
          genre = text();
        case '@day':
          year = _yearOf(text());
        case 'trkn':
          if (v.length >= 4) track = (v[2] << 8) | v[3];
        case 'covr':
          if (v.isNotEmpty && cover == null) {
            cover = Uint8List.fromList(v);
            coverMime = kind == 14 ? 'image/png' : 'image/jpeg';
          }
      }
    }
    pos += len;
  }
  return LocalTags(title: title, artist: artist, album: album, genre: genre, year: year, track: track, durationSeconds: seconds, cover: cover, coverMime: coverMime);
}
