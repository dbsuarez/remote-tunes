#include <jni.h>
#include <fluidsynth.h>
#include <android/log.h>
#include <dlfcn.h>
#include <cstring>
#include <sys/resource.h>
#include <unistd.h>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <map>
#include <mutex>
#include <thread>
#include <vector>

// Single shared engine: one settings + synth + audio driver created on first
// load and kept alive until dispose(). Opening/closing an audio stream per
// soundfont is what caused the audible pop on Android speakers, so loading and
// unloading soundfonts must never touch the audio driver.
//
// Multi-soundfont semantics are preserved by giving each loaded soundfont its
// own block of 16 MIDI channels on a 256-channel synth, so sfId + channel from
// Dart maps to a private channel range exactly like the old one-synth-per-
// soundfont design.

namespace {

constexpr int kChannelsPerSoundfont = 16;
constexpr int kMaxMidiChannels = 256;  // FluidSynth maximum

struct Soundfont {
    int fluidSfId;
    int channelOffset;
};

std::mutex gLock;
fluid_settings_t* gSettings = nullptr;
fluid_synth_t* gSynth = nullptr;
fluid_audio_driver_t* gDriver = nullptr;
std::map<int, Soundfont> gSoundfonts;
int gNextSfId = 1;

// MIDI file player. Events are remapped into the target soundfont's
// 16-channel block, so file channels 0-15 play on that soundfont.
fluid_player_t* gPlayer = nullptr;
std::atomic<int> gPlayerChannelOffset{0};

// Engine creation options, set by init(). Changing them requires recreating
// the engine (they are settings-time values in FluidSynth).
double gSampleRate = 44100.0;
int gPeriodSize = 64;
int gPolyphony = 64;
// RemoteTunes: how many buffers are kept ahead, and the way to Android's sound (0 oboe low latency, 1 oboe plain, 2 oboe power
// saving, 3 OpenSL ES; 4 to 6 our own AAudio stream, low latency / plain / power saving, whose buffer is really period size x
// periods: FluidSynth's oboe driver reads neither, and its OpenSL ES driver keeps 2 periods whatever is asked). A TV box
// crackles at low latency.
int gPeriods = 4;
int gPath = 0;
int gDeviceId = 0;

// --- Our own AAudio output (paths 4 to 6) ---------------------------------------------------------------------------------
// AAudio is Android 8+; this library loads on Android 7, so AAudio is looked up at run time instead of linked.
namespace aa {
struct Builder;
struct Stream;
typedef int32_t (*DataCb)(Stream*, void*, void*, int32_t);
typedef void (*ErrCb)(Stream*, void*, int32_t);
constexpr int32_t kFormatFloat = 2;          // AAUDIO_FORMAT_PCM_FLOAT
constexpr int32_t kSharingShared = 1;        // AAUDIO_SHARING_MODE_SHARED
constexpr int32_t kPerfNone = 10;            // AAUDIO_PERFORMANCE_MODE_NONE
constexpr int32_t kPerfPowerSaving = 11;     // AAUDIO_PERFORMANCE_MODE_POWER_SAVING
constexpr int32_t kPerfLowLatency = 12;      // AAUDIO_PERFORMANCE_MODE_LOW_LATENCY
constexpr int32_t kUsageMedia = 1;           // AAUDIO_USAGE_MEDIA
constexpr int32_t kContentMusic = 2;         // AAUDIO_CONTENT_TYPE_MUSIC
struct Api {
    bool tried = false;
    bool ok = false;
    int32_t (*createStreamBuilder)(Builder**) = nullptr;
    void (*setFormat)(Builder*, int32_t) = nullptr;
    void (*setChannelCount)(Builder*, int32_t) = nullptr;
    void (*setSampleRate)(Builder*, int32_t) = nullptr;
    void (*setPerformanceMode)(Builder*, int32_t) = nullptr;
    void (*setSharingMode)(Builder*, int32_t) = nullptr;
    void (*setDeviceId)(Builder*, int32_t) = nullptr;
    void (*setUsage)(Builder*, int32_t) = nullptr;        // Android 9+: may be missing
    void (*setContentType)(Builder*, int32_t) = nullptr;  // Android 9+: may be missing
    void (*setDataCallback)(Builder*, DataCb, void*) = nullptr;
    void (*setErrorCallback)(Builder*, ErrCb, void*) = nullptr;
    void (*setFramesPerDataCallback)(Builder*, int32_t) = nullptr;
    void (*setBufferCapacityInFrames)(Builder*, int32_t) = nullptr;
    int32_t (*openStream)(Builder*, Stream**) = nullptr;
    int32_t (*deleteBuilder)(Builder*) = nullptr;
    int32_t (*requestStart)(Stream*) = nullptr;
    int32_t (*requestStop)(Stream*) = nullptr;
    int32_t (*close)(Stream*) = nullptr;
    int32_t (*setBufferSizeInFrames)(Stream*, int32_t) = nullptr;
    int32_t (*getBufferSizeInFrames)(Stream*) = nullptr;
    int32_t (*getSampleRate)(Stream*) = nullptr;
    int32_t (*getFramesPerBurst)(Stream*) = nullptr;
};
Api api;

template <typename T>
bool find(void* lib, const char* name, T& out, bool needed = true) {
    out = reinterpret_cast<T>(dlsym(lib, name));
    return out != nullptr || !needed;
}

bool load() {
    if (api.tried) return api.ok;
    api.tried = true;
    void* lib = dlopen("libaaudio.so", RTLD_NOW);
    if (lib == nullptr) return false;
    api.ok = find(lib, "AAudio_createStreamBuilder", api.createStreamBuilder) &&
             find(lib, "AAudioStreamBuilder_setFormat", api.setFormat) &&
             find(lib, "AAudioStreamBuilder_setChannelCount", api.setChannelCount) &&
             find(lib, "AAudioStreamBuilder_setSampleRate", api.setSampleRate) &&
             find(lib, "AAudioStreamBuilder_setPerformanceMode", api.setPerformanceMode) &&
             find(lib, "AAudioStreamBuilder_setSharingMode", api.setSharingMode) &&
             find(lib, "AAudioStreamBuilder_setDeviceId", api.setDeviceId) &&
             find(lib, "AAudioStreamBuilder_setUsage", api.setUsage, false) &&
             find(lib, "AAudioStreamBuilder_setContentType", api.setContentType, false) &&
             find(lib, "AAudioStreamBuilder_setDataCallback", api.setDataCallback) &&
             find(lib, "AAudioStreamBuilder_setErrorCallback", api.setErrorCallback) &&
             find(lib, "AAudioStreamBuilder_setFramesPerDataCallback", api.setFramesPerDataCallback) &&
             find(lib, "AAudioStreamBuilder_setBufferCapacityInFrames", api.setBufferCapacityInFrames) &&
             find(lib, "AAudioStreamBuilder_openStream", api.openStream) &&
             find(lib, "AAudioStreamBuilder_delete", api.deleteBuilder) &&
             find(lib, "AAudioStream_requestStart", api.requestStart) &&
             find(lib, "AAudioStream_requestStop", api.requestStop) &&
             find(lib, "AAudioStream_close", api.close) &&
             find(lib, "AAudioStream_setBufferSizeInFrames", api.setBufferSizeInFrames) &&
             find(lib, "AAudioStream_getBufferSizeInFrames", api.getBufferSizeInFrames) &&
             find(lib, "AAudioStream_getSampleRate", api.getSampleRate) &&
             find(lib, "AAudioStream_getFramesPerBurst", api.getFramesPerBurst);
    return api.ok;
}
}  // namespace aa

aa::Stream* gOwn = nullptr;
// Which stream is the current one (a stream that reports an error after it was replaced is left alone).
int gOwnGeneration = 0;

// Must be called with gLock held. Fades the output to silence and lets the
// driver play a few buffers of zeros before the stream closes. Closing the
// stream while the synth is still sounding (notes, release tails, sustained
// voices) truncates the waveform at a non-zero sample and pops on the
// speaker — the same mechanism as the old per-load pop, but on dispose and
// on re-init after a hot restart.
bool outputReady() { return gDriver != nullptr || gOwn != nullptr; }

void quiesceEngine() {
    if (gSynth == nullptr || !outputReady()) return;
    const float gain = fluid_synth_get_gain(gSynth);
    const int steps = 10;
    for (int i = steps - 1; i >= 0; i--) {
        fluid_synth_set_gain(gSynth, gain * static_cast<float>(i) / steps);
        std::this_thread::sleep_for(std::chrono::milliseconds(3));
    }
    for (int channel = 0; channel < kMaxMidiChannels; channel++) {
        fluid_synth_all_sounds_off(gSynth, channel);
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(20));
}

// Must be called with gLock held. Returns a running engine to its freshly
// initialized state WITHOUT closing the audio stream: stream open/close
// transitions pop on some devices even when the synth is silent, so
// init()/dispose() cycles reuse the running engine. The stream is only
// closed by destroyEngine() (idle timeout or engine detach).
// Must be called with gLock held. Stops and frees the MIDI file player.
void destroyPlayer() {
    if (gPlayer != nullptr) {
        delete_fluid_player(gPlayer);
        gPlayer = nullptr;
    }
}

void resetEngineState() {
    if (gSynth == nullptr) return;
    destroyPlayer();
    quiesceEngine();
    for (auto const& entry : gSoundfonts) {
        fluid_synth_sfunload(gSynth, entry.second.fluidSfId, 0);
    }
    gSoundfonts.clear();
    gNextSfId = 1;
    fluid_synth_system_reset(gSynth);
    fluid_synth_set_gain(gSynth, 1.0f);
}

// Our own stream's sound, on AAudio's thread (no lock: FluidSynth guards its synth itself): the synth renders straight into it (the MIDI player's clock is
// driven by these calls, as with FluidSynth's own drivers). The stream is always closed before the synth goes.
int32_t ownRender(aa::Stream*, void*, void* audio, int32_t frames) {
    float* out = static_cast<float*>(audio);
    fluid_synth_t* synth = gSynth;
    if (synth == nullptr) {
        memset(out, 0, sizeof(float) * 2 * frames);
    } else {
        fluid_synth_write_float(synth, frames, out, 0, 2, out, 1, 2);
    }
    return 0;  // AAUDIO_CALLBACK_RESULT_CONTINUE
}

// Must be called with gLock held.
void closeOwn() {
    if (gOwn == nullptr) return;
    gOwnGeneration++;
    aa::api.requestStop(gOwn);
    aa::api.close(gOwn);
    gOwn = nullptr;
}

bool openOutput();

// AAudio says the stream is gone (an HDMI or Bluetooth change): it may not be reopened from its own thread.
void ownError(aa::Stream*, void* user, int32_t error) {
    const int generation = static_cast<int>(reinterpret_cast<intptr_t>(user));
    std::thread([generation, error]() {
        std::lock_guard<std::mutex> lock(gLock);
        if (gOwn == nullptr || generation != gOwnGeneration || gSynth == nullptr) return;
        __android_log_print(ANDROID_LOG_WARN, "flutter_midi_pro", "AAudio stream lost (%d): opening it again", error);
        closeOwn();
        openOutput();
    }).detach();
}

// Must be called with gLock held. Our own AAudio stream for paths 4 to 6; false when this device has none to give.
bool openOwn() {
    if (!aa::load()) return false;
    aa::Builder* builder = nullptr;
    if (aa::api.createStreamBuilder(&builder) != 0 || builder == nullptr) return false;
    const int32_t perf = gPath == 4 ? aa::kPerfLowLatency : gPath == 5 ? aa::kPerfNone : aa::kPerfPowerSaving;
    const int32_t want = gPeriodSize * gPeriods;
    aa::api.setFormat(builder, aa::kFormatFloat);
    aa::api.setChannelCount(builder, 2);
    aa::api.setSampleRate(builder, static_cast<int32_t>(gSampleRate));
    aa::api.setPerformanceMode(builder, perf);
    aa::api.setSharingMode(builder, aa::kSharingShared);
    if (gDeviceId > 0) aa::api.setDeviceId(builder, gDeviceId);
    if (aa::api.setUsage != nullptr) aa::api.setUsage(builder, aa::kUsageMedia);
    if (aa::api.setContentType != nullptr) aa::api.setContentType(builder, aa::kContentMusic);
    aa::api.setFramesPerDataCallback(builder, gPeriodSize);
    aa::api.setBufferCapacityInFrames(builder, want);
    const int generation = gOwnGeneration + 1;
    aa::api.setDataCallback(builder, ownRender, nullptr);
    aa::api.setErrorCallback(builder, ownError, reinterpret_cast<void*>(static_cast<intptr_t>(generation)));
    aa::Stream* stream = nullptr;
    const int32_t opened = aa::api.openStream(builder, &stream);
    aa::api.deleteBuilder(builder);
    if (opened != 0 || stream == nullptr) {
        __android_log_print(ANDROID_LOG_WARN, "flutter_midi_pro", "AAudio stream not opened (%d)", opened);
        return false;
    }
    const int32_t got = aa::api.setBufferSizeInFrames(stream, want);
    if (aa::api.requestStart(stream) != 0) {
        aa::api.close(stream);
        return false;
    }
    gOwnGeneration = generation;
    gOwn = stream;
    __android_log_print(ANDROID_LOG_INFO, "flutter_midi_pro",
                        "Own AAudio stream: mode %d, %d Hz, %d frames a callback, buffer %d of %d asked (burst %d)", perf,
                        aa::api.getSampleRate(stream), gPeriodSize, got < 0 ? aa::api.getBufferSizeInFrames(stream) : got, want,
                        aa::api.getFramesPerBurst(stream));
    return true;
}

// Must be called with gLock held, the synth made. Our own stream for paths 4 to 6, else FluidSynth's oboe driver with the
// same hurry, else its OpenSL ES driver.
bool openOutput() {
    if (gPath >= 4 && openOwn()) return true;
    const int oboePath = gPath >= 4 ? gPath - 4 : gPath;
    // Prefer oboe (AAudio): OpenSLES tends to click when the stream starts.
    // The synth is silent at this point, so the one-time stream open is clean.
    fluid_settings_setstr(gSettings, "audio.driver", oboePath == 3 ? "opensles" : "oboe");
    fluid_settings_setstr(gSettings, "audio.oboe.performance-mode", oboePath == 1 ? "None" : oboePath == 2 ? "PowerSaving" : "LowLatency");
    fluid_settings_setint(gSettings, "audio.oboe.id", gDeviceId);
    // Stream disconnect recovery: when the OS reclaims the audio stream
    // (backgrounding, headphone/route change, emulator reclaiming the device)
    // the oboe driver reopens and restarts the stream instead of going silent.
    // "Reconnect" is FluidSynth's default, but set it explicitly so playback
    // keeps self-healing regardless of the bundled FluidSynth version.
    fluid_settings_setstr(gSettings, "audio.oboe.error-recovery-mode", "Reconnect");
    gDriver = new_fluid_audio_driver(gSettings, gSynth);
    if (gDriver == nullptr) {
        fluid_settings_setstr(gSettings, "audio.driver", "opensles");
        gDriver = new_fluid_audio_driver(gSettings, gSynth);
    }
    return gDriver != nullptr;
}

// Must be called with gLock held.
void closeOutput() {
    closeOwn();
    if (gDriver != nullptr) {
        delete_fluid_audio_driver(gDriver);
        gDriver = nullptr;
    }
}

void destroyEngine() {
    destroyPlayer();
    quiesceEngine();
    closeOutput();
    if (gSynth != nullptr) {
        delete_fluid_synth(gSynth);
        gSynth = nullptr;
    }
    if (gSettings != nullptr) {
        delete_fluid_settings(gSettings);
        gSettings = nullptr;
    }
    gSoundfonts.clear();
    gNextSfId = 1;
}

// Must be called with gLock held, with no engine alive.
bool createEngine() {
    gSettings = new_fluid_settings();
    fluid_settings_setnum(gSettings, "synth.gain", 1.0);
    fluid_settings_setint(gSettings, "audio.period-size", gPeriodSize);
    fluid_settings_setint(gSettings, "audio.periods", gPeriods);
    fluid_settings_setint(gSettings, "audio.realtime-prio", 99);
    fluid_settings_setnum(gSettings, "synth.sample-rate", gSampleRate);
    // Polyphony is shared by all soundfonts on the single synth.
    fluid_settings_setint(gSettings, "synth.polyphony", gPolyphony);
    fluid_settings_setint(gSettings, "synth.midi-channels", kMaxMidiChannels);
    // FluidSynth activates its reverb and chorus modules by default; start
    // them disabled so every platform sounds identical (dry) until
    // setReverb/setChorus are called.
    fluid_settings_setint(gSettings, "synth.reverb.active", 0);
    fluid_settings_setint(gSettings, "synth.chorus.active", 0);
    gSynth = new_fluid_synth(gSettings);
    if (gSynth == nullptr) {
        destroyEngine();
        return false;
    }
    if (!openOutput()) {
        destroyEngine();
        return false;
    }
    return true;
}

// Must be called with gLock held.
int allocateChannelOffset() {
    for (int offset = 0; offset + kChannelsPerSoundfont <= kMaxMidiChannels;
         offset += kChannelsPerSoundfont) {
        bool used = false;
        for (auto const& entry : gSoundfonts) {
            if (entry.second.channelOffset == offset) {
                used = true;
                break;
            }
        }
        if (!used) {
            return offset;
        }
    }
    return -1;
}

bool validChannel(jint channel) {
    return channel >= 0 && channel < kChannelsPerSoundfont;
}

// MIDI file player callback: runs on the player thread. Remaps channel
// messages into the target soundfont's channel block before handing them to
// the synth. gSynth outlives gPlayer (the player is always destroyed first),
// so the unlocked access is safe.
int handlePlayerEvent(void* data, fluid_midi_event_t* event) {
    int type = fluid_midi_event_get_type(event);
    if (type >= 0x80 && type < 0xF0) {
        fluid_midi_event_set_channel(
            event, gPlayerChannelOffset.load() + fluid_midi_event_get_channel(event));
    }
    return fluid_synth_handle_midi_event(gSynth, event);
}

double clampDouble(double value, double lo, double hi) {
    if (value < lo) return lo;
    if (value > hi) return hi;
    return value;
}

// ---------------------------------------------------------------------------
// Native scheduler
// ---------------------------------------------------------------------------
//
// Dart-side timing (Timer + platform channel round-trip) is jittery: a Timer
// firing at the right time does not guarantee the note-on reaches the native
// side (and therefore the synth) at that instant, because the method channel
// message is dispatched through the Android main thread, which may be busy
// (view work, GC, input dispatch). This is most audible in latency
// calibration, which measures exactly that gap ("tempo speeding up/slowing
// down" — user report 2026-07-25).
//
// The scheduler below runs entirely on its own background thread with a
// monotonic clock, independent of the Dart isolate and the Android main
// thread. Two entry points cover every current use case:
//   - startPatternLoop/stopPatternLoop: a repeating measure of beat offsets
//     (metronome — calibration's single beat, or rhythm/melody's beat groups
//     including uneven aksak groupings). Runs until explicitly stopped.
//   - scheduleNote: a single note-on/note-off at a future instant (rhythm/
//     melody stimulus playback, latency-calibration probe tones).
// Both reuse gLock/gSynth for the actual FluidSynth calls, so they interleave
// safely with the existing synchronous playNote/stopNote JNI calls.

std::mutex gSchedLock;
std::condition_variable gSchedCv;
std::atomic<uint64_t> gSchedGeneration{0};

// Android's default thread nice value (0) is subject to the OS scheduler's
// normal contention/power-saving policies (some OEM skins — e.g. MIUI, the
// device this bug was reported on — throttle background app threads more
// aggressively than stock Android). Oboe's own audio callback thread is
// already boosted by the audio framework, which is why plain note playback
// never showed this; our scheduler threads are ordinary app threads and get
// no such boost automatically. -16 matches Android's ANDROID_PRIORITY_AUDIO
// convention; best-effort only (silently ignored if the OS denies it — no
// CAP_SYS_NICE on some configurations), but on typical app cpusets a negative
// nice value is honored without special permission.
constexpr int kAudioThreadPriority = -16;

void raiseThreadPriority() {
    setpriority(PRIO_PROCESS, gettid(), kAudioThreadPriority);
}

// Pattern-loop state (guarded by gSchedLock).
bool gPatternRunning = false;
std::thread gPatternThread;
std::vector<int64_t> gPatternOffsetsUs;
std::vector<uint8_t> gPatternAccents;
int64_t gPatternMeasureUs = 0;
int gPatternChannel = 0;
int gPatternKey = 0;
int gPatternAccentKey = 0;
int gPatternVelocity = 0;
int64_t gPatternTickUs = 0;
int gPatternSfId = 0;

void playAndReleaseNote(int channel, int key, int velocity, int sfId, int64_t tickUs, uint64_t myGeneration) {
    {
        std::lock_guard<std::mutex> lock(gLock);
        auto it = gSoundfonts.find(sfId);
        if (it != gSoundfonts.end() && validChannel(channel)) {
            fluid_synth_noteon(gSynth, it->second.channelOffset + channel, key, velocity);
        }
    }
    // Short, fixed note-off delay (percussive tick); does not need scheduler
    // precision — the onset (already played above) is what calibration/tempo
    // perception cares about. Interruptible so stop doesn't block on it.
    {
        std::unique_lock<std::mutex> lock(gSchedLock);
        gSchedCv.wait_for(lock, std::chrono::microseconds(tickUs),
                          [myGeneration] { return gSchedGeneration.load() != myGeneration; });
    }
    if (gSchedGeneration.load() != myGeneration) return;
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it != gSoundfonts.end() && validChannel(channel)) {
        fluid_synth_noteoff(gSynth, it->second.channelOffset + channel, key);
    }
}

