// From bloodrave/native, on macOS with Metal:
// clang -fobjc-arc -O2 -framework Foundation -framework Metal tests/vj_feedback_probe.m -o /tmp/vj-feedback
// /tmp/vj-feedback
//
// Centering the camera used to turn a missed ray into atan2(0,0). With
// bilinear feedback a single invalid channel could black out the whole set.
// Exercise the embedded shader with the host's default fast math settings.
// Omit particles so a stray spark cannot conceal an empty world.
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
    desc.vertexFunction = [library newFunctionWithName:@"fullscreen_vs"];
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

static void draw(id<MTLCommandBuffer> commands, id<MTLRenderPipelineState> state,
                 id<MTLTexture> source, id<MTLTexture> dest, const VjFrame *frame, float headroom) {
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

        float minPress = 255, minTap = 255, minHold = 255, minRelease = 255, minDifference = 255, maxTail = 0;
        for (int i = 0; i < movingFrames + cases * phases; ++i) @autoreleasepool {
            id<MTLTexture> prev = history[i & 1], current = history[1 - (i & 1)];
            if (i == 620) {
                for (int j = 0; j < pixels; ++j) {
                    linearRGB[j][0] = NAN;
                    linearRGB[j][1] = INFINITY;
                    linearRGB[j][2] = -INFINITY;
                }
                [prev replaceRegion:region mipmapLevel:0 withBytes:linearRGB bytesPerRow:width * sizeof(linearRGB[0])];
            }
            VjFrame u = i < movingFrames ? input_frame(i) : drop_frame(i - movingFrames);
            id<MTLCommandBuffer> commands = [queue commandBuffer];
            draw(commands, scene, prev, current, &u, 0);
            draw(commands, screen, current, display, &u, 3);
            draw(commands, capture, current, recording, &u, 0);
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
            if (i < movingFrames) continue;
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
        printf("Passed %d moving and %d drop frames on %s (%u embedded bytes)\n",
               movingFrames, cases * phases, device.name.UTF8String, vj_shaders_metal_len);
    }
    return 0;
}
