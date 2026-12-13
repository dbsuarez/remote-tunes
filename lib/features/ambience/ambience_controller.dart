import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'ambience_banner.dart';
import 'ambience_beats.dart';
import 'ambience_import.dart';
import 'ambience_journey.dart';
import 'ambience_journey_synth.dart';
import 'ambience_pcm.dart';
import 'ambience_sbg.dart';
import 'ambience_sbg_synth.dart';
import 'ambience_models.dart';
import 'ambience_picture.dart';
import 'ambience_tones.dart';
import '../../core/plain_error.dart';

/// Plays looping sounds together (the phone uses SoLoud; tests use a pretend one).
abstract class AmbienceEngine {
  /// Starts [path] as the voice [id] at [volume], looping unless [loop] is false. Throws if the file
  /// cannot be played.
  Future<void> start(String id, String path, double volume, {bool loop = true});
  Future<void> setLooping(String id, bool loop);

  /// Plays the sound of a journey as it is made, a piece at a time (nothing is kept in a file), as the voice [id]. It
  /// plays once. What [left] says for it is what is left of the journey.
  Future<void> startStream(String id, PcmSynth synth, double volume);

  /// What is left of a voice that does not loop, or null if it cannot be told.
  Duration? left(String id);

  /// Told when a voice that does not loop has played to its end.
  set onEnded(void Function(String id)? listener);
  Future<void> setVolume(String id, double volume);
  Future<void> stop(String id);
  Future<void> setPaused(bool paused);
  Future<void> stopAll();

  /// How strong the sound in [path] is, as a share of the loudest a file can be: its average (RMS) and
  /// its highest point. Null if it cannot be told.
  Future<({double rms, double peak})?> measure(String path);
}

/// How much to turn a file up (or down) so that all sounds are about equally loud. Recordings of rain or
/// crickets are often far quieter than music. Short peaks (crackles) may go a little over the top, where
/// the player rounds them off, but not further.
double evenGain(({double rms, double peak})? level) {
  if (level == null || level.rms <= 0.00001) return 1;
  var gain = ambienceLoudness / level.rms;
  if (level.peak > 0) gain = min(gain, ambienceHeadroom / level.peak);
  return gain.clamp(0.2, 12.0);
}

/// The average level every sound is brought to (about -20 dB), and how far its peaks may go over full.
const ambienceLoudness = 0.1;
const ambienceHeadroom = 2.5;

/// The player, as ambience sees it.
abstract class AmbienceMusicLink {
  /// The song there now, or null if there is no player.
  AmbienceMusic? get now;
  Future<void> play();
  Future<void> pause();
  Future<void> setVolume(double volume);
}

/// Where the audio files are: copies the owner added, and the noise the app makes.
abstract class AmbienceFiles {
  /// The file to play for a sound, or null if it has none. [saved] is what [add] gave.
  Future<String?> pathFor(String soundId, String? saved);

  /// Keeps a copy of [sourcePath] for the sound, and gives what to remember it by.
  Future<String> add(String soundId, String sourcePath);
  Future<void> remove(String saved);

  /// Keeps [bytes] under a new name that starts with [name], and gives what to remember it by.
  Future<String> write(String name, Uint8List bytes);

  /// The bytes of the file at [path], or null if it is not there.
  Future<Uint8List?> read(String path);

  /// Makes what [pathFor] gives for [soundId] ready (a journey's sound is made first), telling how far it is,
  /// 0 to 1. Nothing to do for a sound that is only a file.
  Future<void> prepare(String soundId, String? saved, void Function(double progress) onProgress) async {}
}

/// A group's own banner: the finished picture, the picture it was cut from, and how.
typedef AmbienceBanner = ({String imagePath, String? sourcePath, BannerFraming framing});

/// Where the choices are kept between runs.
abstract class AmbienceStore {
  Future<String?> read();
  Future<void> write(String value);
}

class AmbienceException implements Exception, PlainError {
  const AmbienceException(this.message);
  @override
  final String message;
  @override
  String toString() => message;
}

/// What a restored backup added: [pictures] are the sounds that got their picture, [skipped] the names of
/// sounds the backup lists but could not be put back (no file in it, or no room to copy it).
typedef AmbienceRestore = ({int sounds, int mixes, int banners, int pictures, List<String> skipped});

/// A scheduled start still happens this long after its time (the phone may have been busy), not later.
const ambienceLateStart = Duration(minutes: 10);

/// The file types the player can loop.
const ambienceExtensions = {'mp3', 'ogg', 'wav', 'flac'};

/// Ambience on the phone that plays it: which sounds are on and how loud, the mixes, the sleep timer.
class AmbienceController extends ChangeNotifier implements AmbienceControls, AmbienceOrganizer, AmbiencePictureSource {
  AmbienceController({
    required this.engine,
    required this.files,
    required this.store,
    this.pauseMusic,
    this.music,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    engine.onEnded = _ended;
  }

  final AmbienceEngine engine;
  final AmbienceFiles files;
  final AmbienceStore store;

  /// Music and ambience play together only when the song was started from here: otherwise this is
  /// called before ambience starts, and by Stop and the sleep timer.
  final Future<void> Function()? pauseMusic;

  /// The player's song, offered as a layer (null: not offered).
  final AmbienceMusicLink? music;

  /// The song playing was started from here, so it and the sounds play together.
  bool _layered = false;
  bool get layered => _layered;

  /// The owner's choices: the song and the sounds always play together (not only when the song is
  /// started from here), and whether Stop and the sleep timer pause the song too.
  bool _together = false;
  bool _stopSong = true;
  bool get playTogether => _together;
  bool get stopPausesSong => _stopSong;

  Future<void> setMusicOptions({bool? together, bool? stopSong}) => _inTurn(() async {
        await load();
        _together = together ?? _together;
        _stopSong = stopSong ?? _stopSong;
        notifyListeners();
        await _save();
      });

  /// Waiting for the song this screen asked to play.
  bool _asked = false;
  AmbienceMusic? _shownMusic;
  final DateTime Function() _now;

  /// The timer fades out over this much of its end.
  static const fadeSeconds = 5 * 60;

  final Map<String, String> _saved = {}; // sound id -> the file kept for it
  final Map<String, String> _own = {}; // id -> name, sounds the owner added by name
  final Set<String> _environments = {}; // which of those are whole environments
  final Map<String, String> _icons = {}; // sound id -> the icon the owner chose
  final Map<String, String> _credits = {}; // sound id -> who made its file
  final Set<String> _keptEmpty = {}; // sounds whose file was taken away: the folder does not refill them
  final Map<String, double> _gain = {}; // sound id -> the measured evening-out of its file
  final Map<String, double> _boost = {}; // sound id -> the owner's louder (above 1) or softer
  String? _folder;
  bool _listBanners = false;
  final Map<String, String> _custom = {}; // id -> name of the owner's own categories
  final Map<String, String> _categoryNames = {}; // other names given to the app's categories
  final List<String> _categoryOrder = []; // empty: as they come
  final Map<String, String> _placed = {}; // sound id -> the category the owner moved it to
  final Map<String, List<String>> _soundOrder = {}; // category id -> its sounds as arranged
  final Map<String, Set<String>> _flags = {}; // 's:<sound id>' or 'c:<category id>' -> switches
  AmbienceSchedule _schedule = const AmbienceSchedule();
  String? _ranOn; // the day the schedule last started
  Timer? _bedtime;
  final Map<String, ({String file, String? source, BannerFraming framing})> _banners = {}; // by group
  final Map<String, AmbienceBanner> _bannerPaths = {}; // the same, with where the files are
  final List<AmbienceMix> _mixes = [];
  final Map<String, double> _active = {};
  final Set<String> _voices = {};
  double _master = 0.7;
  double _max = 1;
  int? _timer;
  double _left = 0;
  DateTime? _since;
  Timer? _tick;
  bool _playing = false;
  String? _mixName;
  String? _error;
  JourneyTone _journeyTone = JourneyTone.binaural;
  bool _journeyLive = false;
  double _journeyHz = journeyDefaultHz;
  final Map<String, double> _preparing = {};
  final List<Journey> _ownJourneys = [];
  final Map<String, String> _under = {}; // journey id -> the sound put under it ('' none)
  Journey? _preview; // the journey being tried in the builder
  final Map<String, SbgInfo> _sbg = {}; // the imported SBG sessions
  bool _sbgArranged = false; // the owner set the order of the sessions
  final Map<String, SbgSession> _sbgRead = {}; // the ones read from their file (kept while playing)
  String? _sbgTrial; // the session that plays squeezed, to be tried

  /// The most sessions that can be imported.
  static const maxSbg = 300;

  /// The most journeys of the owner's own.
  static const maxOwnJourneys = 12;

  /// The sound that was switched on by a journey (its rain, ocean or wind), until the journey is off.
  String? _journeyAmbient;

  /// The player's song is the layer under the journey: how loud the player was, to put it back.
  bool _journeyMusic = false;
  double _musicBefore = 1;

  /// The most of the player's volume the song under a journey gets.
  static const journeyMusicShare = 0.6;
  Future<void>? _loading;
  Future<void>? _queue;

  /// Reads what was kept. Safe to call more than once.
  Future<void> load() => _loading ??= _load();

  @override
  Future<void> refresh() => load();

  /// Whether sounds are loaded (playing or paused), so the notification is ambience's.
  bool get holding => _playing || _voices.isNotEmpty;

  /// The choices could not be read: nothing is kept over them, or the owner's whole set-up would be lost.
  bool _unread = false;

  Future<void> _load() async {
    var text = '{}';
    for (var tries = 1;; tries++) {
      try {
        text = await store.read() ?? '{}';
        break;
      } catch (_) {
        if (tries < 3) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          continue;
        }
        _unread = true;
        _error = 'Your Ambience set-up could not be read. Close the app and open it again; nothing you change now is kept.';
        break;
      }
    }
    try {
      final j = jsonDecode(text);
      if (j is! Map) return;
      for (final e in (j['files'] is Map ? j['files'] as Map : const {}).entries) {
        if (e.key is String && e.value is String) _saved[e.key as String] = e.value as String;
      }
      for (final e in (j['own'] is Map ? j['own'] as Map : const {}).entries) {
        if (e.key is String && e.value is String) _own[e.key as String] = e.value as String;
      }
      for (final e in (j['icons'] is Map ? j['icons'] as Map : const {}).entries) {
        if (e.key is String && e.value is String) _icons[e.key as String] = e.value as String;
      }
      _credits.addAll(_words(j['credits']));
      for (final (key, into) in [('gain', _gain), ('boost', _boost)]) {
        for (final e in (j[key] is Map ? j[key] as Map : const {}).entries) {
          if (e.key is String && e.value is num) into[e.key as String] = (e.value as num).toDouble().clamp(0.2, 12.0);
        }
      }
      for (final e in (j['banners'] is Map ? j['banners'] as Map : const {}).entries) {
        final v = e.value;
        if (e.key is String && v is Map && v['file'] is String) {
          _banners[e.key as String] =
              (file: v['file'] as String, source: v['source'] is String ? v['source'] as String : null, framing: BannerFraming.fromJson(v));
        }
      }
      _schedule = AmbienceSchedule.fromJson(j['schedule']);
      if (j['ranOn'] is String) _ranOn = j['ranOn'] as String;
      if (j['folder'] is String) _folder = j['folder'] as String;
      _listBanners = j['listBanners'] == true;
      _together = j['together'] == true;
      _stopSong = j['stopKeepsSong'] != true;
      _custom.addAll(_words(j['cats']));
      _categoryNames.addAll(_words(j['catNames']));
      _categoryOrder.addAll(_list(j['catOrder']));
      _placed.addAll(_words(j['placed']));
      for (final e in (j['soundOrder'] is Map ? j['soundOrder'] as Map : const {}).entries) {
        if (e.key is String) _soundOrder[e.key as String] = _list(e.value);
      }
      for (final e in (j['flags'] is Map ? j['flags'] as Map : const {}).entries) {
        final on = _list(e.value).where(ambienceFlags.contains).toSet();
        if (e.key is String && on.isNotEmpty) _flags[e.key as String] = on;
      }
      if (j['empty'] is List) _keptEmpty.addAll([for (final id in j['empty'] as List) if (id is String) id]);
      if (j['env'] is List) _environments.addAll([for (final id in j['env'] as List) if (id is String) id]);
      if (j['mixes'] is List) {
        for (final m in j['mixes'] as List) {
          if (AmbienceMix.fromJson(m) case final mix?) _mixes.add(mix);
        }
      }
      _active.addAll(readLayers(j['active']));
      if (j['master'] is num) _master = (j['master'] as num).toDouble().clamp(0.0, 1.0);
      if (j['max'] is num) _max = (j['max'] as num).toDouble().clamp(0.0, 1.0);
      if (j['timer'] is num) _timer = (j['timer'] as num).toInt();
      if (j['mix'] is String) _mixName = j['mix'] as String;
      _journeyTone = JourneyToneX.parse(j['journeyTone']);
      _journeyHz = journeyHzOr(j['journeyHz']);
      _journeyLive = j['journeyLive'] == true;
      _sbgArranged = j['sbgArranged'] == true;
      for (final e in (j['sbg'] is List ? j['sbg'] as List : const []).whereType<Object>()) {
        if (SbgInfo.fromJson(e) case final info? when _sbg.length < maxSbg) _sbg[info.id] = info;
      }
      for (final e in (j['journeyUnder'] is Map ? j['journeyUnder'] as Map : const {}).entries) {
        if (e.key is String && e.value is String && journeyById(e.key as String) != null) _under[e.key as String] = e.value as String;
      }
      if (j['journeys'] is List) {
        for (final e in j['journeys'] as List) {
          if (Journey.fromJson(e) case final journey? when _ownJourneys.length < maxOwnJourneys && !_ownJourneys.any((x) => x.id == journey.id)) {
            _ownJourneys.add(journey);
          }
        }
      }
    } catch (_) {
      // Damaged settings start afresh.
    }
    _active.removeWhere((id, _) => !_hasAudio(id));
    _keepAlone();
    _left = (_timer ?? 0) * 60;
    for (final group in _banners.keys.toList()) {
      await _findBanner(group);
    }
    notifyListeners();
    _watchBedtime();
  }

