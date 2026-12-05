/// Words for numbers, in one place (they were written again in every screen).
library;

/// A size in bytes as text: "12 KB", "3 MB", "1.2 GB". The megabytes show [mbDecimals] decimals, the gigabytes [gbDecimals].
String formatBytes(int bytes, {int mbDecimals = 0, int gbDecimals = 1}) {
  const kb = 1024, mb = 1024 * 1024, gb = 1024 * 1024 * 1024;
  if (bytes < mb) return '${(bytes / kb).round()} KB';
  if (bytes < gb) return '${(bytes / mb).toStringAsFixed(mbDecimals)} MB';
  return '${(bytes / gb).toStringAsFixed(gbDecimals)} GB';
}

/// A number with two digits ("07").
String twoDigits(int n) => n.toString().padLeft(2, '0');

/// A date as 2026-12-05.
String formatDay(DateTime d) => '${d.year}-${twoDigits(d.month)}-${twoDigits(d.day)}';

/// A date and the time as 2026-12-05 14:30.
String formatDayTime(DateTime d) => '${formatDay(d)} ${twoDigits(d.hour)}:${twoDigits(d.minute)}';
