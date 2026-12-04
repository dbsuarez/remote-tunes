import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/widgets/empty_state.dart';
import '../music/pinch_zoom.dart';
import 'ambience_banner.dart';
import 'ambience_fireflies.dart';
import 'ambience_beats.dart';
import 'ambience_icons.dart';
import 'ambience_journey.dart';
import 'ambience_journey_view.dart';
import 'ambience_online.dart';
import 'ambience_remote.dart' show AmbiencePictures;
import 'ambience_sbg.dart';
import 'ambience_sbg_view.dart';
import 'freesound.dart';
import 'ambience_import.dart';
import 'ambience_manage.dart';
import 'ambience_models.dart';
import 'ambience_settings.dart';
import 'ambience_night.dart';
import 'ambience_style.dart';
import 'ambience_tone_editor.dart';
import 'ambience_tones.dart';

/// A group's own banner as the view needs it.
typedef AmbienceBannerView = ({ImageProvider image, String? sourcePath, BannerFraming framing});

/// Reading and keeping the owner's banner pictures (by group name).
class AmbienceBanners {
  const AmbienceBanners(
      {required this.of, required this.pick, required this.read, required this.set, required this.remove, this.preset});

  final AmbienceBannerView? Function(String group) of;

  /// Gives the path of a picked picture, or null.
  final Future<String?> Function() pick;
  final Future<Uint8List> Function(String path) read;
  final Future<void> Function(String group, Uint8List png, BannerFraming framing, {String? newSource}) set;
  final Future<void> Function(String group) remove;

  /// Gives the path of a copy of a picture that comes with the app (an asset), or null.
  final Future<String?> Function(String asset)? preset;
}

/// The backgrounds that come with the app: the picture's asset, and its name.
const ambienceBackgrounds = <(String, String)>[
  ('assets/backgrounds/dusk.jpg', 'Dusk'),
  ('assets/backgrounds/glow.jpg', 'Glow'),
];

/// The background shown until the owner chooses another, or plain colours.
const ambienceDefaultBackground = 'assets/backgrounds/dusk.jpg';

/// What only the playing phone can do: give sounds their files and set the loudest allowed.
class AmbienceOwner {
  const AmbienceOwner({
    this.journeyStorage,
    this.pickSbg,
    this.importSbg,
    this.deleteSbg,
    this.arrangeSbg,
    this.sbgNotes,
    required this.pickFile,
    required this.addFile,
    required this.addOwnSound,
    required this.removeFile,
    required this.setMaxVolume,
    this.pickFolder,
    this.setIcon,
    this.setBoost,
    this.banners,
    this.schedule,
    this.setSchedule,
    this.nextStart,
    this.night = false,
    this.watchedFolder,
    this.watchFolder,
    this.checkFolder,
    this.rename,
    this.listBanners,
    this.setListBanners,
    this.organizer,
    this.musicArt,
    this.addTone,
    this.updateTone,
    this.toneOf,
    this.musicOptions,
    this.setMusicOptions,
    this.online,
    this.creditOf,
    this.setCredit,
  });

  /// Getting sounds from the web. Null: not offered.
  final AmbienceOnline? online;

  /// Who made a sound's file, and recording it. Null: not offered.
  final String? Function(String soundId)? creditOf;
  final Future<void> Function(String soundId, String credit)? setCredit;

  /// How the song and the sounds behave together, and changing it (null: not offered).
  final ({bool together, bool stopSong}) Function()? musicOptions;
  final Future<void> Function({bool? together, bool? stopSong})? setMusicOptions;

  /// The owner's own tones: making, changing, and what one is made of. Null: not offered.
  final Future<String> Function(String name, ToneSpec spec)? addTone;
  final Future<void> Function(String soundId, ToneSpec spec)? updateTone;
  final ToneSpec? Function(String soundId)? toneOf;

  /// The cover of the player's song at a size (null: a note is drawn).
  final Widget Function(double size)? musicArt;

  /// Categories, moving and ordering sounds, and their switches. Null: not offered.
  final AmbienceOrganizer? organizer;

  /// Renames one of the owner's own sounds. Null: not offered.
  final Future<void> Function(String soundId, String name)? rename;

  /// Whether the list of groups shows banners instead of circles, and changing that. Null: circles only.
  final bool Function()? listBanners;
  final Future<void> Function(bool banners)? setListBanners;

  /// The bedtime schedule (null: not offered).
  final AmbienceSchedule Function()? schedule;
  final Future<void> Function(AmbienceSchedule schedule)? setSchedule;
  final DateTime? Function()? nextStart;

  /// Whether night mode (a nearly black screen) is offered.
  final bool night;

  /// Pictures of the owner's own across the top of the groups. Null: not offered.
  final AmbienceBanners? banners;

  /// Makes one sound louder or softer (1 is as it comes). Null: not offered.
  final Future<void> Function(String soundId, double boost)? setBoost;

  /// The folder new files are picked up from, or null.
  final String? Function()? watchedFolder;

  /// Remembers a folder to pick new files up from (null: stop).
  final Future<void> Function(String? folder)? watchFolder;

  /// Connects the new files of the remembered folder; gives the names of the sounds that got one.
  final Future<List<String>> Function()? checkFolder;

  /// Gives a sound an icon from the library (null: its usual one). Null: not offered.
  final Future<void> Function(String soundId, String? icon)? setIcon;

  /// How much room the made journeys take and taking them away (null: not offered).
  final JourneyStorage? journeyStorage;

  /// Lets the owner choose a folder of SBG files (true) or some files (false) and gives them with where each was filed, or
  /// null. With [importSbg] and [deleteSbg] it is what imports and takes away SBG sessions (null: not offered).
  final Future<List<SbgSource>?> Function(bool folder)? pickSbg;
  final Future<SbgImportResult> Function(List<SbgSource> files)? importSbg;
  final Future<void> Function(Iterable<String> ids)? deleteSbg;

  /// Sets the order of the sessions (all their ids), or (null) the automatic order.
  final Future<void> Function(List<String>? ids)? arrangeSbg;

  /// What a session's file says about itself.
  final Future<List<String>> Function(String id)? sbgNotes;

  /// Lets the owner choose a folder and gives the files in it, or null. Null: importing is not offered.
  final Future<List<String>?> Function()? pickFolder;

  /// Gives the path of a picked sound file, or null.
  final Future<String?> Function() pickFile;
  final Future<void> Function(String soundId, String path) addFile;
  final Future<void> Function(String name, String path, {bool environment, String? category}) addOwnSound;
  final Future<void> Function(String soundId) removeFile;
  final Future<void> Function(double volume) setMaxVolume;
}

