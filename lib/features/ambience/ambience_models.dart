/// Ambience Mode: calming sounds layered together. These are plain data, shared by the phone that plays
/// and the phone that controls it.
library;

import 'package:flutter/foundation.dart';

import 'ambience_beats.dart';
import 'ambience_journey.dart';
import 'ambience_sbg.dart';
import 'ambience_tones.dart';

/// A sound that can be layered. It can be played once it has audio: built-in noise always has, the
/// others after a file is added on the playing phone.
class AmbienceSound {
  const AmbienceSound(
      {required this.id,
      required this.name,
      required this.category,
      this.available = false,
      this.icon,
      this.boost = 1,
      this.once = false,
      this.alone = false,
      this.headphones = false,
      this.asIs = false});

  /// Its file plays as loud as it is.
  final bool asIs;

  /// Plays from start to end one time, then switches itself off.
  final bool once;

  /// Plays by itself: switching it on switches the others off, and another switches it off.
  final bool alone;

  /// Needs headphones to be heard properly.
  final bool headphones;

  /// One the owner added (not one of the app's own places).
  bool get own => id.startsWith('own-');

  /// The owner's louder (above 1) or softer for this sound.
  final double boost;

  final String id;
  final String name;
  final String category;
  final bool available;

  /// The icon the owner chose (a name from the icon library), or null for the usual one.
  final String? icon;

  AmbienceSound copyWith(
          {String? category, bool? available, String? icon, double? boost, bool? once, bool? alone, bool? headphones, bool? asIs}) =>
      AmbienceSound(
          id: id,
          name: name,
          category: category ?? this.category,
          available: available ?? this.available,
          icon: icon ?? this.icon,
          boost: boost ?? this.boost,
          once: once ?? this.once,
          alone: alone ?? this.alone,
          headphones: headphones ?? this.headphones,
          asIs: asIs ?? this.asIs);

  Map<String, dynamic> toJson() =>
      {
        'id': id,
        'name': name,
        'category': category,
        'available': available,
        if (icon != null) 'icon': icon,
        if (boost != 1) 'boost': boost,
        if (once) 'once': true,
        if (alone) 'alone': true,
        if (headphones) 'phones': true,
        if (asIs) 'asis': true,
      };

  static AmbienceSound? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'], category = j['category'];
    if (id is! String || id.isEmpty || name is! String || category is! String) return null;
    return AmbienceSound(
        id: id,
        name: name,
        category: category,
        available: j['available'] == true,
        icon: j['icon'] is String ? j['icon'] as String : null,
        boost: j['boost'] is num ? (j['boost'] as num).toDouble() : 1,
        once: j['once'] == true,
        alone: j['alone'] == true,
        headphones: j['phones'] == true,
        asIs: j['asis'] == true);
  }
}

/// The player's song, as a layer under the sounds.
class AmbienceMusic {
  const AmbienceMusic({required this.title, this.artist = '', this.playing = false, this.volume = 1, this.songId});

  /// Empty with nothing in the queue.
  final String title;
  final String artist;
  final bool playing;

  /// The player's own volume.
  final double volume;
  final int? songId;

  bool get hasSong => title.isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is AmbienceMusic &&
      other.title == title &&
      other.artist == artist &&
      other.playing == playing &&
      other.volume == volume &&
      other.songId == songId;

  @override
  int get hashCode => Object.hash(title, artist, playing, volume, songId);

  Map<String, dynamic> toJson() =>
      {'title': title, 'artist': artist, 'playing': playing, 'volume': volume, if (songId != null) 'songId': songId};

  static AmbienceMusic? fromJson(Object? j) {
    if (j is! Map || j['title'] is! String) return null;
    return AmbienceMusic(
        title: j['title'] as String,
        artist: j['artist'] is String ? j['artist'] as String : '',
        playing: j['playing'] == true,
        volume: j['volume'] is num ? (j['volume'] as num).toDouble().clamp(0.0, 1.0) : 1,
        songId: j['songId'] is num ? (j['songId'] as num).toInt() : null);
  }
}

/// The switches a sound, or every sound of a category, can have.
const ambienceFlagOnce = 'once';
const ambienceFlagAlone = 'alone';
const ambienceFlagHeadphones = 'phones';

/// The file plays as loud as it is: the app does not even it out.
const ambienceFlagAsIs = 'asis';
const ambienceFlags = {ambienceFlagOnce, ambienceFlagAlone, ambienceFlagHeadphones, ambienceFlagAsIs};

/// A group of sounds. The [id] never changes (for the app's own groups it is their first name); the
/// owner may give it another [name].
class AmbienceCategory {
  const AmbienceCategory(
      {required this.id,
      required this.name,
      this.custom = false,
      this.once = false,
      this.alone = false,
      this.headphones = false,
      this.asIs = false});

  final String id;
  final String name;

  /// Made by the owner (it can be deleted).
  final bool custom;
  final bool once;
  final bool alone;
  final bool headphones;
  final bool asIs;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (custom) 'custom': true,
        if (once) 'once': true,
        if (alone) 'alone': true,
        if (headphones) 'phones': true,
        if (asIs) 'asis': true,
      };

  static AmbienceCategory? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) return null;
    return AmbienceCategory(
        id: id,
        name: name,
        custom: j['custom'] == true,
        once: j['once'] == true,
        alone: j['alone'] == true,
        headphones: j['phones'] == true,
        asIs: j['asis'] == true);
  }
}

/// Arranging the sounds: only on the phone that plays them.
abstract class AmbienceOrganizer {
  /// Every category in order, also those with nothing in them.
  List<AmbienceCategory> get categories;

  Future<String> createCategory(String name);
  Future<void> renameCategory(String id, String name);

  /// Only the owner's own; its sounds go back where they came from.
  Future<void> deleteCategory(String id);
  Future<void> setCategoryOrder(List<String> ids);
  Future<void> moveSound(String soundId, String categoryId);

  /// Moves several at once; they arrive in the order given.
  Future<void> moveSounds(List<String> soundIds, String categoryId);
  Future<void> setSoundOrder(String categoryId, List<String> soundIds);

  /// The switches set on a sound, or on a category, itself.
  Set<String> soundFlags(String soundId);
  Set<String> categoryFlags(String categoryId);
  Future<void> setSoundFlag(String soundId, String flag, bool on);
  Future<void> setCategoryFlag(String categoryId, String flag, bool on);
}

/// Sounds and how loud each is, under a name.
class AmbienceMix {
  const AmbienceMix({required this.id, required this.name, required this.layers, this.about = '', this.builtIn = false});

  final String id;
  final String name;

  /// Sound id to its volume, 0 to 1.
  final Map<String, double> layers;

  /// What it is like or good for, in a line; empty for the owner's own.
  final String about;

