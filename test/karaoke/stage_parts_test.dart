import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/lyric_stage.dart';

void main() {
  test('the parts are kept as names and come back the same', () {
    final parts = StageParts.standard.toggled(StagePart.cover, true).toggled(StagePart.songs, false);
    final back = StageParts.decode(parts.encode(), StageParts.standard);
    expect(back.has(StagePart.cover), isTrue);
    expect(back.has(StagePart.songs), isFalse);
    expect(back.has(StagePart.transport), isTrue);
  });

  test('nothing saved gives the usual parts; unknown names are ignored', () {
    expect(StageParts.decode(null, StageParts.standardUpright).has(StagePart.cover), isTrue);
    expect(StageParts.standard.has(StagePart.cover), isFalse);
    expect(StageParts.decode('transport,bogus', StageParts.standard).on, {StagePart.transport});
  });
}
