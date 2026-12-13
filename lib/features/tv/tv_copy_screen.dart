/// "Copy songs to this TV" on the phone: tells how much room the TV has, lets the person choose what goes, and hands the files to
/// the TV (see tv_copy.dart), so the TV can hold a party with no phone.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'cast_ports.dart' show CastLink;
import 'tv_copy.dart';
import 'tv_protocol.dart';

/// Room left on the TV after the copy, for the TV itself.
const tvCopyMargin = 500 * 1000 * 1000;

/// The sound fonts ticked at first: the two the party is sung with.
bool tvCopyFontWanted(String rel) {
  final name = rel.split('/').last.toLowerCase();
  return name.contains('platinum major') || name.contains('reyna se');
}

class TvCopyScreen extends StatefulWidget {
  const TvCopyScreen({super.key, required this.link, this.root = remoteTunesRoot, this.wait = const Duration(seconds: 8)});

  final CastLink link;

  /// The phone's RemoteTunes folder.
  final String root;
  final Duration wait;

  @override
  State<TvCopyScreen> createState() => _TvCopyScreenState();
}

enum _Step { asking, old, locked, choose, copying, done }

class _TvCopyScreenState extends State<TvCopyScreen> {
  var _step = _Step.asking;
  StreamSubscription<Map<String, Object?>>? _sub;
  Timer? _late;
  Map<String, int> _phone = const {}, _tv = const {};
  int? _free, _total;
  final _folders = <String>{...tvCopyFolders};
  final _fonts = <String>{};
  TvCopyServer? _server;
  CopyProgress? _progress;
  ({int ok, int failed, bool stopped})? _result;

  @override
  void initState() {
    super.initState();
    _sub = widget.link.messages.listen(_heard);
    unawaited(_lost());
    _ask();
  }

  Future<void> _lost() async {
    await widget.link.lost;
    if (!mounted || _step == _Step.done) return;
    await _server?.stop();
    setState(() {
      _result = (ok: _progress?.n ?? 0, failed: 0, stopped: true);
      _step = _Step.done;
    });
  }

  void _ask() {
    _late?.cancel();
    setState(() => _step = _Step.asking);
    widget.link.send(TvTo.spaceAsk);
    _late = Timer(widget.wait, () {
      if (mounted && _step == _Step.asking) setState(() => _step = _Step.old);
    });
  }

  void _heard(Map<String, Object?> m) {
    if (!mounted) return;
    switch (m['t']) {
      case TvFrom.space when _step == _Step.asking:
        _late?.cancel();
        final files = m['files'];
        final phone = filesUnder(widget.root, [...tvCopyFolders, tvCopySoundfonts]);
        setState(() {
          _free = m['free'] as int?;
          _total = m['total'] as int?;
          _tv = {
            if (files is List)
              for (final f in files)
                if (f is List && f.length == 2 && f[0] is String && f[1] is int) f[0] as String: f[1] as int,
          };
          _phone = phone;
          _fonts
            ..clear()
            ..addAll(phone.keys.where((k) => k.startsWith('$tvCopySoundfonts/') && tvCopyFontWanted(k)));
          _step = m['writable'] == true ? _Step.choose : _Step.locked;
        });
      case TvFrom.copying when _step == _Step.copying:
        setState(() => _progress = (done: m['done'] as int? ?? 0, total: m['total'] as int? ?? 0, file: m['file'] as String? ?? '', n: m['n'] as int? ?? 0, of: m['of'] as int? ?? 0));
      case TvFrom.copied when _step == _Step.copying:
        unawaited(_server?.stop());
        setState(() {
          _result = (ok: m['ok'] as int? ?? 0, failed: m['failed'] as int? ?? 0, stopped: m['stopped'] == true);
          _step = _Step.done;
        });
    }
  }

  List<({String rel, int size})> get _todo => toCopy(_phone, _tv, folders: _folders, fonts: _fonts);

  /// What is still to go in [folder] (or, for the fonts, in [rel]).
  int _left(bool Function(String rel) of) => toCopy(_phone, _tv, folders: {...tvCopyFolders}, fonts: _phone.keys.toSet()).where((f) => of(f.rel)).fold(0, (s, f) => s + f.size);

  Future<void> _copy() async {
    final todo = _todo;
    final server = TvCopyServer([for (final f in todo) '${widget.root}/${f.rel}']);
    _server = server;
    final port = await server.start();
    if (!mounted) return;
    setState(() {
      _progress = (done: 0, total: todo.fold(0, (s, f) => s + f.size), file: '', n: 0, of: todo.length);
      _step = _Step.copying;
    });
    widget.link.send(TvTo.copy, {
      'port': port,
      'key': server.key,
      'files': [
        for (var i = 0; i < todo.length; i++) [i, todo[i].rel, todo[i].size],
      ],
    });
  }

