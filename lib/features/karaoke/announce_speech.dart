/// Says a line aloud with the phone's own voice (the next singer is announced). Silent where there is no such voice (tests, the web).
library;

import 'package:flutter/services.dart';

const _speech = MethodChannel('remotetunes/speech');

/// False: there is no voice here.
Future<bool> sayAloud(String text) async {
  try {
    return await _speech.invokeMethod<bool>('say', text) ?? false;
  } catch (_) {
    // No voice here: the announcement is only shown.
    return false;
  }
}
