import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:remote_tunes/features/tv/cast_ports.dart';
import 'package:remote_tunes/features/tv/tv_copy_screen.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';

class _Link implements CastLink {
  final sent = <String>[];
  void Function(String kind, Map<String, Object?> data)? onSend;
  final _messages = StreamController<Map<String, Object?>>.broadcast();
  final _lost = Completer<void>();
  void say(Map<String, Object?> m) => _messages.add(m);
  @override
  String get tv => 'Living room';
  @override
  void send(String kind, [Map<String, Object?> data = const {}]) {
    sent.add(kind);
    onSend?.call(kind, data);
  }
  @override
  Stream<Map<String, Object?>> get messages => _messages.stream;
  @override
  Stream<bool> get back => const Stream.empty();
  @override
  Future<void> get lost => _lost.future;
  @override
  bool get isLost => _lost.isCompleted;
  @override
  Future<void> release() async {}
}

void main() {
  late Directory tmp;
  late String root;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tmp = Directory.systemTemp.createTempSync('tvcopyscreen');
    root = tmp.path.replaceAll('\\', '/');
    for (final (rel, size) in [('DATA/a.dat', 1000), ('BGV/v.mp4', 2000), ('SF/Reyna SE.sf2', 300), ('SF/big.sf2', 400)]) {
      File('$root/$rel')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(List<int>.filled(size, 1));
    }
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<_Link> open(WidgetTester t) async {
    final link = _Link();
    await t.pumpWidget(MaterialApp(home: TvCopyScreen(link: link, root: root, wait: const Duration(seconds: 2))));
    expect(link.sent, [TvTo.spaceAsk]);
    return link;
  }

  testWidgets('shows the room on the TV, skips what it has, ticks only the party fonts', (t) async {
    final link = await open(t);
    link.say({
      't': TvFrom.space,
      'writable': true,
      'free': 5000000000,
      'total': 8000000000,
      'files': [
        ['DATA/a.dat', 1000],
      ],
    });
    await t.pump();
    expect(find.text('Free on the TV: 5.0 GB of 8.0 GB'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('tvc-f-DATA')), matching: find.text('On the TV already')), findsOneWidget);
    expect(t.widget<CheckboxListTile>(find.byKey(const Key('tvc-sf-Reyna SE.sf2'))).value, isTrue);
    expect(t.widget<CheckboxListTile>(find.byKey(const Key('tvc-sf-big.sf2'))).value, isFalse);
    // BGV and the one font.
    expect(find.text('To copy: 2 KB'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const Key('tvc-copy'))).onPressed, isNotNull);
  });

  testWidgets('the videos to copy can be chosen one by one or by folder, and the choice is kept for the TV', (t) async {
    for (final (rel, size) in [('BGV/Party/p1.mp4', 3000), ('BGV/Party/p2.mp4', 4000)]) {
      File('$root/$rel')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(List<int>.filled(size, 1));
    }
    final link = await open(t);
    link.say({'t': TvFrom.space, 'writable': true, 'free': 5000000000, 'total': 8000000000, 'files': const []});
    await t.pump();
    expect(find.text('To copy: 10 KB'), findsOneWidget, reason: 'all: 1 + 2 + 3 + 4 KB and the font');
    expect(find.text('3 of 3 videos'), findsOneWidget);
    await t.tap(find.byKey(const Key('tvc-pick-BGV')));
    await t.pumpAndSettle();
    // The Party folder at once, then one of its videos back.
    await t.tap(find.byKey(const Key('tvc-dir-BGV/Party')));
    await t.pump();
    await t.tap(find.byKey(const Key('tvc-file-BGV/Party/p2.mp4')));
    await t.pump();
    await t.tap(find.byKey(const Key('tvc-pick-done')));
    await t.pumpAndSettle();
    expect(find.text('2 of 3 videos'), findsOneWidget);
    expect(find.text('To copy: 7 KB'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('tvc-copy')));
    await t.pumpAndSettle();
    expect(t.widget<FilledButton>(find.byKey(const Key('tvc-copy'))).onPressed, isNotNull);
    await t.tap(find.byKey(const Key('tvc-copy')));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    final kept = await TvCopyChoice.read('Living room');
    expect(kept!.skip, {'BGV/Party/p1.mp4'}, reason: 'kept for this TV (and for new songs copied by themselves)');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a copy that does not fit cannot be started', (t) async {
    final link = await open(t);
    link.say({'t': TvFrom.space, 'writable': true, 'free': 1000, 'total': 8000, 'files': const []});
    await t.pump();
    await t.scrollUntilVisible(find.byKey(const Key('tvc-copy')), 200);
    expect(find.byKey(const Key('tvc-full')), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const Key('tvc-copy'))).onPressed, isNull);
  });

  testWidgets('a TV that may not keep files is asked to open its settings', (t) async {
    final link = await open(t);
    link.say({'t': TvFrom.space, 'writable': false, 'files': const []});
    await t.pump();
    await t.tap(find.byKey(const Key('tvc-access')));
    expect(link.sent.last, TvTo.access);
    await t.tap(find.byKey(const Key('tvc-again')));
    expect(link.sent.last, TvTo.spaceAsk);
  });

  testWidgets('an older TV that does not answer is told to be updated', (t) async {
    await open(t);
    await t.pump(const Duration(seconds: 3));
    expect(find.textContaining('Update RemoteTunes on the TV'), findsOneWidget);
  });

  group('new songs when the phone links again', () {
    Map<String, Object?> space(List<List<Object>> files) => {'t': TvFrom.space, 'writable': true, 'free': 5000000000, 'total': 8000000000, 'files': files};

    testWidgets('a TV never copied to is left alone', (t) async {
      final link = _Link();
      expect(await checkNewSongs(link, messenger: null, open: (_) {}, root: root), 'never copied');
      expect(link.sent, isEmpty);
    });

    testWidgets('a TV copied to before: what is new in the folders chosen then is offered, with a Copy button', (t) async {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      final messenger = t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger));
      await TvCopyChoice.save('Living room', folders: {'DATA', 'BGV'}, fonts: {'SF/Reyna SE.sf2'});
      final link = _Link();
      link.onSend = (kind, _) {
        if (kind == TvTo.spaceAsk) {
          scheduleMicrotask(() => link.say(space([
                ['DATA/a.dat', 1000],
                ['SF/Reyna SE.sf2', 300],
              ])));
        }
      };
      CastLink? opened;
      expect(await checkNewSongs(link, messenger: messenger, open: (l) => opened = l, root: root), 'asked');
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('1 new file for Living room (2 KB).'), findsOneWidget);
      await t.tap(find.text('Copy'));
      await t.pump();
      expect(opened, link);
    });

    testWidgets('set to copy by itself: they are sent at once, and it says when they came', (t) async {
      await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
      final messenger = t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger));
      await TvCopyChoice.save('Living room', folders: {'DATA'}, fonts: const {});
      await TvNewSongsMode.save(TvNewSongsMode.auto);
      final link = _Link();
      Map<String, Object?>? asked;
      link.onSend = (kind, data) {
        if (kind == TvTo.spaceAsk) scheduleMicrotask(() => link.say(space(const [])));
        if (kind == TvTo.copy) {
          asked = data;
          scheduleMicrotask(() => link.say({'t': TvFrom.copied, 'ok': 1, 'failed': 0}));
        }
      };
      final said = await t.runAsync(() => checkNewSongs(link, messenger: messenger, open: (_) {}, root: root));
      expect(said, 'copied');
      expect(asked?['files'], [
        [0, 'DATA/a.dat', 1000],
      ]);
      expect(TvNewSongsCopy.running, isFalse);
      // The bar saying it is copying goes first.
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      expect(find.text('1 new file is on Living room now.'), findsOneWidget);
    });

    testWidgets('set to not check: nothing is asked', (t) async {
      await TvCopyChoice.save('Living room', folders: {'DATA'}, fonts: const {});
      await TvNewSongsMode.save(TvNewSongsMode.off);
      final link = _Link();
      expect(await checkNewSongs(link, messenger: null, open: (_) {}, root: root), 'off');
      expect(link.sent, isEmpty);
    });
  });
}
