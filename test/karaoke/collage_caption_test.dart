import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:remote_tunes/features/karaoke/collage_caption.dart';
import 'package:remote_tunes/features/karaoke/party_photos.dart';

import 'party_photos_test.dart' show picture;

void main() {
  // To look at a sample with the real font: COLLAGE_SAMPLE=<file.jpg> and ROBOTO=<the Flutter SDK's material_fonts folder>.
  setUpAll(() async {
    final roboto = Platform.environment['ROBOTO'];
    if (roboto == null) return;
    final loader = FontLoader('Roboto');
    for (final w in ['regular', 'medium', 'bold', 'black']) {
      final f = File('$roboto/roboto-$w.ttf');
      if (f.existsSync()) loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await loader.load();
  });

  Uint8List collage() => collageOf([
        (jpg: picture(200, 60, 120), front: true),
        (jpg: picture(40, 140, 200), front: true),
        (jpg: picture(240, 180, 40), front: false),
        (jpg: picture(90, 200, 120), front: false),
      ])!;

  test('the date reads as people write it', () {
    expect(collageDate(DateTime(2026, 12, 14, 20, 5)), '14 Dec 2026 · 8:05 PM');
    expect(collageDate(DateTime(2026, 1, 2, 0, 30)), '2 Jan 2026 · 12:30 AM');
  });

  testWidgets('the text goes in a strip under the pictures, which are not covered', (tester) async {
    final jpg = collage();
    final before = img.decodeJpg(jpg)!;
    final out = (await tester.runAsync(() => captionCollage(jpg, (song: 'Bohemian Rhapsody', singer: 'Ana & Ben', at: DateTime(2026, 12, 14, 20, 5), app: 'RemoteTunes'))))!;
    final after = img.decodeJpg(out)!;
    expect(after.width, before.width);
    expect(after.height, greaterThan(before.height + 60), reason: 'a strip is added below');
    // The pictures are untouched (a pixel in the first one is still its colour, give or take the JPEG).
    final p = after.getPixel(100, 100);
    final q = before.getPixel(100, 100);
    expect((p.r - q.r).abs() + (p.g - q.g).abs() + (p.b - q.b).abs(), lessThan(40));
    final sample = Platform.environment['COLLAGE_SAMPLE'];
    if (sample != null) File(sample).writeAsBytesSync(out);
  });

  testWidgets('with every line off there is no strip', (tester) async {
    final jpg = collage();
    final out = (await tester.runAsync(() => captionCollage(jpg, (song: null, singer: null, at: null, app: null))))!;
    expect(out, same(jpg));
  });

  test('the photographer puts the text on before the collage is kept', () async {
    final dir = await Directory.systemTemp.createTemp('caption_keep');
    addTearDown(() => dir.delete(recursive: true));
    final p = PartyPhotographer(shoot: () async => (jpg: picture(200, 60, 120), front: true), release: () async {}, folder: dir.path)..begin(0, 5000);
    for (var ms = 0; ms <= 5000; ms += 500) {
      await p.tick(ms);
    }
    final marked = Uint8List.fromList([1, 2, 3]);
    final jpg = await p.end(keep: true, title: 'Song', caption: (_) async => marked);
    expect(jpg, marked);
    expect(dir.listSync().whereType<File>().single.readAsBytesSync(), marked);
    // A caption that fails leaves the collage without text.
    p.begin(0, 5000);
    for (var ms = 0; ms <= 5000; ms += 500) {
      await p.tick(ms);
    }
    final plain = await p.end(keep: false, title: 'Song', caption: (_) async => throw StateError('no'));
    expect(img.decodeJpg(plain!), isNotNull);
  });
}
