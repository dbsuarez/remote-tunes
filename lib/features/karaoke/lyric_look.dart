/// How the karaoke words look: their style and colour, how the colour moves, their size, edge and shadow, and where the two rows
/// are.
library;

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// [machine]: big white letters with a thick black edge, turning pink with a white edge, straight on the picture.
/// [original]: the theme's colour, with a dark band behind the rows.
enum LyricStyle { machine, original }

/// Where the two rows are: both in the middle, the first at the left and the second at the right, or one at the top of the screen
/// and one at the bottom.
enum LyricPlace { centre, sides, split }

const karaokeLyricStyleKey = 'karaoke_lyric_style';
const karaokeLyricFlowKey = 'karaoke_lyric_flow';
const _colourKey = 'karaoke_lyric_colour';
const _randomKey = 'karaoke_lyric_random';
const _sizeKey = 'karaoke_lyric_size';
const _outlineKey = 'karaoke_lyric_outline';
const _shadowKey = 'karaoke_lyric_shadow';
const _restKey = 'karaoke_lyric_rest';
const _placeKey = 'karaoke_lyric_place';
const _rowsKey = 'karaoke_lyric_rows';
const _breakWaitKey = 'karaoke_lyric_break_wait';

/// The letters of the machine look, unless the owner chose a font (Nunito, see assets/fonts).
const machineLyricFont = 'LyricsRound';

/// What the machine look's words turn into unless another colour is chosen.
const machinePink = 0xFFEC1C5E;

/// The colours to choose from.
const lyricColours = [
  0xFF0000FF, 0xFFFF0000, 0xFF4CAF50, 0xFFFDD835, 0xFF00BCD4, 0xFFFF00FF, 0xFFFF5722, 0xFF795548, 0xFF607D8B, 0xFF9C27B0, //
  0xFF3F51B5, 0xFFFFC107, 0xFF8BC34A, 0xFF4682B4, 0xFFD2691E, 0xFF008080, 0xFFFF4500, 0xFF2E8B57, 0xFF8A2BE2,
];

@immutable
class LyricLook {
  const LyricLook({
    this.style = LyricStyle.machine,
    this.flow = true,
    this.colour = 0,
    this.randomColour = false,
    this.songColour = 0,
    this.size = 1,
    this.outline = usualOutline,
    this.shadow = false,
    this.place = LyricPlace.centre,
    this.rest = usualRest,
    this.rows = 2,
    this.breakWait = true,
  });

  /// As on a karaoke machine: in a music break the rows are empty, and the lines after it come in shortly before they are sung,
  /// as the first lines of the song do (off: they come in once the line before the break has been read, as up to 1.0.158).
  final bool breakWait;

  final LyricStyle style;

  /// The colour flows through the letters (off: it jumps a word at a time).
  final bool flow;

  /// The colour sung words turn into (0: the style's own).
  final int colour;

  /// Every song gets a colour of its own: [songColour] (0: none was drawn yet).
  final bool randomColour;
  final int songColour;

  /// 1 is the usual size.
  final double size;
  static const smallest = 0.6, largest = 1.6;

  /// How thick the edge of the letters is (0: none).
  final int outline;
  static const usualOutline = 6, mostOutline = 12;

  /// A soft shadow behind the letters.
  final bool shadow;
  final LyricPlace place;

  /// The words go away in a stretch of this many seconds without any, and after the last of them (0: they stay).
  final int rest;
  static const usualRest = 10;
  static const restChoices = [0, 10, 15, 20, 30];

  /// How many rows of words the karaoke screen shows: 2, or 4 (a little smaller, more of the song to read ahead).
  final int rows;
  static const rowChoices = [2, 4];
  static int _rowsOf(Object? v) => v == 4 ? 4 : 2;

  bool get machine => style == LyricStyle.machine;

  /// The colour to show now (0: the style's own).
  int get shownColour => randomColour && songColour != 0 ? songColour : colour;

  LyricLook copyWith({LyricStyle? style, bool? flow, int? colour, bool? randomColour, int? songColour, double? size, int? outline, bool? shadow, LyricPlace? place, int? rest, int? rows, bool? breakWait}) => LyricLook(
        style: style ?? this.style,
        flow: flow ?? this.flow,
        colour: colour ?? this.colour,
        randomColour: randomColour ?? this.randomColour,
        songColour: songColour ?? this.songColour,
        size: size ?? this.size,
        outline: outline ?? this.outline,
        shadow: shadow ?? this.shadow,
        place: place ?? this.place,
        rest: rest ?? this.rest,
        rows: rows ?? this.rows,
        breakWait: breakWait ?? this.breakWait,
      );