void patternLoopThreadFn(uint64_t myGeneration) {
    raiseThreadPriority();
    using clock = std::chrono::steady_clock;
    const auto start = clock::now();
    // Local copies (set before the thread starts; safe to read without a lock
    // for the thread's lifetime since startPatternLoop only mutates them
    // before spawning a new thread with a new generation).
    const auto offsets = gPatternOffsetsUs;
    const auto accents = gPatternAccents;
    const auto measureUs = gPatternMeasureUs;
    const int channel = gPatternChannel;
    const int key = gPatternKey;
    const int accentKey = gPatternAccentKey;
    const int velocity = gPatternVelocity;
    const int64_t tickUs = gPatternTickUs;
    const int sfId = gPatternSfId;
    if (offsets.empty() || measureUs <= 0) return;

    uint64_t measureIndex = 0;
    while (gSchedGeneration.load() == myGeneration) {
        for (size_t i = 0; i < offsets.size(); i++) {
            const auto targetTime =
                start + std::chrono::microseconds(measureIndex * static_cast<uint64_t>(measureUs) + offsets[i]);
            std::unique_lock<std::mutex> lock(gSchedLock);
            gSchedCv.wait_until(lock, targetTime,
                               [myGeneration] { return gSchedGeneration.load() != myGeneration; });
            if (gSchedGeneration.load() != myGeneration) return;
            lock.unlock();
            // Diagnostic only: how late (us) the OS scheduler actually woke this
            // thread vs. the intended beat instant. If a user reports arrhythmic
            // playback again, `adb logcat -s MidiProSched` on a >5ms line pinpoints
            // whether it's still an OS-scheduling problem (vs. a logic bug).
            const auto lateUs = std::chrono::duration_cast<std::chrono::microseconds>(
                                     clock::now() - targetTime).count();
            if (lateUs > 5000) {
                __android_log_print(ANDROID_LOG_WARN, "MidiProSched",
                                     "pattern beat %zu late by %lldus", i, (long long)lateUs);
            }
            const bool accented = i < accents.size() && accents[i];
            playAndReleaseNote(channel, accented ? accentKey : key, velocity, sfId, tickUs, myGeneration);
        }
        measureIndex++;
    }
}

