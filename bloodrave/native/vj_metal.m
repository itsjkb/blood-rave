// Native Apple Silicon 4K Metal Renderer + Crisp Interactive Frosted-Glass HUD for Blood Rave.
// Features:
//   - 4-Pass 4K Metal GPU pipeline (16,384 compute particles, 23 worlds with continuous transitions,
//     ping-pong temporal feedback, bloom, chromatic aberration, ACES tonemap)
//   - Live mouse/trackpad interaction on the 3D stage (move/drag to steer camera, click for Drop Blast,
//     scroll to tune visual intensity)
//   - Collapsible native frosted-glass HUD (toggled with H) with crystal-clear audio source & live
//     signal meter, active scene/palette/BPM/FPS readouts, and clickable hotkey buttons

#include "vj_abi.h"
#include "vj_flight.h"
#include "vj_quality.h"
#include "vj_favorites.h"
#include "vj_shaders_inc.h"

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <math.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct VjParticle {
    float pos[4];
    float vel[4];
} VjParticle;

// --- Custom Metal NSView capturing keyboard + mouse/trackpad interaction cleanly ---
@interface VjMetalView : NSView
@property (nonatomic, assign) VjInput pendingInput;
@property (nonatomic, assign) BOOL learning;
@property (nonatomic, assign) uint32_t panelClick;
- (void)guideCommand:(uint32_t)flag;
@property (nonatomic, assign) float pointerX;
@property (nonatomic, assign) float pointerY;
@property (nonatomic, assign) BOOL pointerInside;
@property (nonatomic, assign) BOOL pointerMoved;
@property (nonatomic, assign) BOOL hasPointerPos;
@property (nonatomic, strong) NSTrackingArea *trackingArea;
@end

@implementation VjMetalView
- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        self.wantsLayer = YES;
        memset(&_pendingInput, 0, sizeof(_pendingInput));
        _pendingInput.scene_key = -1;
    }
    return self;
}

- (CALayer *)makeBackingLayer {
    return [CAMetalLayer layer];
}

- (BOOL)acceptsFirstResponder {
    return YES;
}

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_trackingArea) {
        [self removeTrackingArea:_trackingArea];
    }
    _trackingArea = [[NSTrackingArea alloc]
        initWithRect:self.bounds
             options:(NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
               owner:self
            userInfo:nil];
    [self addTrackingArea:_trackingArea];
}

- (void)updatePointerFromEvent:(NSEvent *)event markMoved:(BOOL)markMoved {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat w = self.bounds.size.width > 1.0 ? self.bounds.size.width : 1.0;
    CGFloat h = self.bounds.size.height > 1.0 ? self.bounds.size.height : 1.0;
    float nx = (float)((pt.x / w) * 2.0 - 1.0);
    float ny = (float)(1.0 - (pt.y / h) * 2.0);
    if (nx < -1.0f) nx = -1.0f;
    if (nx > 1.0f) nx = 1.0f;
    if (ny < -1.0f) ny = -1.0f;
    if (ny > 1.0f) ny = 1.0f;
    BOOL changed = !_hasPointerPos || (fabsf(nx - _pointerX) > 1e-4f) || (fabsf(ny - _pointerY) > 1e-4f);
    _pointerX = nx;
    _pointerY = ny;
    _hasPointerPos = YES;
    _pointerInside = YES;
    if (markMoved && changed) {
        _pointerMoved = YES;
    }
}

- (void)mouseEntered:(NSEvent *)event {
    // Cursor entry alone does not signal camera steering (lead #9).
    [self updatePointerFromEvent:event markMoved:NO];
}

- (void)mouseMoved:(NSEvent *)event {
    [self updatePointerFromEvent:event markMoved:YES];
}

- (void)mouseDragged:(NSEvent *)event {
    [self updatePointerFromEvent:event markMoved:YES];
}

- (void)mouseExited:(NSEvent *)event {
    (void)event;
    _pointerInside = NO;
    _pointerMoved = NO;
    _hasPointerPos = NO;
    _pointerX = 0.0f;
    _pointerY = 0.0f;
}

- (void)mouseDown:(NSEvent *)event {
    [self updatePointerFromEvent:event markMoved:NO];
    [self.window makeFirstResponder:self];
    _pendingInput.flags |= VJ_STAGE_DOWN | VJ_STAGE_HELD;
}

- (void)mouseUp:(NSEvent *)event {
    (void)event;
    if (_pendingInput.flags & VJ_STAGE_HELD)
        _pendingInput.flags = (_pendingInput.flags & ~VJ_STAGE_HELD) | VJ_STAGE_UP;
}

static uint32_t faceKey(NSEvent *event) {
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if ([key isEqualToString:@"d"]) return VJ_BTN_B;
    if ([key isEqualToString:@"s"]) return VJ_BTN_X;
    if ([key isEqualToString:@"a"]) return VJ_BTN_Y;
    return 0;
}

- (void)keyUp:(NSEvent *)event {
    if (faceKey(event)) {
        _pendingInput.key_faces &= ~(faceKey(event) << 4);
        return;
    }
    if (event.keyCode == 49 || [event.charactersIgnoringModifiers isEqualToString:@" "]) {
        if (_pendingInput.flags & VJ_SPACE_HELD)
            _pendingInput.flags = (_pendingInput.flags & ~VJ_SPACE_HELD) | VJ_SPACE_UP;
    } else {
        [super keyUp:event];
    }
}

- (void)cancelDrop {
    _pendingInput.flags &= ~(VJ_SPACE_DOWN | VJ_SPACE_HELD | VJ_SPACE_UP |
                             VJ_STAGE_DOWN | VJ_STAGE_HELD | VJ_STAGE_UP);
    _pendingInput.key_faces = 0;
    _pendingInput.flags |= VJ_DROP_CANCEL;
    _pendingInput.drop_trigger = 0;
}

- (VjInput)takePendingInput {
    VjInput cur = _pendingInput;
    _pendingInput = (VjInput){
        .scene_key = -1,
        .flags = cur.flags & (VJ_SPACE_HELD | VJ_STAGE_HELD),
        .key_faces = cur.key_faces & 0xf0u
    };
    return cur;
}

- (void)scrollWheel:(NSEvent *)event {
    _pendingInput.scroll_dy += (float)event.scrollingDeltaY;
}

- (void)guideCommand:(uint32_t)flag {
    _pendingInput.flags |= flag;
    [self.window makeFirstResponder:self];
}
- (void)favorites:(id)sender { (void)sender; self.panelClick = VJ_OPEN_FAVORITES; [self.window makeFirstResponder:self]; }
- (void)learn:(id)sender { (void)sender; [self guideCommand:VJ_LEARN]; }
- (void)assist:(id)sender { (void)sender; [self guideCommand:VJ_ASSIST]; }

- (void)keyDown:(NSEvent *)event {
    if (event.isARepeat) return; // Ignore auto-repeat so held keys never double-fire or restart mood ramps (B6).
    NSString *chars = [[event charactersIgnoringModifiers] lowercaseString];
    if (chars.length == 0) return;
    unichar ch = [chars characterAtIndex:0];

    if (event.keyCode == 53 && self.learning) {
        _pendingInput.flags |= VJ_LEAVE;
    } else if (event.keyCode == 53 || ch == 'q') {
        _pendingInput.quit = 1;
    } else if (faceKey(event)) {
        uint32_t face = faceKey(event);
        _pendingInput.key_faces |= face | (face << 4);
    } else if (ch == 'o') {
        _pendingInput.flags |= VJ_SETTINGS;
    } else if (self.learning && (event.keyCode == 126 || event.keyCode == 125)) {
        _pendingInput.flags |= event.keyCode == 126 ? VJ_PREV_ROW : VJ_NEXT_ROW;
    } else if (ch == 'g') {
        _pendingInput.flags |= VJ_LEARN;
    } else if (ch == 'j') {
        _pendingInput.flags |= VJ_ASSIST;
    } else if (self.learning && (event.keyCode == 36 || event.keyCode == 76)) {
        _pendingInput.flags |= VJ_ACCEPT;
    } else if (event.keyCode == 123) {
        _pendingInput.flags |= VJ_PREVIOUS;
    } else if (event.keyCode == 124) {
        _pendingInput.flags |= VJ_NEXT;
    } else if (ch == '[') { // Left arrow or [
        _pendingInput.flags |= 32u; // prev_scene
    } else if (ch == ']') { // Right arrow or ]
        _pendingInput.flags |= 64u; // next_scene
    } else if (ch == 'f') {
        _pendingInput.fullscreen_toggled = 1;
        [self.window toggleFullScreen:nil];
    } else if ((event.modifierFlags & NSEventModifierFlagShift) != 0 &&
               (event.keyCode == 18 || event.keyCode == 19 || event.keyCode == 20 || event.keyCode == 21 || event.keyCode == 23)) {
        // Shift+1..5 selects a mood without changing worlds.
        switch (event.keyCode) {
            case 18: _pendingInput.mood_request = VJ_MOOD_JUNGLE; break;
            case 19: _pendingInput.mood_request = VJ_MOOD_BEACH; break;
            case 20: _pendingInput.mood_request = VJ_MOOD_LOUNGE; break;
            case 21: _pendingInput.mood_request = VJ_MOOD_CLUB; break;
            case 23: _pendingInput.mood_request = VJ_MOOD_WAREHOUSE; break;
        }
    } else if (ch == '0') {
        _pendingInput.scene_key = 0;
    } else if (ch == '1') {
        _pendingInput.scene_key = 1;
    } else if (ch == '2') {
        _pendingInput.scene_key = 2;
    } else if (ch == '3') {
        _pendingInput.scene_key = 3;
    } else if (ch == '4') {
        _pendingInput.scene_key = 4;
    } else if (ch == '5') {
        _pendingInput.scene_key = 5;
    } else if (ch == '6') {
        _pendingInput.scene_key = 6;
    } else if (ch == '7') {
        _pendingInput.scene_key = 7;
    } else if (ch == '8') {
        _pendingInput.scene_key = 8;
    } else if (ch == '9') {
        _pendingInput.scene_key = 9;
    } else if (ch == '-') {
        _pendingInput.scene_key = 10;
    } else if (ch == '=') {
        _pendingInput.scene_key = 11;
    } else if (ch == '\\') {
        _pendingInput.scene_key = 12;
    } else if (ch == 'k') {
        _pendingInput.flags |= 4u;    // cycle_kaleido
    } else if (ch == 'w' || ch == 'e') {
        _pendingInput.flags |= 8u;    // cycle_warp (Liquid/Prism/Spiral)
    } else if (ch == 'c') {
        _pendingInput.flags |= 16u;   // cycle_color_spread
    } else if (ch == 'x') {
        _pendingInput.flags |= 256u;  // cycle_mirror (H-Mir/Quad)
    } else if (ch == 't') {
        _pendingInput.flags |= 512u;  // cycle_tile (2x2/3x3)
    } else if (ch == 'n') {
        _pendingInput.flags |= 1024u; // toggle_edge (Sobel Neon Edge)
    } else if (ch == 'v') {
        _pendingInput.flags |= 2048u; // cycle_strobe (Strobe/Invert)
    } else if (ch == 'z') {
        _pendingInput.flags |= 4096u; // clear all stacked FX
    } else if (ch == 'p') {
        _pendingInput.palette_next = 1;
    } else if (ch == 'm') {
        _pendingInput.audio_mode_next = 1;
    } else if (ch == ' ') {
        _pendingInput.flags |= VJ_SPACE_DOWN | VJ_SPACE_HELD;
    } else if (ch == 'h') {
        _pendingInput.toggle_hud = 1;
    } else if (ch == 'b') {
        _pendingInput.toggle_blackout = 1;
    } else if (ch == 'r') {
        _pendingInput.flags |= 2u; // toggle_record
    }
}

