// Native Hardware-Accelerated MP4 (H.264 VideoToolbox + 256kbps AAC System Audio) Recorder.
// Captures clean Metal GPU frames via CVMetalTextureCache (zero-copy IOSurface blit) and
// muxes live CoreAudio System Audio Tap PCM in real time into hyperflux/recordings/*.mp4.
//
// Each recording owns an immutable VjRecSession object captured strongly by every queued
// audio, GPU-completion, and finalize block, so vj_rec_stop() never clears objects out
// from under in-flight work (N3).

#include "vj_abi.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>

@interface VjRecSession : NSObject {
@public
    _Atomic uint32_t accepting;
    _Atomic uint64_t videoFramesSubmitted;
    _Atomic uint64_t videoFramesWritten;
    _Atomic uint64_t videoFramesDropped;
    _Atomic uint64_t audioBuffersWritten;
    _Atomic uint64_t allocFailures;
    _Atomic uint64_t discardedAfterStop;
    _Atomic int32_t writerFailed;
}
@property (nonatomic, strong) AVAssetWriter *writer;
@property (nonatomic, strong) AVAssetWriterInput *videoInput;
@property (nonatomic, strong) AVAssetWriterInputPixelBufferAdaptor *adaptor;
@property (nonatomic, strong) AVAssetWriterInput *audioInput;
@property (nonatomic, assign) CVMetalTextureCacheRef texCache;
@property (nonatomic, strong) dispatch_group_t inflightGroup;
@property (nonatomic, copy) NSString *outputPath;
@property (nonatomic, copy) NSString *baseName;
@property (nonatomic, assign) uint32_t width;
@property (nonatomic, assign) uint32_t height;
@property (nonatomic, assign) double startHostTime;
@property (nonatomic, assign) int64_t lastVideoPtsUs;
@property (nonatomic, assign) int64_t lastAudioPtsUs;
@property (nonatomic, assign) double audioSampleRate;
@property (nonatomic, assign) BOOL sessionStarted;
@end

@implementation VjRecSession
- (void)dealloc {
    if (_texCache) {
        CVMetalTextureCacheFlush(_texCache, 0);
        CFRelease(_texCache);
        _texCache = NULL;
    }
}
@end

static struct {
    os_unfair_lock stateLock;
    VjRecSession *currentSession;
    VjRecSession *lastSession;
    dispatch_queue_t writeQueue;
    dispatch_group_t finalizeGroup;

    _Atomic uint32_t active;
    _Atomic uint32_t finalizing;

    os_unfair_lock outcomeLock;
    int32_t outcomeState;
    uint64_t outcomeSeq;
    char outcomeName[128];
} g_rec = {
    .stateLock = OS_UNFAIR_LOCK_INIT,
    .outcomeLock = OS_UNFAIR_LOCK_INIT,
};

static void vj_rec_set_outcome(int32_t state, const char *baseName) {
    os_unfair_lock_lock(&g_rec.outcomeLock);
    g_rec.outcomeState = state;
    g_rec.outcomeSeq++;
    if (baseName) {
        snprintf(g_rec.outcomeName, sizeof(g_rec.outcomeName), "%s", baseName);
    } else if (state == VJ_REC_OUTCOME_NONE) {
        g_rec.outcomeName[0] = '\0';
    }
    os_unfair_lock_unlock(&g_rec.outcomeLock);
}

static VjRecSession *vj_rec_get_current_session(void) {
    os_unfair_lock_lock(&g_rec.stateLock);
    VjRecSession *s = g_rec.currentSession;
    os_unfair_lock_unlock(&g_rec.stateLock);
    return s;
}

static VjRecSession *vj_rec_get_stats_session(void) {
    os_unfair_lock_lock(&g_rec.stateLock);
    VjRecSession *s = g_rec.currentSession ? g_rec.currentSession : g_rec.lastSession;
    os_unfair_lock_unlock(&g_rec.stateLock);
    return s;
}

