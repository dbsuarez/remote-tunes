/// The TV's home screen and search: rows of cards (Tube-oke lists, playlists of the phone, recent songs) to choose with the remote,
/// and a search box that is typed on the TV's own keyboard or on the phone. The TV only shows; the phone answers and plays.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/skin.dart';
import 'tv_display_server.dart';
import 'tv_karaoke.dart';
import 'tv_library.dart';
import 'tv_models.dart';
import 'tv_widgets.dart';

class TvHome extends StatefulWidget {
  const TvHome({super.key, this.onSing, this.onLog, this.onNowPlaying, this.onDisconnect, required this.display, required this.onAsk, this.registerBack, this.searchDelay = const Duration(milliseconds: 450)});

  final TvDisplay display;

  /// Asks the phone (see `TvFrom.ask`).
  final void Function(String what, [Map<String, Object?> more]) onAsk;
  final void Function(bool Function()? closeFirst)? registerBack;

  /// Goes back to the song that is playing (null: none is).
  final VoidCallback? onNowPlaying;

  /// Lets the phone go (null: no such button).
  final VoidCallback? onDisconnect;

  /// Send log was pressed (null: no such button).
  final VoidCallback? onLog;

  /// Sing (`kplay`) or reserve (`kreserve`) a karaoke song of the phone.
  final void Function(String what, String id, {bool typed})? onSing;

  /// How long after the last letter the search is asked.
  final Duration searchDelay;

  @override
  State<TvHome> createState() => _TvHomeState();
}

class _TvHomeState extends State<TvHome> {
  bool _searching = false;
  late bool _library = widget.display.lastTab == 'library';
  late bool _karaoke = (widget.display.lastTab ?? (widget.display.lastKaraoke ? 'karaoke' : 'home')) == 'karaoke';
  bool Function()? _libBack;
  final _text = TextEditingController();
  Timer? _wait;
  String _asked = '';

  final _karaokeTab = GlobalKey<TvKaraokeState>();

  /// A keyboard on the TV: a number typed anywhere opens the Karaoke tab and goes into its box (so does any letter while that tab is
  /// open). A text box that has the ring types for itself.
  KeyEventResult _typed(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || widget.display.partyOn) return KeyEventResult.ignored;
    final inBox = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    if (inBox) return KeyEventResult.ignored;
    final c = tvDigitOf(event.logicalKey) ?? (_karaoke && event.character != null && RegExp(r'^[a-zA-Z]$').hasMatch(event.character!) ? event.character : null);
    if (c == null) return KeyEventResult.ignored;
    if (!_karaoke) {
      setState(() {
        _karaoke = true;
        _library = false;
        _searching = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _karaokeTab.currentState?.typeFromKeys(c));
    } else {
      _karaokeTab.currentState?.typeFromKeys(c);
    }
    return KeyEventResult.handled;
  }

  /// What the banner says: the card the arrows are on.
  TvCard? _focused;

  // The arrows start on the first card (autofocus gives way to the key listener that already has the focus).
  final _first = FocusNode(debugLabel: 'tv-first-card');
  bool _startedOn = false;

  @override
  void initState() {
    super.initState();
    widget.registerBack?.call(_closeFirst);
    widget.display.typed.addListener(_phoneTyped);
    widget.onAsk('browse');
  }

  @override
  void dispose() {
    if (widget.display.phone != null) widget.display.lastTab = _karaoke ? 'karaoke' : _library ? 'library' : 'home';
    widget.registerBack?.call(null);
    widget.display.typed.removeListener(_phoneTyped);
    _wait?.cancel();
    _first.dispose();
    _text.dispose();
    super.dispose();
  }

  bool _closeFirst() {
    if (_karaoke) {
      setState(() => _karaoke = false);
      return true;
    }
    if (_library) {
      // A level of the library first, then back to the home screen.
      if (_libBack?.call() != true) setState(() => _library = false);
      return true;
    }
    if (_searching) {
      setState(() => _searching = false);
      return true;
    }
    return false;
  }

  /// The phone typed: its words go into the box.
  void _phoneTyped() {
    final q = widget.display.typed.value;
    if (_text.text == q) return;
    _text.value = TextEditingValue(text: q, selection: TextSelection.collapsed(offset: q.length));
    _changed(q);
  }

