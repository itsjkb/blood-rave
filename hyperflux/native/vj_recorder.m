// Native Hardware-Accelerated MP4 (H.264 VideoToolbox + 256kbps AAC System Audio) Recorder.
// Captures clean Metal GPU frames via CVMetalTextureCache (zero-copy IOSurface blit) and
// muxes live CoreAudio System Audio Tap PCM in real time into hyperflux/recordings/*.mp4.

#include "vj_abi.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

static struct {
    AVAssetWriter *writer;
    AVAssetWriterInput *videoInput;
    AVAssetWriterInputPixelBufferAdaptor *adaptor;
    AVAssetWriterInput *audioInput;
    CVMetalTextureCacheRef texCache;
    dispatch_queue_t writeQueue;
    NSString *outputPath;

    uint32_t width;
    uint32_t height;
    double startHostTime;
    int64_t lastVideoPtsUs;
    int64_t audioSampleOffset;
    double audioSampleRate;
    BOOL sessionStarted;
    _Atomic uint32_t active;
} g_rec;

static void append_audio_samples(const float *mono, uint32_t count, double sample_rate) {
    if (!atomic_load_explicit(&g_rec.active, memory_order_acquire) || !mono || count == 0) {
        return;
    }
    // Copy samples into an NSData so the real-time CoreAudio callback never blocks on AVAssetWriter.
    NSData *pcmCopy = [NSData dataWithBytes:mono length:(NSUInteger)count * sizeof(float)];
    double sr = sample_rate > 1000.0 ? sample_rate : 48000.0;

    dispatch_async(g_rec.writeQueue, ^{
        if (!atomic_load_explicit(&g_rec.active, memory_order_acquire)) return;
        if (!g_rec.writer || g_rec.writer.status != AVAssetWriterStatusWriting) return;
        if (!g_rec.sessionStarted || !g_rec.audioInput || !g_rec.audioInput.readyForMoreMediaData) return;

        AudioStreamBasicDescription asbd;
        memset(&asbd, 0, sizeof(asbd));
        asbd.mSampleRate = sr;
        asbd.mFormatID = kAudioFormatLinearPCM;
        asbd.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
        asbd.mFramesPerPacket = 1;
        asbd.mChannelsPerFrame = 1;
        asbd.mBitsPerChannel = 32;
        asbd.mBytesPerPacket = 4;
        asbd.mBytesPerFrame = 4;

        CMFormatDescriptionRef fmtDesc = NULL;
        if (CMAudioFormatDescriptionCreate(kCFAllocatorDefault, &asbd, 0, NULL, 0, NULL, NULL, &fmtDesc) != noErr || !fmtDesc) {
            return;
        }

        size_t dataLen = pcmCopy.length;
        CMBlockBufferRef blockBuf = NULL;
        if (CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, NULL, dataLen, kCFAllocatorDefault,
                                               NULL, 0, dataLen, 0, &blockBuf) != noErr || !blockBuf) {
            CFRelease(fmtDesc);
            return;
        }
        CMBlockBufferReplaceDataBytes(pcmCopy.bytes, blockBuf, 0, dataLen);

        double now = CACurrentMediaTime();
        int64_t ptsUs = (int64_t)((now - g_rec.startHostTime) * 1000000.0);
        if (ptsUs < 0) ptsUs = 0;
        CMTime pts = CMTimeMake(ptsUs, 1000000);

        CMSampleBufferRef sampleBuf = NULL;
        if (CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                kCFAllocatorDefault, blockBuf, fmtDesc, (CMItemCount)count, pts, NULL, &sampleBuf) == noErr && sampleBuf) {
            [g_rec.audioInput appendSampleBuffer:sampleBuf];
            CFRelease(sampleBuf);
        }
        CFRelease(blockBuf);
        CFRelease(fmtDesc);
    });
}