// Clickable HUD button actions (keeps keyboard focus on the Metal stage!)
- (void)onBtnFullscreen:(id)sender { (void)sender; _pendingInput.fullscreen_toggled = 1; [self.window toggleFullScreen:nil]; [self.window makeFirstResponder:self]; }
- (void)onBtnAuto:(id)sender       { (void)sender; _pendingInput.scene_key = 0; [self.window makeFirstResponder:self]; }
- (void)onBtnScene1:(id)sender     { (void)sender; _pendingInput.scene_key = 1; [self.window makeFirstResponder:self]; }
- (void)onBtnScene2:(id)sender     { (void)sender; _pendingInput.scene_key = 2; [self.window makeFirstResponder:self]; }
- (void)onBtnScene3:(id)sender     { (void)sender; _pendingInput.scene_key = 3; [self.window makeFirstResponder:self]; }
- (void)onBtnScene4:(id)sender     { (void)sender; _pendingInput.scene_key = 4; [self.window makeFirstResponder:self]; }
- (void)onBtnScene5:(id)sender     { (void)sender; _pendingInput.scene_key = 5; [self.window makeFirstResponder:self]; }
- (void)onBtnScene6:(id)sender     { (void)sender; _pendingInput.scene_key = 6; [self.window makeFirstResponder:self]; }
- (void)onBtnScene7:(id)sender     { (void)sender; _pendingInput.scene_key = 7; [self.window makeFirstResponder:self]; }
- (void)onBtnScene8:(id)sender     { (void)sender; _pendingInput.scene_key = 8; [self.window makeFirstResponder:self]; }
- (void)onBtnScene9:(id)sender     { (void)sender; _pendingInput.scene_key = 9; [self.window makeFirstResponder:self]; }
- (void)onBtnScene10:(id)sender    { (void)sender; _pendingInput.scene_key = 10; [self.window makeFirstResponder:self]; }
- (void)onBtnScene11:(id)sender    { (void)sender; _pendingInput.scene_key = 11; [self.window makeFirstResponder:self]; }
- (void)onWorld:(NSButton *)sender {
    _pendingInput.scene_key = (int32_t)sender.tag;
    [self.window makeFirstResponder:self];
}
- (void)onBtnScene12:(id)sender    { (void)sender; _pendingInput.scene_key = 12; [self.window makeFirstResponder:self]; }
- (void)onBtnKaleido:(id)sender    { (void)sender; _pendingInput.flags |= 4u; [self.window makeFirstResponder:self]; }
- (void)onBtnWarp:(id)sender       { (void)sender; _pendingInput.flags |= 8u; [self.window makeFirstResponder:self]; }
- (void)onBtnColors:(id)sender     { (void)sender; _pendingInput.flags |= 16u; [self.window makeFirstResponder:self]; }
- (void)onBtnMirror:(id)sender     { (void)sender; _pendingInput.flags |= 256u; [self.window makeFirstResponder:self]; }
- (void)onBtnTile:(id)sender       { (void)sender; _pendingInput.flags |= 512u; [self.window makeFirstResponder:self]; }
- (void)onBtnEdge:(id)sender       { (void)sender; _pendingInput.flags |= 1024u; [self.window makeFirstResponder:self]; }
- (void)onBtnStrobe:(id)sender     { (void)sender; _pendingInput.flags |= 2048u; [self.window makeFirstResponder:self]; }
- (void)onBtnClearFx:(id)sender    { (void)sender; _pendingInput.flags |= 4096u; [self.window makeFirstResponder:self]; }
- (void)onBtnPalette:(id)sender    { (void)sender; _pendingInput.palette_next = 1; [self.window makeFirstResponder:self]; }
- (void)onBtnAudio:(id)sender      { (void)sender; _pendingInput.audio_mode_next = 1; [self.window makeFirstResponder:self]; }
- (void)onBtnDrop:(id)sender       { (void)sender; _pendingInput.drop_trigger = 1; [self.window makeFirstResponder:self]; }
- (void)onBtnRec:(id)sender        { (void)sender; _pendingInput.flags |= 2u; [self.window makeFirstResponder:self]; }
- (void)onBtnBlackout:(id)sender   { (void)sender; _pendingInput.toggle_blackout = 1; [self.window makeFirstResponder:self]; }
- (void)onBtnHideHud:(id)sender    { (void)sender; _pendingInput.toggle_hud = 1; [self.window makeFirstResponder:self]; }
@end

@interface VjWindowDelegate : NSObject <NSWindowDelegate>
@property (nonatomic, assign) BOOL closed;
@end

@implementation VjWindowDelegate
- (void)windowDidResignKey:(NSNotification *)notification {
    // Preserve cancellation even if focus returns before the next render poll.
    NSWindow *window = notification.object;
    [(VjMetalView *)window.contentView cancelDrop];
}

- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    self.closed = YES;
}
@end

#import "vj_guidance.h"

// --- Metal Renderer + HUD State ---
static struct {
    NSWindow *window;
    VjMetalView *view;
    VjWindowDelegate *delegate;
    CAMetalLayer *layer;
    NSVisualEffectView *hudBar;
    VjGuidanceView *guidance;
    VjButtonView *buttons;
    VjControlView *control;
    NSUserDefaults *preferences;
    NSButton *assistBtn;
    BOOL invited;
    NSTextField *audioLabel;
    NSTextField *moodEnergyLabel;
    NSTextField *sceneLabel;
    NSTextField *perfLabel;
    NSTextField *hintLabel;
    NSButton *autoBtn;
    NSButton *sceneBtns[VJ_WORLD_COUNT];
    NSButton *paletteBtn;
    NSButton *colorsBtn;
    NSButton *kaleidoBtn;
    NSButton *mirrorBtn;
    NSButton *tileBtn;
    NSButton *warpBtn;
    NSButton *edgeBtn;
    NSButton *strobeBtn;
    NSButton *clearFxBtn;
    NSButton *audioBtn;
    NSButton *blackoutBtn;
    NSButton *recButton;
    double lastHudUpdate;
    double savedToastUntil;
    double lastDiagTime;
    uint64_t drawableNilCount;
    _Atomic uint64_t gpuErrorCount;
    uint64_t lastRecOutcomeSeq;
    char savedClipName[128];
    BOOL padConnected;
    char padName[64];
    id screenObs;
    id screenParamsObs;
    id sleepActivity;
    double lastPointerMoveHostTime;
    BOOL cursorHidden;
    float edrHeadroom;
    BOOL edrCapable;
    float perfIntervals[1024];
    uint32_t perfCount;
    uint32_t perfHead;
    double perfLastReport;
    double lastFrameHostTime;

    id<MTLDevice> device;
    id<MTLCommandQueue> queue;
    id<MTLComputePipelineState> particleCompute;
    id<MTLRenderPipelineState> scenePipes[VJ_SCENE_PIPELINES];
    id<MTLRenderPipelineState> particlePipe;
    id<MTLRenderPipelineState> wakePipe;
    id<MTLRenderPipelineState> compositePipe;
    id<MTLRenderPipelineState> recordPipe;
    id<MTLBuffer> particleBuf;
    id<MTLTexture> hdrTex[2];
    id<MTLTexture> recordTex;
    uint32_t hdrIdx;
    uint32_t texW;
    uint32_t texH;
    double lastTime;
    float smoothFps;
    BOOL ready;
    FlightState flight;
} g_vj;

// Completion handlers run on a Metal queue. Only scalar timing and size
// decisions cross threads. All texture ownership stays on the render thread.
static os_unfair_lock detailLock = OS_UNFAIR_LOCK_INIT;
static VjQuality detail;
static uint64_t submission;
// Protected by detailLock. Count work we actually submitted, including
// callbacks still pending when a drawable or quality epoch changes.
static uint32_t pendingFrames;
static BOOL qualityLog;

static void suspend_quality(void) {
    os_unfair_lock_lock(&detailLock);
    vj_quality_pause(&detail);
    os_unfair_lock_unlock(&detailLock);
}

static float current_edr_headroom(void) {
    NSScreen *scr = g_vj.window ? g_vj.window.screen : [NSScreen mainScreen];
    if (!scr) scr = [NSScreen mainScreen];
    if (!scr) return 1.0f;
    CGFloat edr = 1.0;
    if (@available(macOS 10.15, *)) {
        edr = scr.maximumExtendedDynamicRangeColorComponentValue;
    }
    if (!isfinite(edr) || edr < 1.0) edr = 1.0;
    if (edr > 4.0) edr = 4.0;
    return (float)edr;
}

static void update_display_edr(BOOL logChange) {
    if (!g_vj.layer) return;
    NSScreen *scr = g_vj.window ? g_vj.window.screen : [NSScreen mainScreen];
    if (!scr) scr = [NSScreen mainScreen];
    CGFloat pot = 1.0;
    CGFloat cur = 1.0;
    if (scr) {
        if (@available(macOS 10.15, *)) {
            pot = scr.maximumPotentialExtendedDynamicRangeColorComponentValue;
            cur = scr.maximumExtendedDynamicRangeColorComponentValue;
        }
    }
    BOOL capable = (pot > 1.01);
    float headroom = (float)(isfinite(cur) && cur > 1.0 ? (cur > 4.0 ? 4.0 : cur) : 1.0);
    BOOL changed = (capable != g_vj.edrCapable) || (fabsf(headroom - g_vj.edrHeadroom) > 0.05f);
    g_vj.edrCapable = capable;
    g_vj.edrHeadroom = headroom;
    g_vj.layer.wantsExtendedDynamicRangeContent = capable;
    if (logChange || changed) {
        NSString *name = (scr && scr.localizedName) ? scr.localizedName : @"Display";
        fprintf(stderr, "bloodrave: Display '%s' EDR capable=%d potential=%.2f live=%.2f (using %.2f)\n",
                name.UTF8String, capable ? 1 : 0, pot, cur, headroom);
    }
}

static void record_frame_interval(double dtSec, uint32_t outW, uint32_t outH) {
    static int perfLogChecked = 0;
    static BOOL perfLogEnabled = NO;
    if (!perfLogChecked) {
        perfLogChecked = 1;
        const char *env = getenv("BLOODRAVE_PERF_LOG");
        perfLogEnabled = (env && env[0] != '\0' && env[0] != '0');
    }
    float ms = (float)(dtSec * 1000.0);
    g_vj.perfIntervals[g_vj.perfHead] = ms;
    g_vj.perfHead = (g_vj.perfHead + 1u) & 1023u;
    if (g_vj.perfCount < 1024u) g_vj.perfCount++;

    if (!perfLogEnabled) return;
    double now = CACurrentMediaTime();
    if (g_vj.perfLastReport == 0.0) {
        g_vj.perfLastReport = now;
        return;
    }
    if (now - g_vj.perfLastReport < 5.0 || g_vj.perfCount < 8u) return;
    g_vj.perfLastReport = now;

    uint32_t n = g_vj.perfCount;
    float sorted[1024];
    float sum = 0.0f;
    for (uint32_t i = 0; i < n; i++) {
        float v = g_vj.perfIntervals[i];
        sorted[i] = v;
        sum += v;
    }
    // Simple insertion sort is fast enough for 5s reporting on <=1024 floats.
    for (uint32_t i = 1; i < n; i++) {
        float key = sorted[i];
        int32_t j = (int32_t)i - 1;
        while (j >= 0 && sorted[j] > key) {
            sorted[j + 1] = sorted[j];
            j--;
        }
        sorted[j + 1] = key;
    }
    float meanMs = sum / (float)n;
    float meanFps = (meanMs > 0.001f) ? (1000.0f / meanMs) : 0.0f;
    float p50 = sorted[n / 2u];
    float p95 = sorted[(uint32_t)((double)(n - 1u) * 0.95)];
    float p99 = sorted[(uint32_t)((double)(n - 1u) * 0.99)];
    uint32_t rmW = g_vj.hdrTex[g_vj.hdrIdx] ? (uint32_t)g_vj.hdrTex[g_vj.hdrIdx].width : 0u;
    uint32_t rmH = g_vj.hdrTex[g_vj.hdrIdx] ? (uint32_t)g_vj.hdrTex[g_vj.hdrIdx].height : 0u;
    fprintf(stderr,
            "bloodrave: perf mean=%.2f fps (%.2f ms) p50=%.2f p95=%.2f p99=%.2f ms rm=%ux%u out=%ux%u rec=%d edr=%.2f\n",
            meanFps, meanMs, p50, p95, p99, rmW, rmH, outW, outH, vj_rec_is_active(), g_vj.edrHeadroom);
}

// --- Opt-in full-window drawable presentedTime pacing collector ---
// Enabled with BLOODRAVE_PACING_SEC=<seconds> (e.g. 300 for the 5-minute benchmark).
// Optional:
//   BLOODRAVE_PACING_REQUIRE_4K_FS=1  Wait for fullscreen 3840x2160 before starting capture/sampling.
//   BLOODRAVE_PACING_START_REC=1      Start clean SDR recording once the pacing gate opens.
//   BLOODRAVE_PACING_LABEL=<name>     Label printed in PACING_* log lines.
//   BLOODRAVE_PACING_AUTOQUIT=1       Exit cleanly once target_s elapses.
// Uses os_unfair_lock and intentionally retains its sample buffer until process exit so
// late CoreAnimation addPresentedHandler callbacks after vj_close_window() cannot UAF.
typedef struct VjPacingState {
    os_unfair_lock lock;
    double *intervalsMs;
    uint32_t capacity;
    uint32_t count;
    uint64_t totalCallbacks;
    uint64_t invalidSamples;
    uint64_t overflowSamples;
    uint64_t recActiveFrames;
    uint64_t recInactiveFrames;
    double firstPresented;
    double lastPresented;
    double prevPresented;
    uint32_t firstRmW;
    uint32_t firstRmH;
    uint32_t firstOutW;
    uint32_t firstOutH;
    uint32_t lastRmW;
    uint32_t lastRmH;
    uint32_t lastOutW;
    uint32_t lastOutH;
    uint32_t internalChanges;
    uint32_t minRmW, minRmH;
    BOOL mixedSize;
    BOOL leftFullscreen;
    BOOL mixedRecState;
    BOOL recRequested;
    BOOL recStartFailed;
    BOOL require4kFs;
    BOOL gateOpened;
    BOOL waitLogged;
    float lastEdr;
    double targetSec;
    BOOL initialized;
    BOOL enabled;
    BOOL autoQuit;
    BOOL autoQuitTriggered;
    BOOL reported;
    BOOL verdictEmitted;
    BOOL pacingOk;
    BOOL stopRecRequested;
    char pacingFailReasons[256];
    char label[64];
} VjPacingState;

