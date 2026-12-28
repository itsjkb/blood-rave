// Live macOS Audio Engine for Blood Rave:
//   1. Primary: macOS 14.2+ CoreAudio Global Process Tap (captures ALL system audio playing on
//      your Mac — Spotify, Apple Music, YouTube, DJ software — even on headphones, zero drivers!)
//   2. Fallback: AudioToolbox AudioQueue default input (Microphone / BlackHole)
// Hardware-accelerated 512-pt Hann-windowed FFT via Apple Accelerate (vDSP).

#include "vj_abi.h"

#import <Accelerate/Accelerate.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/AudioHardware.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define VJ_FFT_LOG2 10
#define VJ_FFT_N (1 << VJ_FFT_LOG2)
#define VJ_FFT_HALF (VJ_FFT_N / 2)
#define VJ_NUM_BUFS 3
#define VJ_AUDIO_STALE_NS    500000000ull   // 500 ms without callbacks -> mark inactive
#define VJ_AUDIO_RESTART_NS 2000000000ull   // 2.0 s stall -> attempt safe restart
#define VJ_AUDIO_COOLDOWN_NS 3000000000ull  // 3.0 s initial cooldown between restart attempts
#define VJ_AUDIO_MAX_BACKOFF_NS 30000000000ull // 30 s backoff ceiling

typedef struct VjAudioEngine {
    // CoreAudio Process Tap state
    AudioObjectID tap_id;
    AudioObjectID agg_device_id;
    AudioDeviceIOProcID io_proc_id;
    bool using_sys_tap;
    bool dev_listener_installed;
    bool ever_started;
    _Atomic uint32_t saw_cb_since_start;
    uint32_t consec_fail_restarts;

    // Fallback AudioQueue (mic) state
    AudioQueueRef queue;
    AudioQueueBufferRef buffers[VJ_NUM_BUFS];
    bool using_mic_queue;

    // Shared FFT state
    FFTSetup fft_setup;
    float window[VJ_FFT_N];
    float ring[VJ_FFT_N];
    uint32_t ring_pos;
    float real_buf[VJ_FFT_HALF];
    float imag_buf[VJ_FFT_HALF];
    float mags[VJ_FFT_HALF];

    VjAudioFrame slots[2];
    _Atomic uint32_t active_slot;
    _Atomic uint32_t running;
    _Atomic uint32_t backend_kind; // 0=none, 1=sys tap, 2=mic
    _Atomic uint32_t device_changed;
    _Atomic uint64_t last_cb_ns;
    _Atomic uint64_t cb_count;
    _Atomic uint64_t nan_clamped;
    _Atomic uint64_t restart_count;
    uint64_t last_restart_attempt_ns;
    uint64_t last_diag_ns;
    bool diag_enabled;
    _Atomic(VjAudioRecordCallback) record_cb;
    double sample_rate;
} VjAudioEngine;

static VjAudioEngine g_audio;

static uint64_t vj_now_ns(void) {
    return clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
}

static bool vj_audio_diag_on(void) {
    static int checked = 0;
    static bool on = false;
    if (!checked) {
        checked = 1;
        const char *env = getenv("BLOODRAVE_DIAG");
        on = (env && env[0] != '\0' && env[0] != '0');
    }
    return on;
}

static OSStatus default_out_changed_cb(
    AudioObjectID inObjectID,
    UInt32 inNumberAddresses,
    const AudioObjectPropertyAddress *inAddresses,
    void *inClientData
) {
    (void)inObjectID; (void)inNumberAddresses; (void)inAddresses;
    VjAudioEngine *eng = (VjAudioEngine *)inClientData;
    atomic_store_explicit(&eng->device_changed, 1u, memory_order_release);
    return noErr;
}

void vj_audio_set_record_cb(VjAudioRecordCallback cb) {
    atomic_store_explicit(&g_audio.record_cb, cb, memory_order_release);
}

double vj_audio_get_sample_rate(void) {
    return g_audio.sample_rate > 1000.0 ? g_audio.sample_rate : 48000.0;
}

