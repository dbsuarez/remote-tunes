/// The menu of a TV's own party, for the remote: invite, find a song, skip, settings, end. Menu or Back opens it.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../karaoke/karaoke_shelf.dart';
import '../karaoke/machine_numbers.dart';
import '../karaoke/party_server.dart' show PartySong;
import '../karaoke/party_settings.dart';
import '../karaoke/lyric_stage.dart' show BackdropSheet;
import '../karaoke/soundfont_store.dart';
import '../karaoke/stage_backdrop.dart';
import 'tv_log_file.dart';
import 'tv_party.dart';
import 'tv_sound_dialog.dart';
import '../to_try/to_try_screen.dart';
import '../share/get_nearby_screen.dart' show showGetNearby;

Future<void> showTvPartyMenu(BuildContext context, TvParty party) => showDialog<void>(
      context: context,
      builder: (dialog) => _Menu(party: party),
    );

class _Menu extends StatelessWidget {
  const _Menu({required this.party});

  final TvParty party;

  @override
  Widget build(BuildContext context) {
    void then(Future<void> Function() what) {
      Navigator.of(context).pop();
      unawaited(what());
    }

    final outer = Navigator.of(context, rootNavigator: true).context;
    return AlertDialog(
      title: const Text('Party', style: TextStyle(fontSize: 32)),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Item(key: const Key('tpm-find'), icon: Icons.search_rounded, label: 'Find a song', autofocus: true, onPressed: () => then(() => _find(outer, party))),
            _Item(key: const Key('tpm-invite'), icon: Icons.qr_code_2_rounded, label: 'Invite (phones join with the code)', onPressed: () => then(() => _invite(outer, party))),
            _Item(key: const Key('tpm-host'), icon: Icons.phonelink_lock_rounded, label: 'Host phone (control the party)', onPressed: () => then(() => _hostPhone(outer, party))),
            _Item(key: const Key('tpm-skip'), icon: Icons.skip_next_rounded, label: 'Skip this song', onPressed: () => then(() async => party.control.skip?.call())),
            _Item(key: const Key('tpm-look'), icon: Icons.lyrics_rounded, label: 'Background (BGV)', onPressed: () => then(() => showTvLook(outer, party))),
            _Item(key: const Key('tpm-sound'), icon: Icons.piano_rounded, label: 'Sound font', onPressed: () => then(() => showTvSoundfonts(outer, party.store))),
            // The code in the corner, normal or small: changed here and now, the menu stays open.
            ValueListenableBuilder<bool>(
              valueListenable: tvQrSmall,
              builder: (_, small, _) => _Item(
                key: const Key('tpm-qr-size'),
                icon: Icons.qr_code_rounded,
                label: small ? 'QR code: Small' : 'QR code: Normal',
                onPressed: () => unawaited(setTvQrSmall(!small)),
              ),
            ),
            _Item(key: const Key('tpm-get'), icon: Icons.cloud_download_rounded, label: 'Get songs from the internet', onPressed: () => then(() async {
                  if (await showGetNearby(outer, tv: true)) await reloadTvSongs();
                })),
            _Item(key: const Key('tpm-tv-sound'), icon: Icons.graphic_eq_rounded, label: 'Sound settings (crackle?)', onPressed: () => then(() => showTvSoundSettings(outer, party.sound))),
            _Item(key: const Key('tpm-settings'), icon: Icons.settings_rounded, label: 'Settings', onPressed: () => then(() => showPartySettings(outer, party.rules, onTv: true, onLook: () => unawaited(party.control.reloadBackdrop?.call())))),
            _Item(key: const Key('tpm-to-try'), icon: Icons.checklist_rounded, label: 'To try (new things to check)', onPressed: () => then(() => Navigator.of(outer).push(MaterialPageRoute<void>(builder: (_) => const ToTryScreen(tv: true))))),
            _Item(key: const Key('tpm-log'), icon: Icons.bug_report_rounded, label: 'Something went wrong? Save a log', onPressed: () => then(() => _saveLog(outer, party))),
            _Item(key: const Key('tpm-home'), icon: Icons.home_rounded, label: 'Show start screen', onPressed: () => then(() => _home(outer, party))),
            _Item(key: const Key('tpm-end'), icon: Icons.stop_circle_outlined, label: 'End the party', onPressed: () => then(() => _end(outer, party))),
          ],
        )),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({super.key, required this.icon, required this.label, required this.onPressed, this.autofocus = false});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: FilledButton.tonalIcon(
          autofocus: autofocus,
          onPressed: onPressed,
          icon: Icon(icon, size: 32),
          label: Align(alignment: Alignment.centerLeft, child: Text(label, style: const TextStyle(fontSize: 24))),
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(0, 68)),
            side: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? const BorderSide(color: Colors.white, width: 4) : null),
          ),
        ),
      );
}

