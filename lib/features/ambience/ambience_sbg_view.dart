/// The SBG sessions page: the sessions imported from SBaGen files, filed in the groups of the folders they came from,
/// with a search box, Play, Stop and a short Preview for each, and (on the phone that plays) importing and deleting.
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/widgets/empty_state.dart';
import 'ambience_icons.dart';
import 'ambience_models.dart';
import 'ambience_sbg.dart';

/// How strong a folder says its sessions are, from the mildest, so the list is in that order (others come after, A to Z).
const _strengthOrder = ['weak', 'mild', 'semi-moderate', 'moderate', 'semi-strong', 'strong', 'very strong', 'strongest', 'extreme'];

int _rank(String strength) {
  final at = _strengthOrder.indexOf(strength.toLowerCase());
  return at < 0 ? _strengthOrder.length : at;
}

String _clock(int seconds) {
  final s = seconds.clamp(0, 1 << 30);
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// The buttons at the top are small, so they leave the screen to the list.
final _small = ButtonStyle(
  visualDensity: VisualDensity.compact,
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10, vertical: 0)),
  minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
  textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12)),
);

/// The round play and stop buttons: the icon always shows (also when the button is off), never a blank circle.
ButtonStyle _roundStyle(ThemeData theme) => IconButton.styleFrom(
      backgroundColor: theme.colorScheme.primary,
      foregroundColor: theme.colorScheme.onPrimary,
      disabledBackgroundColor: theme.colorScheme.primary.withValues(alpha: 0.35),
      disabledForegroundColor: theme.colorScheme.onPrimary.withValues(alpha: 0.7),
    );

/// The ways to look at the sessions.
enum _SbgView { cards, tiles, list }

class SbgPage extends StatefulWidget {
  const SbgPage({
    super.key,
    required this.state,
    required this.onPlay,
    required this.onStop,
    required this.onPreview,
    this.onImport,
    this.onNotes,
    this.onDelete,
    this.onIcon,
    this.onGroupIcon,
    this.onArrange,
    this.columns,
    this.enabled = true,
  });

  final AmbienceState state;
  final Future<void> Function(String id) onPlay;
  final Future<void> Function(String id) onStop;
  final Future<void> Function(String id) onPreview;

  /// Imports sessions from a folder (true) or from chosen files (false); null where it cannot be done (the other phone).
  final Future<SbgImportResult?> Function(bool folder)? onImport;
  final Future<List<String>> Function(String id)? onNotes;
  final Future<void> Function(List<String> ids)? onDelete;

  /// Changes the picture of a session, or of all those of a group (null where the sounds cannot be changed).
  final Future<void> Function(String id)? onIcon;
  final Future<void> Function(List<String> ids)? onGroupIcon;

  /// Sets the order of the sessions (all their ids), or (null) the automatic order; null where it cannot be done.
  final Future<void> Function(List<String>? ids)? onArrange;
  /// How many tiles in a row (the same as the sounds have, changed by pinching); null: as many as fit.
  final int? columns;
  final bool enabled;

  @override
  State<SbgPage> createState() => _SbgPageState();
}

class _SbgPageState extends State<SbgPage> {
  final _search = TextEditingController();
  String _words = '';

  /// The most there was left of each session that plays, to show how far it has got (a preview is shorter).
  final _total = <String, int>{};

  /// How the sessions are shown: group cards that open a page, all the tiles under their groups, or the plain list.
  static const _viewKey = 'ambience_sbg_view';
  _SbgView _view = _SbgView.cards;

  /// The group that is open (cards view), and the sessions picked (selecting).
  String? _open;
  bool _selecting = false;
  final _picked = <String>{};

  @override
  void initState() {
    super.initState();
    _loadView();
  }

  Future<void> _loadView() async {
    try {
      final kept = (await SharedPreferences.getInstance()).getString(_viewKey);
      final v = _SbgView.values.where((x) => x.name == kept).firstOrNull;
      if (v != null && mounted) setState(() => _view = v);
    } catch (_) {}
  }