int32_t vj_rec_start(void *mtl_device, uint32_t width, uint32_t height, char *out_path, uint32_t path_cap) {
    if (atomic_load(&g_rec.active)) {
        return 0;
    }
    @autoreleasepool {
        id<MTLDevice> dev = (__bridge id<MTLDevice>)mtl_device;
        if (!dev || width < 64 || height < 64) return -1;

        // Round dimensions to even integers for H.264 compatibility.
        uint32_t encW = width & ~1u;
        uint32_t encH = height & ~1u;

        // Ensure ./recordings directory exists (relative to workspace or ~/Movies/Hyperflux)
        NSString *dir = [[NSFileManager defaultManager].currentDirectoryPath stringByAppendingPathComponent:@"recordings"];
        NSError *err = nil;
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:&err];

        time_t t = time(NULL);
        struct tm tmBuf;
        localtime_r(&t, &tmBuf);
        char fname[96];
        snprintf(fname, sizeof(fname), "hyperflux_%04d%02d%02d_%02d%02d%02d.mp4",
                 tmBuf.tm_year + 1900, tmBuf.tm_mon + 1, tmBuf.tm_mday,
                 tmBuf.tm_hour, tmBuf.tm_min, tmBuf.tm_sec);
        NSString *fullPath = [dir stringByAppendingPathComponent:[NSString stringWithUTF8String:fname]];
        NSURL *fileURL = [NSURL fileURLWithPath:fullPath];
        [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];

        AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:fileURL fileType:AVFileTypeMPEG4 error:&err];
        if (!writer || err) {
            fprintf(stderr, "hyperflux: AVAssetWriter init failed: %s\n",
                    err ? err.localizedDescription.UTF8String : "unknown");
            return -2;
        }

        // High-bitrate hardware H.264 suitable for crisp 4K / 1440p nightclub visuals
        double pixels = (double)encW * (double)encH;
        NSInteger bitrate = (pixels > 4000000.0) ? 38000000 : 20000000;
        NSDictionary *videoSettings = @{
            AVVideoCodecKey: AVVideoCodecTypeH264,
            AVVideoWidthKey: @(encW),
            AVVideoHeightKey: @(encH),
            AVVideoCompressionPropertiesKey: @{
                AVVideoAverageBitRateKey: @(bitrate),
                AVVideoExpectedSourceFrameRateKey: @60,
                AVVideoMaxKeyFrameIntervalKey: @60,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            }
        };
        AVAssetWriterInput *vIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo
                                                                     outputSettings:videoSettings];
        vIn.expectsMediaDataInRealTime = YES;

        NSDictionary *pbAttrs = @{
            (NSString *)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (NSString *)kCVPixelBufferWidthKey: @(encW),
            (NSString *)kCVPixelBufferHeightKey: @(encH),
            (NSString *)kCVPixelBufferMetalCompatibilityKey: @YES,
            (NSString *)kCVPixelBufferIOSurfacePropertiesKey: @{}
        };
        AVAssetWriterInputPixelBufferAdaptor *adaptor =
            [AVAssetWriterInputPixelBufferAdaptor assetWriterInputPixelBufferAdaptorWithAssetWriterInput:vIn
                                                                             sourcePixelBufferAttributes:pbAttrs];

        double sr = vj_audio_get_sample_rate();
        NSDictionary *audioSettings = @{
            AVFormatIDKey: @(kAudioFormatMPEG4AAC),
            AVSampleRateKey: @(sr),
            AVNumberOfChannelsKey: @1,
            AVEncoderBitRateKey: @256000
        };
        AVAssetWriterInput *aIn = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeAudio
                                                                     outputSettings:audioSettings];
        aIn.expectsMediaDataInRealTime = YES;

        if (![writer canAddInput:vIn] || ![writer canAddInput:aIn]) {
            fprintf(stderr, "hyperflux: cannot add AVAssetWriter inputs\n");
            return -3;
        }
        [writer addInput:vIn];
        [writer addInput:aIn];

        CVMetalTextureCacheRef cache = NULL;
        if (CVMetalTextureCacheCreate(kCFAllocatorDefault, NULL, dev, NULL, &cache) != kCVReturnSuccess || !cache) {
            fprintf(stderr, "hyperflux: CVMetalTextureCacheCreate failed\n");
            return -4;
        }

        if (![writer startWriting]) {
            fprintf(stderr, "hyperflux: AVAssetWriter startWriting failed: %s\n",
                    writer.error ? writer.error.localizedDescription.UTF8String : "unknown");
            CFRelease(cache);
            return -5;
        }

        if (!g_rec.writeQueue) {
            g_rec.writeQueue = dispatch_queue_create("com.hyperflux.recorder", DISPATCH_QUEUE_SERIAL);
        }

        g_rec.writer = writer;
        g_rec.videoInput = vIn;
        g_rec.adaptor = adaptor;
        g_rec.audioInput = aIn;
        g_rec.texCache = cache;
        g_rec.outputPath = fullPath;
        g_rec.width = encW;
        g_rec.height = encH;
        g_rec.startHostTime = CACurrentMediaTime();
        g_rec.lastVideoPtsUs = -1;
        g_rec.audioSampleOffset = 0;
        g_rec.audioSampleRate = sr;
        g_rec.sessionStarted = NO;

        atomic_store_explicit(&g_rec.active, 1u, memory_order_release);
        vj_audio_set_record_cb(append_audio_samples);

        if (out_path && path_cap > 0) {
            snprintf(out_path, path_cap, "%s", fullPath.UTF8String);
        }
        fprintf(stderr, "hyperflux: Recording started -> %s (%ux%u @ %.0fHz audio)\n",
                fullPath.UTF8String, encW, encH, sr);
        return 0;
    }
}

int32_t vj_rec_is_active(void) {
    return atomic_load_explicit(&g_rec.active, memory_order_acquire) ? 1 : 0;
}

float vj_rec_elapsed_sec(void) {
    if (!atomic_load_explicit(&g_rec.active, memory_order_acquire)) return 0.0f;
    double dt = CACurrentMediaTime() - g_rec.startHostTime;
    return dt > 0.0 ? (float)dt : 0.0f;
}