/// Back to the TV's start page: the party stops (no recap); the songs waiting come back when it is started again.
Future<void> _home(BuildContext context, TvParty party) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Leave the party for the start screen?', style: TextStyle(fontSize: 30)),
      content: const Text('The party stops. The songs waiting come back when you press Start a party.', style: TextStyle(fontSize: 22)),
      actions: [
        TextButton(key: const Key('tpm-home-no'), autofocus: true, onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Stay', style: TextStyle(fontSize: 22))),
        FilledButton(key: const Key('tpm-home-yes'), onPressed: () => Navigator.of(dialog).pop(true), child: const Text('Start screen', style: TextStyle(fontSize: 22))),
      ],
    ),
  );
  if (yes == true) await party.end();
}

/// The TV's log goes in a file on the TV (RemoteTunes/Logs), for the owner to read later; the person is told where.
Future<void> _saveLog(BuildContext context, TvParty party, {Future<({bool ok, String message})> Function(String name)? save}) async {
  final said = await (save ?? saveLogOnTv)(party.link.tv);
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(said.ok ? 'The log is saved' : 'The log could not be saved', style: const TextStyle(fontSize: 30)),
      content: SizedBox(width: 760, child: Text(said.message, key: const Key('tpm-log-said'), style: const TextStyle(fontSize: 22))),
      actions: [
        FilledButton(key: const Key('tpm-log-ok'), autofocus: true, onPressed: () => Navigator.of(dialog).pop(), child: const Text('OK', style: TextStyle(fontSize: 22))),
      ],
    ),
  );
}

/// Asked first: an end by a press too many must not end the party.
Future<void> _end(BuildContext context, TvParty party) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('End the party?', style: TextStyle(fontSize: 30)),
      content: const Text('The party recap shows, then the TV goes back to its start page.', style: TextStyle(fontSize: 22)),
      actions: [
        TextButton(key: const Key('tpm-end-no'), autofocus: true, onPressed: () => Navigator.of(dialog).pop(false), child: const Text('Keep singing', style: TextStyle(fontSize: 22))),
        FilledButton(key: const Key('tpm-end-yes'), onPressed: () => Navigator.of(dialog).pop(true), child: const Text('End', style: TextStyle(fontSize: 22))),
      ],
    ),
  );
  if (yes == true) await party.control.end?.call();
}

