/// Karaoke on the TV, chosen with the remote: the songs of the phone (a number or some words in the box), OK sings one now, the small
/// button reserves it. The phone keeps the songs and the waiting list; the sound and the words are the TV's (see tv_karaoke_host.dart).
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/skin.dart';
import 'tv_display_server.dart';
import 'tv_models.dart';
import 'tv_widgets.dart';

class TvKaraoke extends StatefulWidget {
  const TvKaraoke({super.key, required this.display, required this.onAsk, required this.onSing, this.searchDelay = const Duration(milliseconds: 400)});

  final TvDisplay display;
  final void Function(String what, [Map<String, Object?> more]) onAsk;

  /// Sing (`kplay`) or reserve (`kreserve`) the song with this number.
  /// `typed`: the id is a number typed on the TV, which the phone may read as a Reyna number.
  final void Function(String what, String id, {bool typed}) onSing;
  final Duration searchDelay;

  @override
  State<TvKaraoke> createState() => TvKaraokeState();
}

class TvKaraokeState extends State<TvKaraoke> {
  final _text = TextEditingController();
  final _box = FocusNode(debugLabel: 'tv-karaoke-box');
  Timer? _wait;
  String _q = '';
  String _said = '';

  String get _key => 'karaoke|$_q';

  @override
  void initState() {
    super.initState();
    widget.display.typed.addListener(_phoneTyped);
    _ask();
  }

  @override
  void dispose() {
    widget.display.typed.removeListener(_phoneTyped);
    _wait?.cancel();
    _text.dispose();
    _box.dispose();
    super.dispose();
  }

  /// A key of a keyboard on the TV was typed somewhere else on the screen: it goes into the box, and the box takes the rest.
  void typeFromKeys(String c) {
    final q = '${_text.text}$c';
    _text.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
    _box.requestFocus();
    _changed(q);
  }

  /// Enter in the box: a number reserves that song (it sings at once when nothing does), words the first song found.
  void _submitted(String text) {
    final q = text.trim();
    final String id;
    final String title;
    final typed = RegExp(r'^\d+$').hasMatch(q);
    if (typed) {
      // The phone turns the typed number into a song: ours, or the Reyna number when that setting is on.
      final n = int.parse(q);
      id = '$n';
      final shown = widget.display.lists[_key]?.cards.where((c) => int.tryParse(c.sub.split(' ').first) == n).firstOrNull;
      title = shown?.title ?? 'song $q';
    } else {
      final first = widget.display.lists[_key]?.cards.firstOrNull;
      if (first == null) return;
      id = first.id;
      title = first.title;
    }
    widget.onSing('kreserve', id, typed: typed);
    setState(() => _said = 'Reserved: $title');
    _text.clear();
    _changed('');
  }

  void _phoneTyped() {
    final q = widget.display.typed.value;
    if (_text.text == q) return;
    _text.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
    _changed(q);
  }

  void _ask() {
    if (widget.display.lists.containsKey(_key)) return;
    widget.display.lists[_key] = TvList();
    widget.onAsk('klist', {'q': _q, 'offset': 0});
  }

  void _changed(String q) {
    _wait?.cancel();
    _wait = Timer(widget.searchDelay, () {
      if (!mounted) return;
      setState(() => _q = q.trim());
      _ask();
    });
  }