// Single scheduled note (fire at [delayUs] from now, auto-release after
// [durationUs]); used for one-shot stimulus/probe playback so it does not
// depend on Dart Timer + platform-channel jitter either.
void scheduledNoteThreadFn(int64_t delayUs, int channel, int key, int velocity, int64_t durationUs,
                            int sfId, uint64_t myGeneration) {
    raiseThreadPriority();
    using clock = std::chrono::steady_clock;
    const auto targetTime = clock::now() + std::chrono::microseconds(delayUs);
    {
        std::unique_lock<std::mutex> lock(gSchedLock);
        gSchedCv.wait_until(lock, targetTime,
                           [myGeneration] { return gSchedGeneration.load() != myGeneration; });
    }
    if (gSchedGeneration.load() != myGeneration) return;
    const auto lateUs = std::chrono::duration_cast<std::chrono::microseconds>(
                             clock::now() - targetTime).count();
    if (lateUs > 5000) {
        __android_log_print(ANDROID_LOG_WARN, "MidiProSched",
                             "scheduled note late by %lldus", (long long)lateUs);
    }
    playAndReleaseNote(channel, key, velocity, sfId, durationUs, myGeneration);
}

// Must be called with gSchedLock held. Stops any running pattern loop and
// wakes any in-flight scheduledNote waits (they check generation and bail).
//
// MUST NOT be called while gLock is held: the pattern/scheduled-note threads
// briefly acquire gLock (in playAndReleaseNote) before checking gSchedLock/
// generation, so joining them while holding gLock can deadlock.
void stopSchedulerLocked(std::unique_lock<std::mutex>& lock) {
    gSchedGeneration.fetch_add(1);
    gSchedCv.notify_all();
    bool wasRunning = gPatternRunning;
    gPatternRunning = false;
    lock.unlock();
    gSchedCv.notify_all();  // wake any thread already past the lock check
    if (wasRunning && gPatternThread.joinable()) {
        gPatternThread.join();
    }
    lock.lock();
}

