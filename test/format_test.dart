import 'package:flutter_test/flutter_test.dart';
import 'package:remote_tunes/core/format.dart';

void main() {
  test('sizes', () {
    expect(formatBytes(500), '0 KB');
    expect(formatBytes(2048), '2 KB');
    expect(formatBytes(5 * 1024 * 1024), '5 MB');
    expect(formatBytes(5 * 1024 * 1024 + 512 * 1024, mbDecimals: 1), '5.5 MB');
    expect(formatBytes(3 * 1024 * 1024 * 1024), '3.0 GB');
    expect(formatBytes(3 * 1024 * 1024 * 1024, gbDecimals: 2), '3.00 GB');
  });

  test('dates', () {
    final d = DateTime(2026, 1, 5, 7, 3);
    expect(twoDigits(7), '07');
    expect(formatDay(d), '2026-01-05');
    expect(formatDayTime(d), '2026-01-05 07:03');
  });
}