static VjPacingState g_pacing = { .lock = OS_UNFAIR_LOCK_INIT };

static int vj_pacing_cmp_double(const void *a, const void *b) {
    double da = *(const double *)a;
    double db = *(const double *)b;
    if (da < db) return -1;
    if (da > db) return 1;
    return 0;
}

static void vj_pacing_init_if_needed(void) {
    os_unfair_lock_lock(&g_pacing.lock);
    if (g_pacing.initialized) {
        os_unfair_lock_unlock(&g_pacing.lock);
        return;
    }
    g_pacing.initialized = YES;
    const char *secEnv = getenv("BLOODRAVE_PACING_SEC");
    double target = (secEnv && secEnv[0] != '\0') ? atof(secEnv) : 0.0;
    if (isfinite(target) && target > 0.0) {
        if (target > 3600.0) target = 3600.0;
        uint64_t cap = (uint64_t)ceil(target * 150.0) + 1024u;
        if (cap > 540000u) cap = 540000u;
        double *buf = (double *)malloc((size_t)cap * sizeof(double));
        if (buf) {
            g_pacing.intervalsMs = buf;
            g_pacing.capacity = (uint32_t)cap;
            g_pacing.targetSec = target;
            g_pacing.enabled = YES;
            const char *lblEnv = getenv("BLOODRAVE_PACING_LABEL");
            snprintf(g_pacing.label, sizeof(g_pacing.label), "%s",
                     (lblEnv && lblEnv[0] != '\0') ? lblEnv : "run");
            const char *quitEnv = getenv("BLOODRAVE_PACING_AUTOQUIT");
            g_pacing.autoQuit = (quitEnv && quitEnv[0] != '\0' && quitEnv[0] != '0');
            const char *recEnv = getenv("BLOODRAVE_PACING_START_REC");
            g_pacing.recRequested = (recEnv && recEnv[0] != '\0' && recEnv[0] != '0');
            const char *gateEnv = getenv("BLOODRAVE_PACING_REQUIRE_4K_FS");
            g_pacing.require4kFs = (gateEnv && gateEnv[0] != '\0' && gateEnv[0] != '0');
            g_pacing.gateOpened = !g_pacing.require4kFs;
            fprintf(stderr,
                    "bloodrave: PACING_CONFIG label=%s target_s=%.1f capacity=%u require_4k_fs=%d start_rec=%d autoquit=%d\n",
                    g_pacing.label, g_pacing.targetSec, g_pacing.capacity,
                    g_pacing.require4kFs ? 1 : 0, g_pacing.recRequested ? 1 : 0,
                    g_pacing.autoQuit ? 1 : 0);
        } else {
            fprintf(stderr, "bloodrave: PACING_ERROR failed to allocate %llu doubles\n", (unsigned long long)cap);
        }
    }
    os_unfair_lock_unlock(&g_pacing.lock);
}

static void vj_pacing_emit_verdict_locked(void) {
    if (g_pacing.verdictEmitted || !g_pacing.reported) {
        return;
    }
    uint64_t recSubmitted = 0u, recWritten = 0u, recDropped = 0u, recAudio = 0u;
    uint64_t recAllocFail = 0u, recDiscarded = 0u;
    int32_t recWriterFailed = 0, recFinalizing = 0;
    vj_rec_get_stats(&recWritten, &recDropped, &recAudio, &recWriterFailed, &recFinalizing);
    vj_rec_get_extra_stats(&recAllocFail, &recDiscarded);
    recSubmitted = vj_rec_get_submitted();

    // For capture-on runs, wait until recording has stopped and finalized before emitting final verdict (N2).
    if (g_pacing.recRequested && (vj_rec_is_active() || recFinalizing != 0)) {
        return;
    }

    g_pacing.verdictEmitted = YES;

    char reasons[384];
    reasons[0] = '\0';
    size_t rlen = 0;
    BOOL ok = g_pacing.pacingOk;
    if (g_pacing.pacingFailReasons[0] != '\0' && strcmp(g_pacing.pacingFailReasons, "none") != 0) {
        int wrote = snprintf(reasons, sizeof(reasons), "%s", g_pacing.pacingFailReasons);
        if (wrote > 0) rlen = (size_t)wrote;
    }
    #define VJ_ADD_VFAIL(msg) do { \
        ok = NO; \
        if (rlen > 0 && rlen + 1 < sizeof(reasons)) reasons[rlen++] = ','; \
        if (rlen < sizeof(reasons)) { \
            int wrote = snprintf(reasons + rlen, sizeof(reasons) - rlen, "%s", (msg)); \
            if (wrote > 0) rlen += (size_t)wrote; \
        } \
    } while (0)

    if (g_pacing.recRequested) {
        if (recWriterFailed != 0) VJ_ADD_VFAIL("rec_writer_failed");
        if (recWritten == 0u) VJ_ADD_VFAIL("rec_zero_written");
        if (recSubmitted != recWritten) VJ_ADD_VFAIL("rec_submitted_mismatch");
        if (recDropped > 0u) VJ_ADD_VFAIL("rec_dropped_frames");
        if (recAllocFail > 0u) VJ_ADD_VFAIL("rec_alloc_failures");
        if (recDiscarded > 0u) VJ_ADD_VFAIL("rec_discarded_after_stop");
        if (recFinalizing != 0) VJ_ADD_VFAIL("rec_still_finalizing");
    }
    #undef VJ_ADD_VFAIL

    if (ok) snprintf(reasons, sizeof(reasons), "none");

    fprintf(stderr,
            "bloodrave: PACING_VERDICT label=%s target_met=%d rec_writer_failed=%d "
            "rec_submitted=%llu rec_written=%llu rec_dropped=%llu rec_alloc_failures=%llu "
            "rec_discarded_after_stop=%llu rec_audio_bufs=%llu rec_finalizing=%d fail_reasons=%s\n",
            g_pacing.label, ok ? 1 : 0, recWriterFailed,
            (unsigned long long)recSubmitted,
            (unsigned long long)recWritten,
            (unsigned long long)recDropped,
            (unsigned long long)recAllocFail,
            (unsigned long long)recDiscarded,
            (unsigned long long)recAudio,
            recFinalizing,
            reasons);
}

static void vj_pacing_emit_report_locked(const char *reason) {
    if (!g_pacing.initialized || !g_pacing.intervalsMs || g_pacing.reported) {
        return;
    }
    g_pacing.reported = YES;

    uint32_t n = g_pacing.count;
    double spanSec = (g_pacing.firstPresented > 0.0 && g_pacing.lastPresented > g_pacing.firstPresented)
        ? (g_pacing.lastPresented - g_pacing.firstPresented) : 0.0;
    double meanFps = (spanSec > 0.0 && n > 0u) ? ((double)n / spanSec) : 0.0;
    double sumMs = 0.0;
    double p50 = 0.0, p95 = 0.0, p99 = 0.0, maxMs = 0.0, meanMs = 0.0;

    if (n > 0u) {
        for (uint32_t i = 0u; i < n; i++) {
            sumMs += g_pacing.intervalsMs[i];
        }
        meanMs = sumMs / (double)n;
        double *copy = (double *)malloc((size_t)n * sizeof(double));
        if (copy) {
            memcpy(copy, g_pacing.intervalsMs, (size_t)n * sizeof(double));
            qsort(copy, (size_t)n, sizeof(double), vj_pacing_cmp_double);
            p50 = copy[(uint32_t)llround((double)(n - 1u) * 0.50)];
            p95 = copy[(uint32_t)llround((double)(n - 1u) * 0.95)];
            p99 = copy[(uint32_t)llround((double)(n - 1u) * 0.99)];
            maxMs = copy[n - 1u];
            free(copy);
        }
    }

    BOOL mixedRec = g_pacing.mixedRecState ||
                    (g_pacing.recActiveFrames > 0u && g_pacing.recInactiveFrames > 0u);
    const char *recState = mixedRec ? "mixed"
                         : (g_pacing.recActiveFrames > 0u) ? "on" : "off";

    char reasons[256];
    reasons[0] = '\0';
    size_t rlen = 0;
    BOOL ok = YES;
    #define VJ_ADD_FAIL(msg) do { \
        ok = NO; \
        if (rlen > 0 && rlen + 1 < sizeof(reasons)) reasons[rlen++] = ','; \
        if (rlen < sizeof(reasons)) { \
            int wrote = snprintf(reasons + rlen, sizeof(reasons) - rlen, "%s", (msg)); \
            if (wrote > 0) rlen += (size_t)wrote; \
        } \
    } while (0)

    if (!g_pacing.gateOpened) VJ_ADD_FAIL("gate_never_opened");
    if (n == 0u) VJ_ADD_FAIL("no_samples");
    if (spanSec < g_pacing.targetSec) VJ_ADD_FAIL("incomplete_window");
    if (meanFps < 59.0) VJ_ADD_FAIL("mean_fps");
    if (p95 > 20.0) VJ_ADD_FAIL("p95_ms");
    if (g_pacing.mixedSize) VJ_ADD_FAIL("mixed_size");
    if (g_pacing.leftFullscreen) VJ_ADD_FAIL("left_fullscreen");
    if (mixedRec) VJ_ADD_FAIL("mixed_rec");
    if (g_pacing.recStartFailed) VJ_ADD_FAIL("rec_start_failed");
    if (g_pacing.overflowSamples > 0u) VJ_ADD_FAIL("overflow");
    #undef VJ_ADD_FAIL

    if (ok) snprintf(reasons, sizeof(reasons), "none");
    g_pacing.pacingOk = ok;
    snprintf(g_pacing.pacingFailReasons, sizeof(g_pacing.pacingFailReasons), "%s", reasons);

    fprintf(stderr,
            "bloodrave: PACING_REPORT reason=%s label=%s target_s=%.1f actual_s=%.3f samples=%u "
            "callbacks=%llu invalid=%llu overflow=%llu mean_fps=%.2f mean_ms=%.3f p50_ms=%.3f "
            "p95_ms=%.3f p99_ms=%.3f max_ms=%.3f first_rm=%ux%u rm=%ux%u first_out=%ux%u out=%ux%u "
            "min_rm=%ux%u internal_changes=%u mixed_size=%d left_fullscreen=%d rec=%s rec_requested=%d rec_start_failed=%d "
            "rec_frames=%llu nonrec_frames=%llu edr=%.2f pacing_ok=%d pacing_fail_reasons=%s verdict=%s\n",
            reason ? reason : "end", g_pacing.label, g_pacing.targetSec, spanSec, n,
            (unsigned long long)g_pacing.totalCallbacks,
            (unsigned long long)g_pacing.invalidSamples,
            (unsigned long long)g_pacing.overflowSamples,
            meanFps, meanMs, p50, p95, p99, maxMs,
            g_pacing.firstRmW, g_pacing.firstRmH, g_pacing.lastRmW, g_pacing.lastRmH,
            g_pacing.firstOutW, g_pacing.firstOutH, g_pacing.lastOutW, g_pacing.lastOutH,
            g_pacing.minRmW, g_pacing.minRmH, g_pacing.internalChanges, g_pacing.mixedSize ? 1 : 0,
            g_pacing.leftFullscreen ? 1 : 0,
            recState, g_pacing.recRequested ? 1 : 0, g_pacing.recStartFailed ? 1 : 0,
            (unsigned long long)g_pacing.recActiveFrames,
            (unsigned long long)g_pacing.recInactiveFrames,
            g_pacing.lastEdr,
            ok ? 1 : 0,
            reasons,
            g_pacing.recRequested ? "deferred_until_finalized" : "immediate");

    if (g_pacing.recRequested) {
        g_pacing.stopRecRequested = YES;
    } else {
        vj_pacing_emit_verdict_locked();
    }
}

