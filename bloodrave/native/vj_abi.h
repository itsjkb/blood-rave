#ifndef BLOODRAVE_VJ_ABI_H
#define BLOODRAVE_VJ_ABI_H

#include <stdint.h>
#if !defined(__METAL_VERSION__)
#include <stddef.h>
#endif

// The X tail shares the particle allocation, compute dispatch and HDR pass.
// Keep the original seeds and their normalization independent of this pool.
#define VJ_PARTICLE_COUNT 16384u
#define VJ_SHED_COUNT 1024u
#define VJ_TOTAL_PARTICLES (VJ_PARTICLE_COUNT + VJ_SHED_COUNT)

// VjInput controller button bitmask (held / pressed / released)
#define VJ_BTN_A           (1u << 0)
#define VJ_BTN_B           (1u << 1)
#define VJ_BTN_X           (1u << 2)
#define VJ_BTN_Y           (1u << 3)
#define VJ_BTN_LB          (1u << 4)
#define VJ_BTN_RB          (1u << 5)
#define VJ_BTN_L3          (1u << 6)
#define VJ_BTN_R3          (1u << 7)
#define VJ_BTN_DPAD_LEFT   (1u << 8)
#define VJ_BTN_DPAD_RIGHT  (1u << 9)
#define VJ_BTN_DPAD_UP     (1u << 10)
#define VJ_BTN_DPAD_DOWN   (1u << 11)
#define VJ_BTN_MENU        (1u << 12)
#define VJ_BTN_VIEW        (1u << 13)
#define VJ_BTN_SHARE       (1u << 14)
#define VJ_BTN_GUIDE       (1u << 15)

// VjInput.flags. Edges survive until the next poll, even on a down/up pair.
#define VJ_SPACE_DOWN      (1u << 13)
#define VJ_STAGE_DOWN      (1u << 14)
#define VJ_SPACE_HELD      (1u << 15)
#define VJ_STAGE_HELD      (1u << 16)
#define VJ_SPACE_UP        (1u << 17)
#define VJ_STAGE_UP        (1u << 18)
#define VJ_DROP_CANCEL     (1u << 19)
#define VJ_LEARN (1u << 20)
#define VJ_ASSIST (1u << 21)
#define VJ_PREVIOUS (1u << 22)
#define VJ_NEXT (1u << 23)
#define VJ_ACCEPT (1u << 24)
#define VJ_LEAVE (1u << 25)
#define VJ_CAPTURING (1u << 26)
#define VJ_INVITED (1u << 27)
#define VJ_SETTINGS (1u << 29)
#define VJ_PREV_ROW (1u << 30)
#define VJ_NEXT_ROW (1u << 31)
#define VJ_PRACTICE_SYNTH (1u << 28)

// VjInput.mood_request values (Shift+1..5)
#define VJ_MOOD_NONE       0u
#define VJ_MOOD_JUNGLE     1u
#define VJ_MOOD_BEACH      2u
#define VJ_MOOD_LOUNGE     3u
#define VJ_MOOD_CLUB       4u
#define VJ_MOOD_WAREHOUSE  5u

// Hardware audio backend reported by vj_audio_read():
// 0 = none, 1 = macOS CoreAudio System Audio Tap, 2 = Mic/Input AudioQueue
typedef struct VjAudioFrame {
    float bands[8];
    float rms;
    float peak;
    uint32_t live_active;
    uint32_t backend_kind;
} VjAudioFrame;

