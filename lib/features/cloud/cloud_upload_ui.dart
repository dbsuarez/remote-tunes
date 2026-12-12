import 'package:flutter/material.dart';

import '../../core/screen_awake.dart';
import '../../core/format.dart';
import 'cloud_models.dart';
import 'cloud_service.dart';
import 'r2_client.dart' show R2Exception;

/// Uploads [uploads] behind a progress window with a Stop button, then shows what happened. Shared by
/// the phone (songs picked in the Library) and the web page (songs picked from the computer). [note]
/// is shown in the result (for example "duplicates were not checked").
Future<void> runCloudUpload(
  BuildContext context,
  CloudLibraryService service,
  List<CloudUpload> uploads, {
  String? note,
}) async {
  final progress = ValueNotifier<({int done, int total, String? name})>((done: 0, total: uploads.length, name: null));
  var stop = false;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        scrollable: true, // a phone on its side is low
        title: const Text('Uploading'),
        content: ValueListenableBuilder(
          valueListenable: progress,
          // A fixed size, so the window does not jump as the names change length (as when music is added).
          builder: (context, p, _) => SizedBox(
            key: const Key('upload-box'),
            width: 280,
            height: 76,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(value: p.total == 0 ? null : p.done / p.total),
                const SizedBox(height: 12),
                Text('${p.done} of ${p.total}', key: const Key('upload-progress'), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                SizedBox(
                  height: 20,
                  child: Text(
                    p.name ?? '',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [TextButton(key: const Key('upload-stop'), onPressed: () => stop = true, child: const Text('Stop'))],
      ),
    ),
  );
  CloudUploadResult? result;
  try {
    // The screen stays on, so the phone does not lock and stall the upload.
    result = await ScreenAwake.during(() => service.upload(
          uploads,
          cancelled: () => stop,
          onProgress: (d, t, n) => progress.value = (done: d, total: t, name: n),
        ));
  } catch (_) {
    result = null;
  }
  if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  progress.dispose();
  if (!context.mounted) return;
  final r = result;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(r == null ? 'The upload failed' : 'Uploaded ${r.uploaded.length} song${r.uploaded.length == 1 ? '' : 's'}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (r == null) const Text('Something went wrong. What went up is kept; try again.'),
            if (r != null) Text('${(r.bytes / (1024 * 1024)).toStringAsFixed(1)} MB sent.'),
            if (r?.stoppedBecause != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(r!.stoppedBecause!, key: const Key('upload-stopped'))),
            if (r != null && r.failed.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('${r.failed.length} failed:', style: Theme.of(ctx).textTheme.labelLarge),
              for (final f in r.failed.take(8)) Text(f, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
            if (note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(note)),
          ],
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );
}

/// What is in the cloud now, to see which songs are there already; [note] says so when it could not be looked at (the upload goes on,
/// only without the duplicate check).
Future<({CloudCatalog catalog, String? note})> catalogForUpload(CloudLibraryService service) async {
  try {
    return (catalog: await service.fetchCatalog(), note: null);
  } on R2Exception catch (e) {
    return (catalog: const CloudCatalog(), note: 'Could not look at what is in the cloud (${e.message}) so duplicates are not checked.');
  }
}

/// Tells that uploading needs the R2 keys. [where] is where they are kept ("this phone", "this browser"). With [offerSettings] there
/// is a button to the settings, and this gives true when it was pressed.
Future<bool> showUploadKeysNeeded(BuildContext context, {required String where, String? how, bool offerSettings = false}) async {
  final open = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Set up uploading first'),
      content: Text('Uploading needs your Cloudflare R2 keys (kept on $where only). ${how ?? 'Open the Cloud Library settings to add them.'}'),
      actions: [
        if (offerSettings) TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
        FilledButton(
          key: offerSettings ? const Key('upload-open-settings') : null,
          onPressed: () => Navigator.pop(ctx, offerSettings),
          child: Text(offerSettings ? 'Open the settings' : 'OK'),
        ),
      ],
    ),
  );
  return open == true;
}

/// The bottom of a review: how many songs and how big, and a warning when the free 10 GB would be passed.
class UploadReviewFooter extends StatelessWidget {
  const UploadReviewFooter({super.key, required this.count, required this.bytes, required this.cloudBytes, required this.totalKey, required this.overKey});

  final int count;
  final int bytes;

  /// What the cloud already holds.
  final int cloudBytes;
  final Key totalKey;
  final Key overKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Text('$count song${count == 1 ? '' : 's'} · ${formatBytes(bytes, mbDecimals: 1, gbDecimals: 2)}', key: totalKey, style: theme.textTheme.titleSmall),
        if (cloudBytes + bytes > cloudFreeBytes)
          Text('That is more than the free 10 GB of R2 storage together with what is already there.', key: overKey, style: TextStyle(color: theme.colorScheme.error)),
      ],
    );
  }
}
