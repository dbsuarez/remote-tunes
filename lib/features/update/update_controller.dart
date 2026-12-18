import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers/providers.dart';
import '../tv/tv_copy.dart' show remoteTunesRoot;
import '../tv/tv_log.dart' show TvLog, logProblem;
import 'changelog.dart' show cleanReleaseNotes;
import 'update_service.dart';

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,

  /// Android's install screen has been opened; waiting for the user there.
  installing,
  needsPermission,
  failed,
}

class UpdateState {
  const UpdateState({
    this.status = UpdateStatus.idle,
    this.installed,
    this.info,
    this.progress = 0,
    this.message,
  });

  final UpdateStatus status;

  /// Installed version name (null until known, or not on Android).
  final String? installed;
  final UpdateInfo? info;
  final double progress;
  final String? message;

  UpdateState copyWith({
    UpdateStatus? status,
    String? installed,
    UpdateInfo? info,
    bool clearInfo = false,
    double? progress,
    String? message,
    bool clearMessage = false,
  }) =>
      UpdateState(
        status: status ?? this.status,
        installed: installed ?? this.installed,
        info: clearInfo ? null : (info ?? this.info),
        progress: progress ?? this.progress,
        message: clearMessage ? null : (message ?? this.message),
      );
}

final updateCheckerProvider = Provider<UpdateChecker>((ref) => UpdateChecker());
final updateNativeProvider = Provider<UpdateNative>((ref) => MethodChannelUpdateNative());

/// Where the downloaded update is kept (overridden in tests): RemoteTunes/updates, where a file manager finds it (to install
/// it by hand when Android's install fails); the app's own cache when that folder cannot be written (no storage permission).
final updateDirProvider = Provider<Future<Directory> Function()>((ref) => () async {
      final shared = Directory('$remoteTunesRoot/updates');
      try {
        await shared.create(recursive: true);
        final probe = File('${shared.path}/.can-write');
        await probe.writeAsString('x');
        await probe.delete();
        return shared;
      } catch (_) {}
      return _cacheUpdates();
    });

Future<Directory> _cacheUpdates() async {
  final base = await getTemporaryDirectory();
  return Directory('${base.path}${Platform.pathSeparator}updates');
}

/// Which version of the app is installed on this phone (null where it cannot be
/// read, e.g. in the web page or in tests).
class InstalledApp {
  const InstalledApp(this.version, this.build, this.abi);

  final String version;
  final int build;
  final String abi;

  /// "1.0.2"
  String get label => version;

  /// "Version 1.0.2 (build 57)"
  String get long => 'Version $version (build $build)';

  /// "1.0.2 (build 57)"
  String get short => '$version (build $build)';
}

final installedAppProvider = FutureProvider<InstalledApp?>((ref) async {
  final me = await ref.read(updateNativeProvider).info();
  return me == null ? null : InstalledApp(me.version, me.build, me.abi);
});

final updateProvider =
    StateNotifierProvider<UpdateController, UpdateState>((ref) => UpdateController(ref));

class UpdateController extends StateNotifier<UpdateState> {
  UpdateController(this._ref) : super(const UpdateState()) {
    final native = _ref.read(updateNativeProvider);
    _results = native.installResults.listen(_installed);
    _steps = native.installSteps.listen(_step);
  }

  final Ref _ref;
  bool _busy = false;
  StreamSubscription<InstallResult>? _results;
  StreamSubscription<String>? _steps;

  /// How long Android has to open its install screen once it has the update (a TV that never shows it says nothing).
  static Duration screenWait = const Duration(seconds: 20);
  Timer? _screenTimer;

  /// The update handed to Android last (to say where it is when Android did not install it).
  File? _handed;

  @override
  void dispose() {
    _results?.cancel();
    _steps?.cancel();
    _screenTimer?.cancel();
    super.dispose();
  }

  /// What Android said about the install: cancelled, the button works again; failed, why, and where the file is to install it
  /// by hand (it is kept). Success is never heard: the app is replaced.
  void _installed(InstallResult r) {
    _screenTimer?.cancel();
    if (!mounted || r.ok) return;
    if (r.cancelled) {
      TvLog.instance.add('update: Android says the install was cancelled');
      state = state.copyWith(status: UpdateStatus.available, message: 'The install was cancelled.');
      return;
    }
    logProblem('installing the update', 'status ${r.status}: ${r.detail ?? '-'} (${_handed?.path ?? 'no file'})');
    state = state.copyWith(status: UpdateStatus.failed, message: '${r.reason}.${_byHand()}');
  }

  /// Where the update is kept, to install it by hand (only when it is in RemoteTunes/updates, where a file manager finds it).
  String _byHand() {
    final f = _handed;
    return f != null && f.path.startsWith(remoteTunesRoot)
        ? ' The update is kept in RemoteTunes/updates (${f.path.split(RegExp(r'[\\/]')).last}): open it with a file manager to install it by hand.'
        : '';
  }

