/// The screens and questions for karaoke playlists: asking a name, choosing a playlist to add songs to, and the page of
/// one playlist (play it, shuffle it, drag its songs into order, take songs out, rename or delete it).
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'karaoke_playlists.dart';

/// Asks for a name (null: cancelled).
Future<String?> askPlaylistName(BuildContext context, {String title = 'New playlist', String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('kpl-name'),
        controller: controller,
        autofocus: true,
        maxLength: 80,
        decoration: const InputDecoration(hintText: 'Name'),
        onSubmitted: (v) => Navigator.pop(ctx, v.trim().isEmpty ? null : v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          key: const Key('kpl-name-ok'),
          onPressed: () => Navigator.pop(ctx, controller.text.trim().isEmpty ? null : controller.text.trim()),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

const _newList = '+new';

/// Asks which playlist [paths] go to (or a new one), adds them, and says what happened. Gives true once they are in.
Future<bool> addSongsToKaraokePlaylist(BuildContext context, KaraokePlaylists lists, List<String> paths) async {
  if (paths.isEmpty) return false;
  final messenger = ScaffoldMessenger.of(context);
  final picked = await showDialog<Object>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(paths.length == 1 ? 'Add the song to a playlist' : 'Add ${paths.length} songs to a playlist'),
      children: [
        SimpleDialogOption(
          key: const Key('kpl-new'),
          onPressed: () => Navigator.pop(ctx, _newList),
          child: const Row(children: [Icon(Icons.add_rounded), SizedBox(width: 12), Text('New playlist…')]),
        ),
        for (final l in lists.lists)
          SimpleDialogOption(
            key: ValueKey('kpl-pick-${l.id}'),
            onPressed: () => Navigator.pop(ctx, l.id),
            child: Row(children: [const Icon(Icons.queue_music_rounded), const SizedBox(width: 12), Expanded(child: Text(l.name, overflow: TextOverflow.ellipsis)), Text('${l.songs.length}')]),
          ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return false;
  if (picked == _newList) {
    final name = await askPlaylistName(context);
    if (name == null) return false;
    final made = await lists.create(name, paths);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(made == null ? 'There is no room for another playlist.' : 'Made "${made.name}" with ${made.songs.length} song${made.songs.length == 1 ? '' : 's'}.')));
    return made != null;
  }
  final id = picked as String;
  final list = lists.byId(id);
  final added = await lists.add(id, paths);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(added == 0 ? 'Already in "${list?.name ?? 'the playlist'}".' : 'Added $added to "${list?.name ?? 'the playlist'}".')));
  return added > 0;
}

/// One playlist's page.
class KaraokePlaylistScreen extends StatelessWidget {
  const KaraokePlaylistScreen({super.key, required this.lists, required this.id, required this.nameOf, required this.onPlay, this.random, this.playing});

  final KaraokePlaylists lists;
  final String id;

  /// How a song is named (from its file).
  final String Function(String path) nameOf;

  /// Plays [queue] from [start] (the songs in the order they are to play).
  final void Function(List<String> queue, int start) onPlay;
  final math.Random? random;

  /// The song playing now, marked in the list.
  final ValueListenable<String?>? playing;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: lists,
      builder: (context, _) {
        final list = lists.byId(id);
        if (list == null) return const Scaffold(body: Center(child: Text('This playlist is gone.')));
        final theme = Theme.of(context);
        return Scaffold(
          appBar: AppBar(
            title: Text(list.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              PopupMenuButton<String>(
                key: const Key('kpl-menu'),
                onSelected: (v) async {
                  if (v == 'rename') {
                    final name = await askPlaylistName(context, title: 'Rename the playlist', initial: list.name);
                    if (name != null) await lists.rename(id, name);
                  } else if (v == 'delete') {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text('Delete "${list.name}"?'),
                        content: const Text('The songs themselves are not deleted.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                          FilledButton(key: const Key('kpl-delete-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                        ],
                      ),
                    );
                    if (ok == true) {
                      await lists.delete(id);
                      if (context.mounted) Navigator.of(context).maybePop();
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          body: list.songs.isEmpty
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Nothing in this playlist yet. Add songs from the song list with the ⋮ button.', key: const Key('kpl-empty'), textAlign: TextAlign.center, style: theme.textTheme.bodyMedium)))
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Row(
                        children: [
                          FilledButton.icon(key: const Key('kpl-play'), onPressed: () => onPlay(list.songs, 0), icon: const Icon(Icons.play_arrow_rounded), label: const Text('Play')),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            key: const Key('kpl-shuffle'),
                            onPressed: () => onPlay([...list.songs]..shuffle(random), 0),
                            icon: const Icon(Icons.shuffle_rounded),
                            label: const Text('Shuffle'),
                          ),
                          const Spacer(),
                          Text('${list.songs.length} song${list.songs.length == 1 ? '' : 's'}', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ReorderableListView.builder(
                        key: const Key('kpl-songs'),
                        buildDefaultDragHandles: false,
                        itemCount: list.songs.length,
                        onReorder: (from, to) => lists.move(id, from, to),
                        itemBuilder: (context, i) {
                          final path = list.songs[i];
                          return ValueListenableBuilder<String?>(
                            key: ValueKey('kpl-song-$path'),
                            valueListenable: playing ?? ValueNotifier<String?>(null),
                            builder: (context, now, _) => ListTile(
                            selected: path == now,
                            leading: path == now ? const Icon(Icons.graphic_eq_rounded) : Text('${i + 1}', style: theme.textTheme.bodySmall),
                            title: Text(nameOf(path), maxLines: 1, overflow: TextOverflow.ellipsis),
                            onTap: () => onPlay(list.songs, i),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(key: ValueKey('kpl-remove-$path'), tooltip: 'Take out of the playlist', icon: const Icon(Icons.close_rounded), onPressed: () => lists.remove(id, path)),
                                ReorderableDragStartListener(index: i, child: Padding(key: ValueKey('kpl-drag-$path'), padding: const EdgeInsets.all(12), child: const Icon(Icons.drag_handle_rounded))),
                              ],
                            ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}