  Future<bool> _sureToStop() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Stop copying?'),
        content: const Text('What came so far stays on the TV. Copy again later to get the rest.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Go on')),
          FilledButton(key: const Key('tvc-stop-yes'), onPressed: () => Navigator.pop(c, true), child: const Text('Stop')),
        ],
      ),
    );
    if (yes == true) widget.link.send(TvTo.copyStop);
    return yes == true;
  }

  @override
  void dispose() {
    _late?.cancel();
    unawaited(_sub?.cancel());
    unawaited(_server?.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _step != _Step.copying,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        if (await _sureToStop() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text('Copy songs to ${widget.link.tv}')),
        body: SafeArea(child: _body(context)),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget say(String s, {Widget? then}) => Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(s, key: const Key('tvc-say'), style: text.bodyLarge, textAlign: TextAlign.center),
            if (then != null) ...[const SizedBox(height: 16), then],
          ]),
        );
    switch (_step) {
      case _Step.asking:
        return Center(child: say('Asking the TV how much room it has…', then: const CircularProgressIndicator()));
      case _Step.old:
        return Center(
          child: say('The TV did not answer. Update RemoteTunes on the TV, then try again.',
              then: FilledButton(key: const Key('tvc-again'), onPressed: _ask, child: const Text('Try again'))),
        );
      case _Step.locked:
        return Center(
          child: say(
            'The TV must allow RemoteTunes to keep files first. Tap the button: on the TV, turn on "Allow access to manage all files" '
            'for RemoteTunes, press Back, then tap Try again.',
            then: Wrap(spacing: 12, children: [
              FilledButton(key: const Key('tvc-access'), onPressed: () => widget.link.send(TvTo.access), child: const Text('Ask the TV')),
              OutlinedButton(key: const Key('tvc-again'), onPressed: _ask, child: const Text('Try again')),
            ]),
          ),
        );
      case _Step.choose:
        return _choose(context);
      case _Step.copying:
        final p = _progress!;
        return Center(
          child: say(
            'Copying ${p.n} of ${p.of} files\n${sizeText(p.done)} of ${sizeText(p.total)}\n${p.file.split('/').last}',
            then: Column(children: [
              LinearProgressIndicator(key: const Key('tvc-bar'), value: p.total == 0 ? null : p.done / p.total),
              const SizedBox(height: 8),
              const Text('Keep this phone on and near the Wi-Fi until it is done.'),
              const SizedBox(height: 16),
              OutlinedButton(key: const Key('tvc-stop'), onPressed: _sureToStop, child: const Text('Stop')),
            ]),
          ),
        );
      case _Step.done:
        final r = _result!;
        return Center(
          child: say(
            r.stopped
                ? 'Copying stopped: ${r.ok} files came. Copy again later to get the rest.'
                : r.failed == 0
                    ? 'Done: ${r.ok} files are on the TV. On the TV, start a party: it no longer needs this phone. This phone can still be the host\'s remote or a guest.'
                    : '${r.ok} files came, ${r.failed} did not. Copy again to get the rest.',
            then: FilledButton(key: const Key('tvc-close'), onPressed: () => Navigator.of(context).maybePop(), child: const Text('Close')),
          ),
        );
    }
  }

  Widget _choose(BuildContext context) {
    if (_phone.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No songs were found in the RemoteTunes folder of this phone.', key: Key('tvc-say'))));
    }
    final need = _todo.fold<int>(0, (s, f) => s + f.size);
    final free = _free;
    final fits = free == null || need + tvCopyMargin <= free;
    final fonts = _phone.keys.where((k) => k.startsWith('$tvCopySoundfonts/')).toList()..sort();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(
        free == null ? 'The TV did not say how much room it has.' : 'Free on the TV: ${sizeText(free)}${_total == null ? '' : ' of ${sizeText(_total!)}'}',
        key: const Key('tvc-free'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      const Text('What the TV has already is skipped. Choose what to copy:'),
      for (final f in tvCopyFolders)
        if (_phone.keys.any((k) => k.startsWith('$f/')))
          CheckboxListTile(
            key: Key('tvc-f-$f'),
            value: _folders.contains(f),
            title: Text(f),
            subtitle: Text(_leftText(_left((r) => r.startsWith('$f/')))),
            onChanged: (v) => setState(() => v == true ? _folders.add(f) : _folders.remove(f)),
          ),
      if (fonts.isNotEmpty) ...[
        const Divider(),
        const Text('Sound fonts (large: only the ones the party uses are ticked)'),
        for (final k in fonts)
          CheckboxListTile(
            key: Key('tvc-sf-${k.split('/').last}'),
            value: _fonts.contains(k),
            title: Text(k.split('/').last),
            subtitle: Text(_leftText(_left((r) => r == k))),
            onChanged: (v) => setState(() => v == true ? _fonts.add(k) : _fonts.remove(k)),
          ),
      ],
      const Divider(),
      Text(need == 0 ? 'Nothing to copy: the TV has it all.' : 'To copy: ${sizeText(need)}', key: const Key('tvc-need')),
      if (!fits) Text('That does not fit on the TV. Untick some folders.', key: const Key('tvc-full'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
      const SizedBox(height: 12),
      FilledButton(key: const Key('tvc-copy'), onPressed: need > 0 && fits ? _copy : null, child: const Text('Copy to the TV')),
    ]);
  }

  static String _leftText(int bytes) => bytes == 0 ? 'On the TV already' : '${sizeText(bytes)} to copy';
}