  Future<void> _save() async {
    if (_unread) return;
    try {
      await store.write(jsonEncode({
        'files': _saved,
        'own': _own,
        'env': _environments.toList(),
        'icons': _icons,
        if (_credits.isNotEmpty) 'credits': _credits,
        'empty': _keptEmpty.toList(),
        'schedule': _schedule.toJson(),
        if (_ranOn != null) 'ranOn': _ranOn,
        'banners': {
          for (final e in _banners.entries)
            e.key: {'file': e.value.file, if (e.value.source != null) 'source': e.value.source, ...e.value.framing.toJson()},
        },
        'gain': _gain,
        'boost': _boost,
        if (_folder != null) 'folder': _folder,
        if (_listBanners) 'listBanners': true,
        if (_together) 'together': true,
        if (!_stopSong) 'stopKeepsSong': true,
        if (_custom.isNotEmpty) 'cats': _custom,
        if (_categoryNames.isNotEmpty) 'catNames': _categoryNames,
        if (_categoryOrder.isNotEmpty) 'catOrder': _categoryOrder,
        if (_placed.isNotEmpty) 'placed': _placed,
        if (_soundOrder.isNotEmpty) 'soundOrder': _soundOrder,
        if (_flags.isNotEmpty) 'flags': {for (final e in _flags.entries) e.key: e.value.toList()},
        'mixes': [for (final m in _mixes) m.toJson()],
        'active': _active,
        'master': _master,
        'max': _max,
        if (_timer != null) 'timer': _timer,
        if (_mixName != null) 'mix': _mixName,
        if (_journeyTone != JourneyTone.binaural) 'journeyTone': _journeyTone.name,
        if (_journeyHz != journeyDefaultHz) 'journeyHz': _journeyHz,
        if (_journeyLive) 'journeyLive': true,
        if (_under.isNotEmpty) 'journeyUnder': _under,
        if (_sbg.isNotEmpty) 'sbg': [for (final s in _sbg.values) s.toJson()],
        if (_sbgArranged) 'sbgArranged': true,
        if (_ownJourneys.isNotEmpty) 'journeys': [for (final j in _ownJourneys) j.toJson()],
      }));
    } catch (_) {}
  }

  bool _isBuiltIn(String id) => ambienceCatalog.any((s) => s.id == id && s.available);
  bool _hasAudio(String id) =>
      _saved.containsKey(id) || _isBuiltIn(id) || _ownJourneys.any((j) => j.id == id) || (_preview != null && id == journeyPreviewId);

  /// A journey that comes with the app (with the sound the owner put under it, if they did), one of the owner's, or the
  /// one being tried.
  Journey? _journeyOf(String id) {
    if (id == journeyPreviewId) return _preview;
    final own = _ownJourneys.where((j) => j.id == id).firstOrNull;
    if (own != null) return own;
    final preset = journeyById(id);
    final under = _under[id];
    if (preset == null || under == null) return preset;
    return preset.withUnderneath(under.isEmpty ? null : under, under.isEmpty ? null : (under == journeyMusicId ? 'Music' : _nameOf(under)));
  }

  static Map<String, String> _words(Object? j) => {
        if (j is Map)
          for (final e in j.entries)
            if (e.key is String && e.value is String) e.key as String: e.value as String,
      };

  static List<String> _list(Object? j) => [if (j is List) for (final v in j) if (v is String) v];

  /// The app's categories as they come: the places, then the owner's environments and sounds.
  static final List<String> _builtInCategories = [
    ...{for (final s in ambienceCatalog) s.category},
    ambienceCustomToneCategory,
    ambienceSbgCategory,
    ambienceEnvironmentCategory,
    ambienceOwnCategory,
  ];

  /// Every category id, in the owner's order; new ones come at the end.
  List<String> get _categoryIds {
    final all = [..._builtInCategories, ..._custom.keys];
    final arranged = [for (final id in _categoryOrder) if (all.contains(id)) id];
    return [...arranged, for (final id in all) if (!arranged.contains(id)) id];
  }

  AmbienceCategory _category(String id) {
    final on = _flags['c:$id'] ?? const <String>{};
    return AmbienceCategory(
      id: id,
      name: _custom[id] ?? _categoryNames[id] ?? id,
      custom: _custom.containsKey(id),
      once: on.contains(ambienceFlagOnce),
      alone: on.contains(ambienceFlagAlone),
      headphones: ambienceNeedsHeadphones(id) || on.contains(ambienceFlagHeadphones),
      asIs: on.contains(ambienceFlagAsIs),
    );
  }

  @override
  List<AmbienceCategory> get categories => [for (final id in _categoryIds) _category(id)];

