/// Practising a karaoke song: a part of it that plays over and over, and recording oneself with the microphone. The
/// recordings are kept on the phone, in RemoteTunes/Recordings.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:record/record.dart';

import '../../core/widgets/playback_widgets.dart' show formatDuration;
import '../tv/tv_log.dart';
import 'karaoke_session.dart';

const defaultRecordingsFolder = '/storage/emulated/0/RemoteTunes/Recordings';

/// Where the recordings are (a test points it at a temp folder).
String recordingsFolder = defaultRecordingsFolder;

/// The microphone, writing to a file.
abstract class SingRecorder {
  /// Asks for the microphone (or finds it allowed).
  Future<bool> allowed();
  Future<void> start(String path);
  Future<void> stop();
  Future<void> dispose();
}

class MicSingRecorder implements SingRecorder {
  late final _rec = AudioRecorder();
  bool _used = false;

  @override
  Future<bool> allowed() {
    _used = true;
    return _rec.hasPermission();
  }

  @override
  Future<void> start(String path) {
    _used = true;
    return _rec.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        sampleRate: 44100,
        bitRate: 160000,
        numChannels: 1,
        // The phone's clean-up is for speech: it would take the music out, and parts of the singing with it.
        autoGain: false,
        echoCancel: false,
        noiseSuppress: false,
        // The song that plays must go on.
        audioInterruption: AudioInterruptionMode.none,
        androidConfig: AndroidRecordConfig(audioSource: AndroidAudioSource.mic, manageBluetooth: false, muteAudio: false),
      ),
      path: path,
    );
  }

  @override
  Future<void> stop() async {
    if (_used) await _rec.stop();
  }

  @override
  Future<void> dispose() async {
    if (_used) await _rec.dispose();
  }
}

/// A recording that was kept.
class Recording {
  const Recording({required this.path, required this.name, required this.when, required this.bytes});

  final String path;
  final String name;
  final DateTime when;
  final int bytes;
}

/// The recordings that are kept, the newest first.
List<Recording> recordings() {
  try {
    final dir = Directory(recordingsFolder);
    if (!dir.existsSync()) return const [];
    final out = <Recording>[];
    for (final e in dir.listSync(followLinks: false)) {
      if (e is! File || !e.path.toLowerCase().endsWith('.m4a')) continue;
      final s = e.statSync();
      final file = e.path.split(RegExp(r'[\\/]')).last;
      out.add(Recording(path: e.path, name: file.substring(0, file.length - 4), when: s.modified, bytes: s.size));
    }
    return out..sort((a, b) => b.when.compareTo(a.when));
  } on FileSystemException {
    return const [];
  }
}

/// A new file name for a recording of [song] ("Imagine - John Lennon 2026-12-11 21.40").
String recordingName(String song, DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  var name = song.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.length > 80) name = name.substring(0, 80).trim();
  if (name.isEmpty || name.startsWith('.')) name = 'Song $name'.trim();
  return '$name ${now.year}-${two(now.month)}-${two(now.day)} ${two(now.hour)}.${two(now.minute)}.${two(now.second)}';
}

/// The recording that is being made, or none.
class PracticeRecording extends ChangeNotifier {
  PracticeRecording({SingRecorder? recorder, this.now = DateTime.now}) : _recorder = recorder ?? MicSingRecorder();

  final SingRecorder _recorder;
  final DateTime Function() now;
  String? _path;
  DateTime? _since;
  Timer? _tick;
  bool _busy = false;
  bool _gone = false;

  bool get on => _path != null;
  int get seconds => _since == null ? 0 : now().difference(_since!).inSeconds;

  /// Starts recording [song]; null when it did, or why it did not.
  Future<String?> start(String song) async {
    if (on || _busy || _gone) return null;
    _busy = true;
    try {
      if (!await _recorder.allowed()) return 'Allow the microphone for RemoteTunes to record (in the phone\'s settings, Apps).';
      if (_gone) return null;
      final dir = Directory(recordingsFolder);
      await dir.create(recursive: true);
      final path = '${dir.path}/${recordingName(song, now())}.m4a';
      await _recorder.start(path);
      if (_gone) {
        await _recorder.stop();
        return null;
      }
      _path = path;
      _since = now();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
      notifyListeners();
      return null;
    } catch (e) {
      logProblem('karaoke: recording', e);
      return 'The recording could not start. Check that RemoteTunes has "All files access", and that no other app uses the microphone.';
    } finally {
      _busy = false;
    }
  }

  /// Stops; the path of the recording, or null when there was none or it could not be kept.
  Future<String?> stop() async {
    final path = _path;
    if (path == null) return null;
    _path = null;
    _since = null;
    _tick?.cancel();
    try {
      await _recorder.stop();
    } catch (e) {
      logProblem('karaoke: ending a recording', e);
      return null;
    } finally {
      if (!_gone) notifyListeners();
    }
    return path;
  }

  @override
  void dispose() {
    _gone = true;
    _tick?.cancel();
    unawaited(() async {
      await stop();
      try {
        await _recorder.dispose();
      } catch (_) {}
    }());
    super.dispose();
  }
}

/// The buttons for practising: from here, to here, record, and the recordings.
class PracticeRow extends StatelessWidget {
  const PracticeRow({super.key, required this.session, required this.recording, required this.onRecord, required this.onRecordings});

  final KaraokeSession session;
  final PracticeRecording recording;