/// The join page's address, large, as a QR code.
Future<void> _invite(BuildContext context, TvParty party) {
  final address = party.joinAddress();
  return showDialog<void>(
      context: context,
      builder: (dialog) {
        return FutureBuilder<String?>(
          future: address,
          initialData: party.join.value,
          builder: (_, got) {
            final url = got.data ?? party.control.joinUrl?.call();
            final waiting = got.connectionState != ConnectionState.done && url == null;
            return AlertDialog(
          title: const Text('Sing from your phone', style: TextStyle(fontSize: 30)),
          content: waiting
              ? const Text('Getting the address…', style: TextStyle(fontSize: 22))
              : url == null
              ? const Text('This TV has no address the phones can reach. Is it on Wi-Fi?', style: TextStyle(fontSize: 22))
              : SizedBox(width: 760, child: Row(children: [
                  Container(color: Colors.white, padding: const EdgeInsets.all(12), child: QrImageView(key: const Key('tpm-qr'), data: url, size: 260, padding: EdgeInsets.zero)),
                  const SizedBox(width: 24),
                  Flexible(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Scan it with the phone\'s camera (on this TV\'s Wi-Fi), or open:', style: TextStyle(fontSize: 20)),
                      const SizedBox(height: 8),
                      Text(url, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ])),
          actions: [FilledButton(autofocus: true, onPressed: () => Navigator.of(dialog).pop(), child: const Text('Done', style: TextStyle(fontSize: 22)))],
            );
          },
        );
      },
    );
}

/// The host's page as a QR code: the phone that opens it runs the party (the queue, skip, the settings). The plain address, the
/// same for every party: the host passkey opens it, so a guest who scanned it gets no further.
Future<void> _hostPhone(BuildContext context, TvParty party) {
  // Asked once (a dialog is built again and again).
  final address = party.hostAddress();
  return showDialog<void>(
      context: context,
      builder: (dialog) {
        return FutureBuilder<String?>(
          future: address,
          initialData: party.host,
          builder: (_, got) {
            final url = got.data;
            final waiting = got.connectionState != ConnectionState.done && url == null;
            return AlertDialog(
          title: const Text('Control the party from your phone', style: TextStyle(fontSize: 30)),
          content: waiting
              ? const Text('Getting the address…', style: TextStyle(fontSize: 22))
              : url == null
              ? const Text('This TV has no address the phones can reach. Is it on Wi-Fi?', style: TextStyle(fontSize: 22))
              : SizedBox(width: 760, child: Row(children: [
                  Container(color: Colors.white, padding: const EdgeInsets.all(12), child: QrImageView(key: const Key('tpm-host-qr'), data: url, size: 260, padding: EdgeInsets.zero)),
                  const SizedBox(width: 24),
                  Flexible(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Scan it with the host\'s phone (on this TV\'s Wi-Fi). It asks for the host passkey once, then opens by itself for every party.', style: TextStyle(fontSize: 22)),
                      const SizedBox(height: 16),
                      Text(url, key: const Key('tpm-host-url'), style: const TextStyle(fontSize: 20, color: Colors.white70)),
                    ]),
                  ),
                ])),
          actions: [FilledButton(autofocus: true, onPressed: () => Navigator.of(dialog).pop(), child: const Text('Done', style: TextStyle(fontSize: 22)))],
            );
          },
        );
      },
    );
}

/// The songs matching [words]: a number, else words of the title and the artist. With [machine] (the keypads take another
/// machine's numbers) a number is theirs, as on the keypad: Reyna 2835 is not our 2835.
List<PartySong> tvFindSongs(String words, {int limit = 40, bool machine = false}) {
  final w = words.trim();
  if (w.isEmpty) return const [];
  final n = int.tryParse(w);
  final m = MachineNumbers.current;
  if (n != null && machine && m != null) {
    return [for (final ours in m.oursStartingWith(w)) if (KaraokeShelf.byNumber(ours) case final s?) s].take(limit).toList();
  }
  if (n != null) {
    final ours = m?.ourOf(n);
    final exact = KaraokeShelf.byNumber(n) ?? (ours == null ? null : KaraokeShelf.byNumber(ours));
    if (exact != null) return [exact];
  }
  return KaraokeShelf.search(w, limit);
}

Future<void> _find(BuildContext context, TvParty party) => showDialog<void>(
      context: context,
      builder: (dialog) => _Find(party: party),
    );

class _Find extends StatefulWidget {
  const _Find({required this.party});

  final TvParty party;

  @override
  State<_Find> createState() => _FindState();
}

class _FindState extends State<_Find> {
  final _words = TextEditingController();
  final _field = FocusNode(debugLabel: 'tv find');