  /// Where a sound sits unless it was moved.
  String _homeOf(String id) =>
      ambienceCatalog.where((s) => s.id == id).map((s) => s.category).firstOrNull ??
      (_ownJourneys.any((j) => j.id == id) || id == journeyPreviewId ? ambienceJourneyCategory : null) ??
      (_sbg.containsKey(id) ? ambienceSbgCategory : null) ??
      (id.startsWith(ownTonePrefix) ? ambienceCustomToneCategory : null) ??
      (_environments.contains(id) ? ambienceEnvironmentCategory : ambienceOwnCategory);

  List<AmbienceSound> get _sounds {
    final order = _categoryIds;
    final categories = {for (final id in order) id: _category(id)};
    final base = <AmbienceSound>[
      for (final s in ambienceCatalog) s,
      for (final j in _ownJourneys)
        AmbienceSound(id: j.id, name: j.name, category: ambienceJourneyCategory, available: true, once: true),
      for (final s in _sbg.values) AmbienceSound(id: s.id, name: s.name, category: ambienceSbgCategory, available: true, once: true),
      if (_preview != null) const AmbienceSound(id: journeyPreviewId, name: 'Preview', category: ambienceJourneyCategory, available: true, once: true),
      // Environments first, then the owner's other sounds.
      for (final environment in [true, false])
        for (final e in _own.entries)
          if (_environments.contains(e.key) == environment)
            AmbienceSound(id: e.key, name: e.value, category: _homeOf(e.key)),
    ];
    final out = <({int group, int place, int came, AmbienceSound sound})>[];
    for (var i = 0; i < base.length; i++) {
      final s = base[i];
      final moved = _placed[s.id];
      final where = moved != null && categories.containsKey(moved) ? moved : s.category;
      final c = categories[where]!;
      final on = _flags['s:${s.id}'] ?? const <String>{};
      final place = _soundOrder[where]?.indexOf(s.id) ?? -1;
      out.add((
        group: order.indexOf(where),
        place: place < 0 ? 1 << 30 : place,
        came: i,
        sound: s.copyWith(
          category: where,
          available: _hasAudio(s.id),
          icon: _icons[s.id],
          boost: _boost[s.id] ?? 1,
          once: s.once || c.once || on.contains(ambienceFlagOnce),
          asIs: c.asIs || on.contains(ambienceFlagAsIs),
          alone: c.alone || on.contains(ambienceFlagAlone),
          headphones: c.headphones ||
              isAmbienceBeat(s.id) ||
              ToneSpec.parse(_saved[s.id])?.kind == ToneKind.binaural ||
              on.contains(ambienceFlagHeadphones),
        ),
      ));
    }
    out.sort((a, b) {
      if (a.group != b.group) return a.group - b.group;
      if (a.place != b.place) return a.place - b.place;
      return a.came - b.came;
    });
    return [for (final e in out) e.sound];
  }

  /// A sound that plays alone is switched on.
  bool get _aloneOn => _sounds.any((s) => s.alone && _active.containsKey(s.id));

  AmbienceSound? _soundOf(String id) => _sounds.where((s) => s.id == id).firstOrNull;

  /// Seconds left of the first sound playing once, or null.
  int? get _onceLeft {
    for (final s in _sounds) {
      if (s.once && _voices.contains(s.id)) return engine.left(s.id)?.inSeconds;
    }
    return null;
  }

  @override
  AmbienceState get state => AmbienceState(
        sounds: _sounds,
        mixes: [...ambiencePresets, ..._mixes],
        active: Map.unmodifiable(_active),
        playing: _playing,
        master: min(_master, _max),
        maxVolume: _max,
        timerMinutes: _timer,
        secondsLeft: _timer == null ? null : _remaining().ceil(),
        mixName: _mixName,
        error: _error,
        categories: categories,
        onceLeft: _onceLeft,
        music: music?.now,
        schedule: _schedule,
        pictures: {for (final e in _banners.entries) e.key: e.value.file},
        journeyTone: _journeyTone,
        journeyHz: _journeyHz,
        journeyLive: _journeyLive,
        journeyUnder: Map.unmodifiable(_under),
        sbg: List.unmodifiable(_sbg.values),
        sbgArranged: _sbgArranged,
        preparing: Map.unmodifiable(_preparing),
        ownJourneys: List.unmodifiable(_ownJourneys),
      );

  // ------------------------------------------------------------------ sound

  /// What is left of the timer, in seconds. It only runs while playing.
  double _remaining() {
    final since = _since;
    if (since == null) return _left;
    return max(0, _left - _now().difference(since).inMilliseconds / 1000);
  }

  double _fade() {
    final t = _timer;
    if (t == null) return 1;
    final window = min(fadeSeconds, t * 60);
    return (_remaining() / window).clamp(0.0, 1.0);
  }

  double _volumeOf(String id) =>
      (_active[id] ?? 0) * min(_master, _max) * _fade() * _evening(id) * (_boost[id] ?? 1) * _journeyLayer(id);

  /// The journey that is on, or null.
  Journey? get _journeyOn {
    for (final id in _active.keys) {
      final j = _journeyOf(id);
      if (j != null) return j;
    }
    return null;
  }

  /// How much of its volume the background layer of a journey has now (1 for any other sound): it fades in and out on
  /// the journey's own curve.
  double _journeyLayer(String id) {
    if (id != _journeyAmbient) return 1;
    final j = _journeyOn;
    if (j == null) return 1;
    final left = engine.left(j.id);
    if (left == null) return 0;
    return j.ambientAt(j.totalSeconds - left.inMilliseconds / 1000);
  }

  /// How much a sound is turned up or down to be as loud as the rest: not at all if it is to play as it is.
  double _evening(String id) {
    final gain = _gain[id];
    if (gain == null || (_soundOf(id)?.asIs ?? false)) return 1;
    return gain;
  }

  /// Measured once for each file, the first time it needs it. Made tones are left as quiet as they are.
  Future<void> _measure(String id, String path) async {
    if (_gain.containsKey(id) || isAmbienceTone(id) || (_soundOf(id)?.asIs ?? false)) return;
    try {
      _gain[id] = evenGain(await engine.measure(path));
      await _save();
    } catch (_) {
      // Plays as it is.
    }
  }

