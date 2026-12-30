// From bloodrave/native, on macOS with Metal:
// clang -fobjc-arc -O2 -framework Foundation -framework Metal tests/vj_feedback_probe.m -o /tmp/vj-feedback
// /tmp/vj-feedback
//
// Centering the camera used to turn a missed ray into atan2(0,0). With
// bilinear feedback a single invalid channel could black out the whole set.
// Exercise the embedded shader with the host's default fast math settings.
// The final sweeps include particle update and draw for the spark band.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../vj_abi.h"
#include "../vj_flight.h"
static FlightState flight;
#include "../vj_shaders_inc.h"

enum { width = 192, height = 108, pixels = width * height };
static _Float16 linearRGB[pixels][4];
static uint8_t clip[pixels][4];
static uint8_t resting[pixels][4], tap[pixels][4];

static id<MTLTexture> target(id<MTLDevice> device, MTLPixelFormat format) {
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                         width:width height:height mipmapped:NO];
    desc.storageMode = MTLStorageModeShared;
    desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    return [device newTextureWithDescriptor:desc];
}

static id<MTLRenderPipelineState> pipeline(id<MTLLibrary> library, NSString *fragment, MTLPixelFormat format) {
    MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
    bool particles = [fragment isEqualToString:@"particle_fs"] || [fragment isEqualToString:@"wake_fs"];
    desc.vertexFunction = [library newFunctionWithName:particles ? @"particle_vs" : @"fullscreen_vs"];
    if (particles) {
        desc.colorAttachments[0].blendingEnabled = YES;
        desc.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        desc.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
        desc.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        desc.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
    }
    desc.fragmentFunction = [library newFunctionWithName:fragment];
    desc.colorAttachments[0].pixelFormat = format;
    NSError *error = nil;
    id<MTLRenderPipelineState> state = [library.device newRenderPipelineStateWithDescriptor:desc error:&error];
    if (!state) {
        NSLog(@"%@ pipeline failed: %@", fragment, error);
        exit(2);
    }
    return state;
}

// The music tests use the same 16,384 seeds as the native host. Keep the
// original motion and drop tests particle-free to expose missing surfaces.
enum { seeds = VJ_PARTICLE_COUNT, slots = VJ_TOTAL_PARTICLES, stops = 9, samples = 24, fixed = 11 };
static void reset_particles(id<MTLBuffer> particles) {
    float (*data)[8] = particles.contents;
    memset(&data[seeds], 0, VJ_SHED_COUNT * sizeof(*data));
    uint32_t rng = 0x9E3779B9u;
    for (int i = 0; i < seeds; ++i) {
        float r[3];
        for (int j = 0; j < 3; ++j) {
            rng = rng * 1664525u + 1013904223u;
            r[j] = (rng & 65535u) / 65535.f;
        }
        float angle = r[0] * 6.2831853f, radius = 0.4f + sqrtf(r[1]) * 3.6f;
        float seed[8] = {cosf(angle) * radius, sinf(angle) * radius, 0.5f + r[2] * 16.5f, 0.2f + 0.8f * r[0],
                         -sinf(angle) * 0.5f, cosf(angle) * 0.5f, -2.2f, (float)i / seeds};
        memcpy(data[i], seed, sizeof(seed));
    }
}

static VjFrame music_frame(int pair, int stop, int step, bool isolate) {
    static const float energy[stops] = {0.40f, 0.55f, 0.70f, 0.85f, 1, 1.20f, 1.45f, 1.80f, 2.20f};
    int mood = pair % 5;
    VjFrame u = {
        .width = width, .height = height, .dt_sec = 1.f / 60, .time_sec = 5.35f, .cam_z = 11.23f,
        .scene_a = pair / 5, .scene_b = pair / 5, .symmetry = 6, .palette_a = 3, .palette_b = 3,
        .zoom = 1, .bloom_gain = 1, .intensity = energy[stop], .feedback = 0.61f,
        .input_level = 0.76f, .audio_mode = 1
    };
    u.mood_weights[mood] = 1;
    for (int j = 0; j < 32; ++j) u.pulse_hist[j] = (j % 5 == 0) ? 0.68f : 0.09f;
    if (isolate) {
        // Identical pose, history, particles and gain. Step zero is the
        // reference for eight isolated bands and two separate roll depths.
        if (step > 0 && step <= 8) u.bands[step - 1] = 0.76f;
        if (step > 8) u.buildup = step == 9 ? 0.16f : 0.64f;
        return u;
    }

    u.time_sec += step * u.dt_sec;
    u.cam_z += step * 0.035f * u.intensity;
    u.pulse_head = step / 2;
    if (step == 13 || step == 14) {
        u.audio_source = 3;
        u.input_level = 0;
        return u;
    }
    if (step == 12 || step == 15) {
        u.input_level = 16 * 0.00081f;
        return u;
    }
    u.bands[2] = 0.34f;
    u.bands[3] = 0.24f + 0.19f * sinf(0.32f * step);
    u.bands[4] = u.mid = 0.43f;
    u.bands[5] = 0.32f;
    u.bands[6] = 0.27f;
    u.bands[7] = 0.36f;
    u.high = step % 4 == 0 ? 0.78f : 0;
    if (step < 3 || step >= 16) {
        u.bands[0] = u.bass = 0.52f;
        u.bands[1] = 0.32f;
        if (step == 0 || step == 16) u.kick = 1;
    }
    if (step >= 3 && step < 12) {
        u.buildup = 0.08f * (step - 3);
        u.snare = step % 2 ? 0.75f : 0.16f;
    }
    if (step == 17) u.fx_flags = 255u << 24;
    // Carry all three gestures through full blackout and the following morph.
    // Cycle beat, half-beat and free releases across the nine energy stops.
    if (step >= 18) {
        u.drop_age = (step - 18) * u.dt_sec;
        u.drop_flash = 1.6f * expf(-4.f * u.drop_age);
        u.drop_scale = 1.f;
        u.drop_direction = stop % 3 == 0 ? 1.f : stop % 3 == 1 ? -1.f : 0.f;
        u.drop_reveal = 0.82f;
        u.drop_overdrive = 0.93f;
        u.burst_palette = 1 + pair % 8;
    }
    // Keep the full stack live through blackout and into the next world.
    if (step >= 17) {
        u.surface = u.coat = u.particle_accent = step < 19 ? 1 : .66;
        u.surface_age = u.coat_age = u.scatter_age = (step - 17) * u.dt_sec;
        if (step == 17) u.squeeze = .4;
    }
    if (step == 19) u.blackout = u.invert_pulse = 1;
    if (step >= 20) {
        u.scene_b = (u.scene_a + 1) % VJ_WORLD_COUNT;
        u.scene_morph = 0.25f * (step - 19);
        u.mood_weights[mood] = 1.f - u.scene_morph;
        u.mood_weights[(mood + 1) % 5] = u.scene_morph;
        u.buildup = 0.45f;
    }
    return u;
}