static void vj_pacing_record_sample(
    double presentedTime,
    uint32_t rmW,
    uint32_t rmH,
    uint32_t outW,
    uint32_t outH,
    BOOL isFullscreen,
    BOOL recActive,
    float edrHeadroom
) {
    os_unfair_lock_lock(&g_pacing.lock);
    if (!g_pacing.enabled || !g_pacing.gateOpened || g_pacing.reported) {
        os_unfair_lock_unlock(&g_pacing.lock);
        return;
    }

    if (g_pacing.totalCallbacks == 0u) {
        g_pacing.firstRmW = rmW;
        g_pacing.firstRmH = rmH;
        g_pacing.firstOutW = outW;
        g_pacing.firstOutH = outH;
    } else {
        if (rmW != g_pacing.lastRmW || rmH != g_pacing.lastRmH) g_pacing.internalChanges++;
        if (outW != g_pacing.firstOutW || outH != g_pacing.firstOutH) g_pacing.mixedSize = YES;
    }
    if (g_pacing.require4kFs) {
        if (outW != 3840u || outH != 2160u) {
            g_pacing.mixedSize = YES;
        }
        if (!isFullscreen) {
            g_pacing.leftFullscreen = YES;
        }
    }

    if (g_pacing.recRequested && !recActive) {
        g_pacing.mixedRecState = YES;
    } else if (!g_pacing.recRequested && recActive) {
        g_pacing.mixedRecState = YES;
    }

    // Keep a real pair from the smallest presented internal pixel count.
    if (!g_pacing.totalCallbacks || (uint64_t)rmW * rmH < (uint64_t)g_pacing.minRmW * g_pacing.minRmH) {
        g_pacing.minRmW = rmW;
        g_pacing.minRmH = rmH;
    }
    g_pacing.totalCallbacks++;
    g_pacing.lastRmW = rmW;
    g_pacing.lastRmH = rmH;
    g_pacing.lastOutW = outW;
    g_pacing.lastOutH = outH;
    g_pacing.lastEdr = edrHeadroom;
    if (recActive) g_pacing.recActiveFrames++;
    else g_pacing.recInactiveFrames++;

    if (!isfinite(presentedTime) || presentedTime <= 0.0) {
        g_pacing.invalidSamples++;
        os_unfair_lock_unlock(&g_pacing.lock);
        return;
    }

    if (g_pacing.firstPresented <= 0.0) {
        g_pacing.firstPresented = presentedTime;
        g_pacing.prevPresented = presentedTime;
        g_pacing.lastPresented = presentedTime;
        os_unfair_lock_unlock(&g_pacing.lock);
        return;
    }

    double dtSec = presentedTime - g_pacing.prevPresented;
    if (!isfinite(dtSec) || dtSec <= 0.0) {
        g_pacing.invalidSamples++;
        if (presentedTime > g_pacing.lastPresented) {
            g_pacing.lastPresented = presentedTime;
        }
        os_unfair_lock_unlock(&g_pacing.lock);
        return;
    }

    g_pacing.prevPresented = presentedTime;
    g_pacing.lastPresented = presentedTime;
    double dtMs = dtSec * 1000.0;
    if (g_pacing.count < g_pacing.capacity) {
        g_pacing.intervalsMs[g_pacing.count++] = dtMs;
    } else {
        g_pacing.overflowSamples++;
    }

    double elapsed = g_pacing.lastPresented - g_pacing.firstPresented;
    if (elapsed >= g_pacing.targetSec) {
        vj_pacing_emit_report_locked("window_complete");
        if (g_pacing.autoQuit) {
            g_pacing.autoQuitTriggered = YES;
        }
    }
    os_unfair_lock_unlock(&g_pacing.lock);
}

static BOOL vj_pacing_should_autoquit(void) {
    os_unfair_lock_lock(&g_pacing.lock);
    BOOL q = g_pacing.autoQuitTriggered;
    os_unfair_lock_unlock(&g_pacing.lock);
    return q;
}

static BOOL vj_pacing_is_enabled(void) {
    os_unfair_lock_lock(&g_pacing.lock);
    BOOL en = g_pacing.enabled && g_pacing.gateOpened && !g_pacing.reported;
    os_unfair_lock_unlock(&g_pacing.lock);
    return en;
}

static void vj_pacing_mark_rec_start_failed(int32_t rc) {
    os_unfair_lock_lock(&g_pacing.lock);
    g_pacing.recStartFailed = YES;
    fprintf(stderr, "bloodrave: PACING_ERROR label=%s requested recording failed to start (rc=%d)\n",
            g_pacing.label, rc);
    os_unfair_lock_unlock(&g_pacing.lock);
}

static BOOL vj_pacing_check_gate_and_maybe_start_rec(uint32_t outW, uint32_t outH, BOOL isFullscreen) {
    BOOL shouldStartRec = NO;
    BOOL ready = NO;

    os_unfair_lock_lock(&g_pacing.lock);
    if (!g_pacing.enabled || g_pacing.reported) {
        os_unfair_lock_unlock(&g_pacing.lock);
        return NO;
    }
    if (g_pacing.gateOpened) {
        ready = YES;
    } else if (isFullscreen && outW == 3840u && outH == 2160u) {
        g_pacing.gateOpened = YES;
        ready = YES;
        shouldStartRec = g_pacing.recRequested;
        fprintf(stderr, "bloodrave: PACING_START label=%s target_s=%.1f out=%ux%u fullscreen=1 start_rec=%d\n",
                g_pacing.label, g_pacing.targetSec, outW, outH, shouldStartRec ? 1 : 0);
    } else if (!g_pacing.waitLogged) {
        g_pacing.waitLogged = YES;
        fprintf(stderr,
                "bloodrave: PACING_WAIT label=%s waiting for fullscreen 3840x2160 (current=%ux%u fullscreen=%d)\n",
                g_pacing.label, outW, outH, isFullscreen ? 1 : 0);
    }
    os_unfair_lock_unlock(&g_pacing.lock);

    if (shouldStartRec && !vj_rec_is_active()) {
        char outPath[512] = {0};
        int32_t rc = vj_rec_start((__bridge void *)g_vj.device, outW, outH, outPath, sizeof(outPath));
        if (rc != 0 || !vj_rec_is_active()) {
            vj_pacing_mark_rec_start_failed(rc);
        }
    }
    return ready;
}

static void vj_pacing_service_main_thread(void) {
    BOOL shouldStopRec = NO;
    os_unfair_lock_lock(&g_pacing.lock);
    if (g_pacing.stopRecRequested) {
        g_pacing.stopRecRequested = NO;
        shouldStopRec = YES;
    }
    os_unfair_lock_unlock(&g_pacing.lock);

    if (shouldStopRec && vj_rec_is_active()) {
        vj_rec_stop(NULL, 0);
    }

    os_unfair_lock_lock(&g_pacing.lock);
    if (g_pacing.reported && !g_pacing.verdictEmitted) {
        vj_pacing_emit_verdict_locked();
    }
    os_unfair_lock_unlock(&g_pacing.lock);
}

static void vj_pacing_finish_on_close(void) {
    os_unfair_lock_lock(&g_pacing.lock);
    if (g_pacing.enabled && !g_pacing.reported) {
        vj_pacing_emit_report_locked("window_close");
    }
    if (g_pacing.reported && !g_pacing.verdictEmitted) {
        vj_pacing_emit_verdict_locked();
    }
    g_pacing.enabled = NO;
    os_unfair_lock_unlock(&g_pacing.lock);
}

static NSTextField *make_hud_label(NSFont *font, NSColor *color, NSTextAlignment align) {
    NSTextField *tf = [[NSTextField alloc] initWithFrame:NSZeroRect];
    tf.editable = NO;
    tf.selectable = NO;
    tf.bordered = NO;
    tf.drawsBackground = NO;
    tf.font = font;
    tf.textColor = color;
    tf.alignment = align;
    tf.translatesAutoresizingMaskIntoConstraints = NO;
    return tf;
}

static void set_btn_style(NSButton *btn, NSString *title, NSColor *color) {
    if (!btn) return;
    static NSFont *btnFont = nil;
    if (!btnFont) {
        btnFont = [NSFont monospacedSystemFontOfSize:11.0 weight:NSFontWeightSemibold];
    }
    NSDictionary *attrs = @{
        NSFontAttributeName: btnFont,
        NSForegroundColorAttributeName: color,
    };
    btn.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:attrs];
}

static NSButton *make_hud_btn(NSString *title, id target, SEL action) {
    NSButton *btn = [NSButton buttonWithTitle:title target:target action:action];
    btn.bezelStyle = NSBezelStyleInline;
    btn.bordered = YES;
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    btn.refusesFirstResponder = YES;
    set_btn_style(btn, title, [NSColor colorWithWhite:0.82 alpha:1.0]);
    return btn;
}

static void build_hud_overlay(VjMetalView *parent) {
    NSVisualEffectView *bar = [[NSVisualEffectView alloc] initWithFrame:NSZeroRect];
    bar.material = NSVisualEffectMaterialHUDWindow;
    bar.blendingMode = NSVisualEffectBlendingModeWithinWindow;
    bar.state = NSVisualEffectStateActive;
    bar.appearance = [NSAppearance appearanceNamed:NSAppearanceNameVibrantDark];
    bar.wantsLayer = YES;
    bar.layer.cornerRadius = 14.0;
    bar.layer.borderWidth = 1.0;
    bar.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:0.16].CGColor;
    bar.translatesAutoresizingMaskIntoConstraints = NO;

    NSFont *monoBold = [NSFont monospacedSystemFontOfSize:12.0 weight:NSFontWeightBold];
    NSFont *monoMed  = [NSFont monospacedSystemFontOfSize:11.5 weight:NSFontWeightMedium];
    NSFont *monoDigit = [NSFont monospacedDigitSystemFontOfSize:12.0 weight:NSFontWeightBold];
    NSFont *hintFont = [NSFont systemFontOfSize:10.5 weight:NSFontWeightRegular];

    g_vj.audioLabel      = make_hud_label(monoBold,  [NSColor colorWithRed:0.25 green:0.95 blue:1.0 alpha:1.0], NSTextAlignmentLeft);
    g_vj.moodEnergyLabel = make_hud_label(monoDigit, [NSColor colorWithRed:1.0 green:0.86 blue:0.42 alpha:1.0], NSTextAlignmentLeft);
    g_vj.sceneLabel      = make_hud_label(monoBold,  [NSColor colorWithWhite:0.96 alpha:1.0], NSTextAlignmentCenter);
    g_vj.perfLabel       = make_hud_label(monoMed,   [NSColor colorWithWhite:0.74 alpha:1.0], NSTextAlignmentRight);
    g_vj.hintLabel       = make_hud_label(hintFont,  [NSColor colorWithWhite:0.65 alpha:1.0], NSTextAlignmentCenter);
    g_vj.hintLabel.stringValue = @"Hold View for controls · Hold View + Menu for Favorites · [O] Settings · [R] Rec · [H] Hide";

    NSStackView *topRow = [NSStackView stackViewWithViews:@[g_vj.audioLabel, g_vj.moodEnergyLabel, g_vj.sceneLabel, g_vj.perfLabel]];
    topRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    topRow.distribution = NSStackViewDistributionEqualSpacing;
    topRow.alignment = NSLayoutAttributeCenterY;
    topRow.translatesAutoresizingMaskIntoConstraints = NO;

    g_vj.recButton     = make_hud_btn(@"[R] Rec",     parent, @selector(onBtnRec:));
    g_vj.autoBtn       = make_hud_btn(@"[0] Auto",    parent, @selector(onBtnAuto:));
    g_vj.sceneBtns[0]  = make_hud_btn(@"1 Tunnel",    parent, @selector(onBtnScene1:));
    g_vj.sceneBtns[1]  = make_hud_btn(@"2 Fractal",   parent, @selector(onBtnScene2:));
    g_vj.sceneBtns[2]  = make_hud_btn(@"3 Lattice",   parent, @selector(onBtnScene3:));
    g_vj.sceneBtns[3]  = make_hud_btn(@"4 Vortex",    parent, @selector(onBtnScene4:));
    g_vj.sceneBtns[4]  = make_hud_btn(@"5 Jelly",     parent, @selector(onBtnScene5:));
    g_vj.sceneBtns[5]  = make_hud_btn(@"6 Coral",     parent, @selector(onBtnScene6:));
    g_vj.sceneBtns[6]  = make_hud_btn(@"7 Nebula",    parent, @selector(onBtnScene7:));
    g_vj.sceneBtns[7]  = make_hud_btn(@"8 Mycelia",   parent, @selector(onBtnScene8:));
    g_vj.sceneBtns[8]  = make_hud_btn(@"9 Laser",     parent, @selector(onBtnScene9:));
    g_vj.sceneBtns[9]  = make_hud_btn(@"- Circuit",   parent, @selector(onBtnScene10:));
    g_vj.sceneBtns[10] = make_hud_btn(@"= Flux",      parent, @selector(onBtnScene11:));
    g_vj.sceneBtns[11] = make_hud_btn(@"\\ Eclipse",  parent, @selector(onBtnScene12:));

    NSArray<NSString *> *rooms = @[@"Neon Corridor", @"Neon Grid", @"Neon Orbital Cave", @"Neon Tunnel", @"Disco Ball", @"Suspension", @"Ferrotide", @"Pendulum", @"Stepwell", @"Groove", @"Freefall"];
    NSMutableArray *buttons = [NSMutableArray array];
    for (int i = VJ_ORIGINAL; i < VJ_WORLD_COUNT; ++i) {
        NSButton *button = make_hud_btn(rooms[i - VJ_ORIGINAL], parent, @selector(onWorld:));
        button.tag = i + 1;
        g_vj.sceneBtns[i] = button;
        [buttons addObject:button];
    }
    NSStackView *neonRow = [NSStackView stackViewWithViews:buttons];
    neonRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    neonRow.spacing = 4.;
    neonRow.alignment = NSLayoutAttributeCenterY;
    neonRow.translatesAutoresizingMaskIntoConstraints = NO;

    NSStackView *sceneRow = [NSStackView stackViewWithViews:@[
        g_vj.autoBtn,
        g_vj.sceneBtns[0], g_vj.sceneBtns[1], g_vj.sceneBtns[2], g_vj.sceneBtns[3],
        g_vj.sceneBtns[4], g_vj.sceneBtns[5], g_vj.sceneBtns[6], g_vj.sceneBtns[7],
        g_vj.sceneBtns[8], g_vj.sceneBtns[9], g_vj.sceneBtns[10], g_vj.sceneBtns[11],
    ]];
    sceneRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    sceneRow.spacing = 4.0;
    sceneRow.alignment = NSLayoutAttributeCenterY;
    sceneRow.translatesAutoresizingMaskIntoConstraints = NO;

    g_vj.paletteBtn  = make_hud_btn(@"[P] BLOOD",    parent, @selector(onBtnPalette:));
    g_vj.colorsBtn   = make_hud_btn(@"[C] 3-TONE",   parent, @selector(onBtnColors:));
    g_vj.kaleidoBtn  = make_hud_btn(@"[K] K:OFF",    parent, @selector(onBtnKaleido:));
    g_vj.mirrorBtn   = make_hud_btn(@"[X] MIR:OFF",  parent, @selector(onBtnMirror:));
    g_vj.tileBtn     = make_hud_btn(@"[T] TILE:OFF", parent, @selector(onBtnTile:));
    g_vj.warpBtn     = make_hud_btn(@"[W] WRP:OFF",  parent, @selector(onBtnWarp:));
    g_vj.edgeBtn     = make_hud_btn(@"[N] EDGE",     parent, @selector(onBtnEdge:));
    g_vj.strobeBtn   = make_hud_btn(@"[V] STB:OFF",  parent, @selector(onBtnStrobe:));
    g_vj.clearFxBtn  = make_hud_btn(@"[Z] ClrFX",    parent, @selector(onBtnClearFx:));
    g_vj.audioBtn    = make_hud_btn(@"[M] AUTO",     parent, @selector(onBtnAudio:));
    g_vj.blackoutBtn = make_hud_btn(@"[B] Black",    parent, @selector(onBtnBlackout:));

    NSStackView *btnRow = [NSStackView stackViewWithViews:@[
        make_hud_btn(@"[F] Full", parent, @selector(onBtnFullscreen:)),
        g_vj.paletteBtn,
        g_vj.colorsBtn,
        g_vj.kaleidoBtn,
        g_vj.mirrorBtn,
        g_vj.tileBtn,
        g_vj.warpBtn,
        g_vj.edgeBtn,
        g_vj.strobeBtn,
        g_vj.clearFxBtn,
        g_vj.audioBtn,
        make_hud_btn(@"[Spc] Drop", parent, @selector(onBtnDrop:)),
        g_vj.recButton,
        g_vj.blackoutBtn,
        make_hud_btn(@"[H] Hide", parent, @selector(onBtnHideHud:)),
    ]];
    btnRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    btnRow.spacing = 5.0;
    btnRow.alignment = NSLayoutAttributeCenterY;
    btnRow.translatesAutoresizingMaskIntoConstraints = NO;

    g_vj.assistBtn = make_hud_btn(@"[J] Off", parent, @selector(assist:));
    NSStackView *help = [NSStackView stackViewWithViews:@[
        make_hud_btn(@"Favorites", parent, @selector(favorites:)),
        make_hud_btn(@"[G] Learn", parent, @selector(learn:)), g_vj.assistBtn, g_vj.hintLabel
    ]];
    help.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    help.spacing = 12;
    NSStackView *col = [NSStackView stackViewWithViews:@[topRow, sceneRow, neonRow, btnRow, help]];
    col.orientation = NSUserInterfaceLayoutOrientationVertical;
    col.spacing = 6.0;
    col.alignment = NSLayoutAttributeCenterX;
    col.translatesAutoresizingMaskIntoConstraints = NO;

    [bar addSubview:col];
    [parent addSubview:bar];

    [NSLayoutConstraint activateConstraints:@[
        [bar.centerXAnchor constraintEqualToAnchor:parent.centerXAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:parent.bottomAnchor constant:-18.0],
        [bar.leadingAnchor constraintGreaterThanOrEqualToAnchor:parent.leadingAnchor constant:16.0],
        [bar.trailingAnchor constraintLessThanOrEqualToAnchor:parent.trailingAnchor constant:-16.0],

        [col.topAnchor constraintEqualToAnchor:bar.topAnchor constant:10.0],
        [col.bottomAnchor constraintEqualToAnchor:bar.bottomAnchor constant:-9.0],
        [col.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:16.0],
        [col.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-16.0],

        [topRow.widthAnchor constraintEqualToAnchor:col.widthAnchor],
    ]];

    g_vj.hudBar = bar;
    g_vj.hudBar.hidden = YES; // Hide operator UI at launch; H reveals controls
}

