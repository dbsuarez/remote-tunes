import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../core/protocol/protocol.dart';
import '../controller/controller_client.dart';
import 'ambience_banner.dart';
import 'ambience_journey.dart';
import 'ambience_models.dart';

/// What shows the playing phone's own pictures (group banners and the background) on a controller.
abstract interface class AmbiencePictures {
  /// The picture kept under [key] (a group, or `@background`), once it has arrived; else null.
  ({ImageProvider image, double aspect})? pictureOf(String key);
}

/// The other phone's ambience, as a Controller sees it: asked for every couple of seconds while the
/// screen is open, and changed by commands.
class RemoteAmbience extends ChangeNotifier implements AmbienceControls, AmbiencePictures {
  RemoteAmbience(this._client, {this.every = const Duration(seconds: 2)});

  final ControllerClient _client;
  final Duration every;
  AmbienceState _state = const AmbienceState();
  Timer? _poll;
  int _asked = 0;
  int _shown = 0;
  bool _gone = false;

  // The Player's own pictures, fetched one after the other when the state says there is a new one.
  final _pictures = <String, ({String version, ImageProvider image, double aspect})>{};
  final _failed = <String, String>{}; // key -> the version that could not be fetched
  bool _fetching = false;

  @override
  ({ImageProvider image, double aspect})? pictureOf(String key) {
    final p = _pictures[key];
    return p == null ? null : (image: p.image, aspect: p.aspect);
  }

  void _syncPictures() {
    final want = _state.pictures;
    final gone = _pictures.keys.where((k) => !want.containsKey(k)).toList();
    for (final k in gone) {
      _pictures.remove(k);
      _failed.remove(k);
    }
    if (_fetching) return;
    final missing = [
      for (final e in want.entries)
        if (_pictures[e.key]?.version != e.value && _failed[e.key] != e.value) e,
    ];
    if (missing.isEmpty) return;
    _fetching = true;
    unawaited(_fetchPictures(missing));
  }

  Future<void> _fetchPictures(List<MapEntry<String, String>> missing) async {
    try {
      for (final e in missing) {
        if (_gone) return;
        try {
          final r = await _client.sendCommandForResult(RemoteActions.getAmbiencePicture, {'key': e.key});
          final data = r['picture'];
          if (data is! String) throw const FormatException('no picture');
          final aspect = r['aspect'] is num ? (r['aspect'] as num).toDouble() : ambienceBannerAspect;
          if (_gone) return;
          _pictures[e.key] = (version: e.value, image: MemoryImage(base64Decode(data)), aspect: aspect);
          notifyListeners();
        } catch (_) {
          _failed[e.key] = e.value; // tried again only when the picture changes
        }
      }
    } finally {
      _fetching = false;
    }
  }

  @override
  AmbienceState get state => _state;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _poll ??= Timer.periodic(every, (_) => unawaited(refresh().catchError((Object _) {})));
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _poll?.cancel();
      _poll = null;
    }
  }

  /// Sends one request; the answer is the Player's ambience as it now is.
  Future<Map<String, dynamic>> _ask(String action, [Map<String, dynamic> params = const {}]) async {
    final number = ++_asked;
    final reply = await _client.sendCommandForResult(action, params);
    // An answer that arrives after a newer one is old news.
    if (!_gone && number > _shown && reply['state'] != null) {
      _shown = number;
      _state = AmbienceState.fromJson(reply['state']);
      _syncPictures();
      notifyListeners();
    }
    return reply;
  }

  @override
  Future<void> refresh() async {
    try {
      await _ask(RemoteActions.getAmbience);
    } catch (e) {
      // With nothing to show yet, say why (for example an older app on the Player).
      if (!_gone && _state.sounds.isEmpty) {
        _state = AmbienceState(error: '$e');
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _do(String op, [Map<String, dynamic> params = const {}]) =>
      _ask(RemoteActions.ambience, {'op': op, ...params});

  @override
  Future<void> setActive(String soundId, bool on) => _do('toggle', {'id': soundId, 'on': on});
  @override
  Future<void> setVolume(String soundId, double volume) => _do('volume', {'id': soundId, 'volume': volume});
  @override
  Future<void> setMaster(double volume) => _do('master', {'volume': volume});
  @override
  Future<void> play() => _do('play');
  @override
  Future<void> pause() => _do('pause');
  @override
  Future<void> stop() => _do('stop');
  @override
  Future<void> toggleMusic() => _do('music');

  @override
  Future<void> setMusicVolume(double volume) => _do('musicVolume', {'volume': volume});

  @override
  Future<void> setTimer(int? minutes) => _do('timer', {'minutes': minutes ?? 0});
  @override
  Future<List<String>> startMix(String mixId) async {
    final reply = await _do('mix', {'id': mixId});
    final missing = reply['missing'];
    return missing is List ? [for (final m in missing) '$m'] : const [];
  }

  @override
  Future<void> saveMix(String name) => _do('saveMix', {'name': name});
  @override
  Future<void> deleteMix(String mixId) => _do('deleteMix', {'id': mixId});
  @override
  Future<void> setMaxVolume(double volume) => _do('max', {'volume': volume});
  @override
  Future<void> setJourneyTone(JourneyTone tone) => _do('jtone', {'tone': tone.name});
  @override
  Future<void> setJourneyFrequency(double hz) => _do('jhz', {'hz': hz});
  @override
  Future<void> setJourneyLive(bool live) => _do('jlive', {'on': live});
  @override
  Future<void> setJourneyUnderneath(String journeyId, String? soundId) => _do('jun', {'id': journeyId, 'sound': soundId ?? ''});
  @override
  Future<void> resetJourneyUnderneath(String journeyId) => _do('junReset', {'id': journeyId});
  @override
  Future<void> previewJourney(Journey journey) => _do('preview', {'journey': journey.toJson()});
  @override
  Future<void> stopPreview() => _do('stopPreview');
  @override
  Future<void> previewSbg(String sessionId) => _do('sbgPreview', {'id': sessionId});
  @override
  Future<void> saveJourney(Journey journey) => _do('saveJourney', {'journey': journey.toJson()});
  @override
  Future<void> deleteJourney(String journeyId) => _do('deleteJourney', {'id': journeyId});
  @override
  Future<void> setSchedule(AmbienceSchedule schedule) => _do('schedule', {'schedule': schedule.toJson()});

  @override
  void dispose() {
    _gone = true;
    _poll?.cancel();
    super.dispose();
  }
}
