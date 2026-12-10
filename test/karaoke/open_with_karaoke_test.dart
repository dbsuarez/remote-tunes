import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/karaoke/karaoke_library.dart';

void main() {
  test('files opened from another app: karaoke songs go to Karaoke, music stays in the player', () {
    for (final f in ['/cache/opened/Song.kar', '/cache/opened/Song.MID', '/cache/opened/a.midi']) {
      expect(isKaraokeFile(f), isTrue, reason: f);
    }
    for (final f in ['/cache/opened/Song.mp3', '/cache/opened/Song.flac', '/cache/opened/Song']) {
      expect(isKaraokeFile(f), isFalse, reason: f);
    }
  });
}