static void update_hud_text(const VjFrame *u) {
    if (!g_vj.hudBar) return;
    g_vj.hudBar.hidden = (u->hud_visible == 0u);
    if (u->hud_visible == 0u) return;

    double now = CACurrentMediaTime();
    if (now - g_vj.lastHudUpdate < 0.08) return; // ~12 Hz crisp UI text refresh
    g_vj.lastHudUpdate = now;

    // Build live 8-step Unicode meter bar cleanly as NSString (avoids MacRoman %s mojibake!)
    int filled = (int)lroundf(fminf(fmaxf(u->input_level * 8.0f, 0.0f), 8.0f));
    NSMutableString *meter = [NSMutableString stringWithCapacity:8];
    for (int i = 0; i < 8; i++) {
        [meter appendString:(i < filled) ? @"\u2588" : @"\u2591"];
    }

    if (u->audio_source == 0u) {
        g_vj.audioLabel.textColor = [NSColor colorWithRed:0.20 green:0.95 blue:1.0 alpha:1.0];
        g_vj.audioLabel.stringValue = [NSString stringWithFormat:@"\u25CF SYS AUDIO LIVE  %@", meter];
    } else if (u->audio_source == 1u) {
        g_vj.audioLabel.textColor = [NSColor colorWithRed:0.30 green:0.96 blue:0.55 alpha:1.0];
        g_vj.audioLabel.stringValue = [NSString stringWithFormat:@"\u25CF MIC LIVE  %@", meter];
    } else if (u->audio_source == 3u) {
        g_vj.audioLabel.textColor = [NSColor colorWithRed:1.0 green:0.78 blue:0.25 alpha:1.0];
        g_vj.audioLabel.stringValue = [NSString stringWithFormat:@"\u25CF LIVE ONLY · PLAY AUDIO  %@", meter];
    } else {
        g_vj.audioLabel.textColor = [NSColor colorWithRed:1.0 green:0.36 blue:0.52 alpha:1.0];
        NSString *why = (u->audio_mode == 2u) ? @"SYNTH LOCKED" : @"AUTO-BEAT (SILENT)";
        g_vj.audioLabel.stringValue = [NSString stringWithFormat:@"\u25CF %@  %@", why, meter];
    }

    uint32_t topMood = 0u;
    uint32_t secMood = 0u;
    float topW = -1.0f;
    float secW = -1.0f;
    for (uint32_t i = 0; i < 5u; i++) {
        float w = u->mood_weights[i];
        if (w > topW) {
            secW = topW;
            secMood = topMood;
            topW = w;
            topMood = i;
        } else if (w > secW) {
            secW = w;
            secMood = i;
        }
    }
    if (topW <= 0.001f) {
        topMood = 0u;
        secW = 0.0f;
    }
    float energyMul = (u->intensity > 0.0f) ? u->intensity : 1.0f;
    if (secW > 0.05f && secMood != topMood) {
        g_vj.moodEnergyLabel.stringValue = [NSString stringWithFormat:@"%s + %s · %.2f\u00D7",
                                            kMoodNames[topMood], kMoodNames[secMood], energyMul];
    } else {
        g_vj.moodEnergyLabel.stringValue = [NSString stringWithFormat:@"%s · %.2f\u00D7",
                                            kMoodNames[topMood], energyMul];
    }

    uint32_t sa = (u->scene_morph > 0.01f && u->scene_b < VJ_WORLD_COUNT) ? u->scene_b : (u->scene_a < VJ_WORLD_COUNT ? u->scene_a : 0u);
    uint32_t pa = (u->palette_morph > 0.01f && u->palette_b < 8u) ? u->palette_b : (u->palette_a < 8u ? u->palette_a : 0u);
    uint32_t fxWarp   = (u->fx_flags >> 0u) & 0xFu;
    uint32_t fxMir    = (u->fx_flags >> 4u) & 0xFu;
    uint32_t fxKal    = (u->fx_flags >> 8u) & 0xFu;
    uint32_t fxTile   = (u->fx_flags >> 12u) & 0xFu;
    uint32_t cspread  = (u->fx_flags >> 16u) & 0xFu;
    uint32_t fxEdge   = (u->fx_flags >> 20u) & 0x3u;
    uint32_t fxStrobe = (u->fx_flags >> 22u) & 0x3u;
    const char *modeStr = u->auto_vj ? "AUTO-VJ" : "MANUAL";
    const char *cStr = kColorNames[cspread < 4u ? cspread : 2u];
    uint32_t activeFxCount = (fxWarp > 0u) + (fxMir > 0u) + (fxKal > 0u) + (fxTile > 0u) + (fxEdge > 0u) + (fxStrobe > 0u);
    if (activeFxCount > 0u) {
        g_vj.sceneLabel.stringValue = [NSString stringWithFormat:@"%s · %s · %s [%s] · %u FX",
                                       modeStr, kScenes[sa], kPalettes[pa], cStr, activeFxCount];
    } else {
        g_vj.sceneLabel.stringValue = [NSString stringWithFormat:@"%s · %s · %s [%s]",
                                       modeStr, kScenes[sa], kPalettes[pa], cStr];
    }

    static const char *kPalShort[8] = {
        "BLOOD", "CYBER", "ULTRA", "SOLAR",
        "ABYSS", "BIOLUME", "MYCELIA", "SAKURA"
    };
    static const char *kWarpShort[4]   = { "WRP:OFF", "LIQUID", "PRISM", "SPIRAL" };
    static const char *kMirShort[3]    = { "MIR:OFF", "H-MIR", "QUAD" };
    static const char *kTileShort[3]   = { "TILE:OFF", "2\xC3\x97" "2", "3\xC3\x97" "3" };
    static const char *kKalShort[4]    = { "K:OFF", "K:4\xC3\x97", "K:6\xC3\x97", "K:8\xC3\x97" };
    static const char *kStrobeShort[3] = { "STB:OFF", "STROBE", "INVERT" };
    static const char *kAudioModeShort[3] = { "AUTO", "LIVE", "SYNTH" };
    NSColor *dimCol = [NSColor colorWithWhite:0.78 alpha:1.0];
    NSColor *cyanCol = [NSColor colorWithRed:0.22 green:0.95 blue:1.0 alpha:1.0];
    NSColor *greenCol = [NSColor colorWithRed:0.30 green:0.96 blue:0.60 alpha:1.0];
    NSColor *pinkCol = [NSColor colorWithRed:1.0 green:0.42 blue:0.78 alpha:1.0];
    NSColor *goldCol = [NSColor colorWithRed:1.0 green:0.82 blue:0.28 alpha:1.0];

    static const char *kSceneBtnNames[VJ_WORLD_COUNT] = {
        "1 Tunnel", "2 Fractal", "3 Lattice", "4 Vortex",
        "5 Jelly", "6 Coral", "7 Nebula", "8 Mycelia",
        "9 Laser", "- Circuit", "= Flux", "\\ Eclipse",
        "Neon Corridor", "Neon Grid", "Neon Orbital Cave", "Neon Tunnel", "Disco Ball",
        "Suspension", "Ferrotide", "Pendulum", "Stepwell", "Groove", "Freefall"
    };
    set_btn_style(g_vj.autoBtn, @"[0] Auto", u->auto_vj ? greenCol : dimCol);
    for (uint32_t i = 0; i < VJ_WORLD_COUNT; i++) {
        set_btn_style(g_vj.sceneBtns[i], [NSString stringWithUTF8String:kSceneBtnNames[i]], (i == sa) ? cyanCol : dimCol);
    }
    set_btn_style(g_vj.paletteBtn, [NSString stringWithFormat:@"[P] %s", kPalShort[pa]], pinkCol);
    set_btn_style(g_vj.colorsBtn, [NSString stringWithFormat:@"[C] %s", cStr],
                  (cspread == 3u) ? goldCol : (cspread == 2u ? cyanCol : dimCol));
    set_btn_style(g_vj.kaleidoBtn,
                  [NSString stringWithFormat:@"[K] %@", [NSString stringWithUTF8String:kKalShort[fxKal < 4u ? fxKal : 0u]]],
                  fxKal > 0u ? cyanCol : dimCol);
    set_btn_style(g_vj.mirrorBtn,
                  [NSString stringWithFormat:@"[X] %s", kMirShort[fxMir < 3u ? fxMir : 0u]],
                  fxMir > 0u ? cyanCol : dimCol);
    set_btn_style(g_vj.tileBtn,
                  [NSString stringWithFormat:@"[T] %@", [NSString stringWithUTF8String:kTileShort[fxTile < 3u ? fxTile : 0u]]],
                  fxTile > 0u ? cyanCol : dimCol);
    set_btn_style(g_vj.warpBtn,
                  [NSString stringWithFormat:@"[W] %s", kWarpShort[fxWarp < 4u ? fxWarp : 0u]],
                  fxWarp > 0u ? cyanCol : dimCol);
    set_btn_style(g_vj.edgeBtn, fxEdge ? @"[N] EDGE:ON" : @"[N] EDGE", fxEdge ? goldCol : dimCol);
    set_btn_style(g_vj.strobeBtn,
                  [NSString stringWithFormat:@"[V] %s", kStrobeShort[fxStrobe < 3u ? fxStrobe : 0u]],
                  fxStrobe > 0u ? pinkCol : dimCol);
    set_btn_style(g_vj.clearFxBtn, @"[Z] ClrFX", activeFxCount > 0u ? goldCol : dimCol);
    uint32_t am = u->audio_mode < 3u ? u->audio_mode : 0u;
    set_btn_style(g_vj.audioBtn, [NSString stringWithFormat:@"[M] %s", kAudioModeShort[am]],
                  (am == 1u) ? cyanCol : (am == 2u ? pinkCol : greenCol));
    set_btn_style(g_vj.blackoutBtn, @"[B] Black", u->blackout > 0.5f ? goldCol : dimCol);

    int32_t recOutcome = VJ_REC_OUTCOME_NONE;
    char recOutcomeName[128] = {0};
    uint64_t recSeq = vj_rec_get_outcome(&recOutcome, recOutcomeName, sizeof(recOutcomeName));
    if (recSeq != g_vj.lastRecOutcomeSeq) {
        g_vj.lastRecOutcomeSeq = recSeq;
        if (recOutcome == VJ_REC_OUTCOME_SAVED || recOutcome == VJ_REC_OUTCOME_FAILED) {
            snprintf(g_vj.savedClipName, sizeof(g_vj.savedClipName), "%s", recOutcomeName);
            g_vj.savedToastUntil = now + 4.5; // Start toast timer at confirmed outcome, not at stop press.
        } else {
            g_vj.savedClipName[0] = '\0';
            g_vj.savedToastUntil = 0.0;
        }
    }

    NSString *edrTag = (g_vj.edrHeadroom > 1.05f) ? @"EDR" : @"SDR";
    if (vj_rec_is_active()) {
        int sec = (int)vj_rec_elapsed_sec();
        int mm = sec / 60;
        int ss = sec % 60;
        g_vj.perfLabel.textColor = [NSColor colorWithRed:1.0 green:0.28 blue:0.32 alpha:1.0];
        g_vj.perfLabel.stringValue = [NSString stringWithFormat:@"\u25CF REC %02d:%02d · %.0f FPS · %.0f\u00D7%.0f · %@ %.2f",
                                      mm, ss, u->fps, u->width, u->height, edrTag, g_vj.edrHeadroom];
        set_btn_style(g_vj.recButton, @"[R] Stop", [NSColor colorWithRed:1.0 green:0.32 blue:0.35 alpha:1.0]);
    } else if (recOutcome == VJ_REC_OUTCOME_SAVING) {
        g_vj.perfLabel.textColor = goldCol;
        g_vj.perfLabel.stringValue = [NSString stringWithFormat:@"\u25CF SAVING\u2026 · %.0f FPS · %.0f\u00D7%.0f",
                                      u->fps, u->width, u->height];
        set_btn_style(g_vj.recButton, @"[R] Saving", goldCol);
    } else if (recOutcome == VJ_REC_OUTCOME_SAVED && now < g_vj.savedToastUntil && g_vj.savedClipName[0] != '\0') {
        g_vj.perfLabel.textColor = [NSColor colorWithRed:0.30 green:0.96 blue:0.58 alpha:1.0];
        g_vj.perfLabel.stringValue = [NSString stringWithFormat:@"\u2713 SAVED %s", g_vj.savedClipName];
        set_btn_style(g_vj.recButton, @"[R] Record", dimCol);
    } else if (recOutcome == VJ_REC_OUTCOME_FAILED && now < g_vj.savedToastUntil) {
        g_vj.perfLabel.textColor = [NSColor colorWithRed:1.0 green:0.32 blue:0.35 alpha:1.0];
        g_vj.perfLabel.stringValue = @"\u2715 SAVE FAILED";
        set_btn_style(g_vj.recButton, @"[R] Record", dimCol);
    } else {
        g_vj.perfLabel.textColor = [NSColor colorWithWhite:0.74 alpha:1.0];
        NSString *tempo = u->bpm_x10 ? [NSString stringWithFormat:@"%.0f", u->bpm_x10 * 0.1] : @"—";
        g_vj.perfLabel.stringValue = [NSString stringWithFormat:@"%@%.0f FPS · %.0f\u00D7%.0f · %@ BPM · %@",
                                      g_vj.padConnected ? @"PAD · " : @"", u->fps, u->width, u->height, tempo, edrTag];
        set_btn_style(g_vj.recButton, @"[R] Record", dimCol);
    }
}