typedef struct VjInput {
    uint32_t quit;
    uint32_t fullscreen_toggled;
    int32_t scene_key;
    uint32_t palette_next;
    uint32_t audio_mode_next;
    uint32_t drop_trigger; // one-shot operator button
    uint32_t toggle_hud;
    uint32_t toggle_blackout;
    uint32_t width;
    uint32_t height;
    float dt_sec;
    float fps;
    float pointer_x;
    float pointer_y;
    float scroll_dy;
    // bit 0=ptr, 1=rec, 2=kaleido, 3=warp, 4=color, 5=prev_sc, 6=next_sc, 7=unused,
    // bit 8=mirror, 9=tile, 10=edge, 11=strobe, 12=clear_fx, 13..19=drop gesture above
    uint32_t flags;
    // Raw clamped gamepad axes (no native dead zone; Blood owns 15% radial dead zone and trigger floor).
    // Sticks [-1, 1], +X right, +Y up; triggers [0, 1].
    float lx;
    float ly;
    float rx;
    float ry;
    float lt;
    float rt;
    // Raw gamepad button bitmasks (VJ_BTN_* bits 0..15)
    uint32_t held;
    uint32_t pressed;
    uint32_t released;
    uint32_t connected;
    // Keyboard mood selection: 0 = none, 1..5 = Jungle/Beach/Lounge/Club/Warehouse (Shift+1..5)
    uint32_t mood_request;
    uint32_t key_faces; // D/S/A down bits 1..3, held shifted by four
    uint32_t modifiers; // D-pad pressed while View held (8..11), Menu (12..15), observed (16..19). View + LB/RB in 4..5, observed in 20..21
} VjInput;

typedef struct VjFrame {
    float time_sec;
    float dt_sec;
    float width;
    float height;

    uint32_t scene_a;
    uint32_t scene_b;
    float scene_morph;
    float symmetry;

    uint32_t palette_a;
    uint32_t palette_b;
    float palette_morph;
    float beat_phase;

    float bass;
    float mid;
    float high;
    float energy;

    float kick;
    float snare;
    float drop_flash; // impact envelope, tap 1.0, fully charged 1.6
    float buildup;

    float cam_z;
    float cam_roll;
    float cam_x;
    float cam_y;

    float feedback;
    float chromatic;
    float particle_force;
    float blackout;

    float bands[8];

    uint32_t hud_visible;
    uint32_t auto_vj;
    uint32_t audio_source;
    uint32_t bpm_x10;
    float fps;
    float input_level;
    float intensity;
    uint32_t audio_mode;

    // 32-slice rolling energy pulse history (~1.05s of music contour) for 3D traveling waves & HUD trace
    float pulse_hist[32];
    uint32_t pulse_head;
    float passage; // Offset 308 was spare. The host tracks recording outside VjFrame.
    float hand_roll; // Previously unused rec_sec slot. Radians without ambient roll.
    // Packed stackable FX bitfield:
    //   bits 0..3:   fx_warp (0=Off, 1=Liquid, 2=Prism, 3=Spiral)
    //   bits 4..7:   fx_mirror (0=Off, 1=H-Mir, 2=Quad)
    //   bits 8..11:  fx_kaleido (0=Off, 1=4x, 2=6x, 3=8x)
    //   bits 12..15: fx_tile (0=Off, 1=2x2, 2=3x3)
    //   bits 16..19: color_spread (0=1-Tone, 1=2-Tone, 2=3-Tone, 3=Rainbow)
    //   bits 20..21: fx_edge (0=Off, 1=Sobel Neon Edge)
    //   bits 22..23: fx_strobe (0=Off, 1=Beat Strobe, 2=Invert Punch)
    //   bits 24..31: drop compression/charge, 0..255 (idle..full)
    uint32_t fx_flags;
    // Performance modulation fields driven by Blood
    float zoom;            // 0.65..1.8 around 1.0
    float bloom_gain;      // 1.0..2.0
    float particle_accent; // 0.0..1.0
    float invert_pulse;    // 0.0..1.0
    // Blended mood weights: [Jungle, Beach, Lounge, Club, Warehouse], each 0..1, sum 1
    float mood_weights[5];
    float drop_direction; // +1 forward, -1 lateral, 0 free
    float drop_reveal;    // deepest LT above half during a hold
    float drop_overdrive; // RT at release
    float drop_age;       // seconds from impact
    float drop_scale;     // 0.60..1.00, already applied to drop_flash
    uint32_t burst_palette; // 1..8 selects the wave color, zero disables
    float squeeze, surface, coat, surface_age, scatter_age, coat_age;
    // Pressure and transients. RT position remains bloom_gain minus one.
    float gravity, rebound, pump, clock_sec;
} VjFrame;

