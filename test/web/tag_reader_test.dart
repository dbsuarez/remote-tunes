import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/web/studio/tag_reader.dart';

ReadBytes over(Uint8List file) => (s, e) async => file.sublist(s.clamp(0, file.length), e.clamp(0, file.length));

Uint8List bytes(List<int> l) => Uint8List.fromList(l);
List<int> be32(int n) => [(n >> 24) & 255, (n >> 16) & 255, (n >> 8) & 255, n & 255];
List<int> le32(int n) => [n & 255, (n >> 8) & 255, (n >> 16) & 255, (n >> 24) & 255];
List<int> synch(int n) => [(n >> 21) & 127, (n >> 14) & 127, (n >> 7) & 127, n & 127];
List<int> ascii(String s) => s.codeUnits;

const jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4];

List<int> textFrame(String id, String text, {int enc = 3}) {
  final body = [enc, ...(enc == 3 ? utf8.encode(text) : text.codeUnits)];
  return [...ascii(id), ...be32(body.length), 0, 0, ...body];
}

/// An MP3: an ID3v2.3 tag, then a CBR frame header at 128 kbit/s, 44.1 kHz.
Uint8List mp3({bool withCover = true, int audioBytes = 16000}) {
  final frames = [
    ...textFrame('TIT2', 'Roads'),
    ...textFrame('TPE1', 'Portishead'),
    ...textFrame('TALB', 'Dummy'),
    ...textFrame('TRCK', '3/11'),
    ...textFrame('TYER', '1994'),
    ...textFrame('TCON', '(13)Trip Hop'),
    if (withCover) ...() {
      final body = [0, ...ascii('image/jpeg'), 0, 3, 0, ...jpeg];
      return [...ascii('APIC'), ...be32(body.length), 0, 0, ...body];
    }(),
  ];
  return bytes([
    ...ascii('ID3'), 3, 0, 0, ...synch(frames.length),
    ...frames,
    // MPEG1 Layer 3, 128 kbit/s, 44100 Hz, stereo.
    0xFF, 0xFB, 0x90, 0x00,
    ...List.filled(audioBytes, 0),
  ]);
}

Uint8List flac() {
  final info = [...List.filled(10, 0), (44100 >> 12) & 255, (44100 >> 4) & 255, ((44100 & 15) << 4), 0, 0x00, 0x2A, 0xB1, 0x80, ...List.filled(18, 0)];
  // total samples = 44100 * 180 = 7,938,000 in 36 bits at bytes 13..17.
  final total = 44100 * 180;
  info[13] = (info[13] & 0xF0) | ((total >> 32) & 15);
  info[14] = (total >> 24) & 255;
  info[15] = (total >> 16) & 255;
  info[16] = (total >> 8) & 255;
  info[17] = total & 255;
  final streaminfo = info.sublist(0, 34);
  List<int> comment(String kv) => [...le32(kv.length), ...utf8.encode(kv)];
  final vendor = utf8.encode('test');
  final vorbis = [
    ...le32(vendor.length), ...vendor,
    ...le32(5),
    ...comment('TITLE=Song'),
    ...comment('ARTIST=Band'),
    ...comment('ALBUM=Record'),
    ...comment('TRACKNUMBER=7'),
    ...comment('DATE=2001-05-02'),
  ];
  final picture = [...be32(3), ...be32(10), ...ascii('image/jpeg'), ...be32(0), ...be32(0), ...be32(0), ...be32(0), ...be32(0), ...be32(jpeg.length), ...jpeg];
  List<int> block(int type, List<int> d, {bool last = false}) => [(last ? 0x80 : 0) | type, (d.length >> 16) & 255, (d.length >> 8) & 255, d.length & 255, ...d];
  return bytes([...ascii('fLaC'), ...block(0, streaminfo), ...block(4, vorbis), ...block(6, picture, last: true), ...List.filled(100, 0)]);
}

List<int> box(String type, List<int> content) => [...be32(8 + content.length), ...ascii(type), ...content];
List<int> dataBox(int kind, List<int> value) => box('data', [0, 0, 0, kind, 0, 0, 0, 0, ...value]);
List<int> item(List<int> name, List<int> data) => [...be32(8 + data.length), ...name, ...data];