  /// One change to the engine at a time, so a quick tap cannot overtake a slow start.
  Future<void> _inTurn(Future<void> Function() action) {
    final next = (_queue ?? Future<void>.value()).then((_) => action());
    _queue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _startVoice(String id) async {
    try {
      // An imported session is made as it plays, from its file.
      if (isSbgId(id)) {
        final session = await _readSbg(id);
        if (session == null) throw const AmbienceException('no file');
        await engine.startStream(id, SbgSynth(_sbgTrial == id ? session.squeezed(sbgTrialSeconds) : session), _volumeOf(id));
        _voices.add(id);
        return;
      }
      // A journey played live is made as it plays, a piece at a time.
      final journey = isJourneyId(id) && (_journeyLive || id == journeyPreviewId) ? _journeyOf(id) : null;
      if (journey != null) {
        await engine.startStream(id, JourneySynth(journey, _journeyTone, hz: _journeyHz), _volumeOf(id));
        _voices.add(id);
        await _startJourneyLayer(journey);
        return;
      }
      final path = await files.pathFor(id, _savedOf(id));
      if (path == null) throw const AmbienceException('no file');
      await _measure(id, path);
      await engine.start(id, path, _volumeOf(id), loop: !(_soundOf(id)?.once ?? false));
      _voices.add(id);
      if (isJourneyId(id)) await _startJourneyLayer(_journeyOf(id));
    } catch (_) {
      _active.remove(id);
      _error = "${_nameOf(id)} couldn't be played. Add its file again.";
    }
  }

  /// What the files are asked for under [id]: a journey is made for the tone chosen.
  String? _savedOf(String id) {
    if (!isJourneyId(id)) return _saved[id];
    final own = _ownJourneys.where((j) => j.id == id).firstOrNull;
    // One of the owner's is made from its definition, which goes along.
    return journeyRequest(_journeyTone, _journeyHz, own);
  }

  /// Switches on the rain, ocean or wind of a journey, quietly (unless it is on already): it fades in by itself.
  Future<void> _startJourneyLayer(Journey? journey) async {
    final id = journey?.ambientSoundId;
    if (id == journeyMusicId) return _startJourneyMusic();
    if (id == null || !_hasAudio(id) || _active.containsKey(id)) return;
    _active[id] = 0.45;
    _journeyAmbient = id;
    await _startVoice(id);
  }

  /// The song in the player comes in under a journey: it starts silent and follows the journey's curve. With no song, the
  /// journey plays on its own.
  Future<void> _startJourneyMusic() async {
    final link = music;
    final now = link?.now;
    if (link == null || now == null || !now.hasSong || _journeyMusic) return;
    _musicBefore = now.volume;
    _journeyMusic = true;
    try {
      await link.setVolume(0);
      if (!now.playing) {
        _asked = true;
        await link.play();
      }
    } catch (_) {
      _asked = false;
      await _endJourneyMusic();
    }
  }

  /// Where the song under a journey is on its curve now.
  Future<void> _applyJourneyMusic() async {
    final j = _journeyOn;
    if (!_journeyMusic || j == null) return;
    final left = engine.left(j.id);
    final layer = left == null ? 0.0 : j.ambientAt(j.totalSeconds - left.inMilliseconds / 1000);
    try {
      await music?.setVolume((_musicBefore * journeyMusicShare * layer).clamp(0.0, 1.0));
    } catch (_) {
      // The song carries on as it was.
    }
  }

  /// The song under a journey stops with it, and the player's volume is put back.
  Future<void> _endJourneyMusic() async {
    if (!_journeyMusic) return;
    _journeyMusic = false;
    try {
      await music?.pause();
      await music?.setVolume(_musicBefore);
    } catch (_) {
      // Nothing more to do.
    }
  }

  /// A journey is off: its background layer goes with it.
  Future<void> _dropJourneyLayer() async {
    if (!_active.containsKey(journeyPreviewId)) _preview = null;
    final trial = _sbgTrial;
    if (trial != null && !_active.containsKey(trial)) _sbgTrial = null;
    if (_journeyOn == null) await _endJourneyMusic();
    final id = _journeyAmbient;
    if (id == null || _journeyOn != null) return;
    _journeyAmbient = null;
    _active.remove(id);
    if (_voices.remove(id)) await engine.stop(id);
  }

  /// Makes the sound of a journey (for the tone chosen) before it is played, showing how far it is.
  Future<void> _prepareJourney(String id) async {
    if (_preparing.containsKey(id)) return;
    _preparing[id] = 0;
    notifyListeners();
    var last = 0.0;
    try {
      await files.prepare(id, _savedOf(id), (p) {
        _preparing[id] = p;
        if (p - last >= 0.02 || p >= 1) {
          last = p;
          notifyListeners();
        }
      });
    } catch (_) {
      _error = "${_nameOf(id)} couldn't be made. There may not be room on the phone.";
      rethrow;
    } finally {
      _preparing.remove(id);
      notifyListeners();
    }
  }

  @override
  Future<void> setJourneyTone(JourneyTone tone) => _inTurn(() async {
        await load();
        if (tone == _journeyTone) return;
        _journeyTone = tone;
        notifyListeners();
        await _save();
      });

  @override
  Future<void> setJourneyUnderneath(String journeyId, String? soundId) => _inTurn(() async {
        await load();
        if (journeyById(journeyId) == null) throw const AmbienceException('That journey has no usual sound to change.');
        _under[journeyId] = soundId ?? '';
        notifyListeners();
        await _save();
      });

  @override
  Future<void> resetJourneyUnderneath(String journeyId) => _inTurn(() async {
        await load();
        if (_under.remove(journeyId) == null) return;
        notifyListeners();
        await _save();
      });

  // --------------------------------------------------------------- imported SBG sessions

  /// The session of a file, read from where it was kept (and remembered while it plays); null if it cannot be read.
  Future<SbgSession?> _readSbg(String id) async {
    final known = _sbgRead[id];
    if (known != null) return known;
    try {
      final path = await files.pathFor(id, _saved[id]);
      final bytes = path == null ? null : await files.read(path);
      if (bytes == null) return null;
      final session = SbgSession.parse(utf8.decode(bytes, allowMalformed: true), fallbackName: _sbg[id]?.name ?? 'Session');
      if (_sbgRead.length >= 3) _sbgRead.remove(_sbgRead.keys.first);
      return _sbgRead[id] = session;
    } catch (_) {
      return null;
    }
  }

  static String _clip(String s, int most) => s.length <= most ? s : s.substring(0, most);

  var _sbgSeq = 0;

  /// Imports SBG files: each is read (a file that cannot be is listed with why, and the others carry on), kept, and filed
  /// under its group. The same name in the same group and strength is updated, not added twice.
  Future<SbgImportResult> importSbg(List<SbgSource> sources) async {
    await load();
    var added = 0, updated = 0, ignoredParts = 0;
    final failed = <({String file, String reason})>[];
    final taken = <String, String>{}; // group, strength and name -> the file that has it in this import
    await _inTurn(() async {
      for (final src in sources) {
        final fileName = src.path.split(RegExp(r'[\\/]')).last;
        try {
          final bytes = await files.read(src.path);
          if (bytes == null) throw const SbgFormatException('The file could not be read.');
          final session = SbgSession.parse(utf8.decode(bytes, allowMalformed: true),
              fallbackName: fileName.replaceFirst(RegExp(r'\.sbg$', caseSensitive: false), ''));
          final group = src.group.trim().isEmpty ? 'Imported' : _clip(src.group.trim(), 60);
          final strength = _clip(src.strength.trim(), 40);
          var name = _clip(session.name, 80);
          // Two files with the same title in one place are two sessions: the second is called by its file name.
          String keyOf(String n) => '$group|$strength|$n';
          if (taken[keyOf(name)] != null && taken[keyOf(name)] != src.path) {
            final base = _clip(fileName.replaceFirst(RegExp(r'\.sbg$', caseSensitive: false), ''), 80);
            name = base;
            for (var n = 2; taken[keyOf(name)] != null && taken[keyOf(name)] != src.path; n++) {
              name = '$base ($n)';
            }
          }
          taken[keyOf(name)] = src.path;
          final existing = _sbg.values.where((i) => i.name == name && i.group == group && i.strength == strength).firstOrNull;
          if (existing == null && _sbg.length >= maxSbg) {
            failed.add((file: fileName, reason: 'There is room for $maxSbg imported sessions.'));
            continue;
          }
          final id = existing?.id ?? '$sbgPrefix${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-${_sbgSeq++}';
          final old = _saved[id];
          final saved = await files.add(id, src.path);
          _saved[id] = saved;
          if (old != null && old != saved) await files.remove(old);
          _sbgRead.remove(id);
          _sbg[id] = SbgInfo(id: id, name: name, group: group, strength: strength, minutes: session.totalMinutes, stages: session.stages);
          // A new session starts with the picture of its group (one that is updated keeps the one it has).
          if (existing == null) _icons[id] = sbgDefaultIcon(group);
          existing == null ? added++ : updated++;
          ignoredParts += session.ignored.length;
        } on SbgFormatException catch (e) {
          failed.add((file: fileName, reason: e.message));
        } catch (_) {
          failed.add((file: fileName, reason: 'The file could not be imported.'));
        }
      }
      notifyListeners();
      await _save();
    });
    return (added: added, updated: updated, failed: failed, ignoredParts: ignoredParts);
  }

  /// Sets the order the sessions are shown in ([ids], all of them), or (null) goes back to the order by group, strength and name.
  Future<void> arrangeSbg(List<String>? ids) => _inTurn(() async {
        await load();
        if (ids == null) {
          _sbgArranged = false;
        } else {
          final old = Map<String, SbgInfo>.of(_sbg);
          _sbg.clear();
          for (final id in ids) {
            final info = old.remove(id);
            if (info != null) _sbg[id] = info;
          }
          _sbg.addAll(old);
          _sbgArranged = true;
        }
        notifyListeners();
        await _save();
      });

  /// Takes imported sessions away (and their files).
  Future<void> deleteSbg(Iterable<String> ids) => _inTurn(() async {
        await load();
        for (final id in ids.toList()) {
          if (_sbg.remove(id) == null) continue;
          _active.remove(id);
          if (_voices.remove(id)) await engine.stop(id);
          final saved = _saved.remove(id);
          if (saved != null) await files.remove(saved);
          _icons.remove(id);
          _sbgRead.remove(id);
          if (_sbgTrial == id) _sbgTrial = null;
        }
        if (_active.isEmpty && _playing) await _stopNow();
        notifyListeners();
        await _save();
      });

  /// What a session's file says about itself, or an empty list.
  Future<List<String>> sbgNotes(String id) async => (await _readSbg(id))?.notes ?? const [];

  @override
  Future<void> previewSbg(String sessionId) async {
    await load();
    if (!_sbg.containsKey(sessionId)) throw const AmbienceException('That session is not imported.');
    if (_active.containsKey(sessionId)) await _setActive(sessionId, false);
    _sbgTrial = sessionId;
    await _setActive(sessionId, true);
  }

  @override
  Future<void> previewJourney(Journey journey) async {
    await load();
    final copy = Journey.fromJson({...journey.toJson(), 'id': journeyPreviewId});
    if (copy == null) throw const AmbienceException('That journey cannot be tried: it needs five stages.');
    // Another journey, or an earlier preview, makes way.
    for (final id in [..._active.keys]) {
      if (isJourneyId(id)) await _setActive(id, false);
    }
    _preview = copy;
    await _setActive(journeyPreviewId, true);
  }

  @override
  Future<void> stopPreview() async {
    if (_preview == null && !_active.containsKey(journeyPreviewId)) return;
    await _setActive(journeyPreviewId, false);
    _preview = null;
    notifyListeners();
  }

  @override
  Future<void> setJourneyLive(bool live) => _inTurn(() async {
        await load();
        if (live == _journeyLive) return;
        _journeyLive = live;
        notifyListeners();
        await _save();
      });

  @override
  Future<void> setJourneyFrequency(double hz) => _inTurn(() async {
        await load();
        // One that is not offered is ignored.
        if (!journeyHzChoices.contains(hz) || hz == _journeyHz) return;
        _journeyHz = hz;
        notifyListeners();
        await _save();
      });

  @override
  Future<void> saveJourney(Journey journey) async {
    await load();
    if (!journey.own || Journey.fromJson(journey.toJson()) == null) {
      throw const AmbienceException('That journey cannot be made: it needs five stages and at most an hour.');
    }
    final at = _ownJourneys.indexWhere((j) => j.id == journey.id);
    if (at < 0 && _ownJourneys.length >= maxOwnJourneys) {
      throw const AmbienceException('There is room for 12 journeys of your own. Delete one first.');
    }
    // One that is playing is stopped: it was changed.
    if (_active.containsKey(journey.id)) await _setActive(journey.id, false);
    await _inTurn(() async {
      if (at < 0) {
        _ownJourneys.add(journey);
      } else {
        _ownJourneys[at] = journey;
      }
      notifyListeners();
      await _save();
    });
  }

  @override
  Future<void> deleteJourney(String journeyId) async {
    await load();
    if (!_ownJourneys.any((j) => j.id == journeyId)) return;
    if (_active.containsKey(journeyId)) await _setActive(journeyId, false);
    await _inTurn(() async {
      _ownJourneys.removeWhere((j) => j.id == journeyId);
      _active.remove(journeyId);
      notifyListeners();
      await _save();
    });
  }

  String _nameOf(String id) => _sounds.where((s) => s.id == id).map((s) => s.name).firstOrNull ?? 'That sound';

  Future<void> _applyVolumes() async {
    for (final id in _voices.toList()) {
      await engine.setVolume(id, _volumeOf(id));
    }
    await _applyJourneyMusic();
  }

  /// Runs the once-a-second tick while it is needed: for the timer, or to show what is left of a sound
  /// that plays once.
  void _runClock() {
    _tick?.cancel();
    _tick = null;
    if (!_playing && !_layered) return;
    if (_timer != null) _since ??= _now();
    if (_timer == null && !_sounds.any((s) => s.once && _active.containsKey(s.id))) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _holdClock() {
    _left = _remaining();
    _since = null;
    _tick?.cancel();
    _tick = null;
  }

  Future<void> _onTick() async {
    if (!_playing && !_layered) return;
    if (_timer != null) {
      if (_remaining() <= 0) {
        await stop();
        return;
      }
      await _inTurn(_applyVolumes);
    } else if (_journeyAmbient != null || _journeyMusic) {
      await _inTurn(_applyVolumes);
    }
    notifyListeners();
  }

  /// A sound that plays once has played: it switches itself off.
  void _ended(String id) {
    unawaited(_inTurn(() async {
      if (!_voices.remove(id)) return;
      await engine.stop(id);
      _active.remove(id);
      _mixName = null;
      await _dropJourneyLayer();
      if (_active.isEmpty) await _stopNow();
      notifyListeners();
      await _save();
    }).catchError((Object _) {}));
  }

  /// A sound that plays alone is never with others: if one is on (the [preferred] one first), the rest
  /// go off. Gives those that did.
  List<String> _keepAlone([String? preferred]) {
    final alone = {for (final s in _sounds) if (s.alone) s.id};
    final on = _active.keys.where(alone.contains).toList();
    if (on.isEmpty || _active.length == 1) return const [];
    final keep = on.contains(preferred) ? preferred! : on.first;
    final off = [for (final id in _active.keys) if (id != keep) id];
    off.forEach(_active.remove);
    return off;
  }

  Future<void> _silence(Iterable<String> ids) async {
    for (final id in ids) {
      if (_voices.remove(id)) await engine.stop(id);
    }
  }

  Future<void> _playNow() async {
    if (_active.isEmpty) return;
    // A song goes on underneath if it was started from here, or if they always play together; never
    // under a sound that plays alone.
    if (_aloneOn) {
      _layered = false;
    } else if (_together && (music?.now?.playing ?? false)) {
      _layered = true;
    }
    if (!_layered) await pauseMusic?.call();
    if (!_playing) {
      _playing = true;
      _runClock();
    }
    await engine.setPaused(false);
    for (final id in _active.keys.toList()) {
      if (!_voices.contains(id)) await _startVoice(id);
    }
    if (_active.isEmpty) {
      await _stopNow();
    } else {
      _runClock();
    }
  }

  Future<void> _stopNow() async {
    await _endJourneyMusic();
    _playing = false;
    // The timer carries on over a song started from here.
    if (!_layered) {
      _holdClock();
      _left = (_timer ?? 0) * 60;
    }
    _voices.clear();
    await engine.stopAll();
  }

  @override
  Future<void> play() => _inTurn(() async {
        await load();
        _error = null;
        await _playNow();
        notifyListeners();
      });

  @override
  Future<void> pause() => _inTurn(() async {
        if (!_playing) return;
        _playing = false;
        if (!_layered) _holdClock();
        await engine.setPaused(true);
        notifyListeners();
      });

  @override
  Future<void> stop() => _inTurn(() async {
        _asked = false;
        // A journey being tried is gone with Stop.
        if (_active.remove(journeyPreviewId) != null) _preview = null;
        if (_sbgTrial != null && _active.remove(_sbgTrial) != null) _sbgTrial = null;
        // Stop (and the sleep timer) silence the song too, unless the owner chose sounds only.
        if (_stopSong) _layered = false;
        await _stopNow();
        if (_stopSong) {
          await pauseMusic?.call();
        } else {
          _holdClock();
          _left = (_timer ?? 0) * 60;
        }
        notifyListeners();
      });

  /// Music started. Asked for from here, it joins the sounds; started anywhere else, ambience gives
  /// way to it.
  Future<void> musicStarted() => _inTurn(() async {
        if (_asked || (_together && !_aloneOn)) {
          _asked = false;
          _layered = true;
          _runClock();
        } else {
          _layered = false;
          if (_playing || _voices.isNotEmpty) await _stopNow();
        }
        notifyListeners();
      });

  /// Music stopped, however it did: the next start decides again.
  Future<void> musicStopped() => _inTurn(() async {
        if (!_layered) return;
        _layered = false;
        if (!_playing) _holdClock();
        notifyListeners();
      });

  /// The song, its volume or the like changed.
  void musicChanged() {
    final now = music?.now;
    if (now == _shownMusic) return;
    _shownMusic = now;
    notifyListeners();
  }

  @override
  Future<void> toggleMusic() async {
    final link = music;
    final now = link?.now;
    if (link == null || now == null || !now.hasSong) return;
    if (now.playing) {
      await link.pause();
      return;
    }
    // A sound that plays alone makes way for the song.
    await _inTurn(() async {
      await load();
      final off = [for (final s in _sounds) if (s.alone && _active.containsKey(s.id)) s.id];
      if (off.isEmpty) return;
      off.forEach(_active.remove);
      await _silence(off);
      if (_active.isEmpty) await _stopNow();
      await _save();
    });
    _asked = true;
    try {
      await link.play();
    } catch (_) {
      _asked = false;
      rethrow;
    }
  }

  @override
  Future<void> setMusicVolume(double volume) async {
    await music?.setVolume(volume.clamp(0.0, 1.0));
    notifyListeners();
  }

  @override
  Future<void> setActive(String soundId, bool on) {
    if (on && isJourneyId(soundId) && !_active.containsKey(soundId) && !_journeyLive && soundId != journeyPreviewId) return _startJourney(soundId);
    return _setActive(soundId, on);
  }

  /// A journey's sound is made first, outside the queue, so the other sliders keep working meanwhile.
  Future<void> _startJourney(String soundId) async {
    await load();
    await _prepareJourney(soundId);
    await _setActive(soundId, true);
  }

  Future<void> _setActive(String soundId, bool on) => _inTurn(() async {
        await load();
        _error = null;
        if (on) {
          if (!_hasAudio(soundId)) throw AmbienceException('Add a file for ${_nameOf(soundId)} first.');
          // Tones start lower: they carry far, and loudness is not their point.
          _active.putIfAbsent(soundId, () => isAmbienceTone(soundId) ? 0.4 : 0.5);
          _mixName = null;
          // One that plays alone puts the others out; any other puts out the one playing alone.
          final alone = {for (final s in _sounds) if (s.alone) s.id};
          final off = [
            for (final id in _active.keys)
              // An imported session plays alone among the others of its kind.
              if (id != soundId && (alone.contains(soundId) || alone.contains(id) || (isSbgId(soundId) && isSbgId(id)))) id,
          ];
          off.forEach(_active.remove);
          await _silence(off);
          await _playNow();
        } else {
          if (_active.remove(soundId) == null) return;
          _mixName = null;
          if (_voices.remove(soundId)) await engine.stop(soundId);
          await _dropJourneyLayer();
          if (_active.isEmpty) await _stopNow();
        }
        notifyListeners();
        await _save();
      });

  @override
  Future<void> setVolume(String soundId, double volume) => _inTurn(() async {
        if (!_active.containsKey(soundId)) return;
        _active[soundId] = volume.clamp(0.0, 1.0);
        _mixName = null;
        if (_voices.contains(soundId)) await engine.setVolume(soundId, _volumeOf(soundId));
        notifyListeners();
        await _save();
      });

  @override
  Future<void> setMaster(double volume) => _inTurn(() async {
        await load();
        _master = volume.clamp(0.0, _max);
        await _applyVolumes();
        notifyListeners();
        await _save();
      });

  /// The loudest the ambience may ever be.
  @override
  Future<void> setMaxVolume(double volume) => _inTurn(() async {
        await load();
        _max = volume.clamp(0.0, 1.0);
        _master = min(_master, _max);
        await _applyVolumes();
        notifyListeners();
        await _save();
      });

  @override
  Future<void> setTimer(int? minutes) => _inTurn(() async {
        await load();
        _timer = minutes == null || minutes <= 0 ? null : min(minutes, 12 * 60);
        _since = null;
        _left = (_timer ?? 0) * 60;
        _runClock();
        await _applyVolumes();
        notifyListeners();
        await _save();
      });

  // ------------------------------------------------------------------ mixes

  @override
  Future<List<String>> startMix(String mixId) async {
    var missing = <String>[];
    await _inTurn(() async {
      await load();
      _error = null;
      final mix = [...ambiencePresets, ..._mixes].where((m) => m.id == mixId).firstOrNull;
      if (mix == null) throw const AmbienceException('That mix is no longer there.');
      missing = [for (final id in mix.layers.keys) if (!_hasAudio(id)) _nameOf(id)];
      final layers = {
        for (final e in mix.layers.entries)
          if (_hasAudio(e.key)) e.key: e.value,
      };
      if (layers.isEmpty) throw AmbienceException('Add files for ${missing.join(' and ')} first.');
      await _stopNow();
      _active
        ..clear()
        ..addAll(layers);
      _keepAlone();
      _mixName = mix.name;
      await _playNow();
      notifyListeners();
      await _save();
    });
    return missing;
  }

  @override
  Future<void> saveMix(String name) => _inTurn(() async {
        await load();
        final clean = name.trim();
        if (clean.isEmpty) throw const AmbienceException('Give the mix a name.');
        if (_active.isEmpty) throw const AmbienceException('Switch some sounds on first.');
        final short = clean.length > 40 ? clean.substring(0, 40) : clean;
        final at = _mixes.indexWhere((m) => m.name.toLowerCase() == short.toLowerCase());
        final mix = AmbienceMix(
          id: at < 0 ? 'mix-${_now().microsecondsSinceEpoch}' : _mixes[at].id,
          name: short,
          layers: Map.of(_active),
        );
        at < 0 ? _mixes.add(mix) : _mixes[at] = mix;
        _mixName = short;
        notifyListeners();
        await _save();
      });

  @override
  Future<void> deleteMix(String mixId) => _inTurn(() async {
        await load();
        _mixes.removeWhere((m) => m.id == mixId);
        notifyListeners();
        await _save();
      });

  // ------------------------------------------------------------------ files

  /// Gives a sound its audio (a copy of [sourcePath] is kept).
  Future<void> addFile(String soundId, String sourcePath) => _inTurn(() async {
        await load();
        final ext = sourcePath.split('.').last.toLowerCase();
        if (!ambienceExtensions.contains(ext)) {
          throw const AmbienceException('Pick an MP3, OGG, WAV or FLAC file.');
        }
        final old = _saved[soundId];
        final saved = await files.add(soundId, sourcePath);
        _saved[soundId] = saved;
        _gain.remove(soundId); // a new file, to be measured again
        _credits.remove(soundId); // and another maker's
        _keptEmpty.remove(soundId);
        if (old != null && old != saved) await files.remove(old);
        // A sound that is playing takes the new file.
        if (_voices.remove(soundId)) {
          await engine.stop(soundId);
          if (_playing) await _startVoice(soundId);
        }
        notifyListeners();
        await _save();
      });

  /// What an own tone is made of, or null.
  ToneSpec? toneOf(String soundId) => ToneSpec.parse(_saved[soundId]);

  /// Makes a tone of the owner's own. Gives its id.
  Future<String> addTone(String name, ToneSpec spec) async {
    var id = '';
    await _inTurn(() async {
      await load();
      final clean = name.trim();
      if (clean.isEmpty) throw const AmbienceException('Give the tone a name.');
      id = '$ownTonePrefix${_now().microsecondsSinceEpoch}';
      for (var n = 2; _own.containsKey(id); n++) {
        id = '$ownTonePrefix${_now().microsecondsSinceEpoch}-$n';
      }
      _own[id] = clean.length > 30 ? clean.substring(0, 30) : clean;
      // What it is made of stands where a file name would.
      _saved[id] = spec.encode();
      notifyListeners();
      await _save();
    });
    return id;
  }

  /// Changes what a tone is made of; one that is playing changes at once.
  Future<void> updateTone(String soundId, ToneSpec spec) => _inTurn(() async {
        await load();
        final old = _saved[soundId];
        final made = spec.encode();
        if (toneOf(soundId) == null || old == made) return;
        _saved[soundId] = made;
        if (_voices.remove(soundId)) {
          await engine.stop(soundId);
          if (_playing) await _startVoice(soundId);
        }
        await files.remove(old!);
        notifyListeners();
        await _save();
      });

  /// Makes a sound of the owner's own, with its file; [environment] puts it with the environments,
  /// [category] in that category.
  Future<void> addOwnSound(String name, String sourcePath, {bool environment = false, String? category}) async {
    await load();
    final clean = name.trim();
    if (clean.isEmpty) throw const AmbienceException('Give the sound a name.');
    // Several can be added in the same instant (importing a folder), so the clock alone is not enough.
    var id = 'own-${_now().microsecondsSinceEpoch}';
    for (var n = 2; _own.containsKey(id); n++) {
      id = 'own-${_now().microsecondsSinceEpoch}-$n';
    }
    _own[id] = clean.length > 30 ? clean.substring(0, 30) : clean;
    if (environment) _environments.add(id);
    if (category != null && category != _homeOf(id) && _categoryIds.contains(category)) _placed[id] = category;
    try {
      await addFile(id, sourcePath);
    } catch (_) {
      _own.remove(id);
      _environments.remove(id);
      _placed.remove(id);
      rethrow;
    }
  }

  /// Takes a sound's file away (an own sound goes altogether).
  Future<void> removeFile(String soundId) => _inTurn(() async {
        await load();
        final saved = _saved.remove(soundId);
        if (!_isBuiltIn(soundId)) {
          _active.remove(soundId);
          if (_voices.remove(soundId)) await engine.stop(soundId);
          if (_active.isEmpty) await _stopNow();
        }
        if (ambienceCatalog.any((s) => s.id == soundId)) _keptEmpty.add(soundId);
        if (_own.remove(soundId) != null) {
          _placed.remove(soundId);
          _flags.remove('s:$soundId');
          for (final order in _soundOrder.values) {
            order.remove(soundId);
          }
        }
        _gain.remove(soundId);
        _boost.remove(soundId);
        _credits.remove(soundId);
        _environments.remove(soundId);
        if (!ambienceCatalog.any((s) => s.id == soundId)) _icons.remove(soundId);
        if (saved != null) await files.remove(saved);
        notifyListeners();
        await _save();
      });

  /// Who made a sound's file, as the owner or Freesound put it; null if not recorded.
  String? creditOf(String soundId) => _credits[soundId];

  /// Records that (empty: forgets it).
  Future<void> setCredit(String soundId, String credit) => _inTurn(() async {
        await load();
        final clean = credit.trim();
        if (clean.isEmpty) {
          _credits.remove(soundId);
        } else {
          _credits[soundId] = clean.length > 300 ? clean.substring(0, 300) : clean;
        }
        notifyListeners();
        await _save();
      });

  /// Gives one of the owner's own sounds another name.
  Future<void> renameSound(String soundId, String name) => _inTurn(() async {
        await load();
        if (!_own.containsKey(soundId)) return;
        final clean = name.trim();
        if (clean.isEmpty) throw const AmbienceException('Give the sound a name.');
        _own[soundId] = clean.length > 30 ? clean.substring(0, 30) : clean;
        notifyListeners();
        await _save();
      });

  /// Whether the list of groups shows their banners (instead of circles).
  bool get listBanners => _listBanners;

  Future<void> setListBanners(bool banners) => _inTurn(() async {
        await load();
        _listBanners = banners;
        notifyListeners();
        await _save();
      });

  /// Makes one sound louder or softer for good (1 is as it comes; 0.25 to 4).
  Future<void> setBoost(String soundId, double boost) => _inTurn(() async {
        await load();
        final v = boost.clamp(0.25, 4.0);
        if ((v - 1).abs() < 0.01) {
          _boost.remove(soundId);
        } else {
          _boost[soundId] = v;
        }
        if (_voices.contains(soundId)) await engine.setVolume(soundId, _volumeOf(soundId));
        notifyListeners();
        await _save();
      });

  // ------------------------------------------------------------- arranging

  /// Runs a change to how things are arranged, then shows and keeps it.
  Future<void> _arrange(Future<void> Function() change) => _inTurn(() async {
        await load();
        await change();
        notifyListeners();
        await _save();
      });

  String _categoryName(String name, {String? except}) {
    final clean = name.trim();
    if (clean.isEmpty) throw const AmbienceException('Give the category a name.');
    final short = clean.length > 30 ? clean.substring(0, 30).trim() : clean;
    if (categories.any((c) => c.id != except && c.name.toLowerCase() == short.toLowerCase())) {
      throw AmbienceException('There is already a category called $short.');
    }
    return short;
  }

  @override
  Future<String> createCategory(String name) async {
    var id = '';
    await _arrange(() async {
      final clean = _categoryName(name);
      id = 'cat-${_now().microsecondsSinceEpoch}';
      for (var n = 2; _custom.containsKey(id); n++) {
        id = 'cat-${_now().microsecondsSinceEpoch}-$n';
      }
      _custom[id] = clean;
    });
    return id;
  }

  @override
  Future<void> renameCategory(String id, String name) => _arrange(() async {
        if (!_categoryIds.contains(id)) return;
        final clean = _categoryName(name, except: id);
        if (_custom.containsKey(id)) {
          _custom[id] = clean;
        } else if (clean == id) {
          _categoryNames.remove(id);
        } else {
          _categoryNames[id] = clean;
        }
      });

  @override
  Future<void> deleteCategory(String id) => _arrange(() async {
        if (_custom.remove(id) == null) return;
        _placed.removeWhere((_, where) => where == id);
        _soundOrder.remove(id);
        _categoryOrder.remove(id);
        _flags.remove('c:$id');
        final banner = _banners.remove(id);
        _bannerPaths.remove(id);
        if (banner != null) {
          await files.remove(banner.file);
          if (banner.source != null) await files.remove(banner.source!);
        }
        await _applyFlags();
      });

  @override
  Future<void> setCategoryOrder(List<String> ids) => _arrange(() async {
        _categoryOrder
          ..clear()
          ..addAll(ids);
      });

  @override
  Future<void> moveSound(String soundId, String categoryId) => moveSounds([soundId], categoryId);

  @override
  Future<void> moveSounds(List<String> soundIds, String categoryId) => _arrange(() async {
        if (!_categoryIds.contains(categoryId)) return;
        final moving = [for (final id in soundIds) if (_soundOf(id) case final s? when s.category != categoryId) id];
        if (moving.isEmpty) return;
        for (final id in moving) {
          for (final order in _soundOrder.values) {
            order.remove(id);
          }
          if (categoryId == _homeOf(id)) {
            _placed.remove(id);
          } else {
            _placed[id] = categoryId;
          }
          // Where the category was arranged, newcomers go last.
          _soundOrder[categoryId]?.add(id);
        }
        await _applyFlags(moving.first);
      });

  @override
  Future<void> setSoundOrder(String categoryId, List<String> soundIds) =>
      _arrange(() async => _soundOrder[categoryId] = List.of(soundIds));

  @override
  Set<String> soundFlags(String soundId) => Set.unmodifiable(_flags['s:$soundId'] ?? const <String>{});

  @override
  Set<String> categoryFlags(String categoryId) => Set.unmodifiable(_flags['c:$categoryId'] ?? const <String>{});

  @override
  Future<void> setSoundFlag(String soundId, String flag, bool on) => _setFlag('s:$soundId', flag, on, soundId);

  @override
  Future<void> setCategoryFlag(String categoryId, String flag, bool on) => _setFlag('c:$categoryId', flag, on, null);

  Future<void> _setFlag(String key, String flag, bool on, String? preferred) => _arrange(() async {
        if (!ambienceFlags.contains(flag)) return;
        final set = _flags.putIfAbsent(key, () => {});
        on ? set.add(flag) : set.remove(flag);
        if (set.isEmpty) _flags.remove(key);
        await _applyFlags(preferred);
      });

  /// What is playing follows the switches as they are now.
  Future<void> _applyFlags([String? preferred]) async {
    await _silence(_keepAlone(preferred));
    final once = {for (final s in _sounds) if (s.once) s.id};
    for (final id in _voices.toList()) {
      await engine.setLooping(id, !once.contains(id));
      final path = await files.pathFor(id, _saved[id]);
      if (path != null) await _measure(id, path);
      await engine.setVolume(id, _volumeOf(id));
    }
    _runClock();
  }

  // ------------------------------------------------------------- bedtime

  AmbienceSchedule get schedule => _schedule;

  /// When the schedule starts next, or null if it is off.
  DateTime? get nextStart {
    if (!_schedule.enabled) return null;
    final now = _now();
    var at = DateTime(now.year, now.month, now.day, _schedule.hour, _schedule.minute);
    if (_ranOn == _day(at) || now.difference(at) >= ambienceLateStart) {
      at = DateTime(now.year, now.month, now.day + 1, _schedule.hour, _schedule.minute);
    }
    return at;
  }

  static String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';

  @override
  Future<void> setSchedule(AmbienceSchedule schedule) async {
    await load();
    // A new time may be later today: it is allowed to run again.
    if (schedule.hour != _schedule.hour || schedule.minute != _schedule.minute || !_schedule.enabled) _ranOn = null;
    _schedule = schedule;
    // A time that has just passed means tomorrow, not "start now".
    final now = _now();
    final at = DateTime(now.year, now.month, now.day, schedule.hour, schedule.minute);
    if (schedule.enabled && _ranOn == null && !now.isBefore(at)) _ranOn = _day(at);
    notifyListeners();
    await _save();
    _watchBedtime();
  }

  void _watchBedtime() {
    _bedtime?.cancel();
    _bedtime = null;
    if (!_schedule.enabled) return;
    _bedtime = Timer.periodic(const Duration(seconds: 15), (_) => unawaited(checkBedtime()));
    unawaited(checkBedtime());
  }

  /// Starts the scheduled mix if its time has come (it only can while the app is running).
  Future<void> checkBedtime() async {
    if (!_schedule.enabled) return;
    final now = _now();
    final at = DateTime(now.year, now.month, now.day, _schedule.hour, _schedule.minute);
    if (now.isBefore(at) || now.difference(at) >= ambienceLateStart || _ranOn == _day(at)) return;
    _ranOn = _day(at);
    // Bedtime starts clean: only its sounds.
    _layered = false;
    await pauseMusic?.call();
    await _save();
    try {
      await setTimer(_schedule.timerMinutes);
      await startMix(_schedule.mixId);
    } catch (e) {
      _error = 'The bedtime mix could not start.${e is PlainError ? ' ${e.message}' : ''}';
      notifyListeners();
    }
  }

  // ------------------------------------------------------------- backup

  /// Everything to put in a backup: the choices, and the files they name (name to path).
  Future<({Map<String, dynamic> data, Map<String, String> files, List<String> missing})> exportData() async {
    await load();
    if (_unread) throw const AmbienceException('Your Ambience set-up could not be read. Close the app and open it again.');
    await _save();
    final data = Map<String, dynamic>.from(jsonDecode(await store.read() ?? '{}') as Map)
      // Where files were on this phone means nothing on another.
      ..remove('folder')
      ..remove('ranOn');
    final paths = <String, String>{};
    Future<bool> add(String id, String saved) async {
      final path = await files.pathFor(id, saved);
      if (path != null) paths[saved] = path;
      return path != null;
    }

    // Sounds whose file has gone from this phone: the backup cannot hold them.
    final missing = <String>[];
    for (final e in _saved.entries) {
      if (ToneSpec.parse(e.value) == null && !await add(e.key, e.value)) missing.add(_nameOf(e.key));
    }
    for (final b in _banners.values) {
      await add('banner', b.file);
      if (b.source != null) await add('banner', b.source!);
    }
    return (data: data, files: paths, missing: missing);
  }

  /// Adds what a backup holds that this phone lacks. Nothing here is replaced. [backup] maps the names the
  /// backup uses to where those files are now.
  Future<AmbienceRestore> importData(Map<String, dynamic> data, Map<String, String> backup) async {
    await load();
    if (_unread) throw const AmbienceException('Your Ambience set-up could not be read. Close the app and open it again.');
    var sounds = 0, mixes = 0, banners = 0, pictures = 0;
    final skipped = <String>[];
    final untouched = _saved.isEmpty && _mixes.isEmpty && _active.isEmpty && _ownJourneys.isEmpty;
    final noSbg = _sbg.isEmpty;
    Map<String, dynamic> map(String key) => data[key] is Map ? Map<String, dynamic>.from(data[key] as Map) : const {};
    final theirOwn = map('own');
    final theirEnv = data['env'] is List ? {...(data['env'] as List).whereType<String>()} : <String>{};
    final theirSbg = {
      for (final raw in data['sbg'] is List ? data['sbg'] as List : const [])
        if (SbgInfo.fromJson(raw) case final info?) info.id: info,
    };
    final renamed = <String, String>{}; // their sound id -> ours

    // The owner's categories first: one of the same name here is the same one.
    final categoryIds = <String, String>{}; // their category id -> ours
    for (final e in _words(data['cats']).entries) {
      final same = categories.where((c) => c.name.toLowerCase() == e.value.toLowerCase()).map((c) => c.id).firstOrNull;
      if (same == null) {
        _custom[e.key] = e.value;
      } else {
        categoryIds[e.key] = same;
      }
    }
    String category(String id) => categoryIds[id] ?? id;

    for (final e in map('files').entries) {
      var id = e.key;
      final path = backup[e.value];
      final own = theirOwn[id];
      final session = theirSbg[id];
      if (session != null) {
        // The same name in the same group and strength is the same session.
        final same = _sbg.values
            .where((i) => i.name == session.name && i.group == session.group && i.strength == session.strength)
            .firstOrNull;
        if (same != null) {
          renamed[id] = same.id;
          continue;
        }
        if (_sbg.length >= maxSbg) {
          skipped.add(session.name);
          continue;
        }
      } else if (own is String) {
        // A sound of that name already here is the same sound.
        final same = _own.entries
            .where((o) => o.value.toLowerCase() == own.toLowerCase() && _environments.contains(o.key) == theirEnv.contains(id))
            .map((o) => o.key)
            .firstOrNull;
        if (same != null) {
          renamed[id] = same;
          if (map('credits')[e.key] case final String credit) _credits.putIfAbsent(same, () => credit);
          continue;
        }
      } else if (!ambienceCatalog.any((s) => s.id == id)) {
        continue;
      }
      final tone = e.value is String ? ToneSpec.parse(e.value as String) : null;
      if (_saved.containsKey(id)) continue;
      if (path == null && tone == null) {
        skipped.add(session?.name ?? (own is String ? own : _nameOf(id)));
        continue;
      }
      try {
        _saved[id] = tone != null ? tone.encode() : await files.add(id, path!);
      } catch (_) {
        skipped.add(session?.name ?? (own is String ? own : _nameOf(id)));
        continue;
      }
      if (session != null) {
        _sbg[id] = session;
      } else if (own is String) {
        _own[id] = own;
        if (theirEnv.contains(e.key)) _environments.add(id);
      }
      _keptEmpty.remove(id);
      sounds++;
      if (map('credits')[e.key] case final String credit) _credits[id] = credit;
      for (final (key, into) in [('gain', _gain), ('boost', _boost)]) {
        final v = map(key)[e.key];
        if (v is num) into[id] = v.toDouble().clamp(0.2, 12.0);
      }
    }
    String ours(String id) => renamed[id] ?? id;
    if (noSbg && data['sbgArranged'] == true) {
      // The order of the list is the owner's.
      final mine = Map<String, SbgInfo>.of(_sbg);
      _sbg.clear();
      for (final id in theirSbg.keys) {
        if (mine.remove(id) case final info?) _sbg[id] = info;
      }
      _sbg.addAll(mine);
      _sbgArranged = true;
    }
    for (final raw in data['journeys'] is List ? data['journeys'] as List : const []) {
      // The sound under it may have another id here.
      final journey = Journey.fromJson(
          raw is Map && raw['amb'] is String ? {...raw, 'amb': ours(raw['amb'] as String)} : raw);
      if (journey == null || _ownJourneys.any((j) => j.id == journey.id)) continue;
      final same = _ownJourneys.where((j) => j.name.toLowerCase() == journey.name.toLowerCase()).firstOrNull;
      if (same != null) {
        renamed[journey.id] = same.id;
      } else if (_ownJourneys.length >= maxOwnJourneys) {
        skipped.add(journey.name);
      } else {
        _ownJourneys.add(journey);
        sounds++;
      }
    }
    for (final e in _words(data['journeyUnder']).entries) {
      if (journeyById(e.key) != null) _under.putIfAbsent(e.key, () => ours(e.value));
    }
    for (final e in _words(data['placed']).entries) {
      _placed.putIfAbsent(ours(e.key), () => category(e.value));
    }
    for (final e in _words(data['catNames']).entries) {
      _categoryNames.putIfAbsent(category(e.key), () => e.value);
    }
    for (final e in map('flags').entries) {
      final cut = e.key.indexOf(':');
      if (cut < 0) continue;
      final id = e.key.substring(cut + 1);
      final key = e.key.startsWith('s:') ? 's:${ours(id)}' : 'c:${category(id)}';
      final on = _list(e.value).where(ambienceFlags.contains).toSet();
      if (on.isNotEmpty) _flags.putIfAbsent(key, () => on);
    }
    if (_categoryOrder.isEmpty) _categoryOrder.addAll(_list(data['catOrder']).map(category));
    for (final e in map('soundOrder').entries) {
      _soundOrder.putIfAbsent(category(e.key), () => _list(e.value).map(ours).toList());
    }
    for (final e in map('icons').entries) {
      if (e.value is! String || _icons.containsKey(ours(e.key))) continue;
      // Only for a sound that is here: not for one that could not be put back.
      if (!_own.containsKey(ours(e.key)) && !_sbg.containsKey(ours(e.key)) && !ambienceCatalog.any((s) => s.id == ours(e.key))) {
        continue;
      }
      _icons[ours(e.key)] = e.value as String;
      pictures++;
    }
    for (final e in map('boost').entries) {
      if (e.value is num) _boost.putIfAbsent(ours(e.key), () => (e.value as num).toDouble().clamp(0.25, 4.0));
    }
    for (final raw in data['mixes'] is List ? data['mixes'] as List : const []) {
      final mix = AmbienceMix.fromJson(raw);
      if (mix == null || _mixes.any((m) => m.name.toLowerCase() == mix.name.toLowerCase())) continue;
      final taken = _mixes.any((m) => m.id == mix.id);
      _mixes.add(AmbienceMix(
        id: taken ? 'mix-${_now().microsecondsSinceEpoch}-$mixes' : mix.id,
        name: mix.name,
        layers: {for (final l in mix.layers.entries) ours(l.key): l.value},
      ));
      mixes++;
    }
    for (final e in map('banners').entries) {
      final v = e.value;
      final group = category(e.key);
      if (_banners.containsKey(group) || v is! Map) continue;
      final image = backup[v['file']];
      if (image == null) continue;
      try {
        final file = await files.add('banner', image);
        final from = backup[v['source']];
        final source = from == null ? null : await files.add('bannersrc', from);
        _banners[group] = (file: file, source: source, framing: BannerFraming.fromJson(v));
        await _findBanner(group);
        banners++;
      } catch (_) {
        // A picture that cannot be copied is left out.
      }
    }
    // A phone with nothing set up takes the rest too.
    if (untouched) {
      _active
        ..clear()
        ..addAll({for (final l in readLayers(data['active']).entries) ours(l.key): l.value});
      if (data['master'] is num) _master = (data['master'] as num).toDouble().clamp(0.0, 1.0);
      if (data['max'] is num) _max = min(_max, (data['max'] as num).toDouble().clamp(0.0, 1.0));
      if (data['timer'] is num) _timer = (data['timer'] as num).toInt();
      _left = (_timer ?? 0) * 60;
      _together = data['together'] == true;
      _stopSong = data['stopKeepsSong'] != true;
      _listBanners = data['listBanners'] == true;
      _journeyTone = JourneyToneX.parse(data['journeyTone']);
      _journeyHz = journeyHzOr(data['journeyHz']);
      _journeyLive = data['journeyLive'] == true;
      for (final id in _list(data['empty'])) {
        if (ambienceCatalog.any((s) => s.id == id) && !_saved.containsKey(id)) _keptEmpty.add(id);
      }
      if (!_schedule.enabled) await setSchedule(AmbienceSchedule.fromJson(data['schedule']));
    }
    _active.removeWhere((id, _) => !_hasAudio(id));
    _keepAlone();
    notifyListeners();
    await _save();
    return (sounds: sounds, mixes: mixes, banners: banners, pictures: pictures, skipped: skipped);
  }

  /// The owner's own banner of a group, or null.
  AmbienceBanner? banner(String group) => _bannerPaths[group];

  /// Makes pictures small to send them; replaced in tests.
  Future<Uint8List> Function(Uint8List bytes) shrink = shrinkPicture;

  /// A group's banner (or the background) small enough to send to a controller, or null if it has none.
  @override
  Future<AmbienceSentPicture?> picture(String key) async {
    await load();
    final b = _bannerPaths[key];
    if (b == null) return null;
    final raw = await files.read(b.imagePath);
    if (raw == null) return null;
    return (bytes: await shrink(raw), aspect: b.framing.aspect);
  }

  Future<void> _findBanner(String group) async {
    final b = _banners[group];
    if (b == null) {
      _bannerPaths.remove(group);
      return;
    }
    try {
      final image = await files.pathFor('banner', b.file);
      final source = b.source == null ? null : await files.pathFor('banner', b.source);
      if (image == null) {
        _bannerPaths.remove(group);
      } else {
        _bannerPaths[group] = (imagePath: image, sourcePath: source, framing: b.framing);
      }
    } catch (_) {
      _bannerPaths.remove(group);
    }
  }

  /// Gives a group its banner: [png] as it will show. [newSource] is the picture it was just cut from
  /// (null: the one kept already, only framed differently).
  Future<void> setBanner(String group, Uint8List png, BannerFraming framing, {String? newSource}) => _inTurn(() async {
        await load();
        final old = _banners[group];
        final source = newSource == null ? old?.source : await files.add('bannersrc', newSource);
        final file = await files.write('banner', png);
        _banners[group] = (file: file, source: source, framing: framing);
        await _findBanner(group);
        if (old != null) {
          await files.remove(old.file);
          if (old.source != null && old.source != source) await files.remove(old.source!);
        }
        notifyListeners();
        await _save();
      });

  Future<void> removeBanner(String group) => _inTurn(() async {
        await load();
        final old = _banners.remove(group);
        _bannerPaths.remove(group);
        if (old == null) return;
        await files.remove(old.file);
        if (old.source != null) await files.remove(old.source!);
        notifyListeners();
        await _save();
      });

  /// The folder that new sound files are picked up from, or null.
  String? get watchedFolder => _folder;

  Future<void> setWatchedFolder(String? folder) => _inTurn(() async {
        await load();
        _folder = folder;
        // Choosing a folder again means: fill what matches, also what was emptied before.
        _keptEmpty.clear();
        notifyListeners();
        await _save();
      });

  /// Connects the files among [paths] that are named like a sound with no file. Gives the names of the
  /// sounds that got one.
  Future<List<String>> connectNew(List<String> paths) async {
    await load();
    final added = <String>[];
    for (final m in matchByName(paths, _sounds)) {
      if (_keptEmpty.contains(m.id)) continue;
      try {
        await addFile(m.id, m.path);
        added.add(_nameOf(m.id));
      } catch (_) {
        // A file that cannot be copied is tried again next time.
      }
    }
    return added;
  }

  /// The icon a sound shows (a name from the icon library); null gives it its usual one.
  Future<void> setIcon(String soundId, String? icon) => _inTurn(() async {
        await load();
        if (icon == null) {
          // An imported session goes back to the picture of its group.
          final info = _sbg[soundId];
          info == null ? _icons.remove(soundId) : _icons[soundId] = sbgDefaultIcon(info.group);
        } else {
          _icons[soundId] = icon;
        }
        notifyListeners();
        await _save();
      });

  @override
  void dispose() {
    _bedtime?.cancel();
    _tick?.cancel();
    super.dispose();
  }
}