static void compute_fft_frame(VjAudioEngine *eng) {
    float windowed[VJ_FFT_N];
    uint32_t pos = eng->ring_pos;
    float sum_sq = 0.0f;
    float peak = 0.0f;
    for (uint32_t i = 0; i < VJ_FFT_N; i++) {
        float s = eng->ring[(pos + i) & (VJ_FFT_N - 1)];
        float a = fabsf(s);
        if (a > peak) peak = a;
        sum_sq += s * s;
        windowed[i] = s * eng->window[i];
    }
    float rms = sqrtf(sum_sq / (float)VJ_FFT_N);

    DSPSplitComplex split = { eng->real_buf, eng->imag_buf };
    vDSP_ctoz((const DSPComplex *)windowed, 2, &split, 1, VJ_FFT_HALF);
    vDSP_fft_zrip(eng->fft_setup, &split, 1, VJ_FFT_LOG2, FFT_FORWARD);
    vDSP_zvmags(&split, 1, eng->mags, 1, VJ_FFT_HALF);

    // 8 logarithmic bands across 48kHz / 1024 (~46.875 Hz per bin):
    // 0: Sub-Kick (47..94 Hz), 1: Kick Punch (94..188 Hz), 2: Low-Mid (188..375 Hz), ...
    static const uint32_t edges[9] = { 1, 2, 4, 8, 16, 32, 64, 128, 511 };
    static const float gain[8] = { 2.0f, 2.3f, 2.5f, 3.0f, 3.6f, 4.4f, 5.4f, 6.8f };

    uint32_t next_slot = 1u - atomic_load_explicit(&eng->active_slot, memory_order_relaxed);
    VjAudioFrame *dst = &eng->slots[next_slot];

    for (int b = 0; b < 8; b++) {
        uint32_t lo = edges[b];
        uint32_t hi = edges[b + 1];
        float acc = 0.0f;
        uint32_t count = (hi > lo) ? (hi - lo) : 1u;
        for (uint32_t k = lo; k < hi; k++) {
            acc += sqrtf(eng->mags[k]) / (float)VJ_FFT_N;
        }
        float avg = (acc / (float)count) * gain[b];
        float norm = log1pf(avg * 10.0f) / log1pf(10.0f);
        if (!isfinite(norm) || norm < 0.0f) norm = 0.0f;
        if (norm > 1.5f) norm = 1.5f;
        dst->bands[b] = norm;
    }

    dst->rms = isfinite(rms) ? rms : 0.0f;
    dst->peak = isfinite(peak) ? peak : 0.0f;
    dst->live_active = 1u;
    dst->backend_kind = atomic_load_explicit(&eng->backend_kind, memory_order_relaxed);
    atomic_store_explicit(&eng->active_slot, next_slot, memory_order_release);
}

static void push_mono_samples(VjAudioEngine *eng, const float *samples, uint32_t count) {
    if (count == 0) return;
    atomic_store_explicit(&eng->last_cb_ns, vj_now_ns(), memory_order_release);
    atomic_store_explicit(&eng->saw_cb_since_start, 1u, memory_order_release);
    atomic_fetch_add_explicit(&eng->cb_count, 1u, memory_order_relaxed);
    VjAudioRecordCallback rcb = atomic_load_explicit(&eng->record_cb, memory_order_acquire);
    if (rcb) {
        rcb(samples, count, eng->sample_rate > 1000.0 ? eng->sample_rate : 48000.0);
    }
    uint64_t bad = 0u;
    for (uint32_t i = 0; i < count; i++) {
        float s = samples[i];
        if (!isfinite(s)) {
            s = 0.0f;
            bad++;
        }
        eng->ring[eng->ring_pos] = s;
        eng->ring_pos = (eng->ring_pos + 1u) & (VJ_FFT_N - 1u);
    }
    if (bad > 0u) {
        atomic_fetch_add_explicit(&eng->nan_clamped, bad, memory_order_relaxed);
    }
    compute_fft_frame(eng);
}