Uint8List m4a() {
  const copy = 0xA9;
  final ilst = box('ilst', [
    ...item([copy, 110, 97, 109], dataBox(1, utf8.encode('Aria'))),
    ...item([copy, 65, 82, 84], dataBox(1, utf8.encode('Singer'))),
    ...item([copy, 97, 108, 98], dataBox(1, utf8.encode('Opera'))),
    ...item([copy, 100, 97, 121], dataBox(1, utf8.encode('1999-01-01'))),
    ...item(ascii('trkn'), dataBox(0, [0, 0, 0, 4, 0, 9, 0, 0])),
    ...item(ascii('covr'), dataBox(13, jpeg)),
  ]);
  final meta = box('meta', [0, 0, 0, 0, ...ilst]);
  // mvhd version 0: ctime, mtime, timescale 1000, duration 215000 (215 s).
  final mvhd = box('mvhd', [0, 0, 0, 0, ...be32(0), ...be32(0), ...be32(1000), ...be32(215000), ...List.filled(80, 0)]);
  final moov = box('moov', [...mvhd, ...box('udta', meta)]);
  return bytes([...box('ftyp', ascii('M4A \u0000\u0000\u0000\u0000')), ...box('mdat', List.filled(500, 0)), ...moov]);
}

void main() {
  group('reading tags in the browser', () {
    test('an MP3: the ID3 tag, the cover and the length from the bit rate', () async {
      final f = mp3();
      final t = await readLocalTags(over(f), f.length, 'mp3');
      expect([t.title, t.artist, t.album, t.track, t.year, t.genre], ['Roads', 'Portishead', 'Dummy', 3, 1994, 'Trip Hop']);
      expect(t.cover, bytes(jpeg));
      expect(t.coverMime, 'image/jpeg');
      // 16000 bytes at 128 kbit/s is exactly one second.
      expect(t.durationSeconds, 1);
    });

    test('an MP3 with no tag still gets a length, and no cover', () async {
      final f = bytes([0xFF, 0xFB, 0x90, 0x00, ...List.filled(160000, 0)]);
      final t = await readLocalTags(over(f), f.length, 'mp3');
      expect(t.title, '');
      expect(t.cover, isNull);
      expect(t.durationSeconds, closeTo(10, 1));
    });

    test('UTF-16 text in an ID3 frame', () async {
      final text = 'Café';
      final body = [1, 0xFF, 0xFE, for (final u in text.codeUnits) ...[u & 255, u >> 8]];
      final frame = [...ascii('TIT2'), ...be32(body.length), 0, 0, ...body];
      final f = bytes([...ascii('ID3'), 3, 0, 0, ...synch(frame.length), ...frame]);
      expect((await readLocalTags(over(f), f.length, 'mp3')).title, 'Café');
    });

    test('a FLAC: Vorbis comments, the picture and the length', () async {
      final f = flac();
      final t = await readLocalTags(over(f), f.length, 'flac');
      expect([t.title, t.artist, t.album, t.track, t.year], ['Song', 'Band', 'Record', 7, 2001]);
      expect(t.cover, bytes(jpeg));
      expect(t.durationSeconds, 180);
    });

    test('an M4A: the iTunes tags, the cover and the length', () async {
      final f = m4a();
      final t = await readLocalTags(over(f), f.length, 'm4a');
      expect([t.title, t.artist, t.album, t.track, t.year], ['Aria', 'Singer', 'Opera', 4, 1999]);
      expect(t.cover, bytes(jpeg));
      expect(t.durationSeconds, 215);
    });

    test('a file it does not understand, or a broken one, gives empty tags and never throws', () async {
      for (final ext in ['mp3', 'flac', 'm4a', 'ogg', 'wav']) {
        final junk = bytes(List.generate(300, (i) => (i * 37) & 255));
        final t = await readLocalTags(over(junk), junk.length, ext);
        expect(t.title, '', reason: ext);
        final cut = mp3().sublist(0, 30);
        await readLocalTags(over(cut), cut.length, ext);
      }
      final bad = await readLocalTags((s, e) async => throw StateError('no'), 10, 'mp3');
      expect(bad.title, '');
    });

    test('it reads only the parts it needs, not the whole file', () async {
      final f = m4a();
      var read = 0;
      await readLocalTags((s, e) async {
        final out = f.sublist(s.clamp(0, f.length), e.clamp(0, f.length));
        read += out.length;
        return out;
      }, f.length, 'm4a');
      expect(read, lessThan(f.length), reason: 'the 500 bytes of audio were skipped');
    });
  });
}