// All scene variants share resources and uniforms. Include the release
// tails so returning the triggers to rest cannot cut a strike short.
static inline int vj_pressure_active(const VjFrame *frame) {
    return frame->gravity > 0.f || frame->bloom_gain > 1.f || frame->pump > 0.f || frame->rebound != 0.f;
}

// The frame layout stays fixed. Select one scene pipeline per frame.
// Four groups of three worlds, by id % 4. Each solo group gets plain
// and pressure variants. A morph uses one of ten unordered group pairs
// (including equal groups), retaining the original endpoints in Metal.
enum { VJ_ORIGINAL = 12, VJ_FREEFALL = 22, VJ_WORLD_COUNT = 23 };
static const char *const vj_scene_names[] = {
    "raymarch_fs", "pressure_fs",
    "solo0_fs", "solo0_pressure_fs", "solo1_fs", "solo1_pressure_fs",
    "solo2_fs", "solo2_pressure_fs", "solo3_fs", "solo3_pressure_fs",
    "pair00_fs", "pair01_fs", "pair11_fs", "pair02_fs", "pair12_fs",
    "pair22_fs", "pair03_fs", "pair13_fs", "pair23_fs", "pair33_fs",
    "neon_fs", "neon0_fs", "neon1_fs", "neon2_fs", "neon3_fs",
    "fall_fs", "fall0_fs", "fall1_fs", "fall2_fs", "fall3_fs"
};
enum { VJ_SCENE_PIPELINES = sizeof vj_scene_names / sizeof *vj_scene_names };

static inline unsigned vj_scene_index(const VjFrame *u) {
    // Analytic rooms share one pipeline. A mixed morph needs just one classic group.
    int first = u->scene_a >= VJ_ORIGINAL, second = u->scene_b >= VJ_ORIGINAL;
    // Keep the original variants independent of rig resources and shading.
    unsigned base = (u->scene_a == VJ_FREEFALL || u->scene_b == VJ_FREEFALL) ? 25 : 20;
    if (first && second) return base;
    if (first || second) return base + 1 + ((first ? u->scene_b : u->scene_a) & 3u);
    unsigned pressure = vj_pressure_active(u);
    if ((u->fx_flags >> 24) == 0 && u->drop_flash <= 0.f) return pressure;
    unsigned a = u->scene_a & 3u, b = u->scene_b & 3u;
    if (u->scene_a == u->scene_b || u->scene_morph <= 0.f)
        return 2 + 2*a + pressure;
    unsigned lo = a < b ? a : b, hi = a < b ? b : a;
    return 10 + hi*(hi+1)/2 + lo;
}