/// A frequency without needless zeros.
String _hz(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

String _timerLabel(int minutes) => minutes < 60 ? '$minutes min' : '${minutes ~/ 60} hour${minutes >= 120 ? 's' : ''}';

String _left(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60, s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// The Ambience screen: sounds as tiles to switch on, each with its volume; play, stop, the volume of
/// everything, the sleep timer and the mixes. The same on the playing phone and from the other one
/// ([owner] is then null).
class AmbienceView extends StatefulWidget {
  const AmbienceView({super.key, required this.controls, this.owner, this.enabled = true, this.title = 'Ambience'});

  /// The name in the bar at the top.
  final String title;

  final AmbienceControls controls;
  final AmbienceOwner? owner;

  /// False while the Controller is reconnecting.
  final bool enabled;

  @override
  State<AmbienceView> createState() => _AmbienceViewState();
}

class _AmbienceViewState extends State<AmbienceView> with WidgetsBindingObserver {
  /// Slider positions while a finger is on them.
  final Map<String, double> _dragging = {};

  AmbienceControls get _c => widget.controls;

  /// The page of the sounds switched on (not a category name).
  static const _selected = '+selected';

  /// The page shown: a category, [_selected], or null for every sound that is ready to play.
  String? _category;

  final _pages = PageController();

  /// What is being searched for; null: not searching.
  String? _query;
  final _search = TextEditingController();

  void _openSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  /// Back to the page that was left.
  void _closeSearch() => _goTo(_pageList, _pageList.contains(_category) ? _category : null);

  /// How far a finger has gone sideways over the banner.
  double _swipe = 0;

  /// The pages as last built, to stay on the same group when one appears or goes.
  List<String?> _pageList = const [null];

  static const _columnsKey = 'ambience_columns';

  /// How many sounds the owner wants in a row on this phone; null: as many as fit comfortably.
  int? _columns;

  /// How many that is on this screen, as last laid out.
  int _fitting = 3;

  /// The most that can be asked for (a wide screen already fits more than five).
  int get _mostColumns => _fitting > 5 ? _fitting : 5;

  Future<void> _loadColumns() async {
    try {
      final kept = (await SharedPreferences.getInstance()).getInt(_columnsKey);
      if (kept != null && mounted) setState(() => _columns = kept.clamp(2, 8));
    } catch (_) {
      // Nothing to read from: as many as fit.
    }
  }

  Future<void> _setColumns(int? columns) async {
    if (!mounted || columns == _columns) return;
    setState(() => _columns = columns);
    try {
      final kept = await SharedPreferences.getInstance();
      columns == null ? await kept.remove(_columnsKey) : await kept.setInt(_columnsKey, columns);
    } catch (_) {
      // Shown as asked; only not remembered.
    }
  }

  /// Two fingers apart: bigger pictures, fewer in a row. Together: more of them.
  void _zoom(bool bigger) => _setColumns(((_columns ?? _fitting) + (bigger ? -1 : 1)).clamp(2, _mostColumns));

  Future<void> _chooseColumns() => showDialog<void>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Sounds in a row'),
          children: [
            for (final n in <int?>[null, 2, 3, 4, 5])
              ListTile(
                key: Key('amb-columns-${n ?? 'auto'}'),
                title: Text(n == null ? 'Automatic' : '$n'),
                trailing: n == _columns ? const Icon(Icons.check_rounded) : null,
                onTap: () {
                  Navigator.pop(ctx);
                  _setColumns(n);
                },
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Text('You can also pinch the sounds with two fingers.'),
            ),
          ],
        ),
      );

  /// Each tile's share of the width, and the side of its picture's square.
  ({double width, double side}) _tileSize(double room) {
    _fitting = (room / 112).floor().clamp(3, 8);
    final width = (room - 24) / (_columns ?? _fitting);
    return (width: width, side: _columns == null ? 68 : (width * 0.6).clamp(44.0, 112.0));
  }

  static const _solidEmojiKey = 'ambience_solid_emoji';
  static const _solidIconsKey = 'ambience_solid_icons';

  /// Whether a sound that is on fills its square with white, for emoji and for icons; else the square
  /// stays see-through with a white border.
  bool _solidEmoji = false, _solidIcons = false;

  static const _stepKey = 'ambience_volume_step';

  /// The volume sliders snap to this many percent; 0 is smooth (no steps).
  int _volumeStep = 5;

  /// The choices for [_volumeStep].
  static const _volumeSteps = [0, 1, 5, 10];

  /// What the volume sliders are divided into (null: smooth).
  int? get _stepDivisions => _volumeStep == 0 ? null : 100 ~/ _volumeStep;

  static const _dimKey = 'ambience_background_dim';
  static const _plainKey = 'ambience_background_plain';

  /// The owner chose plain colours: no picture, not even the one that comes with the app.
  bool _plain = false;

  /// How much of the page's colour lies over the background picture (0 none, 1 all of it).
  double _dim = 0.45;

  static const _firefliesKey = 'ambience_fireflies';
  static const _fireflySizeKey = 'ambience_firefly_size';
  static const _fireflyLightKey = 'ambience_firefly_light';

  /// The fireflies on the owner's own sounds: on from the start.
  FireflyLook _fireflies = const FireflyLook();

  Future<void> _loadLook() async {
    try {
      final kept = await SharedPreferences.getInstance();
      final emoji = kept.getBool(_solidEmojiKey) ?? false;
      final icons = kept.getBool(_solidIconsKey) ?? false;
      final flies = FireflyLook(
        on: kept.getBool(_firefliesKey) ?? true,
        size: (kept.getDouble(_fireflySizeKey) ?? 1).clamp(FireflyLook.minSize, FireflyLook.maxSize),
        brightness: (kept.getDouble(_fireflyLightKey) ?? 0.8).clamp(FireflyLook.minBrightness, FireflyLook.maxBrightness),
      );
      final dim = (kept.getDouble(_dimKey) ?? 0.45).clamp(0.0, 0.9);
      final plain = kept.getBool(_plainKey) ?? false;
      final step = kept.getInt(_stepKey) ?? 5;
      if (mounted) {
        setState(() {
          _volumeStep = _volumeSteps.contains(step) ? step : 5;
          _plain = plain;
          _solidEmoji = emoji;
          _solidIcons = icons;
          _fireflies = flies;
          _dim = dim;
        });
      }
    } catch (_) {
      // Nothing to read from: bordered.
    }
  }

  Future<void> _setSolid({required bool emoji, required bool solid}) async {
    if (!mounted) return;
    setState(() => emoji ? _solidEmoji = solid : _solidIcons = solid);
    try {
      await (await SharedPreferences.getInstance()).setBool(emoji ? _solidEmojiKey : _solidIconsKey, solid);
    } catch (_) {
      // Shown as asked; only not remembered.
    }
  }

  /// Chooses how the volume sliders snap.
  Future<void> _chooseVolumeStep() async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Volume steps'),
        children: [
          for (final n in _volumeSteps)
            ListTile(
              key: Key('amb-step-$n'),
              title: Text(n == 0 ? 'Smooth' : '$n%'),
              subtitle: Text(switch (n) {
                0 => 'The slider goes to any value.',
                1 => 'Fine: one percent at a time.',
                5 => 'The slider stops at 5, 10, 15... (the usual).',
                _ => 'Coarse: it stops at 10, 20, 30...',
              }),
              trailing: n == _volumeStep ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, n),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _volumeStep = chosen);
    try {
      await (await SharedPreferences.getInstance()).setInt(_stepKey, chosen);
    } catch (_) {
      // Used as asked; only not remembered.
    }
  }

  Future<void> _setFireflies(FireflyLook look, {bool keep = true}) async {
    if (!mounted) return;
    setState(() => _fireflies = look);
    if (!keep) return;
    try {
      final kept = await SharedPreferences.getInstance();
      await kept.setBool(_firefliesKey, look.on);
      await kept.setDouble(_fireflySizeKey, look.size);
      await kept.setDouble(_fireflyLightKey, look.brightness);
    } catch (_) {
      // Shown as asked; only not remembered.
    }
  }

  Future<void> _chooseFireflies() => showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, redraw) {
            void change(FireflyLook look, {bool keep = true}) {
              _setFireflies(look, keep: keep);
              redraw(() {});
            }

            Widget slider(String name, String key, double value, double min, double max, FireflyLook Function(double) apply) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: Theme.of(ctx).textTheme.titleSmall),
                    Slider(
                      key: Key(key),
                      value: value.clamp(min, max),
                      min: min,
                      max: max,
                      divisions: 15,
                      semanticFormatterCallback: (v) => '$name ${(v * 100).round()} percent',
                      // Seen at once while sliding; kept when let go.
                      onChanged: _fireflies.on ? (v) => change(apply(v), keep: false) : null,
                      onChangeEnd: _fireflies.on ? (v) => change(apply(v)) : null,
                    ),
                  ],
                );

            return AlertDialog(
              title: const Text('Fireflies'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Two small fireflies drift at the corner of the sounds you added.'),
                    SwitchListTile(
                      key: const Key('amb-fireflies-on'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Show fireflies'),
                      value: _fireflies.on,
                      onChanged: (v) => change(_fireflies.copyWith(on: v)),
                    ),
                    slider('Size', 'amb-fireflies-size', _fireflies.size, FireflyLook.minSize, FireflyLook.maxSize,
                        (v) => _fireflies.copyWith(size: v)),
                    slider('Brightness', 'amb-fireflies-light', _fireflies.brightness, FireflyLook.minBrightness, FireflyLook.maxBrightness,
                        (v) => _fireflies.copyWith(brightness: v)),
                  ],
                ),
              ),
              actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
            );
          },
        ),
      );

  Future<void> _chooseLook() => showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, redraw) {
            Widget choice(String title, {required bool emoji}) {
              final solid = emoji ? _solidEmoji : _solidIcons;
              final kind = emoji ? 'emoji' : 'icons';
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(ctx).textTheme.titleSmall),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (value, label) in const [(false, 'Bordered'), (true, 'Solid white')])
                          ChoiceChip(
                            key: Key('amb-look-$kind-${value ? 'solid' : 'bordered'}'),
                            label: Text(label),
                            selected: solid == value,
                            onSelected: (_) {
                              _setSolid(emoji: emoji, solid: value);
                              redraw(() {});
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              );
            }

            return AlertDialog(
              title: const Text('Sounds that are on'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [choice('Emoji pictures', emoji: true), choice('Icon pictures', emoji: false)],
                ),
              ),
              actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
            );
          },
        ),
      );

  @override
  void initState() {
    super.initState();
    _loadLook();
    _loadColumns();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkFolder());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pages.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from a file manager or a download: there may be new files.
    if (state == AppLifecycleState.resumed) _checkFolder();
  }

  bool _checking = false;

  /// Picks up new files from the remembered folder. Says nothing unless something came in, or [asked].
  Future<void> _checkFolder({bool asked = false}) async {
    final check = widget.owner?.checkFolder;
    if (check == null || _checking) return;
    _checking = true;
    try {
      final added = await check();
      if (added.isNotEmpty) {
        _snack('Added from your folder: ${added.join(', ')}');
      } else if (asked) {
        _snack('No new files with a matching name.');
      }
    } catch (_) {
      if (asked) _snack("The folder couldn't be read.");
    } finally {
      _checking = false;
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!widget.enabled) return;
    try {
      await action();
      final error = _c.state.error;
      if (error != null) _snack(error);
    } catch (e) {
      _snack('$e');
    }
  }

  Future<void> _tap(AmbienceSound s) async {
    if (!s.available) {
      if (widget.owner == null) {
        _snack('Add a file for ${s.name} on the phone that plays.');
        return;
      }
      await _addFile(s);
      return;
    }
    await _run(() => _c.setActive(s.id, !_c.state.active.containsKey(s.id)));
  }

  Future<void> _addFile(AmbienceSound s) => _run(() async {
        final path = await widget.owner!.pickFile();
        if (path == null) return;
        await widget.owner!.addFile(s.id, path);
        await _c.setActive(s.id, true);
      });

  Future<void> _addOwn([String? category]) => _run(() async {
        final path = await widget.owner!.pickFile();
        if (path == null || !mounted) return;
        final file = path.split(RegExp(r'[\\/]')).last;
        final dot = file.lastIndexOf('.');
        final name = await showDialog<String>(
          context: context,
          builder: (_) => _NameDialog(title: 'Name this sound', initial: dot > 0 ? file.substring(0, dot) : file),
        );
        if (name == null) return;
        await widget.owner!.addOwnSound(name, path, category: category);
      });

  Future<void> _newTone() => _run(() async {
        final choice = await showToneEditor(context);
        if (choice == null) return;
        final id = await widget.owner!.addTone!(choice.name, choice.spec);
        if (choice.play) await _c.setActive(id, true);
      });

  Future<void> _changeTone(AmbienceSound s) => _run(() async {
        final owner = widget.owner!;
        final choice = await showToneEditor(context, name: s.name, spec: owner.toneOf!(s.id)!);
        if (choice == null) return;
        if (choice.name != s.name) await owner.rename?.call(s.id, choice.name);
        await owner.updateTone!(s.id, choice.spec);
        if (choice.play) await _c.setActive(s.id, true);
      });

  /// Picks a folder, shows which sound each file would go to, and adds the ones agreed.
  Future<void> _importFolder() => _run(() async {
        final owner = widget.owner!;
        final paths = await owner.pickFolder!();
        if (paths == null || !mounted) return;
        final rows = planImport(paths, _c.state.sounds);
        if (rows.isEmpty) {
          _snack('No MP3, OGG, WAV or FLAC files in that folder.');
          return;
        }
        final agreed = await showDialog<({String category})>(
          context: context,
          builder: (_) => _ImportDialog(rows: rows, sounds: importTargets(_c.state.sounds), organizer: owner.organizer),
        );
        if (agreed == null || !mounted) return;
        // From now on, new files here that are named like a sound connect by themselves.
        final first = paths.first;
        final cut = first.lastIndexOf(RegExp(r'[\\/]'));
        if (cut > 0) await owner.watchFolder?.call(first.substring(0, cut));
        final chosen = [for (final r in rows) if (r.target != AmbienceImportRow.skip) r];
        _snack('Adding ${chosen.length} sound${chosen.length == 1 ? '' : 's'}…');
        var added = 0;
        final failed = <String>[];
        for (final row in chosen) {
          try {
            if (row.target == AmbienceImportRow.newSound || row.target == AmbienceImportRow.newEnvironment) {
              final environment = row.target == AmbienceImportRow.newEnvironment;
              // Environments stay with the environments.
              await owner.addOwnSound(row.newName, row.path,
                  environment: environment, category: environment ? null : agreed.category);
            } else {
              await owner.addFile(row.target, row.path);
            }
            added++;
          } catch (_) {
            failed.add(row.fileName);
          }
        }
        _snack('Added $added sound${added == 1 ? '' : 's'}.${failed.isEmpty ? '' : " Couldn't add ${failed.join(', ')}."}');
      });

  Future<void> _fileMenu(AmbienceSound s) async {
    final owner = widget.owner;
    final organizer = owner?.organizer;
    // An empty place has a menu only if there is something to do with it.
    if (owner == null || (!s.available && organizer == null && owner.online == null)) return;
    final noise = ambienceCatalog.any((x) => x.id == s.id && x.available);
    final tones = beatTones(s.id);
    final own = owner.toneOf?.call(s.id);
    final made = own ?? builtInTone(s.id);
    // A sound the app makes has no file to change.
    if (noise && owner.setIcon == null && owner.setBoost == null && organizer == null) return;
    final needsEars = isAmbienceBeat(s.id) || made?.kind == ToneKind.binaural;
    // Switches set for the whole category cannot be changed here.
    final group = organizer?.categories.where((c) => c.id == s.category).firstOrNull;
    final forced = {
      if (group?.once ?? false) ambienceFlagOnce,
      if (group?.alone ?? false) ambienceFlagAlone,
      if ((group?.headphones ?? false) || needsEars) ambienceFlagHeadphones,
      if (group?.asIs ?? false) ambienceFlagAsIs,
    };
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (made != null)
              ListTile(
                key: const Key('amb-tone-info'),
                leading: const Icon(Icons.graphic_eq_rounded),
                title: Text(made.describe),
              ),
            if (own != null && owner.updateTone != null)
              ListTile(
                key: const Key('amb-tone-change'),
                leading: const Icon(Icons.tune_rounded),
                title: const Text('Change this tone'),
                onTap: () => Navigator.pop(ctx, 'tone'),
              ),
            if (tones != null)
              ListTile(
                key: const Key('amb-tones'),
                leading: const Icon(Icons.headphones_rounded),
                title: Text('Left ear ${_hz(tones.left)} Hz · Right ear ${_hz(tones.right)} Hz'),
                subtitle: Text('A beat of ${_hz(tones.right - tones.left)} Hz. Use headphones.'),
              ),
            if (owner.rename != null && isOwnAmbienceSound(s))
              ListTile(
                key: const Key('amb-rename'),
                leading: const Icon(Icons.edit_rounded),
                title: Text('Rename ${s.name}'),
                onTap: () => Navigator.pop(ctx, 'rename'),
              ),
            if (owner.setIcon != null)
              ListTile(
                key: const Key('amb-icon'),
                leading: AmbiencePicture(ambienceIconName(s), size: 24),
                title: Text('Change the picture of ${s.name}'),
                onTap: () => Navigator.pop(ctx, 'icon'),
              ),
            if (owner.setBoost != null && s.available)
              ListTile(
                key: const Key('amb-boost'),
                leading: const Icon(Icons.volume_up_rounded),
                title: Text('Make ${s.name} louder or softer'),
                subtitle: s.boost == 1 ? null : Text('Now ${(s.boost * 100).round()}%'),
                onTap: () => Navigator.pop(ctx, 'boost'),
              ),
            if (!noise && own == null && s.available) ListTile(
              key: const Key('amb-replace'),
              leading: const Icon(Icons.swap_horiz_rounded),
              title: Text('Choose another file for ${s.name}'),
              onTap: () => Navigator.pop(ctx, 'replace'),
            ),
            if (!noise && own == null && owner.online != null) ...[
              ListTile(
                key: const Key('amb-find-freesound'),
                leading: const Icon(Icons.travel_explore_rounded),
                title: Text('Find ${s.name} on Freesound'),
                onTap: () => Navigator.pop(ctx, 'freesound'),
              ),
              ListTile(
                key: const Key('amb-find-pixabay'),
                leading: const Icon(Icons.open_in_browser_rounded),
                title: Text('Find ${s.name} on Pixabay'),
                onTap: () => Navigator.pop(ctx, 'pixabay'),
              ),
            ],
            if (!noise && own == null && s.available && owner.setCredit != null)
              ListTile(
                key: const Key('amb-credit'),
                leading: const Icon(Icons.copyright_rounded),
                title: const Text('Credit'),
                subtitle: Text(owner.creditOf?.call(s.id) ?? 'Who made this file', maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () => Navigator.pop(ctx, 'credit'),
              ),
            if (!noise && (s.available || s.own)) ListTile(
              key: const Key('amb-remove'),
              leading: const Icon(Icons.delete_outline_rounded),
              title: Text(isOwnAmbienceSound(s) ? 'Delete this sound' : 'Take its file away'),
              onTap: () => Navigator.pop(ctx, 'remove'),
            ),
            if (organizer != null) ...[
              ListTile(
                key: const Key('amb-move'),
                leading: const Icon(Icons.drive_file_move_outline),
                title: Text('Move ${s.name} to another category'),
                onTap: () => Navigator.pop(ctx, 'move'),
              ),
              const Divider(height: 1),
              AmbienceSwitches(
                own: () => organizer.soundFlags(s.id),
                set: (flag, on) => _run(() => organizer.setSoundFlag(s.id, flag, on)),
                forced: forced,
                // Made tones are never evened out anyway.
                hidden: isAmbienceTone(s.id) ? const {ambienceFlagAsIs} : const {},
                forcedBy: needsEars && !(group?.once ?? false) && !(group?.alone ?? false)
                    ? 'These always need them'
                    : 'Set for the whole category',
              ),
            ],
          ],
          ),
        ),
      ),
    );
    if (choice == 'tone') {
      if (mounted) await _changeTone(s);
    } else if (choice == 'rename') {
      if (!mounted) return;
      final name = await showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(title: 'Rename this sound', initial: s.name, maxLength: 30),
      );
      if (name != null) await _run(() => owner.rename!(s.id, name));
    } else if (choice == 'move') {
      if (!mounted) return;
      final to = await pickAmbienceCategory(context, organizer!, current: s.category);
      if (to != null && to != s.category) await _run(() => organizer.moveSound(s.id, to));
    } else if (choice == 'boost') {
      if (!mounted) return;
      final boost = await showDialog<double>(context: context, builder: (_) => _BoostDialog(sound: s));
      if (boost != null) await _run(() => owner.setBoost!(s.id, boost));
    } else if (choice == 'icon') {
      if (!mounted) return;
      final picked = await showModalBottomSheet<({String? icon})>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _IconSheet(sound: s),
      );
      if (picked != null) await _run(() => owner.setIcon!(s.id, picked.icon));
    } else if (choice == 'replace') {
      await _run(() async {
        final path = await owner.pickFile();
        if (path != null) await owner.addFile(s.id, path);
      });
    } else if (choice == 'remove') {
      await _run(() => owner.removeFile(s.id));
    } else if (choice == 'freesound') {
      _findOnline(target: s);
    } else if (choice == 'pixabay') {
      await _findOnPixabay(s);
    } else if (choice == 'credit') {
      if (!mounted) return;
      final credit = await showDialog<String>(
        context: context,
        builder: (_) => _CreditDialog(sound: s.name, initial: owner.creditOf?.call(s.id) ?? ''),
      );
      if (credit != null) await _run(() => owner.setCredit!(s.id, credit));
    }
  }

  Future<void> _findOnPixabay(AmbienceSound s) async {
    final page = pixabaySearch(s.name);
    var opened = false;
    try {
      opened = await widget.owner!.online!.open(page);
    } catch (_) {}
    if (!mounted) return;
    _snack(opened
        ? 'Download one, then add it to ${s.name}. Hold the sound and tap Credit to record who made it.'
        : "Couldn't open the browser. The page is $page");
  }

  /// Searches Freesound: a file for [target], or without one a new sound in the group of [page].
  void _findOnline({AmbienceSound? target, String? page}) {
    final owner = widget.owner!;
    final group = _c.state.categoryList.where((c) => c.id == page && c.custom).firstOrNull?.id;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FreesoundScreen(
        online: owner.online!,
        words: target?.name ?? '',
        target: target?.name,
        onUse: (screen, found) async {
          var name = target?.name;
          if (name == null) {
            final words = found.name.replaceFirst(RegExp(r'\.(wav|mp3|ogg|flac|aiff?|m4a)$', caseSensitive: false), '').trim();
            name = await showDialog<String>(
              context: screen,
              builder: (_) => _NameDialog(
                  title: 'Name this sound', initial: words.length > 30 ? words.substring(0, 30) : words, maxLength: 30),
            );
            if (name == null) return false;
          }
          await owner.online!.fetch(found, (path) async {
            var id = target?.id;
            if (id != null) {
              await owner.addFile(id, path);
            } else {
              final before = {for (final s in _c.state.sounds) s.id};
              await owner.addOwnSound(name!, path, category: group);
              id = _c.state.sounds.where((s) => !before.contains(s.id)).firstOrNull?.id;
            }
            if (id == null) return;
            await owner.setCredit?.call(id, found.credit);
            await _c.setActive(id, true);
          });
          if (mounted) _snack('Added $name, and switched it on.');
          return true;
        },
      ),
    ));
  }

  void _credits() => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => AmbienceCreditsScreen(credits: [
          for (final s in _c.state.sounds)
            if (widget.owner!.creditOf!(s.id) case final credit?) (sound: s.name, credit: credit),
        ]),
      ));

  Future<void> _timer() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Sleep timer. The sound fades out over the last 5 minutes.'),
            ),
            for (final m in [0, ...ambienceTimers])
              ListTile(
                key: ValueKey('amb-timer-$m'),
                title: Text(m == 0 ? 'No timer' : _timerLabel(m)),
                trailing: (_c.state.timerMinutes ?? 0) == m ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.pop(ctx, m),
              ),
          ],
        ),
      ),
    );
    if (choice != null) await _run(() => _c.setTimer(choice == 0 ? null : choice));
  }

  Future<void> _mixes() async {
    final chosen = await showModalBottomSheet<({String? start, String? delete, bool save})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final state = _c.state;
        final own = [for (final m in state.mixes) if (!m.builtIn) m];
        bool has(String id) => state.sound(id)?.available ?? false;
        // Those that can play now come first.
        final presets = [
          for (final playable in [true, false])
            for (final m in state.mixes)
              if (m.builtIn && m.layers.keys.any(has) == playable) m,
        ];
        String name(String id) =>
            state.sound(id)?.name ?? ambienceCatalog.where((s) => s.id == id).map((s) => s.name).firstOrNull ?? id;
        String names(AmbienceMix m) => [for (final id in m.layers.keys) name(id)].join(', ');
        String? needs(AmbienceMix m) {
          final missing = [for (final id in m.layers.keys) if (!has(id)) name(id)];
          return missing.isEmpty ? null : 'Needs: ${missing.join(', ')}';
        }

        final faint = Theme.of(ctx).textTheme.bodySmall;
        // The first few sounds of a mix as small overlapping pictures, each in its group's colour.
        Widget strip(AmbienceMix m) {
          final shown = [for (final id in m.layers.keys) if (state.sound(id) case final sound?) sound].take(4).toList();
          const size = 28.0, step = 17.0;
          return SizedBox(
            key: ValueKey('amb-mix-strip-${m.id}'),
            width: shown.isEmpty ? size : size + step * (shown.length - 1),
            height: size,
            child: Stack(
              children: [
                for (final (i, sound) in shown.indexed)
                  Positioned(
                    left: i * step,
                    child: Container(
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ambienceColor(sound.category),
                        border: Border.all(color: Colors.white70, width: 1.5),
                      ),
                      child: Center(child: AmbiencePicture(ambienceIconName(sound), size: 14, color: Colors.white)),
                    ),
                  ),
              ],
            ),
          );
        }

        Widget tile(AmbienceMix m) => ListTile(
              key: ValueKey('amb-mix-${m.id}'),
              leading: strip(m),
              title: Text(m.name),
              // What it is like, then what is in it, then what is still missing.
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.about.isNotEmpty) Text(m.about),
                  Text(names(m), maxLines: 2, overflow: TextOverflow.ellipsis, style: faint),
                  if (needs(m) case final n?) Text(n, maxLines: 2, overflow: TextOverflow.ellipsis, style: faint),
                ],
              ),
              trailing: m.builtIn
                  ? null
                  : IconButton(
                      key: ValueKey('amb-mix-delete-${m.id}'),
                      tooltip: 'Delete ${m.name}',
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () => Navigator.pop(ctx, (start: null, delete: m.id, save: false)),
                    ),
              onTap: () => Navigator.pop(ctx, (start: m.id, delete: null, save: false)),
            );
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
            child: ListView(
              shrinkWrap: true,
              children: [
                if (state.active.isNotEmpty)
                  ListTile(
                    key: const Key('amb-mix-save'),
                    leading: const Icon(Icons.favorite_border_rounded),
                    title: Text('Save what is on (${state.active.length}) as a mix'),
                    onTap: () => Navigator.pop(ctx, (start: null, delete: null, save: true)),
                  ),
                if (own.isNotEmpty) const _Heading('Your mixes'),
                for (final m in own) tile(m),
                const _Heading('Ready-made'),
                for (final m in presets) tile(m),
              ],
            ),
          ),
        );
      },
    );
    if (chosen == null || !mounted) return;
    if (chosen.save) {
      final name = await showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(title: 'Name this mix', initial: _c.state.mixName ?? ''),
      );
      if (name != null) await _run(() => _c.saveMix(name));
    } else if (chosen.delete case final id?) {
      await _run(() => _c.deleteMix(id));
    } else if (chosen.start case final id?) {
      await _run(() async {
        final missing = await _c.startMix(id);
        if (missing.isNotEmpty) _snack('Playing without ${missing.join(', ')}: no file yet.');
      });
    }
  }

  Future<void> _maxVolume() async {
    final value = await showDialog<double>(context: context, builder: (_) => _MaxDialog(initial: _c.state.maxVolume));
    if (value != null) await _run(() => _c.setMaxVolume(value));
  }

  String _titleOf(String? page, AmbienceState state) => switch (page) {
        null => 'Ready',
        _selected => state.active.isEmpty ? 'Selected' : 'Selected (${state.active.length})',
        final c => state.categoryName(c),
      };

  void _goTo(List<String?> pages, String? page) {
    setState(() {
      _query = null;
      _category = page;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pages.hasClients) return;
      _pages.jumpToPage(pages.indexOf(page));
      // A page that has only just been added (on the management screen) is not measured yet, and the
      // jump reports the one before it: the title follows what was asked for.
      if (_category != page) setState(() => _category = page);
    });
  }

  Future<void> _editSchedule() async {
    final chosen = await showDialog<AmbienceSchedule>(
      context: context,
      builder: (_) => _ScheduleDialog(initial: widget.owner?.schedule?.call() ?? _c.state.schedule ?? const AmbienceSchedule(), state: _c.state),
    );
    if (chosen == null) return;
    await _run(() => _c.setSchedule(chosen));
    if (mounted) setState(() {});
  }

  void _night() => Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(builder: (_) => AmbienceNightScreen(controls: _c, nextStart: widget.owner?.nextStart)),
      );

  /// The banner height set last, offered for the next new picture.
  double? _lastAspect;

  /// The name a page's banner is kept under.
  String _groupOf(String? page) => switch (page) { null => 'Ready', _selected => 'Selected', final c => c };

  /// Chooses, moves or takes away the banner picture of a group.
  Future<void> _editBanner(String group) async {
    final banners = widget.owner!.banners!;
    final current = banners.of(group);
    var choice = 'new';
    if (current != null) {
      final picked = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (current.sourcePath != null)
                  ListTile(
                    key: const Key('banner-move'),
                    leading: const Icon(Icons.crop_rounded),
                    title: const Text('Move and zoom this picture'),
                    onTap: () => Navigator.pop(ctx, 'move'),
                  ),
                ListTile(
                  key: const Key('banner-new'),
                  leading: const Icon(Icons.image_rounded),
                  title: const Text('Choose another picture'),
                  onTap: () => Navigator.pop(ctx, 'new'),
                ),
                ListTile(
                  key: const Key('banner-remove'),
                  leading: const Icon(Icons.delete_outline_rounded),
                  title: const Text('Take the picture away'),
                  onTap: () => Navigator.pop(ctx, 'remove'),
                ),
              ],
            ),
          ),
        ),
      );
      if (picked == null) return;
      choice = picked;
    }
    await _run(() async {
      if (choice == 'remove') return banners.remove(group);
      final path = choice == 'move' ? current!.sourcePath! : await banners.pick();
      if (path == null) return;
      final bytes = await banners.read(path);
      if (!mounted) return;
      final result = await Navigator.of(context).push<BannerResult>(MaterialPageRoute(
        builder: (_) => BannerCropScreen(
          bytes: bytes,
          group: _c.state.categoryName(group),
          // A new picture keeps the height this banner (or the last one set) has.
          framing: choice == 'move'
              ? current!.framing
              : BannerFraming(aspect: current?.framing.aspect ?? _lastAspect ?? ambienceBannerAspect),
        ),
      ));
      if (result == null) return;
      _lastAspect = result.framing.aspect;
      await banners.set(group, result.png, result.framing, newSource: choice == 'move' ? null : path);
    });
  }

  /// Chooses, moves or takes away the picture behind every page, and how much the colour covers it.
  Future<void> _editBackground() async {
    final banners = widget.owner!.banners!;
    final current = banners.of(ambienceBackgroundKey);
    final stage = MediaQuery.sizeOf(context);
    // The part of the screen under the top bar: the picture is cut to that shape.
    final aspect = stage.width / max(1.0, stage.height - MediaQuery.paddingOf(context).top - kToolbarHeight);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (banners.preset != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Ready-made'),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (final (i, (asset, name)) in ambienceBackgrounds.indexed)
                              Padding(
                                padding: const EdgeInsets.only(right: 12),
                                child: Semantics(
                                  button: true,
                                  label: 'Use the $name background',
                                  excludeSemantics: true,
                                  child: InkWell(
                                    key: Key('bg-preset-$i'),
                                    borderRadius: BorderRadius.circular(12),
                                    onTap: () => Navigator.pop(ctx, 'preset:$asset'),
                                    child: Column(
                                      children: [
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(12),
                                          child: Image.asset(asset, width: 64, height: 114, fit: BoxFit.cover, cacheWidth: 160),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(name, style: Theme.of(ctx).textTheme.bodySmall),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                if (current?.sourcePath != null)
                  ListTile(
                    key: const Key('bg-move'),
                    leading: const Icon(Icons.crop_rounded),
                    title: const Text('Move and zoom this picture'),
                    onTap: () => Navigator.pop(ctx, 'move'),
                  ),
                ListTile(
                  key: const Key('bg-new'),
                  leading: const Icon(Icons.image_rounded),
                  title: Text(current == null ? 'Choose a picture' : 'Choose another picture'),
                  onTap: () => Navigator.pop(ctx, 'new'),
                ),
                if (current != null)
                  ListTile(
                    key: const Key('bg-remove'),
                    leading: const Icon(Icons.delete_outline_rounded),
                    title: Text(_plain ? 'Take my picture away' : 'Use the picture that comes with the app'),
                    onTap: () => Navigator.pop(ctx, 'remove'),
                  ),
                if (current == null && !_plain)
                  ListTile(
                    key: const Key('bg-plain'),
                    leading: const Icon(Icons.format_color_fill_rounded),
                    title: const Text('Plain colours, no picture'),
                    onTap: () => Navigator.pop(ctx, 'plain'),
                  ),
                if (current == null && _plain)
                  ListTile(
                    key: const Key('bg-default'),
                    leading: const Icon(Icons.wallpaper_rounded),
                    title: const Text('Use the picture that comes with the app'),
                    onTap: () => Navigator.pop(ctx, 'default'),
                  ),
                if (current != null || !_plain)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Colour over the picture'),
                        Slider(
                          key: const Key('bg-dim'),
                          value: _dim,
                          max: 0.9,
                          divisions: 18,
                          semanticFormatterCallback: (v) => 'Colour over the picture ${(v * 100).round()} percent',
                          // Seen behind this sheet while sliding; kept when let go.
                          onChanged: (v) {
                            setState(() => _dim = v);
                            redraw(() {});
                          },
                          onChangeEnd: (v) async {
                            try {
                              await (await SharedPreferences.getInstance()).setDouble(_dimKey, v);
                            } catch (_) {
                              // Shown as asked; only not remembered.
                            }
                          },
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'plain' || choice == 'default') {
      setState(() => _plain = choice == 'plain');
      try {
        await (await SharedPreferences.getInstance()).setBool(_plainKey, _plain);
      } catch (_) {
        // Shown as asked; only not remembered.
      }
      return;
    }
    await _run(() async {
      if (choice == 'remove') return banners.remove(ambienceBackgroundKey);
      final path = choice == 'move'
          ? current!.sourcePath!
          : choice.startsWith('preset:')
              ? await banners.preset!(choice.substring(7))
              : await banners.pick();
      if (path == null) return;
      final bytes = await banners.read(path);
      if (!mounted) return;
      final result = await Navigator.of(context).push<BannerResult>(MaterialPageRoute(
        builder: (_) => BannerCropScreen(
          bytes: bytes,
          group: 'background',
          title: 'Background picture',
          square: true,
          render: (image, framing) => renderBanner(image, framing, width: 900),
          framing: choice == 'move' ? current!.framing : BannerFraming(aspect: aspect),
        ),
      ));
      if (result == null) return;
      await banners.set(ambienceBackgroundKey, result.png, result.framing, newSource: choice == 'move' ? null : path);
    });
  }

  /// Every page in one list, to jump to: with circles, or with each group's banner.
  Future<void> _groups(List<String?> pages) async {
    final owner = widget.owner;
    var banners = owner?.setListBanners != null && (owner!.listBanners?.call() ?? false);
    final choice = await showModalBottomSheet<({String? page})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, redraw) {
          final state = _c.state;
          void pick(String? page) => Navigator.pop(ctx, (page: page));
          void style(bool value) {
            redraw(() => banners = value);
            _run(() => owner!.setListBanners!(value));
          }

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.75),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (owner?.setListBanners != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            key: const Key('amb-list-circles'),
                            label: const Text('Circles'),
                            selected: !banners,
                            onSelected: (_) => style(false),
                          ),
                          ChoiceChip(
                            key: const Key('amb-list-banners'),
                            label: const Text('Banners'),
                            selected: banners,
                            onSelected: (_) => style(true),
                          ),
                        ],
                      ),
                    ),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final page in pages)
                            if (banners) _groupBanner(ctx, state, page, () => pick(page)) else _groupRow(state, page, () => pick(page)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (choice != null && mounted) _goTo(pages, choice.page);
  }

  /// How many sounds a group has: "8 sounds", or "3 of 8 sounds" while some have no file yet. The
  /// Selected page says it in its name.
  String? _countOf(AmbienceState state, String? page) {
    if (page == _selected) return null;
    final sounds = [for (final s in state.sounds) if (page == null ? s.available : s.category == page) s];
    final ready = sounds.where((s) => s.available).length;
    final all = sounds.length;
    final word = 'sound${all == 1 ? '' : 's'}';
    return ready == all ? '$all $word' : '$ready of $all $word';
  }

  Key _groupKey(String? page) => ValueKey('amb-cat-${page == _selected ? 'selected' : page ?? 'ready'}');

  Color _colorOf(String? page) => ambienceColor(page == _selected ? ambienceSelectedPage : page);

  /// A group's (or the background's) own picture: the owner's, or the one the playing phone sent.
  AmbienceBannerView? _picture(String key) {
    final own = widget.owner?.banners?.of(key);
    if (own != null) return own;
    final c = _c;
    final sent = c is AmbiencePictures ? (c as AmbiencePictures).pictureOf(key) : null;
    return sent == null ? null : (image: sent.image, sourcePath: null, framing: BannerFraming(aspect: sent.aspect));
  }

  Widget _groupRow(AmbienceState state, String? page, VoidCallback onTap) {
    final own = _picture(_groupOf(page));
    return ListTile(
      key: _groupKey(page),
      leading: CircleAvatar(backgroundColor: _colorOf(page), foregroundImage: own?.image, radius: 18),
      title: Text(_titleOf(page, state)),
      subtitle: _countOf(state, page) == null ? null : Text(_countOf(state, page)!),
      trailing: page == _category ? const Icon(Icons.check_rounded) : null,
      onTap: onTap,
    );
  }

  Widget _groupBanner(BuildContext context, AmbienceState state, String? page, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: Semantics(
          button: true,
          selected: page == _category,
          child: InkWell(
            key: _groupKey(page),
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 100,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _art(state, page),
                    if (page == _category)
                      const Positioned(top: 8, right: 8, child: Icon(Icons.check_circle_rounded, color: Colors.white)),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      left: 8,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(12)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            child: Text(
                                [_titleOf(page, state), if (_countOf(state, page) case final n?) n].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: Colors.white)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  bool _needsPhones(AmbienceState state, String? page) =>
      ambienceNeedsHeadphones(page) || state.categoryList.any((c) => c.id == page && c.headphones);

  /// A group's picture: the owner's own, or its color with some of its sounds. A faint pair of
  /// headphones lies over the groups that need them.
  Widget _art(AmbienceState state, String? page, {bool keyed = true}) {
    final own = _picture(_groupOf(page));
    final shown = [
      for (final s in state.sounds)
        if (switch (page) { null => s.available, _selected => state.active.containsKey(s.id), final c => s.category == c }) s,
    ].take(5).toList();
    final phones = _needsPhones(state, page);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (own != null)
          Image(
            key: keyed ? const Key('amb-banner-picture') : null,
            image: own.image,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => ColoredBox(color: _colorOf(page)),
          )
        else
          ColoredBox(
            color: Color.alphaBlend(Colors.white.withValues(alpha: 0.10), _colorOf(page)),
            child: phones
                ? null
                : ExcludeSemantics(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < shown.length; i++)
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                child: AmbiencePicture(ambienceIconName(shown[i]), size: i.isEven ? 64 : 46, color: Colors.white54),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        if (phones)
          ExcludeSemantics(
            child: FittedBox(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.headphones_rounded, key: keyed ? const Key('amb-headphones-art') : null, color: Colors.white.withValues(alpha: 0.22)),
              ),
            ),
          ),
      ],
    );
  }

  /// A sideways swipe over the banner turns the page, as over the sounds.
  void _turn(List<String?> pages, double velocity) {
    final way = velocity.abs() > 300 ? -velocity.sign : (_swipe.abs() > 50 ? -_swipe.sign : 0.0);
    _swipe = 0;
    if (way == 0 || !_pages.hasClients) return;
    final next = pages.indexOf(pages.contains(_category) ? _category : null) + way.toInt();
    if (next < 0 || next >= pages.length) return;
    _pages.animateToPage(next, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  void _headphonesInfo() => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.headphones_rounded),
          title: const Text('Use headphones'),
          content: const Text('A binaural beat is two tones a little apart, one for each ear; the beat is what you hear '
              'between them. It needs stereo headphones. On a speaker the two tones just blend together.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );

  void _folderInfo(String folder) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Watched folder'),
          content: Text('New files in "${folder.split(RegExp(r'[\\/]')).last}" named like a sound are added by themselves.',
              key: const Key('amb-watching')),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );

  Future<void> _manage(AmbienceOwner owner) async {
    final at = _category;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AmbienceManageScreen(
        controls: _c,
        organizer: owner.organizer!,
        onSound: _fileMenu,
        onAddSound: _addOwn,
        onBanner: owner.banners == null ? null : _editBanner,
        bannerOf: owner.banners == null ? null : (id) => owner.banners!.of(id)?.image,
      ),
    ));
    // Back on the group left, wherever it is in the order now.
    if (mounted) _goTo(_pageList, _pageList.contains(at) ? at : null);
  }

  Future<void> _musicOptions(AmbienceOwner owner) => showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, redraw) {
            final now = owner.musicOptions!();
            Future<void> set({bool? together, bool? stopSong}) async {
              await _run(() => owner.setMusicOptions!(together: together, stopSong: stopSong));
              if (ctx.mounted) redraw(() {});
            }

            return AlertDialog(
              title: const Text('Song and sounds'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SwitchListTile(
                      key: const Key('amb-together'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Always play together'),
                      subtitle: Text(now.together
                          ? 'Wherever the song is started, it and the sounds play together.'
                          : 'Only a song started from the Music tile plays along; started elsewhere, it stops the sounds.'),
                      value: now.together,
                      onChanged: (v) => set(together: v),
                    ),
                    SwitchListTile(
                      key: const Key('amb-stop-song'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Stop pauses the song too'),
                      subtitle: Text(now.stopSong
                          ? 'The Stop button and the sleep timer silence the song and the sounds.'
                          : 'The Stop button and the sleep timer stop the sounds only.'),
                      value: now.stopSong,
                      onChanged: (v) => set(stopSong: v),
                    ),
                  ],
                ),
              ),
              actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
            );
          },
        ),
      );

  List<MadeJourney>? _made;

  static String _megabytes(int bytes) => bytes < 1024 * 1024 ? '${(bytes / 1024).round()} KB' : '${(bytes / (1024 * 1024)).round()} MB';

  Future<void> _chooseJourneyTone() async {
    final tone = await showDialog<JourneyTone>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Tone of the journeys'),
        children: [
          for (final t in JourneyTone.values)
            ListTile(
              key: Key('amb-set-journey-${t.name}'),
              title: Text(t.short),
              subtitle: Text(switch (t) {
                JourneyTone.binaural => 'Each ear gets its own tone. Stereo headphones.',
                JourneyTone.isochronic => 'One tone that pulses. Also on the speaker.',
                JourneyTone.solfeggio => 'One steady tone; only its loudness changes.',
              }),
              trailing: t == _c.state.journeyTone ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, t),
            ),
        ],
      ),
    );
    if (tone != null && mounted) await _run(() => _c.setJourneyTone(tone));
  }

  /// Picks SBG files (a folder, or some files) and imports them.
  Future<SbgImportResult?> _importSbg(bool folder) async {
    final owner = widget.owner!;
    SbgImportResult? result;
    await _run(() async {
      final picked = await owner.pickSbg!(folder);
      if (picked == null || picked.isEmpty) return;
      result = await owner.importSbg!(picked);
    });
    return result;
  }

  /// One picture for all of the sounds of [ids] (the sessions of a group), chosen from the same pictures as for any sound.
  Future<void> _changeGroupPictures(List<String> ids) async {
    final first = ids.isEmpty ? null : _c.state.sound(ids.first);
    final owner = widget.owner;
    if (first == null || owner?.setIcon == null || !mounted) return;
    final picked = await showModalBottomSheet<({String? icon})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _IconSheet(sound: first),
    );
    if (picked == null) return;
    await _run(() async {
      for (final id in ids) {
        await owner!.setIcon!(id, picked.icon);
      }
    });
  }

  /// The picture of a journey, chosen from the same pictures as for any sound.
  Future<void> _changeJourneyPicture(String id) async {
    final sound = _c.state.sound(id);
    final owner = widget.owner;
    if (sound == null || owner?.setIcon == null || !mounted) return;
    final picked = await showModalBottomSheet<({String? icon})>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _IconSheet(sound: sound),
    );
    if (picked != null) await _run(() => owner!.setIcon!(id, picked.icon));
  }

  /// The made journeys, one by one, to choose what to delete.
  Future<void> _manageJourneys(JourneyStorage storage) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MadeJourneysScreen(storage: storage, own: _c.state.ownJourneys)));
    try {
      final list = await storage.list();
      if (mounted) setState(() => _made = list);
    } catch (_) {}
  }

  void _openSettings(String? page) {
    // How much room the made journeys take, read when the window opens.
    final storage = widget.owner?.journeyStorage;
    if (storage != null) unawaited(storage.list().then((m) => mounted ? setState(() => _made = m) : null).catchError((Object _) {}));
    _openSettingsWindow(page);
  }

  void _openSettingsWindow(String? page) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => AmbienceSettingsScreen(groups: () => _settingsGroups(widget.owner, page))),
      );

  Future<void> _chooseGroupList(AmbienceOwner owner) async {
    final banners = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Group list'),
        children: [
          for (final (value, label, hint) in const [
            (false, 'Circles', 'Each group as a round picture.'),
            (true, 'Banners', 'Each group with its banner picture.'),
          ])
            ListTile(
              key: Key('amb-set-list-${value ? 'banners' : 'circles'}'),
              title: Text(label),
              subtitle: Text(hint),
              trailing: value == (owner.listBanners?.call() ?? false) ? const Icon(Icons.check_rounded) : null,
              onTap: () => Navigator.pop(ctx, value),
            ),
        ],
      ),
    );
    if (banners != null && mounted) await _run(() => owner.setListBanners!(banners));
  }

  /// What can be set for Ambience, in groups.
  List<AmbienceSettingGroup> _settingsGroups(AmbienceOwner? owner, String? page) {
    final state = _c.state;
    final folder = owner?.watchedFolder?.call();
    String onOff(bool v) => v ? 'on' : 'off';
    String two(int n) => n.toString().padLeft(2, '0');
    final music = owner?.musicOptions?.call();
    final schedule = owner?.schedule?.call() ?? state.schedule;
    final own = owner?.banners?.of(ambienceBackgroundKey);
    return [
      AmbienceSettingGroup('Volume', [
        AmbienceSettingItem(
          key: 'amb-set-step',
          icon: Icons.linear_scale_rounded,
          title: 'Volume steps',
          subtitle: _volumeStep == 0 ? 'Smooth: the sliders go to any value' : 'The sliders snap to $_volumeStep%',
          keywords: 'volume slider snap step smooth fine percent',
          onTap: _chooseVolumeStep,
        ),
        AmbienceSettingItem(
          key: 'amb-set-max',
          icon: Icons.hearing_rounded,
          title: 'Loudest allowed',
          subtitle: '${(state.maxVolume * 100).round()}% (no volume goes above it)',
          keywords: 'maximum volume limit loud ears safe',
          onTap: _maxVolume,
        ),
      ]),
      if (owner?.setMusicOptions != null && music != null)
        AmbienceSettingGroup('Song and sounds', [
          AmbienceSettingItem(
            key: 'amb-music-options',
            icon: Icons.queue_music_rounded,
            title: 'The song with the sounds',
            subtitle: 'Always play together: ${onOff(music.together)} · Stop also pauses the song: ${onOff(music.stopSong)}',
            keywords: 'music song player together stop pause layer',
            onTap: () => _musicOptions(owner!),
          ),
        ]),
      if (schedule != null)
        AmbienceSettingGroup('Bedtime', [
          AmbienceSettingItem(
            key: 'amb-set-schedule',
            icon: Icons.alarm_rounded,
            title: 'Bedtime schedule',
            subtitle: schedule.enabled
                ? 'Starts at ${two(schedule.hour)}:${two(schedule.minute)}'
                    '${state.mixes.where((m) => m.id == schedule.mixId).map((m) => ' with ${m.name}').firstOrNull ?? ''}'
                : 'Off',
            keywords: 'sleep timer alarm bedtime night start automatically',
            onTap: _editSchedule,
          ),
        ]),
      AmbienceSettingGroup('Journeys', [
        AmbienceSettingItem(
          key: 'amb-set-journey-tone',
          icon: Icons.route_rounded,
          title: 'Tone of the journeys',
          subtitle: state.journeyTone.label,
          keywords: 'journey binaural isochronic headphones speaker beat pulse',
          onTap: _chooseJourneyTone,
        ),
        AmbienceSettingItem(
          key: 'amb-set-journey-live',
          icon: Icons.stream_rounded,
          title: 'How journeys are made',
          subtitle: state.journeyLive ? 'As they play: nothing is kept' : 'Made once and kept in a file',
          keywords: 'journey live stream render file save battery',
          onTap: () => _run(() => _c.setJourneyLive(!state.journeyLive)),
        ),
        if (owner?.journeyStorage case final storage?)
          AmbienceSettingItem(
            key: 'amb-set-journey-files',
            icon: Icons.storage_rounded,
            title: 'Made journeys',
            subtitle: _made == null
                ? 'Saved so each is made only once'
                : (_made!.isEmpty
                    ? 'None yet: each is made the first time it is played'
                    : '${_made!.length} saved, ${_megabytes(_made!.fold(0, (sum, m) => sum + m.bytes))}; tap to choose what to delete'),
            keywords: 'journey storage space clear delete rendered files',
            onTap: () => _manageJourneys(storage),
          ),
      ]),
      AmbienceSettingGroup('How it looks', [
        AmbienceSettingItem(
          key: 'amb-columns',
          icon: Icons.grid_view_rounded,
          title: 'Sounds in a row',
          subtitle: _columns == null ? 'Automatic: as many as fit' : '$_columns in a row (you can also pinch)',
          keywords: 'columns grid size tiles pinch zoom',
          onTap: _chooseColumns,
        ),
        AmbienceSettingItem(
          key: 'amb-look',
          icon: Icons.crop_square_rounded,
          title: 'Sounds that are on',
          subtitle: 'Emoji: ${_solidEmoji ? 'solid white' : 'bordered'} · Icons: ${_solidIcons ? 'solid white' : 'bordered'}',
          keywords: 'bordered solid white border tile selected emoji icon',
          onTap: _chooseLook,
        ),
        if (owner?.setListBanners != null)
          AmbienceSettingItem(
            key: 'amb-set-list',
            icon: Icons.view_carousel_rounded,
            title: 'Group list',
            subtitle: (owner!.listBanners?.call() ?? false) ? 'Banners' : 'Circles',
            keywords: 'groups categories list circles banners',
            onTap: () => _chooseGroupList(owner),
          ),
        if (owner?.banners != null)
          AmbienceSettingItem(
            key: 'amb-background',
            icon: Icons.wallpaper_rounded,
            title: 'Background picture',
            subtitle: own != null ? 'Your picture' : (_plain ? 'Plain colours, no picture' : 'Dusk (comes with the app)'),
            keywords: 'wallpaper image photo dusk glow plain colour dim',
            closes: true,
            onTap: _editBackground,
          ),
        AmbienceSettingItem(
          key: 'amb-fireflies',
          icon: Icons.auto_awesome_rounded,
          title: 'Fireflies on my sounds',
          subtitle: _fireflies.on
              ? 'On · size ${(_fireflies.size * 100).round()}% · brightness ${(_fireflies.brightness * 100).round()}%'
              : 'Off',
          keywords: 'firefly glow animation custom own sounds size brightness',
          onTap: _chooseFireflies,
        ),
      ]),
      if (owner != null)
      AmbienceSettingGroup('Your sounds', [
        if (owner.organizer != null)
          AmbienceSettingItem(
            key: 'amb-manage',
            icon: Icons.tune_rounded,
            title: 'Categories and sounds',
            subtitle: 'Make groups, put sounds in order, move or rename them',
            keywords: 'organize category group move sort rename delete',
            closes: true,
            onTap: () async => _manage(owner),
          ),
        if (owner.online != null)
          AmbienceSettingItem(
            key: 'amb-online',
            icon: Icons.travel_explore_rounded,
            title: 'Find sounds online',
            subtitle: 'Search Freesound, or open Pixabay',
            keywords: 'freesound pixabay download internet search new',
            closes: true,
            onTap: () async => _findOnline(page: page),
          ),
        if (owner.creditOf != null)
          AmbienceSettingItem(
            key: 'amb-credits',
            icon: Icons.copyright_rounded,
            title: 'Sound credits',
            subtitle: 'Who made the sounds you downloaded',
            keywords: 'copyright author licence attribution freesound',
            closes: true,
            onTap: () async => _credits(),
          ),
        if (owner.pickFolder != null)
          AmbienceSettingItem(
            key: 'amb-import',
            icon: Icons.drive_folder_upload_rounded,
            title: 'Import a folder',
            subtitle: 'Add all the sounds in a folder at once',
            keywords: 'add files folder many bulk',
            closes: true,
            onTap: _importFolder,
          ),
        if (owner.pickFolder != null && owner.checkFolder != null)
          AmbienceSettingItem(
            key: 'amb-check',
            icon: Icons.refresh_rounded,
            title: 'Rescan the folder',
            subtitle: 'Look for new files in the folder you imported',
            keywords: 'scan refresh new files watch',
            closes: true,
            onTap: () async => folder == null
                ? _snack('Import a folder first. Rescan then picks up its new files.')
                : _checkFolder(asked: true),
          ),
        if (folder != null && owner.watchFolder != null)
          AmbienceSettingItem(
            key: 'amb-unwatch',
            icon: Icons.link_off_rounded,
            title: 'Stop watching the folder',
            subtitle: 'New files in the folder are no longer picked up',
            keywords: 'watch folder stop forget',
            closes: true,
            onTap: () => _run(() => owner.watchFolder!(null)),
          ),
      ]),
    ];
  }

  /// The buttons at the top right: about the watched folder, and a menu of what is not needed often.
  List<Widget> _actions(String? page) {
    final owner = widget.owner;
    final search = IconButton(
      key: const Key('amb-search'),
      tooltip: 'Search the sounds',
      icon: const Icon(Icons.search_rounded),
      onPressed: _openSearch,
    );
    // The other phone's menu has the settings that work from there (what is left is in the playing phone).
    final folder = owner?.watchedFolder?.call();
    PopupMenuItem<String> item(String key, IconData icon, String text) => PopupMenuItem(
          key: Key(key),
          value: key,
          child: Row(children: [Icon(icon, size: 22), const SizedBox(width: 12), Flexible(child: Text(text))]),
        );
    final items = [
      item('amb-settings', Icons.settings_rounded, 'Settings'),
      if (owner?.banners != null) item('amb-banner-edit', Icons.add_photo_alternate_outlined, 'Banner picture of this page'),
    ];
    return [
      search,
      if (folder != null)
        IconButton(
          key: const Key('amb-info'),
          tooltip: 'About the watched folder',
          icon: const Icon(Icons.info_outline_rounded),
          onPressed: () => _folderInfo(folder),
        ),
        PopupMenuButton<String>(
          key: const Key('amb-menu'),
          onSelected: (choice) {
            switch (choice) {
              case 'amb-settings':
                _openSettings(page);
              case 'amb-banner-edit':
                _editBanner(_groupOf(page));
            }
          },
          itemBuilder: (_) => items,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final state = _c.state;
        if (state.sounds.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.title)),
            body: state.error == null
                ? const Center(child: CircularProgressIndicator())
                : Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(state.error!, textAlign: TextAlign.center))),
          );
        }
        // A page for what is ready, one for what is on, then one for each group; swipe between them, or tap
        // the title for the list. The owner can always add a sound of their own.
        // In the owner's order: those with something in them, and on the playing phone also the owner's own
        // categories while still empty.
        final used = {for (final s in state.sounds) s.category};
        final all = <String>{
          for (final c in state.categoryList)
            if (used.contains(c.id) ||
                (widget.owner != null && (c.custom || c.id == ambienceOwnCategory)) ||
                (widget.owner?.addTone != null && c.id == ambienceCustomToneCategory) ||
                (widget.owner?.pickSbg != null && c.id == ambienceSbgCategory))
              c.id,
        };
        final pages = <String?>[null, _selected, ...all];
        final chosen = pages.contains(_category) ? _category : null;
        if (!listEquals(pages, _pageList)) {
          _pageList = pages;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _pages.hasClients) _pages.jumpToPage(pages.indexOf(chosen));
          });
        }
        final color = _colorOf(chosen);
        final query = _query;
        // The owner's picture, else the one that comes with the app (unless plain colours were chosen).
        final ImageProvider? background =
            _picture(ambienceBackgroundKey)?.image ?? (_plain ? null : const AssetImage(ambienceDefaultBackground));
        // Read above this screen's own Scaffold, which keeps it from what is inside.
        final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
        final screen = Scaffold(
          // The top bar changes colour along with the page, not before it.
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(kToolbarHeight),
            child: TweenAnimationBuilder<Color?>(
              tween: ColorTween(end: color),
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 650),
              curve: Curves.easeInOut,
              builder: (context, bar, _) => AppBar(
                title: query == null ? Text(widget.title) : _searchField(),
                automaticallyImplyLeading: query == null,
                backgroundColor: bar ?? color,
                foregroundColor: Colors.white,
                actions: query == null
                    ? _actions(chosen)
                    : [
                        IconButton(
                          key: const Key('amb-search-close'),
                          tooltip: 'Close the search',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: _closeSearch,
                        ),
                      ],
              ),
            ),
          ),
          body: Stack(
          fit: StackFit.expand,
          children: [
          // The owner's picture behind every page, under a veil of the page's colour.
          if (background != null)
            Image(key: const Key('amb-background-picture'), image: background, fit: BoxFit.cover, gaplessPlayback: true),
          AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 650),
          curve: Curves.easeInOut,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                background == null ? color : color.withValues(alpha: _dim),
                background == null
                    ? Color.lerp(color, Colors.black, 0.35)!
                    : Color.lerp(color, Colors.black, 0.35)!.withValues(alpha: min(1.0, _dim + 0.15)),
              ],
            ),
          ),
          child: Theme(
            data: ambienceTheme(Theme.of(context), color),
            child: Material(
              type: MaterialType.transparency,
              child: Builder(
                builder: (context) {
                  final theme = Theme.of(context);
                  return Column(
                    children: [
                      if (query == null) _banner(theme, state, pages, chosen),
                      _status(theme, state),
                      if (query == null) _dots(pages.length, pages.indexOf(chosen)),
                      Expanded(
                        child: PinchZoom(
                          onStep: _zoom,
                          child: query != null
                              ? _found(theme, state, all, query)
                              : PageView.builder(
                                  key: const Key('amb-pages'),
                                  controller: _pages,
                                  itemCount: pages.length,
                                  onPageChanged: (i) {
                                    if (i >= pages.length || pages[i] == _category) return;
                                    setState(() => _category = pages[i]);
                                  },
                                  itemBuilder: (context, i) => _page(theme, state, all, pages[i]),
                                ),
                        ),
                      ),
                      // Out of the way of the keyboard, so the results have room.
                      if (query == null || !typing) _controls(theme, state, pages, color),
                    ],
                  );
                },
              ),
            ),
          ),
          ),
          ],
          ),
        );
        // The phone's Back button closes the search first.
        return PopScope(
          canPop: query == null,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && mounted) _closeSearch();
          },
          child: screen,
        );
      },
    );
  }

  Widget _searchField() => TextField(
        key: const Key('amb-search-field'),
        controller: _search,
        autofocus: true,
        textInputAction: TextInputAction.search,
        style: const TextStyle(color: Colors.white, fontSize: 18),
        cursorColor: Colors.white,
        decoration: const InputDecoration(
          hintText: 'Sound or group',
          hintStyle: TextStyle(color: Colors.white70),
          border: InputBorder.none,
          filled: false,
        ),
        onChanged: (v) => setState(() => _query = v),
      );

  /// The sounds whose name, with their group's, holds every word typed; under their groups.
  Widget _found(ThemeData theme, AmbienceState state, Set<String> all, String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final groups = [
      if (words.isNotEmpty)
        for (final c in all)
          (
            c,
            [
              for (final s in state.sounds)
                if (s.category == c && words.every('${s.name} ${state.categoryName(c)}'.toLowerCase().contains)) s,
            ],
          ),
    ].where((g) => g.$2.isNotEmpty).toList();
    if (groups.isEmpty) {
      return Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            words.isEmpty ? 'Type the name of a sound or a group.' : 'No sound matches "${query.trim()}".',
            key: const Key('amb-search-note'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final (:width, :side) = _tileSize(box.maxWidth);
        return ListView(
          key: const Key('amb-found'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          children: [
            for (final (c, sounds) in groups) ...[
              _Heading(state.categoryName(c), key: ValueKey('amb-found-$c')),
              Wrap(children: [for (final s in sounds) SizedBox(width: width, child: _tile(theme, state, s, side))]),
            ],
          ],
        );
      },
    );
  }

  /// The picture across the top, with the group's name on it. Swiping it turns the page.
  /// [child] with the picture behind it blurred, cut to a pill of [radius].
  Widget _frosted(double radius, Widget child) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8), child: child),
      );

  /// How high a page's banner is: as the owner set it, but the sounds always keep most of the screen.
  double _bannerHeight(String? page, double width) {
    final screen = MediaQuery.sizeOf(context).height;
    final own = _picture(_groupOf(page));
    return own != null ? max(72.0, min(width / own.framing.aspect, screen * 0.3)) : (screen >= 700 ? 120 : 76);
  }

  /// The picture across the top, with the group's name on it. Swiping it turns the page; swiping the
  /// pages fades one banner into the next, following the finger, and changes the height with it.
  Widget _banner(ThemeData theme, AmbienceState state, List<String?> pages, String? page) {
    return GestureDetector(
      key: const Key('amb-banner'),
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _swipe = 0,
      onHorizontalDragUpdate: (d) => _swipe += d.delta.dx,
      onHorizontalDragEnd: (d) => _turn(pages, d.primaryVelocity ?? 0),
      child: LayoutBuilder(
        builder: (context, box) => AnimatedBuilder(
          animation: _pages,
          builder: (context, _) {
            var at = pages.indexOf(page).toDouble();
            if (_pages.hasClients && _pages.position.hasPixels && _pages.position.hasContentDimensions) {
              at = _pages.page ?? at;
            }
            at = at.clamp(0.0, (pages.length - 1).toDouble());
            // At rest the banner is the page chosen (a page just added may not be measured yet); only
            // while the pages are between two of them is there a second banner.
            final resting = (at - at.roundToDouble()).abs() < 0.001;
            final from = resting ? max(0, pages.indexOf(page)) : at.floor();
            final to = resting ? from : min(from + 1, pages.length - 1);
            final blend = to == from ? 0.0 : (at - from).clamp(0.0, 1.0);
            final height = _bannerHeight(pages[from], box.maxWidth) +
                (_bannerHeight(pages[to], box.maxWidth) - _bannerHeight(pages[from], box.maxWidth)) * blend;
            return SizedBox(
              width: double.infinity,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _bannerFace(theme, state, pages, pages[from], box.maxWidth, keyed: true),
                  if (blend > 0.001)
                    Opacity(opacity: blend, child: _bannerFace(theme, state, pages, pages[to], box.maxWidth, keyed: false)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// One page's banner: its picture and its name. [keyed] is false for the second one while two show.
  Widget _bannerFace(ThemeData theme, AmbienceState state, List<String?> pages, String? page, double width, {required bool keyed}) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _art(state, page, keyed: keyed),
        Center(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Frosted: the picture behind the name is blurred, so the name stays sharp.
                  _frosted(
                    20,
                    Material(
                      color: Colors.black.withValues(alpha: 0.4),
                      child: InkWell(
                        key: keyed ? const Key('amb-title') : null,
                        onTap: () => _groups(pages),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ConstrainedBox(
                                constraints: BoxConstraints(maxWidth: max(80, width - 64)),
                                child: Text(_titleOf(page, state),
                                    key: keyed ? const Key('amb-title-text') : null,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleLarge),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_needsPhones(state, page)) ...[
                    const SizedBox(height: 4),
                    Material(
                      color: Colors.black.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        key: keyed ? const Key('amb-headphones') : null,
                        borderRadius: BorderRadius.circular(14),
                        onTap: _headphonesInfo,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.headphones_rounded, size: 16),
                              const SizedBox(width: 6),
                              Text('Use headphones', style: theme.textTheme.labelMedium),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// What is playing.
  Widget _status(ThemeData theme, AmbienceState state) {
    final count = state.active.length;
    final timer = state.timerMinutes;
    return Container(
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.18),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Text(
        [
          state.mixName ?? (count == 0 ? 'Tap a sound to begin' : '$count sound${count == 1 ? '' : 's'} on'),
          if (state.mixName != null) '$count sound${count == 1 ? '' : 's'}',
          if (state.onceLeft case final once?) '${_left(once)} of the sound left',
          if (timer != null) '${_left(state.secondsLeft ?? timer * 60)} left',
        ].join(' · '),
        key: const Key('amb-status'),
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleSmall,
      ),
    );
  }

  Widget _dots(int count, int at) => ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 7,
            runSpacing: 4,
            children: [
              for (var i = 0; i < count; i++)
                Container(
                  width: i == at ? 9 : 6,
                  height: i == at ? 9 : 6,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: i == at ? Colors.white : Colors.white38),
                ),
            ],
          ),
        ),
      );

  /// The floating bar (mixes, play, stop, what is on), the volume of everything, and the round buttons.
  Widget _controls(ThemeData theme, AmbienceState state, List<String?> pages, Color color) {
    final master = _dragging['*'] ?? state.master;
    final count = state.active.length;
    final timer = state.timerMinutes;
    Widget round(String key, String tip, IconData icon, VoidCallback? onPressed, {bool lit = false}) => IconButton(
          key: Key(key),
          tooltip: tip,
          icon: Icon(icon),
          style: IconButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: lit ? 0.9 : 0.16),
            foregroundColor: lit ? color : Colors.white,
          ),
          onPressed: onPressed,
        );
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: Colors.black.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(22),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                        key: const Key('amb-mixes'),
                        tooltip: 'Mixes',
                        icon: const Icon(Icons.favorite_rounded),
                        onPressed: widget.enabled ? _mixes : null),
                    const SizedBox(width: 8),
                    IconButton(
                      key: const Key('amb-play'),
                      tooltip: state.playing ? 'Pause' : 'Play',
                      iconSize: 34,
                      icon: Icon(state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                      onPressed: widget.enabled && count > 0 ? () => _run(state.playing ? _c.pause : _c.play) : null,
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                        key: const Key('amb-stop'),
                        tooltip: 'Stop',
                        iconSize: 30,
                        icon: const Icon(Icons.stop_rounded),
                        onPressed: widget.enabled ? () => _run(_c.stop) : null),
                    const SizedBox(width: 8),
                    IconButton(
                      key: const Key('amb-selected'),
                      tooltip: 'What is on',
                      icon: Badge(
                        isLabelVisible: count > 0,
                        backgroundColor: Colors.white,
                        textColor: color,
                        label: Text('$count', key: const Key('amb-selected-count')),
                        child: const Icon(Icons.visibility_rounded),
                      ),
                      onPressed: () => _goTo(pages, _selected),
                    ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                const Icon(Icons.volume_up_rounded, size: 22),
                Expanded(
                  child: Slider(
                    key: const Key('amb-master'),
                    value: master.clamp(0.0, 1.0),
                    divisions: _stepDivisions,
                    semanticFormatterCallback: (v) => 'Volume of all sounds ${(v * 100).round()} percent',
                    // The slider stops at the loudest allowed.
                    onChanged: widget.enabled ? (v) => setState(() => _dragging['*'] = v.clamp(0.0, state.maxVolume)) : null,
                    onChangeEnd: (v) async {
                      await _run(() => _c.setMaster(v.clamp(0.0, state.maxVolume)));
                      if (mounted) setState(() => _dragging.remove('*'));
                    },
                  ),
                ),
                SizedBox(width: 32, child: Text('${(master * 100).round()}', textAlign: TextAlign.end)),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                round('amb-home', 'Ready sounds', Icons.home_rounded, () => _goTo(pages, null)),
                round('amb-timer', 'Sleep timer', Icons.timer_rounded, widget.enabled ? _timer : null, lit: timer != null),
                if (widget.owner?.setSchedule != null || state.schedule != null)
                  round('amb-schedule', 'Bedtime schedule', Icons.alarm_rounded, _editSchedule,
                      lit: (widget.owner?.schedule?.call() ?? state.schedule)?.enabled ?? false),
                if (widget.owner?.night ?? false) round('amb-night', 'Night mode', Icons.bedtime_rounded, _night),
                round('amb-groups', 'All groups', Icons.dashboard_rounded, () => _groups(pages)),
                round('amb-max', 'Maximum volume', Icons.hearing_rounded, _maxVolume),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// One page: the sounds ready to play (by category), or every place of one category.
  Widget _page(ThemeData theme, AmbienceState state, Set<String> all, String? page) {
    if (page == _selected) return _selectedPage(theme, state);
    if (page == ambienceSbgCategory) {
      final o = widget.owner;
      return SbgPage(
        state: state,
        enabled: widget.enabled,
        onPlay: (id) => _run(() => _c.setActive(id, true)),
        onStop: (id) => _run(() => _c.setActive(id, false)),
        onPreview: (id) => _run(() => _c.previewSbg(id)),
        onImport: o?.pickSbg == null || o?.importSbg == null ? null : _importSbg,
        onNotes: o?.sbgNotes,
        onArrange: o?.arrangeSbg == null ? null : (ids) => _run(() => o!.arrangeSbg!(ids)),
        columns: _columns,
        onDelete: o?.deleteSbg == null ? null : (ids) => _run(() => o!.deleteSbg!(ids)),
        onIcon: o?.setIcon == null ? null : _changeJourneyPicture,
        onGroupIcon: o?.setIcon == null ? null : _changeGroupPictures,
      );
    }
    if (page == ambienceJourneyCategory) {
      return JourneyPage(
        state: state,
        enabled: widget.enabled,
        onPlay: (id) => _run(() => _c.setActive(id, true)),
        onStop: (id) => _run(() => _c.setActive(id, false)),
        onTone: (tone) => _run(() => _c.setJourneyTone(tone)),
        onHz: (hz) => _run(() => _c.setJourneyFrequency(hz)),
        onLive: (live) => _run(() => _c.setJourneyLive(live)),
        onSave: (journey) => _run(() => _c.saveJourney(journey)),
        onDelete: (id) => _run(() => _c.deleteJourney(id)),
        onIcon: widget.owner?.setIcon == null ? null : _changeJourneyPicture,
        onUnder: (id, sound) => _run(() => _c.setJourneyUnderneath(id, sound)),
        onUnderReset: (id) => _run(() => _c.resetJourneyUnderneath(id)),
        controls: _c,
      );
    }
    final owner = widget.owner;
    bool visible(AmbienceSound s) => page == null ? s.available && s.category != ambienceSbgCategory : s.category == page;
    final categories = [
      for (final c in all)
        if (page == c ||
            (page == null &&
                c != ambienceSbgCategory &&
                (state.sounds.any((s) => s.category == c && s.available) || (c == ambienceOwnCategory && owner != null))))
          c,
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final (:width, :side) = _tileSize(box.maxWidth);
        return ListView(
          key: PageStorageKey('amb-list-${page ?? 'ready'}'),
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          children: [
            for (final c in categories) ...[
              // A group's own page is already named by the title above.
              if (page == null)
                _Heading(state.categoryName(c), key: ValueKey('amb-group-$c'))
              else
                SizedBox(key: ValueKey('amb-group-$c'), height: 4),
              Wrap(
                children: [
                  for (final s in state.sounds.where((s) => s.category == c && visible(s)))
                    SizedBox(width: width, child: _tile(theme, state, s, side)),
                  if (owner != null && (c == ambienceOwnCategory || (page == c && state.categoryList.any((x) => x.id == c && x.custom))))
                    SizedBox(width: width, child: _addTile(theme, side, c == ambienceOwnCategory ? null : c)),
                  if (owner?.addTone != null && c == ambienceCustomToneCategory && page == c)
                    SizedBox(width: width, child: _toneTile(theme, side)),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  /// Only what is switched on, each with its volume.
  Widget _selectedPage(ThemeData theme, AmbienceState state) {
    final on = [for (final id in state.active.keys) if (state.sound(id) case final s?) s];
    const emptyWords = 'Nothing is switched on. Tap a sound on another page to add it here.';
    if (on.isEmpty && state.music == null) {
      return const Center(child: EmptyStateAnimation(message: emptyWords));
    }
    return LayoutBuilder(
      builder: (context, box) {
        final (:width, :side) = _tileSize(box.maxWidth);
        // The player's song is one group, the sounds another, with a line between them.
        final song = state.music == null
            ? const <Widget>[]
            : [_music(theme, state.music!, width), const Divider(key: Key('amb-selected-divider'), height: 28)];
        if (on.isEmpty) {
          // Nothing is on: the animation sits in the middle of the room left under the song.
          // (It scrolls when the phone is too short for both.)
          return SingleChildScrollView(
            key: const PageStorageKey('amb-list-selected'),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: max(0.0, box.maxHeight - 20)),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...song,
                    const Expanded(child: Center(child: EmptyStateAnimation(message: emptyWords))),
                  ],
                ),
              ),
            ),
          );
        }
        return ListView(
          key: const PageStorageKey('amb-list-selected'),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          children: [
            ...song,
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                key: const Key('amb-clear-all'),
                tooltip: 'Switch all sounds off',
                icon: const Icon(Icons.clear_all_rounded),
                onPressed: widget.enabled ? _clearSounds : null,
              ),
            ),
            Wrap(children: [for (final s in on) SizedBox(width: width, child: _tile(theme, state, s, side))]),
          ],
        );
      },
    );
  }

  /// Switches every sound off (the song is left as it is).
  Future<void> _clearSounds() => _run(() async {
        for (final id in _c.state.active.keys.toList()) {
          await _c.setActive(id, false);
        }
      });

  /// The player's song, as one more layer: tap to play or pause it, with its volume.
  Widget _music(ThemeData theme, AmbienceMusic music, double width) {
    final volume = _dragging['+music'] ?? music.volume;
    final art = music.hasSong ? widget.owner?.musicArt?.call(68) : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SizedBox(
              width: width,
              child: Center(
                child: Semantics(
                  button: true,
                  selected: music.playing,
                  label: music.hasSong ? '${music.playing ? 'Pause' : 'Play'} ${music.title}' : 'Nothing in the queue',
                  excludeSemantics: true,
                  child: InkWell(
                    key: const Key('amb-music'),
                    borderRadius: BorderRadius.circular(20),
                    onTap: widget.enabled && music.hasSong ? () => _run(_c.toggleMusic) : null,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: SizedBox(
                        width: 68,
                        height: 68,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            art ?? ColoredBox(
                              color: Colors.white.withValues(alpha: 0.18),
                              child: const Icon(Icons.music_note_rounded, size: 32),
                            ),
                            if (music.hasSong)
                              ColoredBox(
                                color: Colors.black38,
                                child: Icon(music.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                    key: Key(music.playing ? 'amb-music-pause' : 'amb-music-play'), size: 34),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      music.hasSong ? [music.title, if (music.artist.isNotEmpty) music.artist].join(' · ') : 'Nothing in the queue',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  if (music.hasSong)
                    Slider(
                      key: const Key('amb-music-volume'),
                      value: volume.clamp(0.0, 1.0),
                      divisions: _stepDivisions,
                      semanticFormatterCallback: (v) => 'Music volume ${(v * 100).round()} percent',
                      onChanged: widget.enabled ? (v) => setState(() => _dragging['+music'] = v) : null,
                      onChangeEnd: (v) async {
                        await _run(() => _c.setMusicVolume(v));
                        if (mounted) setState(() => _dragging.remove('+music'));
                      },
                    ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _square(ThemeData theme, {required double side, required Color color, required Widget child, bool bordered = false}) =>
      Material(
        color: color,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(side * 0.3),
          side: bordered ? const BorderSide(color: Colors.white, width: 3) : BorderSide.none,
        ),
        child: SizedBox(width: side, height: side, child: Center(child: child)),
      );

  Widget _tile(ThemeData theme, AmbienceState state, AmbienceSound s, double side) {
    final on = state.active.containsKey(s.id);
    final volume = _dragging[s.id] ?? state.active[s.id] ?? 0;
    final picture = ambienceIconName(s);
    // A sound that is on: a white square, or a see-through one with a white border.
    final solid = on && (picture.startsWith(ambienceEmojiPrefix) ? _solidEmoji : _solidIcons);
    // The color of the page shows through the icon on a white square.
    final page = theme.colorScheme.onPrimary;
    return Column(
      children: [
        Semantics(
          button: true,
          selected: on,
          label: '${s.name}${s.available ? '' : ', add a file'}',
          excludeSemantics: true,
          child: _Pressable(
            key: ValueKey('amb-sound-${s.id}'),
            onTap: widget.enabled ? () => _tap(s) : null,
            onLongPress: widget.enabled && widget.owner != null ? () => _fileMenu(s) : null,
            child: SizedBox(
              width: side + 28,
              height: side + 8,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // A sound that is on has a soft glow around it, which fades in and out.
                  AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(side * 0.3),
                      boxShadow: [
                        if (on)
                          BoxShadow(
                              color: Color.lerp(page, Colors.white, 0.75)!.withValues(alpha: 0.5), blurRadius: side * 0.28, spreadRadius: 1),
                      ],
                    ),
                    child: _square(
                      theme,
                      side: side,
                      bordered: on && !solid,
                      color: solid ? Colors.white : Colors.white.withValues(alpha: on ? 0.28 : (s.available ? 0.18 : 0.08)),
                      child: AmbiencePicture(picture,
                          size: side * 32 / 68, color: solid ? page : Colors.white, faded: !s.available),
                    ),
                  ),
                  // The sounds the owner added carry two fireflies at the lower right of the picture.
                  if (s.own && _fireflies.on)
                    Positioned(
                      right: 2,
                      bottom: 0,
                      // Full while anything plays, low while everything is off; shown either way.
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: (state.playing && state.active.isNotEmpty) || (state.music?.playing ?? false) ? 1.0 : 0.3),
                        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 800),
                        curve: Curves.easeInOut,
                        builder: (context, energy, _) => Fireflies(
                            key: ValueKey('amb-fireflies-${s.id}'), side: side, look: _fireflies, seed: s.id.hashCode, energy: energy),
                      ),
                    ),
                  if (on) Positioned(top: 0, right: 0, child: Text('${(volume * 100).round()}', style: theme.textTheme.labelMedium)),
                  if (s.headphones || s.once || s.alone)
                    Positioned(
                      top: 0,
                      left: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (s.headphones)
                            Icon(Icons.headphones_rounded, key: ValueKey('amb-phones-${s.id}'), size: 14, color: Colors.white70),
                          if (s.once)
                            Text('1\u00d7', key: ValueKey('amb-once-${s.id}'), style: theme.textTheme.labelSmall),
                          if (s.alone)
                            Icon(Icons.person_rounded, key: ValueKey('amb-alone-${s.id}'), size: 14, color: Colors.white70),
                        ],
                      ),
                    ),
                  if (!s.available)
                    Positioned(
                      right: 12,
                      bottom: 6,
                      child: Icon(Icons.add_circle_rounded, key: ValueKey('amb-add-${s.id}'), size: 18, color: Colors.white),
                    ),
                  // A journey whose sound is being made: how far it is.
                  if (state.preparing[s.id] case final made?)
                    Positioned.fill(
                      child: Center(
                        child: SizedBox(
                          width: side * 0.5,
                          height: side * 0.5,
                          child: CircularProgressIndicator(
                            key: ValueKey('amb-making-${s.id}'),
                            value: made > 0 ? made : null,
                            strokeWidth: 3,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
        SizedBox(
          height: 36,
          child: on
              ? SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: Colors.white,
                    inactiveTrackColor: Colors.white30,
                    thumbColor: Colors.white,
                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  ),
                  child: Slider(
                    key: ValueKey('amb-volume-${s.id}'),
                    value: volume.clamp(0.0, 1.0),
                    divisions: _stepDivisions,
                    semanticFormatterCallback: (v) => '${s.name} volume ${(v * 100).round()} percent',
                    onChanged: widget.enabled ? (v) => setState(() => _dragging[s.id] = v) : null,
                    onChangeEnd: (v) async {
                      await _run(() => _c.setVolume(s.id, v));
                      if (mounted) setState(() => _dragging.remove(s.id));
                    },
                  ),
                )
              : null,
        ),
      ],
    );
  }

  Widget _toneTile(ThemeData theme, double side) => Column(
        children: [
          InkWell(
            key: const Key('amb-new-tone'),
            borderRadius: BorderRadius.circular(18),
            onTap: widget.enabled ? _newTone : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: _square(theme,
                  side: side, color: Colors.white.withValues(alpha: 0.12), child: const Icon(Icons.add_rounded, size: 30)),
            ),
          ),
          Text('New tone', style: theme.textTheme.bodySmall),
        ],
      );

  Widget _addTile(ThemeData theme, double side, [String? category]) => Column(
        children: [
          InkWell(
            key: const Key('amb-add-own'),
            borderRadius: BorderRadius.circular(18),
            onTap: widget.enabled ? () => _addOwn(category) : null,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: _square(theme,
                  side: side, color: Colors.white.withValues(alpha: 0.12), child: const Icon(Icons.add_rounded, size: 30)),
            ),
          ),
          Text('Add a sound', style: theme.textTheme.bodySmall),
        ],
      );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, this.initial = '', this.maxLength = 40});
  final String title;
  final String initial;
  final int maxLength;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _field = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _save() {
    if (_field.text.trim().isNotEmpty) Navigator.pop(context, _field.text.trim());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          key: const Key('amb-name'),
          controller: _field,
          autofocus: true,
          maxLength: widget.maxLength,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _save(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: const Key('amb-name-save'), onPressed: _save, child: const Text('Save')),
        ],
      );
}

class _MaxDialog extends StatefulWidget {
  const _MaxDialog({required this.initial});
  final double initial;

  @override
  State<_MaxDialog> createState() => _MaxDialogState();
}

class _MaxDialogState extends State<_MaxDialog> {
  late double _value = widget.initial;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Maximum volume'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('The ambience never plays louder than this, also when controlled from the other phone. '
                'The phone\'s own volume buttons still apply, so set those for the room too.'),
            Slider(key: const Key('amb-max-slider'), value: _value, onChanged: (v) => setState(() => _value = v)),
            Text('${(_value * 100).round()}%'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: const Key('amb-max-save'), onPressed: () => Navigator.pop(context, _value), child: const Text('Save')),
        ],
      );
}

/// Which sound each file of a folder goes to; each can be changed or left out.
class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.rows, required this.sounds, this.organizer});

  /// For choosing where the new sounds go (null: My Sounds).
  final AmbienceOrganizer? organizer;

  final List<AmbienceImportRow> rows;
  final List<AmbienceSound> sounds;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  String _category = ambienceOwnCategory;

  String get _categoryName =>
      widget.organizer?.categories.where((c) => c.id == _category).firstOrNull?.name ?? _category;

  Future<void> _chooseCategory() async {
    final id = await pickAmbienceCategory(context, widget.organizer!, current: _category, offerNew: true);
    if (id != null && mounted) setState(() => _category = id);
  }

  /// Gives [row] a new destination. A sound takes one file: whoever had it becomes a new sound.
  void _choose(AmbienceImportRow row, String target) => setState(() {
        // Only a sound itself takes one file; any number can be new, or left out.
        if (!target.startsWith('+')) {
          for (final other in widget.rows) {
            if (other != row && other.target == target) other.target = AmbienceImportRow.newSound;
          }
        }
        row.target = target;
      });

  String _labelOf(AmbienceImportRow row) => switch (row.target) {
        AmbienceImportRow.newSound => 'New sound "${row.newName}"',
        AmbienceImportRow.newEnvironment => 'Environment "${row.newName}"',
        AmbienceImportRow.skip => 'Leave it out',
        final id => widget.sounds.where((s) => s.id == id).map((s) => '${s.name} (${s.category})').firstOrNull ?? id,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = widget.rows.where((r) => r.target != AmbienceImportRow.skip).length;
    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            key: const Key('amb-import-cancel'),
            tooltip: 'Cancel',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(context),
          ),
          title: const Text('Import sounds'),
        ),
        body: ListView.builder(
          itemCount: widget.rows.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Text('Each file was matched by its name. Check them, and change any that is wrong.'),
                  ),
                  if (widget.organizer != null && widget.rows.any((r) => r.target == AmbienceImportRow.newSound))
                    ListTile(
                      key: const Key('amb-import-category'),
                      leading: const Icon(Icons.folder_outlined),
                      title: const Text('Put new sounds in'),
                      subtitle: Text(_categoryName),
                      trailing: const Icon(Icons.expand_more_rounded),
                      onTap: _chooseCategory,
                    ),
                ],
              );
            }
            final row = widget.rows[i - 1];
            final replaces = widget.sounds.any((s) => s.id == row.target && s.available);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row.fileName, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  OutlinedButton.icon(
                    key: ValueKey('amb-import-to-${row.fileName}'),
                    icon: const Icon(Icons.expand_more_rounded),
                    label: Text(_labelOf(row), maxLines: 1, overflow: TextOverflow.ellipsis),
                    onPressed: () async {
                      final target = await showModalBottomSheet<String>(
                        context: context,
                        showDragHandle: true,
                        isScrollControlled: true,
                        builder: (_) => _TargetSheet(row: row, sounds: widget.sounds),
                      );
                      if (target != null && mounted) _choose(row, target);
                    },
                  ),
                  if (replaces)
                    Text('Replaces the file it has now',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.tertiary)),
                ],
              ),
            );
          },
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton(
              key: const Key('amb-import-go'),
              onPressed: count == 0 ? null : () => Navigator.pop<({String category})>(context, (category: _category)),
              child: Text('Import $count sound${count == 1 ? '' : 's'}'),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where a sound's picture can be chosen from; [all] is every one of the others.
enum _PictureSource {
  all('All'),
  game('Game-icons'),
  phosphor('Phosphor'),
  emoji('Emoji'),
  icons('Icons');

  const _PictureSource(this.label);

  final String label;
}

/// The picture library, to choose a sound's picture from, with a search.
/// Who made a sound's file. Gives the text, empty to forget it.
class _CreditDialog extends StatefulWidget {
  const _CreditDialog({required this.sound, required this.initial});

  final String sound;
  final String initial;

  @override
  State<_CreditDialog> createState() => _CreditDialogState();
}

class _CreditDialogState extends State<_CreditDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Credit for ${widget.sound}'),
        content: TextField(
          key: const Key('amb-credit-text'),
          controller: _text,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          maxLength: 300,
          decoration: const InputDecoration(hintText: 'Rain by name via Pixabay'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
              key: const Key('amb-credit-save'),
              onPressed: () => Navigator.pop(context, _text.text),
              child: const Text('Save')),
        ],
      );
}