static void ensure_hdr_textures(uint32_t outW, uint32_t outH) {
    if (outW < 64) outW = 64;
    if (outH < 64) outH = 64;
    if (g_vj.texW == outW && g_vj.texH == outH && g_vj.hdrTex[0] && g_vj.hdrTex[1] && g_vj.recordTex) {
        return;
    }
    const char *env = getenv("BLOODRAVE_RM_MAX_W");
    int parsed = env ? atoi(env) : 0;
    uint32_t cap = parsed >= 320 && parsed <= 3840 ? (uint32_t)parsed : 1536u;
    if (cap > outW) cap = outW;
    const char *mode = getenv("BLOODRAVE_QUALITY");
    const char *log = getenv("BLOODRAVE_QUALITY_LOG");
    qualityLog = log && *log && *log != '0';
    os_unfair_lock_lock(&detailLock);
    vj_quality_start(&detail, cap, !mode || strcmp(mode,"fixed"));
    os_unfair_lock_unlock(&detailLock);
    // Only a cold start needs an empty history. Across a drawable resize
    // the previous image remains a valid normalized feedback source too.
    BOOL cold = !g_vj.hdrTex[0] || !g_vj.hdrTex[1];
    if (cold) {
        uint32_t h = vj_quality_height(cap,outW,outH);
        for (int i=0; i<2; ++i) g_vj.hdrTex[i] = vj_quality_target(g_vj.device,nil,cap,h);
        if (!g_vj.hdrTex[0] || !g_vj.hdrTex[1]) return;
    }
    MTLTextureDescriptor *rdesc = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                     width:outW
                                    height:outH
                                 mipmapped:NO];
    rdesc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    rdesc.storageMode = MTLStorageModePrivate;
    g_vj.recordTex = [g_vj.device newTextureWithDescriptor:rdesc];

    g_vj.texW = outW;
    g_vj.texH = outH;
    if (!cold) return;

    id<MTLCommandBuffer> cb = [g_vj.queue commandBuffer];
    for (int i = 0; i < 2; i++) {
        MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
        rp.colorAttachments[0].texture = g_vj.hdrTex[i];
        rp.colorAttachments[0].loadAction = MTLLoadActionClear;
        rp.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 1.0);
        rp.colorAttachments[0].storeAction = MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
        [enc endEncoding];
    }
    [cb commit];
}

