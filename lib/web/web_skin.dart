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
      onSelected: (skin) {
        ref.read(webSkinProvider.notifier).state = skin;
        ref.read(webStorageProvider).setSkinId(skin.id);
      },
      itemBuilder: (_) => [
        for (final skin in Skin.builtIns)
          PopupMenuItem(
            key: ValueKey('web-skin-${skin.id}'),
            value: skin,
            child: Row(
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
                if (skin.id == current.id) const Icon(Icons.check_rounded, size: 18),
              ],
            ),
          ),
      ],
    );
  }
}