// Public helper: stop the scheduler without requiring gSchedLock to already be
// held. Callers that also need gLock (dispose/shutdown) MUST call this BEFORE
// acquiring gLock (see stopSchedulerLocked's deadlock note).
void stopScheduler() {
    std::unique_lock<std::mutex> lock(gSchedLock);
    stopSchedulerLocked(lock);
}

}  // namespace

extern "C" JNIEXPORT int JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_init(JNIEnv* env, jclass clazz, jint sampleRate, jint bufferSize, jint polyphony, jint periods, jint path) {
    std::lock_guard<std::mutex> lock(gLock);
    double newSampleRate = clampDouble(sampleRate, 8000.0, 96000.0);
    int newPeriodSize = bufferSize < 64 ? 64 : (bufferSize > 8192 ? 8192 : bufferSize);
    int newPolyphony = polyphony < 1 ? 1 : (polyphony > 65535 ? 65535 : polyphony);
    int newPeriods = periods < 2 ? 2 : (periods > 16 ? 16 : periods);
    int newPath = path < 0 || path > 6 ? 0 : path;
    bool sameConfig = newSampleRate == gSampleRate && newPeriodSize == gPeriodSize &&
                      newPolyphony == gPolyphony && newPeriods == gPeriods && newPath == gPath;
    if (outputReady() && sameConfig) {
        // A warm engine left by a previous dispose() or a hot restart: reuse
        // it instead of closing and reopening the audio stream.
        resetEngineState();
        return 0;
    }
    gSampleRate = newSampleRate;
    gPeriodSize = newPeriodSize;
    gPolyphony = newPolyphony;
    gPeriods = newPeriods;
    gPath = newPath;
    destroyEngine();  // clear any partial or differently-configured engine
    return createEngine() ? 0 : -1;
}