static void append_audio_samples(const float *mono, uint32_t count, double sample_rate) {
    if (!mono || count == 0) return;

    // Serialize admission with vj_rec_stop() under stateLock so stop cannot detach
    // and notify an empty inflightGroup before we enter it.
    VjRecSession *sess = nil;
    dispatch_queue_t wq = nil;
    dispatch_group_t grp = nil;
    os_unfair_lock_lock(&g_rec.stateLock);
    VjRecSession *cur = g_rec.currentSession;
    if (cur && g_rec.writeQueue && cur.inflightGroup &&
        atomic_load_explicit(&cur->accepting, memory_order_acquire)) {
        sess = cur;
        wq = g_rec.writeQueue;
        grp = cur.inflightGroup;
        dispatch_group_enter(grp);
    }
    os_unfair_lock_unlock(&g_rec.stateLock);
    if (!sess) return;

    // Capture host timestamp and copy PCM outside the lock.
    double cbHostTime = CACurrentMediaTime();
    NSData *pcmCopy = [NSData dataWithBytes:mono length:(NSUInteger)count * sizeof(float)];
    double sr = sample_rate > 1000.0 ? sample_rate : 48000.0;

    dispatch_async(wq, ^{
        AVAssetWriter *writer = sess.writer;
        AVAssetWriterInput *audioInput = sess.audioInput;
        if (!writer || writer.status != AVAssetWriterStatusWriting) {
            if (writer && writer.status == AVAssetWriterStatusFailed) {
                atomic_store_explicit(&sess->writerFailed, 1, memory_order_release);
            }
            dispatch_group_leave(grp);
            return;
        }
        if (!sess.sessionStarted || !audioInput || !audioInput.readyForMoreMediaData) {
            dispatch_group_leave(grp);
            return;
        }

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
            dispatch_group_leave(grp);
            return;
        }

        size_t dataLen = pcmCopy.length;
        CMBlockBufferRef blockBuf = NULL;
        if (CMBlockBufferCreateWithMemoryBlock(kCFAllocatorDefault, NULL, dataLen, kCFAllocatorDefault,
                                               NULL, 0, dataLen, 0, &blockBuf) != noErr || !blockBuf) {
            CFRelease(fmtDesc);
            dispatch_group_leave(grp);
            return;
        }
        CMBlockBufferReplaceDataBytes(pcmCopy.bytes, blockBuf, 0, dataLen);

        int64_t hostPtsUs = (int64_t)((cbHostTime - sess.startHostTime) * 1000000.0);
        if (hostPtsUs < 0) hostPtsUs = 0;
        int64_t ptsUs = hostPtsUs;
        if (sess.lastAudioPtsUs >= 0) {
            int64_t expectedUs = sess.lastAudioPtsUs;
            if (llabs(hostPtsUs - expectedUs) <= 40000) {
                ptsUs = expectedUs;
            }
        }
        int64_t durUs = (int64_t)llround(((double)count / sr) * 1000000.0);
        sess.lastAudioPtsUs = ptsUs + (durUs > 0 ? durUs : 1);
        CMTime pts = CMTimeMake(ptsUs, 1000000);

        CMSampleBufferRef sampleBuf = NULL;
        if (CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                kCFAllocatorDefault, blockBuf, fmtDesc, (CMItemCount)count, pts, NULL, &sampleBuf) == noErr && sampleBuf) {
            if ([audioInput appendSampleBuffer:sampleBuf]) {
                atomic_fetch_add_explicit(&sess->audioBuffersWritten, 1u, memory_order_relaxed);
            } else if (writer.status == AVAssetWriterStatusFailed) {
                atomic_store_explicit(&sess->writerFailed, 1, memory_order_release);
            }
            CFRelease(sampleBuf);
        }
        CFRelease(blockBuf);
        CFRelease(fmtDesc);
        dispatch_group_leave(grp);
    });
}