  @override
  void initState() {
    super.initState();
    // A TV shows its keyboard only when asked: at once, so the words can be typed.
    WidgetsBinding.instance.addPostFrameCallback((_) => _keyboard());
  }

  void _keyboard() {
    if (!mounted) return;
    _field.requestFocus();
    unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.show').catchError((_) {}));
  }
  List<PartySong> _found = const [];
  String? _said;

  @override
  void dispose() {
    _words.dispose();
    _field.dispose();
    super.dispose();
  }

  void _reserve(PartySong s) {
    final ok = widget.party.control.reserve?.call(s) ?? false;
    setState(() => _said = ok ? '"${s.title}" is in the list.' : 'It could not go in the list.');
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Find a song', style: TextStyle(fontSize: 30)),
        content: SizedBox(
          width: 720,
          height: 520,
          child: Column(children: [
            TextField(
              key: const Key('tpm-words'),
              controller: _words,
              focusNode: _field,
              onTap: _keyboard,
              style: const TextStyle(fontSize: 26),
              decoration: const InputDecoration(hintText: 'Song number, title or singer'),
              onChanged: (w) => setState(() => _found = tvFindSongs(w, machine: widget.party.rules.machineNumbers)),
              onSubmitted: (w) => setState(() => _found = tvFindSongs(w, machine: widget.party.rules.machineNumbers)),
            ),
            if (_said != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_said!, key: const Key('tpm-said'), style: const TextStyle(fontSize: 20, color: Colors.amberAccent))),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(children: [
                for (final s in _found)
                  ListTile(
                    key: Key('tpm-song-${s.number}'),
                    title: Text(s.title, style: const TextStyle(fontSize: 24)),
                    subtitle: Text([shownNumber(s.number, machine: widget.party.rules.machineNumbers), if (s.artist.isNotEmpty) s.artist].join('  ·  '), style: const TextStyle(fontSize: 18)),
                    onTap: () => _reserve(s),
                  ),
              ]),
            ),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done', style: TextStyle(fontSize: 22)))],
      );
}

/// The sound fonts of the TV's RemoteTunes/SF folder (and the one that comes with the app): the chosen one plays from the next song.
Future<void> showTvSoundfonts(BuildContext context, SoundfontStore store, {String folder = defaultSoundfontFolder}) async {
  final now = await store.choice();
  if (!context.mounted) return;
  final files = soundfontsIn(folder);
  final choices = [SoundfontChoice.bundled, for (final f in files) SoundfontChoice(SoundfontKind.own, f)];
  await showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Sound font', style: TextStyle(fontSize: 30)),
      content: SizedBox(
        width: 720,
        child: ListView(shrinkWrap: true, children: [
          for (final (i, c) in choices.indexed)
            ListTile(
              key: Key('tpm-sf-$i'),
              autofocus: c.key == now.key || (i == 0 && !choices.any((x) => x.key == now.key)),
              leading: Icon(c.key == now.key ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
              title: Text(c.label, style: const TextStyle(fontSize: 24)),
              onTap: () async {
                await store.choose(c);
                if (dialog.mounted) Navigator.of(dialog).pop();
              },
            ),
          if (files.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Put .sf2 or .sf3 files in RemoteTunes/SF on this TV to choose them here.', style: TextStyle(fontSize: 20)),
            ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(dialog).pop(), child: const Text('Done', style: TextStyle(fontSize: 22)))],
    ),
  );
}

/// How the words come in (Rise and fade, No effect...), how long they stay, how dark it is behind them, and the background: the
/// phone's own panel. The next song shows it.
Future<void> showTvLook(BuildContext context, TvParty party) async {
  final now = await StageBackdrop.load();
  if (!context.mounted) return;
  final chosen = await showModalBottomSheet<StageBackdrop>(
    context: context,
    isScrollControlled: true,
    builder: (_) => BackdropSheet(current: now, twoLinesOnly: true, backgroundOnly: true, onChanged: (b) => unawaited(b.save())),
  );
  if (chosen != null) await chosen.save();
  await party.control.reloadBackdrop?.call();
}