  /// The record button (starts, or stops).
  final VoidCallback onRecord;
  final VoidCallback onRecordings;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([session, recording]),
        builder: (context, _) {
          final s = session;
          String at(int tick) => formatDuration(s.file.secondsAt(tick).round());
          final red = Theme.of(context).colorScheme.error;
          final ready = !s.loading && s.error == null;
          const tight = VisualDensity.compact;
          return Center(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                key: const Key('practice-row'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(key: const Key('practice-from'), style: OutlinedButton.styleFrom(visualDensity: tight, padding: const EdgeInsets.symmetric(horizontal: 12)), onPressed: ready ? s.loopFromHere : null, child: Text(s.loopFrom == null ? 'From here' : 'From ${at(s.loopFrom!)}')),
                  const SizedBox(width: 6),
                  OutlinedButton(key: const Key('practice-to'), style: OutlinedButton.styleFrom(visualDensity: tight, padding: const EdgeInsets.symmetric(horizontal: 12)), onPressed: ready ? s.loopToHere : null, child: Text(s.loopTo == null ? 'To here' : 'To ${at(s.loopTo!)}')),
                  if (s.loopFrom != null || s.loopTo != null)
                    IconButton(key: const Key('practice-clear'), visualDensity: tight, tooltip: 'Play the whole song', icon: const Icon(Icons.close_rounded), onPressed: s.clearLoop)
                  else
                    const SizedBox(width: 6),
                  OutlinedButton.icon(
                    key: const Key('practice-record'),
                    style: OutlinedButton.styleFrom(visualDensity: tight, padding: const EdgeInsets.symmetric(horizontal: 12), foregroundColor: red),
                    onPressed: ready || recording.on ? onRecord : null,
                    icon: Icon(recording.on ? Icons.stop_rounded : Icons.fiber_manual_record_rounded),
                    label: Text(recording.on ? 'Stop ${formatDuration(recording.seconds)}' : 'Record'),
                  ),
                  IconButton(key: const Key('practice-recordings'), visualDensity: tight, tooltip: 'My recordings', icon: const Icon(Icons.library_music_rounded), onPressed: recording.on ? null : onRecordings),
                ],
              ),
            ),
          );
        },
      );
}

/// Plays a recording.
abstract class RecordingPlayer {
  /// Plays it; completes when it ended or was stopped.
  Future<void> play(String path);
  Future<void> stop();
  Future<void> dispose();
}

class JustAudioRecordingPlayer implements RecordingPlayer {
  AudioPlayer? _player;

  @override
  Future<void> play(String path) async {
    final p = _player ??= AudioPlayer();
    await p.stop();
    await p.setFilePath(path);
    final ended = p.processingStateStream.firstWhere((s) => s == ProcessingState.completed || s == ProcessingState.idle);
    unawaited(p.play().catchError((Object _) {}));
    await ended;
  }

  @override
  Future<void> stop() async => _player?.stop();

  @override
  Future<void> dispose() async => _player?.dispose();
}

Future<void> showRecordings(BuildContext context, {RecordingPlayer? player}) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => RecordingsSheet(player: player ?? JustAudioRecordingPlayer()));

class RecordingsSheet extends StatefulWidget {
  const RecordingsSheet({super.key, required this.player});

  final RecordingPlayer player;

  @override
  State<RecordingsSheet> createState() => _RecordingsSheetState();
}

class _RecordingsSheetState extends State<RecordingsSheet> {
  late List<Recording> _all = recordings();
  String? _playing;

  @override
  void dispose() {
    unawaited(widget.player.dispose().catchError((Object _) {}));
    super.dispose();
  }

  Future<void> _press(Recording r) async {
    if (_playing == r.path) {
      setState(() => _playing = null);
      await widget.player.stop();
      return;
    }
    setState(() => _playing = r.path);
    try {
      await widget.player.play(r.path);
    } catch (e) {
      logProblem('karaoke: playing a recording', e);
      if (mounted && _playing == r.path) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('That recording could not be played.')));
    }
    if (mounted && _playing == r.path) setState(() => _playing = null);
  }

  Future<void> _delete(Recording r) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this recording?'),
        content: Text(r.name),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(key: const Key('recording-delete-yes'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    try {
      if (_playing == r.path) {
        _playing = null;
        await widget.player.stop();
      }
      File(r.path).deleteSync();
    } catch (e) {
      logProblem('karaoke: deleting a recording', e);
    }
    if (mounted) setState(() => _all = recordings());
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('My recordings', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (_all.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('Nothing recorded yet. Press Record while a song plays.', key: Key('recordings-none'), textAlign: TextAlign.center))
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _all.length,
                  itemBuilder: (context, i) {
                    final r = _all[i];
                    final on = _playing == r.path;
                    return ListTile(
                      key: Key('recording-$i'),
                      leading: Icon(on ? Icons.stop_circle_rounded : Icons.play_circle_rounded, size: 36),
                      selected: on,
                      title: Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${(r.bytes / (1024 * 1024)).toStringAsFixed(1)} MB'),
                      trailing: IconButton(key: Key('recording-delete-$i'), tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _delete(r)),
                      onTap: () => _press(r),
                    );
                  },
                ),
              ),
            Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: Text('Kept in RemoteTunes/Recordings', style: Theme.of(context).textTheme.bodySmall)),
          ],
        ),
      ),
    );
  }
}
