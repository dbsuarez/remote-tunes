/// The song keypad: type a song's number, reserve it (RES), put it first (FIRST), see the reserved songs (LIST) or play it (PLAY).
library;

import 'package:flutter/material.dart';

import 'karaoke_library.dart' show songNameOf;
import 'karaoke_reservations.dart';

/// A song the keypad found.
class KeypadSong {
  const KeypadSong(this.path, this.title, [this.artist = '']);
  final String path;
  final String title;
  final String artist;
}

class SongKeypad extends StatefulWidget {
  const SongKeypad({super.key, required this.reservations, required this.onPlay, required this.lookup, this.numbersName});

  /// The machine whose numbers are typed ("Reyna"); null: ours.
  final String? numbersName;

  final KaraokeReservations reservations;

  /// Plays a song now.
  final void Function(String path) onPlay;

  /// The song with a number (null: none).
  final KeypadSong? Function(int number) lookup;

  @override
  State<SongKeypad> createState() => _SongKeypadState();
}

class _SongKeypadState extends State<SongKeypad> {
  static const _length = 6;
  String _digits = '';

  int? get _number => _digits.isEmpty ? null : int.parse(_digits);
  KeypadSong? get _song => _number == null ? null : widget.lookup(_number!);

  void _press(String d) {
    if (_digits.length >= _length) return;
    setState(() => _digits += d);
  }