  /// A step of the install, as Android goes through it: kept in the log (Send log on the TV, Diagnostics on a phone).
  void _step(String text) {
    TvLog.instance.add('update: $text');
    if (text == installScreenOpened) _screenTimer?.cancel();
  }

  /// Deletes the downloaded updates that are installed now (they are not needed once the new version runs), and the ones the
  /// app kept in its cache before they went in RemoteTunes/updates.
  Future<void> tidy() async {
    try {
      final me = await _ref.read(updateNativeProvider).info();
      if (me == null) return;
      final dir = await _ref.read(updateDirProvider)();
      clearInstalledApks(dir, me.version);
      final cache = await _cacheUpdates();
      if (cache.path != dir.path) clearInstalledApks(cache, me.version);
    } catch (_) {/* next time */}
  }

  /// How often the quiet check at start-up may run.
  static const autoCheckEvery = Duration(hours: 20);

  /// Looks for a newer version. [quiet] (the automatic check) says nothing when
  /// there is none or when the network is down.
  Future<void> check({bool quiet = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      final native = _ref.read(updateNativeProvider);
      final me = await native.info();
      if (me == null) {
        if (!quiet) {
          state = state.copyWith(
              status: UpdateStatus.failed,
              message: 'Updating works in the Android app only.');
        }
        return;
      }
      if (!quiet) {
        state = state.copyWith(
            status: UpdateStatus.checking, installed: me.version, clearMessage: true);
      } else {
        state = state.copyWith(installed: me.version);
      }
      try {
        final info = await _ref
            .read(updateCheckerProvider)
            .latest(currentVersion: me.version, abi: me.abi);
        await _ref
            .read(settingsRepositoryProvider)
            .setLastUpdateCheck(DateTime.now().millisecondsSinceEpoch);
        if (info == null) {
          state = state.copyWith(
              status: quiet ? UpdateStatus.idle : UpdateStatus.upToDate, clearInfo: true);
        } else {
          state = state.copyWith(status: UpdateStatus.available, info: info, clearMessage: true);
        }
      } on UpdateException catch (e) {
        if (!quiet) state = state.copyWith(status: UpdateStatus.failed, message: e.message);
      }
    } finally {
      _busy = false;
    }
  }

  /// Start-up check: at most about once a day, only if the user allows it.
  Future<void> autoCheck() async {
    await tidy();
    final s = await _ref.read(settingsRepositoryProvider).load();
    if (s.pendingUpdate) {
      // The app was restarted while Android's "allow installs" switch was open:
      // carry on with the update that was wanted.
      await check(quiet: true);
      if (state.status == UpdateStatus.available && await _ref.read(updateNativeProvider).canInstall()) {
        await install();
      } else {
        await _ref.read(settingsRepositoryProvider).setPendingUpdate(false);
      }
      return;
    }
    if (!s.autoUpdateCheck) return;
    final last = DateTime.fromMillisecondsSinceEpoch(s.lastUpdateCheck);
    if (DateTime.now().difference(last) < autoCheckEvery) return;
    await check(quiet: true);
  }

  /// Called when the app comes back to the front (for example from Android's
  /// install screen or the "allow installs" switch).
  Future<void> onResumed() async {
    if (_busy) return;
    switch (state.status) {
      case UpdateStatus.installing:
        // The install screen was closed without installing: the button works
        // again, and the download is kept. Said, and kept in the log (Android said nothing).
        _screenTimer?.cancel();
        TvLog.instance.add('update: back in the app without an answer from Android');
        state = state.copyWith(
          status: UpdateStatus.available,
          message: 'The install screen closed without installing. Try again.${_byHand()}',
        );
      case UpdateStatus.needsPermission:
        // Allowed just now: carry on without another tap.
        if (state.info != null && await _ref.read(updateNativeProvider).canInstall()) {
          await install();
        }
      default:
        break;
    }
  }

  /// The version whose "What's new" was read and Download tapped: tapping Update again for it (after a cancelled install, or
  /// the "allow installs" switch) goes straight to the install.
  String? notesSeen;

  /// The version found before, or a newer one GitHub has now (installing the older one would only mean updating twice).
  /// GitHub out of reach: the one found before.
  Future<UpdateInfo> _newest(UpdateInfo known) async {
    try {
      final me = await _ref.read(updateNativeProvider).info();
      if (me == null) return known;
      final now = await _ref.read(updateCheckerProvider).latest(currentVersion: me.version, abi: me.abi);
      if (now != null && isNewerVersion(now.version, known.version)) return now;
    } on UpdateException catch (_) {}
    return known;
  }