  /// A preset that came with the app (it cannot be deleted).
  final bool builtIn;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'layers': layers, if (about.isNotEmpty) 'about': about, if (builtIn) 'builtIn': true};

  static AmbienceMix? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], name = j['name'];
    if (id is! String || id.isEmpty || name is! String || name.isEmpty) return null;
    return AmbienceMix(
        id: id,
        name: name,
        layers: readLayers(j['layers']),
        about: j['about'] is String ? j['about'] as String : '',
        builtIn: j['builtIn'] == true);
  }
}

/// A map of sound ids to volumes read from JSON (anything wrong is skipped).
Map<String, double> readLayers(Object? j) => {
      if (j is Map)
        for (final e in j.entries)
          if (e.key is String && e.value is num) e.key as String: (e.value as num).toDouble().clamp(0.0, 1.0),
    };

/// Everything the Ambience screen shows.
class AmbienceState {
  const AmbienceState({
    this.sounds = const [],
    this.mixes = const [],
    this.active = const {},
    this.playing = false,
    this.master = 0.7,
    this.maxVolume = 1,
    this.timerMinutes,
    this.secondsLeft,
    this.mixName,
    this.error,
    this.categories = const [],
    this.onceLeft,
    this.music,
    this.schedule,
    this.pictures = const {},
    this.journeyTone = JourneyTone.binaural,
    this.preparing = const {},
    this.ownJourneys = const [],
    this.journeyHz = journeyDefaultHz,
    this.journeyLive = false,
    this.journeyUnder = const {},
    this.sbg = const [],
    this.sbgArranged = false,
  });

  /// The imported SBG sessions (what each is called, where it was filed, how long it is).
  final List<SbgInfo> sbg;

  /// The owner arranged the sessions: they are shown in the order of [sbg] (otherwise by group, strength and name).
  final bool sbgArranged;

  /// The sound the owner put under a journey that comes with the app, instead of its own: the sound's id, or
  /// [journeyMusicId], or empty for nothing. A journey that is not here has its usual sound.
  final Map<String, String> journeyUnder;

  /// Journeys are made as they play (nothing is kept), instead of being made once and kept.
  final bool journeyLive;

  /// The steady tone of a Solfeggio journey, in Hz.
  final double journeyHz;

  /// The journeys the owner made.
  final List<Journey> ownJourneys;

  /// The tone the journeys are made with.
  final JourneyTone journeyTone;

  /// Journeys being made (their sound is rendered first), with how far each is, 0 to 1.
  final Map<String, double> preparing;

  /// The playing phone's own pictures (group banners and the background): the name each is kept under, which
  /// changes when the picture does. A controller asks for the pictures it does not have.
  final Map<String, String> pictures;

  /// The bedtime schedule (null: from a phone that does not send it).
  final AmbienceSchedule? schedule;

  /// The player's song (null: not offered).
  final AmbienceMusic? music;

  /// The categories in order (empty from a phone that does not send them).
  final List<AmbienceCategory> categories;

  /// What is left of a sound that plays once, in seconds.
  final int? onceLeft;

  /// The categories to show, in order: those sent, or else the ones the sounds name.
  List<AmbienceCategory> get categoryList => categories.isNotEmpty
      ? categories
      : [for (final id in {for (final s in sounds) s.category}) AmbienceCategory(id: id, name: id)];

  String categoryName(String id) {
    for (final c in categories) {
      if (c.id == id) return c.name;
    }
    return id;
  }

  final List<AmbienceSound> sounds;
  final List<AmbienceMix> mixes;

  /// The sounds switched on, with their volumes.
  final Map<String, double> active;
  final bool playing;

  /// The volume of everything together, 0 to 1.
  final double master;

  /// The most [master] may be (set on the playing phone).
  final double maxVolume;

  /// The sleep timer chosen, or null for none.
  final int? timerMinutes;

  /// What is left of the timer.
  final int? secondsLeft;

  /// The mix the switched-on sounds came from, until they are changed.
  final String? mixName;

  /// Why something could not be done, if anything.
  final String? error;

  AmbienceSound? sound(String id) {
    for (final s in sounds) {
      if (s.id == id) return s;
    }
    return null;
  }

  Map<String, dynamic> toJson({bool readyOnly = false}) => {
        'sounds': [
          for (final s in sounds)
            if (s.available || !readyOnly) s.toJson(),
        ],
        'mixes': [for (final m in mixes) m.toJson()],
        'active': active,
        'playing': playing,
        'master': master,
        'max': maxVolume,
        if (timerMinutes != null) 'timer': timerMinutes,
        if (secondsLeft != null) 'left': secondsLeft,
        if (mixName != null) 'mix': mixName,
        if (error != null) 'error': error,
        if (categories.isNotEmpty) 'cats': [for (final c in categories) c.toJson()],
        if (onceLeft != null) 'onceLeft': onceLeft,
        if (music != null) 'music': music!.toJson(),
        if (schedule != null) 'schedule': schedule!.toJson(),
        if (pictures.isNotEmpty) 'pics': pictures,
        if (journeyTone != JourneyTone.binaural) 'jtone': journeyTone.name,
        if (journeyHz != journeyDefaultHz) 'jhz': journeyHz,
        if (journeyLive) 'jlive': true,
        if (journeyUnder.isNotEmpty) 'jun': journeyUnder,
        if (sbg.isNotEmpty) 'sbg': [for (final s in sbg) s.toJson()],
        if (sbgArranged) 'sba': true,
        if (preparing.isNotEmpty) 'prep': preparing,
        if (ownJourneys.isNotEmpty) 'cj': [for (final j in ownJourneys) j.toJson()],
      };

  static AmbienceState fromJson(Object? j) {
    if (j is! Map) return const AmbienceState();
    int? whole(Object? v) => v is num ? v.toInt() : null;
    double part(Object? v, double otherwise) => v is num ? v.toDouble().clamp(0.0, 1.0) : otherwise;
    final sounds = j['sounds'], mixes = j['mixes'];
    return AmbienceState(
      sounds: [
        if (sounds is List)
          for (final e in sounds)
            if (AmbienceSound.fromJson(e) case final s?) s,
      ],
      mixes: [
        if (mixes is List)
          for (final e in mixes)
            if (AmbienceMix.fromJson(e) case final m?) m,
      ],
      active: readLayers(j['active']),
      playing: j['playing'] == true,
      master: part(j['master'], 0.7),
      maxVolume: part(j['max'], 1),
      timerMinutes: whole(j['timer']),
      secondsLeft: whole(j['left']),
      mixName: j['mix'] is String ? j['mix'] as String : null,
      error: j['error'] is String ? j['error'] as String : null,
      categories: [
        if (j['cats'] is List)
          for (final e in j['cats'] as List)
            if (AmbienceCategory.fromJson(e) case final c?) c,
      ],
      onceLeft: whole(j['onceLeft']),
      music: AmbienceMusic.fromJson(j['music']),
      schedule: j['schedule'] is Map ? AmbienceSchedule.fromJson(j['schedule']) : null,
      journeyTone: JourneyToneX.parse(j['jtone']),
      journeyHz: journeyHzOr(j['jhz']),
      journeyLive: j['jlive'] == true,
      sbgArranged: j['sba'] == true,
      sbg: [
        if (j['sbg'] is List)
          for (final e in j['sbg'] as List)
            if (SbgInfo.fromJson(e) case final info?) info,
      ],
      journeyUnder: {
        if (j['jun'] is Map)
          for (final e in (j['jun'] as Map).entries)
            if (e.key is String && isJourneyId(e.key as String) && e.value is String && (e.value as String).length <= 60) e.key as String: e.value as String,
      },
      ownJourneys: [
        if (j['cj'] is List)
          for (final e in j['cj'] as List)
            if (Journey.fromJson(e) case final journey?) journey,
      ],
      preparing: {
        if (j['prep'] is Map)
          for (final e in (j['prep'] as Map).entries)
            if (e.key is String && e.value is num) e.key as String: (e.value as num).toDouble().clamp(0.0, 1.0),
      },
      pictures: {
        if (j['pics'] is Map)
          for (final e in (j['pics'] as Map).entries)
            if (e.key is String && e.value is String) e.key as String: e.value as String,
      },
    );
  }
}