  void _say(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _reserve({required bool first}) {
    final song = _song;
    if (song == null) return _say(_digits.isEmpty ? 'Type a song number first.' : 'There is no song $_digits.');
    if (first) {
      widget.reservations.reserveFirst(song.path);
      _say('${song.title} plays next.');
    } else {
      final place = widget.reservations.reserve(song.path);
      _say(place == 0 ? '${song.title} is reserved already.' : '${song.title} reserved (${place == 1 ? 'next' : 'number $place'}).');
    }
    setState(() => _digits = '');
  }

  void _play() {
    final song = _song;
    if (song != null) {
      widget.reservations.forget(song.path);
      setState(() => _digits = '');
      return widget.onPlay(song.path);
    }
    if (_digits.isNotEmpty) return _say('There is no song $_digits.');
    final next = widget.reservations.takeNext();
    if (next == null) return _say('Type a song number, or reserve songs first.');
    widget.onPlay(next);
  }

  Future<void> _list() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ReservationsSheet(reservations: widget.reservations, onPlay: widget.onPlay),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final song = _song;
    final shown = _digits.padLeft(_length, '0');

    Widget key(String label, VoidCallback? onTap, {Key? k, Color? color, Color? onColor, IconData? icon, VoidCallback? onLong}) => Padding(
          padding: const EdgeInsets.all(4),
          child: SizedBox(
            height: 56,
            child: FilledButton(
              key: k,
              style: FilledButton.styleFrom(
                backgroundColor: color ?? scheme.surfaceContainerHighest,
                foregroundColor: onColor ?? scheme.onSurface,
                padding: EdgeInsets.zero,
              ),
              onPressed: onTap,
              onLongPress: onLong,
              child: icon == null
                  ? Text(label, style: theme.textTheme.titleLarge?.copyWith(color: onColor ?? scheme.onSurface))
                  : Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, size: 20), const SizedBox(width: 6), Text(label, style: theme.textTheme.titleMedium?.copyWith(color: onColor ?? scheme.onSurface))]),
            ),
          ),
        );

    Widget row(List<Widget> cells) => Row(children: [for (final c in cells) Expanded(child: c)]);

    return LayoutBuilder(
      builder: (context, box) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(shown, key: const Key('kp-display'), style: theme.textTheme.displayMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 6, color: scheme.primary)),
                SizedBox(
                  height: 56,
                  child: Center(
                    child: _digits.isEmpty
                        ? Text(widget.numbersName == null ? 'Type a song number' : 'Type a ${widget.numbersName} number', key: const Key('kp-hint'), style: theme.textTheme.bodyMedium)
                        : song == null
                            ? Text('No song $_digits', key: const Key('kp-none'), style: TextStyle(color: scheme.error))
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(song.title, key: const Key('kp-title'), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                                  if (song.artist.isNotEmpty) Text(song.artist, key: const Key('kp-artist'), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                  ),
                ),
                for (final r in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']]) row([for (final d in r) key(d, () => _press(d), k: Key('kp-$d'))]),
                row([
                  key('', _digits.isEmpty ? null : () => setState(() => _digits = _digits.substring(0, _digits.length - 1)), k: const Key('kp-del'), icon: Icons.backspace_outlined, onLong: () => setState(() => _digits = '')),
                  key('0', () => _press('0'), k: const Key('kp-0')),
                  key('RES', () => _reserve(first: false), k: const Key('kp-res'), icon: Icons.playlist_add_rounded, color: Colors.green.shade700, onColor: Colors.white),
                ]),
                row([
                  key('FIRST', () => _reserve(first: true), k: const Key('kp-first'), icon: Icons.vertical_align_top_rounded, color: Colors.amber.shade800, onColor: Colors.white),
                  ListenableBuilder(
                    listenable: widget.reservations,
                    builder: (_, __) => key('LIST ${widget.reservations.length}', _list, k: const Key('kp-list'), icon: Icons.queue_music_rounded, color: Colors.deepPurple.shade400, onColor: Colors.white),
                  ),
                  key('PLAY', _play, k: const Key('kp-play'), icon: Icons.play_arrow_rounded, color: Colors.blue.shade700, onColor: Colors.white),
                ]),
                const SizedBox(height: 8),
                Text('RES puts it at the end of the list, FIRST plays it next. Hold the delete key to clear the number.', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The reserved songs: tap one to play it now, the arrow moves it up, the cross takes it out.
class ReservationsSheet extends StatelessWidget {
  const ReservationsSheet({super.key, required this.reservations, required this.onPlay, this.labelOf = songNameOf});

  /// What a song is called.
  final String Function(String path) labelOf;
  final KaraokeReservations reservations;
  final void Function(String path) onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ListenableBuilder(
        listenable: reservations,
        builder: (context, _) {
          final items = reservations.items;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 8, 4),
                child: Row(
                  children: [
                    Expanded(child: Text('Reserved songs', style: theme.textTheme.titleMedium)),
                    if (items.isNotEmpty) TextButton(key: const Key('rs-clear'), onPressed: reservations.clear, child: const Text('Clear')),
                  ],
                ),
              ),
              if (items.isEmpty)
                const Padding(padding: EdgeInsets.fromLTRB(16, 8, 16, 24), child: Text('No songs reserved yet. Type a number and press RES.'))
              else
                Flexible(
                  child: ListView.builder(
                    key: const Key('rs-list'),
                    shrinkWrap: true,
                    itemCount: items.length,
                    itemBuilder: (_, i) => ListTile(
                      key: ValueKey('rs-$i'),
                      leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
                      title: Text(labelOf(items[i]), maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () {
                        reservations.forget(items[i]);
                        Navigator.pop(context);
                        onPlay(items[i]);
                      },
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (i > 0) IconButton(key: ValueKey('rs-next-$i'), tooltip: 'Play next', icon: const Icon(Icons.vertical_align_top_rounded), onPressed: () => reservations.reserveFirst(items[i], by: reservations.singerOf(items[i]))),
                          if (i > 0) IconButton(key: ValueKey('rs-up-$i'), tooltip: 'Move up', icon: const Icon(Icons.arrow_upward_rounded), onPressed: () => reservations.moveUp(i)),
                          IconButton(key: ValueKey('rs-remove-$i'), tooltip: 'Take out', icon: const Icon(Icons.close_rounded), onPressed: () => reservations.removeAt(i)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