int32_t vj_rec_start(void *mtl_device, uint32_t width, uint32_t height, char *out_path, uint32_t path_cap) {
    if (atomic_load_explicit(&g_rec.active, memory_order_acquire)) {
        return 0;
    }
    if (atomic_load_explicit(&g_rec.finalizing, memory_order_acquire)) {
        fprintf(stderr, "hyperflux: previous recording still finalizing; retry start shortly\n");
        return -6;
    }
    @autoreleasepool {
        id<MTLDevice> dev = (__bridge id<MTLDevice>)mtl_device;
        if (!dev || width < 64 || height < 64) return -1;

        uint32_t encW = width & ~1u;
        uint32_t encH = height & ~1u;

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
        NSString *baseName = [NSString stringWithUTF8String:fname];
        NSURL *fileURL = [NSURL fileURLWithPath:fullPath];
        [[NSFileManager defaultManager] removeItemAtURL:fileURL error:nil];

        AVAssetWriter *writer = [AVAssetWriter assetWriterWithURL:fileURL fileType:AVFileTypeMPEG4 error:&err];
        if (!writer || err) {
            fprintf(stderr, "hyperflux: AVAssetWriter init failed: %s\n",
                    err ? err.localizedDescription.UTF8String : "unknown");
            return -2;
        }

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

        VjRecSession *sess = [[VjRecSession alloc] init];
        sess.writer = writer;
        sess.videoInput = vIn;
        sess.adaptor = adaptor;
        sess.audioInput = aIn;
        sess.texCache = cache;
        sess.inflightGroup = dispatch_group_create();
        sess.outputPath = fullPath;
        sess.baseName = baseName;
        sess.width = encW;
        sess.height = encH;
        sess.startHostTime = CACurrentMediaTime();
        sess.lastVideoPtsUs = -1;
        sess.lastAudioPtsUs = -1;
        sess.audioSampleRate = sr;
        sess.sessionStarted = NO;
        atomic_store_explicit(&sess->accepting, 1u, memory_order_release);

        os_unfair_lock_lock(&g_rec.stateLock);
        if (!g_rec.writeQueue) {
            g_rec.writeQueue = dispatch_queue_create("com.hyperflux.recorder", DISPATCH_QUEUE_SERIAL);
        }
        if (!g_rec.finalizeGroup) {
            g_rec.finalizeGroup = dispatch_group_create();
        }
        g_rec.currentSession = sess;
        g_rec.lastSession = sess;
        os_unfair_lock_unlock(&g_rec.stateLock);

        atomic_store_explicit(&g_rec.active, 1u, memory_order_release);
        vj_rec_set_outcome(VJ_REC_OUTCOME_NONE, "");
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
    VjRecSession *sess = vj_rec_get_current_session();
    if (!sess || !atomic_load_explicit(&sess->accepting, memory_order_acquire)) return 0.0f;
    double dt = CACurrentMediaTime() - sess.startHostTime;
    return dt > 0.0 ? (float)dt : 0.0f;
}

void vj_rec_submit_texture(void *mtl_cmd_buf, void *mtl_src_texture) {
    VjRecSession *sess = vj_rec_get_current_session();
    if (!sess || !atomic_load_explicit(&sess->accepting, memory_order_acquire)) return;
    @autoreleasepool {
        id<MTLCommandBuffer> cb = (__bridge id<MTLCommandBuffer>)mtl_cmd_buf;
        id<MTLTexture> src = (__bridge id<MTLTexture>)mtl_src_texture;
        if (!cb || !src) return;
        atomic_fetch_add_explicit(&sess->videoFramesSubmitted, 1u, memory_order_relaxed);
        if (!sess.adaptor || !sess.adaptor.pixelBufferPool) {
            atomic_fetch_add_explicit(&sess->allocFailures, 1u, memory_order_relaxed);
            atomic_fetch_add_explicit(&sess->videoFramesDropped, 1u, memory_order_relaxed);
            return;
        }
        if (!sess.videoInput.readyForMoreMediaData) {
            atomic_fetch_add_explicit(&sess->videoFramesDropped, 1u, memory_order_relaxed);
            return;
        }

        CVPixelBufferRef pb = NULL;
        if (CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, sess.adaptor.pixelBufferPool, &pb) != kCVReturnSuccess || !pb) {
            atomic_fetch_add_explicit(&sess->allocFailures, 1u, memory_order_relaxed);
            atomic_fetch_add_explicit(&sess->videoFramesDropped, 1u, memory_order_relaxed);
            return;
        }

        CVMetalTextureRef cvTex = NULL;
        CVReturn cvRet = CVMetalTextureCacheCreateTextureFromImage(
            kCFAllocatorDefault, sess.texCache, pb, NULL,
            MTLPixelFormatBGRA8Unorm, sess.width, sess.height, 0, &cvTex);
        if (cvRet != kCVReturnSuccess || !cvTex) {
            CVPixelBufferRelease(pb);
            atomic_fetch_add_explicit(&sess->allocFailures, 1u, memory_order_relaxed);
            atomic_fetch_add_explicit(&sess->videoFramesDropped, 1u, memory_order_relaxed);
            return;
        }

        id<MTLTexture> dst = CVMetalTextureGetTexture(cvTex);
        uint32_t copyW = (uint32_t)src.width < sess.width ? (uint32_t)src.width : sess.width;
        uint32_t copyH = (uint32_t)src.height < sess.height ? (uint32_t)src.height : sess.height;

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
        int64_t ptsUs = (int64_t)((now - sess.startHostTime) * 1000000.0);
        if (ptsUs <= sess.lastVideoPtsUs) {
            ptsUs = sess.lastVideoPtsUs + 1000;
        }
        sess.lastVideoPtsUs = ptsUs;

        dispatch_queue_t wq = g_rec.writeQueue;
        dispatch_group_enter(sess.inflightGroup);
        [cb addCompletedHandler:^(id<MTLCommandBuffer> _Nonnull completed) {
            BOOL cbFailed = (completed.status == MTLCommandBufferStatusError);
            dispatch_async(wq, ^{
                // Every accepted submission drains through the serial writer queue before
                // finishWriting runs via dispatch_group_notify(sess.inflightGroup, wq, ...).
                if (cbFailed) {
                    atomic_fetch_add_explicit(&sess->videoFramesDropped, 1u, memory_order_relaxed);
                } else if (sess.writer && sess.writer.status == AVAssetWriterStatusWriting) {
                    CMTime pts = CMTimeMake(ptsUs, 1000000);
                    if (!sess.sessionStarted) {
                        [sess.writer startSessionAtSourceTime:pts];
                        sess.sessionStarted = YES;
                    }
                    if (sess.videoInput.readyForMoreMediaData) {
                        if ([sess.adaptor appendPixelBuffer:pb withPresentationTime:pts]) {
                            atomic_fetch_add_explicit(&sess->videoFramesWritten, 1u, memory_order_relaxed);
                        } else {
                            atomic_fetch_add_explicit(&sess->videoFramesDropped, 1u, memory_order_relaxed);
                            if (sess.writer.status == AVAssetWriterStatusFailed) {
                                atomic_store_explicit(&sess->writerFailed, 1, memory_order_release);
                            }
                        }
                    } else {
                        atomic_fetch_add_explicit(&sess->videoFramesDropped, 1u, memory_order_relaxed);
                    }
                } else {
                    atomic_fetch_add_explicit(&sess->discardedAfterStop, 1u, memory_order_relaxed);
                    if (sess.writer && sess.writer.status == AVAssetWriterStatusFailed) {
                        atomic_store_explicit(&sess->writerFailed, 1, memory_order_release);
                    }
                }
                CFRelease(cvTex);
                CVPixelBufferRelease(pb);
                dispatch_group_leave(sess.inflightGroup);
            });
        }];
    }
}

