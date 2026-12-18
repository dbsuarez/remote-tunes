/// Karaoke settings > Party sounds: the drum roll under the spinning digits and the sound after the score for each level, each
/// the app's own (built in), the owner's own file, or none. A file picked from anywhere is copied into RemoteTunes/Sounds under
/// the sound's name, so nobody has to move files around.
library;

import 'package:flutter/material.dart';

import '../library/folder_browser.dart' show showFileBrowser;
import 'party_panels.dart' show partyPink;
import 'score_sound.dart';

/// Picks a sound file from anywhere (a test gives its own).
typedef SoundFilePicker = Future<String?> Function(BuildContext context, String title);

Future<void> showPartySounds(BuildContext context, {SoundFilePicker? pickFile}) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => PartySoundsPage(pickFile: pickFile)),
    );

class PartySoundsPage extends StatefulWidget {
  const PartySoundsPage({super.key, this.pickFile});

  final SoundFilePicker? pickFile;

  @override
  State<PartySoundsPage> createState() => _PartySoundsPageState();
}

class _PartySoundsPageState extends State<PartySoundsPage> {
  final Map<PartySound, String> _chosen = {};
  final _preview = ScoreSound(pick: () async => null);
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final chosen = {for (final s in PartySound.values) s: await s.chosen()};
    if (!mounted) return;
    setState(() {
      _chosen.addAll(chosen);
      _ready = true;
    });
  }

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  Future<void> _listen(PartySound s) async => _preview.playFile(await s.path());

  Future<String?> _pick(String title) => (widget.pickFile ??
      (context, title) => showFileBrowser(context, title: title, extensions: soundExtensions.toSet(), needsAllFiles: true))(context, title);

  /// Built-in, one of the files in RemoteTunes/Sounds, a file from anywhere, or none.
  Future<void> _change(PartySound s) async {
    final current = _chosen[s] ?? soundBuiltIn;
    final files = ownSoundFiles();
    final using = current == scoreSoundNone ? scoreSoundNone : (PartySound.ownFile(current) == null ? soundBuiltIn : current);
    Widget mark(bool on) => Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: partyPink);
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: Text(s.label, style: Theme.of(context).textTheme.titleMedium)),
          ListTile(key: const Key('ps-builtin'), leading: mark(using == soundBuiltIn), title: const Text('Built-in'), subtitle: Text(s.what), onTap: () => Navigator.pop(context, soundBuiltIn)),
          for (final name in files)
            ListTile(
              key: Key('ps-file-$name'),
              leading: mark(using == name),
              title: Text(name),
              trailing: IconButton(tooltip: 'Listen', icon: const Icon(Icons.play_arrow_rounded), onPressed: () => _preview.playFile('$soundsFolder/$name')),
              onTap: () => Navigator.pop(context, name),
            ),
          ListTile(key: const Key('ps-pick'), leading: const Icon(Icons.folder_open_rounded), title: const Text('Your own file…'), subtitle: const Text('From anywhere on the phone; a copy is kept in RemoteTunes/Sounds.'), onTap: () => Navigator.pop(context, '\u0000pick')),
          ListTile(key: const Key('ps-none'), leading: mark(using == scoreSoundNone), title: const Text('None'), onTap: () => Navigator.pop(context, scoreSoundNone)),
        ]),
      ),
    );
    if (picked == null || !mounted) return;
    var choice = picked;
    if (picked == '\u0000pick') {
      final from = await _pick('A sound for ${s.label}');
      if (from == null || !mounted) return;
      final added = await addOwnSound(s, from);
      if (added == null) {
        if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('That file could not be copied.')));
        return;
      }
      choice = added;
    }
    await s.choose(choice);
    if (s == PartySound.drumRoll) await forgetScoreSoundHit();
    if (mounted) setState(() => _chosen[s] = choice);
  }

  Widget _row(PartySound s) {
    final choice = _chosen[s] ?? soundBuiltIn;
    final label = PartySound.labelOf(choice);
    return ListTile(
      key: Key('party-sound-${s.name}'),
      title: Text(s.label),
      subtitle: Text(label == 'Built-in' ? 'Built-in: ${s.what}' : label),
      trailing: IconButton(key: Key('party-sound-play-${s.name}'), tooltip: 'Listen', icon: const Icon(Icons.play_arrow_rounded), onPressed: choice == scoreSoundNone ? null : () => _listen(s)),
      onTap: () => _change(s),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Party sounds')),
        body: !_ready
            ? const Center(child: CircularProgressIndicator())
            : ListView(children: [
                _row(PartySound.drumRoll),
                const Divider(),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text('After the score', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text('Once the number stands, a sound for how well it was sung, as on a karaoke machine.'),
                ),
                for (final s in PartySound.levels) _row(s),
              ]),
      );
}