/// Starting a mix by itself at a time of day.
class AmbienceSchedule {
  const AmbienceSchedule({this.enabled = false, this.hour = 20, this.minute = 0, this.mixId = 'sleep', this.timerMinutes = 60});

  final bool enabled;
  final int hour;
  final int minute;
  final String mixId;

  /// The sleep timer it starts with; null plays until stopped.
  final int? timerMinutes;

  AmbienceSchedule copyWith({bool? enabled, int? hour, int? minute, String? mixId}) => AmbienceSchedule(
      enabled: enabled ?? this.enabled,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
      mixId: mixId ?? this.mixId,
      timerMinutes: timerMinutes);

  AmbienceSchedule withTimer(int? minutes) =>
      AmbienceSchedule(enabled: enabled, hour: hour, minute: minute, mixId: mixId, timerMinutes: minutes);

  Map<String, dynamic> toJson() =>
      {'on': enabled, 'hour': hour, 'minute': minute, 'mix': mixId, if (timerMinutes != null) 'timer': timerMinutes};

  static AmbienceSchedule fromJson(Object? j) {
    if (j is! Map) return const AmbienceSchedule();
    int part(String key, int otherwise, int max) => j[key] is num ? (j[key] as num).toInt().clamp(0, max) : otherwise;
    return AmbienceSchedule(
      enabled: j['on'] == true,
      hour: part('hour', 20, 23),
      minute: part('minute', 0, 59),
      mixId: j['mix'] is String ? j['mix'] as String : 'sleep',
      timerMinutes: j['timer'] is num ? (j['timer'] as num).toInt().clamp(1, 720) : null,
    );
  }
}

/// A picture ready to send: a small JPEG and how many times as wide as high the banner is.
typedef AmbienceSentPicture = ({Uint8List bytes, double aspect});

/// What can give a controller the playing phone's own pictures.
abstract interface class AmbiencePictureSource {
  Future<AmbienceSentPicture?> picture(String key);
}

/// What the Ambience screen can do, on the playing phone or from the other one. Listen to it to hear of
/// changes.
abstract class AmbienceControls implements Listenable {
  AmbienceState get state;

  /// Reads the state as it is now.
  Future<void> refresh();

  /// Switches a sound on (and plays) or off.
  Future<void> setActive(String soundId, bool on);
  Future<void> setVolume(String soundId, double volume);
  Future<void> setMaster(double volume);

  /// Plays or pauses the player's song, under the sounds.
  Future<void> toggleMusic();
  Future<void> setMusicVolume(double volume);
  Future<void> play();
  Future<void> pause();

  /// Stops everything. What was switched on stays chosen for the next [play].
  Future<void> stop();

  /// The sleep timer; null for none.
  Future<void> setTimer(int? minutes);

  /// Plays a mix. Gives the names of its sounds that have no audio yet.
  Future<List<String>> startMix(String mixId);

  /// Saves the switched-on sounds under [name] (an own mix of that name is replaced).
  Future<void> saveMix(String name);
  Future<void> deleteMix(String mixId);

  /// The loudest anything may be, 0 to 1.
  Future<void> setMaxVolume(double volume);

  /// Starting a mix by itself at a time of day.
  Future<void> setSchedule(AmbienceSchedule schedule);

  /// The tone the journeys are made with (binaural or isochronic).
  Future<void> setJourneyTone(JourneyTone tone);

  /// The steady tone of a Solfeggio journey (one of [journeyHzChoices]).
  Future<void> setJourneyFrequency(double hz);

  /// Journeys are made as they play (true) or made once and kept (false).
  Future<void> setJourneyLive(bool live);

  /// Puts another sound (null: none; [journeyMusicId]: the song in the player) under a journey that comes with the app.
  Future<void> setJourneyUnderneath(String journeyId, String? soundId);

  /// Gives a journey that comes with the app its usual sound underneath again.
  Future<void> resetJourneyUnderneath(String journeyId);

  /// Plays a squeezed version of [journey] (about 90 seconds), made as it plays and not kept, to try it. Another preview or
  /// journey playing is stopped first.
  Future<void> previewJourney(Journey journey);
  Future<void> stopPreview();

  /// Plays a squeezed version of an imported session (about 90 seconds) to try it.
  Future<void> previewSbg(String sessionId);

  /// Keeps a journey of the owner's (a new one, or one changed: it has the same id).
  Future<void> saveJourney(Journey journey);
  Future<void> deleteJourney(String journeyId);
}

/// The timer choices, in minutes.
const ambienceTimers = [15, 30, 45, 60, 120];

