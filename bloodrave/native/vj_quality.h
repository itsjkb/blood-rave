#ifndef BLOODRAVE_QUALITY_H
#define BLOODRAVE_QUALITY_H

#include <math.h>
#include <stdbool.h>
#include <stdint.h>

// Renderer only. One step changes the width by at most 1/24 of the cap.
// Don't shrink small windows or let a high custom cap force a large floor.
enum { VJ_DETAIL_STEPS = 12 };
typedef struct {
    uint32_t cap, step, limit, busy, cool;
    uint64_t epoch, last;
    uint32_t misses;
    double ms, work;
    uint32_t warm, light, late, heavy, overlap, backlog;
    bool recovering;
} VjQuality;

static inline uint32_t vj_quality_width(const VjQuality *q) {
    return q->step ? ((q->cap * (24 - q->step) / 24) & ~15u) : q->cap;
}

static inline uint32_t vj_quality_height(uint32_t w, uint32_t outW, uint32_t outH) {
    uint32_t h = (uint32_t)((double)outH * ((double)w / outW));
    return h < 64 ? 64 : h;
}

static inline void vj_quality_start(VjQuality *q, uint32_t cap, bool adaptive) {
    uint32_t step = q->step;
    *q = (VjQuality){ .cap = cap, .epoch = q->epoch + 1 };
    while (adaptive && q->limit < VJ_DETAIL_STEPS &&
            ((cap * (23 - q->limit) / 24) & ~15u) >= 768u) q->limit++;
    // A resize invalidates GPU samples, not the current quality choice.
    q->step = step < q->limit ? step : q->limit;
}

static inline void vj_quality_pause(VjQuality *q) {
    // A pause, nil drawable or resize invalidates delayed measurements.
    q->epoch++;
    q->heavy = q->overlap = q->backlog = 0;
    q->busy = q->cool = q->misses = q->light = q->warm = q->late = 0;
    q->work = 0;
    q->recovering = false;
}

// Supply completed GPU work only. No display intervals or wall-clock gaps.
// Epochs also reject in-flight work from the previous resolution.
static inline void vj_quality_complete(VjQuality *q, uint64_t epoch, uint64_t frame, double ms, bool blend, uint32_t pending) {
    if (epoch != q->epoch || frame <= q->last || !isfinite(ms) || ms <= 0 || !q->limit) return;
    q->last = frame;
    q->ms = ms;
    q->misses = (q->misses << 1) | (ms > 1000. / 60.);
    q->light = (q->light << 1) | (ms <= 14.5);
    q->busy = ms > 14.5 ? q->busy + (q->busy < 2) : 0;
    q->overlap = (q->overlap << 1) | (pending > 0);
    q->backlog = (q->backlog << 1) | (pending >= 2);
    q->heavy = ms >= 30. ? q->heavy + (q->heavy < 3) : 0;
    // Count work still pending just before enqueue, not the number
    // of frames submitted by the time this callback eventually runs.
    // A long run of misses still trips on a shallow drawable queue.
    bool late = ms > 1000. / 60.;
    bool backlog = late && __builtin_popcount(q->backlog & 0xffffu) >= 4
                    && __builtin_popcount(q->misses & 0xffu) >= 2;
    bool serial = !(q->overlap & 0xffffu);
    bool repeated = (q->misses & 7u) == 7u ||
                    ((q->misses & 3u) == 3u && !(q->light & 0x3fu)) ||
                    (late && __builtin_popcount(q->misses & 0xffu) >= 3 && __builtin_popcount(q->light) <= 8) ||
                    (late && __builtin_popcount(q->misses & 0xffffu) >= 4);
    bool pressure = (blend && q->busy >= 2) || backlog || (serial && repeated)
                 || q->heavy >= 3 || (q->misses & 0xfffu) == 0xfffu;
    if (pressure) {
        q->recovering = false;
        q->cool = q->warm = q->late = 0;
        q->work = 0;
        if (q->step == q->limit) return;
        q->step++;
    } else {
        if (!q->step) return;
        // Occasional outliers must not strand an easy scene at the floor.
        // Require sustained headroom and reject an alternating slow lane.
        q->work += fmin(ms, 1000. / 60.);
        q->warm += ms > (blend ? 13.5 : 14.5);
        q->late += ms > 1000. / 60.;
        if (++q->cool < (q->recovering ? 24u : 54u)) return;
        bool room = q->work <= 11.6 * q->cool && q->warm * 5 <= q->cool;
        // A lightly loaded GPU can downclock and use its spare time.
        // Try a single step after sustained headroom outside a blend.
        if (!blend && q->late * 4 <= q->cool && q->work <= 14. * q->cool
                   && q->warm * (serial ? 5 : 3) <= q->cool) room = true;
        q->cool = q->warm = q->late = 0;
        q->work = 0;
        if (!room) { q->recovering = false; return; }
        q->step--;
        q->recovering = q->step != 0;
    }
    q->epoch++;
    q->heavy = q->overlap = q->backlog = 0;
    q->busy = q->cool = q->misses = q->light = q->warm = q->late = 0;
    q->work = 0;
}

// Synchronous renderers have no overlapping submissions.
static inline void vj_quality_render(VjQuality *q, uint64_t epoch, uint64_t frame, double ms, bool blend) {
    vj_quality_complete(q,epoch,frame,ms,blend,0);
}

static inline void vj_quality_sample(VjQuality *q, uint64_t epoch, uint64_t frame, double ms) {
    vj_quality_render(q,epoch,frame,ms,false);
}

#ifdef __OBJC__
#import <Metal/Metal.h>
// Only replace the next render target. The shader reads the preceding
// texture through normalized UVs, including the frame crossing the step.
// Metal retains textures referenced by earlier committed command buffers.
static inline id<MTLTexture> vj_quality_target(id<MTLDevice> device,
        id<MTLTexture> spare, uint32_t width, uint32_t height) {
    if (spare && spare.width == width && spare.height == height) return spare;
    MTLTextureDescriptor *desc = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
        width:width height:height mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModePrivate;
    return [device newTextureWithDescriptor:desc];
}
#endif
#endif