class _IconSheet extends StatefulWidget {
  const _IconSheet({required this.sound});

  final AmbienceSound sound;

  @override
  State<_IconSheet> createState() => _IconSheetState();
}

class _IconSheetState extends State<_IconSheet> {
  String _query = '';
  _PictureSource _source = _PictureSource.game;

  @override
  void initState() {
    super.initState();
    addAmbiencePackLicenses();
    ambienceEveryArt.addListener(_read);
    loadAmbienceIcons();
  }

  void _read() => setState(() {});

  @override
  void dispose() {
    ambienceEveryArt.removeListener(_read);
    super.dispose();
  }

  /// The groups to show: name and (kept value, label) pairs.
  List<({String group, List<({String value, String label})> pictures})> _groups() {
    final q = _query.trim().toLowerCase();
    final all = _source == _PictureSource.all;
    final out = <({String group, List<({String value, String label})> pictures})>[];
    // An emoji typed or pasted into the search is offered as it is.
    if (q.isNotEmpty && q.runes.first > 0x2000 && q.length < 12) {
      final typed = _query.trim();
      out.add((group: 'Yours', pictures: [(value: '$ambienceEmojiPrefix$typed', label: typed)]));
    }
    void add(_PictureSource source, String group, Iterable<({String value, String label, String words})> pictures) {
      if (!all && _source != source) return;
      final found = [
        for (final p in pictures)
          if (q.isEmpty || p.words.contains(q) || group.toLowerCase().contains(q)) (value: p.value, label: p.label),
      ];
      // With everything on one page, a heading also says where its pictures are from.
      if (found.isNotEmpty) out.add((group: all ? '$group · ${source.label}' : group, pictures: found));
    }

    for (final (source, prefix, pack) in const [
      (_PictureSource.game, ambienceGamePrefix, ambienceGameIcons),
      (_PictureSource.phosphor, ambiencePhosphorPrefix, ambiencePhosphorIcons),
    ]) {
      for (final g in pack.entries) {
        add(source, g.key, g.value.map((entry) {
          final space = entry.indexOf(' ');
          final name = entry.substring(0, space);
          return (value: '$prefix$name', label: name.replaceAll('-', ' '), words: entry.substring(space + 1));
        }));
      }
    }
    for (final g in ambienceEmoji.entries) {
      add(_PictureSource.emoji, g.key, g.value.map((entry) {
        final space = entry.indexOf(' ');
        final words = entry.substring(space + 1);
        return (value: '$ambienceEmojiPrefix${entry.substring(0, space)}', label: words, words: words);
      }));
    }
    for (final g in ambienceIconGroups.entries) {
      add(_PictureSource.icons, g.key,
          g.value.keys.map((name) => (value: name, label: name.replaceAll('-', ' '), words: name)));
    }
    // Then the rest of each pack, found by name; last, as there are thousands.
    final every = ambienceEveryArt.value;
    if (every != null) {
      for (final (source, prefix, title) in const [
        (_PictureSource.game, ambienceGamePrefix, 'More from Game-icons'),
        (_PictureSource.phosphor, ambiencePhosphorPrefix, 'More from Phosphor'),
      ]) {
        if (!all && _source != source) continue;
        final found = [
          for (final value in every.keys)
            if (value.startsWith(prefix) && !ambiencePackArt.containsKey(value))
              if (value.substring(prefix.length).replaceAll('-', ' ') case final label when label.contains(q))
                (value: value, label: label),
        ];
        if (found.isNotEmpty) out.add((group: title, pictures: found));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = ambienceIconName(widget.sound);
    final groups = _groups();
    return Padding(
      // Above the keyboard while searching.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('Picture for ${widget.sound.name}',
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                        ),
                        TextButton(
                          key: const Key('amb-icon-usual'),
                          onPressed: () => Navigator.pop(context, (icon: null)),
                          child: const Text('Use default'),
                        ),
                      ],
                    ),
                    TextField(
                      key: const Key('amb-icon-search'),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded),
                        hintText: 'Search, or type an emoji',
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      // All in sight; they take a second row on a narrow phone.
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Wrap(
                          spacing: 6,
                          children: [
                            for (final source in _PictureSource.values)
                              ChoiceChip(
                                key: ValueKey('amb-icon-tab-${source.name}'),
                                label: Text(source.label),
                                // Narrow sides: all five fit one row on most phones.
                                padding: EdgeInsets.zero,
                                labelPadding: const EdgeInsets.symmetric(horizontal: 8),
                                showCheckmark: false,
                                selected: _source == source,
                                onSelected: (_) => setState(() => _source = source),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: groups.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            _source == _PictureSource.all
                                ? 'Nothing found. Try another word, or type an emoji.'
                                : 'Nothing found in ${_source.label}. Try another word, or All.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : CustomScrollView(
                        key: ValueKey('amb-icons-${_source.name}'),
                        slivers: [
                          for (final g in groups) ...[
                            SliverToBoxAdapter(child: _Heading(g.group)),
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              sliver: SliverGrid.builder(
                                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 60, mainAxisSpacing: 6, crossAxisSpacing: 6),
                                itemCount: g.pictures.length,
                                itemBuilder: (context, i) {
                                  final picture = g.pictures[i];
                                  final chosen = picture.value == current;
                                  return Tooltip(
                                    message: picture.label,
                                    child: Material(
                                      color: chosen ? colors.primary : colors.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(14),
                                      child: InkWell(
                                        key: ValueKey('amb-icon-${picture.value}'),
                                        borderRadius: BorderRadius.circular(14),
                                        onTap: () => Navigator.pop(context, (icon: picture.value)),
                                        child: Center(
                                          child: AmbiencePicture(picture.value,
                                              size: 28, color: chosen ? colors.onPrimary : colors.onSurfaceVariant),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                          if (_source case _PictureSource.all || _PictureSource.game || _PictureSource.phosphor)
                            SliverToBoxAdapter(
                              child: InkWell(
                                key: const Key('amb-icon-credit'),
                                onTap: () => showLicensePage(context: context, applicationName: 'RemoteTunes'),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                                  child: Text(ambiencePackCredit, style: theme.textTheme.bodySmall),
                                ),
                              ),
                            ),
                          const SliverToBoxAdapter(child: SizedBox(height: 16)),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where one imported file can go: a new sound, an environment, nowhere, or one of the sounds (searched
/// by name). Gives the target.
class _TargetSheet extends StatefulWidget {
  const _TargetSheet({required this.row, required this.sounds});

  final AmbienceImportRow row;
  final List<AmbienceSound> sounds;

  @override
  State<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<_TargetSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final q = _query.trim().toLowerCase();
    final found = [
      for (final s in widget.sounds)
        if (q.isEmpty || s.name.toLowerCase().contains(q) || s.category.toLowerCase().contains(q)) s,
    ];
    final fixed = [
      (AmbienceImportRow.newSound, 'New sound "${row.newName}"', Icons.add_rounded),
      (AmbienceImportRow.newEnvironment, 'Environment "${row.newName}"', Icons.landscape_rounded),
      (AmbienceImportRow.skip, 'Leave it out', Icons.block_rounded),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  key: const Key('amb-target-search'),
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search the sounds', isDense: true),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: (q.isEmpty ? fixed.length : 0) + found.length,
                  itemBuilder: (context, i) {
                    if (q.isEmpty && i < fixed.length) {
                      final (target, label, icon) = fixed[i];
                      return ListTile(
                        key: ValueKey('amb-target-$target'),
                        leading: Icon(icon),
                        title: Text(label),
                        selected: row.target == target,
                        onTap: () => Navigator.pop(context, target),
                      );
                    }
                    final sound = found[i - (q.isEmpty ? fixed.length : 0)];
                    return ListTile(
                      key: ValueKey('amb-target-${sound.id}'),
                      leading: AmbiencePicture(ambienceIconName(sound), size: 24),
                      title: Text(sound.name),
                      subtitle: Text(sound.available ? '${sound.category} · has a file' : sound.category),
                      selected: row.target == sound.id,
                      onTap: () => Navigator.pop(context, sound.id),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One sound louder or softer than it comes.
class _BoostDialog extends StatefulWidget {
  const _BoostDialog({required this.sound});

  final AmbienceSound sound;

  @override
  State<_BoostDialog> createState() => _BoostDialogState();
}

class _BoostDialogState extends State<_BoostDialog> {
  late double _value = widget.sound.boost.clamp(0.25, 4.0);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Loudness of ${widget.sound.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('100% is as the app evens it out. This stays with the sound, in every mix.'),
            Slider(
              key: const Key('amb-boost-slider'),
              min: 0.25,
              max: 4,
              divisions: 15,
              value: _value,
              onChanged: (v) => setState(() => _value = v),
            ),
            Text('${(_value * 100).round()}%', key: const Key('amb-boost-value')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, 1.0), child: const Text('Default')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(key: const Key('amb-boost-save'), onPressed: () => Navigator.pop(context, _value), child: const Text('Save')),
        ],
      );
}

/// When a mix starts by itself.
class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({required this.initial, required this.state});

  final AmbienceSchedule initial;
  final AmbienceState state;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  late AmbienceSchedule _s = widget.initial;

  @override
  Widget build(BuildContext context) {
    final mixes = widget.state.mixes;
    // Those that can play now come first.
    bool playable(AmbienceMix m) => m.layers.keys.any((id) => widget.state.sound(id)?.available ?? false);
    final ordered = [...mixes.where(playable), ...mixes.where((m) => !playable(m))];
    final mixId = ordered.any((m) => m.id == _s.mixId) ? _s.mixId : ordered.first.id;
    final time = TimeOfDay(hour: _s.hour, minute: _s.minute);
    return AlertDialog(
      title: const Text('Bedtime schedule'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                key: const Key('sch-on'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Start by itself every day'),
                value: _s.enabled,
                onChanged: (v) => setState(() => _s = _s.copyWith(enabled: v)),
              ),
              ListTile(
                key: const Key('sch-time'),
                contentPadding: EdgeInsets.zero,
                title: const Text('At'),
                trailing: Text(time.format(context), style: Theme.of(context).textTheme.titleLarge),
                onTap: () async {
                  final picked = await showTimePicker(context: context, initialTime: time);
                  if (picked != null) setState(() => _s = _s.copyWith(hour: picked.hour, minute: picked.minute));
                },
              ),
              const Text('Mix'),
              DropdownButton<String>(
                key: const Key('sch-mix'),
                isExpanded: true,
                value: mixId,
                items: [
                  for (final m in ordered)
                    DropdownMenuItem(value: m.id, child: Text(playable(m) ? m.name : '${m.name} (needs files)', overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _s = _s.copyWith(mixId: v)),
              ),
              const SizedBox(height: 8),
              const Text('Stop after'),
              DropdownButton<int>(
                key: const Key('sch-timer'),
                isExpanded: true,
                value: _s.timerMinutes ?? 0,
                items: [
                  for (final m in {0, ...ambienceTimers, if (_s.timerMinutes != null) _s.timerMinutes!})
                    DropdownMenuItem(value: m, child: Text(m == 0 ? 'Until I stop it' : _timerLabel(m))),
                ],
                onChanged: (v) => setState(() => _s = _s.withTimer(v == null || v == 0 ? null : v)),
              ),
              const SizedBox(height: 8),
              Text(
                'It can only start while RemoteTunes is running. To be sure: leave it open in night mode '
                '(the moon button), with the phone charging.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('sch-save'),
          onPressed: () => Navigator.pop(context, _s.copyWith(mixId: mixId)),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// A tile that shrinks a little under the finger, with the ripple of an InkWell.
class _Pressable extends StatefulWidget {
  const _Pressable({super.key, required this.child, this.onTap, this.onLongPress});

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onTapDown: widget.onTap == null && widget.onLongPress == null ? null : (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
