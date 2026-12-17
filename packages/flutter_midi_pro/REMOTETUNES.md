# RemoteTunes' copy of flutter_midi_pro 4.0.17

Copied from pub.dev (MIT, see LICENSE) so that the TV's sound settings can reach FluidSynth. Changed here:

- `init()` takes `periods` (FluidSynth's `audio.periods`, 2 to 16; it was fixed at 4) and `path` (0 oboe LowLatency as
  before, 1 oboe performance mode None, 2 oboe PowerSaving, 3 OpenSL ES), through the method channel, the Kotlin plugin
  and `native-lib.cpp`. A change of either starts the engine again, as a change of the sample rate does.

Everything else is as published. FluidSynth itself is still downloaded at build time by `android/build.gradle`.
