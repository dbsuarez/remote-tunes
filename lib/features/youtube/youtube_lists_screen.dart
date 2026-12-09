/// The owner's own lists: make, rename and delete them, take songs out and put them in another order.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import 'youtube_lists.dart';
import 'youtube_names.dart';

/// Asks for a name (null: given up).
Future<String?> askYtName(BuildContext context, {required String title, String initial = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('yt-name'),
        controller: controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}

/// Which list a video goes into: one that exists, or a new one (null: given up).
Future<String?> pickYtList(BuildContext context, List<YtList> lists) async {
  final chosen = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('Add to a list')),
          for (final l in lists)
            ListTile(
              leading: const Icon(Icons.playlist_add_rounded),
              title: Text(l.name),
              subtitle: Text('${l.videos.length} songs'),
              onTap: () => Navigator.pop(ctx, l.name),
            ),
          ListTile(
            key: const Key('yt-new-list'),
            leading: const Icon(Icons.add_rounded),
            title: const Text('New list…'),
            onTap: () => Navigator.pop(ctx, ''),
          ),
        ],
      ),
    ),
  );
  if (chosen == null || !context.mounted) return null;
  if (chosen.isNotEmpty) return chosen;
  final name = await askYtName(context, title: 'Name of the new list');
  return name == null || name.isEmpty ? null : freeYtName(lists, name);
}

class YtListsScreen extends StatefulWidget {
  const YtListsScreen({super.key, required this.lists, required this.names, required this.onChanged, required this.onPlay});

  final List<YtList> lists;
  final YtNames names;

  /// Told after every change, with all the lists as they are now.
  final void Function(List<YtList> lists) onChanged;

  /// Plays a list from a song (the one that opened this screen closes it).
  final void Function(YtList list, int start) onPlay;

  @override
  State<YtListsScreen> createState() => _YtListsScreenState();
}

class _YtListsScreenState extends State<YtListsScreen> {
  late List<YtList> _lists = widget.lists;

  /// The list being looked into (null: the lists themselves).
  String? _open;

  void _set(List<YtList> lists) {
    setState(() => _lists = lists);
    widget.onChanged(lists);
  }

  YtList? get _list => _lists.where((l) => l.name == _open).firstOrNull;

  Future<void> _create() async {
    final name = await askYtName(context, title: 'Name of the new list');
    if (name == null || name.isEmpty || !mounted) return;
    _set(withYtList(_lists, YtList(name: freeYtName(_lists, name), videos: const [])));
  }

  Future<void> _rename(YtList l) async {
    final name = await askYtName(context, title: 'Rename the list', initial: l.name);
    if (name == null || name.isEmpty || !mounted) return;
    if (name != l.name && _lists.any((x) => x.name == name)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('There is a list called "$name" already.')));
      return;
    }
    _set(renamedYtList(_lists, l.name, name));
    if (_open == l.name) setState(() => _open = name);
  }

  Future<void> _delete(YtList l) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${l.name}"?'),
        content: const Text('The list is taken off this phone. The videos stay on YouTube.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    _set(withoutYtList(_lists, l.name));
    if (_open == l.name) setState(() => _open = null);
  }

  void _show(YtList l) {
    setState(() => _open = l.name);
    unawaited(widget.names.lookUp(l.videos, progress: () {
      if (mounted) setState(() {});
    }));
  }

  @override
  Widget build(BuildContext context) {
    final open = _list;
    return PopScope(
      canPop: open == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _open = null);
      },
      child: open == null ? _overview() : _songs(open),
    );
  }

  Widget _overview() => Scaffold(
        appBar: AppBar(title: const Text('My lists')),
        floatingActionButton: FloatingActionButton.extended(
          key: const Key('yt-create'),
          onPressed: _create,
          icon: const Icon(Icons.add_rounded),
          label: const Text('New list'),
        ),
        body: _lists.isEmpty
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No lists yet. Make one here, or add a song to a new list from the player.')))
            : ListView(
                padding: const EdgeInsets.only(bottom: 88),
                children: [
                  for (final l in _lists)
                    ListTile(
                      leading: const Icon(Icons.queue_music_rounded),
                      title: Text(l.name),
                      subtitle: Text('${l.videos.length} songs'),
                      onTap: () => _show(l),
                      trailing: PopupMenuButton<String>(
                        key: Key('yt-list-menu-${l.name}'),
                        onSelected: (v) => v == 'rename' ? _rename(l) : _delete(l),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'rename', child: Text('Rename')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                ],
              ),
      );

  Widget _songs(YtList l) => Scaffold(
        appBar: AppBar(
          title: Text(l.name),
          actions: [
            IconButton(tooltip: 'Rename', icon: const Icon(Icons.edit_rounded), onPressed: () => _rename(l)),
            IconButton(tooltip: 'Delete the list', icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _delete(l)),
          ],
        ),
        body: l.videos.isEmpty
            ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Nothing in this list yet.')))
            : ReorderableListView.builder(
                itemCount: l.videos.length,
                onReorder: (from, to) => _set(movedYtVideo(_lists, l.name, from, to > from ? to - 1 : to)),
                itemBuilder: (context, i) {
                  final id = l.videos[i];
                  final name = widget.names[id];
                  return ListTile(
                    key: ValueKey('$i-$id'),
                    title: Text(widget.names.titleOf(id, i + 1), maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: name == null || name.by.isEmpty ? null : Text(name.by, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => widget.onPlay(l, i),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        key: Key('yt-remove-$i'),
                        tooltip: 'Take out of the list',
                        icon: const Icon(Icons.remove_circle_outline_rounded),
                        onPressed: () => _set(withoutYtVideo(_lists, l.name, i)),
                      ),
                      ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle_rounded)),
                    ]),
                  );
                },
              ),
      );
}