// --- CoreAudio Process Tap IOProc callback (Direct macOS System Audio!) ---
static OSStatus tap_io_proc(
    AudioObjectID inDevice,
    const AudioTimeStamp *inNow,
    const AudioBufferList *inInputData,
    const AudioTimeStamp *inInputTime,
    AudioBufferList *outOutputData,
    const AudioTimeStamp *inOutputTime,
    void *inClientData
) {
    (void)inDevice; (void)inNow; (void)inInputTime; (void)outOutputData; (void)inOutputTime;
    VjAudioEngine *eng = (VjAudioEngine *)inClientData;
    if (!atomic_load_explicit(&eng->running, memory_order_relaxed) || !inInputData) {
        return noErr;
    }
    if (inInputData->mNumberBuffers == 0) {
        return noErr;
    }
    // Mix all available float32 channels cleanly to mono into our ring buffer.
    const AudioBuffer *b0 = &inInputData->mBuffers[0];
    if (!b0->mData || b0->mDataByteSize == 0) {
        return noErr;
    }
    uint32_t ch0 = b0->mNumberChannels > 0 ? b0->mNumberChannels : 1u;
    uint32_t frames = b0->mDataByteSize / (uint32_t)(sizeof(float) * ch0);
    const float *p0 = (const float *)b0->mData;

    if (inInputData->mNumberBuffers == 1 && ch0 == 1) {
        push_mono_samples(eng, p0, frames);
    } else if (inInputData->mNumberBuffers == 1 && ch0 >= 2) {
        float tmp[2048];
        uint32_t off = 0;
        while (off < frames) {
            uint32_t n = frames - off;
            if (n > 2048u) n = 2048u;
            for (uint32_t f = 0; f < n; f++) {
                float sum = 0.0f;
                for (uint32_t c = 0; c < ch0; c++) sum += p0[(off + f) * ch0 + c];
                tmp[f] = sum / (float)ch0;
            }
            push_mono_samples(eng, tmp, n);
            off += n;
        }
    } else {
        uint32_t nb = inInputData->mNumberBuffers;
        float tmp[2048];
        uint32_t off = 0;
        while (off < frames) {
            uint32_t n = frames - off;
            if (n > 2048u) n = 2048u;
            for (uint32_t f = 0; f < n; f++) {
                float sum = 0.0f;
                uint32_t used = 0;
                for (uint32_t bi = 0; bi < nb; bi++) {
                    const AudioBuffer *bi_buf = &inInputData->mBuffers[bi];
                    if (bi_buf->mData && bi_buf->mDataByteSize >= (off + f + 1u) * sizeof(float)) {
                        sum += ((const float *)bi_buf->mData)[off + f];
                        used++;
                    }
                }
                tmp[f] = used > 0 ? (sum / (float)used) : 0.0f;
            }
            push_mono_samples(eng, tmp, n);
            off += n;
        }
    }
    return noErr;
}

