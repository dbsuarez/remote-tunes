/// Get songs and extras (Karaoke ⋮, and the empty Karaoke screen): scan the QR of a phone that shares (share_nearby_screen.dart),
/// tick what to get, and copy it. Later, the same: only what is new or changed comes.
library;

import 'dart:async';

import 'package:flutter/material.dart' hide KeepAlive;

import '../../core/file_access.dart';
import '../../core/keep_alive.dart';
import '../../core/screen_awake.dart';
import '../controller/qr_scan_screen.dart';
import '../library/import_actions.dart' show ProgressDialog;
import '../library/import_service.dart' show ImportProgress;
import '../tv/tv_copy.dart' show CopyProgress, remoteTunesRoot, sizeText;
import 'nearby_get.dart';
import 'share_files.dart';
import 'share_qr.dart';

/// Copies [todo] of [list] from [qr], telling how it goes (a test gives its own).
typedef NearbyCopyMaker = NearbyCopy Function(ShareQr qr, ShareList list, List<ShareFile> todo, void Function(CopyProgress p) onProgress);

/// Room kept free beyond what is copied.
const _spare = 50 * 1000 * 1000;

Future<ShareQr?> _scanShare(BuildContext context) async {
  final got = await Navigator.of(context).push<Object?>(MaterialPageRoute(
    builder: (_) => const QrScanScreen(
      read: ShareQr.parse,
      title: 'Scan the QR',
      hint: 'On the other phone: Karaoke ⋮ > Share songs and extras, then point this camera at its QR code.',
      wrong: "That QR code isn't a share. On the other phone: Karaoke ⋮ > Share songs and extras.",
      typeInstead: 'Back',
    ),
  ));
  return got is ShareQr ? got : null;
}

/// True when files came (the songs are then read again).
Future<bool> showGetNearby(
  BuildContext context, {
  String root = remoteTunesRoot,
  Future<ShareQr?> Function(BuildContext context)? scan,
  Future<ShareList?> Function(ShareQr qr)? fetch,
  NearbyCopyMaker? copy,
  Future<({int free, int total})?> Function()? room,
  Future<bool> Function()? canWrite,
  KeepAlive keepAlive = const KeepAlive(),
}) async =>
    await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => GetNearbyScreen(
        root: root,
        scan: scan ?? _scanShare,
        fetch: fetch ?? fetchShareList,
        copy: copy ?? (qr, list, todo, onProgress) => copyNearby(qr, list, todo, root: root, onProgress: onProgress),
        room: room ?? () => FileAccess().space(),
        canWrite: canWrite ?? () => FileAccess().canWriteAll(),
        keepAlive: keepAlive,
      ),
    )) ??
    false;

class GetNearbyScreen extends StatefulWidget {
  const GetNearbyScreen({super.key, required this.root, required this.scan, required this.fetch, required this.copy, required this.room, required this.canWrite, required this.keepAlive});

  final String root;
  final Future<ShareQr?> Function(BuildContext context) scan;
  final Future<ShareList?> Function(ShareQr qr) fetch;
  final NearbyCopyMaker copy;
  final Future<({int free, int total})?> Function() room;
  final Future<bool> Function() canWrite;
  final KeepAlive keepAlive;

  @override
  State<GetNearbyScreen> createState() => _GetNearbyScreenState();
}

class _GetNearbyScreenState extends State<GetNearbyScreen> {
  ShareQr? _qr;
  ShareList? _list;
  Map<String, ShareFile> _mine = const {};
  Map<String, ({int files, int bytes})> _missing = const {};
  final Set<String> _ticked = {};
  bool _busy = false;
  bool _came = false;
  bool _noAccess = false;
  String? _message;

