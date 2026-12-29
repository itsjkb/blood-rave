// From bloodrave/native, on macOS with Metal:
// clang -fobjc-arc -O2 -framework Foundation -framework Metal tests/vj_feedback_probe.m -o /tmp/vj-feedback
// /tmp/vj-feedback
//
// Centering the camera used to turn a missed ray into atan2(0,0). With
// bilinear feedback a single invalid channel could black out the whole set.
// Exercise the embedded shader with the host's default fast math settings.
// The final two sweeps include particle update and draw for the spark band.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../vj_abi.h"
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
    bool particles = [fragment isEqualToString:@"particle_fs"];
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
enum { seeds = 16384, stops = 9, samples = 24, fixed = 11 };
static void reset_particles(id<MTLBuffer> particles) {
    float (*data)[8] = particles.contents;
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
    int mood = pair % 4;
    VjFrame u = {
        .width = width, .height = height, .dt_sec = 1.f / 60, .time_sec = 5.35f, .cam_z = 11.23f,
        .scene_a = pair / 4, .scene_b = pair / 4, .symmetry = 6, .palette_a = 3, .palette_b = 3,
        .zoom = 1, .bloom_gain = 1, .intensity = energy[stop], .feedback = 0.61f,
        .input_level = 0.76f, .audio_mode = 1, .recording = 1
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
    if (step == 18 || step == 19) u.drop_flash = 1.6f;
    if (step == 19) u.blackout = u.invert_pulse = 1;
    if (step >= 20) {
        u.scene_b = (u.scene_a + 1) % 12;
        u.scene_morph = 0.25f * (step - 19);
        u.mood_weights[mood] = 1.f - u.scene_morph;
        u.mood_weights[(mood + 1) % 4] = u.scene_morph;
        u.buildup = 0.45f;
    }
    return u;
}

static id<MTLBuffer> particles;
static id<MTLRenderPipelineState> sparks;
static void draw(id<MTLCommandBuffer> commands, id<MTLRenderPipelineState> state,
                 id<MTLTexture> source, id<MTLTexture> dest, const VjFrame *frame, float headroom, bool drawParticles) {
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = dest;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> enc = [commands renderCommandEncoderWithDescriptor:pass];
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
enum { movingFrames = 800, phases = 64, cases = 12 * 4 };
static VjFrame drop_frame(int index) {
    int pair = index / phases, phase = index % phases;
    VjFrame u = input_frame(321);
    u.scene_a = u.scene_b = pair / 4;
    u.scene_morph = 0;
    for (int j = 0; j < 4; ++j) u.mood_weights[j] = j == pair % 4;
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
        id<MTLRenderPipelineState> scene = pipeline(library, @"raymarch_fs", MTLPixelFormatRGBA16Float);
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
        particles = [device newBufferWithLength:seeds * 8 * sizeof(float) options:MTLResourceStorageModeShared];
        if (!particles) return 2;
        enum { start = movingFrames + cases * phases, sweep = start + cases * fixed, end = sweep + cases * stops * samples };
        float minChange[fixed] = {0}, earlyRoll = 0, minRatio = INFINITY;
        for (int j = 1; j < fixed; ++j) minChange[j] = 255;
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
            else {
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
                id<MTLComputeCommandEncoder> enc = [commands computeCommandEncoder];
                [enc setComputePipelineState:update];
                [enc setBuffer:particles offset:0 atIndex:0];
                [enc setBytes:&u length:sizeof(u) atIndex:1];
                [enc dispatchThreads:MTLSizeMake(seeds, 1, 1) threadsPerThreadgroup:MTLSizeMake(256, 1, 1)];
                [enc endEncoding];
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
            if (!check_linear(current, black, 65504) || !check_linear(display, black, 3)) {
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
        printf("48 pairs, minimum mean absolute RGB changes out of 255: press %.3f, tap %.3f, "
               "hold %.3f, release %.3f, tap vs release %.3f. Worst recovery %.3f\n",
               minPress, minTap, minHold, minRelease, minDifference, maxTail);
        if (minPress < 0.1f || minTap < 1 || minHold < 1 || minRelease < 1 || minDifference < 1 || maxTail > 1)
            return 1;
        printf("Minimum mean RGB changes for bands 0-7 then two roll depths:");
        for (int j = 1; j < fixed; ++j) printf(" %.4f", minChange[j]);
        printf("\nMinimum ratio of peak to early roll change %.3f\n", minRatio);
        printf("Passed %d fixed frames including references and %d retained music frames (%d configurations)\n",
               sweep - start, end - sweep, cases * stops);
        printf("Passed %d moving and %d drop frames on %s (%u embedded bytes)\n",
               movingFrames, cases * phases, device.name.UTF8String, vj_shaders_metal_len);
    }
    return 0;
}