void vj_rec_stop(char *out_saved_path, uint32_t path_cap) {
    if (!atomic_exchange_explicit(&g_rec.active, 0u, memory_order_acq_rel)) {
        return;
    }
    vj_audio_set_record_cb(NULL);

    os_unfair_lock_lock(&g_rec.stateLock);
    VjRecSession *sess = g_rec.currentSession;
    if (sess) {
        // Flip accepting=0 under stateLock BEFORE detaching currentSession so audio admission
        // either enters inflightGroup before we notify or observes no active session.
        atomic_store_explicit(&sess->accepting, 0u, memory_order_release);
    }
    g_rec.currentSession = nil;
    dispatch_queue_t wq = g_rec.writeQueue;
    dispatch_group_t grp = g_rec.finalizeGroup;
    os_unfair_lock_unlock(&g_rec.stateLock);

    if (!sess) return;

    if (out_saved_path && path_cap > 0 && sess.outputPath) {
        snprintf(out_saved_path, path_cap, "%s", sess.outputPath.UTF8String);
    }

    if (!wq || !grp || !sess.inflightGroup) {
        atomic_store_explicit(&sess->writerFailed, 1, memory_order_release);
        vj_rec_set_outcome(VJ_REC_OUTCOME_FAILED, sess.baseName.UTF8String);
        return;
    }

    atomic_store_explicit(&g_rec.finalizing, 1u, memory_order_release);
    vj_rec_set_outcome(VJ_REC_OUTCOME_SAVING, sess.baseName.UTF8String);

    dispatch_group_enter(grp);
    dispatch_group_notify(sess.inflightGroup, wq, ^{
        int32_t finalState = VJ_REC_OUTCOME_FAILED;
        AVAssetWriter *writer = sess.writer;
        if (writer && writer.status == AVAssetWriterStatusWriting) {
            if (!sess.sessionStarted) {
                [writer startSessionAtSourceTime:kCMTimeZero];
                sess.sessionStarted = YES;
            }
            [sess.videoInput markAsFinished];
            [sess.audioInput markAsFinished];
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            [writer finishWritingWithCompletionHandler:^{
                dispatch_semaphore_signal(sem);
            }];
            long waitRc = dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC)));
            if (waitRc == 0 && writer.status == AVAssetWriterStatusCompleted) {
                finalState = VJ_REC_OUTCOME_SAVED;
                fprintf(stderr,
                        "hyperflux: Clip saved -> %s (submitted=%llu video=%llu dropped=%llu alloc_fail=%llu discarded=%llu audio_bufs=%llu)\n",
                        sess.outputPath ? sess.outputPath.UTF8String : "clip.mp4",
                        (unsigned long long)atomic_load_explicit(&sess->videoFramesSubmitted, memory_order_relaxed),
                        (unsigned long long)atomic_load_explicit(&sess->videoFramesWritten, memory_order_relaxed),
                        (unsigned long long)atomic_load_explicit(&sess->videoFramesDropped, memory_order_relaxed),
                        (unsigned long long)atomic_load_explicit(&sess->allocFailures, memory_order_relaxed),
                        (unsigned long long)atomic_load_explicit(&sess->discardedAfterStop, memory_order_relaxed),
                        (unsigned long long)atomic_load_explicit(&sess->audioBuffersWritten, memory_order_relaxed));
            } else {
                atomic_store_explicit(&sess->writerFailed, 1, memory_order_release);
                fprintf(stderr, "hyperflux: Recording finalize error: %s\n",
                        (waitRc != 0) ? "timeout" :
                        (writer.error ? writer.error.localizedDescription.UTF8String : "unknown"));
            }
        } else {
            atomic_store_explicit(&sess->writerFailed, 1, memory_order_release);
        }
        vj_rec_set_outcome(finalState, sess.baseName.UTF8String);
        atomic_store_explicit(&g_rec.finalizing, 0u, memory_order_release);
        dispatch_group_leave(grp);
    });
}

