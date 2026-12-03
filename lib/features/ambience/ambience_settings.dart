/// The Ambience settings window: everything that can be set for Ambience, in groups with plain names, and
/// a search box.
library;

import 'package:flutter/material.dart';

import '../../core/widgets/empty_state.dart';

/// One setting (or one thing to do): what it is, what it is now, and what tapping it does.
class AmbienceSettingItem {
  const AmbienceSettingItem({
    required this.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.closes = false,
    this.keywords = '',
  });

  final String key;
  final IconData icon;
  final String title;

  /// What it is set to now, or what it does.
  final String subtitle;

  /// Words other than the title that should find it in the search box.
  final String keywords;

  /// Closes this window first (for what shows its result on the Ambience page, or opens a page of its own).
  final bool closes;

  final Future<void> Function() onTap;

  bool matches(String words) {
    final text = '$title $subtitle $keywords'.toLowerCase();
    return words.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(text.contains);
  }
}

class AmbienceSettingGroup {
  const AmbienceSettingGroup(this.title, this.items, {this.note});

  final String title;
  final List<AmbienceSettingItem> items;

  /// A line under the group's name.
  final String? note;
}

class AmbienceSettingsScreen extends StatefulWidget {
  const AmbienceSettingsScreen({super.key, required this.groups});

  /// Read each time the window is drawn, so what is shown is what is set now.
  final List<AmbienceSettingGroup> Function() groups;

  @override
  State<AmbienceSettingsScreen> createState() => _AmbienceSettingsScreenState();
}

class _AmbienceSettingsScreenState extends State<AmbienceSettingsScreen> {
  final _search = TextEditingController();
  String _words = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _tap(AmbienceSettingItem item) async {
    if (item.closes) {
      Navigator.pop(context);
      await item.onTap();
      return;
    }
    await item.onTap();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final searching = _words.trim().isNotEmpty;
    final shown = [
      for (final g in widget.groups())
        if (g.items.where((i) => !searching || i.matches(_words)).toList() case final items when items.isNotEmpty)
          AmbienceSettingGroup(g.title, items, note: searching ? null : g.note),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Ambience settings')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: TextField(
                key: const Key('amb-settings-search'),
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search the settings',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _words.isEmpty
                      ? null
                      : IconButton(
                          key: const Key('amb-settings-search-clear'),
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _search.clear();
                            setState(() => _words = '');
                          },
                        ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _words = v),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: EmptyStateAnimation(message: 'No setting matches "${_words.trim()}".', compact: true))
                  // Everything is built at once (there are only a few dozen), so any setting can be reached.
                  : SingleChildScrollView(
                      key: const PageStorageKey('amb-settings-list'),
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final g in shown) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
                            child: Text(g.title,
                                key: ValueKey('amb-settings-group-${g.title}'),
                                style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
                          ),
                          if (g.note != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
                              child: Text(g.note!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                            ),
                          Card(
                            margin: EdgeInsets.zero,
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (final (i, item) in g.items.indexed) ...[
                                  if (i > 0) const Divider(height: 1, indent: 56),
                                  ListTile(
                                    key: Key(item.key),
                                    leading: Icon(item.icon),
                                    title: Text(item.title),
                                    subtitle: Text(item.subtitle),
                                    trailing: item.closes ? const Icon(Icons.chevron_right_rounded) : null,
                                    onTap: () => _tap(item),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