static bool try_start_system_audio_tap(VjAudioEngine *eng) {
    if (@available(macOS 14.2, *)) {
        @autoreleasepool {
            CATapDescription *tapDesc = [[CATapDescription alloc] initMonoGlobalTapButExcludeProcesses:@[]];
            tapDesc.name = @"Blood Rave System Audio Tap";
            tapDesc.muteBehavior = CATapUnmuted;
            tapDesc.privateTap = YES;

            AudioObjectID tapID = kAudioObjectUnknown;
            OSStatus st = AudioHardwareCreateProcessTap(tapDesc, &tapID);
            if (st != noErr || tapID == kAudioObjectUnknown) {
                fprintf(stderr, "bloodrave: System Audio Tap unavailable (OSStatus %d)\n", (int)st);
                return false;
            }

            NSString *tapUID = tapDesc.UUID.UUIDString;
            NSString *aggUID = [NSString stringWithFormat:@"com.bloodrave.systap.%@", [NSUUID UUID].UUIDString];

            // Look up default system output device UID so the aggregate device shares its hardware clock.
            AudioObjectID defaultOut = kAudioObjectUnknown;
            UInt32 propSize = sizeof(AudioObjectID);
            AudioObjectPropertyAddress outAddr = {
                kAudioHardwarePropertyDefaultSystemOutputDevice,
                kAudioObjectPropertyScopeGlobal,
                kAudioObjectPropertyElementMain
            };
            OSStatus outSt = AudioObjectGetPropertyData(kAudioObjectSystemObject, &outAddr, 0, NULL, &propSize, &defaultOut);

            NSString *outUID = nil;
            if (outSt == noErr && defaultOut != kAudioObjectUnknown) {
                CFStringRef cfUID = NULL;
                UInt32 uidSize = sizeof(CFStringRef);
                AudioObjectPropertyAddress uidAddr = {
                    kAudioDevicePropertyDeviceUID,
                    kAudioObjectPropertyScopeGlobal,
                    kAudioObjectPropertyElementMain
                };
                if (AudioObjectGetPropertyData(defaultOut, &uidAddr, 0, NULL, &uidSize, &cfUID) == noErr && cfUID) {
                    outUID = (__bridge_transfer NSString *)cfUID;
                }
            }

            NSMutableDictionary *aggDict = [NSMutableDictionary dictionaryWithDictionary:@{
                @kAudioAggregateDeviceNameKey: @"Blood Rave System Audio",
                @kAudioAggregateDeviceUIDKey: aggUID,
                @kAudioAggregateDeviceIsPrivateKey: @YES,
                @kAudioAggregateDeviceIsStackedKey: @NO,
                @kAudioAggregateDeviceTapAutoStartKey: @YES,
                @kAudioAggregateDeviceTapListKey: @[
                    @{
                        @kAudioSubTapUIDKey: tapUID,
                        @kAudioSubTapDriftCompensationKey: @YES
                    }
                ]
            }];
            if (outUID) {
                aggDict[@kAudioAggregateDeviceMainSubDeviceKey] = outUID;
                aggDict[@kAudioAggregateDeviceSubDeviceListKey] = @[
                    @{ @kAudioSubDeviceUIDKey: outUID }
                ];
            }

            AudioObjectID aggID = kAudioObjectUnknown;
            st = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)aggDict, &aggID);
            if (st != noErr || aggID == kAudioObjectUnknown) {
                fprintf(stderr, "bloodrave: Aggregate tap device failed (OSStatus %d)\n", (int)st);
                AudioHardwareDestroyProcessTap(tapID);
                return false;
            }

            AudioDeviceIOProcID procID = NULL;
            st = AudioDeviceCreateIOProcID(aggID, tap_io_proc, eng, &procID);
            if (st != noErr || !procID) {
                fprintf(stderr, "bloodrave: Tap IOProc create failed (OSStatus %d)\n", (int)st);
                AudioHardwareDestroyAggregateDevice(aggID);
                AudioHardwareDestroyProcessTap(tapID);
                return false;
            }

            // Query the aggregate tap device's actual hardware nominal sample rate (usually 48000 Hz)
            Float64 nominalRate = 48000.0;
            UInt32 rateSize = sizeof(Float64);
            AudioObjectPropertyAddress rateAddr = {
                kAudioDevicePropertyNominalSampleRate,
                kAudioObjectPropertyScopeGlobal,
                kAudioObjectPropertyElementMain
            };
            if (AudioObjectGetPropertyData(aggID, &rateAddr, 0, NULL, &rateSize, &nominalRate) == noErr && nominalRate > 1000.0) {
                eng->sample_rate = (double)nominalRate;
            } else {
                eng->sample_rate = 48000.0;
            }

            eng->tap_id = tapID;
            eng->agg_device_id = aggID;
            eng->io_proc_id = procID;
            eng->using_sys_tap = true;
            atomic_store(&eng->backend_kind, 1u);
            atomic_store(&eng->running, 1u);

            st = AudioDeviceStart(aggID, procID);
            if (st != noErr) {
                fprintf(stderr, "bloodrave: Tap AudioDeviceStart failed (OSStatus %d)\n", (int)st);
                atomic_store(&eng->running, 0u);
                atomic_store(&eng->backend_kind, 0u);
                AudioDeviceDestroyIOProcID(aggID, procID);
                AudioHardwareDestroyAggregateDevice(aggID);
                AudioHardwareDestroyProcessTap(tapID);
                eng->tap_id = kAudioObjectUnknown;
                eng->agg_device_id = kAudioObjectUnknown;
                eng->io_proc_id = NULL;
                eng->using_sys_tap = false;
                return false;
            }
            return true;
        }
    }
    return false;
}