/// The sounds that come with a place for a file, and the noises the app makes itself. Ids never change:
/// files and mixes are kept by them.
const ambienceCatalog = [
  AmbienceSound(id: 'rain', name: 'Morning Rain', category: 'Rain'),
  AmbienceSound(id: 'umbrella', name: 'Umbrella', category: 'Rain'),
  AmbienceSound(id: 'thunder', name: 'Thunder', category: 'Rain'),
  AmbienceSound(id: 'light-rain', name: 'Light Rain', category: 'Rain'),
  AmbienceSound(id: 'heavy-rain', name: 'Heavy Rain', category: 'Rain'),
  AmbienceSound(id: 'distant-thunder', name: 'Distant Thunder', category: 'Rain'),
  AmbienceSound(id: 'tent', name: 'Tent', category: 'Rain'),
  AmbienceSound(id: 'window', name: 'Window', category: 'Rain'),
  AmbienceSound(id: 'roof', name: 'Roof', category: 'Rain'),
  AmbienceSound(id: 'urban-rain', name: 'Urban Rain', category: 'Rain'),
  AmbienceSound(id: 'rain-on-leaves', name: 'Rain on Leaves', category: 'Rain'),
  AmbienceSound(id: 'rainforest', name: 'Rainforest', category: 'Rain'),
  AmbienceSound(id: 'calm-waves', name: 'Calm Waves', category: 'Ocean'),
  AmbienceSound(id: 'ocean', name: 'Waves', category: 'Ocean'),
  AmbienceSound(id: 'seagulls', name: 'Seagulls', category: 'Ocean'),
  AmbienceSound(id: 'scuba-diver', name: 'Scuba Diver', category: 'Ocean'),
  AmbienceSound(id: 'dolphins', name: 'Dolphins', category: 'Ocean'),
  AmbienceSound(id: 'sailboat', name: 'Sailboat', category: 'Ocean'),
  AmbienceSound(id: 'whale', name: 'Whale', category: 'Ocean'),
  AmbienceSound(id: 'foghorn', name: 'Foghorn', category: 'Ocean'),
  AmbienceSound(id: 'harbor', name: 'Harbor', category: 'Ocean'),
  AmbienceSound(id: 'rough-ocean', name: 'Rough Ocean', category: 'Ocean'),
  AmbienceSound(id: 'ferry', name: 'Ferry', category: 'Ocean'),
  AmbienceSound(id: 'ship-cabin', name: 'Ship Cabin', category: 'Ocean'),
  AmbienceSound(id: 'river', name: 'River', category: 'Water'),
  AmbienceSound(id: 'stream', name: 'Brook', category: 'Water'),
  AmbienceSound(id: 'creek', name: 'Creek', category: 'Water'),
  AmbienceSound(id: 'waterfall', name: 'Waterfall', category: 'Water'),
  AmbienceSound(id: 'water-drops', name: 'Water Drops', category: 'Water'),
  AmbienceSound(id: 'canoe', name: 'Canoe', category: 'Water'),
  AmbienceSound(id: 'snowmelt', name: 'Snowmelt', category: 'Water'),
  AmbienceSound(id: 'snow', name: 'Snow', category: 'Water'),
  AmbienceSound(id: 'frozen-stream', name: 'Frozen Stream', category: 'Water'),
  AmbienceSound(id: 'wind', name: 'Light Wind', category: 'Wind and Fire'),
  AmbienceSound(id: 'strong-wind', name: 'Strong Wind', category: 'Wind and Fire'),
  AmbienceSound(id: 'mountain', name: 'Mountain', category: 'Wind and Fire'),
  AmbienceSound(id: 'under-the-door', name: 'Under the Door', category: 'Wind and Fire'),
  AmbienceSound(id: 'trees', name: 'Trees', category: 'Wind and Fire'),
  AmbienceSound(id: 'bamboo', name: 'Bamboo', category: 'Wind and Fire'),
  AmbienceSound(id: 'flag', name: 'Flag', category: 'Wind and Fire'),
  AmbienceSound(id: 'dunes', name: 'Dunes', category: 'Wind and Fire'),
  AmbienceSound(id: 'desert', name: 'Desert', category: 'Wind and Fire'),
  AmbienceSound(id: 'oil-stove', name: 'Oil Stove', category: 'Wind and Fire'),
  AmbienceSound(id: 'campfire', name: 'Campfire', category: 'Wind and Fire'),
  AmbienceSound(id: 'fireplace', name: 'Fireplace', category: 'Wind and Fire'),
  AmbienceSound(id: 'crickets', name: 'Crickets', category: 'Night'),
  AmbienceSound(id: 'grasshoppers', name: 'Grasshoppers', category: 'Night'),
  AmbienceSound(id: 'owls', name: 'Owls', category: 'Night'),
  AmbienceSound(id: 'wolves', name: 'Wolves', category: 'Night'),
  AmbienceSound(id: 'loon', name: 'Loon', category: 'Night'),
  AmbienceSound(id: 'frogs', name: 'Frogs', category: 'Night'),
  AmbienceSound(id: 'coyote', name: 'Coyote', category: 'Night'),
  AmbienceSound(id: 'coqui-frog', name: 'Coqui Frog', category: 'Night'),
  AmbienceSound(id: 'whippoorwill', name: 'Whippoorwill', category: 'Night'),
  AmbienceSound(id: 'night-forest', name: 'Night Forest', category: 'Night'),
  AmbienceSound(id: 'train-cabin', name: 'Train Cabin', category: 'Night'),
  AmbienceSound(id: 'jungle', name: 'Jungle', category: 'Night'),
  AmbienceSound(id: 'birds', name: 'Birds', category: 'Countryside'),
  AmbienceSound(id: 'blackbirds', name: 'Blackbirds', category: 'Countryside'),
  AmbienceSound(id: 'nightingale', name: 'Nightingale', category: 'Countryside'),
  AmbienceSound(id: 'swallows', name: 'Swallows', category: 'Countryside'),
  AmbienceSound(id: 'turtledove', name: 'Turtledove', category: 'Countryside'),
  AmbienceSound(id: 'eagle', name: 'Eagle', category: 'Countryside'),
  AmbienceSound(id: 'crows', name: 'Crows', category: 'Countryside'),
  AmbienceSound(id: 'farm', name: 'Farm', category: 'Countryside'),
  AmbienceSound(id: 'cowbells', name: 'Cowbells', category: 'Countryside'),
  AmbienceSound(id: 'sheep', name: 'Sheep', category: 'Countryside'),
  AmbienceSound(id: 'horse', name: 'Horse', category: 'Countryside'),
  AmbienceSound(id: 'ducks', name: 'Ducks', category: 'Countryside'),
  AmbienceSound(id: 'cicadas', name: 'Cicadas', category: 'Countryside'),
  AmbienceSound(id: 'train-horn', name: 'Train Horn', category: 'Countryside'),
  AmbienceSound(id: 'cow', name: 'Cow', category: 'Countryside'),
  AmbienceSound(id: 'musician', name: 'Musician', category: 'City'),
  AmbienceSound(id: 'coffee-shop', name: 'Coffee Shop', category: 'City'),
  AmbienceSound(id: 'fountain', name: 'Fountain', category: 'City'),
  AmbienceSound(id: 'children', name: 'Children', category: 'City'),
  AmbienceSound(id: 'traffic', name: 'Traffic', category: 'City'),
  AmbienceSound(id: 'subway', name: 'Subway', category: 'City'),
  AmbienceSound(id: 'road-work', name: 'Road Work', category: 'City'),
  AmbienceSound(id: 'train-station', name: 'Train Station', category: 'City'),
  AmbienceSound(id: 'market', name: 'Market', category: 'City'),
  AmbienceSound(id: 'fan', name: 'Fan', category: 'Home'),
  AmbienceSound(id: 'air-conditioner', name: 'Air Conditioner', category: 'Home'),
  AmbienceSound(id: 'hairdryer', name: 'Hairdryer', category: 'Home'),
  AmbienceSound(id: 'vacuum-cleaner', name: 'Vacuum Cleaner', category: 'Home'),
  AmbienceSound(id: 'cat-purring', name: 'Cat Purring', category: 'Home'),
  AmbienceSound(id: 'shower', name: 'Shower', category: 'Home'),
  AmbienceSound(id: 'washing-machine', name: 'Washing Machine', category: 'Home'),
  AmbienceSound(id: 'jacuzzi', name: 'Jacuzzi', category: 'Home'),
  AmbienceSound(id: 'fridge', name: 'Fridge', category: 'Home'),
  AmbienceSound(id: 'grandfather-clock', name: 'Grandfather Clock', category: 'Home'),
  AmbienceSound(id: 'gas-stove', name: 'Gas Stove', category: 'Home'),
  AmbienceSound(id: 'heater', name: 'Heater', category: 'Home'),
  AmbienceSound(id: 'aquarium', name: 'Aquarium', category: 'Home'),
  AmbienceSound(id: 'coffee-pot', name: 'Coffee Pot', category: 'Home'),
  AmbienceSound(id: 'pocket-watch', name: 'Pocket Watch', category: 'Home'),
  AmbienceSound(id: 'koi-pond', name: 'Koi Pond', category: 'Zen Garden'),
  AmbienceSound(id: 'tsukubai', name: 'Tsukubai', category: 'Zen Garden'),
  AmbienceSound(id: 'water-flow', name: 'Water Flow', category: 'Zen Garden'),
  AmbienceSound(id: 'broom', name: 'Broom', category: 'Zen Garden'),
  AmbienceSound(id: 'rake', name: 'Rake', category: 'Zen Garden'),
  AmbienceSound(id: 'shishi-odoshi', name: 'Shishi Odoshi', category: 'Zen Garden'),
  AmbienceSound(id: 'tea-ceremony', name: 'Tea Ceremony', category: 'Zen Garden'),
  AmbienceSound(id: 'white-noise', name: 'White Noise', category: 'Noise', available: true),
  AmbienceSound(id: 'pink-noise', name: 'Pink Noise', category: 'Noise', available: true),
  AmbienceSound(id: 'brown-noise', name: 'Brown Noise', category: 'Noise', available: true),
  AmbienceSound(id: 'green-noise', name: 'Green Noise', category: 'Noise', available: true),
  AmbienceSound(id: 'blue-noise', name: 'Blue Noise', category: 'Noise', available: true),
  AmbienceSound(id: 'gray-noise', name: 'Gray Noise', category: 'Noise', available: true),
  AmbienceSound(id: 'beat-deep-sleep', name: 'Deep Sleep', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'beat-sleep', name: 'Sleep', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'beat-relaxation', name: 'Relaxation', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'beat-calm', name: 'Calm', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'beat-meditation', name: 'Meditation', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'beat-intuition', name: 'Intuition', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'beat-creativity', name: 'Creativity', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'beat-focus', name: 'Focus', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'beat-alert', name: 'Alert', category: ambienceBeatCategory, available: true),
  AmbienceSound(id: 'solfeggio-174', name: 'Grounding', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'solfeggio-285', name: 'Renewal', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'solfeggio-396', name: 'Release', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'solfeggio-417', name: 'Change', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'solfeggio-528', name: 'Balance', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'solfeggio-639', name: 'Connection', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'solfeggio-741', name: 'Expression', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'solfeggio-852', name: 'Intuition', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'solfeggio-963', name: 'Unity', category: ambienceSolfeggioCategory, available: true),
  AmbienceSound(id: 'iso-deep-sleep', name: 'Deep Sleep', category: ambienceIsochronicCategory, available: true),
  AmbienceSound(id: 'iso-sleep', name: 'Sleep', category: ambienceIsochronicCategory, available: true),
  AmbienceSound(id: 'iso-relax', name: 'Relax', category: ambienceIsochronicCategory, available: true),
  AmbienceSound(id: 'iso-focus', name: 'Focus', category: ambienceIsochronicCategory, available: true),
  AmbienceSound(id: 'iso-high-focus', name: 'High Focus', category: ambienceIsochronicCategory, available: true),
  AmbienceSound(id: 'journey-build', name: 'Build', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-deep-dive', name: 'Deep Dive', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-quick-spark', name: 'Quick Spark', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-wind-down', name: 'Wind Down', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-sleep', name: 'Sleep', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-deep-rest', name: 'Deep rest', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-calm', name: 'Calm', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-relax', name: 'Relax', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-meditate', name: 'Meditate', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-warm', name: 'Warm', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-creative', name: 'Creative', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-uplift', name: 'Uplift', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-focus', name: 'Focus', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-bright', name: 'Bright', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'journey-feel-energise', name: 'Energise', category: ambienceJourneyCategory, available: true, once: true),
  AmbienceSound(id: 'piano', name: 'Piano', category: 'Relaxing Music'),
  AmbienceSound(id: 'guitar', name: 'Guitar', category: 'Relaxing Music'),
  AmbienceSound(id: 'violin', name: 'Violin', category: 'Relaxing Music'),
  AmbienceSound(id: 'harp', name: 'Harp', category: 'Relaxing Music'),
  AmbienceSound(id: 'flute', name: 'Flute', category: 'Relaxing Music'),
  AmbienceSound(id: 'sax', name: 'Sax', category: 'Relaxing Music'),
  AmbienceSound(id: 'native-flute', name: 'Native Flute', category: 'Relaxing Music'),
  AmbienceSound(id: 'quiet-time', name: 'Quiet Time', category: 'Relaxing Music'),
  AmbienceSound(id: 'tranquility', name: 'Tranquility', category: 'Relaxing Music'),
  AmbienceSound(id: 'dreamy', name: 'Dreamy', category: 'Relaxing Music'),
  AmbienceSound(id: 'serenity', name: 'Serenity', category: 'Relaxing Music'),
  AmbienceSound(id: 'miracle-tone', name: 'Miracle Tone', category: 'Relaxing Music'),
  AmbienceSound(id: 'bowls', name: 'Bowls', category: 'Traditional'),
  AmbienceSound(id: 'gong', name: 'Gong', category: 'Traditional'),
  AmbienceSound(id: 'bells', name: 'Bells', category: 'Traditional'),
  AmbienceSound(id: 'om', name: 'Om', category: 'Traditional'),
  AmbienceSound(id: 'traditional-flute', name: 'Flute', category: 'Traditional'),
  AmbienceSound(id: 'didgeridoo', name: 'Didgeridoo', category: 'Traditional'),
  AmbienceSound(id: 'chimes', name: 'Chimes', category: 'Traditional'),
  AmbienceSound(id: 'guzheng', name: 'Guzheng', category: 'Traditional'),
  AmbienceSound(id: 'temple', name: 'Temple', category: 'Traditional'),
  AmbienceSound(id: 'sitar', name: 'Sitar', category: 'Traditional'),
  AmbienceSound(id: 'taiko', name: 'Taiko', category: 'Traditional'),
  AmbienceSound(id: 'shamisen', name: 'Shamisen', category: 'Traditional'),
  AmbienceSound(id: 'chalks', name: 'Chalks', category: 'ASMR'),
  AmbienceSound(id: 'paint-brush', name: 'Paint Brush', category: 'ASMR'),
  AmbienceSound(id: 'pencil', name: 'Pencil', category: 'ASMR'),
  AmbienceSound(id: 'brushing-hair', name: 'Brushing Hair', category: 'ASMR'),
  AmbienceSound(id: 'washing-hair', name: 'Washing Hair', category: 'ASMR'),
  AmbienceSound(id: 'voice', name: 'Voice', category: 'ASMR'),
  AmbienceSound(id: 'book', name: 'Book', category: 'ASMR'),
  AmbienceSound(id: 'slime', name: 'Slime', category: 'ASMR'),
  AmbienceSound(id: 'scrubbing', name: 'Scrubbing', category: 'ASMR'),
  AmbienceSound(id: 'steps-in-the-snow', name: 'Steps in the Snow', category: 'ASMR'),
  AmbienceSound(id: 'cycling-on-gravel', name: 'Cycling on Gravel', category: 'ASMR'),
  AmbienceSound(id: 'boiling-water', name: 'Boiling Water', category: 'ASMR'),
];

/// Other names a sound's file may have (what the sound was called before, or the obvious word).
const ambienceAliases = <String, List<String>>{
  'rain': ['Rain'],
  'ocean': ['Ocean Waves'],
  'stream': ['Stream'],
  'wind': ['Wind'],
};

/// The category of sounds the owner names themselves.
const ambienceOwnCategory = 'My sounds';

/// The category of the owner's whole soundscapes (a place with its sounds already in it).
const ambienceEnvironmentCategory = 'Environment';

/// Whether a sound was made by the owner (so it can be deleted altogether).
bool isOwnAmbienceSound(AmbienceSound s) => s.own;

const ambiencePresets = [
  AmbienceMix(
      id: 'rainy-night',
      name: 'Rainy Night',
      about: 'Steady rain with thunder far off.',
      builtIn: true,
      layers: {'rain': 0.6, 'distant-thunder': 0.25}),
  AmbienceMix(
      id: 'campfire',
      name: 'Campfire',
      about: 'A crackling fire in a light breeze.',
      builtIn: true,
      layers: {'campfire': 0.7, 'wind': 0.3}),
  AmbienceMix(
      id: 'ocean-calm',
      name: 'Ocean Calm',
      about: 'Rolling waves and a few birds.',
      builtIn: true,
      layers: {'ocean': 0.7, 'birds': 0.2}),
  AmbienceMix(
      id: 'forest-morning',
      name: 'Forest Morning',
      about: 'Birdsong beside a small brook.',
      builtIn: true,
      layers: {'birds': 0.5, 'stream': 0.3}),
  AmbienceMix(
      id: 'study-focus',
      name: 'Study Focus',
      about: 'Soft noise and light rain to cover distractions.',
      builtIn: true,
      layers: {'white-noise': 0.5, 'light-rain': 0.3}),
  AmbienceMix(
      id: 'sleep',
      name: 'Sleep',
      about: 'A steady hush of noise and rain.',
      builtIn: true,
      layers: {'white-noise': 0.45, 'rain': 0.35}),
  AmbienceMix(
      id: 'baby-sleep',
      name: 'Baby Sleep',
      about: 'Deep, gentle noise with quiet rain.',
      builtIn: true,
      layers: {'brown-noise': 0.35, 'rain': 0.25}),
  AmbienceMix(
      id: 'rainy-sleep',
      name: 'Rainy Sleep',
      about: 'A rainy night full of crickets, owls and frogs.',
      builtIn: true,
      layers: {'rain': 0.4, 'thunder': 0.2, 'crickets': 0.25, 'owls': 0.15, 'frogs': 0.15}),
  AmbienceMix(
      id: 'rain-on-roof',
      name: 'Rain on the Roof',
      about: 'Drops on the roof above you.',
      builtIn: true,
      layers: {'roof': 0.6, 'light-rain': 0.3}),
  AmbienceMix(
      id: 'window-rain',
      name: 'Rain at the Window',
      about: 'Watching a storm from indoors.',
      builtIn: true,
      layers: {'window': 0.55, 'distant-thunder': 0.2}),
  AmbienceMix(
      id: 'rain-in-tent',
      name: 'Night in the Tent',
      about: 'Rain on canvas, with the night outside.',
      builtIn: true,
      layers: {'tent': 0.55, 'crickets': 0.3, 'owls': 0.2}),
  AmbienceMix(
      id: 'summer-night',
      name: 'Summer Night',
      about: 'Crickets, frogs and owls after dark.',
      builtIn: true,
      layers: {'crickets': 0.5, 'frogs': 0.35, 'owls': 0.25}),
  AmbienceMix(
      id: 'night-forest-walk',
      name: 'Night Forest',
      about: 'A dark forest with owls and a brook.',
      builtIn: true,
      layers: {'night-forest': 0.55, 'owls': 0.3, 'stream': 0.25}),
  AmbienceMix(
      id: 'cozy-cabin',
      name: 'Cozy Cabin',
      about: 'By the fire while it pours outside.',
      builtIn: true,
      layers: {'fireplace': 0.55, 'rain': 0.35, 'distant-thunder': 0.2}),
  AmbienceMix(
      id: 'beach-day',
      name: 'Beach Day',
      about: 'Waves, gulls and a sea breeze.',
      builtIn: true,
      layers: {'ocean': 0.6, 'seagulls': 0.25, 'wind': 0.2}),
  AmbienceMix(
      id: 'deep-sea',
      name: 'Deep Sea',
      about: 'Slow water and whale song.',
      builtIn: true,
      layers: {'calm-waves': 0.6, 'whale': 0.35}),
  AmbienceMix(
      id: 'mountain-stream',
      name: 'Mountain Stream',
      about: 'A brook in the hills, with birds and wind.',
      builtIn: true,
      layers: {'stream': 0.6, 'birds': 0.3, 'wind': 0.2}),
  AmbienceMix(
      id: 'waterfall-rest',
      name: 'Waterfall',
      about: 'Falling water and birds to rest by.',
      builtIn: true,
      layers: {'waterfall': 0.55, 'birds': 0.25}),
  AmbienceMix(
      id: 'rainforest-walk',
      name: 'Rainforest Walk',
      about: 'Wet leaves, falling water and birds.',
      builtIn: true,
      layers: {'rainforest': 0.5, 'waterfall': 0.25, 'birds': 0.3}),
  AmbienceMix(
      id: 'farm-morning',
      name: 'Farm Morning',
      about: 'The farm waking up.',
      builtIn: true,
      layers: {'birds': 0.45, 'cow': 0.2, 'sheep': 0.2, 'ducks': 0.2}),
  AmbienceMix(
      id: 'zen-garden',
      name: 'Zen Garden',
      about: 'Water, chimes and birds in a still garden.',
      builtIn: true,
      layers: {'water-flow': 0.5, 'koi-pond': 0.35, 'chimes': 0.2, 'birds': 0.2}),
  AmbienceMix(
      id: 'cat-nap',
      name: 'Cat Nap',
      about: 'A purring cat beside a fan.',
      builtIn: true,
      layers: {'cat-purring': 0.5, 'fan': 0.3}),
  AmbienceMix(
      id: 'fan-night',
      name: 'Fan Night',
      about: 'A bedroom fan with deep noise under it.',
      builtIn: true,
      layers: {'fan': 0.55, 'brown-noise': 0.25}),
  AmbienceMix(
      id: 'train-ride',
      name: 'Train Ride',
      about: 'The sway of a train on a drizzly day.',
      builtIn: true,
      layers: {'train-cabin': 0.55, 'light-rain': 0.25}),
  AmbienceMix(
      id: 'car-ride-home',
      name: 'Sea and Rain',
      about: 'Waves under a light rain.',
      builtIn: true,
      layers: {'ocean': 0.45, 'light-rain': 0.35}),
  AmbienceMix(
      id: 'soft-music',
      name: 'Lullaby',
      about: 'Harp over a warm, low hush.',
      builtIn: true,
      layers: {'harp': 0.4, 'brown-noise': 0.2}),
  AmbienceMix(
      id: 'coffee-focus',
      name: 'Coffee Shop',
      about: 'Café chatter with rain at the door.',
      builtIn: true,
      layers: {'coffee-shop': 0.45, 'rain': 0.3}),
  AmbienceMix(
      id: 'deep-focus',
      name: 'Deep Focus',
      about: 'Low noise for long stretches of work.',
      builtIn: true,
      layers: {'brown-noise': 0.45, 'green-noise': 0.2}),
  AmbienceMix(
      id: 'calm-noise',
      name: 'Calm Noise',
      about: 'Soft noises only; works with nothing added.',
      builtIn: true,
      layers: {'pink-noise': 0.4, 'green-noise': 0.3}),
  AmbienceMix(
      id: 'waterfall-noise',
      name: 'Rushing Air',
      about: 'Bright, even noise that masks voices.',
      builtIn: true,
      layers: {'white-noise': 0.2, 'pink-noise': 0.4}),
  AmbienceMix(
      id: 'warm-blanket',
      name: 'Warm Blanket',
      about: 'The lowest, softest noise, for falling asleep.',
      builtIn: true,
      layers: {'brown-noise': 0.5, 'pink-noise': 0.15}),
  AmbienceMix(
      id: 'open-office',
      name: 'Quiet Please',
      about: 'Covers talk in a busy room.',
      builtIn: true,
      layers: {'gray-noise': 0.35, 'brown-noise': 0.25}),
  AmbienceMix(
      id: 'delta-night',
      name: 'Deep Rest Tones',
      about: 'A slow beat over deep noise. Use headphones.',
      builtIn: true,
      layers: {'beat-deep-sleep': 0.35, 'brown-noise': 0.2}),
  AmbienceMix(
      id: 'unwind-tones',
      name: 'Unwind Tones',
      about: 'A relaxing beat with soft noise. Use headphones.',
      builtIn: true,
      layers: {'beat-relaxation': 0.35, 'pink-noise': 0.2}),
  AmbienceMix(
      id: 'focus-tones',
      name: 'Focus Tones',
      about: 'A focus beat over low noise. Use headphones.',
      builtIn: true,
      layers: {'beat-focus': 0.3, 'brown-noise': 0.25}),
  AmbienceMix(
      id: 'still-mind',
      name: 'Still Mind',
      about: 'A meditation beat with a soft hush. Use headphones.',
      builtIn: true,
      layers: {'beat-meditation': 0.35, 'pink-noise': 0.15}),
  AmbienceMix(
      id: 'balance-528',
      name: 'Balance',
      about: 'The 528 Hz tone over a quiet hush.',
      builtIn: true,
      layers: {'solfeggio-528': 0.25, 'pink-noise': 0.2}),
  AmbienceMix(
      id: 'steady-pulse',
      name: 'Steady Pulse',
      about: 'A pulsing focus tone with low noise; no headphones needed.',
      builtIn: true,
      layers: {'iso-focus': 0.25, 'brown-noise': 0.25}),
  AmbienceMix(
      id: 'tropical-storm',
      name: 'Tropical Storm',
      about: 'Heavy rain, strong wind and thunder.',
      builtIn: true,
      layers: {'heavy-rain': 0.55, 'strong-wind': 0.3, 'thunder': 0.3}),
  AmbienceMix(
      id: 'leaf-shower',
      name: 'Garden Shower',
      about: 'Rain on leaves with birds coming out.',
      builtIn: true,
      layers: {'rain-on-leaves': 0.55, 'birds': 0.2}),
  AmbienceMix(
      id: 'city-rain',
      name: 'City in the Rain',
      about: 'Wet streets and traffic passing below.',
      builtIn: true,
      layers: {'urban-rain': 0.55, 'traffic': 0.15}),
  AmbienceMix(
      id: 'under-umbrella',
      name: 'Walk in the Rain',
      about: 'Drops on your umbrella.',
      builtIn: true,
      layers: {'umbrella': 0.55, 'light-rain': 0.3}),
  AmbienceMix(
      id: 'harbor-fog',
      name: 'Foggy Harbor',
      about: 'Boats, gulls and a distant foghorn.',
      builtIn: true,
      layers: {'harbor': 0.5, 'foghorn': 0.15, 'seagulls': 0.2}),
  AmbienceMix(
      id: 'at-sea',
      name: 'Night at Sea',
      about: 'Below deck while the waves roll.',
      builtIn: true,
      layers: {'ship-cabin': 0.45, 'rough-ocean': 0.35}),
  AmbienceMix(
      id: 'under-sail',
      name: 'Under Sail',
      about: 'A sailboat, open water and wind.',
      builtIn: true,
      layers: {'sailboat': 0.5, 'calm-waves': 0.35, 'wind': 0.2}),
  AmbienceMix(
      id: 'dolphin-bay',
      name: 'Dolphin Bay',
      about: 'Gentle waves and dolphins.',
      builtIn: true,
      layers: {'calm-waves': 0.55, 'dolphins': 0.25}),
  AmbienceMix(
      id: 'canoe-trip',
      name: 'Canoe Trip',
      about: 'Paddling downriver, with a loon calling.',
      builtIn: true,
      layers: {'canoe': 0.45, 'river': 0.35, 'loon': 0.2}),
  AmbienceMix(
      id: 'spring-thaw',
      name: 'Spring Thaw',
      about: 'Snow melting into the creek.',
      builtIn: true,
      layers: {'snowmelt': 0.45, 'creek': 0.35, 'birds': 0.2}),
  AmbienceMix(
      id: 'winter-cabin',
      name: 'Winter Night',
      about: 'A stove indoors, snow and wind outside.',
      builtIn: true,
      layers: {'oil-stove': 0.45, 'snow': 0.3, 'under-the-door': 0.2}),
  AmbienceMix(
      id: 'snow-walk',
      name: 'Snow Walk',
      about: 'Steps in fresh snow by a frozen stream.',
      builtIn: true,
      layers: {'steps-in-the-snow': 0.45, 'frozen-stream': 0.3, 'wind': 0.2}),
  AmbienceMix(
      id: 'mountain-top',
      name: 'Mountain Top',
      about: 'High wind and an eagle.',
      builtIn: true,
      layers: {'mountain': 0.55, 'eagle': 0.15}),
  AmbienceMix(
      id: 'desert-night',
      name: 'Desert Night',
      about: 'Wind over the dunes and a far coyote.',
      builtIn: true,
      layers: {'desert': 0.45, 'dunes': 0.3, 'coyote': 0.15}),
  AmbienceMix(
      id: 'bamboo-grove',
      name: 'Bamboo Grove',
      about: 'Bamboo in the breeze by trickling water.',
      builtIn: true,
      layers: {'bamboo': 0.5, 'water-flow': 0.3}),
  AmbienceMix(
      id: 'lake-dusk',
      name: 'Lake at Dusk',
      about: 'Loons and frogs as the light goes.',
      builtIn: true,
      layers: {'loon': 0.3, 'frogs': 0.35, 'crickets': 0.3}),
  AmbienceMix(
      id: 'wild-north',
      name: 'Wolf Country',
      about: 'Wolves, wind and a campfire.',
      builtIn: true,
      layers: {'campfire': 0.45, 'wolves': 0.2, 'wind': 0.25}),
  AmbienceMix(
      id: 'island-night',
      name: 'Island Night',
      about: 'Coqui frogs and the sea.',
      builtIn: true,
      layers: {'coqui-frog': 0.4, 'calm-waves': 0.35}),
  AmbienceMix(
      id: 'jungle-camp',
      name: 'Jungle Camp',
      about: 'The jungle around your fire.',
      builtIn: true,
      layers: {'jungle': 0.5, 'campfire': 0.35}),
  AmbienceMix(
      id: 'songbirds',
      name: 'Songbirds',
      about: 'Blackbirds, swallows and a nightingale.',
      builtIn: true,
      layers: {'blackbirds': 0.35, 'swallows': 0.25, 'nightingale': 0.3}),
  AmbienceMix(
      id: 'alpine-meadow',
      name: 'Alpine Meadow',
      about: 'Cowbells, a brook and birds.',
      builtIn: true,
      layers: {'cowbells': 0.25, 'stream': 0.4, 'birds': 0.3}),
  AmbienceMix(
      id: 'summer-afternoon',
      name: 'Summer Afternoon',
      about: 'Cicadas and leaves in the heat.',
      builtIn: true,
      layers: {'cicadas': 0.35, 'trees': 0.35, 'turtledove': 0.2}),
  AmbienceMix(
      id: 'old-town',
      name: 'Town Square',
      about: 'A fountain, a street musician and the market.',
      builtIn: true,
      layers: {'fountain': 0.45, 'musician': 0.25, 'market': 0.25}),
  AmbienceMix(
      id: 'commute',
      name: 'Commute',
      about: 'The station and the subway.',
      builtIn: true,
      layers: {'subway': 0.45, 'train-station': 0.3}),
  AmbienceMix(
      id: 'home-evening',
      name: 'Quiet Evening',
      about: 'A ticking clock, the fire and a purring cat.',
      builtIn: true,
      layers: {'grandfather-clock': 0.25, 'fireplace': 0.45, 'cat-purring': 0.3}),
  AmbienceMix(
      id: 'kitchen',
      name: 'Kitchen Morning',
      about: 'Coffee brewing and birds outside.',
      builtIn: true,
      layers: {'coffee-pot': 0.4, 'birds': 0.25}),
  AmbienceMix(
      id: 'spa',
      name: 'Spa',
      about: 'Bubbling water and soft bowls.',
      builtIn: true,
      layers: {'jacuzzi': 0.35, 'bowls': 0.3, 'water-drops': 0.2}),
  AmbienceMix(
      id: 'aquarium-room',
      name: 'Aquarium Room',
      about: 'A bubbling tank and gentle piano.',
      builtIn: true,
      layers: {'aquarium': 0.45, 'piano': 0.25}),
  AmbienceMix(
      id: 'tea-house',
      name: 'Tea House',
      about: 'Tea, a bamboo spout and a koto-like zither.',
      builtIn: true,
      layers: {'tea-ceremony': 0.35, 'shishi-odoshi': 0.2, 'guzheng': 0.3}),
  AmbienceMix(
      id: 'raked-garden',
      name: 'Garden Work',
      about: 'Slow raking and sweeping by water.',
      builtIn: true,
      layers: {'rake': 0.3, 'broom': 0.2, 'tsukubai': 0.4}),
  AmbienceMix(
      id: 'temple-morning',
      name: 'Temple Morning',
      about: 'Temple air, bells and chanting.',
      builtIn: true,
      layers: {'temple': 0.4, 'bells': 0.2, 'om': 0.25}),
  AmbienceMix(
      id: 'meditation',
      name: 'Meditation',
      about: 'Bowls and a soft gong.',
      builtIn: true,
      layers: {'bowls': 0.45, 'gong': 0.15, 'om': 0.2}),
  AmbienceMix(
      id: 'desert-didge',
      name: 'Outback',
      about: 'Didgeridoo under a windy sky.',
      builtIn: true,
      layers: {'didgeridoo': 0.35, 'wind': 0.3}),
  AmbienceMix(
      id: 'rainy-piano',
      name: 'Rainy Piano',
      about: 'Piano with rain at the window.',
      builtIn: true,
      layers: {'piano': 0.45, 'window': 0.35}),
  AmbienceMix(
      id: 'fireside-guitar',
      name: 'Fireside Guitar',
      about: 'Guitar by the campfire.',
      builtIn: true,
      layers: {'guitar': 0.45, 'campfire': 0.35, 'crickets': 0.2}),
  AmbienceMix(
      id: 'forest-flute',
      name: 'Forest Flute',
      about: 'A native flute among the trees.',
      builtIn: true,
      layers: {'native-flute': 0.4, 'trees': 0.3, 'birds': 0.2}),
  AmbienceMix(
      id: 'art-room',
      name: 'Art Room',
      about: 'Pencil and brush strokes, close up.',
      builtIn: true,
      layers: {'pencil': 0.4, 'paint-brush': 0.35}),
  AmbienceMix(
      id: 'library',
      name: 'Reading Corner',
      about: 'Turning pages and a quiet clock.',
      builtIn: true,
      layers: {'book': 0.4, 'pocket-watch': 0.2, 'light-rain': 0.25}),
];
