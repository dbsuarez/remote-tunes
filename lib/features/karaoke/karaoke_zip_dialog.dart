/// Adds the karaoke files of a zip: says what is in it, copies, and offers to delete the zip after.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide KeepAlive;
import 'package:path/path.dart' as p;

import '../../core/keep_alive.dart';
import '../tv/tv_log.dart';
import 'karaoke_zip.dart';

/// True when files were added.
Future<bool> showKaraokeZipDialog(BuildContext context, String path) async =>
    await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => KaraokeZipDialog(path: path)) ?? false;

String sizeSaid(int bytes) => bytes >= 1024 * 1024 * 1024
    ? '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB'
    : bytes >= 1024 * 1024
        ? '${(bytes / (1024 * 1024)).round()} MB'
        : '${(bytes / 1024).ceil()} KB';

class KaraokeZipDialog extends StatefulWidget {
  const KaraokeZipDialog({super.key, required this.path, this.plan = planKaraokeZip, this.add = addKaraokeZip, this.keepAlive = const KeepAlive(), this.delete});

  final String path;
  final Future<KaraokeZipPlan> Function(File zip) plan;
  final Future<int> Function(KaraokeZipPlan plan, {void Function(int done)? progress, bool Function()? stopped}) add;

  /// A long copy goes on with the phone locked.
  final KeepAlive keepAlive;

  /// Deletes the zip (a test says what it would).
  final Future<void> Function(String path)? delete;

  @override
  State<KaraokeZipDialog> createState() => _KaraokeZipDialogState();
}

class _KaraokeZipDialogState extends State<KaraokeZipDialog> {
  KaraokeZipPlan? _plan;
  bool _copying = false;
  bool _stop = false;
  double _part = 0;

  /// How it ended.
  String? _said;
  bool _whole = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_look());
  }

  Future<void> _look() async {
    try {
      final plan = await widget.plan(File(widget.path));
      if (mounted) setState(() => _plan = plan);
    } catch (e) {
      _failed(e);
    }
  }

  void _failed(Object e) {
    logProblem('karaoke zip', e);
    final said = switch (e) {
      KaraokeZipException(:final message) => message,
      KaraokeZipStopped() => 'Stopped. Add the same zip again to go on from here.',
      FileSystemException(osError: OSError(errorCode: 28)) => 'The phone is full. Free some space, then add the same zip again to go on from here.',
      _ => 'The files could not be copied. Check that RemoteTunes has "All files access", and that the zip is still there.',
    };
    if (mounted) setState(() => _said = said);
  }

  Future<void> _add() async {
    final plan = _plan!;
    final total = plan.bytes;
    setState(() => _copying = true);
    unawaited(widget.keepAlive.hold('karaoke-zip', 'Adding karaoke files'));
    var shown = 0.0;
    try {
      final files = await widget.add(
        plan,
        stopped: () => _stop || !mounted,
        progress: (done) {
          final part = total == 0 ? 1.0 : done / total;
          if (part - shown < 0.005 || !mounted) return;
          shown = part;
          setState(() => _part = part);
        },
      );
      _whole = true;
      if (mounted) setState(() => _said = 'Done: $files ${files == 1 ? 'file' : 'files'} added.');
    } catch (e) {
      _failed(e);
    }
    _changed = true; // Also when it failed: some may have been copied.
    unawaited(widget.keepAlive.release('karaoke-zip'));
    if (mounted) setState(() => _copying = false);
  }

  Future<void> _deleteZip() async {
    try {
      await (widget.delete ?? (path) => File(path).delete())(widget.path);
      if (mounted) Navigator.pop(context, _changed);
    } catch (e) {
      logProblem('karaoke zip: deleting it', e);
      if (mounted) {
        setState(() {
          _said = 'The files were added, but the zip could not be deleted. Delete it with a file manager.';
          _whole = false;
        });
      }
    }
  }

  int get _zipSize {
    try {
      return File(widget.path).lengthSync();
    } catch (_) {
      return 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final dim = Theme.of(context).textTheme.bodySmall;
    final Widget content;
    final List<Widget> actions;
    final close = TextButton(key: const Key('kzip-close'), onPressed: () => Navigator.pop(context, _changed), child: const Text('Close'));
    if (_copying) {
      content = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        LinearProgressIndicator(value: _part),
        const SizedBox(height: 12),
        Text(_stop ? 'Stopping...' : 'Copying: ${(_part * 100).floor()}% of ${sizeSaid(plan!.bytes)}', key: const Key('kzip-progress')),
      ]);
      actions = [TextButton(key: const Key('kzip-stop'), onPressed: _stop ? null : () => setState(() => _stop = true), child: const Text('Stop'))];
    } else if (_said case final said?) {
      content = Text(_whole ? '$said\n\nThe zip is no longer needed. Delete it to free ${sizeSaid(_zipSize)}?' : said, key: const Key('kzip-said'));
      actions = [
        if (_whole) ...[
          TextButton(key: const Key('kzip-delete'), onPressed: _deleteZip, child: const Text('Delete the zip')),
          TextButton(key: const Key('kzip-keep'), onPressed: () => Navigator.pop(context, _changed), child: const Text('Keep it')),
        ] else
          close,
      ];
    } else if (plan == null) {
      content = const Row(children: [SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 16), Expanded(child: Text('Looking inside...'))]);
      actions = const [];
    } else if (plan.add.isEmpty) {
      content = Text(plan.kept > 0 ? 'You already have all the karaoke files in it.' : 'There are no karaoke files in that zip.', key: const Key('kzip-nothing'));
      actions = [close];
    } else {
      final kept = plan.kept, unknown = plan.unknown;
      content = SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final e in plan.folders.entries) Text('• ${karaokeFolders[e.key]}${e.value > 1 && e.key != 'DATA' ? ' (${e.value} files)' : ''}'),
          const SizedBox(height: 12),
          Text('It needs ${sizeSaid(plan.bytes)} of free space.'),
          if (kept > 0) Text('$kept ${kept == 1 ? 'file is' : 'files are'} already on this phone, and ${kept == 1 ? 'stays as it is' : 'stay as they are'}.', style: dim),
          if (unknown > 0) Text('$unknown other ${unknown == 1 ? 'file is' : 'files are'} left out.', style: dim),
        ]),
      );
      actions = [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(key: const Key('kzip-add'), onPressed: _add, child: const Text('Add')),
      ];
    }
    return PopScope(
      canPop: !_copying,
      child: AlertDialog(
        title: Text(_whole ? 'Karaoke files added' : 'Add karaoke files'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!_whole) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(p.basename(widget.path), style: dim)),
            Flexible(child: content),
          ]),
        ),
        actions: actions,
      ),
    );
  }
}