// --- Fallback: AudioQueue Mic / Default Input ---
static void audio_input_cb(
    void *inUserData,
    AudioQueueRef inAQ,
    AudioQueueBufferRef inBuffer,
    const AudioTimeStamp *inStartTime,
    UInt32 inNumberPacketDescriptions,
    const AudioStreamPacketDescription *inPacketDescs
) {
    (void)inStartTime; (void)inNumberPacketDescriptions; (void)inPacketDescs;
    VjAudioEngine *eng = (VjAudioEngine *)inUserData;
    if (!atomic_load_explicit(&eng->running, memory_order_relaxed)) return;
    const float *samples = (const float *)inBuffer->mAudioData;
    uint32_t count = inBuffer->mAudioDataByteSize / (uint32_t)sizeof(float);
    push_mono_samples(eng, samples, count);
    AudioQueueEnqueueBuffer(inAQ, inBuffer, 0, NULL);
}

static bool try_start_mic_queue(VjAudioEngine *eng) {
    AudioStreamBasicDescription fmt;
    memset(&fmt, 0, sizeof(fmt));
    fmt.mSampleRate = 48000.0;
    fmt.mFormatID = kAudioFormatLinearPCM;
    fmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    fmt.mFramesPerPacket = 1;
    fmt.mChannelsPerFrame = 1;
    fmt.mBitsPerChannel = 32;
    fmt.mBytesPerPacket = 4;
    fmt.mBytesPerFrame = 4;

    if (AudioQueueNewInput(&fmt, audio_input_cb, eng, NULL, NULL, 0, &eng->queue) != noErr || !eng->queue) {
        return false;
    }
    UInt32 buf_bytes = VJ_FFT_N * sizeof(float);
    for (int i = 0; i < VJ_NUM_BUFS; i++) {
        if (AudioQueueAllocateBuffer(eng->queue, buf_bytes, &eng->buffers[i]) != noErr) {
            AudioQueueDispose(eng->queue, true);
            eng->queue = NULL;
            return false;
        }
        AudioQueueEnqueueBuffer(eng->queue, eng->buffers[i], 0, NULL);
    }
    eng->sample_rate = 48000.0;
    eng->using_mic_queue = true;
    atomic_store(&eng->backend_kind, 2u);
    atomic_store(&eng->running, 1u);
    if (AudioQueueStart(eng->queue, NULL) != noErr) {
        atomic_store(&eng->running, 0u);
        atomic_store(&eng->backend_kind, 0u);
        AudioQueueDispose(eng->queue, true);
        eng->queue = NULL;
        eng->using_mic_queue = false;
        return false;
    }
    return true;
}

// Returns: 1 = macOS System Audio Tap active, 2 = Mic Input active, <=0 = Synth fallback only
int32_t vj_audio_start(void) {
    if (atomic_load(&g_audio.running)) {
        return (int32_t)atomic_load(&g_audio.backend_kind);
    }
    // Preserve active recorder callback and recovery state across automatic restarts.
    VjAudioRecordCallback saved_rcb = atomic_load_explicit(&g_audio.record_cb, memory_order_acquire);
    uint64_t saved_restarts = atomic_load_explicit(&g_audio.restart_count, memory_order_relaxed);
    uint64_t saved_last_attempt = g_audio.last_restart_attempt_ns;
    bool saved_ever_started = g_audio.ever_started;
    bool saved_listener = g_audio.dev_listener_installed;
    uint32_t saved_consec_fails = g_audio.consec_fail_restarts;
    uint32_t saved_dev_changed = atomic_load_explicit(&g_audio.device_changed, memory_order_acquire);
    memset(&g_audio, 0, sizeof(g_audio));
    atomic_store_explicit(&g_audio.record_cb, saved_rcb, memory_order_release);
    atomic_store_explicit(&g_audio.restart_count, saved_restarts, memory_order_relaxed);
    atomic_store_explicit(&g_audio.device_changed, saved_dev_changed, memory_order_release);
    g_audio.last_restart_attempt_ns = saved_last_attempt;
    g_audio.ever_started = saved_ever_started;
    g_audio.dev_listener_installed = saved_listener;
    g_audio.consec_fail_restarts = saved_consec_fails;
    atomic_store_explicit(&g_audio.saw_cb_since_start, 0u, memory_order_release);
    g_audio.diag_enabled = vj_audio_diag_on();
    g_audio.tap_id = kAudioObjectUnknown;
    g_audio.agg_device_id = kAudioObjectUnknown;
    atomic_store_explicit(&g_audio.last_cb_ns, vj_now_ns(), memory_order_release);

    g_audio.fft_setup = vDSP_create_fftsetup(VJ_FFT_LOG2, FFT_RADIX2);
    if (!g_audio.fft_setup) return -1;
    vDSP_hann_window(g_audio.window, VJ_FFT_N, vDSP_HANN_NORM);

    if (try_start_system_audio_tap(&g_audio)) {
        g_audio.ever_started = true;
        if (!g_audio.dev_listener_installed) {
            AudioObjectPropertyAddress outAddr = {
                kAudioHardwarePropertyDefaultOutputDevice,
                kAudioObjectPropertyScopeGlobal,
                kAudioObjectPropertyElementMain
            };
            if (AudioObjectAddPropertyListener(kAudioObjectSystemObject, &outAddr, default_out_changed_cb, &g_audio) == noErr) {
                g_audio.dev_listener_installed = true;
            }
        }
        return 1;
    }
    if (try_start_mic_queue(&g_audio)) {
        g_audio.ever_started = true;
        return 2;
    }

    vDSP_destroy_fftsetup(g_audio.fft_setup);
    g_audio.fft_setup = NULL;
    return 0;
}

