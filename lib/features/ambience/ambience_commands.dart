import 'dart:convert';

import '../../core/protocol/protocol.dart';
import '../player/playback_engine.dart';
import 'ambience_journey.dart';
import 'ambience_models.dart';
import '../../core/plain_error.dart';

/// A picture of the Player's own (a group's banner or the background) for a Controller: {picture: base64 JPEG,
/// aspect}, or {} when there is none.
Future<Map<String, dynamic>> runAmbiencePicture(Object ambience, Map<String, dynamic> p) async {
  final key = p['key'];
  if (key is! String || key.isEmpty || key.length > 100) {
    throw PlaybackException(ErrorCodes.invalidAction, 'That picture request needs a key.');
  }
  if (ambience is! AmbiencePictureSource) return const {};
  final picture = await ambience.picture(key);
  if (picture == null) return const {};
  return {'picture': base64Encode(picture.bytes), 'aspect': picture.aspect};
}

/// Does what a Controller asked of the Player's ambience ([p] with no `op`: only look), and answers
/// with the state. Throws [PlaybackException] with a plain reason.
Future<Map<String, dynamic>> runAmbienceCommand(AmbienceControls ambience, Map<String, dynamic> p) async {
  Never bad(String why) => throw PlaybackException(ErrorCodes.invalidAction, why);
  String text(String key) {
    final v = p[key];
    if (v is! String || v.isEmpty || v.length > 100) bad('That ambience request needs $key.');
    return v;
  }

  double volume() {
    final v = p['volume'];
    if (v is! num || v.isNaN) bad('That ambience request needs a volume.');
    return v.toDouble().clamp(0.0, 1.0);
  }

  /// The journey a request names: `build`, `journey-build` or the id of one of the owner's.
  String journeyOf() {
    final name = text('journey');
    final id = name.startsWith(journeyPrefix) ? name : '$journeyPrefix$name';
    final known = journeyById(id) != null || ambience.state.ownJourneys.any((j) => j.id == id);
    if (!known) bad('There is no journey called $name.');
    return id;
  }

  var missing = const <String>[];
  try {
    await ambience.refresh();
    switch (p['op']) {
      case null:
        break;
      case 'toggle':
        if (p['on'] is! bool) bad('That ambience request needs on: true or false.');
        await ambience.setActive(text('id'), p['on'] as bool);
      case 'volume':
        await ambience.setVolume(text('id'), volume());
      case 'master':
        await ambience.setMaster(volume());
      case 'play':
        await ambience.play();
      case 'pause':
        await ambience.pause();
      case 'stop':
        await ambience.stop();
      case 'music':
        await ambience.toggleMusic();
      case 'musicVolume':
        await ambience.setMusicVolume(volume());
      case 'timer':
        final m = p['minutes'];
        if (m is! num || m < 0 || m > 720) bad('That ambience timer is not possible.');
        await ambience.setTimer(m.toInt() == 0 ? null : m.toInt());
      case 'mix':
        missing = await ambience.startMix(text('id'));
      case 'saveMix':
        await ambience.saveMix(text('name'));
      case 'deleteMix':
        await ambience.deleteMix(text('id'));
      case 'max':
        await ambience.setMaxVolume(volume());
      case 'jtone':
        await ambience.setJourneyTone(JourneyToneX.parse(p['tone']));
      case 'jun':
        final sound = p['sound'];
        if (sound is! String || sound.length > 60) bad('That ambience request needs a sound (or nothing).');
        await ambience.setJourneyUnderneath(text('id'), sound.isEmpty ? null : sound);
      case 'junReset':
        await ambience.resetJourneyUnderneath(text('id'));
      case 'preview':
        final journey = Journey.fromJson({...(p['journey'] is Map ? Map<String, dynamic>.from(p['journey'] as Map) : const <String, dynamic>{}), 'id': journeyPreviewId});
        if (journey == null) bad('That journey cannot be tried: it needs five stages and at most an hour.');
        await ambience.previewJourney(journey);
      case 'sbgPreview':
        await ambience.previewSbg(text('id'));
      case 'stopPreview':
        await ambience.stopPreview();
      case 'jlive':
        if (p['on'] is! bool) bad('That ambience request needs on: true or false.');
        await ambience.setJourneyLive(p['on'] as bool);
      case 'jhz':
        if (p['hz'] is! num) bad('That ambience request needs a frequency.');
        await ambience.setJourneyFrequency((p['hz'] as num).toDouble());
      case 'journeyStart':
        await ambience.setActive(journeyOf(), true);
      case 'journeyStop':
        for (final id in [...ambience.state.active.keys]) {
          if (isJourneyId(id)) await ambience.setActive(id, false);
        }
      case 'journeyPause':
        await ambience.pause();
      case 'saveJourney':
        final journey = Journey.fromJson(p['journey']);
        if (journey == null) bad('That journey cannot be made: it needs five stages and at most an hour.');
        await ambience.saveJourney(journey);
      case 'deleteJourney':
        await ambience.deleteJourney(text('id'));
      case 'schedule':
        if (p['schedule'] is! Map) bad('That ambience request needs a schedule.');
        await ambience.setSchedule(AmbienceSchedule.fromJson(p['schedule']));
      default:
        bad('Unknown ambience request.');
    }
  } on PlaybackException {
    rethrow;
  } catch (e) {
    bad(plainMessage(e));
  }
  return {'state': ambience.state.toJson(readyOnly: true), if (missing.isNotEmpty) 'missing': missing};
}