void vj_rec_wait_finalize(void) {
    os_unfair_lock_lock(&g_rec.stateLock);
    dispatch_group_t grp = g_rec.finalizeGroup;
    os_unfair_lock_unlock(&g_rec.stateLock);
    if (grp) {
        dispatch_group_wait(grp, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)));
    }
}

void vj_rec_get_stats(uint64_t *out_written, uint64_t *out_dropped, uint64_t *out_audio, int32_t *out_failed, int32_t *out_finalizing) {
    VjRecSession *sess = vj_rec_get_stats_session();
    if (out_written) *out_written = sess ? atomic_load_explicit(&sess->videoFramesWritten, memory_order_relaxed) : 0u;
    if (out_dropped) *out_dropped = sess ? atomic_load_explicit(&sess->videoFramesDropped, memory_order_relaxed) : 0u;
    if (out_audio) *out_audio = sess ? atomic_load_explicit(&sess->audioBuffersWritten, memory_order_relaxed) : 0u;
    if (out_failed) *out_failed = sess ? atomic_load_explicit(&sess->writerFailed, memory_order_acquire) : 0;
    if (out_finalizing) *out_finalizing = (int32_t)atomic_load_explicit(&g_rec.finalizing, memory_order_acquire);
}

void vj_rec_get_extra_stats(uint64_t *out_alloc_failures, uint64_t *out_discarded_after_stop) {
    VjRecSession *sess = vj_rec_get_stats_session();
    if (out_alloc_failures) *out_alloc_failures = sess ? atomic_load_explicit(&sess->allocFailures, memory_order_relaxed) : 0u;
    if (out_discarded_after_stop) *out_discarded_after_stop = sess ? atomic_load_explicit(&sess->discardedAfterStop, memory_order_relaxed) : 0u;
}

uint64_t vj_rec_get_submitted(void) {
    VjRecSession *sess = vj_rec_get_stats_session();
    return sess ? atomic_load_explicit(&sess->videoFramesSubmitted, memory_order_relaxed) : 0u;
}

uint64_t vj_rec_get_outcome(int32_t *out_state, char *out_name, uint32_t name_cap) {
    os_unfair_lock_lock(&g_rec.outcomeLock);
    uint64_t seq = g_rec.outcomeSeq;
    if (out_state) *out_state = g_rec.outcomeState;
    if (out_name && name_cap > 0) {
        snprintf(out_name, name_cap, "%s", g_rec.outcomeName);
    }
    os_unfair_lock_unlock(&g_rec.outcomeLock);
    return seq;
}