  /// The look this phone uses; the stage listens, so a change shows at once.
  static final ValueNotifier<LyricLook> current = ValueNotifier(const LyricLook());

  static Future<LyricLook> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      current.value = LyricLook(
        style: LyricStyle.values.asNameMap()[p.getString(karaokeLyricStyleKey)] ?? LyricStyle.machine,
        flow: p.getBool(karaokeLyricFlowKey) ?? true,
        colour: p.getInt(_colourKey) ?? 0,
        randomColour: p.getBool(_randomKey) ?? false,
        songColour: current.value.songColour,
        size: (p.getDouble(_sizeKey) ?? 1).clamp(smallest, largest),
        outline: (p.getInt(_outlineKey) ?? usualOutline).clamp(0, mostOutline),
        shadow: p.getBool(_shadowKey) ?? false,
        place: LyricPlace.values.asNameMap()[p.getString(_placeKey)] ?? LyricPlace.centre,
        rest: (p.getInt(_restKey) ?? usualRest).clamp(0, 60),
        rows: _rowsOf(p.getInt(_rowsKey)),
        breakWait: p.getBool(_breakWaitKey) ?? true,
      );
    } catch (_) {}
    return current.value;
  }

  /// [look] from now on. Not [keep]: only shown (a slider still being moved).
  static Future<void> use(LyricLook look, {bool keep = true}) async {
    current.value = look;
    if (!keep) return;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(karaokeLyricStyleKey, look.style.name);
      await p.setBool(karaokeLyricFlowKey, look.flow);
      await p.setInt(_colourKey, look.colour);
      await p.setBool(_randomKey, look.randomColour);
      await p.setDouble(_sizeKey, look.size);
      await p.setInt(_outlineKey, look.outline);
      await p.setBool(_shadowKey, look.shadow);
      await p.setString(_placeKey, look.place.name);
      await p.setInt(_restKey, look.rest);
      await p.setInt(_rowsKey, look.rows);
      await p.setBool(_breakWaitKey, look.breakWait);
    } catch (_) {}
  }

  static Future<void> choose({LyricStyle? style, bool? flow}) => use(current.value.copyWith(style: style, flow: flow));

  /// A song starts: with a colour for every song, another one is drawn.
  static Future<void> nextSong([Random? random]) async {
    final look = await load();
    if (!look.randomColour) return;
    final others = [for (final c in const [machinePink, ...lyricColours]) if (c != look.songColour) c];
    current.value = look.copyWith(songColour: others[(random ?? Random()).nextInt(others.length)]);
  }

  /// What the phone tells the TV, beside the rest of the look (see `tvLook`; the names must not be those of the backdrop).
  Map<String, Object?> toJson() => {'s': style.name, 'w': flow, 'lc': shownColour, 'lz': size, 'lo': outline, 'lx': shadow, 'lp': place.name, 'lr': rest, 'll': rows, 'lb': breakWait};

  static LyricLook fromJson(Object? j) {
    if (j is! Map) return const LyricLook();
    final c = j['lc'], z = j['lz'], o = j['lo'], r = j['lr'];
    return LyricLook(
      style: LyricStyle.values.asNameMap()[j['s']] ?? LyricStyle.machine,
      flow: j['w'] is bool ? j['w'] as bool : true,
      colour: c is int ? c : 0,
      size: z is num && z.isFinite ? z.toDouble().clamp(smallest, largest) : 1,
      outline: o is int ? o.clamp(0, mostOutline) : usualOutline,
      shadow: j['lx'] == true,
      place: LyricPlace.values.asNameMap()[j['lp']] ?? LyricPlace.centre,
      rest: r is int ? r.clamp(0, 60) : usualRest,
      rows: _rowsOf(j['ll']),
      breakWait: j['lb'] is bool ? j['lb'] as bool : true,
    );
  }

  List<Object> get _all => [style, flow, colour, randomColour, songColour, size, outline, shadow, place, rest, rows, breakWait];

  @override
  bool operator ==(Object other) {
    if (other is! LyricLook) return false;
    final a = _all, b = other._all;
    return [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((same) => same);
  }

  @override
  int get hashCode => Object.hashAll(_all);
}

/// Every choice about the words, for the settings.
class LyricLookTiles extends StatefulWidget {
  const LyricLookTiles({super.key});

  @override
  State<LyricLookTiles> createState() => _LyricLookTilesState();
}

