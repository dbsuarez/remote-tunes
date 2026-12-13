/// The screens for getting sounds from the web: the Freesound search, and the list of credits.
library;

import '../../core/widgets/empty_state.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'freesound.dart';
import '../../core/plain_error.dart';

/// What getting sounds from the web needs from the phone.
class AmbienceOnline {
  const AmbienceOnline({
    required this.search,
    required this.fetch,
    required this.key,
    required this.setKey,
    required this.play,
    required this.stop,
    required this.open,
  });

  final Future<FoundPage> Function(String key, String words, {int page, bool long}) search;

  /// Downloads a sound to a file for [take] to copy, then removes that file.
  final Future<void> Function(FoundSound sound, Future<void> Function(String path) take) fetch;

  /// The owner's Freesound key, kept on this phone only; empty if none.
  final Future<String> Function() key;
  final Future<void> Function(String key) setKey;

  /// Plays a preview; done when it ends or is stopped.
  final Future<void> Function(Uri preview) play;
  final Future<void> Function() stop;

  /// Opens a page in the browser; false if nothing could.
  final Future<bool> Function(Uri page) open;
}

String _length(double seconds) {
  final s = seconds.round();
  return s < 60 ? '$s s' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Search Freesound, listen, and use a sound.
class FreesoundScreen extends StatefulWidget {
  const FreesoundScreen({super.key, required this.online, required this.onUse, this.words = '', this.target});

  final AmbienceOnline online;

  /// What to look for at first.
  final String words;

  /// The name of the sound a file is wanted for; null makes a new sound.
  final String? target;

  /// Takes the chosen sound; true closes this screen.
  final Future<bool> Function(BuildContext context, FoundSound sound) onUse;

  @override
  State<FreesoundScreen> createState() => _FreesoundScreenState();
}

class _FreesoundScreenState extends State<FreesoundScreen> {
  late final _words = TextEditingController(text: widget.words);
  final _keyField = TextEditingController();

  /// Null while being read.
  String? _key;
  bool _askingKey = false;
  bool _long = true;
  final List<FoundSound> _found = [];
  bool _more = false, _busy = false;
  int _page = 1, _asked = 0;
  String? _note;
  int? _playing, _taking;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    var key = '';
    try {
      key = await widget.online.key();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _key = key;
      _askingKey = key.isEmpty;
    });
    if (key.isNotEmpty && widget.words.isNotEmpty) await _search();
  }

  @override
  void dispose() {
    if (_playing != null) unawaited(widget.online.stop());
    _words.dispose();
    _keyField.dispose();
    super.dispose();
  }

  Future<void> _search({bool next = false}) async {
    final words = _words.text.trim();
    if (words.isEmpty || (_key?.isEmpty ?? true)) return;
    final asked = ++_asked;
    final page = next ? _page + 1 : 1;
    setState(() {
      _busy = true;
      _note = null;
      if (!next) {
        _found.clear();
        _more = false;
      }
    });
    try {
      final got = await widget.online.search(_key!, words, page: page, long: _long);
      if (!mounted || asked != _asked) return;
      setState(() {
        _busy = false;
        _page = page;
        _found.addAll(got.sounds);
        _more = got.more;
        if (_found.isEmpty) _note = 'Nothing found. Try another word${_long ? ', or allow short sounds' : ''}.';
      });
    } catch (e) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _busy = false;
        _note = '$e';
        if (e is FreesoundException && e.badKey) _askingKey = true;
      });
    }
  }

  Future<void> _saveKey() async {
    final key = _keyField.text.trim();
    if (key.isEmpty) return;
    await widget.online.setKey(key);
    if (!mounted) return;
    setState(() {
      _key = key;
      _askingKey = false;
      _note = null;
    });
    await _search();
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 6)));

  Future<void> _open(Uri page) async {
    var opened = false;
    try {
      opened = await widget.online.open(page);
    } catch (_) {}
    if (!opened && mounted) _say("Couldn't open the browser. The page is $page");
  }

  Future<void> _listen(FoundSound s) async {
    if (_playing == s.id) {
      setState(() => _playing = null);
      await widget.online.stop();
      return;
    }
    setState(() => _playing = s.id);
    try {
      await widget.online.play(s.preview);
    } catch (_) {
      if (mounted && _playing == s.id) _say("Couldn't play that one.");
    }
    if (mounted && _playing == s.id) setState(() => _playing = null);
  }

  Future<void> _use(FoundSound s) async {
    if (_taking != null) return;
    if (_playing != null) {
      setState(() => _playing = null);
      unawaited(widget.online.stop());
    }
    setState(() => _taking = s.id);
    var done = false;
    try {
      done = await widget.onUse(context, s);
    } catch (e) {
      if (mounted) _say(plainMessage(e));
    }
    if (!mounted) return;
    setState(() => _taking = null);
    if (done) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.target == null ? 'Find a sound' : 'A sound for ${widget.target}',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (!_askingKey && _key != null)
            IconButton(
              key: const Key('amb-fs-change-key'),
              tooltip: 'Change the Freesound key',
              icon: const Icon(Icons.key_rounded),
              onPressed: () => setState(() {
                _keyField.text = _key!;
                _askingKey = true;
              }),
            ),
        ],
      ),
      body: SafeArea(
        child: _key == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(child: _askingKey ? _keyForm(theme) : _results(theme)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: OutlinedButton.icon(
                      key: const Key('amb-fs-pixabay'),
                      icon: const Icon(Icons.open_in_browser_rounded),
                      label: const Text('Search Pixabay in the browser'),
                      onPressed: () => _open(pixabaySearch(_words.text)),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _keyForm(ThemeData theme) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Searching Freesound needs your own free key', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('1. Open the page below and sign in (or make a free account).\n'
              '2. Ask for a key: any name and description will do.\n'
              '3. Copy the long "Client secret / API key" and paste it here.\n\n'
              'The key stays on this phone and is not put in backups.'),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_note!, key: const Key('amb-fs-note'), style: TextStyle(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('amb-fs-get-key'),
            icon: const Icon(Icons.open_in_browser_rounded),
            label: const Text('Get a free key'),
            onPressed: () => _open(freesoundKeyPage),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('amb-fs-key'),
            controller: _keyField,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Freesound API key', border: OutlineInputBorder()),
            onSubmitted: (_) => _saveKey(),
          ),
          const SizedBox(height: 12),
          FilledButton(key: const Key('amb-fs-save-key'), onPressed: _saveKey, child: const Text('Save the key')),
        ],
      );

  Widget _results(ThemeData theme) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextField(
              key: const Key('amb-fs-words'),
              controller: _words,
              autofocus: widget.words.isEmpty,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search Freesound (rain, ocean...)',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: IconButton(
                  key: const Key('amb-fs-search'),
                  tooltip: 'Search',
                  icon: const Icon(Icons.search_rounded),
                  onPressed: _search,
                ),
              ),
              onSubmitted: (_) => _search(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilterChip(
                key: const Key('amb-fs-long'),
                label: const Text('10 seconds or longer'),
                selected: _long,
                onSelected: (v) {
                  setState(() => _long = v);
                  _search();
                },
              ),
            ),
          ),
          Expanded(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                for (final s in _found)
                  ListTile(
                    key: ValueKey('amb-fs-${s.id}'),
                    leading: IconButton.filledTonal(
                      key: ValueKey('amb-fs-play-${s.id}'),
                      tooltip: _playing == s.id ? 'Stop' : 'Listen to ${s.name}',
                      icon: Icon(_playing == s.id ? Icons.stop_rounded : Icons.play_arrow_rounded),
                      onPressed: () => _listen(s),
                    ),
                    title: Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${s.by} · ${_length(s.seconds)} · ${s.license}'),
                    trailing: _taking == s.id
                        ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 3))
                        : TextButton(
                            key: ValueKey('amb-fs-use-${s.id}'),
                            onPressed: _taking == null ? () => _use(s) : null,
                            child: const Text('Use'),
                          ),
                  ),
                if (_busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                if (_note != null)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_note!, key: const Key('amb-fs-note'), textAlign: TextAlign.center),
                  ),
                if (_more && !_busy)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Center(
                      child: TextButton(
                          key: const Key('amb-fs-more'), onPressed: () => _search(next: true), child: const Text('More')),
                    ),
                  ),
                if (_found.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text(
                        "What is saved is Freesound's MP3 copy. Its credit is kept with the sound. CC BY-NC sounds are not for "
                        'commercial use.',
                        style: theme.textTheme.bodySmall),
                  ),
              ],
            ),
          ),
        ],
      );
}

/// Who made the sounds that carry a credit.
class AmbienceCreditsScreen extends StatelessWidget {
  const AmbienceCreditsScreen({super.key, required this.credits});

  final List<({String sound, String credit})> credits;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Sound credits'),
          actions: [
            if (credits.isNotEmpty)
              IconButton(
                key: const Key('amb-credits-copy'),
                tooltip: 'Copy all',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: [for (final c in credits) '${c.sound}: ${c.credit}'].join('\n')));
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copied.')));
                },
              ),
          ],
        ),
        body: SafeArea(
          child: credits.isEmpty
              ? const Center(
                  child: EmptyStateAnimation(
                    message: 'No credits yet. A sound from Freesound gets one by itself; for others, hold the sound and tap Credit.',
                  ),
                )
              : ListView(
                  children: [
                    for (final c in credits) ListTile(title: Text(c.sound), subtitle: SelectableText(c.credit)),
                  ],
                ),
        ),
      );
}