int32_t vj_open_window(uint32_t w, uint32_t h, uint32_t fullscreen) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];

        g_vj.device = MTLCreateSystemDefaultDevice();
        if (!g_vj.device) {
            fprintf(stderr, "bloodrave: Metal device unavailable\n");
            return -1;
        }
        g_vj.queue = [g_vj.device newCommandQueue];

        NSString *metalSrc = [[NSString alloc] initWithBytes:vj_shaders_metal
                                                      length:vj_shaders_metal_len
                                                    encoding:NSUTF8StringEncoding];
        NSError *err = nil;
        MTLCompileOptions *opts = [[MTLCompileOptions alloc] init];
        id<MTLLibrary> lib = [g_vj.device newLibraryWithSource:metalSrc options:opts error:&err];
        if (!lib) {
            fprintf(stderr, "bloodrave: Metal shader compile error: %s\n",
                    err ? err.localizedDescription.UTF8String : "unknown");
            return -2;
        }

        id<MTLFunction> fnUpdate = [lib newFunctionWithName:@"update_particles"];
        g_vj.particleCompute = [g_vj.device newComputePipelineStateWithFunction:fnUpdate error:&err];
        if (!g_vj.particleCompute) return -3;

        MTLRenderPipelineDescriptor *rmDesc = [[MTLRenderPipelineDescriptor alloc] init];
        rmDesc.vertexFunction = [lib newFunctionWithName:@"fullscreen_vs"];
        rmDesc.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA16Float;
        for (int i = 0; i < VJ_SCENE_PIPELINES; ++i) {
            rmDesc.fragmentFunction = [lib newFunctionWithName:@(vj_scene_names[i])];
            if (!rmDesc.fragmentFunction) return -4;
            g_vj.scenePipes[i] = [g_vj.device newRenderPipelineStateWithDescriptor:rmDesc error:&err];
            if (!g_vj.scenePipes[i]) return -4;
        }

        MTLRenderPipelineDescriptor *ptDesc = [[MTLRenderPipelineDescriptor alloc] init];
        ptDesc.vertexFunction = [lib newFunctionWithName:@"particle_vs"];
        ptDesc.fragmentFunction = [lib newFunctionWithName:@"particle_fs"];
        ptDesc.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA16Float;
        ptDesc.colorAttachments[0].blendingEnabled = YES;
        ptDesc.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        ptDesc.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
        ptDesc.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
        ptDesc.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        ptDesc.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
        ptDesc.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
        g_vj.particlePipe = [g_vj.device newRenderPipelineStateWithDescriptor:ptDesc error:&err];
        if (!g_vj.particlePipe) return -5;
        // Keep the feathered profile out of the base particle shader.
        ptDesc.fragmentFunction = [lib newFunctionWithName:@"wake_fs"];
        g_vj.wakePipe = [g_vj.device newRenderPipelineStateWithDescriptor:ptDesc error:&err];
        if (!g_vj.wakePipe) return -5;

        MTLRenderPipelineDescriptor *cpDesc = [[MTLRenderPipelineDescriptor alloc] init];
        cpDesc.vertexFunction = [lib newFunctionWithName:@"fullscreen_vs"];
        cpDesc.fragmentFunction = [lib newFunctionWithName:@"composite_fs"];
        cpDesc.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA16Float;
        g_vj.compositePipe = [g_vj.device newRenderPipelineStateWithDescriptor:cpDesc error:&err];
        if (!g_vj.compositePipe) {
            fprintf(stderr, "bloodrave: composite_fs pipeline error: %s\n",
                    err ? err.localizedDescription.UTF8String : "unknown");
            return -6;
        }

        id<MTLFunction> fnRecord = [lib newFunctionWithName:@"record_fs"];
        if (!fnRecord) {
            fprintf(stderr, "bloodrave: record_fs missing from Metal library\n");
            return -7;
        }
        MTLRenderPipelineDescriptor *rcDesc = [[MTLRenderPipelineDescriptor alloc] init];
        rcDesc.vertexFunction = [lib newFunctionWithName:@"fullscreen_vs"];
        rcDesc.fragmentFunction = fnRecord;
        rcDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        g_vj.recordPipe = [g_vj.device newRenderPipelineStateWithDescriptor:rcDesc error:&err];
        if (!g_vj.recordPipe) {
            fprintf(stderr, "bloodrave: record_fs pipeline error: %s\n",
                    err ? err.localizedDescription.UTF8String : "unknown");
            return -7;
        }

        g_vj.particleBuf = [g_vj.device newBufferWithLength:sizeof(VjParticle) * VJ_TOTAL_PARTICLES
                                                    options:MTLResourceStorageModeShared];
        VjParticle *pts = (VjParticle *)g_vj.particleBuf.contents;
        memset(pts + VJ_PARTICLE_COUNT, 0, sizeof(VjParticle) * VJ_SHED_COUNT);
        uint32_t rng = 0x9E3779B9u;
        for (uint32_t i = 0; i < VJ_PARTICLE_COUNT; i++) {
            rng = rng * 1664525u + 1013904223u;
            float r1 = (float)(rng & 0xFFFFu) / 65535.0f;
            rng = rng * 1664525u + 1013904223u;
            float r2 = (float)(rng & 0xFFFFu) / 65535.0f;
            rng = rng * 1664525u + 1013904223u;
            float r3 = (float)(rng & 0xFFFFu) / 65535.0f;
            float ang = r1 * 6.2831853f;
            float rad = 0.4f + sqrtf(r2) * 3.6f;
            pts[i].pos[0] = cosf(ang) * rad;
            pts[i].pos[1] = sinf(ang) * rad;
            pts[i].pos[2] = 0.5f + r3 * 16.5f;
            pts[i].pos[3] = 0.2f + 0.8f * r1;
            pts[i].vel[0] = -sinf(ang) * 0.5f;
            pts[i].vel[1] = cosf(ang) * 0.5f;
            pts[i].vel[2] = -2.2f;
            pts[i].vel[3] = (float)i / (float)VJ_PARTICLE_COUNT;
        }

        NSRect rect = NSMakeRect(0, 0, (CGFloat)w, (CGFloat)h);
        NSWindowStyleMask style = NSWindowStyleMaskTitled
            | NSWindowStyleMaskClosable
            | NSWindowStyleMaskMiniaturizable
            | NSWindowStyleMaskResizable;
        g_vj.window = [[NSWindow alloc] initWithContentRect:rect
                                                  styleMask:style
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        g_vj.window.title = @"Blood Rave";
        g_vj.window.backgroundColor = [NSColor blackColor];
        g_vj.window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
        g_vj.window.acceptsMouseMovedEvents = YES;
        [g_vj.window center];

        g_vj.delegate = [[VjWindowDelegate alloc] init];
        g_vj.window.delegate = g_vj.delegate;

        g_vj.view = [[VjMetalView alloc] initWithFrame:rect];
        g_vj.view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        g_vj.window.contentView = g_vj.view;
        build_hud_overlay(g_vj.view);
        g_vj.guidance = [[VjGuidanceView alloc] initWithFrame:NSZeroRect];
        g_vj.guidance.wantsLayer = YES;
        [g_vj.view addSubview:g_vj.guidance];
        g_vj.buttons = [[VjButtonView alloc] initWithFrame:NSZeroRect];
        g_vj.buttons.wantsLayer = YES;
        g_vj.buttons.hidden = YES;
        [g_vj.view addSubview:g_vj.buttons];
        g_vj.control = [[VjControlView alloc] initWithFrame:NSZeroRect];
        g_vj.control.wantsLayer = YES;
        g_vj.control.hidden = YES;
        [g_vj.view addSubview:g_vj.control];
        NSString *suite = NSProcessInfo.processInfo.environment[@"BLOODRAVE_PRACTICE_SUITE"];
        g_vj.preferences = [[NSUserDefaults alloc] initWithSuiteName:suite.length ? suite : @"app.bloodrave.practice"];
        g_vj.invited = [g_vj.preferences boolForKey:@"invited23"];

        g_vj.layer = (CAMetalLayer *)g_vj.view.layer;
        g_vj.layer.device = g_vj.device;
        g_vj.layer.pixelFormat = MTLPixelFormatRGBA16Float;
        g_vj.layer.framebufferOnly = YES;
        g_vj.layer.displaySyncEnabled = YES;
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
        if (cs) {
            g_vj.layer.colorspace = cs;
            CGColorSpaceRelease(cs);
        }
        update_display_edr(YES);

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        g_vj.screenObs = [nc addObserverForName:NSWindowDidChangeScreenNotification
                                         object:g_vj.window
                                          queue:nil
                                     usingBlock:^(NSNotification *note) {
            (void)note;
            update_display_edr(YES);
        }];
        g_vj.screenParamsObs = [nc addObserverForName:NSApplicationDidChangeScreenParametersNotification
                                               object:nil
                                                queue:nil
                                           usingBlock:^(NSNotification *note) {
            (void)note;
            update_display_edr(YES);
        }];

        CGFloat scale = g_vj.window.backingScaleFactor > 0.0 ? g_vj.window.backingScaleFactor : 2.0;
        g_vj.layer.contentsScale = scale;
        g_vj.layer.drawableSize = CGSizeMake(rect.size.width * scale, rect.size.height * scale);
        ensure_hdr_textures((uint32_t)g_vj.layer.drawableSize.width, (uint32_t)g_vj.layer.drawableSize.height);

        [g_vj.window makeKeyAndOrderFront:nil];
        [g_vj.window makeFirstResponder:g_vj.view];
        [NSApp activateIgnoringOtherApps:YES];

        if (fullscreen) {
            [g_vj.window toggleFullScreen:nil];
        }

        g_vj.lastTime = CACurrentMediaTime();
        g_vj.lastPointerMoveHostTime = g_vj.lastTime;
        g_vj.cursorHidden = NO;
        g_vj.sleepActivity = [[NSProcessInfo processInfo]
            beginActivityWithOptions:(NSActivityIdleDisplaySleepDisabled | NSActivityUserInitiated)
                              reason:@"Blood Rave active VJ performance"];
        g_vj.lastHudUpdate = 0.0;
        g_vj.smoothFps = 60.0f;
        g_vj.ready = YES;
        vj_pacing_init_if_needed();
        if (!g_pacing.require4kFs && g_pacing.recRequested && !vj_rec_is_active()) {
            char outPath[512] = {0};
            int32_t rc = vj_rec_start((__bridge void *)g_vj.device,
                                      (uint32_t)g_vj.layer.drawableSize.width,
                                      (uint32_t)g_vj.layer.drawableSize.height,
                                      outPath, sizeof(outPath));
            if (rc != 0 || !vj_rec_is_active()) {
                vj_pacing_mark_rec_start_failed(rc);
            }
        }
        vj_gamepad_start();
        return 0;
    }
}

int32_t vj_poll_events(VjInput *out) {
    if (!out || !g_vj.ready) return -1;
    @autoreleasepool {
        NSEvent *ev = nil;
        while ((ev = [NSApp nextEventMatchingMask:NSEventMaskAny
                                        untilDate:[NSDate distantPast]
                                           inMode:NSDefaultRunLoopMode
                                          dequeue:YES]) != nil) {
            // AppKit can otherwise route a modified key-up to a menu or another responder.
            if (ev.type == NSEventTypeKeyUp && (faceKey(ev) || (ev.keyCode == 49 &&
                (g_vj.view.pendingInput.flags & VJ_SPACE_HELD)))) {
                [g_vj.view keyUp:ev];
            } else {
                [NSApp sendEvent:ev];
            }
        }
        [NSApp updateWindows];

        if (!NSApp.isActive || !g_vj.window.isKeyWindow) {
            [g_vj.view cancelDrop];
        }
        VjInput cur = [g_vj.view takePendingInput];

        vj_pacing_service_main_thread();
        if (g_vj.delegate.closed || vj_pacing_should_autoquit()) {
            cur.quit = 1;
        }

        CGFloat scale = g_vj.window.backingScaleFactor > 0.0 ? g_vj.window.backingScaleFactor : 2.0;
        NSRect bounds = g_vj.view.bounds;
        uint32_t pw = (uint32_t)(bounds.size.width * scale);
        uint32_t ph = (uint32_t)(bounds.size.height * scale);
        if (pw < 64) pw = 64;
        if (ph < 64) ph = 64;
        if ((uint32_t)g_vj.layer.drawableSize.width != pw || (uint32_t)g_vj.layer.drawableSize.height != ph) {
            g_vj.layer.contentsScale = scale;
            g_vj.layer.drawableSize = CGSizeMake((CGFloat)pw, (CGFloat)ph);
        }

        double now = CACurrentMediaTime();
        double dt = now - g_vj.lastTime;
        g_vj.lastTime = now;
        if (dt < 0.001) dt = 0.001;
        if (dt > 0.1) dt = 0.1;
        float instFps = (float)(1.0 / dt);
        g_vj.smoothFps = g_vj.smoothFps * 0.92f + instFps * 0.08f;

        cur.width = pw;
        cur.height = ph;
        cur.dt_sec = (float)dt;
        cur.fps = g_vj.smoothFps;
        // Signal pointer steering ONLY on actual mouse motion (never parked cursor, scroll, or resize).
        if (g_vj.view.pointerMoved) {
            cur.pointer_x = g_vj.view.pointerX;
            cur.pointer_y = g_vj.view.pointerY;
            cur.flags |= 1u;
            g_vj.view.pointerMoved = NO;
            g_vj.lastPointerMoveHostTime = now;
            if (g_vj.cursorHidden) {
                [NSCursor unhide];
                g_vj.cursorHidden = NO;
            }
        } else {
            cur.pointer_x = 0.0f;
            cur.pointer_y = 0.0f;
        }

        // Hide idle cursor in fullscreen after 2 s (S4); unhide on motion or leaving fullscreen.
        BOOL isFsPoll = g_vj.window && ((g_vj.window.styleMask & NSWindowStyleMaskFullScreen) != 0);
        if (isFsPoll && !g_vj.cursorHidden && (now - g_vj.lastPointerMoveHostTime) > 2.0) {
            [NSCursor hide];
            g_vj.cursorHidden = YES;
        } else if (!isFsPoll && g_vj.cursorHidden) {
            [NSCursor unhide];
            g_vj.cursorHidden = NO;
        }

        // Poll Bluetooth Game Controller (GameController.framework) — raw state only, Blood owns mapping
        vj_gamepad_poll(&cur, g_vj.padName, sizeof(g_vj.padName));
        g_vj.padConnected = (cur.connected != 0u);

        // Handle [R] Record MP4 + System Audio toggle right on the native side.
        // HUD outcome (SAVING / SAVED / SAVE FAILED) is driven by vj_rec_get_outcome().
        if ((cur.flags & 2u) != 0u) {
            if (vj_rec_is_active()) {
                vj_rec_stop(NULL, 0);
            } else {
                char outPath[512] = {0};
                vj_rec_start((__bridge void *)g_vj.device, pw, ph, outPath, sizeof(outPath));
            }
        }
        if (g_vj.invited) cur.flags |= VJ_INVITED;
        if (vj_rec_is_active()) cur.flags |= VJ_CAPTURING;
        *out = cur;
        return cur.quit ? 0 : 1;
    }
}

// Keep the panel outside the Metal, gamepad and capture contracts.
uint32_t vj_panel_click(void) {
    uint32_t click = g_vj.view.panelClick;
    g_vj.view.panelClick = 0;
    return click;
}

void vj_load_favorites(VjFavorites *out) {
    @autoreleasepool {
        *out = (VjFavorites){0};
        for (unsigned i=0;i<4;i++) {
            id record = [g_vj.preferences objectForKey:lookKey(i)];
            out->slots[i] = readLook(record);
            if (record && !out->slots[i].world) out->unreadable |= 1u << i;
        }
    }
}

void vj_present_favorites(const VjFavorites *looks) {
    if (looks->slot >= 4 || looks->page > 2) return;
    @autoreleasepool {
        if (looks->write == 1) {
            NSDictionary *record = lookRecord(looks->slots[looks->slot]);
            if (readLook(record).world)
                [g_vj.preferences setObject:record forKey:lookKey(looks->slot)];
        } else if (looks->write == 2) {
            [g_vj.preferences removeObjectForKey:lookKey(looks->slot)];
        }
        g_vj.guidance.favorites = *looks;
    }
}

void vj_present_cue(const VjCue *cue) {
    @autoreleasepool {
        g_vj.view.learning = cue->lesson != 0 || VJ_PANEL(*cue);
        double now = CACurrentMediaTime();
        [g_vj.buttons present:*cue at:now];
        [g_vj.control present:*cue at:now];
        if (cue->marks & VJ_PAD_STRIKE) {
            vj_gamepad_feedback(VJ_STRIKES(*cue), (cue->marks & VJ_VIBRATE) != 0);
        }
        if ((cue->marks & 2u) && !g_vj.invited) {
            [g_vj.preferences setBool:YES forKey:@"invited23"];
            g_vj.invited = YES;
        }
        [g_vj.guidance present:*cue];
    }
}

