/// The guide melody's controls that the player and the party share: the sheet to choose which instruments are the melody of a
/// song (when the app's guess is wrong, or it found none).
library;

import 'package:flutter/material.dart';

import 'midi_file.dart';

/// Shows the instruments of [file] to tick the ones that play the tune that is sung. Each tick is applied at once through
/// [onChoose] (so it can be heard); "Use the app's guess" gives null. [current]: the instruments that are the melody now.
Future<void> showMelodyChooser(
  BuildContext context, {
  required MidiFile file,
  required Set<int> current,
  required Future<void> Function(Set<int>? channels) onChoose,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _MelodyChooser(file: file, current: current, onChoose: onChoose),
  );
}

class _MelodyChooser extends StatefulWidget {
  const _MelodyChooser({required this.file, required this.current, required this.onChoose});
  final MidiFile file;
  final Set<int> current;
  final Future<void> Function(Set<int>? channels) onChoose;

  @override
  State<_MelodyChooser> createState() => _MelodyChooserState();
}

class _MelodyChooserState extends State<_MelodyChooser> {
  late Set<int> _chosen = {...widget.current};

  Future<void> _set(Set<int>? channels) async {
    setState(() => _chosen = {...(channels ?? widget.file.melody.channels)});
    await widget.onChoose(channels);
  }

  @override
  Widget build(BuildContext context) {
    final guess = widget.file.melody;
    final theme = Theme.of(context);
    final says = guess.channels.isEmpty
        ? 'The app found no instrument playing the tune. Tick the one that does.'
        : guess.sure
            ? 'The app chose the ones marked "guess". Change them if the tune still plays with the melody off.'
            : 'The app is not sure for this song. Tick the instrument that plays the tune you sing.';
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text('Which instrument is the melody?', style: theme.textTheme.titleMedium),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('$says Kept for this song.', style: theme.textTheme.bodySmall),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final i in widget.file.instruments)
                    CheckboxListTile(
                      key: Key('melody-ch-${i.channel}'),
                      value: _chosen.contains(i.channel),
                      title: Text(i.label),
                      subtitle: guess.channels.contains(i.channel) ? const Text('guess') : null,
                      // The last one ticked stays: a melody of no instrument would turn nothing off.
                      onChanged: _chosen.length == 1 && _chosen.contains(i.channel)
                          ? null
                          : (on) => _set(on == true ? {..._chosen, i.channel} : ({..._chosen}..remove(i.channel))),
                    ),
                ],
              ),
            ),
            if (guess.channels.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                child: TextButton(key: const Key('melody-guess'), onPressed: () => _set(null), child: const Text("Use the app's guess")),
              ),
          ],
        ),
      ),
    );
  }
}

/// A small note in the corner of the stage while a song plays with its guide melody on (any level above 0); nothing when off.
class MelodyOnBadge extends StatelessWidget {
  const MelodyOnBadge({super.key, this.size = 22});

  /// The note's size: the phone's stage, bigger on a TV.
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Melody on',
        child: Container(
          key: const Key('melody-on-badge'),
          padding: EdgeInsets.all(size * 0.35),
          decoration: BoxDecoration(
            color: Colors.black54,
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFFFD43B), width: size / 12),
          ),
          child: Icon(Icons.music_note_rounded, size: size, color: const Color(0xFFFFD43B)),
        ),
      );
}