extern "C" JNIEXPORT int JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_loadSoundfont(JNIEnv* env, jclass clazz, jstring path, jint bank, jint program) {
    std::lock_guard<std::mutex> lock(gLock);
    if (!outputReady()) {
        return -2;  // not initialized
    }
    int channelOffset = allocateChannelOffset();
    if (channelOffset < 0) {
        return -1;
    }
    const char *nativePath = env->GetStringUTFChars(path, nullptr);
    int fluidSfId = fluid_synth_sfload(gSynth, nativePath, 0);
    env->ReleaseStringUTFChars(path, nativePath);
    if (fluidSfId == FLUID_FAILED) {
        return -1;
    }
    for (int i = 0; i < kChannelsPerSoundfont; i++) {
        int channel = channelOffset + i;
        // Channel 9 of each block is a drum channel, matching the default
        // layout of a standalone 16-channel synth.
        fluid_synth_set_channel_type(gSynth, channel,
                                     i == 9 ? CHANNEL_TYPE_DRUM : CHANNEL_TYPE_MELODIC);
        fluid_synth_program_select(gSynth, channel, fluidSfId, bank, program);
    }
    int sfId = gNextSfId++;
    gSoundfonts[sfId] = Soundfont{fluidSfId, channelOffset};
    return sfId;
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_selectInstrument(JNIEnv* env, jclass clazz, jint sfId, jint channel, jint bank, jint program) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    fluid_synth_program_select(gSynth, it->second.channelOffset + channel,
                               it->second.fluidSfId, bank, program);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_playNote(JNIEnv* env, jclass clazz, jint channel, jint key, jint velocity, jint sfId) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    fluid_synth_noteon(gSynth, it->second.channelOffset + channel, key, velocity);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_stopNote(JNIEnv* env, jclass clazz, jint channel, jint key, jint sfId) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    fluid_synth_noteoff(gSynth, it->second.channelOffset + channel, key);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_stopAllNotes(JNIEnv* env, jclass clazz, jint sfId) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end()) return;
    for (int i = 0; i < kChannelsPerSoundfont; i++) {
        int channel = it->second.channelOffset + i;
        fluid_synth_cc(gSynth, channel, 64, 0);  // Sustain off
        fluid_synth_all_sounds_off(gSynth, channel);  // Instant cut
    }
}

