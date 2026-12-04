/// Something that makes sound a piece at a time, from the start, to be written to a file or fed to the speaker as it
/// plays: a journey (see `ambience_journey_synth.dart`) or an imported SBG session (`ambience_sbg_synth.dart`).
library;

import 'dart:typed_data';

abstract class PcmSynth {
  /// 1 (mono) or 2 (stereo).
  int get channels;

  /// Frames a second.
  int get rate;

  double get totalSeconds;

  /// How many frames the whole sound has.
  int get totalFrames;

  /// How many frames have been made.
  int get made;
  bool get done;

  /// The next [frames] frames (fewer at the end), as little-endian 16-bit samples.
  Uint8List next(int frames);
}
