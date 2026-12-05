import 'package:flutter/material.dart';

import '../karaoke/lyric_stage.dart';

/// Chooses what the full-screen lyrics show: one row for each part, with a switch for the phone upright and one for sideways.
class StagePartsPanel extends StatelessWidget {
  const StagePartsPanel({super.key, required this.upright, required this.sideways, required this.onUpright, required this.onSideways});

  final StageParts upright;
  final StageParts sideways;
  final ValueChanged<StageParts> onUpright;
  final ValueChanged<StageParts> onSideways;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const Key('stage-parts'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.tune_rounded),
          title: const Text('What the full-screen lyrics show'),
          subtitle: const Text('Choose each part, for the phone upright and for sideways. It is the same for the player and for karaoke (a part that a screen does not have is simply not there).'),
        ),
        Row(
          children: [
            const Spacer(),
            SizedBox(width: 72, child: Text('Upright', textAlign: TextAlign.center, style: theme.textTheme.labelSmall)),
            SizedBox(width: 72, child: Text('Sideways', textAlign: TextAlign.center, style: theme.textTheme.labelSmall)),
          ],
        ),
        for (final part in StagePart.values)
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(part.label),
                      Text(part.help, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
              SizedBox(width: 72, child: Switch(key: Key('stage-part-upright-${part.name}'), value: upright.has(part), onChanged: (v) => onUpright(upright.toggled(part, v)))),
              SizedBox(width: 72, child: Switch(key: Key('stage-part-sideways-${part.name}'), value: sideways.has(part), onChanged: (v) => onSideways(sideways.toggled(part, v)))),
            ],
          ),
      ],
    );
  }
}