// Starts (replacing any running one) a repeating pattern loop entirely on a
// dedicated native thread: [offsetsUs] are onset times within one measure
// (microseconds from the measure start; supports uneven aksak groupings),
// [accents] marks which of those onsets use accentKey instead of key,
// [measureUs] is the measure length. Runs until stopPatternLoop().
extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_startPatternLoop(
    JNIEnv* env, jclass clazz, jlongArray offsetsUs, jbooleanArray accents, jlong measureUs,
    jint channel, jint key, jint accentKey, jint velocity, jlong tickUs, jint sfId) {
    const jsize count = env->GetArrayLength(offsetsUs);
    std::vector<int64_t> offsets(count);
    std::vector<uint8_t> accentFlags(count);
    {
        std::vector<jlong> raw(count);
        env->GetLongArrayRegion(offsetsUs, 0, count, raw.data());
        for (jsize i = 0; i < count; i++) offsets[i] = raw[i];
        std::vector<jboolean> rawAccents(count);
        env->GetBooleanArrayRegion(accents, 0, count, rawAccents.data());
        for (jsize i = 0; i < count; i++) accentFlags[i] = rawAccents[i] != 0;
    }

    stopScheduler();  // join any previous loop before reassigning state
    std::unique_lock<std::mutex> lock(gSchedLock);
    gPatternOffsetsUs = std::move(offsets);
    gPatternAccents = std::move(accentFlags);
    gPatternMeasureUs = measureUs;
    gPatternChannel = channel;
    gPatternKey = key;
    gPatternAccentKey = accentKey;
    gPatternVelocity = velocity;
    gPatternTickUs = tickUs;
    gPatternSfId = sfId;
    gPatternRunning = true;
    const uint64_t myGeneration = gSchedGeneration.load();
    gPatternThread = std::thread(patternLoopThreadFn, myGeneration);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_stopPatternLoop(JNIEnv* env, jclass clazz) {
    stopScheduler();
}

// Schedules a single note [delayUs] from now, held for [durationUs], entirely
// on a detached native thread (no Dart Timer / platform-channel dependency —
// used by rhythm/melody stimulus playback and voice-latency probe tones).
extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_scheduleNote(
    JNIEnv* env, jclass clazz, jlong delayUs, jint channel, jint key, jint velocity,
    jlong durationUs, jint sfId) {
    const uint64_t myGeneration = gSchedGeneration.load();
    std::thread(scheduledNoteThreadFn, static_cast<int64_t>(delayUs), channel, key, velocity,
                static_cast<int64_t>(durationUs), sfId, myGeneration)
        .detach();
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_controlChange(JNIEnv* env, jclass clazz, jint sfId, jint channel, jint controller, jint value) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    fluid_synth_cc(gSynth, it->second.channelOffset + channel, controller, value);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_pitchBend(JNIEnv* env, jclass clazz, jint sfId, jint channel, jint value) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    if (value < 0) value = 0;
    if (value > 16383) value = 16383;
    fluid_synth_pitch_bend(gSynth, it->second.channelOffset + channel, value);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_setPitchBendRange(JNIEnv* env, jclass clazz, jint sfId, jint channel, jint semitones) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    if (semitones < 0) semitones = 0;
    if (semitones > 72) semitones = 72;  // FluidSynth maximum
    fluid_synth_pitch_wheel_sens(gSynth, it->second.channelOffset + channel, semitones);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_channelPressure(JNIEnv* env, jclass clazz, jint sfId, jint channel, jint value) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    fluid_synth_channel_pressure(gSynth, it->second.channelOffset + channel, value);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_keyPressure(JNIEnv* env, jclass clazz, jint sfId, jint channel, jint key, jint value) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    fluid_synth_key_pressure(gSynth, it->second.channelOffset + channel, key, value);
}

extern "C" JNIEXPORT int JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_setOutputDevice(JNIEnv* env, jclass clazz, jint deviceId) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gSettings == nullptr || gSynth == nullptr) return -1;
    // The oboe driver reads its device id once at creation, so switching
    // devices means recreating the driver (brief output gap; the synth and
    // loaded soundfonts are untouched). deviceId 0 = automatic routing
    // (oboe::kUnspecified) — used to restore the default route.
    closeOutput();
    // The same way to Android's sound as before (RemoteTunes: it was always oboe here, losing the Old path).
    gDeviceId = deviceId;
    if (!openOutput()) {
        // Do not stay silent: fall back to automatic routing (openOutput
        // already ends with the OpenSLES driver, which has no device selection).
        gDeviceId = 0;
        openOutput();
    }
    return outputReady() ? 0 : -1;
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_setMasterGain(JNIEnv* env, jclass clazz, jfloat gain) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gSynth == nullptr) return;
    if (gain < 0.0f) gain = 0.0f;
    if (gain > 10.0f) gain = 10.0f;  // FluidSynth maximum
    fluid_synth_set_gain(gSynth, gain);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_panic(JNIEnv* env, jclass clazz) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gSynth == nullptr) return;
    // Kill everything on every loaded soundfont without touching the selected
    // presets: sustain off, all sounds off, pitch bend recentered.
    for (auto const& entry : gSoundfonts) {
        for (int i = 0; i < kChannelsPerSoundfont; i++) {
            int channel = entry.second.channelOffset + i;
            fluid_synth_cc(gSynth, channel, 64, 0);
            fluid_synth_all_sounds_off(gSynth, channel);
            fluid_synth_pitch_bend(gSynth, channel, 8192);
        }
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_sendMidiEvent(JNIEnv* env, jclass clazz, jint sfId, jint status, jint data1, jint data2) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    int channel = status & 0x0F;
    if (it == gSoundfonts.end() || !validChannel(channel)) return;
    int mapped = it->second.channelOffset + channel;
    switch (status & 0xF0) {
        case 0x80:
            fluid_synth_noteoff(gSynth, mapped, data1);
            break;
        case 0x90:
            // Note-on with velocity 0 is a note-off by MIDI convention.
            if (data2 == 0) fluid_synth_noteoff(gSynth, mapped, data1);
            else fluid_synth_noteon(gSynth, mapped, data1, data2);
            break;
        case 0xA0:
            fluid_synth_key_pressure(gSynth, mapped, data1, data2);
            break;
        case 0xB0:
            fluid_synth_cc(gSynth, mapped, data1, data2);
            break;
        case 0xC0:
            fluid_synth_program_change(gSynth, mapped, data1);
            break;
        case 0xD0:
            fluid_synth_channel_pressure(gSynth, mapped, data1);
            break;
        case 0xE0:
            fluid_synth_pitch_bend(gSynth, mapped, ((data2 & 0x7F) << 7) | (data1 & 0x7F));
            break;
        default:
            break;
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_setReverb(JNIEnv* env, jclass clazz, jboolean enabled, jdouble roomSize, jdouble damping, jdouble width, jdouble level) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gSynth == nullptr) return;
    fluid_synth_reverb_on(gSynth, -1, enabled ? 1 : 0);
    if (enabled) {
        fluid_synth_set_reverb_group_roomsize(gSynth, -1, clampDouble(roomSize, 0.0, 1.0));
        fluid_synth_set_reverb_group_damp(gSynth, -1, clampDouble(damping, 0.0, 1.0));
        fluid_synth_set_reverb_group_width(gSynth, -1, clampDouble(width, 0.0, 100.0));
        fluid_synth_set_reverb_group_level(gSynth, -1, clampDouble(level, 0.0, 1.0));
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_setChorus(JNIEnv* env, jclass clazz, jboolean enabled, jint voiceCount, jdouble level, jdouble speed, jdouble depth) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gSynth == nullptr) return;
    fluid_synth_chorus_on(gSynth, -1, enabled ? 1 : 0);
    if (enabled) {
        int nr = voiceCount < 0 ? 0 : (voiceCount > 99 ? 99 : voiceCount);
        fluid_synth_set_chorus_group_nr(gSynth, -1, nr);
        fluid_synth_set_chorus_group_level(gSynth, -1, clampDouble(level, 0.0, 10.0));
        fluid_synth_set_chorus_group_speed(gSynth, -1, clampDouble(speed, 0.1, 5.0));
        fluid_synth_set_chorus_group_depth(gSynth, -1, clampDouble(depth, 0.0, 256.0));
    }
}

