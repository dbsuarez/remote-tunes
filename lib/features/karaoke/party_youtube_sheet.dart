/// The host adds a YouTube song to the party: one of those sung before, one found with the key, or a pasted link. And where the
/// key is given.
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../youtube/youtube_search.dart';
import 'party_panels.dart' show partyPink, partyTheme;
import 'party_server.dart';
import 'party_youtube.dart';

/// The small picture of a video.
String ytPictureOf(String id) => 'https://i.ytimg.com/vi/$id/mqdefault.jpg';

Future<void> showPartyYoutube(BuildContext context, PartyYoutube youtube, {required void Function(PartySong song) onReserve}) => showDialog<void>(
      context: context,
      builder: (ctx) => Theme(data: partyTheme(ctx), child: Dialog.fullscreen(child: _Sheet(youtube: youtube, onReserve: onReserve))),
    );

class _Sheet extends StatefulWidget {
  const _Sheet({required this.youtube, required this.onReserve});

  final PartyYoutube youtube;
  final void Function(PartySong song) onReserve;

  @override
  State<_Sheet> createState() => _SheetState();
}

class _SheetState extends State<_Sheet> {
  final _words = TextEditingController();

  /// What was found (null: the songs of before are shown).
  List<PartySong>? _found;
  String? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.youtube.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _typed(String text) {
    setState(() {
      _found = null;
      _problem = null;
    });
    if (PartyYoutube.videoIn(text) != null) _go();
  }

  Future<void> _go() async {
    final text = _words.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final found = PartyYoutube.videoIn(text) != null ? [await widget.youtube.fromLink(text)] : await widget.youtube.find(text);
      if (mounted && text == _words.text.trim()) setState(() => _found = found);
    } on YtProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = _found ?? widget.youtube.saved(_words.text);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
          child: Row(children: [
            Expanded(
              child: TextField(
                key: const Key('py-words'),
                controller: _words,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(hintText: 'Search YouTube, or paste a link', prefixIcon: Icon(Icons.search_rounded), isDense: true),
                onChanged: _typed,
                onSubmitted: (_) => _go(),
              ),
            ),
            TextButton(key: const Key('py-go'), onPressed: _busy ? null : _go, child: const Text('SEARCH')),
            TextButton(key: const Key('py-close'), onPressed: () => Navigator.pop(context), child: const Text('CLOSE')),
          ]),
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_problem != null) Padding(padding: const EdgeInsets.all(12), child: Text(_problem!, key: const Key('py-problem'), style: const TextStyle(color: Color(0xFFFFC107)))),
        Expanded(
          child: songs.isEmpty
              ? Center(child: Text(_found != null ? 'Nothing found.' : 'The YouTube songs sung at your parties are kept here.', style: const TextStyle(color: Colors.white60)))
              : ListView.builder(
                  itemCount: songs.length,
                  itemBuilder: (_, i) {
                    final s = songs[i];
                    return ListTile(
                      key: ValueKey('py-${ytIdOf(s.path)}'),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(width: 96, height: 54, child: Image.network(ytPictureOf(ytIdOf(s.path)!), fit: BoxFit.cover, errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF2A2A32), child: Icon(Icons.smart_display_rounded)))),
                      ),
                      title: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.add_circle_rounded, color: partyPink),
                      onTap: () {
                        Navigator.pop(context);
                        widget.onReserve(s);
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Asks for the YouTube key, and tries it before it is kept.
Future<void> askYoutubeKey(BuildContext context) async {
  final prefs = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  await showDialog<void>(context: context, builder: (ctx) => Theme(data: partyTheme(ctx), child: _KeyDialog(prefs: prefs)));
}

class _KeyDialog extends StatefulWidget {
  const _KeyDialog({required this.prefs});

  final SharedPreferences prefs;

  @override
  State<_KeyDialog> createState() => _KeyDialogState();
}

class _KeyDialogState extends State<_KeyDialog> {
  late final _key = TextEditingController(text: widget.prefs.getString(ytKeyKey) ?? '');
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final key = _key.text.trim();
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      if (key.isNotEmpty) await YouTubeSearch(key).check();
      await widget.prefs.setString(ytKeyKey, key);
      PartyYoutube.key = key;
      if (mounted) Navigator.pop(context);
    } on YtProblem catch (e) {
      if (mounted) setState(() => _problem = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('YOUTUBE KEY'),
        scrollable: true,
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Free, from console.cloud.google.com: make a project, switch on "YouTube Data API v3", then Credentials > Create credentials > API key. Without one, pasted links still work.'),
            TextField(key: const Key('py-key'), controller: _key, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: 'API key', errorText: _problem, errorMaxLines: 4)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
          TextButton(key: const Key('py-key-save'), onPressed: _busy ? null : _save, child: Text(_busy ? 'TRYING IT…' : 'SAVE')),
        ],
      );
}
