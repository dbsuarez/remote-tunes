# RemoteTunes' copy of flutter_midi_pro 4.0.17

Copied from pub.dev (MIT, see LICENSE) so that the TV's sound settings can reach FluidSynth. Changed here:

- `init()` takes `periods` (FluidSynth's `audio.periods`, 2 to 16; it was fixed at 4) and `path` (0 oboe LowLatency as
  before, 1 oboe performance mode None, 2 oboe PowerSaving, 3 OpenSL ES), through the method channel, the Kotlin plugin
  and `native-lib.cpp`. A change of either starts the engine again, as a change of the sample rate does.
- Paths 4, 5 and 6 (low latency, None, PowerSaving) play through our own AAudio stream in `native-lib.cpp` (AAudio found at
  run time, so Android 7 still loads the library): its callback is `bufferSize` frames and its buffer `bufferSize x periods`.
  FluidSynth 2.5.6's oboe driver reads neither (the device picks), and its OpenSL ES driver always keeps 2 periods. When the
  stream cannot be opened, FluidSynth's oboe driver with the same mode is used, then OpenSL ES.
- `setOutputDevice` keeps the chosen path (it always went back to oboe).

Everything else is as published. FluidSynth itself is still downloaded at build time by `android/build.gradle`.