// Must be called with gLock held. Creates a fresh player bound to the given
// soundfont's channel block. Returns false when the engine is missing.
static bool preparePlayer(int sfId) {
    if (!outputReady()) return false;
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end()) return false;
    destroyPlayer();
    gPlayerChannelOffset.store(it->second.channelOffset);
    gPlayer = new_fluid_player(gSynth);
    if (gPlayer == nullptr) return false;
    fluid_player_set_playback_callback(gPlayer, handlePlayerEvent, nullptr);
    return true;
}

extern "C" JNIEXPORT int JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_loadMidiFile(JNIEnv* env, jclass clazz, jstring path, jint sfId) {
    std::lock_guard<std::mutex> lock(gLock);
    if (!outputReady()) return -2;
    if (!preparePlayer(sfId)) return -1;
    const char *nativePath = env->GetStringUTFChars(path, nullptr);
    int status = fluid_player_add(gPlayer, nativePath);
    env->ReleaseStringUTFChars(path, nativePath);
    if (status == FLUID_FAILED) {
        destroyPlayer();
        return -1;
    }
    return 0;
}

extern "C" JNIEXPORT int JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_loadMidiData(JNIEnv* env, jclass clazz, jbyteArray data, jint sfId) {
    std::lock_guard<std::mutex> lock(gLock);
    if (!outputReady()) return -2;
    if (!preparePlayer(sfId)) return -1;
    jsize length = env->GetArrayLength(data);
    jbyte* bytes = env->GetByteArrayElements(data, nullptr);
    // fluid_player_add_mem copies the buffer, so releasing right after is safe.
    int status = fluid_player_add_mem(gPlayer, bytes, static_cast<size_t>(length));
    env->ReleaseByteArrayElements(data, bytes, JNI_ABORT);
    if (status == FLUID_FAILED) {
        destroyPlayer();
        return -1;
    }
    return 0;
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_playMidi(JNIEnv* env, jclass clazz) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gPlayer != nullptr) fluid_player_play(gPlayer);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_pauseMidi(JNIEnv* env, jclass clazz) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gPlayer == nullptr) return;
    fluid_player_stop(gPlayer);
    // Let held notes release naturally instead of leaving them hanging.
    int offset = gPlayerChannelOffset.load();
    for (int i = 0; i < kChannelsPerSoundfont; i++) {
        fluid_synth_all_notes_off(gSynth, offset + i);
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_stopMidi(JNIEnv* env, jclass clazz) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gPlayer == nullptr) return;
    fluid_player_stop(gPlayer);
    fluid_player_seek(gPlayer, 0);
    int offset = gPlayerChannelOffset.load();
    for (int i = 0; i < kChannelsPerSoundfont; i++) {
        fluid_synth_cc(gSynth, offset + i, 64, 0);
        fluid_synth_all_sounds_off(gSynth, offset + i);
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_seekMidi(JNIEnv* env, jclass clazz, jint tick) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gPlayer != nullptr) fluid_player_seek(gPlayer, tick < 0 ? 0 : tick);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_setMidiTempo(JNIEnv* env, jclass clazz, jdouble factor) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gPlayer != nullptr) {
        fluid_player_set_tempo(gPlayer, FLUID_PLAYER_TEMPO_INTERNAL,
                               clampDouble(factor, 0.01, 10.0));
    }
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_setMidiLoop(JNIEnv* env, jclass clazz, jint count) {
    std::lock_guard<std::mutex> lock(gLock);
    if (gPlayer != nullptr) fluid_player_set_loop(gPlayer, count);
}

