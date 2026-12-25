#ifndef HYPERFLUX_VJ_ABI_H
#define HYPERFLUX_VJ_ABI_H

#include <stdint.h>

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
    uint32_t drop_trigger;
    uint32_t toggle_hud;
    uint32_t toggle_blackout;
    uint32_t width;
    uint32_t height;
    float dt_sec;
    float fps;
    float pointer_x;
    float pointer_y;
    float scroll_dy;
    // bit 0=pointer, 1=rec, 2=kaleido, 3=fx, 4=color_spread, 5=prev_scene, 6=next_scene, 7=pad_connected
    uint32_t flags;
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
    float drop_flash;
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
    uint32_t recording;
    float rec_sec;
    uint32_t fx_flags; // bits 0..7=fx_mode, 8..15=kaleido_folds, 16..23=color_spread (0..3)
} VjFrame;

typedef void (*VjAudioRecordCallback)(const float *mono_samples, uint32_t count, double sample_rate);

void vj_audio_set_record_cb(VjAudioRecordCallback cb);
double vj_audio_get_sample_rate(void);

int32_t vj_audio_start(void);
int32_t vj_audio_read(VjAudioFrame *out);
void vj_audio_stop(void);

int32_t vj_open_window(uint32_t w, uint32_t h, uint32_t fullscreen);
int32_t vj_poll_events(VjInput *out);
int32_t vj_render_frame(const VjFrame *frame);
void vj_close_window(void);

// Internal native recorder hooks used by vj_metal.m
int32_t vj_rec_start(void *mtl_device, uint32_t width, uint32_t height, char *out_path, uint32_t path_cap);
int32_t vj_rec_is_active(void);
float vj_rec_elapsed_sec(void);
void vj_rec_submit_texture(void *mtl_cmd_buf, void *mtl_src_texture);
void vj_rec_stop(char *out_saved_path, uint32_t path_cap);

// Internal native Bluetooth gamepad hooks (GameController.framework)
void vj_gamepad_start(void);
void vj_gamepad_poll(VjInput *io_input, float dt_sec, float *out_roll_rate, float *out_analog_blackout, char *out_name, uint32_t name_cap);
void vj_gamepad_stop(void);

#endif
