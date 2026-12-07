import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/skin.dart';
import 'web_app.dart' show webStorageProvider;

/// The look of the web page: one of the app's skins, kept in this browser.
final webSkinProvider = StateProvider<Skin>((ref) => Skin.byId(ref.watch(webStorageProvider).skinId));

/// The button in the top bar that lists the skins; the page changes colors at once.
class WebSkinButton extends ConsumerWidget {
  const WebSkinButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(webSkinProvider);
    return PopupMenuButton<Skin>(
      key: const Key('web-skin'),
      tooltip: 'Skin: ${current.name}',
      icon: const Icon(Icons.palette_outlined),
      onSelected: (skin) => _wear(ref, skin),
      itemBuilder: (_) => [
        for (final skin in Skin.builtIns) PopupMenuItem(key: ValueKey('web-skin-${skin.id}'), value: skin, child: _SkinRow(skin, chosen: skin.id == current.id)),
      ],
    );
  }
}

void _wear(WidgetRef ref, Skin skin) {
  ref.read(webSkinProvider.notifier).state = skin;
  ref.read(webStorageProvider).setSkinId(skin.id);
}

class _SkinRow extends StatelessWidget {
  const _SkinRow(this.skin, {required this.chosen});

  final Skin skin;
  final bool chosen;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: skin.outline),
              gradient: LinearGradient(colors: [skin.background, skin.primary], stops: const [0.5, 0.5], begin: Alignment.topLeft, end: Alignment.bottomRight),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(skin.name)),
          if (chosen) const Icon(Icons.check_rounded, size: 18),
        ],
      );
}

/// A button of the top bar with its words where there is room, and only its picture where there is not.
class TopBarButton extends StatelessWidget {
  const TopBarButton({super.key, required this.icon, required this.label, required this.tooltip, required this.onPressed});

  static const wordsFrom = 1200.0;

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => MediaQuery.sizeOf(context).width < wordsFrom
      ? IconButton.filledTonal(tooltip: tooltip, onPressed: onPressed, icon: Icon(icon))
      : Tooltip(message: tooltip, child: FilledButton.tonalIcon(onPressed: onPressed, icon: Icon(icon, size: 18), label: Text(label)));
}

/// One line of the ⋮ at the top of the page.
class WebMenuItem {
  const WebMenuItem({required this.key, required this.icon, required this.label, required this.run});

  final Key key;
  final IconData icon;
  final String label;
  final VoidCallback run;
}

/// The ⋮ of the top bar: what is used now and then, each with its name. *Skin* is always its last line.
class WebMoreButton extends ConsumerWidget {
  const WebMoreButton({super.key, this.items = const []});

  final List<WebMenuItem> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skins = WebMenuItem(
      key: const Key('web-skin-menu'),
      icon: Icons.palette_outlined,
      label: 'Colors (skin)',
      run: () async {
        final chosen = await showDialog<Skin>(
          context: context,
          builder: (context) => SimpleDialog(
            title: const Text('Skin'),
            children: [
              for (final skin in Skin.builtIns)
                SimpleDialogOption(key: ValueKey('web-skin-${skin.id}'), onPressed: () => Navigator.pop(context, skin), child: _SkinRow(skin, chosen: skin.id == ref.read(webSkinProvider).id)),
            ],
          ),
        );
        if (chosen != null) _wear(ref, chosen);
      },
    );
    return PopupMenuButton<WebMenuItem>(
      key: const Key('web-more'),
      tooltip: 'More',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (item) => item.run(),
      itemBuilder: (_) => [
        for (final item in [...items, skins])
          PopupMenuItem(key: item.key, value: item, child: Row(children: [Icon(item.icon), const SizedBox(width: 12), Text(item.label)])),
      ],
    );
  }
}
