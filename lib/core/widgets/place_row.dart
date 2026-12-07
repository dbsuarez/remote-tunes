/// One row of "Where should the music play?": the same on the phone and on the web page.
library;

import 'package:flutter/material.dart';

class PlaceRow extends StatelessWidget {
  const PlaceRow({super.key, required this.icon, required this.title, this.says, this.chosen = false, this.onTap, this.why, this.under, this.trailing});

  final IconData icon;
  final String title;
  final String? says;

  /// Where the music plays now: it carries the check mark.
  final bool chosen;

  /// Null: it cannot be had.
  final VoidCallback? onTap;

  /// Why it cannot, said under it.
  final String? why;

  /// More choices that belong to this row.
  final Widget? under;

  /// In place of the check mark (a switch, a button).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      enabled: onTap != null,
      selected: chosen,
      selectedTileColor: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
      onTap: onTap,
      leading: Icon(icon),
      title: Text(title),
      subtitle: says == null && why == null && under == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (says != null) Text(says!),
                if (why != null) Text(why!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
                if (under != null) Padding(padding: const EdgeInsets.only(top: 8), child: under),
              ],
            ),
      trailing: trailing ?? (chosen ? const Icon(Icons.check_rounded) : null),
    );
  }
}