// CPU-only. Never bound to a Metal encoder or passed to the recorder.
// VjCue.confirmed holds the completed practice step (1..9), or one of the
// following messages from practice.blood. Zero leaves the status row clear.
enum {
    VJ_FREE_RELEASE = 10,
    VJ_DEMO_REVEAL = 11,
    VJ_DEMO_BOOST = 12,
    VJ_TRY_TAP = 13,
    VJ_TRY_HOLD = 14,
    VJ_TRY_EARLIER = 15,
    VJ_TRY_LATER = 16,
    VJ_TRY_PAIR = 17,
    VJ_TRY_REST = 18,
    VJ_TRY_LT = 19,
    VJ_TRY_OPEN = 20,
    VJ_TRY_RT = 21,
    VJ_TRY_COLOR = 22,
    VJ_TRY_BEAT = 23,
    VJ_TRY_HALF = 24,
    VJ_TRY_DEMO = 25,
    VJ_FIRST_TAP = 26,
    VJ_HEARD_TAP = 27,
    VJ_HEARD_HOLD = 28,
    VJ_HEARD_RELEASE = 29,
    VJ_HEARD_BOOST = 30,
    VJ_NEED_RT = 31,
    VJ_NEED_HOLD = 32,
    VJ_NEED_TAP = 33,
    VJ_LET_GO = 34,
    VJ_HEARD_DIM = 35, VJ_NEED_DIM = 36, VJ_NEED_CENTER = 37,
    VJ_HEARD_CENTER = 38, VJ_HEARD_MOVE = 39, VJ_OPEN_LT = 40, VJ_EASE_LT = 41, VJ_OPENING_LT = 42,
};
enum {
    VJ_DIM_HELD = 256, VJ_CHARGE_READY = 512, VJ_CUE_EARLY = 1024,
    VJ_CUE_LATE = 2048, VJ_OPEN_DIMMER = 4096, VJ_ON_TARGET = 4096, VJ_FOLLOW_BAR = 8192
};
// Additional CPU-only fields in marks, packed above the original 14.
#define VJ_PANEL(c) (((c).marks >> 14) & 3u)
#define VJ_ROW(c) (((c).marks >> 16) & 7u)
#define VJ_DIAMOND (1u << 19)
#define VJ_VIBRATE (1u << 20)
#define VJ_STRIKES(c) (((c).marks >> 21) & 15u)
#define VJ_HELD(c) (((c).marks >> 25) & 15u)
#define VJ_PAD_STRIKE (1u << 29)
#define VJ_CANCELLED (1u << 30)
#define VJ_DARK (1u << 31)
typedef struct VjCue {
    uint32_t lesson, mode, pad, marks;
    float progress, phase, strength, invite; // progress is charge in lessons, signed input offset (s) in assist.
    uint32_t confirmed;
    float demo, toast;
    uint32_t action;
    float beats, duration, trigger, period;
    uint32_t face; // BTN_A/B/X/Y bit. Zero for solo direction cues.
    float amount, aim; // Observed pressure or directed axis, visual target.
    uint32_t notice, value; // AppKit only. Energy is in hundredths.
} VjCue;

#if !defined(__METAL_VERSION__)
_Static_assert(sizeof(VjCue) == 84 && offsetof(VjCue, notice) == 76 && offsetof(VjCue, face) == 64 && offsetof(VjCue, aim) == 72 && offsetof(VjCue, progress) == 16 &&
               offsetof(VjCue, confirmed) == 32 && offsetof(VjCue, beats) == 48, "VjCue layout mismatch");
_Static_assert(sizeof(VjAudioFrame) == 48, "VjAudioFrame size mismatch");

_Static_assert(offsetof(VjInput, flags) == 60, "VjInput.flags offset mismatch");
_Static_assert(offsetof(VjInput, lx) == 64, "VjInput.lx offset mismatch");
_Static_assert(offsetof(VjInput, ly) == 68, "VjInput.ly offset mismatch");
_Static_assert(offsetof(VjInput, rx) == 72, "VjInput.rx offset mismatch");
_Static_assert(offsetof(VjInput, ry) == 76, "VjInput.ry offset mismatch");
_Static_assert(offsetof(VjInput, lt) == 80, "VjInput.lt offset mismatch");
_Static_assert(offsetof(VjInput, rt) == 84, "VjInput.rt offset mismatch");
_Static_assert(offsetof(VjInput, held) == 88, "VjInput.held offset mismatch");
_Static_assert(offsetof(VjInput, pressed) == 92, "VjInput.pressed offset mismatch");
_Static_assert(offsetof(VjInput, released) == 96, "VjInput.released offset mismatch");
_Static_assert(offsetof(VjInput, connected) == 100, "VjInput.connected offset mismatch");
_Static_assert(offsetof(VjInput, mood_request) == 104, "VjInput.mood_request offset mismatch");
_Static_assert(sizeof(VjInput) == 116 && offsetof(VjInput, key_faces) == 108 && offsetof(VjInput, modifiers) == 112, "VjInput size mismatch");

