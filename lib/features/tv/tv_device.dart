import 'package:flutter/services.dart';

/// Whether this device is a television, and what to call it. Anywhere else (a phone, a test) it is not.
Future<({bool tv, String name})> tvDeviceInfo() async {
  try {
    final m = await const MethodChannel('remotetunes/tv').invokeMapMethod<String, Object?>('info');
    return (tv: m?['tv'] == true, name: (m?['name'] as String?) ?? 'TV');
  } catch (_) {
    return (tv: false, name: 'TV');
  }
}
