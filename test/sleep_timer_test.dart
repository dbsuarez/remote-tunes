import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/player/sleep_timer.dart';

void main() {
  test('off at first', () {
    final t = SleepTimerService(onFire: () async {});
    expect(t.secondsLeft, 0);
    expect(t.isRunning, isFalse);
    t.dispose();
  });

  test('counts down, pauses at the end and says so', () {
    fakeAsync((async) {
      var fired = 0;
      final seen = <int>[];
      final t = SleepTimerService(onFire: () async => fired++, now: async.getClock(DateTime(2026)).now);
      t.changes.listen(seen.add);
      t.set(const Duration(minutes: 1));
      async.flushMicrotasks();
      expect(t.isRunning, isTrue);
      expect(t.secondsLeft, 60);
      async.elapse(const Duration(seconds: 30));
      expect(t.secondsLeft, 30);
      async.elapse(const Duration(seconds: 31));
      async.flushMicrotasks();
      expect(fired, 1);
      expect(t.isRunning, isFalse);
      expect(seen, [60, 0]);
      t.dispose();
    });
  });

  test('setting it again restarts it; null or zero cancels it', () {
    fakeAsync((async) {
      var fired = 0;
      final t = SleepTimerService(onFire: () async => fired++, now: async.getClock(DateTime(2026)).now);
      t.set(const Duration(minutes: 1));
      async.elapse(const Duration(seconds: 50));
      t.set(const Duration(minutes: 1));
      async.elapse(const Duration(seconds: 50));
      expect(fired, 0, reason: 'restarted, so not yet');
      t.set(null);
      async.elapse(const Duration(minutes: 5));
      expect(fired, 0);
      expect(t.secondsLeft, 0);
      t.set(Duration.zero);
      expect(t.isRunning, isFalse);
      t.dispose();
    });
  });

  test('a failing pause does not break it', () {
    fakeAsync((async) {
      final t = SleepTimerService(onFire: () async => throw StateError('x'), now: async.getClock(DateTime(2026)).now);
      t.set(const Duration(seconds: 1));
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(t.isRunning, isFalse);
      t.dispose();
    });
  });

  group('fading out', () {
    test('the music gets softer over the last 30 seconds, pauses, then the volume comes back for next time', () {
      fakeAsync((async) {
        final steps = <double>[];
        var fired = 0;
        double? atFire;
        final t = SleepTimerService(
          onFire: () async {
            fired++;
            atFire = steps.isEmpty ? null : steps.last;
          },
          fade: (f) async => steps.add(f),
          fadeOn: () => true,
          now: async.getClock(DateTime(2026)).now,
        );
        t.set(const Duration(minutes: 2));
        async.elapse(const Duration(seconds: 89));
        expect(steps, isEmpty, reason: 'not before the last 30 seconds');
        async.elapse(const Duration(seconds: 16));
        expect(steps.last, closeTo(0.5, 0.05), reason: 'half way down 15 s before the end');
        for (var i = 1; i < steps.length; i++) {
          expect(steps[i], lessThan(steps[i - 1]));
        }
        async.elapse(const Duration(seconds: 16));
        async.flushMicrotasks();
        expect(fired, 1);
        expect(atFire, lessThan(0.1), reason: 'almost silent when it pauses');
        expect(steps.last, 1, reason: 'the volume is given back after the pause');
        t.dispose();
      });
    });

    test('cancelled while fading, the volume comes back at once', () {
      fakeAsync((async) {
        final steps = <double>[];
        final t = SleepTimerService(onFire: () async {}, fade: (f) async => steps.add(f), fadeOn: () => true, now: async.getClock(DateTime(2026)).now);
        t.set(const Duration(minutes: 1));
        async.elapse(const Duration(seconds: 45));
        expect(steps.last, lessThan(1));
        t.set(null);
        async.flushMicrotasks();
        expect(steps.last, 1);
        final n = steps.length;
        async.elapse(const Duration(seconds: 30));
        expect(steps.length, n, reason: 'no more steps');
        t.dispose();
      });
    });

    test('no fade with the setting off, nor when the last song is played to its end', () {
      fakeAsync((async) {
        final steps = <double>[];
        var on = false;
        final t = SleepTimerService(
          onFire: () async {},
          afterSong: (done) async => true,
          fade: (f) async => steps.add(f),
          fadeOn: () => on,
          now: async.getClock(DateTime(2026)).now,
        );
        t.set(const Duration(minutes: 1));
        async.elapse(const Duration(seconds: 61));
        expect(steps, isEmpty);
        on = true;
        t.set(const Duration(minutes: 1), finishSong: true);
        async.elapse(const Duration(seconds: 61));
        expect(steps, isEmpty);
        t.dispose();
      });
    });

    test('a timer shorter than the fade fades over all of it', () {
      fakeAsync((async) {
        final steps = <double>[];
        final t = SleepTimerService(onFire: () async {}, fade: (f) async => steps.add(f), fadeOn: () => true, now: async.getClock(DateTime(2026)).now);
        t.set(const Duration(seconds: 10));
        async.elapse(const Duration(seconds: 5));
        expect(steps.last, closeTo(0.5, 0.1));
        async.elapse(const Duration(seconds: 6));
        async.flushMicrotasks();
        expect(steps.last, 1);
        t.dispose();
      });
    });
  });
}
