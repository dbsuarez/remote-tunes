/// "Where should the music play?": the one choice both web pages offer (the one on the internet and the
/// one a phone serves), in the same words and the same order.
library;

import 'package:flutter/material.dart';

enum PlayMode { phone, sync, standalone }

/// Whose songs, when this computer plays on its own.
enum PlayFrom { phone, cloud, files }

@immutable
class PlayChoice {
  const PlayChoice(this.mode, [this.from = PlayFrom.phone]);

  static const onPhone = PlayChoice(PlayMode.phone);
  static const inSync = PlayChoice(PlayMode.sync);

  final PlayMode mode;
  final PlayFrom from;

  bool get standalone => mode == PlayMode.standalone;

  /// How it is remembered, and carried from one page to the other.
  String get code => standalone ? 'standalone:${from.name}' : mode.name;

  static PlayChoice? fromCode(String? code) {
    if (code == null) return null;
    if (code == PlayMode.phone.name) return onPhone;
    if (code == PlayMode.sync.name) return inSync;
    for (final f in PlayFrom.values) {
      if (code == 'standalone:${f.name}') return PlayChoice(PlayMode.standalone, f);
    }
    return null;
  }

  /// After "Playing on:".
  String get label => switch (mode) {
        PlayMode.phone => 'Phone',
        PlayMode.sync => 'This computer, in-sync',
        PlayMode.standalone => switch (from) {
            PlayFrom.phone => 'This computer, phone songs',
            PlayFrom.cloud => 'This computer, Cloud',
            PlayFrom.files => 'This computer, its files',
          },
      };

  @override
  bool operator ==(Object other) => other is PlayChoice && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => code;
}

/// Why a choice cannot be taken here and now (null: it can).
typedef WhyNot = String? Function(PlayChoice choice);

const _sources = {PlayFrom.phone: 'Phone', PlayFrom.cloud: 'Cloud', PlayFrom.files: 'Files on this computer'};

class PlayWherePicker extends StatelessWidget {
  const PlayWherePicker({super.key, required this.value, required this.onChanged, required this.whyNot});

  final PlayChoice value;
  final ValueChanged<PlayChoice> onChanged;
  final WhyNot whyNot;

  /// The standalone choice a tap on its card takes: the source in use if it can be, else the first that can.
  PlayChoice? get _standalone {
    final order = [if (value.standalone) value.from, ...PlayFrom.values];
    for (final f in order) {
      final choice = PlayChoice(PlayMode.standalone, f);
      if (whyNot(choice) == null) return choice;
    }
    return null;
  }

  Widget _card(BuildContext context, {required Key key, required String title, required String says, required bool chosen, required PlayChoice? take, String? why, Widget? under}) {
    final theme = Theme.of(context);
    final off = take == null;
    final faded = off ? theme.disabledColor : null;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: chosen ? theme.colorScheme.secondaryContainer : theme.colorScheme.surfaceContainerHigh,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12),
        onTap: off ? null : () => onChanged(take),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(chosen ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: faded ?? theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall?.copyWith(color: faded)),
                    const SizedBox(height: 2),
                    Text(says, style: theme.textTheme.bodySmall?.copyWith(color: faded)),
                    if (why != null) ...[const SizedBox(height: 4), Text(why, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error))],
                    if (under != null) ...[const SizedBox(height: 8), under],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final standalone = _standalone;
    // Each reason once: the phone choices usually share it.
    final said = <String>{};
    String? once(String? why) => why != null && said.add(why) ? why : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _card(context,
            key: const Key('where-phone'),
            title: 'On the phone',
            says: 'This page is only the remote.',
            chosen: value == PlayChoice.onPhone,
            take: whyNot(PlayChoice.onPhone) == null ? PlayChoice.onPhone : null,
            why: once(whyNot(PlayChoice.onPhone))),
        _card(context,
            key: const Key('where-sync'),
            title: 'On this computer, in-sync with the phone',
            says: 'Same queue. Buttons work on both. Needs the same Wi-Fi.',
            chosen: value == PlayChoice.inSync,
            take: whyNot(PlayChoice.inSync) == null ? PlayChoice.inSync : null,
            why: once(whyNot(PlayChoice.inSync))),
        _card(context,
            key: const Key('where-standalone'),
            title: 'On this computer, standalone',
            says: 'Its own queue. The phone is not touched.',
            chosen: value.standalone,
            take: standalone,
            under: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('Songs from:', style: Theme.of(context).textTheme.bodySmall),
                    for (final MapEntry(key: from, value: name) in _sources.entries)
                      ChoiceChip(
                        key: Key('where-from-${from.name}'),
                        label: Text(name),
                        selected: value.standalone && value.from == from,
                        tooltip: whyNot(PlayChoice(PlayMode.standalone, from)),
                        onSelected: whyNot(PlayChoice(PlayMode.standalone, from)) == null ? (_) => onChanged(PlayChoice(PlayMode.standalone, from)) : null,
                      ),
                  ],
                ),
                for (final from in PlayFrom.values)
                  if (once(whyNot(PlayChoice(PlayMode.standalone, from))) case final why?)
                    Padding(padding: const EdgeInsets.only(top: 4), child: Text('${_sources[from]}: $why', style: Theme.of(context).textTheme.bodySmall)),
              ],
            )),
      ],
    );
  }
}