class _LyricLookTilesState extends State<LyricLookTiles> {
  @override
  void initState() {
    super.initState();
    LyricLook.load();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return ValueListenableBuilder<LyricLook>(
      valueListenable: LyricLook.current,
      builder: (context, look, _) {
        Widget chips<T>(String name, T now, List<(T, String, String)> all, ValueChanged<T> on) => Wrap(
              spacing: 8,
              children: [
                for (final (value, id, label) in all)
                  ChoiceChip(key: Key('lyric-$name-$id'), label: Text(label), selected: now == value, selectedColor: accent.withValues(alpha: 0.6), onSelected: (_) => on(value)),
              ],
            );
        Widget toggle(String key, String title, String help, bool value, ValueChanged<bool> on) => SwitchListTile(
              key: Key(key),
              contentPadding: EdgeInsets.zero,
              title: Text(title),
              subtitle: Text(help),
              value: value,
              onChanged: on,
            );
        Widget dot(int colour) {
          final shown = colour != 0 ? Color(colour) : (look.machine ? const Color(machinePink) : accent);
          final chosen = look.colour == colour;
          return Semantics(
            button: true,
            selected: chosen,
            label: colour == 0 ? 'The usual color' : 'Color',
            child: InkWell(
              key: Key('lyric-colour-${colour == 0 ? 'usual' : lyricColours.indexOf(colour)}'),
              customBorder: const CircleBorder(),
              onTap: () => LyricLook.use(look.copyWith(colour: colour, randomColour: false)),
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: shown, shape: BoxShape.circle, border: chosen && !look.randomColour ? Border.all(color: Colors.white, width: 3) : null),
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Style of the words'),
            const SizedBox(height: 4),
            chips('style', look.style, const [(LyricStyle.machine, 'machine', 'Karaoke machine'), (LyricStyle.original, 'original', 'Original')], (v) => LyricLook.choose(style: v)),
            toggle('lyric-flow', 'Smooth color', 'The color flows through the words. Off: a word at a time. On the TV it shows from the next song.', look.flow, (v) => LyricLook.choose(flow: v)),
            const SizedBox(height: 4),
            const Text('Highlight color'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final c in const [0, ...lyricColours]) dot(c)]),
            toggle('lyric-random', 'Random color each song', 'A different highlight color for every song.', look.randomColour, (v) async {
              await LyricLook.use(look.copyWith(randomColour: v));
              if (v) await LyricLook.nextSong();
            }),
            Text('Size (${(look.size * 100).round()}%)'),
            Slider(
              key: const Key('lyric-size'),
              value: look.size,
              min: LyricLook.smallest,
              max: LyricLook.largest,
              divisions: 20,
              onChanged: (v) => LyricLook.use(look.copyWith(size: v), keep: false),
              onChangeEnd: (v) => LyricLook.use(LyricLook.current.value.copyWith(size: v)),
            ),
            Text('Outline (${look.outline})'),
            Slider(
              key: const Key('lyric-outline'),
              value: look.outline.toDouble(),
              max: LyricLook.mostOutline.toDouble(),
              divisions: LyricLook.mostOutline,
              onChanged: (v) => LyricLook.use(look.copyWith(outline: v.round()), keep: false),
              onChangeEnd: (v) => LyricLook.use(LyricLook.current.value.copyWith(outline: v.round())),
            ),
            const Text('Words after a music break'),
            Text('Just before they are sung: as on a karaoke machine, the rows are empty in a break of 6 seconds or more, and the '
                'next lines come in 4 seconds before the singing (the first lines of the song too). At once: they come in as soon as '
                'the line before the break has been read.', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            chips('break', look.breakWait, const [(true, 'wait', 'Just before they are sung'), (false, 'now', 'At once')], (v) => LyricLook.use(look.copyWith(breakWait: v))),
            const SizedBox(height: 8),
            const Text('Hide the words when nobody sings'),
            Text('In a long instrumental part they go, and come back before the countdown. After the last words they go too.', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            chips('rest', look.rest, [for (final s in LyricLook.restChoices) (s, '$s', s == 0 ? 'Never' : '$s s or more')], (v) => LyricLook.use(look.copyWith(rest: v))),
            toggle('lyric-shadow', 'Shadow', 'A soft shadow behind the words.', look.shadow, (v) => LyricLook.use(look.copyWith(shadow: v))),
            const SizedBox(height: 4),
            const Text('Rows of words'),
            Text('Four shows more of the song ahead, in slightly smaller letters. On the TV too.', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            chips('rows', look.rows, [for (final n in LyricLook.rowChoices) (n, '$n', '$n rows')], (v) => LyricLook.use(look.copyWith(rows: v))),
            const SizedBox(height: 4),
            const Text('Where the rows are'),
            const SizedBox(height: 4),
            chips('place', look.place, const [(LyricPlace.centre, 'centre', 'Center'), (LyricPlace.sides, 'sides', 'Left / Right'), (LyricPlace.split, 'split', 'Top / Bottom')], (v) => LyricLook.use(look.copyWith(place: v))),
          ],
        );
      },
    );
  }
}