  Future<void> _setView(_SbgView v) async {
    setState(() {
      _view = v;
      _open = null;
    });
    try {
      await (await SharedPreferences.getInstance()).setString(_viewKey, v.name);
    } catch (_) {}
  }

  void _toggle(Iterable<String> ids) => setState(() {
        _selecting = true;
        final all = ids.every(_picked.contains);
        all ? _picked.removeAll(ids) : _picked.addAll(ids);
      });

  void _stopSelecting() => setState(() {
        _selecting = false;
        _picked.clear();
      });

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _import(bool folder) async {
    final result = await widget.onImport!(folder);
    if (result == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('sbg-import-result'),
        title: Text(result.added + result.updated == 0 ? 'Nothing was imported' : 'Imported ${result.added + result.updated} session${result.added + result.updated == 1 ? '' : 's'}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (result.added > 0) Text('${result.added} added.'),
              if (result.updated > 0) Text('${result.updated} updated (the same name in the same place).'),
              if (result.ignoredParts > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${result.ignoredParts} part${result.ignoredParts == 1 ? '' : 's'} of the files cannot be played here (such as bells or other noises) and are left out.'),
                ),
              if (result.failed.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('${result.failed.length} file${result.failed.length == 1 ? '' : 's'} could not be read:', style: Theme.of(ctx).textTheme.labelLarge),
                for (final f in result.failed.take(8)) Text('${f.file}: ${f.reason}', maxLines: 3, overflow: TextOverflow.ellipsis),
                if (result.failed.length > 8) Text('and ${result.failed.length - 8} more.'),
              ],
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  Future<void> _notes(SbgInfo s) async {
    final notes = await widget.onNotes!(s.id);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return AlertDialog(
          key: const Key('sbg-notes'),
          // Nearly the width of the screen, and a small type, so more of what the file says is in view.
          insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
          contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          title: Text(s.name, style: theme.textTheme.titleMedium),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('What the file says about itself:', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 6),
                  Text(
                    notes.isEmpty ? 'Nothing.' : notes.join('\n'),
                    key: const Key('sbg-notes-text'),
                    style: theme.textTheme.bodySmall?.copyWith(fontSize: 12, height: 1.35),
                  ),
                ],
              ),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        );
      },
    );
  }

  /// Opens the screen where the groups, and the sessions in each, are moved about.
  Future<void> _arrange(List<SbgInfo> all) async {
    final groups = <String, List<SbgInfo>>{};
    for (final s in all) {
      groups.putIfAbsent(s.group, () => []).add(s);
    }
    final names = groups.keys.toList();
    if (!widget.state.sbgArranged) {
      names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      for (final list in groups.values) {
        list.sort((a, b) {
          final r = _rank(a.strength).compareTo(_rank(b.strength));
          return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      }
    }
    final order = _SbgOrder(names, groups, (ids) => widget.onArrange!(ids));
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _SbgGroupsOrder(order)));
  }

  Future<void> _delete(List<SbgInfo> sessions, {required String what}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete $what?'),
        content: const Text('They are taken out of the app (the original files are not touched). You can import them again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(key: const Key('sbg-delete-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await widget.onDelete!([for (final s in sessions) s.id]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final all = widget.state.sbg;
    final words = _words.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool matches(SbgInfo s) => words.every((w) => '${s.name} ${s.group} ${s.strength}'.toLowerCase().contains(w));
    final shown = [for (final s in all) if (matches(s)) s];
    final groups = <String, List<SbgInfo>>{};
    for (final s in shown) {
      groups.putIfAbsent(s.group, () => []).add(s);
    }
    // Arranged by the owner: the order the sessions come in. Otherwise by group, then strength, then name.
    final names = groups.keys.toList();
    if (!widget.state.sbgArranged) {
      names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      for (final list in groups.values) {
        list.sort((a, b) {
          final r = _rank(a.strength).compareTo(_rank(b.strength));
          return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
      }
    }
    return PopScope(
      canPop: _open == null && !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _selecting ? _stopSelecting() : setState(() => _open = null);
      },
      child: ListView(
      key: const PageStorageKey('amb-list-sbg'),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
                child: Text(
                  'From SBG files (SBaGen sessions). Each plays as it is made.',
                  key: const Key('sbg-intro'),
                  style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70, fontSize: 12),
                ),
              ),
            ),
            // With sessions in the list, importing and deleting are in a menu, so the list has the screen.
            if (widget.onImport != null && all.isNotEmpty)
              PopupMenuButton<String>(
                key: const Key('sbg-menu'),
                tooltip: 'Import and delete',
                enabled: widget.enabled,
                onSelected: (v) => switch (v) {
                  'folder' => _import(true),
                  'files' => _import(false),
                  'arrange' => _arrange(all),
                  'auto' => widget.onArrange?.call(null),
                  _ => _delete(all, what: 'all ${all.length} imported sessions'),
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(key: Key('sbg-import-folder'), value: 'folder', child: Text('Import a folder')),
                  const PopupMenuItem(key: Key('sbg-import-files'), value: 'files', child: Text('Import files')),
                  if (widget.onArrange != null) const PopupMenuItem(key: Key('sbg-arrange'), value: 'arrange', child: Text('Change the order')),
                  if (widget.onArrange != null && widget.state.sbgArranged)
                    const PopupMenuItem(key: Key('sbg-arrange-auto'), value: 'auto', child: Text('Order by name again')),
                  if (widget.onDelete != null) const PopupMenuItem(key: Key('sbg-delete-all'), value: 'delete', child: Text('Delete all')),
                ],
              ),
          ],
        ),
        // With nothing yet, the two ways to import are in plain sight.
        if (widget.onImport != null && all.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              key: const Key('sbg-buttons'),
              spacing: 6,
              children: [
                FilledButton.icon(
                  key: const Key('sbg-import-folder'),
                  style: _small,
                  onPressed: widget.enabled ? () => _import(true) : null,
                  icon: const Icon(Icons.folder_open_rounded, size: 16),
                  label: const Text('Import a folder'),
                ),
                OutlinedButton.icon(
                  key: const Key('sbg-import-files'),
                  style: _small,
                  onPressed: widget.enabled ? () => _import(false) : null,
                  icon: const Icon(Icons.file_open_rounded, size: 16),
                  label: const Text('Import files'),
                ),
              ],
            ),
          ),
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 24),
            child: EmptyStateAnimation(
              message: widget.onImport != null
                  ? 'No sessions yet. Import a folder of .sbg files: each subfolder becomes a group.'
                  : 'No sessions yet. They are imported on the phone that plays.',
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: TextField(
              key: const Key('sbg-search'),
              controller: _search,
              decoration: InputDecoration(
                hintText: 'Search ${all.length} sessions',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _words.isEmpty
                    ? null
                    : IconButton(
                        key: const Key('sbg-search-clear'),
                        icon: const Icon(Icons.close_rounded),
                        tooltip: 'Clear',
                        onPressed: () => setState(() {
                          _search.clear();
                          _words = '';
                        }),
                      ),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
              ),
              onChanged: (v) => setState(() => _words = v),
            ),
          ),
          _bar(theme, names, groups, words, shown),
          if (shown.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 12), child: EmptyStateAnimation(message: 'No session matches "${_words.trim()}".', compact: true)),
          ..._body(theme, names, groups, words, shown),
        ],
      ],
    ));
  }

  List<Widget> _listBody(ThemeData theme, List<String> names, Map<String, List<SbgInfo>> groups, List<String> words) => [
          for (final g in names)
            Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: PageStorageKey('sbg-group-$g-${words.isEmpty}'),
                initiallyExpanded: words.isNotEmpty || names.length == 1,
                tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                title: Row(
                  children: [
                    Expanded(child: Text(g, key: Key('sbg-group-$g'))),
                    // A marker on the group that has the session playing, to be seen while it is closed.
                    if (groups[g]!.any((s) => widget.state.active.containsKey(s.id)))
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Tooltip(
                          message: 'Playing in this group',
                          child: Icon(Icons.graphic_eq_rounded, key: Key('sbg-group-playing-$g'), size: 20, color: Colors.white),
                        ),
                      ),
                    if (widget.onGroupIcon != null)
                      IconButton(
                        key: Key('sbg-group-picture-$g'),
                        tooltip: 'Change the picture of all in $g',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.image_outlined, size: 20),
                        onPressed: widget.enabled ? () => widget.onGroupIcon!([for (final s in groups[g]!) s.id]) : null,
                      ),
                  ],
                ),
                subtitle: Text(
                  '${groups[g]!.length} session${groups[g]!.length == 1 ? '' : 's'}${groups[g]!.any((s) => widget.state.active.containsKey(s.id)) ? ' · playing now' : ''}',
                  key: Key('sbg-group-info-$g'),
                  style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
                ),
                children: [for (final s in groups[g]!) _row(context, s)],
              ),
            ),
  ];

  /// The menu of one session (the same in the list and on a tile).
  Widget _itemMenu(SbgInfo s, {bool small = false}) => PopupMenuButton<String>(
        key: Key('sbg-menu-${s.id}'),
        padding: EdgeInsets.zero,
        iconSize: small ? 18 : 24,
        constraints: small ? const BoxConstraints(minWidth: 28, minHeight: 28) : null,
        onSelected: (v) => switch (v) {
          'preview' => widget.onPreview(s.id),
          'notes' => _notes(s),
          'picture' => widget.onIcon!(s.id),
          'select' => _toggle([s.id]),
          _ => _delete([s], what: '"${s.name}"'),
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'preview', child: Text('Preview (a short version)')),
          if (widget.onIcon != null) const PopupMenuItem(value: 'picture', child: Text('Change the picture')),
          if (widget.onNotes != null) const PopupMenuItem(value: 'notes', child: Text('About this file')),
          if (widget.onDelete != null || widget.onGroupIcon != null) const PopupMenuItem(value: 'select', child: Text('Select')),
          if (widget.onDelete != null) const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      );

  String _pictureOf(SbgInfo s) {
    final sound = widget.state.sound(s.id);
    return sound == null ? sbgDefaultIcon(s.group) : ambienceIconName(sound);
  }

  /// The count, and the ways to look at the sessions (or, while selecting, what is picked and what can be done with it).
  Widget _bar(ThemeData theme, List<String> names, Map<String, List<SbgInfo>> groups, List<String> words, List<SbgInfo> shown) {
    final ids = {for (final s in widget.state.sbg) s.id};
    final n = _picked.where(ids.contains).length;
    if (_selecting) {
      final scope = [for (final s in shown) if (_open == null || _view != _SbgView.cards || s.group == _open) s];
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
        child: Row(
          children: [
            Expanded(child: Text('$n selected', key: const Key('sbg-selected-count'), style: theme.textTheme.titleSmall)),
            TextButton(
              key: const Key('sbg-select-all'),
              onPressed: () => setState(() => _picked.addAll([for (final s in scope) s.id])),
              child: const Text('All'),
            ),
            if (widget.onGroupIcon != null)
              IconButton(
                key: const Key('sbg-selected-picture'),
                tooltip: 'Change the picture of the selected',
                icon: const Icon(Icons.image_outlined),
                onPressed: n == 0 || !widget.enabled ? null : () async {
                  await widget.onGroupIcon!(_picked.where(ids.contains).toList());
                  if (mounted) _stopSelecting();
                },
              ),
            if (widget.onDelete != null)
              IconButton(
                key: const Key('sbg-selected-delete'),
                tooltip: 'Delete the selected',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: n == 0 || !widget.enabled ? null : () async {
                  final chosen = [for (final s in widget.state.sbg) if (_picked.contains(s.id)) s];
                  await _delete(chosen, what: chosen.length == 1 ? '"${chosen.first.name}"' : '${chosen.length} selected sessions');
                  if (mounted) _stopSelecting();
                },
              ),
            IconButton(key: const Key('sbg-select-done'), tooltip: 'Done', icon: const Icon(Icons.close_rounded), onPressed: _stopSelecting),
          ],
        ),
      );
    }
    Widget view(_SbgView v, IconData icon, String tip) => IconButton(
          key: Key('sbg-view-${v.name}'),
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          iconSize: 20,
          isSelected: _view == v,
          style: IconButton.styleFrom(
            foregroundColor: Colors.white70,
            backgroundColor: _view == v ? Colors.white.withValues(alpha: 0.22) : Colors.transparent,
          ),
          icon: Icon(icon, color: _view == v ? Colors.white : Colors.white70),
          onPressed: () => _setView(v),
        );
    final open = _view == _SbgView.cards && _open != null && words.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
      child: Row(
        children: [
          Expanded(
            child: Text(
              words.isEmpty ? '${widget.state.sbg.length} sessions in ${names.length} group${names.length == 1 ? '' : 's'}' : '${shown.length} found',
              key: const Key('sbg-count'),
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
            ),
          ),
          view(_SbgView.cards, Icons.folder_copy_outlined, 'Groups'),
          view(_SbgView.tiles, Icons.grid_view_rounded, 'All as tiles'),
          view(_SbgView.list, Icons.view_list_rounded, 'List'),
          if (widget.onDelete != null || widget.onGroupIcon != null)
            IconButton(
              key: const Key('sbg-select'),
              tooltip: 'Select',
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              icon: const Icon(Icons.checklist_rounded, color: Colors.white70),
              onPressed: () => setState(() => _selecting = true),
            ),
          if (open) const SizedBox.shrink(),
        ],
      ),
    );
  }

  /// What is shown under the search, by the way of looking: cards, tiles or the list.
  List<Widget> _body(ThemeData theme, List<String> names, Map<String, List<SbgInfo>> groups, List<String> words, List<SbgInfo> shown) {
    if (shown.isEmpty) return const [];
    switch (_view) {
      case _SbgView.list:
        return _listBody(theme, names, groups, words);
      case _SbgView.tiles:
        return _tilesBody(theme, names, groups);
      case _SbgView.cards:
        // A search shows the sessions that match, under their groups.
        if (words.isNotEmpty) return _tilesBody(theme, names, groups);
        final open = _open != null && groups.containsKey(_open) ? _open : null;
        if (open == null) {
          return [
            LayoutBuilder(builder: (context, c) {
              final w = _cellWidth(c.maxWidth);
              return Wrap(
                key: const Key('sbg-cards'),
                runSpacing: 6,
                children: [for (final g in names) SizedBox(width: w, child: _card(theme, g, groups[g]!, w))],
              );
            }),
          ];
        }
        return [
          Row(
            children: [
              IconButton(key: const Key('sbg-back'), tooltip: 'All groups', icon: const Icon(Icons.arrow_back_rounded), onPressed: () => setState(() => _open = null)),
              Expanded(child: _heading(theme, open, groups[open]!)),
            ],
          ),
          _tiles(theme, groups[open]!),
        ];
    }
  }

  /// How wide one tile or card is: three or more across.
  double _cellWidth(double width) => width / (widget.columns?.clamp(2, 8) ?? (width / 112).floor().clamp(3, 8));

  List<Widget> _tilesBody(ThemeData theme, List<String> names, Map<String, List<SbgInfo>> groups) => [
        for (final g in names) ...[
          Padding(padding: const EdgeInsets.only(top: 8), child: _heading(theme, g, groups[g]!)),
          _tiles(theme, groups[g]!),
        ],
      ];

  /// A group's name, how many it has, the marker when one of them plays, and its picture button.
  Widget _heading(ThemeData theme, String g, List<SbgInfo> list) {
    final playing = list.any((s) => widget.state.active.containsKey(s.id));
    return Row(
      children: [
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(g, key: Key('sbg-group-$g'), maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
              Text(
                '${list.length} session${list.length == 1 ? '' : 's'}${playing ? ' · playing now' : ''}',
                key: Key('sbg-group-info-$g'),
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
              ),
            ],
          ),
        ),
        if (playing) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(Icons.graphic_eq_rounded, key: Key('sbg-group-playing-$g'), size: 20, color: Colors.white)),
        if (widget.onGroupIcon != null)
          IconButton(
            key: Key('sbg-group-picture-$g'),
            tooltip: 'Change the picture of all in $g',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.image_outlined, size: 20),
            onPressed: widget.enabled ? () => widget.onGroupIcon!([for (final s in list) s.id]) : null,
          ),
      ],
    );
  }

  /// The square the Ambience sounds use: a see-through white one that glows with a white border while it is on.
  Widget _square(double side, Widget child, {bool on = false, bool picked = false}) => AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        width: side,
        height: side,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: on || picked ? 0.28 : 0.18),
          borderRadius: BorderRadius.circular(side * 0.3),
          border: on || picked ? Border.all(color: Colors.white, width: 3) : null,
          boxShadow: [if (on) BoxShadow(color: Colors.white.withValues(alpha: 0.35), blurRadius: side * 0.28, spreadRadius: 1)],
        ),
        child: Center(child: child),
      );

  /// A group as a card: the picture of its first session, how many it has, and a marker when one plays.
  Widget _card(ThemeData theme, String g, List<SbgInfo> list, double w) {
    final side = w - 20;
    final playing = list.any((s) => widget.state.active.containsKey(s.id));
    final picked = list.every((s) => _picked.contains(s.id));
    return InkWell(
      key: Key('sbg-card-$g'),
      borderRadius: BorderRadius.circular(18),
      onTap: _selecting ? () => _toggle([for (final s in list) s.id]) : () => setState(() => _open = g),
      onLongPress: widget.onDelete != null || widget.onGroupIcon != null ? () => _toggle([for (final s in list) s.id]) : null,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                _square(side, AmbiencePicture(_pictureOf(list.first), size: side * 0.47, color: Colors.white), on: playing, picked: _selecting && picked),
                if (playing) const Positioned(top: 6, left: 8, child: Icon(Icons.graphic_eq_rounded, size: 16, color: Colors.white)),
                Positioned(
                  right: 8,
                  bottom: 6,
                  child: Text('${list.length}', key: Key('sbg-card-count-$g'), style: theme.textTheme.labelMedium),
                ),
                if (_selecting)
                  Positioned(top: 4, right: 6, child: Icon(picked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 20)),
              ],
            ),
            const SizedBox(height: 2),
            Text(g, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _tiles(ThemeData theme, List<SbgInfo> list) => LayoutBuilder(builder: (context, c) {
        final w = _cellWidth(c.maxWidth);
        return Wrap(
          key: const Key('sbg-tiles'),
          runSpacing: 6,
          children: [for (final s in list) SizedBox(width: w, child: _tile(theme, s, w))],
        );
      });

  /// A session as a tile, like a sound: tap to play or stop, hold to select, the corner menu for the rest.
  Widget _tile(ThemeData theme, SbgInfo s, double w) {
    final side = w - 20;
    final on = widget.state.active.containsKey(s.id);
    final left = on ? widget.state.onceLeft : null;
    if (!on) {
      _total.remove(s.id);
    } else if (left != null && left > (_total[s.id] ?? 0)) {
      _total[s.id] = left;
    }
    final picked = _picked.contains(s.id);
    return Semantics(
      button: true,
      selected: on,
      label: '${s.name}, ${s.minutes} minutes',
      child: InkWell(
        key: Key('sbg-tile-${s.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: _selecting ? () => _toggle([s.id]) : (widget.enabled ? () => on ? widget.onStop(s.id) : widget.onPlay(s.id) : null),
        onLongPress: widget.onDelete != null || widget.onGroupIcon != null ? () => _toggle([s.id]) : null,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  _square(side, AmbiencePicture(_pictureOf(s), key: Key('sbg-picture-${s.id}'), size: side * 0.47, color: Colors.white), on: on, picked: picked),
                  if (on) const Positioned(top: 6, left: 8, child: Icon(Icons.graphic_eq_rounded, key: Key('sbg-playing'), size: 16, color: Colors.white)),
                  Positioned(
                    right: 8,
                    bottom: 6,
                    child: Text('${s.minutes}\u2032', key: Key('sbg-info-${s.id}'), style: theme.textTheme.labelSmall),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: _selecting
                        ? Padding(padding: const EdgeInsets.all(4), child: Icon(picked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, key: Key('sbg-check-${s.id}'), size: 20))
                        : _itemMenu(s, small: true),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(s.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(fontWeight: on ? FontWeight.bold : null)),
              if (s.strength.isNotEmpty)
                Text(s.strength, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelSmall?.copyWith(color: Colors.white60)),
              if (on) ...[
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  key: Key('sbg-progress-${s.id}'),
                  value: left == null || (_total[s.id] ?? 0) == 0 ? null : (1 - left / _total[s.id]!).clamp(0.0, 1.0),
                ),
                if (left != null) Text('${_clock(left)} left', key: Key('sbg-left-${s.id}'), style: theme.textTheme.labelSmall),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, SbgInfo s) {
    final theme = Theme.of(context);
    final on = widget.state.active.containsKey(s.id);
    final left = on ? widget.state.onceLeft : null;
    if (!on) {
      _total.remove(s.id);
    } else if (left != null && left > (_total[s.id] ?? 0)) {
      _total[s.id] = left;
    }
    final picked = _picked.contains(s.id);
    return Card(
      key: Key('sbg-row-${s.id}'),
      color: Colors.white.withValues(alpha: on || picked ? 0.22 : 0.1),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: picked ? const BorderSide(color: Colors.white, width: 2) : BorderSide.none),
      margin: const EdgeInsets.only(bottom: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
        child: Column(
          children: [
            ListTile(
              dense: true,
              onTap: _selecting ? () => _toggle([s.id]) : null,
              onLongPress: widget.onDelete != null || widget.onGroupIcon != null ? () => _toggle([s.id]) : null,
              contentPadding: const EdgeInsets.only(left: 4, right: 0),
              leading: Builder(builder: (context) {
                final sound = widget.state.sound(s.id);
                return AmbiencePicture(sound == null ? sbgDefaultIcon(s.group) : ambienceIconName(sound), key: Key('sbg-picture-${s.id}'), size: 30, color: Colors.white);
              }),
              title: Row(
                children: [
                  if (on) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.graphic_eq_rounded, key: Key('sbg-playing'), size: 18)),
                  Expanded(
                    child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: on ? const TextStyle(fontWeight: FontWeight.bold) : null),
                  ),
                ],
              ),
              subtitle: Text(
                '${s.minutes} min${s.strength.isEmpty ? '' : ' · ${s.strength}'} · ${s.stages} step${s.stages == 1 ? '' : 's'}',
                key: Key('sbg-info-${s.id}'),
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
              ),
              trailing: _selecting
                  ? Icon(picked ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, key: Key('sbg-check-${s.id}'))
                  : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  on
                      ? IconButton.filled(
                          key: Key('sbg-stop-${s.id}'),
                          style: _roundStyle(theme),
                          tooltip: 'Stop',
                          onPressed: widget.enabled ? () => widget.onStop(s.id) : null,
                          icon: const Icon(Icons.stop_rounded))
                      : IconButton.filled(
                          key: Key('sbg-play-${s.id}'),
                          style: _roundStyle(theme),
                          tooltip: 'Play',
                          onPressed: widget.enabled ? () => widget.onPlay(s.id) : null,
                          icon: const Icon(Icons.play_arrow_rounded)),
                  _itemMenu(s),
                ],
              ),
            ),
            if (on)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LinearProgressIndicator(
                      key: Key('sbg-progress-${s.id}'),
                      value: left == null || (_total[s.id] ?? 0) == 0 ? null : (1 - left / _total[s.id]!).clamp(0.0, 1.0),
                    ),
                    if (left != null)
                      Text('${_clock(left)} left', key: Key('sbg-left-${s.id}'), style: theme.textTheme.labelSmall),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The order being set: the groups, and the sessions of each. Every move is sent on at once.
class _SbgOrder {
  _SbgOrder(this.names, this.groups, this.send);

  final List<String> names;
  final Map<String, List<SbgInfo>> groups;
  final Future<void> Function(List<String> ids) send;

  Future<void> save() => send([for (final g in names) for (final s in groups[g]!) s.id]);
}

/// The groups, to drag into order; tapping one opens its sessions.
class _SbgGroupsOrder extends StatefulWidget {
  const _SbgGroupsOrder(this.order);

  final _SbgOrder order;

  @override
  State<_SbgGroupsOrder> createState() => _SbgGroupsOrderState();
}

class _SbgGroupsOrderState extends State<_SbgGroupsOrder> {
  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    return Scaffold(
      appBar: AppBar(title: const Text('Order of the groups')),
      body: ReorderableListView.builder(
        key: const Key('sbg-order-groups'),
        buildDefaultDragHandles: false,
        header: const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text('Drag a handle to change the order. Tap a group to order its sessions.'),
        ),
        itemCount: o.names.length,
        onReorder: (from, to) {
          setState(() => o.names.insert(to > from ? to - 1 : to, o.names.removeAt(from)));
          o.save();
        },
        itemBuilder: (context, i) {
          final g = o.names[i];
          return ListTile(
            key: ValueKey('sbg-order-group-$g'),
            title: Text(g, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${o.groups[g]!.length} session${o.groups[g]!.length == 1 ? '' : 's'}'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _SbgSessionsOrder(o, g))),
            trailing: ReorderableDragStartListener(
              index: i,
              child: Padding(
                key: ValueKey('sbg-order-drag-$g'),
                padding: const EdgeInsets.all(12),
                child: const Icon(Icons.drag_handle_rounded),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The sessions of one group, to drag into order.
class _SbgSessionsOrder extends StatefulWidget {
  const _SbgSessionsOrder(this.order, this.group);

  final _SbgOrder order;
  final String group;

  @override
  State<_SbgSessionsOrder> createState() => _SbgSessionsOrderState();
}

class _SbgSessionsOrderState extends State<_SbgSessionsOrder> {
  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final list = o.groups[widget.group]!;
    return Scaffold(
      appBar: AppBar(title: Text(widget.group, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ReorderableListView.builder(
        key: const Key('sbg-order-sessions'),
        buildDefaultDragHandles: false,
        itemCount: list.length,
        onReorder: (from, to) {
          setState(() => list.insert(to > from ? to - 1 : to, list.removeAt(from)));
          o.save();
        },
        itemBuilder: (context, i) {
          final s = list[i];
          return ListTile(
            key: ValueKey('sbg-order-session-${s.id}'),
            title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: s.strength.isEmpty ? null : Text(s.strength),
            trailing: ReorderableDragStartListener(
              index: i,
              child: Padding(
                key: ValueKey('sbg-order-sdrag-${s.id}'),
                padding: const EdgeInsets.all(12),
                child: const Icon(Icons.drag_handle_rounded),
              ),
            ),
          );
        },
      ),
    );
  }
}