  void _changed(String q) {
    _wait?.cancel();
    _wait = Timer(widget.searchDelay, () {
      if (q.trim() == _asked) return;
      _asked = q.trim();
      widget.onAsk('search', {'q': _asked});
    });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.display;
    final skin = d.skin;
    final ink = tvInk(skin);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _typed,
      child: ColoredBox(
      key: const Key('tv-home'),
      color: skin.background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(72, 40, 72, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.graphic_eq_rounded, color: skin.primary, size: 40),
                const SizedBox(width: 14),
                Text('RemoteTunes', style: TextStyle(color: ink, fontSize: 32, fontWeight: FontWeight.w800)),
                const SizedBox(width: 24),
                // All on one line, however wide the letters are.
                Expanded(child: Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                TvFocus(key: const Key('tv-tab-home'), skin: skin, radius: 40, onPressed: () => setState(() => _searching = _library = _karaoke = false), builder: (_, focused, c) => _tab(Icons.home_rounded, 'Home', !_searching && !_library && !_karaoke, focused, skin, c)),
                const SizedBox(width: 14),
                TvFocus(key: const Key('tv-tab-library'), skin: skin, radius: 40, onPressed: () => setState(() {
                      _library = true;
                      _karaoke = false;
                      _searching = false;
                    }), builder: (_, focused, c) => _tab(Icons.library_music_rounded, 'Library', _library, focused, skin, c)),
                const SizedBox(width: 14),
                TvFocus(key: const Key('tv-tab-karaoke'), skin: skin, radius: 40, onPressed: () => setState(() {
                      _karaoke = true;
                      _library = false;
                      _searching = false;
                    }), builder: (_, focused, c) => _tab(Icons.mic_rounded, 'Karaoke', _karaoke, focused, skin, c)),
                const SizedBox(width: 14),
                TvFocus(key: const Key('tv-tab-search'), skin: skin, radius: 40, onPressed: () => setState(() {
                      _searching = true;
                      _library = false;
                      _karaoke = false;
                    }), builder: (_, focused, c) => _tab(Icons.search_rounded, 'Search', _searching, focused, skin, c)),
                if (widget.onLog != null) ...[
                  const SizedBox(width: 14),
                  TvFocus(key: const Key('tv-send-log'), skin: skin, radius: 40, onPressed: widget.onLog!, builder: (_, focused, c) => _tab(Icons.bug_report_rounded, 'Send log', false, focused, skin, c)),
                ],
                if (widget.onDisconnect != null) ...[
                  const SizedBox(width: 14),
                  TvFocus(key: const Key('tv-disconnect'), skin: skin, radius: 40, onPressed: widget.onDisconnect!, builder: (_, focused, c) => _tab(Icons.link_off_rounded, 'Disconnect', false, focused, skin, c)),
                ],
                ])))),
              ],
            ),
            if (d.logSaid != null) Align(alignment: Alignment.centerRight, child: Text(d.logSaid!, key: const Key('tv-log-said'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 24))),
            const SizedBox(height: 24),
            Expanded(child: _karaoke ? TvKaraoke(key: _karaokeTab, display: d, onAsk: widget.onAsk, onSing: widget.onSing ?? (what, id, {typed = false}) => widget.onAsk(what, {'id': id, if (typed) 'typed': true})) : _library ? TvLibrary(display: d, onAsk: widget.onAsk, registerBack: (f) => _libBack = f) : _searching ? _search(d, skin, ink) : _home(d, skin, ink)),
            if (d.cast case final cast? when widget.onNowPlaying != null)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 20),
                child: TvFocus(
                  key: const Key('tv-now-strip'),
                  skin: skin,
                  onPressed: widget.onNowPlaying!,
                  builder: (_, __, c) => Row(
                    children: [
                      Icon(d.playing ? Icons.graphic_eq_rounded : Icons.pause_rounded, color: c, size: 34),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          'Now playing:  ${cast.title}${cast.artist.isEmpty ? '' : '  –  ${cast.artist}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c, fontSize: 28, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: c, size: 36),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _tab(IconData icon, String label, bool on, bool focused, Skin skin, Color ink) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 30, color: !focused && on ? skin.primary : ink),
          const SizedBox(width: 10),
          Text(label, style: TextStyle(color: !focused && on ? skin.primary : ink, fontSize: 26, fontWeight: FontWeight.w700)),
        ],
      );

  Widget _home(TvDisplay d, Skin skin, Color ink) {
    final rows = d.rows;
    if (rows == null) return Center(child: Text('Looking at your phone…', style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 32)));
    if (rows.isEmpty) {
      return Center(child: Text('Nothing to show yet. Make a playlist, or a Tube-oke list, on your phone.', textAlign: TextAlign.center, style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 32)));
    }
    final card = _focused ?? rows.first.cards.first;
    if (!_startedOn) {
      _startedOn = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_searching && _first.canRequestFocus) _first.requestFocus();
      });
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 150,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(card.title, key: const Key('tv-banner'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 56, fontWeight: FontWeight.w800)),
              Text(card.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 28)),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, r) {
              final row = rows[r];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(padding: const EdgeInsets.only(top: 8, bottom: 12), child: Text(row.title, style: TextStyle(color: ink, fontSize: 32, fontWeight: FontWeight.w800))),
                  SizedBox(
                    height: 330,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      itemCount: row.cards.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 18),
                      itemBuilder: (context, c) => _Card(key: Key('tv-card-$r-$c'), card: row.cards[c], skin: skin, focusNode: r == 0 && c == 0 ? _first : null, onFocused: () => setState(() => _focused = row.cards[c]), onOpen: _open),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  void _open(TvCard c) => widget.onAsk('open', {'kind': c.kind, 'id': c.id});

  Widget _search(TvDisplay d, Skin skin, Color ink) {
    final results = d.results;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TvLeaveWithArrows(controller: _text, child: TextField(
                key: const Key('tv-search'),
                controller: _text,
                autofocus: true,
                onChanged: _changed,
                textInputAction: TextInputAction.search,
                style: TextStyle(color: ink, fontSize: 34),
                cursorColor: skin.primary,
                decoration: InputDecoration(
                  hintText: 'Songs, playlists, Tube-oke lists',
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
              key: const Key('tv-type-on-phone'),
              skin: skin,
              radius: 40,
              onPressed: () => widget.onAsk('typing'),
              builder: (_, __, c) => Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.phone_android_rounded, color: c, size: 30), const SizedBox(width: 10), Text('Type on the phone', style: TextStyle(color: c, fontSize: 26, fontWeight: FontWeight.w700))]),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Expanded(
          child: _text.text.trim().isEmpty
              ? Center(child: Text('Type a word of a song, an artist or a list.', style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 30)))
              : results == null
                  ? Center(child: Text('Looking…', style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 30)))
                  : results.isEmpty
                      ? Center(child: Text('Nothing found.', key: const Key('tv-none'), style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 30)))
                      : SingleChildScrollView(
                          child: Wrap(
                            spacing: 18,
                            runSpacing: 18,
                            children: [for (var i = 0; i < results.length; i++) _Card(key: Key('tv-result-$i'), card: results[i], skin: skin, onFocused: () {}, onOpen: _open)],
                          ),
                        ),
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({super.key, required this.card, required this.skin, required this.onFocused, required this.onOpen, this.focusNode});

  final TvCard card;
  final Skin skin;
  final VoidCallback onFocused;
  final void Function(TvCard card) onOpen;
  final FocusNode? focusNode;

  IconData get _icon => switch (card.kind) {
        'yt' => Icons.smart_display_rounded,
        'playlist' => Icons.queue_music_rounded,
        _ => Icons.music_note_rounded,
      };

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 250,
        child: TvFocus(
          skin: skin,
          focusNode: focusNode,
          padding: const EdgeInsets.all(12),
          onFocused: onFocused,
          onPressed: () => onOpen(card),
          builder: (_, __, ink) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(skin.cardRadius - 4),
                child: SizedBox(
                  width: 226,
                  height: 226,
                  child: card.artUrl == null
                      ? ColoredBox(color: skin.surface, child: Icon(_icon, size: 90, color: ink.withValues(alpha: 0.6)))
                      : Image.network(card.artUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => ColoredBox(color: skin.surface, child: Icon(_icon, size: 90, color: ink.withValues(alpha: 0.6)))),
                ),
              ),
              const SizedBox(height: 8),
              Text(card.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w700)),
              Text(card.sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: ink.withValues(alpha: 0.7), fontSize: 20)),
            ],
          ),
        ),
      );
}