static id<MTLBuffer> particles;
static id<MTLRenderPipelineState> sparks, wakes, scenes[VJ_SCENE_PIPELINES];
static void draw(id<MTLCommandBuffer> commands, id<MTLRenderPipelineState> state,
                 id<MTLTexture> source, id<MTLTexture> dest, const VjFrame *frame, float headroom, bool drawParticles) {
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = dest;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> enc = [commands renderCommandEncoderWithDescriptor:pass];
    if (state == scenes[0]) {
        state = scenes[vj_scene_index(frame)];
        if (frame->scene_a == VJ_FREEFALL || frame->scene_b == VJ_FREEFALL) {
            FlightRig rig = flight_pose(&flight,frame);
            [enc setFragmentBytes:&rig length:sizeof(rig) atIndex:2];
        } else flight = (FlightState){0};
    }
    [enc setRenderPipelineState:state];
    [enc setFragmentBytes:frame length:sizeof(*frame) atIndex:0];
    if (headroom > 0) [enc setFragmentBytes:&headroom length:sizeof(headroom) atIndex:1];
    [enc setFragmentTexture:source atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    if (drawParticles) {
        [enc setRenderPipelineState:sparks];
        [enc setVertexBuffer:particles offset:0 atIndex:0];
        [enc setVertexBytes:frame length:sizeof(*frame) atIndex:1];
        [enc drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:seeds];
        if (frame->particle_accent > 0 && frame->blackout < .999f) {
            [enc setRenderPipelineState:wakes];
            [enc drawPrimitives:MTLPrimitiveTypePoint vertexStart:seeds vertexCount:VJ_SHED_COUNT];
        }
    }
    [enc endEncoding];
}

static bool check_linear(id<MTLTexture> texture, bool black, float limit) {
    [texture getBytes:linearRGB bytesPerRow:sizeof(linearRGB[0]) * width
              fromRegion:MTLRegionMake2D(0, 0, width, height) mipmapLevel:0];
    float peak = 0;
    for (int i = 0; i < pixels; ++i) {
        for (int channel = 0; channel < 3; ++channel) {
            float value = linearRGB[i][channel];
            if (!isfinite(value) || value < 0 || value > limit) {
                fprintf(stderr, "invalid pixel (%d, %d) channel %d = %g\n", i % width, i / width, channel, value);
                return false;
            }
            peak = fmaxf(peak, value);
        }
    }
    return black ? peak == 0 : peak > 0.001f;
}

static void advance(id<MTLCommandBuffer> commands, id<MTLComputePipelineState> update,
                    id<MTLTexture> prev, VjFrame u) {
    id<MTLComputeCommandEncoder> enc = [commands computeCommandEncoder];
    [enc setComputePipelineState:update];
    [enc setBuffer:particles offset:0 atIndex:0];
    [enc setBytes:&u length:sizeof(u) atIndex:1];
    [enc setTexture:prev atIndex:0];
    [enc dispatchThreads:MTLSizeMake(slots, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
    [enc endEncoding];
}

// Changing the X envelope must never redirect or rewind active sparks. Run
// with live retained light so an accidental gain loop has time to show up.
static bool flow_test(id<MTLCommandQueue> queue, id<MTLComputePipelineState> update,
                      id<MTLRenderPipelineState> scene, id<MTLTexture> __strong history[2]) {
    MTLRegion box = MTLRegionMake2D(0, 0, width, height);
    static float before[VJ_SHED_COUNT][8];
    float (*pool)[8] = (float (*)[8])particles.contents + seeds;
    for (int hz = 30; hz <= 120; hz *= 2) {
        reset_particles(particles);
        memset(linearRGB, 0, sizeof(linearRGB));
        [history[0] replaceRegion:box mipmapLevel:0 withBytes:linearRGB bytesPerRow:width*8];
        int total = 0, peak = 0, count = 0;
        double first = 0, last = 0;
        const int sustain = (hz == 60 ? 30 : 3) * hz;
        float tail = 0;
        for (int i = 0; i <= sustain + hz; ++i) @autoreleasepool {
            VjFrame u = music_frame(22, 8, 8, false);
            // Blood hands Metal at most 50 ms even through a stalled frame.
            u.dt_sec = i == sustain+3 ? .05f : 1.f/hz;
            if (i > sustain) tail += u.dt_sec;
            u.time_sec += fminf(i,sustain)/hz + tail;
            u.buildup = .88f;
            u.feedback = .90f;
            u.fx_flags = 3; // spiral, long trails
            bool attack = i == 0 || i == 2 || i == 4 || i == 6 || i == 8
                       || i == 10 || i == 12 || i == 14 || i == 16;
            if (i == 2) { // A cleared replacement after a resize
                memset(linearRGB, 0, sizeof(linearRGB));
                [history[0] replaceRegion:box mipmapLevel:0 withBytes:linearRGB bytesPerRow:width*8];
            }
            if (i == 4) {
                for (int j = 0; j < pixels; ++j) {
                    linearRGB[j][0] = NAN;
                    linearRGB[j][1] = INFINITY;
                    linearRGB[j][2] = -INFINITY;
                }
                [history[0] replaceRegion:box mipmapLevel:0 withBytes:linearRGB bytesPerRow:width*8];
            }
            if (i >= 6 && i < 13) {
                u.scene_b = 8;
                u.scene_morph = (i - 5) / 7.f;
            }
            u.blackout = i == 13;
            bool cancel = i == 15;
            u.particle_accent = cancel ? 0 : attack ? 1 : fmaxf(0, .66f-tail/.43f);
            u.scatter_age = attack ? 0 : (1+i)*u.dt_sec;
            memcpy(before, pool, sizeof(before));
            id<MTLCommandBuffer> commands = [queue commandBuffer];
            advance(commands, update, history[i & 1], u);
            draw(commands, scene, history[i & 1], history[1-(i & 1)], &u, 0, true);
            [commands commit];
            [commands waitUntilCompleted];
            if (commands.status != MTLCommandBufferStatusCompleted ||
                !check_linear(history[1-(i & 1)], u.blackout > 0, 65504)) return false;
            int live = 0, born = 0;
            for (uint32_t j = 0; j < VJ_SHED_COUNT; ++j) {
                float *a = before[j], *b = pool[j];
                for (int k = 0; k < 8; ++k) if (!isfinite(b[k])) return false;
                if (b[3] > 0) {
                    ++live;
                    if (b[2] == 0) ++born;
                }
                if (!cancel && u.blackout == 0 && a[2] + u.dt_sec + 1.e-5f < a[3]) {
                    if (fabsf(b[2] - a[2] - u.dt_sec) > 1.e-5f || b[3] != a[3] ||
                        b[6] != a[6] || b[7] != a[7] ||
                        fabsf(b[0]-a[0]-u.dt_sec*b[4]) > 1.e-5f ||
                        fabsf(b[1]-a[1]-u.dt_sec*b[5]) > 1.e-5f) return false;
                }
            }
            if (live > peak) peak = live;
            if (i > sustain && tail >= .273f && live) return false;
            if ((attack && !born) || ((u.blackout > 0 || cancel || !u.particle_accent) && live)
                || (i > sustain && born) || (i == sustain+1 && !live)) return false;
            if (i >= hz && i < sustain) {
                ++count;
                total += live;
                double sum = 0;
                for (int k = 0; k < pixels; ++k)
                    sum += (float)linearRGB[k][0]+(float)linearRGB[k][1]+(float)linearRGB[k][2];
                if (i < 2*hz) first += sum;
                if (i >= sustain-hz) last += sum;
            }
        }
        printf("X at %d Hz, %.1f mean active, %d peak including retaps, final/early HDR %.3f\n",
               hz, (double)total/count, peak, last/first);
        if (total < 30*count || total > 120*count || last > 2*first) return false;
    }
    return true;
}

static VjFrame input_frame(int i) {
    VjFrame u = {
        .time_sec = i / 60.f, .dt_sec = 1.f / 60.f, .width = width, .height = height,
        .symmetry = 6, .cam_z = 0.035f * i, .cam_roll = 0.004f * i,
        .zoom = 1, .bloom_gain = 1, .intensity = 1, .feedback = 0.61f,
        .mood_weights = {1, 0, 0, 0}, .fx_flags = 2u << 16
    };
    // Enter manual mode at frame 120 and retain history throughout both morphs.
    float orbit = fmaxf(0, fminf(1, (148 - i) / 28.f));
    u.cam_x = 0.35f * orbit * sinf(u.time_sec);
    u.cam_y = 0.28f * orbit * cosf(u.time_sec);
    u.scene_a = i < 380 ? 0 : 1;
    u.scene_b = 1 - u.scene_a;
    float t = fmaxf(0, fminf(1, (i - (i < 380 ? 120 : 380)) * u.dt_sec * 0.28f));
    u.scene_morph = t * t * (3 - 2 * t);
    if (i < 640 || i >= 720) {
        u.bass = 0.44f;
        u.mid = 0.32f;
        u.high = 0.27f;
        u.kick = expf(-0.20f * (i % 30));
        u.energy = 0.38f;
    } else if (i < 660) {
        for (int j = 0; j < 8; ++j) u.bands[j] = 0.020f;
    } else if (i < 680) {
        u.bands[7] = 0.020f;
    } else if (i < 700) {
        u.input_level = 16 * 0.00081f;
    } else if (i < 720) {
        u.audio_mode = 1;
        u.audio_source = 3;
    }
    if (i >= 740 && i < 760) {
        u.blackout = u.invert_pulse = 1;
        u.drop_flash = 1.6f;
        u.fx_flags |= 255u << 24;
    }
    return u;
}

// Keep time, camera and audio fixed to isolate the effect of the two drop
// signals. Blood tests own their timing. Retain feedback even between cases.
enum { movingFrames = 800, phases = 64, cases = VJ_WORLD_COUNT * 5 };
static VjFrame drop_frame(int index) {
    int pair = index / phases, phase = index % phases;
    // Regression: Cave, Jungle, phase 24 (frame 4408) hit a negative
    // reflected trough at (73,77) on a4f7b087. Check *before* tone mapping.
    VjFrame u = input_frame(321);
    u.scene_a = u.scene_b = pair / 5;
    u.scene_morph = 0;
    for (int j = 0; j < 5; ++j) u.mood_weights[j] = j == pair % 5;
    u.dt_sec = 0.05f;
    if (phase == 20) u.fx_flags |= 26u << 24;
    if (phase == 21) u.drop_flash = 1;
    if (phase >= 22 && phase <= 36) u.fx_flags |= (uint32_t)(17 * (phase - 21)) << 24;
    if (phase == 37) u.drop_flash = 1.6f;
    if (phase == 38) u.drop_flash = 0.42f;
    return u;
}

static float pixel_change(const uint8_t reference[pixels][4]) {
    unsigned sum = 0;
    for (int j = 0; j < pixels; ++j)
        for (int c = 0; c < 3; ++c)
            sum += abs(clip[j][c] - reference[j][c]);
    return sum / (3.f * pixels);
}

// Average RGB over 16 × 12 pixel blocks before taking differences.
// Pinpoint particles and fine wire shifts should not carry the silhouette.
static float broad_change(const uint8_t reference[pixels][4]) {
    float change = 0;
    for (int y=0; y<height; y+=12) for (int x=0; x<width; x+=16) {
        int delta[3] = {0};
        for (int j=y; j<y+12; ++j) for (int k=x; k<x+16; ++k) {
            int pt = j*width+k;
            for (int c=0; c<3; ++c) delta[c] += (int)clip[pt][c] - reference[pt][c];
        }
        change += abs(delta[0])+abs(delta[1])+abs(delta[2]);
    }
    return change/(3.f*pixels);
}

// Render the same drop through both the active and the common scene paths,
// with no particles, fixed camera, identical light, a fresh history and RT
// held. The common path has every global drop effect but no local stroke.
// A missing hinge or a particle-only change must fail even at low energy.
static bool check_strokes(id<MTLCommandQueue> queue, id<MTLRenderPipelineState> capture,
                          id<MTLTexture> __strong history[2], id<MTLTexture> recording) {
    _Static_assert(sizeof(VjFrame) == 420, "Unexpected stage layout");
    MTLRegion region = MTLRegionMake2D(0, 0, width, height);
    memset(linearRGB, 0, sizeof(linearRGB));
    [history[0] replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width*8];
    float least[4] = {255,255,255,255}, worst = 0;
    bool visited[VJ_SCENE_PIPELINES] = {0};
    for (int b = 0; b < VJ_WORLD_COUNT; b++) {
        for (int event = 0; event < 4; event++) @autoreleasepool {
            VjFrame u = music_frame(5*b + b%5, 0, 8, false);
            visited[vj_scene_index(&u)] = true;
            u.bloom_gain = 1.8f;
            visited[vj_scene_index(&u)] = true;
            if (event == 0) u.fx_flags = 255u << 24;
            else {
                u.drop_flash = event == 1 ? 1 : event == 2 ? 1.6f : .65f;
                u.drop_age = event == 1 ? 0 : event == 2 ? .10f : .50f;
                u.drop_scale = 1;
            }
            // Compare against the generic pipeline, then the solo pose,
            // then every incoming endpoint at the very same pose.
            for (int a = b < VJ_ORIGINAL ? -2 : -1; a < (event == 2 ? VJ_WORLD_COUNT : 0); a++) {
                u.scene_a = a < 0 ? b : a;
                u.scene_morph = a < 0 ? 0 : 1;
                unsigned idx = vj_scene_index(&u);
                if (idx >= VJ_SCENE_PIPELINES || idx < 2) return false;
                visited[idx] = true;
                id<MTLCommandBuffer> cb = [queue commandBuffer];
                draw(cb, a == -2 ? scenes[1] : scenes[0], history[0], history[1], &u, 0, false);
                draw(cb, capture, history[1], recording, &u, 0, false);
                [cb commit];
                [cb waitUntilCompleted];
                if (cb.status != MTLCommandBufferStatusCompleted ||
                    !check_linear(history[1], false, 65504)) return false;
                [recording getBytes:clip bytesPerRow:width*4 fromRegion:region mipmapLevel:0];
                if (a == -1 && b < VJ_ORIGINAL) least[event] = fminf(least[event], broad_change(resting));
                if (a < 0) memcpy(resting, clip, sizeof(clip));
                else worst = fmaxf(worst, pixel_change(resting));
            }
            u.bloom_gain = 1;
            u.scene_a = u.scene_b;
            visited[vj_scene_index(&u)] = true;
        }
    }
    for (int i = 0; i < VJ_SCENE_PIPELINES; i++) if (!visited[i]) return false;
    printf("23 worlds, 506 directed endpoints, 12 classic local strokes at 0.40x. Minimum block changes /255 for hold, tap, peak, echo "
           "%.4f %.4f %.4f %.4f. Worst incoming endpoint difference %.4f\n",
           least[0], least[1], least[2], least[3], worst);
    return least[0] > .1f && least[1] > .1f && least[2] > .1f && least[3] > .005f && worst < .5f;
}


// A queued switch must start from the final visible room. In this sequence
// Neon Tunnel reverses away from Disco Ball at 23, then targets Freefall at
// 65. The rig pipeline must still draw the same tunnel at zero coverage.
static bool check_retarget(id<MTLCommandQueue> queue, id<MTLComputePipelineState> update,
                           id<MTLRenderPipelineState> capture, id<MTLTexture> __strong history[2],
                           id<MTLTexture> recording) {
    static uint8_t reference[90][pixels][4];
    MTLRegion region = MTLRegionMake2D(0, 0, width, height);
    for (int trial = 0; trial < 3; ++trial) {
        reset_particles(particles);
        memset(linearRGB, 0, sizeof(linearRGB));
        [history[0] replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width*8];
        for (int j = 0; j < 90; ++j) @autoreleasepool {
            VjFrame u = music_frame(5*15+2, 4, 5, false);
            float t = (j-65)/60.f;
            u.clock_sec = 4.850008f+t;
            u.time_sec = 5.817112f+t;
            u.passage = 5.0595975f+1.23f*t;
            u.cam_z = 4.882616f+t;
            u.cam_roll = .282504f;
            u.palette_a = u.palette_b = 0;
            u.zoom = 1.264f;
            u.bloom_gain = 1.88f;
            u.feedback = .51914f;
            u.fx_flags = 2u<<16;
            u.particle_accent = .66f;
            u.scatter_age = fmaxf(0, .766667f+t);
            u.scene_a = j < 23 || j >= 65 ? 15 : 16;
            u.scene_b = j < 23 ? 16 : j < 65 ? 15 : VJ_FREEFALL;
            u.scene_morph = j < 23 ? .288f+.141f*j/23 : j < 65 ? .571f+.429f*(j-23)/42 : t*t*.24f;
            id<MTLTexture> prev = history[j&1], next = history[1-(j&1)];
            id<MTLCommandBuffer> cb = [queue commandBuffer];
            advance(cb, update, prev, u);
            draw(cb, scenes[0], prev, next, &u, 0, true);
            draw(cb, capture, next, recording, &u, 0, false);
            [cb commit];
            [cb waitUntilCompleted];
            if (cb.status != MTLCommandBufferStatusCompleted || !check_linear(next, false, 65504)) return false;
            [recording getBytes:clip bytesPerRow:width*4 fromRegion:region mipmapLevel:0];
            if (!trial) memcpy(reference[j], clip, sizeof(clip));
            else if (memcmp(clip, reference[j], sizeof(clip))) {
                fprintf(stderr,"Neon Tunnel retarget changed between runs at frame %d\n",j);
                return false;
            }
            if (j == 65 && !trial) {
                // Reuse the exact same history and particles, without stepping
                // the rig or replacing the next frame in the feedback chain.
                VjFrame solo = u;
                solo.scene_b = solo.scene_a;
                id<MTLTexture> tunnel = target(queue.device, MTLPixelFormatRGBA16Float);
                id<MTLCommandBuffer> control = [queue commandBuffer];
                draw(control, scenes[vj_scene_index(&solo)], prev, tunnel, &solo, 0, true);
                draw(control, capture, tunnel, recording, &solo, 0, false);
                [control commit];
                [control waitUntilCompleted];
                if (control.status != MTLCommandBufferStatusCompleted) return false;
                [recording getBytes:clip bytesPerRow:width*4 fromRegion:region mipmapLevel:0];
                float delta = pixel_change(reference[j]);
                if (delta > .001f) {
                    fprintf(stderr,"Freefall changed Neon Tunnel at zero weight by %.6f/255 at frame 65\n", delta);
                    return false;
                }
                printf("Neon Tunnel at frame 65 vs solo, mean RGB difference %.7f/255\n", delta);
            }
        }
    }
    puts("Neon Tunnel reversal at 23 and Freefall retarget at 65 matched in three 90-frame captures");
    return true;
}

int main(void) {
    @autoreleasepool {
        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        if (!device) { fprintf(stderr, "Metal device required\n"); return 2; }
        NSString *source = [[NSString alloc] initWithBytes:vj_shaders_metal
                                         length:vj_shaders_metal_len encoding:NSUTF8StringEncoding];
        NSError *error = nil;
        id<MTLLibrary> library = [device newLibraryWithSource:source options:[MTLCompileOptions new] error:&error];
        if (!library) { NSLog(@"Shader compilation failed: %@", error); return 2; }
        id<MTLCommandQueue> queue = [device newCommandQueue];
        for (int i = 0; i < VJ_SCENE_PIPELINES; ++i)
            scenes[i] = pipeline(library, @(vj_scene_names[i]), MTLPixelFormatRGBA16Float);
        id<MTLRenderPipelineState> scene = scenes[0];
        id<MTLRenderPipelineState> screen = pipeline(library, @"composite_fs", MTLPixelFormatRGBA16Float);
        id<MTLRenderPipelineState> capture = pipeline(library, @"record_fs", MTLPixelFormatBGRA8Unorm);
        id<MTLTexture> history[2] = {target(device, MTLPixelFormatRGBA16Float), target(device, MTLPixelFormatRGBA16Float)};
        id<MTLTexture> display = target(device, MTLPixelFormatRGBA16Float);
        id<MTLTexture> recording = target(device, MTLPixelFormatBGRA8Unorm);
        MTLRegion region = MTLRegionMake2D(0, 0, width, height);
        [history[0] replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width * sizeof(linearRGB[0])];

        id<MTLComputePipelineState> update = [device newComputePipelineStateWithFunction:
            [library newFunctionWithName:@"update_particles"] error:&error];
        if (!update) { NSLog(@"Particle update pipeline failed: %@", error); return 2; }
        sparks = pipeline(library, @"particle_fs", MTLPixelFormatRGBA16Float);
        wakes = pipeline(library, @"wake_fs", MTLPixelFormatRGBA16Float);
        particles = [device newBufferWithLength:slots * 8 * sizeof(float) options:MTLResourceStorageModeShared];
        id<MTLBuffer> baseline = [device newBufferWithLength:seeds*8*sizeof(float) options:MTLResourceStorageModeShared];
        if (!particles || !baseline) return 2;
        static _Float16 reference[pixels][4];
        int minLit = pixels, maxLit = 0;
        int minMaterial = pixels, maxMaterial = 0, maxMaterialShadow = 0;
        int minLocal = pixels, maxLocal = 0, maxShadow = 0;
        float minLightAttack = 255, minLightHold = 255, minSurfaceGap = 255;
        enum { start = movingFrames + cases * phases, sweep = start + cases * fixed, tactile = sweep + cases * stops * samples,
               trials = 10, end = tactile + cases * stops * trials };
        static _Float16 sharedHistory[pixels][4];
        static uint8_t voices[5][pixels][4];
        static float sharedParticles[slots][8];
        float broadPress = 255, broadHold = 255;
        float onset[4] = {255,255,255,255}, held[4] = {255,255,255,255}, separation = 255;
        float minChange[fixed] = {0}, earlyRoll = 0, minRatio = INFINITY;
        for (int j = 1; j < fixed; ++j) minChange[j] = 255;
        int arcCount = 0, maxRelocated = 0;
        float minPress = 255, minTap = 255, minHold = 255, minRelease = 255, minDifference = 255, maxTail = 0;
        for (int i = 0; i < end; ++i) @autoreleasepool {
            id<MTLTexture> prev = history[i & 1], current = history[1 - (i & 1)];
            if (i == 620) {
                for (int j = 0; j < pixels; ++j) {
                    linearRGB[j][0] = NAN;
                    linearRGB[j][1] = INFINITY;
                    linearRGB[j][2] = -INFINITY;
                }
                [prev replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width * sizeof(linearRGB[0])];
            }
            VjFrame u;
            if (i < movingFrames) u = input_frame(i);
            else if (i < start) u = drop_frame(i - movingFrames);
            else if (i < sweep) u = music_frame((i - start) / fixed, 4, (i - start) % fixed, true);
            else if (i >= tactile) {
                // Snapshot both history and particles. Replay the next frame
                // from that exact state with no player, then A/B/X/Y, then
                // the four held states. No app overlay enters these draws.
                int index = (i - tactile) / trials, j = (i - tactile) % trials;
                u = music_frame(index / stops, index % stops, 8, false);
                u.kick = u.snare = u.buildup = .94f;
                u.bass = u.energy = .9f;
                u.particle_force = 3.4f;
                if (!j) {
                    reset_particles(particles);
                    memset(linearRGB, 0, sizeof(linearRGB));
                    [prev replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width * sizeof(linearRGB[0])];
                } else {
                    if (j == 1) {
                        [prev getBytes:sharedHistory bytesPerRow:width * sizeof(sharedHistory[0]) fromRegion:region mipmapLevel:0];
                        memcpy(sharedParticles, particles.contents, sizeof(sharedParticles));
                    } else {
                        [prev replaceRegion:region mipmapLevel:0 withBytes:sharedHistory bytesPerRow:width * sizeof(sharedHistory[0])];
                        memcpy(particles.contents, sharedParticles, sizeof(sharedParticles));
                    }
                    u.time_sec += u.dt_sec;
                    u.cam_z += .075f;
                    float amount = j < 6 ? 1 : .66f;
                    switch (j) {
                        case 2: case 6: u.squeeze = j == 2 ? 1 : .4f; u.fx_flags = (j == 2 ? 26u : 154u) << 24; break;
                        case 3: case 7: u.surface = amount; u.surface_age = j == 3 ? 0 : 1.15f; break;
                        case 4: case 8: u.particle_accent = amount; u.scatter_age = j == 4 ? 0 : 1.15f; break;
                        case 5: case 9: u.coat = amount; u.coat_age = j == 5 ? 0 : 1.15f; break;
                    }
                }
            } else {
                int index = (i - sweep) / samples;
                u = music_frame(index / stops, index % stops, (i - sweep) % samples, false);
            }
            id<MTLCommandBuffer> commands = [queue commandBuffer];
            if (i >= start) {
                if (i <= sweep) {
                    reset_particles(particles);
                    memset(linearRGB, 0, sizeof(linearRGB));
                    [prev replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width * sizeof(linearRGB[0])];
                }
                if (i >= tactile && (i - tactile) % trials == 8) {
                    // Warm only the short-lived X tail over a constant emitter.
                    // Restore the original seeds before the matched draw.
                    memcpy(baseline.contents, sharedParticles, baseline.length);
                    for (int n=17; n>0; --n) {
                        VjFrame prior = u;
                        prior.time_sec -= n*u.dt_sec;
                        prior.scatter_age -= n*u.dt_sec;
                        advance(commands, update, prev, prior);
                    }
                    id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
                    [blit copyFromBuffer:baseline sourceOffset:0 toBuffer:particles destinationOffset:0 size:baseline.length];
                    [blit endEncoding];
                }
                advance(commands, update, prev, u);
            }
            draw(commands, scene, prev, current, &u, 0, i >= start);
            draw(commands, screen, current, display, &u, 3, false);
            draw(commands, capture, current, recording, &u, 0, false);
            [commands commit];
            [commands waitUntilCompleted];
            if (commands.status != MTLCommandBufferStatusCompleted) {
                NSLog(@"GPU failure at frame %d: %@", i, commands.error);
                return 2;
            }
            bool black = u.blackout == 1 || u.audio_source == 3;
            if (!check_linear(current, black, 65504)) {
                fprintf(stderr, "Invalid scene at frame %d, %u to %u\n",i,u.scene_a,u.scene_b);
                return 1;
            }
            if (i >= tactile) {
                int j = (i - tactile) % trials;
                if (j == 1) memcpy(reference, linearRGB, sizeof(reference));
                if (j == 4 || j == 8) {
                    // Freefall extends existing roll arcs from the gloves and boots.
                    // A luminous tip may move. No change to the stricter
                    // additive-only rule in the other 14 worlds.
                    bool lighting = u.scene_a == 0 || u.scene_a == 4 || u.scene_a == 8;
                    bool material = u.scene_a >= 17 && u.scene_a <= 21;
                    bool arcs = u.scene_a == VJ_FREEFALL;
                    int lit = 0, shadow = 0;
                    float net = 0;
                    FlightState frozen = {0};
                    FlightRig pose = {0};
                    if (arcs) pose=flight_pose(&frozen,&u);
                    for (int k=0; k<pixels; ++k) {
                        float delta = 0, darkest = 0;
                        for (int c=0; c<3; ++c) {
                            float gain = (float)linearRGB[k][c] - (float)reference[k][c];
                            darkest = fminf(darkest, gain);
                            net += gain;
                            if (!material && !lighting && !arcs && gain < 0) { fprintf(stderr, "X dimmed the stage at frame %d\n", i); return 1; }
                            delta = fmaxf(delta, gain);
                        }
                        if (arcs && darkest < 0) {
                            simd_float2 point={(k%width+.5f-width*.5f)/height, (.5f*height-k/width-.5f)/height};
                            float distance=INFINITY;
                            for(int b=0;b<4;b++)
                                distance=fminf(distance,simd_length(point-pose.tip[b].xy));
                            if (distance > .18f) {
                                fprintf(stderr, "Freefall dimmed away from arc at frame %d, distance %f\n",i,distance);
                                return 1;
                            }
                        }
                        lit += delta > .01f;
                        shadow += darkest < -.01f;
                    }
                    if (u.scene_a == VJ_FREEFALL) {
                        // Short electric arcs and reflected gauntlet light.
                        if (net <= 0 || lit < 24 || lit > pixels/2 || shadow > pixels/100) return 1;
                        arcCount++;
                        if (shadow > maxRelocated) maxRelocated=shadow;
                    } else if (material) {
                        if (lit < minMaterial) minMaterial = lit;
                        if (lit > maxMaterial) maxMaterial = lit;
                        if (shadow > maxMaterialShadow) maxMaterialShadow = shadow;
                        if (net <= 0 || lit < pixels/100 || lit >= pixels*95/100 || shadow > pixels/10) {
                            fprintf(stderr, "X surface light out of bounds for %u, frame %d. Lit %d, shadow %d, net %.2f\n",
                                    u.scene_a, i, lit, shadow, net);
                            return 1;
                        }
                    } else if (lighting) {
                        if (lit < minLocal) minLocal = lit;
                        if (lit > maxLocal) maxLocal = lit;
                        if (shadow > maxShadow) maxShadow = shadow;
                    } else {
                        if (lit < minLit) minLit = lit;
                        if (lit > maxLit) maxLit = lit;
                    }
                }
            }
            if (!check_linear(display, black, 3)) {
                fprintf(stderr, "Invalid HDR or display output at frame %d\n", i);
                return 1;
            }
            [recording getBytes:clip bytesPerRow:width * sizeof(clip[0]) fromRegion:region mipmapLevel:0];
            uint8_t peak = 0;
            for (int j = 0; j < pixels; ++j)
                for (int c = 0; c < 3; ++c)
                    if (clip[j][c] > peak) peak = clip[j][c];
            if (black ? peak != 0 : peak < 8) {
                fprintf(stderr, "Unexpected recording peak %u at frame %d\n", peak, i);
                return 1;
            }
            if (i >= tactile) {
                int j = (i - tactile) % trials;
                if (!j) continue;
                if (j <= 5) memcpy(voices[j-1], clip, sizeof(clip));
                if (j > 1) {
                    if ((j == 4 || j == 8) && (u.scene_a == 0 || u.scene_a == 4 || u.scene_a == 8)) {
                        float *floor = j == 4 ? &minLightAttack : &minLightHold;
                        *floor = fminf(*floor, broad_change(voices[0]));
                        if (j == 4) minSurfaceGap = fminf(minSurfaceGap, pixel_change(voices[2]));
                    }
                    if (j == 2) broadPress = fminf(broadPress,broad_change(voices[0]));
                    if (j == 6) broadHold = fminf(broadHold,broad_change(voices[0]));
                    float *delta = j < 6 ? onset : held;
                    int k = (j - 2) % 4;
                    delta[k] = fminf(delta[k], pixel_change(voices[0]));
                    if (j < 6) for (int b=1; b<j-1; ++b) separation = fminf(separation,pixel_change(voices[b]));
                }
                continue;
            }
            if (i < movingFrames || i >= sweep) continue;
            if (i >= start) {
                int j = (i - start) % fixed;
                if (j == 0) {
                    memcpy(resting, clip, sizeof(clip));
                    continue;
                }
                float delta = pixel_change(resting);
                if (delta <= 0.0f || (j == 10 && delta <= earlyRoll)) {
                    fprintf(stderr, "No progression in pair %d, sample %d, delta %.4f\n",
                            (i - start) / fixed, j, delta);
                    return 1;
                }
                if (j == 9) earlyRoll = delta;
                if (j == 10) minRatio = fminf(minRatio, delta / earlyRoll);
                minChange[j] = fminf(minChange[j], delta);
                continue;
            }
            int phase = (i - movingFrames) % phases;
            if (phase == 19) memcpy(resting, clip, sizeof(clip));
            if (phase == 20) minPress = fminf(minPress, pixel_change(resting));
            if (phase == 21) {
                minTap = fminf(minTap, pixel_change(resting));
                memcpy(tap, clip, sizeof(clip));
            }
            if (phase == 36) minHold = fminf(minHold, pixel_change(resting));
            if (phase == 37) {
                minRelease = fminf(minRelease, pixel_change(resting));
                minDifference = fminf(minDifference, pixel_change(tap));
            }
            if (phase == phases - 1) maxTail = fmaxf(maxTail, pixel_change(resting));
        }
        printf("115 pairs, minimum mean absolute RGB changes out of 255: press %.3f, tap %.3f, "
               "hold %.3f, release %.3f, tap vs release %.3f. Worst recovery %.3f\n",
               minPress, minTap, minHold, minRelease, minDifference, maxTail);
        if (minPress < 0.1f || minTap < 1 || minHold < 1 || minRelease < 1 || minDifference < 1 || maxTail > 1)
            return 1;
        printf("Minimum mean RGB changes for bands 0-7 then two roll depths:");
        for (int j = 1; j < fixed; ++j) printf(" %.4f", minChange[j]);
        printf("\nMinimum ratio of peak to early roll change %.3f\n", minRatio);
        printf("Passed %d fixed frames including references and %d retained music frames (%d configurations)\n",
               sweep - start, tactile - sweep, cases * stops);
        printf("%d matched tactile frames. Minimum RGB deltas /255 in A B X Y order, attack", end - tactile);
        for (int j=0; j<4; ++j) printf(" %.3f", onset[j]);
        printf(", hold");
        for (int j=0; j<4; ++j) printf(" %.3f", held[j]);
        printf(", pairwise attack %.3f\n",separation);
        printf("Five material worlds, X light >0.01 in %d to %d / %d pixels, shadow max %d, positive net light\n",
               minMaterial,maxMaterial,pixels,maxMaterialShadow);
        printf("Freefall %d matched X attack/hold frames. Peak moved arc pixels %d, no loss outside glove and boot neighborhoods.\n",arcCount,maxRelocated);
        if (arcCount != 2 * (cases / VJ_WORLD_COUNT) * stops) return 1;
        printf("14 particle-only worlds, X localized gain >0.01 in %d to %d / %d pixels, no dimming\n",minLit,maxLit,pixels);
        printf("Jelly/Tunnel/Laser light >0.01 in %d to %d / %d pixels, local shadow max %d. "
               "Minimum block change at attack %.3f, hold %.3f. Min RGB difference from B %.3f\n",
               minLocal,maxLocal,pixels,maxShadow,minLightAttack,minLightHold,minSurfaceGap);
        if (minLocal < pixels/100 || maxLocal > 9*pixels/10 || maxShadow > 9*pixels/10 ||
            minLightAttack < 1 || minLightHold < .5f || minSurfaceGap < 1) return 1;
        if (minLit < 20 || maxLit > pixels/5 || onset[2] <= 0 || held[2] <= 0) return 1;
        for (int j=0; j<4; ++j) if (j != 2 && (onset[j] < 1 || held[j] < .5 || separation < 1)) return 1;
        // Retain history while moving between the studies and a particle-only
        // world. Repeat X across the midpoint, then black out during the hold.
        const int paths[] = {0, 4, 8, 1};
        for (int src=0; src<4; ++src) for (int dst=0; dst<4; ++dst) if (src != dst) {
            reset_particles(particles);
            memset(linearRGB, 0, sizeof(linearRGB));
            [history[0] replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width*8];
            for (int j=0; j<90; ++j) @autoreleasepool {
                VjFrame u = music_frame(paths[src]*5+dst, 8, 8, false);
                u.time_sec += j*u.dt_sec;
                u.cam_z += .04f*j;
                u.scene_b = paths[dst];
                u.scene_morph = fminf(1.f, j/48.f);
                u.scatter_age = (j < 33 ? j%11 : j-22)*u.dt_sec;
                u.particle_accent = u.scatter_age == 0 ? 1 : fmaxf(0,.66f-fmaxf(0,j-55)/26.f);
                u.blackout = j >= 37 && j <= 39;
                id<MTLCommandBuffer> cb = [queue commandBuffer];
                id<MTLTexture> srcTex = history[j & 1], dstTex = history[1-(j & 1)];
                advance(cb, update, srcTex, u);
                draw(cb, scene, srcTex, dstTex, &u, 0, true);
                draw(cb, screen, dstTex, display, &u, 3, false);
                draw(cb, capture, dstTex, recording, &u, 0, false);
                [cb commit];
                [cb waitUntilCompleted];
                if (cb.status != MTLCommandBufferStatusCompleted ||
                    !check_linear(dstTex, u.blackout == 1, 65504) ||
                    !check_linear(display, u.blackout == 1, 3)) return 1;
                [recording getBytes:clip bytesPerRow:width*sizeof(clip[0]) fromRegion:region mipmapLevel:0];
                unsigned peak = 0;
                for (int k=0; k<pixels; ++k)
                    for (int c=0; c<3; ++c) if (clip[k][c] > peak) peak = clip[k][c];
                if (u.blackout == 1 ? peak != 0 : peak < 8) return 1;
            }
        }
        printf("12 directed X transitions, 1080 frames, exact black in scene, display and capture\n");
        // Pressure stress. These are renderer boundary values, separate
        // from the Blood trigger tests that exercise filtering and timing.
        const float lt[] = {0,.2,.57,.57,0,0,.57,.57,.57,1,1,0,0,.38,0,0,0,0,0,0,0,0,0,0};
        const float rt[] = {0,0,.87,.87,.87,0,.87,0,0,1,.75,1,.66,1,1,0, 0,0,0,0,0,0,0,0};
        const float recoil[] = {0,0,0,0,.61,.12,0,-.55,-.2,0,0,.56,.2,0,0,0, .0021f,0,0,0,-.0021f,0,0,0};
        int checked = 0;
        for (int i=0; i<cases*stops; ++i) {
            reset_particles(particles);
            memset(linearRGB,0,sizeof(linearRGB));
            [history[0] replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width*8];
            for (int j=0; j<24; ++j) @autoreleasepool {
                bool silence = j == 13 || j == 14;
                VjFrame u = music_frame(i/stops,i%stops,silence ? 13 : 8,false);
                u.time_sec += j*u.dt_sec;
                u.clock_sec = u.time_sec;
                u.cam_z += j*.06f;
                u.gravity = lt[j];
                u.bloom_gain = 1+rt[j];
                u.pump = (j == 2 || j == 9 || j == 14);
                u.rebound = recoil[j];
                // Exercise the last signed rebound and pump, then the first
                // idle frame of each. Only the dimmer is down at j == 22.
                if (j == 18) u.pump = .0031f;
                bool active = (j > 0 && j < 15) || j == 16 || j == 18 || j == 20;
                if (active != vj_pressure_active(&u)) {
                    fprintf(stderr,"Unexpected pressure variant at frame %d\n",j);
                    return 1;
                }
                u.zoom = 1.f - .35f*lt[j]+.3f*rt[j]*(1.f-lt[j]);
                u.blackout = (j == 12 || j == 22) ? 1 : lt[j];
                if (j >= 2 && j <= 12) {
                    u.particle_accent = j == 2 ? 1 : .66f;
                    u.scatter_age = (j-2)*u.dt_sec;
                    u.surface = u.coat = .67f;
                    u.surface_age = j < 4 ? -j*u.dt_sec : j*u.dt_sec;
                    u.coat_age = j*u.dt_sec;
                    u.squeeze = j < 4 ? .61f : 0;
                    u.fx_flags = j < 4 ? 178u<<24 : 0;
                    if (j == 4 || j == 11) {
                        u.drop_reveal = u.drop_overdrive = .85f;
                        u.drop_flash = 1.55f;
                    }
                    if (u.blackout == 1) { u.invert_pulse = 1; u.fx_flags |= 2u<<22; }
                }
                id<MTLTexture> src = history[j&1], dst = history[1-(j&1)];
                id<MTLCommandBuffer> cb = [queue commandBuffer];
                advance(cb, update, src, u);
                draw(cb, scene, src, dst, &u, 0, true);
                draw(cb, screen, dst, display, &u, 3, false);
                draw(cb, capture, dst, recording, &u, 0, false);
                [cb commit];
                [cb waitUntilCompleted];
                bool black = u.blackout == 1 || silence;
                if (cb.status != MTLCommandBufferStatusCompleted ||
                    !check_linear(dst,black,65504) || !check_linear(display,black,3)) {
                    fprintf(stderr,"Pressure HDR case %d frame %d failed\n",i,j);
                    return 1;
                }
                [recording getBytes:clip bytesPerRow:width*sizeof(clip[0]) fromRegion:region mipmapLevel:0];
                int peak = 0;
                for (int k=0;k<pixels;++k) for(int c=0;c<3;++c) if (clip[k][c]>peak) peak=clip[k][c];
                if (black ? peak!=0 : peak<8) {
                    fprintf(stderr,"Pressure capture case %d frame %d peak %d failed\n",i,j,peak);
                    return 1;
                }
                ++checked;
            }
        }
        printf("%d pressure frames in %d settings. Finite HDR, exact full LT, manual blackout, live silence and pressure tail switches.\n",
               checked,cases*stops);
        if (!check_strokes(queue, capture, history, recording)) {
            fprintf(stderr, "Local drop or transition endpoint failed\n");
            return 1;
        }
        if (!check_retarget(queue, update, capture, history, recording)) return 1;
        if (!flow_test(queue, update, scene, history)) {
            fprintf(stderr, "X flow continuity or sustained feedback failed\n");
            return 1;
        }
        printf("Minimum A change over a 12x9 block grid, press %.3f, hold %.3f\n",broadPress,broadHold);
        if (broadPress < 1.0 || broadHold < 1.0) return 1;
        printf("Passed %d moving and %d drop frames on %s (%u embedded bytes)\n",
               movingFrames, cases * phases, device.name.UTF8String, vj_shaders_metal_len);
    }
    return 0;
}
