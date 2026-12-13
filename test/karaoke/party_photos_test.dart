import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:remote_tunes/features/karaoke/party_photos.dart';
import 'package:remote_tunes/features/karaoke/party_rules.dart';
import 'package:remote_tunes/features/karaoke/karaoke_reservations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A plain picture of one colour, as a camera gives it.
Uint8List picture(int r, int g, int b, {int width = 320, int height = 240}) {
  final p = img.Image(width: width, height: height);
  img.fill(p, color: img.ColorRgb8(r, g, b));
  return img.encodeJpg(p, quality: 95);
}

void main() {
  test('the pictures are spread over the singing, never at its very ends', () {
    expect(shotTimes(10000, 60000), [20000, 30000, 40000, 50000]);
    expect(shotTimes(0, 5000), [1000, 2000, 3000, 4000]);
    // Words that end before they start: a picture a second.
    expect(shotTimes(5000, 5000), [6000, 7000, 8000, 9000]);
  });

  test('a kept collage is named by when, who and what, with nothing a file name cannot hold', () {
    final at = DateTime(2026, 12, 13, 21, 5, 9);
    expect(collageName(at, 'Ana', 'Waterloo'), '2026-12-13 21-05-09 Ana - Waterloo.jpg');
    expect(collageName(at, null, 'AC/DC: "Thunder"?'), '2026-12-13 21-05-09 ACDC Thunder.jpg');
    expect(collageName(at, ' ', ''), '2026-12-13 21-05-09.jpg');
    expect(collageName(at, 'Ana', 'x' * 200).length, lessThan(110));
  });

  group('the collage', () {
    test('4 pictures go 2 by 2, each in its place, mirrored when the front camera took them', () {
      final shots = [
        (jpg: picture(255, 0, 0), front: false),
        (jpg: picture(0, 255, 0), front: true),
        (jpg: picture(0, 0, 255), front: false),
        (jpg: picture(255, 255, 0), front: false),
      ];
      final out = img.decodeJpg(collageOf(shots, cellWidth: 200)!)!;
      // 2 pictures of 200 x 150 a row, with 8 between and around them.
      expect(out.width, 2 * 200 + 3 * 8);
      expect(out.height, 2 * 150 + 3 * 8);
      img.Pixel at(int col, int row) => out.getPixel(8 + col * 208 + 100, 8 + row * 158 + 75);
      expect(at(0, 0).r, greaterThan(200));
      expect(at(1, 0).g, greaterThan(200));
      expect(at(0, 1).b, greaterThan(200));
      expect([at(1, 1).r, at(1, 1).g], everyElement(greaterThan(200)));
    });

    test('2 pictures go side by side; fewer, or ones that cannot be read, make none', () {
      final two = img.decodeJpg(collageOf([(jpg: picture(255, 0, 0), front: false), (jpg: picture(0, 0, 255), front: false)], cellWidth: 200)!)!;
      expect([two.width, two.height], [2 * 200 + 3 * 8, 150 + 2 * 8]);
      expect(collageOf([(jpg: picture(255, 0, 0), front: false)]), isNull);
      expect(collageOf([(jpg: picture(255, 0, 0), front: false), (jpg: Uint8List.fromList([1, 2, 3]), front: false)]), isNull);
    });

    test('a tall picture is cut to fill its place, from the middle', () {
      final tall = img.decodeJpg(collageOf([(jpg: picture(9, 9, 9, width: 240, height: 640), front: false), (jpg: picture(9, 9, 9), front: false)], cellWidth: 200)!)!;
      expect([tall.width, tall.height], [424, 166]);
    });
  });

  group('the photographer', () {
    late Directory folder;
    late int taken;
    late PartyPhotographer photos;
    var released = 0;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('party photos');
      taken = 0;
      released = 0;
      photos = PartyPhotographer(
        shoot: () async {
          taken++;
          return (jpg: picture(40 * taken, 0, 0), front: true);
        },
        release: () async => released++,
        folder: '${folder.path}${Platform.pathSeparator}Party photos',
        now: () => DateTime(2026, 12, 13, 21, 5, 9),
      );
    });
    tearDown(() => folder.deleteSync(recursive: true));

    test('takes 4 pictures as the song plays, one when each is due, and makes the collage at the end', () async {
      photos.begin(10000, 60000);
      for (var ms = 0; ms <= 70000; ms += 1000) {
        await photos.tick(ms);
      }
      expect(taken, 4);
      expect(photos.taken, 4);
      final jpg = await photos.end(keep: false, singer: 'Ana', title: 'Waterloo');
      expect(jpg, isNotNull);
      expect(released, 1, reason: 'the camera is let go');
      expect(Directory(photos.folder).existsSync(), isFalse, reason: 'not kept');
      expect(photos.taken, 0);
    });

    test('kept, the collage is saved in its folder', () async {
      photos.begin(0, 5000);
      for (var ms = 0; ms <= 5000; ms += 500) {
        await photos.tick(ms);
      }
      await photos.end(keep: true, singer: 'Ana', title: 'Waterloo');
      final kept = Directory(photos.folder).listSync().map((f) => f.path.split(Platform.pathSeparator).last);
      expect(kept, ['2026-12-13 21-05-09 Ana - Waterloo.jpg']);
    });

    test('a song stopped early (under 2 pictures) has no collage, and nothing is taken before a song begins or after it is stopped', () async {
      await photos.tick(99999);
      expect(taken, 0);
      photos.begin(10000, 60000);
      await photos.tick(25000);
      expect(taken, 1);
      expect(await photos.end(keep: true, title: 'Waterloo'), isNull);
      expect(Directory(photos.folder).existsSync(), isFalse);
      photos.begin(10000, 60000);
      photos.stop();
      await photos.tick(99999);
      expect(taken, 1);
    });
  });

  test('both settings are off at first, and kept', () async {
    SharedPreferences.setMockInitialValues({});
    final rules = PartyRules(reservations: KaraokeReservations());
    expect([rules.photos, rules.keepPhotos], [false, false]);
    rules
      ..photos = true
      ..keepPhotos = true;
    await rules.save();
    final again = PartyRules(reservations: KaraokeReservations());
    await again.load();
    expect([again.photos, again.keepPhotos], [true, true]);
  });
}