_Static_assert(offsetof(VjFrame, cam_roll) == 84, "VjFrame.cam_roll offset mismatch");
_Static_assert(offsetof(VjFrame, blackout) == 108, "VjFrame.blackout offset mismatch");
_Static_assert(offsetof(VjFrame, intensity) == 168, "VjFrame.intensity offset mismatch");
_Static_assert(offsetof(VjFrame, fx_flags) == 316, "VjFrame.fx_flags offset mismatch");
_Static_assert(offsetof(VjFrame, zoom) == 320, "VjFrame.zoom offset mismatch");
_Static_assert(offsetof(VjFrame, bloom_gain) == 324, "VjFrame.bloom_gain offset mismatch");
_Static_assert(offsetof(VjFrame, particle_accent) == 328, "VjFrame.particle_accent offset mismatch");
_Static_assert(offsetof(VjFrame, invert_pulse) == 332, "VjFrame.invert_pulse offset mismatch");
_Static_assert(offsetof(VjFrame, mood_weights) == 336, "VjFrame.mood_weights offset mismatch");
_Static_assert(offsetof(VjFrame, drop_direction) == 356, "VjFrame.drop_direction offset mismatch");
_Static_assert(offsetof(VjFrame, drop_reveal) == 360, "VjFrame.drop_reveal offset mismatch");
_Static_assert(offsetof(VjFrame, drop_overdrive) == 364, "VjFrame.drop_overdrive offset mismatch");
_Static_assert(offsetof(VjFrame, drop_age) == 368, "VjFrame.drop_age offset mismatch");
_Static_assert(offsetof(VjFrame, drop_scale) == 372, "VjFrame.drop_scale offset mismatch");
_Static_assert(offsetof(VjFrame, burst_palette) == 376, "VjFrame.burst_palette offset mismatch");
_Static_assert(sizeof(VjFrame) == 420 && offsetof(VjFrame, passage) == 308 && offsetof(VjFrame, hand_roll) == 312 && offsetof(VjFrame, gravity) == 404 && offsetof(VjFrame, clock_sec) == 416 && offsetof(VjFrame, squeeze) == 380 && offsetof(VjFrame, coat_age) == 400, "VjFrame size mismatch");
#endif

typedef void (*VjAudioRecordCallback)(const float *mono_samples, uint32_t count, double sample_rate);

void vj_audio_set_record_cb(VjAudioRecordCallback cb);
double vj_audio_get_sample_rate(void);

int32_t vj_audio_start(void);
int32_t vj_audio_read(VjAudioFrame *out);
void vj_audio_stop(void);

int32_t vj_open_window(uint32_t w, uint32_t h, uint32_t fullscreen);
int32_t vj_poll_events(VjInput *out);
void vj_present_cue(const VjCue *cue);
// CPU camera pacing for Freefall. Keep shader and capture clocks unchanged.
int32_t vj_render_frame(const VjFrame *frame, float auto_rate);
void vj_close_window(void);

// Recorder completion outcome states for truthful UI reporting
#define VJ_REC_OUTCOME_NONE    0
#define VJ_REC_OUTCOME_SAVING  1
#define VJ_REC_OUTCOME_SAVED   2
#define VJ_REC_OUTCOME_FAILED  3

// Internal native recorder hooks used by vj_metal.m
int32_t vj_rec_start(void *mtl_device, uint32_t width, uint32_t height, char *out_path, uint32_t path_cap);
int32_t vj_rec_is_active(void);
float vj_rec_elapsed_sec(void);
void vj_rec_submit_texture(void *mtl_cmd_buf, void *mtl_src_texture);
void vj_rec_stop(char *out_saved_path, uint32_t path_cap);
void vj_rec_wait_finalize(void);
void vj_rec_get_stats(uint64_t *out_written, uint64_t *out_dropped, uint64_t *out_audio, int32_t *out_failed, int32_t *out_finalizing);
void vj_rec_get_extra_stats(uint64_t *out_alloc_failures, uint64_t *out_discarded_after_stop);
uint64_t vj_rec_get_submitted(void);
uint64_t vj_rec_get_outcome(int32_t *out_state, char *out_name, uint32_t name_cap);

// Internal native Bluetooth gamepad hooks (GameController.framework)
void vj_gamepad_start(void);
void vj_gamepad_feedback(uint32_t strikes, int enabled);
void vj_gamepad_poll(VjInput *io_input, char *out_name, uint32_t name_cap);
void vj_gamepad_stop(void);

#endif
