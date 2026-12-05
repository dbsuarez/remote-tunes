import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/protocol/library_models.dart';
import 'package:remote_tunes/features/karaoke/stage_lyrics.dart';

void main() {
  test('timed words keep their times; untimed ones are spread over the song and say so', () {
    final timed = stageLinesOf(const RemoteLyrics(found: true, synced: '[00:01.00] One\n[00:05.00] Two'), 60);
    expect(timed.timed, isTrue);
    expect(timed.lines.map((l) => l.startMs), [1000, 5000]);
    final plain = stageLinesOf(const RemoteLyrics(found: true, plain: 'a\n\nb\nc\nd'), 40);
    expect(plain.timed, isFalse);
    expect(plain.lines.map((l) => l.startMs), [0, 10000, 20000, 30000]);
    expect(stageLinesOf(const RemoteLyrics(found: true, plain: 'a\nb'), 0).lines.map((l) => l.startMs), [0, 4000], reason: 'four seconds a line when the length is not known');
    expect(stageLinesOf(const RemoteLyrics(), 10).lines, isEmpty);
  });

  test('the clock takes a report and does not move back on the same one', () {
    final c = StageClock(period: const Duration(hours: 1));
    c.report(12, false);
    expect(c.position.value, 12000);
    c.report(12, false);
    expect(c.position.value, 12000);
    c.report(30, true);
    expect(c.position.value, 30000);
    c.dispose();
  });
}