  void _more(TvList list) {
    if (list.loading || list.cards.length >= list.total) return;
    list.loading = true;
    widget.onAsk('klist', {'q': _q, 'offset': list.cards.length});
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.display;
    final skin = d.skin;
    final ink = tvInk(skin);
    final list = d.lists[_key];
    return Column(
      key: const Key('tv-karaoke'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: TvLeaveWithArrows(controller: _text, child: TextField(
              key: const Key('tv-karaoke-search'),
              controller: _text,
              focusNode: _box,
              onChanged: _changed,
              onSubmitted: _submitted,
              textInputAction: TextInputAction.search,
              style: TextStyle(color: ink, fontSize: 34),
              cursorColor: skin.primary,
              decoration: InputDecoration(
                hintText: 'A song number, a title or a singer',
                hintStyle: TextStyle(color: ink.withValues(alpha: 0.5)),
                prefixIcon: Icon(Icons.search_rounded, color: ink, size: 36),
                filled: true,
                fillColor: skin.surfaceHigh,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(skin.cardRadius), borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(skin.cardRadius), borderSide: BorderSide(color: skin.primary, width: 4)),
              ),
            )),
          ),
          const SizedBox(width: 18),
          TvFocus(
            key: const Key('tv-karaoke-type-on-phone'),
            skin: skin,
            radius: 40,
            onPressed: () => widget.onAsk('typing'),
            builder: (_, __, c) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.phone_android_rounded, color: c, size: 30), const SizedBox(width: 10), Text('Type on the phone', style: TextStyle(color: c, fontSize: 26, fontWeight: FontWeight.w700))]),
          ),
        ]),
        if (_said.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_said, key: const Key('tv-karaoke-said'), style: TextStyle(color: skin.primary, fontSize: 26, fontWeight: FontWeight.w700))),
        const SizedBox(height: 20),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _pane(list, skin, ink)),
            if (d.kNow != null || d.kNext.isNotEmpty) ...[const SizedBox(width: 24), SizedBox(width: 520, child: _waiting(d, skin, ink))],
          ]),
        ),
      ],
    );
  }

  static const _shown = 8;

  /// What is singing and what waits.
  Widget _waiting(TvDisplay d, Skin skin, Color ink) {
    Widget line(String text, {bool strong = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: strong ? 1 : 0.8), fontSize: strong ? 26 : 22, fontWeight: strong ? FontWeight.w800 : FontWeight.w500)),
        );
    return Container(
      key: const Key('tv-karaoke-waiting'),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: skin.surface, borderRadius: BorderRadius.circular(skin.cardRadius)),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (d.kNow != null) ...[
            Text('Singing now', style: TextStyle(color: skin.primary, fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            line(d.kNow!, strong: true),
            const SizedBox(height: 10),
          ],
          Text(d.kNext.isEmpty ? 'Nothing waiting' : 'Waiting (${d.kNext.length})', style: TextStyle(color: skin.primary, fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          // The arrows do not reach this list: what does not fit is counted.
          for (var i = 0; i < d.kNext.length && i < _shown; i++) line('${i + 1}.  ${d.kNext[i]}'),
          if (d.kNext.length > _shown) line('and ${d.kNext.length - _shown} more'),
        ]),
      ),
    );
  }

  Widget _pane(TvList? list, Skin skin, Color ink) {
    if (list == null || list.cards.isEmpty) {
      final empty = list != null && !list.loading;
      return Text(empty ? 'No song found.' : 'Looking…', key: const Key('tv-karaoke-empty'), style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 30));
    }
    return ListView.builder(
      key: const Key('tv-karaoke-rows'),
      itemCount: list.cards.length,
      itemBuilder: (context, i) {
        if (i >= list.cards.length - 12) _more(list);
        final c = list.cards[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(
              child: TvFocus(
                key: Key('tv-karaoke-item-$i'),
                skin: skin,
                padding: const EdgeInsets.all(8),
                onPressed: () => widget.onSing('kplay', c.id),
                builder: (_, __, ink) => Row(children: [
                  Icon(Icons.mic_rounded, color: ink, size: 40),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 28, fontWeight: FontWeight.w700)),
                      Text(c.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 22)),
                    ]),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 10),
            Tooltip(
              message: 'Reserve',
              child: TvFocus(
                key: Key('tv-karaoke-reserve-$i'),
                skin: skin,
                circle: true,
                onPressed: () {
                  widget.onSing('kreserve', c.id);
                  setState(() => _said = 'Reserved: ${c.title}');
                },
                builder: (_, __, ink) => SizedBox(width: 72, height: 72, child: Icon(Icons.playlist_add_rounded, size: 36, color: ink)),
              ),
            ),
          ]),
        );
      },
    );
  }
}