void vj_rec_submit_texture(void *mtl_cmd_buf, void *mtl_src_texture) {
    if (!atomic_load_explicit(&g_rec.active, memory_order_acquire)) return;
    @autoreleasepool {
        id<MTLCommandBuffer> cb = (__bridge id<MTLCommandBuffer>)mtl_cmd_buf;
        id<MTLTexture> src = (__bridge id<MTLTexture>)mtl_src_texture;
        if (!cb || !src || !g_rec.adaptor || !g_rec.adaptor.pixelBufferPool) return;
        if (!g_rec.videoInput.readyForMoreMediaData) return;

        CVPixelBufferRef pb = NULL;
        if (CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, g_rec.adaptor.pixelBufferPool, &pb) != kCVReturnSuccess || !pb) {
            return;
        }

        CVMetalTextureRef cvTex = NULL;
        CVReturn cvRet = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, g_rec.texCache, pb, NULL,
            MTLPixelFormatBGRA8Unorm, g_rec.width, g_rec.height, 0, &cvTex);
        if (cvRet != kCVReturnSuccess || !cvTex) {
            CVPixelBufferRelease(pb);
            return;
        }

        id<MTLTexture> dst = CVMetalTextureGetTexture(cvTex);
        uint32_t copyW = (uint32_t)src.width < g_rec.width ? (uint32_t)src.width : g_rec.width;
        uint32_t copyH = (uint32_t)src.height < g_rec.height ? (uint32_t)src.height : g_rec.height;

        id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
        [blit copyFromTexture:src
                  sourceSlice:0
                  sourceLevel:0
                 sourceOrigin:MTLOriginMake(0, 0, 0)
                   sourceSize:MTLSizeMake(copyW, copyH, 1)
                    toTexture:dst
             destinationSlice:0
             destinationLevel:0
            destinationOrigin:MTLOriginMake(0, 0, 0)];
        [blit endEncoding];

        double now = CACurrentMediaTime();
        int64_t ptsUs = (int64_t)((now - g_rec.startHostTime) * 1000000.0);
        if (ptsUs <= g_rec.lastVideoPtsUs) {
            ptsUs = g_rec.lastVideoPtsUs + 1000;
        }
        g_rec.lastVideoPtsUs = ptsUs;

        [cb addCompletedHandler:^(id<MTLCommandBuffer> _Nonnull completed) {
            (void)completed;
            dispatch_async(g_rec.writeQueue, ^{
                if (atomic_load_explicit(&g_rec.active, memory_order_acquire) &&
                    g_rec.writer && g_rec.writer.status == AVAssetWriterStatusWriting) {
                    CMTime pts = CMTimeMake(ptsUs, 1000000);
                    if (!g_rec.sessionStarted) {
                        [g_rec.writer startSessionAtSourceTime:pts];
                        g_rec.sessionStarted = YES;
                    }
                    if (g_rec.videoInput.readyForMoreMediaData) {
                        [g_rec.adaptor appendPixelBuffer:pb withPresentationTime:pts];
                    }
                }
                CFRelease(cvTex);
                CVPixelBufferRelease(pb);
            });
        }];
    }
}

void vj_rec_stop(char *out_saved_path, uint32_t path_cap) {
    if (!atomic_exchange_explicit(&g_rec.active, 0u, memory_order_acq_rel)) {
        return;
    }
    vj_audio_set_record_cb(NULL);

    NSString *savedPath = g_rec.outputPath;
    if (out_saved_path && path_cap > 0 && savedPath) {
        snprintf(out_saved_path, path_cap, "%s", savedPath.UTF8String);
    }

    AVAssetWriter *writer = g_rec.writer;
    AVAssetWriterInput *vIn = g_rec.videoInput;
    AVAssetWriterInput *aIn = g_rec.audioInput;
    CVMetalTextureCacheRef cache = g_rec.texCache;

    dispatch_sync(g_rec.writeQueue, ^{
        if (writer && writer.status == AVAssetWriterStatusWriting) {
            if (!g_rec.sessionStarted) {
                [writer startSessionAtSourceTime:kCMTimeZero];
            }
            [vIn markAsFinished];
            [aIn markAsFinished];
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            [writer finishWritingWithCompletionHandler:^{
                dispatch_semaphore_signal(sem);
            }];
            dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
            if (writer.status == AVAssetWriterStatusCompleted) {
                fprintf(stderr, "hyperflux: Clip saved -> %s\n", savedPath ? savedPath.UTF8String : "clip.mp4");
            } else {
                fprintf(stderr, "hyperflux: Recording finalize error: %s\n",
                        writer.error ? writer.error.localizedDescription.UTF8String : "unknown");
            }
        }
        if (cache) {
            CVMetalTextureCacheFlush(cache, 0);
            CFRelease(cache);
        }
        g_rec.writer = nil;
        g_rec.videoInput = nil;
        g_rec.adaptor = nil;
        g_rec.audioInput = nil;
        g_rec.texCache = NULL;
        g_rec.sessionStarted = NO;
    });
}
