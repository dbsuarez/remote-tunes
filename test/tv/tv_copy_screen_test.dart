import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/features/tv/cast_ports.dart';
import 'package:remote_tunes/features/tv/tv_copy_screen.dart';
import 'package:remote_tunes/features/tv/tv_protocol.dart';

class _Link implements CastLink {
  final sent = <String>[];
  final _messages = StreamController<Map<String, Object?>>.broadcast();
  final _lost = Completer<void>();
  void say(Map<String, Object?> m) => _messages.add(m);
  @override
  String get tv => 'Living room';
  @override
  void send(String kind, [Map<String, Object?> data = const {}]) => sent.add(kind);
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

  testWidgets('a copy that does not fit cannot be started', (t) async {
    final link = await open(t);
    link.say({'t': TvFrom.space, 'writable': true, 'free': 1000, 'total': 8000, 'files': const []});
    await t.pump();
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
}