int32_t vj_render_frame(const VjFrame *frame, float auto_rate) {
    if (!frame || !g_vj.ready) return -1;
    @autoreleasepool {
        id<CAMetalDrawable> drawable = [g_vj.layer nextDrawable];
        if (!drawable) {
            g_vj.drawableNilCount++;
            suspend_quality();
            return 0;
        }
        uint32_t w = (uint32_t)drawable.texture.width;
        uint32_t h = (uint32_t)drawable.texture.height;
        ensure_hdr_textures(w, h);
        if (!g_vj.hdrTex[0] || !g_vj.hdrTex[1]) return -1;
        double frameNow = CACurrentMediaTime();
        if (frameNow - g_vj.lastFrameHostTime > .25) suspend_quality();
        os_unfair_lock_lock(&detailLock);
        VjQuality current = detail;
        os_unfair_lock_unlock(&detailLock);
        uint64_t epoch = current.epoch, serial = ++submission;
        uint32_t prevIdx = g_vj.hdrIdx;
        uint32_t currIdx = 1u - prevIdx;
        uint32_t internalW = vj_quality_width(&current);
        uint32_t internalH = vj_quality_height(internalW, g_vj.texW, g_vj.texH);
        id<MTLTexture> target = vj_quality_target(g_vj.device, g_vj.hdrTex[currIdx], internalW, internalH);
        if (target) g_vj.hdrTex[currIdx] = target;
        if (qualityLog && (serial == 1 || !target || g_vj.hdrTex[prevIdx].width != g_vj.hdrTex[currIdx].width)) {
            fprintf(stderr, "bloodrave: quality frame=%llu level=%u internal=%lux%lu out=%ux%u gpu_ms=%.3f reason=%s\n",
                (unsigned long long)serial, current.step, (unsigned long)g_vj.hdrTex[currIdx].width,
                (unsigned long)g_vj.hdrTex[currIdx].height, w, h, current.ms,
                !target ? "allocation_failed" : current.ms == 0 ? "start" :
                internalW < g_vj.hdrTex[prevIdx].width ? "load" : "recovery");
        }
        g_vj.hdrIdx = currIdx;

        VjFrame u = *frame;
        u.width = (float)w;
        u.height = (float)h;
        float headroom = current_edr_headroom();
        g_vj.edrHeadroom = headroom;
        update_hud_text(&u);
        if (u.hud_visible) {
            g_vj.assistBtn.title = [@"[J] " stringByAppendingString:cueMode(g_vj.guidance.cue.mode)];
        }
        [g_vj.guidance positionAbove:g_vj.hudBar];

        if (g_vj.lastFrameHostTime > 0.0) {
            record_frame_interval(frameNow - g_vj.lastFrameHostTime, w, h);
        }
        g_vj.lastFrameHostTime = frameNow;

        static int diagChecked = 0;
        static BOOL diagOn = NO;
        if (!diagChecked) {
            diagChecked = 1;
            const char *env = getenv("BLOODRAVE_DIAG");
            diagOn = (env && env[0] != '\0' && env[0] != '0');
        }
        if (diagOn && (frameNow - g_vj.lastDiagTime) >= 1.0) {
            g_vj.lastDiagTime = frameNow;
            BOOL isFsDiag = g_vj.window && ((g_vj.window.styleMask & NSWindowStyleMaskFullScreen) != 0);
            uint32_t rmW = g_vj.hdrTex[g_vj.hdrIdx] ? (uint32_t)g_vj.hdrTex[g_vj.hdrIdx].width : 0u;
            uint32_t rmH = g_vj.hdrTex[g_vj.hdrIdx] ? (uint32_t)g_vj.hdrTex[g_vj.hdrIdx].height : 0u;
            fprintf(stderr,
                    "bloodrave: diag_render blackout=%.3f energy=%.3f in_lvl=%.3f src=%u mode=%u "
                    "edr=%.2f nil_drawables=%llu gpu_err=%llu rm=%ux%u out=%ux%u rec=%d hud=%u fs=%d sleep_lock=%d\n",
                    u.blackout, u.energy, u.input_level, u.audio_source, u.audio_mode,
                    headroom, (unsigned long long)g_vj.drawableNilCount,
                    (unsigned long long)atomic_load_explicit(&g_vj.gpuErrorCount, memory_order_relaxed),
                    rmW, rmH, w, h, vj_rec_is_active(), u.hud_visible,
                    isFsDiag ? 1 : 0, g_vj.sleepActivity ? 1 : 0);
        }


        id<MTLCommandBuffer> cb = [g_vj.queue commandBuffer];

        // PASS 1: Base particles plus a bounded pool for X
        {
            id<MTLComputeCommandEncoder> comp = [cb computeCommandEncoder];
            [comp setComputePipelineState:g_vj.particleCompute];
            [comp setBuffer:g_vj.particleBuf offset:0 atIndex:0];
            [comp setBytes:&u length:sizeof(VjFrame) atIndex:1];
            [comp setTexture:g_vj.hdrTex[prevIdx] atIndex:0];
            MTLSize grid = MTLSizeMake(VJ_TOTAL_PARTICLES, 1, 1);
            NSUInteger tgSize = g_vj.particleCompute.maxTotalThreadsPerThreadgroup;
            if (tgSize > 256) tgSize = 256;
            [comp dispatchThreads:grid threadsPerThreadgroup:MTLSizeMake(tgSize, 1, 1)];
            [comp endEncoding];
        }

        // PASS 2 + 3: HDR Raymarch + Temporal Feedback + Additive Particles
        {
            VjFrame uHdr = u;
            uHdr.width = (float)g_vj.hdrTex[currIdx].width;
            uHdr.height = (float)g_vj.hdrTex[currIdx].height;
            MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
            rp.colorAttachments[0].texture = g_vj.hdrTex[currIdx];
            rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
            rp.colorAttachments[0].storeAction = MTLStoreActionStore;

            id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
            [enc setRenderPipelineState:g_vj.scenePipes[vj_scene_index(&uHdr)]];
            [enc setFragmentBytes:&uHdr length:sizeof(VjFrame) atIndex:0];
            if (uHdr.scene_a == VJ_FREEFALL || uHdr.scene_b == VJ_FREEFALL) {
                FlightRig rig = flight_pose_at_rate(&g_vj.flight, &uHdr, auto_rate);
                [enc setFragmentBytes:&rig length:sizeof(rig) atIndex:2];
            } else g_vj.flight = (FlightState){0};
            [enc setFragmentTexture:g_vj.hdrTex[prevIdx] atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];

            [enc setRenderPipelineState:g_vj.particlePipe];
            [enc setVertexBuffer:g_vj.particleBuf offset:0 atIndex:0];
            [enc setVertexBytes:&uHdr length:sizeof(VjFrame) atIndex:1];
            [enc drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:VJ_PARTICLE_COUNT];
            if (u.particle_accent > 0 && u.blackout < .999f) {
                [enc setRenderPipelineState:g_vj.wakePipe];
                [enc drawPrimitives:MTLPrimitiveTypePoint vertexStart:VJ_PARTICLE_COUNT vertexCount:VJ_SHED_COUNT];
            }
            [enc endEncoding];
        }

        // PASS 4: 4K Composite + Bloom + Chromatic Aberration + Spectrum/Pulse HUD to swapchain
        {
            MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
            rp.colorAttachments[0].texture = drawable.texture;
            rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
            rp.colorAttachments[0].storeAction = MTLStoreActionStore;

            id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
            [enc setRenderPipelineState:g_vj.compositePipe];
            [enc setFragmentBytes:&u length:sizeof(VjFrame) atIndex:0];
            [enc setFragmentBytes:&headroom length:sizeof(float) atIndex:1];
            [enc setFragmentTexture:g_vj.hdrTex[currIdx] atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [enc endEncoding];
        }

        // Open pacing gate (and start capture if requested) BEFORE the recording pass so
        // frame 1's snapRec matches whether recordPipe actually ran (T9-c).
        BOOL isFullscreen = g_vj.window && ((g_vj.window.styleMask & NSWindowStyleMaskFullScreen) != 0);
        BOOL pacingReady = vj_pacing_check_gate_and_maybe_start_rec(w, h, isFullscreen);
        BOOL didRecordThisFrame = NO;

        // If recording is active, render clean HUD-free SDR composite into recordTex & blit zero-copy to AVAssetWriter!
        if (vj_rec_is_active() && g_vj.recordTex && g_vj.recordPipe) {
            didRecordThisFrame = YES;
            VjFrame cleanU = u;
            cleanU.hud_visible = 0u;
            MTLRenderPassDescriptor *rrp = [MTLRenderPassDescriptor renderPassDescriptor];
            rrp.colorAttachments[0].texture = g_vj.recordTex;
            rrp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
            rrp.colorAttachments[0].storeAction = MTLStoreActionStore;

            id<MTLRenderCommandEncoder> renc = [cb renderCommandEncoderWithDescriptor:rrp];
            [renc setRenderPipelineState:g_vj.recordPipe];
            [renc setFragmentBytes:&cleanU length:sizeof(VjFrame) atIndex:0];
            [renc setFragmentTexture:g_vj.hdrTex[currIdx] atIndex:0];
            [renc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [renc endEncoding];

            vj_rec_submit_texture((__bridge void *)cb, (__bridge void *)g_vj.recordTex);
        }

        if (pacingReady && vj_pacing_is_enabled()) {
            uint32_t snapRmW = g_vj.hdrTex[currIdx] ? (uint32_t)g_vj.hdrTex[currIdx].width : 0u;
            uint32_t snapRmH = g_vj.hdrTex[currIdx] ? (uint32_t)g_vj.hdrTex[currIdx].height : 0u;
            uint32_t snapOutW = w;
            uint32_t snapOutH = h;
            BOOL snapFs = isFullscreen;
            BOOL snapRec = didRecordThisFrame;
            float snapEdr = headroom;
            [drawable addPresentedHandler:^(id<MTLDrawable> _Nonnull presented) {
                vj_pacing_record_sample(presented.presentedTime,
                                        snapRmW, snapRmH, snapOutW, snapOutH,
                                        snapFs, snapRec, snapEdr);
            }];
        }

        bool track = current.limit && target;
        // The renderer evaluates both worlds only inside a morph. Never
        // change the duration, director state or the frame supplied by Blood.
        bool blending = u.scene_a != u.scene_b && u.scene_morph > 0 && u.scene_morph < 1;
        __block uint32_t pending = 0;
        [cb addCompletedHandler:^(id<MTLCommandBuffer> _Nonnull completed) {
            bool valid = track && completed.status == MTLCommandBufferStatusCompleted;
            double ms = valid ? (completed.GPUEndTime - completed.GPUStartTime) * 1000. : 0;
            os_unfair_lock_lock(&detailLock);
            --pendingFrames;
            if (valid) vj_quality_complete(&detail,epoch,serial,ms,blending,pending);
            os_unfair_lock_unlock(&detailLock);
            if (completed.status == MTLCommandBufferStatusError) {
                uint64_t errs = atomic_fetch_add_explicit(&g_vj.gpuErrorCount, 1u, memory_order_relaxed) + 1u;
                if (errs <= 5u || (errs % 60u) == 0u) {
                    fprintf(stderr, "bloodrave: Metal command buffer error #%llu: %s\n",
                            (unsigned long long)errs,
                            completed.error ? completed.error.localizedDescription.UTF8String : "unknown");
                }
            }
        }];
        [cb presentDrawable:drawable];
        // Take the count after encoding and exclude this command itself.
        os_unfair_lock_lock(&detailLock);
        pending = pendingFrames++;
        os_unfair_lock_unlock(&detailLock);
        [cb commit];
        return 0;
    }
}

void vj_close_window(void) {
    @autoreleasepool {
        if (vj_rec_is_active()) {
            vj_rec_stop(NULL, 0);
        }
        vj_rec_wait_finalize();
        vj_pacing_finish_on_close();
        if (g_vj.cursorHidden) {
            [NSCursor unhide];
            g_vj.cursorHidden = NO;
        }
        if (g_vj.sleepActivity) {
            [[NSProcessInfo processInfo] endActivity:g_vj.sleepActivity];
            g_vj.sleepActivity = nil;
        }
        vj_gamepad_stop();
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        if (g_vj.screenObs) { [nc removeObserver:g_vj.screenObs]; g_vj.screenObs = nil; }
        if (g_vj.screenParamsObs) { [nc removeObserver:g_vj.screenParamsObs]; g_vj.screenParamsObs = nil; }
        g_vj.ready = NO;
        g_vj.hudBar = nil;
        g_vj.guidance = nil;
        g_vj.buttons = nil;
        g_vj.control = nil;
        g_vj.preferences = nil;
        g_vj.assistBtn = nil;
        g_vj.audioLabel = nil;
        g_vj.moodEnergyLabel = nil;
        g_vj.sceneLabel = nil;
        g_vj.perfLabel = nil;
        g_vj.hintLabel = nil;
        g_vj.autoBtn = nil;
        for (int i = 0; i < VJ_WORLD_COUNT; i++) g_vj.sceneBtns[i] = nil;
        g_vj.paletteBtn = nil;
        g_vj.colorsBtn = nil;
        g_vj.kaleidoBtn = nil;
        g_vj.mirrorBtn = nil;
        g_vj.tileBtn = nil;
        g_vj.warpBtn = nil;
        g_vj.edgeBtn = nil;
        g_vj.strobeBtn = nil;
        g_vj.clearFxBtn = nil;
        g_vj.audioBtn = nil;
        g_vj.blackoutBtn = nil;
        g_vj.recButton = nil;
        if (g_vj.window) {
            [g_vj.window close];
            g_vj.window = nil;
        }
        g_vj.view = nil;
        g_vj.delegate = nil;
        suspend_quality();
        g_vj.hdrTex[0] = nil;
        g_vj.hdrTex[1] = nil;
        g_vj.recordTex = nil;
        g_vj.particleBuf = nil;
        g_vj.recordPipe = nil;
        g_vj.compositePipe = nil;
        g_vj.wakePipe = nil;
        g_vj.particlePipe = nil;
        for (int i = 0; i < VJ_SCENE_PIPELINES; ++i) g_vj.scenePipes[i] = nil;
        g_vj.particleCompute = nil;
        g_vj.queue = nil;
        g_vj.device = nil;
    }
}