static uint64_t vj_audio_current_cooldown_ns(uint32_t consec_fails) {
    uint64_t cd = VJ_AUDIO_COOLDOWN_NS;
    uint32_t shift = consec_fails < 4u ? consec_fails : 4u;
    cd <<= shift;
    return (cd > VJ_AUDIO_MAX_BACKOFF_NS) ? VJ_AUDIO_MAX_BACKOFF_NS : cd;
}

static void vj_audio_stop_internal(bool remove_listener) {
    atomic_store_explicit(&g_audio.running, 0u, memory_order_release);
    if (remove_listener && g_audio.dev_listener_installed) {
        AudioObjectPropertyAddress outAddr = {
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        AudioObjectRemovePropertyListener(kAudioObjectSystemObject, &outAddr, default_out_changed_cb, &g_audio);
        g_audio.dev_listener_installed = false;
    }
    if (g_audio.using_sys_tap) {
        if (g_audio.agg_device_id != kAudioObjectUnknown && g_audio.io_proc_id) {
            AudioDeviceStop(g_audio.agg_device_id, g_audio.io_proc_id);
            AudioDeviceDestroyIOProcID(g_audio.agg_device_id, g_audio.io_proc_id);
        }
        if (g_audio.agg_device_id != kAudioObjectUnknown) {
            AudioHardwareDestroyAggregateDevice(g_audio.agg_device_id);
        }
        if (g_audio.tap_id != kAudioObjectUnknown) {
            if (@available(macOS 14.2, *)) {
                AudioHardwareDestroyProcessTap(g_audio.tap_id);
            }
        }
        g_audio.using_sys_tap = false;
    }
    if (g_audio.using_mic_queue && g_audio.queue) {
        AudioQueueStop(g_audio.queue, true);
        AudioQueueDispose(g_audio.queue, true);
        g_audio.queue = NULL;
        g_audio.using_mic_queue = false;
    }
    if (g_audio.fft_setup) {
        vDSP_destroy_fftsetup(g_audio.fft_setup);
        g_audio.fft_setup = NULL;
    }
}

static void vj_audio_try_recover(uint64_t now_ns, bool dev_changed, uint64_t age_ns, int32_t (*start_fn)(void)) {
    if (!g_audio.ever_started) {
        return;
    }
    uint64_t cooldown = vj_audio_current_cooldown_ns(g_audio.consec_fail_restarts);
    if (g_audio.last_restart_attempt_ns > 0u && (now_ns - g_audio.last_restart_attempt_ns) < cooldown) {
        // Leave device_changed pending until cooldown expires so rapid swaps are never lost.
        return;
    }
    if (dev_changed) {
        atomic_store_explicit(&g_audio.device_changed, 0u, memory_order_release);
    }
    g_audio.last_restart_attempt_ns = now_ns;
    uint64_t n = atomic_fetch_add_explicit(&g_audio.restart_count, 1u, memory_order_relaxed) + 1u;
    fprintf(stderr, "bloodrave: audio recovery #%llu (reason=%s age_ms=%.0f attempt=%u)\n",
            (unsigned long long)n, dev_changed ? "default_output_changed" : "callback_stall",
            (double)age_ns / 1e6, g_audio.consec_fail_restarts + 1u);
    // Keep the default-output listener installed across temporary recovery restarts.
    vj_audio_stop_internal(false);
    int32_t rc = start_fn ? start_fn() : vj_audio_start();
    // Only reset consec_fail_restarts once an actual audio callback arrives (saw_cb_since_start).
    if (rc <= 0) {
        g_audio.consec_fail_restarts++;
    }
    fprintf(stderr, "bloodrave: audio recovery #%llu result=%d consec_fails=%u\n",
            (unsigned long long)n, rc, g_audio.consec_fail_restarts);
}

int32_t vj_audio_read(VjAudioFrame *out) {
    if (!out) return -1;
    uint64_t now_ns = vj_now_ns();
    uint64_t last_cb = atomic_load_explicit(&g_audio.last_cb_ns, memory_order_acquire);
    uint64_t age_ns = (now_ns > last_cb) ? (now_ns - last_cb) : 0u;
    // Peek without clearing so a device change arriving during cooldown is retained.
    bool dev_changed = (atomic_load_explicit(&g_audio.device_changed, memory_order_acquire) != 0u);
    bool running = (atomic_load_explicit(&g_audio.running, memory_order_acquire) != 0u);
    bool saw_cb = (atomic_load_explicit(&g_audio.saw_cb_since_start, memory_order_acquire) != 0u);

    if (saw_cb && age_ns <= VJ_AUDIO_STALE_NS && g_audio.consec_fail_restarts > 0u) {
        g_audio.consec_fail_restarts = 0u;
    }

    // Do NOT restart for a stall when no callback has arrived since start (idle AutoStart tap).
    // Always retry on default_output_changed or when a previously working tap failed to start
    // (backed off to the 30 s ceiling, never permanently abandoned).
    bool needs_retry = g_audio.ever_started &&
                       (dev_changed ||
                        (running && saw_cb && age_ns > VJ_AUDIO_RESTART_NS) ||
                        !running);
    if (needs_retry) {
        vj_audio_try_recover(now_ns, dev_changed, age_ns, vj_audio_start);
        running = (atomic_load_explicit(&g_audio.running, memory_order_acquire) != 0u);
        last_cb = atomic_load_explicit(&g_audio.last_cb_ns, memory_order_acquire);
        age_ns = (now_ns > last_cb) ? (now_ns - last_cb) : 0u;
    }

    if (!running) {
        memset(out, 0, sizeof(*out));
        return 0;
    }

    bool stale = (age_ns > VJ_AUDIO_STALE_NS);
    if (stale) {
        // Never report frozen stale bands as live_active.
        memset(out, 0, sizeof(*out));
        out->backend_kind = atomic_load_explicit(&g_audio.backend_kind, memory_order_relaxed);
    } else {
        uint32_t slot = atomic_load_explicit(&g_audio.active_slot, memory_order_acquire);
        *out = g_audio.slots[slot];
    }

    if (g_audio.diag_enabled && (now_ns - g_audio.last_diag_ns) >= 1000000000ull) {
        g_audio.last_diag_ns = now_ns;
        fprintf(stderr,
                "bloodrave: diag_audio backend=%u cb=%llu age_ms=%.1f stale=%d live=%u rms=%.4f peak=%.4f restarts=%llu nan=%llu\n",
                out->backend_kind,
                (unsigned long long)atomic_load_explicit(&g_audio.cb_count, memory_order_relaxed),
                (double)age_ns / 1e6,
                stale ? 1 : 0,
                out->live_active,
                out->rms,
                out->peak,
                (unsigned long long)atomic_load_explicit(&g_audio.restart_count, memory_order_relaxed),
                (unsigned long long)atomic_load_explicit(&g_audio.nan_clamped, memory_order_relaxed));
    }
    return 1;
}

void vj_audio_stop(void) {
    vj_audio_stop_internal(true);
}
