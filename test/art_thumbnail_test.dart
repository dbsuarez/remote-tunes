import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:remote_tunes/features/player/server/art_thumbnail.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("the phone's own decoder makes the same small JPEG", () async {
    final big = Uint8List.fromList(img.encodePng(img.Image(width: 800, height: 400)..clear(img.ColorRgb8(200, 40, 40))));
    final out = await nativeThumbnail(big, size: 256);
    final small = img.decodeJpg(out!)!;
    expect((small.width, small.height), (256, 128));
    expect(small.getPixel(10, 10).r, greaterThan(180));
    expect(small.getPixel(10, 10).b, lessThan(80));
  });

  test('what is not a picture gives no cover', () async {
    expect(await nativeThumbnail(Uint8List.fromList(List.filled(64, 7))), isNull);
  });
}