/// The picker with its question and the "ask every time" box: the start of a page, or inside a dialog.
class PlayWhereForm extends StatefulWidget {
  const PlayWhereForm({super.key, required this.value, required this.onChanged, required this.whyNot, required this.ask, required this.onAsk});

  final PlayChoice value;
  final ValueChanged<PlayChoice> onChanged;
  final WhyNot whyNot;
  final bool ask;
  final ValueChanged<bool> onAsk;

  @override
  State<PlayWhereForm> createState() => _PlayWhereFormState();
}

class _PlayWhereFormState extends State<PlayWhereForm> {
  late PlayChoice _value = widget.value;
  late bool _ask = widget.ask;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Where should the music play?', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          PlayWherePicker(
            value: _value,
            whyNot: widget.whyNot,
            onChanged: (v) {
              setState(() => _value = v);
              widget.onChanged(v);
            },
          ),
          CheckboxListTile(
            key: const Key('where-ask'),
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Ask me every time I open this page'),
            value: _ask,
            onChanged: (v) {
              setState(() => _ask = v ?? false);
              widget.onAsk(_ask);
            },
          ),
        ],
      );
}

/// The dialog behind "Playing on:". Null when nothing was chosen.
Future<PlayChoice?> showPlayWhere(BuildContext context, {required PlayChoice current, required WhyNot whyNot, required bool ask, required ValueChanged<bool> onAsk}) {
  var chosen = current;
  return showDialog<PlayChoice>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('where-dialog'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(child: PlayWhereForm(value: current, onChanged: (v) => chosen = v, whyNot: whyNot, ask: ask, onAsk: onAsk)),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('where-ok'), onPressed: () => Navigator.pop(context, chosen), child: const Text('OK')),
      ],
    ),
  );
}

/// At the top of every page: where it plays now; pressing it asks again.
class PlayWhereButton extends StatelessWidget {
  const PlayWhereButton({super.key, required this.choice, required this.onPressed});

  final PlayChoice choice;
  final VoidCallback? onPressed;

  static const wordsFrom = 1100.0;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(choice.mode == PlayMode.phone ? Icons.phone_android_rounded : Icons.speaker_rounded, size: 18);
    final words = MediaQuery.sizeOf(context).width >= wordsFrom;
    return Tooltip(
      message: 'Playing on: ${choice.label}. Press to change.',
      child: FilledButton.tonal(
        key: const Key('play-where'),
        onPressed: onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [icon, if (words) ...[const SizedBox(width: 8), Text('Playing on: ${choice.label}')], const Icon(Icons.arrow_drop_down_rounded)],
        ),
      ),
    );
  }
}