  Future<void> _scan() async {
    final qr = await widget.scan(context);
    if (qr == null || !mounted) return;
    if (!await widget.canWrite()) {
      if (mounted) setState(() => _noAccess = true);
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
      _noAccess = false;
    });
    final list = await widget.fetch(qr);
    if (!mounted) return;
    if (list == null) {
      setState(() {
        _busy = false;
        _list = null;
        _message = 'The other phone is not there any more. Is its share screen still open, on the same Wi-Fi?';
      });
      return;
    }
    final mine = shareFilesUnder(widget.root);
    final missing = missingByKind(list.files, mine);
    setState(() {
      _qr = qr;
      _list = list;
      _mine = mine;
      _missing = missing;
      _ticked
        ..clear()
        ..addAll([for (final e in missing.entries) if (e.value.files > 0 && e.key != 'BGV') e.key]);
      _busy = false;
    });
  }

  List<ShareFile> get _todo => toFetch(_list!.files, _mine, _ticked);

  Future<void> _get() async {
    final todo = _todo;
    if (todo.isEmpty) return;
    final bytes = todo.fold<int>(0, (s, f) => s + f.size);
    final room = await widget.room();
    if (!mounted) return;
    if (room != null && room.free < bytes + _spare) {
      setState(() => _message = 'Not enough room: ${sizeText(bytes + _spare - room.free)} more is needed. Untick something, or make room on this phone.');
      return;
    }
    final progress = ValueNotifier<ImportProgress?>(null);
    final job = widget.copy(_qr!, _list!, todo, (p) => progress.value = ImportProgress(p.n, p.of, '${sizeText(p.done)} of ${sizeText(p.total)} · ${p.file.split('/').last}'));
    var stopped = false;
    unawaited(widget.keepAlive.hold('get-nearby', 'Getting songs and extras'));
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      // (Back does not close it while it copies: Stop does.)
      builder: (_) => PopScope(
        canPop: false,
        child: ProgressDialog(
          key: const Key('get-copying'),
          title: 'Getting songs and extras',
          progress: progress,
          onStop: () {
            stopped = true;
            job.stop();
          },
        ),
      ),
    ));
    setState(() => _busy = true);
    final r = await ScreenAwake.during(() => job.run);
    unawaited(widget.keepAlive.release('get-nearby'));
    if (!mounted) return;
    _busy = false;
    Navigator.of(context).pop();
    progress.dispose();
    setState(() {
      _came = _came || r.ok > 0;
      _message = stopped
          ? 'Stopped; scan again to go on.'
          : r.failed == 0
              ? 'All copied: ${r.ok} ${r.ok == 1 ? 'file' : 'files'}.'
              : '${r.ok} copied, ${r.failed} did not come; scan again to finish.';
      _list = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list = _list;
    final upToDate = list != null && _missing.values.every((m) => m.files == 0);
    final todo = list == null ? const <ShareFile>[] : _todo;
    final bytes = todo.fold<int>(0, (s, f) => s + f.size);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) Navigator.of(context).pop(_came);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Get songs and extras'),
          leading: BackButton(onPressed: () => Navigator.of(context).pop(_came)),
        ),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          if (list == null) ...[
            const Text('Get the songs, sound fonts, videos and pictures of a phone nearby. On that phone: Karaoke ⋮ > Share songs and extras. Both on the same Wi-Fi (or this one on its hotspot).'),
            const SizedBox(height: 16),
            FilledButton.icon(key: const Key('get-scan'), onPressed: _busy ? null : _scan, icon: const Icon(Icons.qr_code_scanner_rounded), label: const Text('Scan the QR')),
          ],
          if (_busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (_noAccess) ...[
            const SizedBox(height: 16),
            const Text('The app needs access to the phone\'s files to put them in RemoteTunes.'),
            const SizedBox(height: 8),
            FilledButton(key: const Key('get-allow'), onPressed: () => FileAccess().openSettings(), child: const Text('Allow access to files')),
          ],
          if (list != null) ...[
            Text(list.name.isEmpty ? 'From the other phone' : 'From ${list.name}', style: theme.textTheme.titleMedium),
            if (upToDate) const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('Everything is up to date.')),
            for (final e in _missing.entries)
              CheckboxListTile(
                key: Key('get-kind-${e.key}'),
                contentPadding: EdgeInsets.zero,
                value: _ticked.contains(e.key),
                onChanged: e.value.files == 0 ? null : (v) => setState(() => v == true ? _ticked.add(e.key) : _ticked.remove(e.key)),
                title: Text(shareKinds[e.key]!),
                subtitle: Text(e.value.files == 0 ? 'Up to date' : '${e.value.files} ${e.value.files == 1 ? 'file' : 'files'}, ${sizeText(e.value.bytes)}'),
              ),
            if (!upToDate) ...[
              const SizedBox(height: 12),
              FilledButton(key: const Key('get-them'), onPressed: todo.isEmpty ? null : _get, child: Text(todo.isEmpty ? 'Get them' : 'Get them (${sizeText(bytes)})')),
            ],
          ],
          if (_message != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(_message!, key: const Key('get-message'))),
          if (_came) ...[
            const SizedBox(height: 12),
            OutlinedButton(key: const Key('get-done'), onPressed: () => Navigator.of(context).pop(true), child: const Text('Done')),
          ],
        ]),
      ),
    );
  }
}