extern "C" JNIEXPORT jintArray JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_getMidiPlayerState(JNIEnv* env, jclass clazz) {
    std::lock_guard<std::mutex> lock(gLock);
    jint values[5] = {-1, 0, 0, 0, 0};  // status, currentTick, totalTicks, bpm, ppq
    if (gPlayer != nullptr) {
        values[0] = fluid_player_get_status(gPlayer);
        values[1] = fluid_player_get_current_tick(gPlayer);
        values[2] = fluid_player_get_total_ticks(gPlayer);
        values[3] = fluid_player_get_bpm(gPlayer);
        values[4] = fluid_player_get_division(gPlayer);
    }
    jintArray array = env->NewIntArray(5);
    env->SetIntArrayRegion(array, 0, 5, values);
    return array;
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_unloadSoundfont(JNIEnv* env, jclass clazz, jint sfId) {
    std::lock_guard<std::mutex> lock(gLock);
    auto it = gSoundfonts.find(sfId);
    if (it == gSoundfonts.end()) return;
    // Stop the MIDI player if it is targeting this soundfont's channels.
    if (gPlayer != nullptr && gPlayerChannelOffset.load() == it->second.channelOffset) {
        destroyPlayer();
    }
    for (int i = 0; i < kChannelsPerSoundfont; i++) {
        fluid_synth_all_sounds_off(gSynth, it->second.channelOffset + i);
    }
    // sfunload is a silent, memory-only operation; the audio driver stays up.
    fluid_synth_sfunload(gSynth, it->second.fluidSfId, 0);
    gSoundfonts.erase(it);
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_dispose(JNIEnv* env, jclass clazz) {
    stopScheduler();  // before gLock — see stopSchedulerLocked's deadlock note
    std::lock_guard<std::mutex> lock(gLock);
    // Keep the engine warm (see resetEngineState); the stream is closed
    // later via shutdown() after an idle timeout or on engine detach.
    resetEngineState();
}

extern "C" JNIEXPORT void JNICALL
Java_com_melihhakanpektas_flutter_1midi_1pro_FlutterMidiProPlugin_shutdown(JNIEnv* env, jclass clazz) {
    stopScheduler();  // before gLock — see stopSchedulerLocked's deadlock note
    std::lock_guard<std::mutex> lock(gLock);
    destroyEngine();
}