  /// Before the update: looks on GitHub again for the newest version, and returns what changed in every version newer than the
  /// installed one, up to that newest, newest first (for the "What's new" dialog with the Download button). GitHub's list out
  /// of reach: the newest version's own notes. Null when busy or nothing was found.
  Future<List<ReleaseNote>?> whatsNew() async {
    final known = state.info;
    if (known == null || _busy) return null;
    _busy = true;
    try {
      final before = state.status;
      state = state.copyWith(status: UpdateStatus.checking, clearMessage: true);
      final info = await _newest(known);
      final installed = state.installed ?? (await _ref.read(updateNativeProvider).info())?.version;
      var notes = <ReleaseNote>[];
      try {
        notes = [
          for (final r in await _ref.read(updateCheckerProvider).recentReleases(limit: 20))
            if (installed == null || isNewerVersion(r.version, installed))
              if (!isNewerVersion(r.version, info.version)) ReleaseNote(version: r.version, title: r.title, notes: cleanReleaseNotes(r.notes), published: r.published),
        ];
      } on UpdateException catch (_) {}
      if (!notes.any((r) => r.version == info.version)) {
        notes.insert(0, ReleaseNote(version: info.version, title: '', notes: cleanReleaseNotes(info.notes)));
      }
      state = state.copyWith(status: before == UpdateStatus.needsPermission ? before : UpdateStatus.available, info: info);
      return notes;
    } finally {
      _busy = false;
    }
  }

  /// Looks on GitHub again first (see [_newest]; [lookAgain] false: it was just done, for "What's new"), then downloads the
  /// newest and hands it to Android's installer.
  Future<void> install({bool lookAgain = true}) async {
    if (state.info == null || _busy) return;
    final native = _ref.read(updateNativeProvider);
    final repo = _ref.read(settingsRepositoryProvider);
    if (!await native.canInstall()) {
      state = state.copyWith(
        status: UpdateStatus.needsPermission,
        message: 'Allow RemoteTunes to install updates. The update continues by itself when you come back.',
      );
      // Android may restart the app when this switch is flipped: remember that an
      // update was wanted, so it carries on at the next start.
      try {
        await repo.setPendingUpdate(true);
      } catch (_) {}
      await native.openInstallSettings();
      return;
    }
    try {
      await repo.setPendingUpdate(false);
    } catch (_) {}
    _busy = true;
    try {
      var info = state.info!;
      if (lookAgain) {
        state = state.copyWith(status: UpdateStatus.checking, clearMessage: true);
        info = await _newest(info);
      }
      state = state.copyWith(status: UpdateStatus.downloading, info: info, progress: 0, clearMessage: true);
      final dir = await _ref.read(updateDirProvider)();
      final file = await _ref.read(updateCheckerProvider).download(
            info,
            dir,
            onProgress: (p) => state = state.copyWith(progress: p),
          );
      _handed = file;
      TvLog.instance.add('update: ${info.version} downloaded to ${file.path} (${file.lengthSync()} bytes)');
      // Android closes the app to put the new one in: it opens again by itself (UpdatedReceiver) and says it was updated.
      await _markUpdating(info.version);
      await native.install(file.path);
      // Android now shows its own install screen. Say so (the button is off),
      // and go back to "available" when the app returns to the front, so a
      // cancelled install can be retried without downloading again.
      state = state.copyWith(
        status: UpdateStatus.installing,
        message: 'Confirm the install on the screen Android just opened.',
      );
      _screenTimer?.cancel();
      _screenTimer = Timer(screenWait, () {
        if (!mounted || state.status != UpdateStatus.installing) return;
        logProblem('installing the update', 'Android did not open its install screen in ${screenWait.inSeconds} s');
        state = state.copyWith(
          status: UpdateStatus.available,
          message: 'Android did not open its install screen. Try again.${_byHand()}',
        );
      });
    } on UpdateException catch (e) {
      state = state.copyWith(status: UpdateStatus.failed, message: e.message);
    } finally {
      _busy = false;
    }
  }
}

/// Set while an update is being installed: the version it goes to, and whether the app opens again after it (read by
/// UpdatedReceiver.kt, as "flutter.update_reopen" in Android's FlutterSharedPreferences).
const updatingToKey = 'update_updating_to';
const updateReopenKey = 'update_reopen';

Future<void> _markUpdating(String version) async {
  try {
    final p = await SharedPreferences.getInstance();
    await p.setString(updatingToKey, version);
    await p.setBool(updateReopenKey, true);
  } catch (_) {}
}

/// The version an update put in, the first time the app starts on it (null otherwise, and at every start after).
Future<String?> justUpdatedTo(UpdateNative native) async {
  try {
    final p = await SharedPreferences.getInstance();
    final to = p.getString(updatingToKey);
    if (to == null) return null;
    await p.remove(updatingToKey);
    await p.remove(updateReopenKey);
    final me = await native.info();
    if (me == null || me.version != to) return null;
    TvLog.instance.add('update: now running $to', sticky: true);
    return to;
  } catch (_) {
    return null;
  }
}

