// Native Apple Silicon 4K Metal Renderer + Crisp Interactive Frosted-Glass HUD for Hyperflux.
// Features:
//   - 4-Pass 4K Metal GPU pipeline (16,384 compute particles, 4 cross-morphing 3D SDF worlds,
//     ping-pong temporal feedback, bloom, chromatic aberration, ACES tonemap)
//   - Live mouse/trackpad interaction on the 3D stage (move/drag to steer camera, click for Drop Blast,
//     scroll to tune visual intensity)
//   - Collapsible native frosted-glass HUD (toggled with H) with crystal-clear audio source & live
//     signal meter, active scene/palette/BPM/FPS readouts, and clickable hotkey buttons

#include "vj_abi.h"
#include "vj_shaders_inc.h"

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#define VJ_PARTICLE_COUNT 16384u

typedef struct VjParticle {
    float pos[4];
    float vel[4];
} VjParticle;

// --- Custom Metal NSView capturing keyboard + mouse/trackpad interaction cleanly ---
@interface VjMetalView : NSView
@property (nonatomic, assign) VjInput pendingInput;
@property (nonatomic, assign) float pointerX;
@property (nonatomic, assign) float pointerY;
@property (nonatomic, assign) BOOL pointerInside;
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

- (void)updatePointerFromEvent:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat w = self.bounds.size.width > 1.0 ? self.bounds.size.width : 1.0;
    CGFloat h = self.bounds.size.height > 1.0 ? self.bounds.size.height : 1.0;
    float nx = (float)((pt.x / w) * 2.0 - 1.0);
    float ny = (float)(1.0 - (pt.y / h) * 2.0);
    if (nx < -1.0f) nx = -1.0f;
    if (nx > 1.0f) nx = 1.0f;
    if (ny < -1.0f) ny = -1.0f;
    if (ny > 1.0f) ny = 1.0f;
    _pointerX = nx;
    _pointerY = ny;
    _pointerInside = YES;
}

- (void)mouseEntered:(NSEvent *)event {
    [self updatePointerFromEvent:event];
}

- (void)mouseMoved:(NSEvent *)event {
    [self updatePointerFromEvent:event];
}

- (void)mouseDragged:(NSEvent *)event {
    [self updatePointerFromEvent:event];
}

- (void)mouseExited:(NSEvent *)event {
    (void)event;
    _pointerInside = NO;
    _pointerX = 0.0f;
    _pointerY = 0.0f;
}

- (void)mouseDown:(NSEvent *)event {
    [self updatePointerFromEvent:event];
    [self.window makeFirstResponder:self];
    _pendingInput.drop_trigger = 1;
}

- (void)scrollWheel:(NSEvent *)event {
    _pendingInput.scroll_dy += (float)event.scrollingDeltaY;
}

- (void)keyDown:(NSEvent *)event {
    NSString *chars = [[event charactersIgnoringModifiers] lowercaseString];
    if (chars.length == 0) return;
    unichar ch = [chars characterAtIndex:0];

    if (event.keyCode == 53 || ch == 'q') {
        _pendingInput.quit = 1;
    } else if (event.keyCode == 123 || ch == '[') { // Left arrow or [
        _pendingInput.flags |= 32u; // prev_scene
    } else if (event.keyCode == 124 || ch == ']') { // Right arrow or ]
        _pendingInput.flags |= 64u; // next_scene
    } else if (ch == 'f') {
        _pendingInput.fullscreen_toggled = 1;
        [self.window toggleFullScreen:nil];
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
        _pendingInput.drop_trigger = 1;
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
- (void)windowWillClose:(NSNotification *)notification {
    (void)notification;
    self.closed = YES;
}
@end

// --- Metal Renderer + HUD State ---
static struct {
    NSWindow *window;
    VjMetalView *view;
    VjWindowDelegate *delegate;
    CAMetalLayer *layer;
    NSVisualEffectView *hudBar;
    NSTextField *audioLabel;
    NSTextField *sceneLabel;
    NSTextField *perfLabel;
    NSTextField *hintLabel;
    NSButton *autoBtn;
    NSButton *sceneBtns[12];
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
    char savedClipName[128];
    BOOL padConnected;
    char padName[64];
    float padExtraRoll;
    float padRollRate;
    float padBlackout;

    id<MTLDevice> device;
    id<MTLCommandQueue> queue;
    id<MTLComputePipelineState> particleCompute;
    id<MTLRenderPipelineState> raymarchPipe;
    id<MTLRenderPipelineState> particlePipe;
    id<MTLRenderPipelineState> compositePipe;
    id<MTLBuffer> particleBuf;
    id<MTLTexture> hdrTex[2];
    id<MTLTexture> recordTex;
    uint32_t hdrIdx;
    uint32_t texW;
    uint32_t texH;
    double lastTime;
    float smoothFps;
    BOOL ready;
} g_vj;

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
    NSFont *hintFont = [NSFont systemFontOfSize:10.5 weight:NSFontWeightRegular];

    g_vj.audioLabel = make_hud_label(monoBold, [NSColor colorWithRed:0.25 green:0.95 blue:1.0 alpha:1.0], NSTextAlignmentLeft);
    g_vj.sceneLabel = make_hud_label(monoBold, [NSColor colorWithWhite:0.96 alpha:1.0], NSTextAlignmentCenter);
    g_vj.perfLabel  = make_hud_label(monoMed,  [NSColor colorWithWhite:0.74 alpha:1.0], NSTextAlignmentRight);
    g_vj.hintLabel  = make_hud_label(hintFont, [NSColor colorWithWhite:0.65 alpha:1.0], NSTextAlignmentCenter);
    g_vj.hintLabel.stringValue = @"Stack FX freely: [K] Kaleido · [X] Mirror · [T] Tile · [W] Warp · [N] Edge · [V] Strobe · [Z] Clear FX · [H] Hide HUD";

    NSStackView *topRow = [NSStackView stackViewWithViews:@[g_vj.audioLabel, g_vj.sceneLabel, g_vj.perfLabel]];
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

    NSStackView *col = [NSStackView stackViewWithViews:@[topRow, sceneRow, btnRow, g_vj.hintLabel]];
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

    static const char *kScenes[12] = {
        "1 TUNNEL", "2 FRACTAL", "3 LATTICE", "4 VORTEX",
        "5 JELLY", "6 CORAL", "7 NEBULA", "8 MYCELIA",
        "9 LASER", "10 CIRCUIT", "11 FLUX", "12 ECLIPSE"
    };
    static const char *kPalettes[8] = {
        "BLOOD NEON", "CYBER ACID", "ULTRAVIOLET", "SOLAR MELT",
        "DEEP ABYSS", "BIOLUME", "MYCELIA", "SAKURA"
    };
    static const char *kColorNames[4] = { "1-TONE", "2-TONE", "3-TONE", "RAINBOW" };
    uint32_t sa = (u->scene_morph > 0.01f && u->scene_b < 12u) ? u->scene_b : (u->scene_a < 12u ? u->scene_a : 0u);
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

    static const char *kSceneBtnNames[12] = {
        "1 Tunnel", "2 Fractal", "3 Lattice", "4 Vortex",
        "5 Jelly", "6 Coral", "7 Nebula", "8 Mycelia",
        "9 Laser", "- Circuit", "= Flux", "\\ Eclipse"
    };
    set_btn_style(g_vj.autoBtn, @"[0] Auto", u->auto_vj ? greenCol : dimCol);
    for (uint32_t i = 0; i < 12u; i++) {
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

    float bpm = (float)u->bpm_x10 * 0.1f;
    if (vj_rec_is_active()) {
        int sec = (int)vj_rec_elapsed_sec();
        int mm = sec / 60;
        int ss = sec % 60;
        g_vj.perfLabel.textColor = [NSColor colorWithRed:1.0 green:0.28 blue:0.32 alpha:1.0];
        g_vj.perfLabel.stringValue = [NSString stringWithFormat:@"\u25CF REC %02d:%02d · %.0f FPS · %.0f\u00D7%.0f",
                                      mm, ss, u->fps, u->width, u->height];
        set_btn_style(g_vj.recButton, @"[R] Stop Rec", [NSColor colorWithRed:1.0 green:0.32 blue:0.35 alpha:1.0]);
    } else if (now < g_vj.savedToastUntil && g_vj.savedClipName[0] != '\0') {
        g_vj.perfLabel.textColor = [NSColor colorWithRed:0.30 green:0.96 blue:0.58 alpha:1.0];
        g_vj.perfLabel.stringValue = [NSString stringWithFormat:@"\u2713 SAVED %s", g_vj.savedClipName];
        set_btn_style(g_vj.recButton, @"[R] Rec", dimCol);
    } else {
        g_vj.perfLabel.textColor = [NSColor colorWithWhite:0.74 alpha:1.0];
        if (g_vj.padConnected) {
            g_vj.perfLabel.stringValue = [NSString stringWithFormat:@"PAD · %.0f FPS · %.0f\u00D7%.0f · %.0f BPM · %.1f\u00D7",
                                          u->fps, u->width, u->height, bpm, u->intensity];
        } else {
            g_vj.perfLabel.stringValue = [NSString stringWithFormat:@"%.0f FPS · %.0f\u00D7%.0f · %.0f BPM · %.1f\u00D7",
                                          u->fps, u->width, u->height, bpm, u->intensity];
        }
        set_btn_style(g_vj.recButton, @"[R] Rec", dimCol);
    }
}

static void ensure_hdr_textures(uint32_t outW, uint32_t outH) {
    if (outW < 64) outW = 64;
    if (outH < 64) outH = 64;
    // Cap internal 48-step 3D raymarch resolution to <= 1536px wide (exact aspect ratio)
    // so fullscreen Retina 3420x2146 runs silky 50-60 FPS while compositing crisp at full Retina!
    uint32_t rmW = outW;
    uint32_t rmH = outH;
    if (rmW > 1536u) {
        double scale = 1536.0 / (double)rmW;
        rmW = 1536u;
        rmH = (uint32_t)((double)rmH * scale);
        if (rmH < 64) rmH = 64;
    }
    if (g_vj.texW == outW && g_vj.texH == outH && g_vj.hdrTex[0] && g_vj.hdrTex[1] && g_vj.recordTex) {
        return;
    }
    MTLTextureDescriptor *desc = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
                                     width:rmW
                                    height:rmH
                                 mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModePrivate;
    g_vj.hdrTex[0] = [g_vj.device newTextureWithDescriptor:desc];
    g_vj.hdrTex[1] = [g_vj.device newTextureWithDescriptor:desc];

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
            fprintf(stderr, "hyperflux: Metal device unavailable\n");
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
            fprintf(stderr, "hyperflux: Metal shader compile error: %s\n",
                    err ? err.localizedDescription.UTF8String : "unknown");
            return -2;
        }

        id<MTLFunction> fnUpdate = [lib newFunctionWithName:@"update_particles"];
        g_vj.particleCompute = [g_vj.device newComputePipelineStateWithFunction:fnUpdate error:&err];
        if (!g_vj.particleCompute) return -3;

        MTLRenderPipelineDescriptor *rmDesc = [[MTLRenderPipelineDescriptor alloc] init];
        rmDesc.vertexFunction = [lib newFunctionWithName:@"fullscreen_vs"];
        rmDesc.fragmentFunction = [lib newFunctionWithName:@"raymarch_fs"];
        rmDesc.colorAttachments[0].pixelFormat = MTLPixelFormatRGBA16Float;
        g_vj.raymarchPipe = [g_vj.device newRenderPipelineStateWithDescriptor:rmDesc error:&err];
        if (!g_vj.raymarchPipe) return -4;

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

        MTLRenderPipelineDescriptor *cpDesc = [[MTLRenderPipelineDescriptor alloc] init];
        cpDesc.vertexFunction = [lib newFunctionWithName:@"fullscreen_vs"];
        cpDesc.fragmentFunction = [lib newFunctionWithName:@"composite_fs"];
        cpDesc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        g_vj.compositePipe = [g_vj.device newRenderPipelineStateWithDescriptor:cpDesc error:&err];
        if (!g_vj.compositePipe) return -6;

        g_vj.particleBuf = [g_vj.device newBufferWithLength:sizeof(VjParticle) * VJ_PARTICLE_COUNT
                                                    options:MTLResourceStorageModeShared];
        VjParticle *pts = (VjParticle *)g_vj.particleBuf.contents;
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
        g_vj.window.title = @"HYPERFLUX · Blood 4K Metal VJ";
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

        g_vj.layer = (CAMetalLayer *)g_vj.view.layer;
        g_vj.layer.device = g_vj.device;
        g_vj.layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
        g_vj.layer.framebufferOnly = YES;
        g_vj.layer.displaySyncEnabled = YES;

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
        g_vj.lastHudUpdate = 0.0;
        g_vj.smoothFps = 60.0f;
        g_vj.ready = YES;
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
            [NSApp sendEvent:ev];
        }
        [NSApp updateWindows];

        VjInput cur = g_vj.view.pendingInput;
        VjInput cleared;
        memset(&cleared, 0, sizeof(cleared));
        cleared.scene_key = -1;
        g_vj.view.pendingInput = cleared;

        if (g_vj.delegate.closed) {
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
        cur.pointer_x = g_vj.view.pointerX;
        cur.pointer_y = g_vj.view.pointerY;
        if (g_vj.view.pointerInside) cur.flags |= 1u;

        // Poll Bluetooth Game Controller (GameController.framework)
        float padRollRate = 0.0f;
        float padBlackout = 0.0f;
        vj_gamepad_poll(&cur, (float)dt, &padRollRate, &padBlackout, g_vj.padName, sizeof(g_vj.padName));
        g_vj.padConnected = ((cur.flags & 128u) != 0u);
        g_vj.padRollRate = padRollRate;
        g_vj.padExtraRoll += padRollRate * (float)dt;
        g_vj.padBlackout = padBlackout;

        // Handle [R] Record MP4 + System Audio toggle right on the native side
        if ((cur.flags & 2u) != 0u) {
            if (vj_rec_is_active()) {
                char saved[512] = {0};
                vj_rec_stop(saved, sizeof(saved));
                const char *base = strrchr(saved, '/');
                snprintf(g_vj.savedClipName, sizeof(g_vj.savedClipName), "%s", base ? (base + 1) : saved);
                g_vj.savedToastUntil = CACurrentMediaTime() + 4.5;
            } else {
                char outPath[512] = {0};
                vj_rec_start((__bridge void *)g_vj.device, pw, ph, outPath, sizeof(outPath));
            }
        }
        *out = cur;
        return cur.quit ? 0 : 1;
    }
}

int32_t vj_render_frame(const VjFrame *frame) {
    if (!frame || !g_vj.ready) return -1;
    @autoreleasepool {
        id<CAMetalDrawable> drawable = [g_vj.layer nextDrawable];
        if (!drawable) {
            return 0;
        }
        uint32_t w = (uint32_t)drawable.texture.width;
        uint32_t h = (uint32_t)drawable.texture.height;
        ensure_hdr_textures(w, h);

        VjFrame u = *frame;
        u.width = (float)w;
        u.height = (float)h;
        u.cam_roll += g_vj.padExtraRoll;
        if (g_vj.padBlackout > u.blackout) {
            u.blackout = g_vj.padBlackout;
        }
        update_hud_text(&u);

        uint32_t prevIdx = g_vj.hdrIdx;
        uint32_t currIdx = 1u - prevIdx;
        g_vj.hdrIdx = currIdx;

        id<MTLCommandBuffer> cb = [g_vj.queue commandBuffer];

        // PASS 1: 16,384 GPU compute particles
        {
            id<MTLComputeCommandEncoder> comp = [cb computeCommandEncoder];
            [comp setComputePipelineState:g_vj.particleCompute];
            [comp setBuffer:g_vj.particleBuf offset:0 atIndex:0];
            [comp setBytes:&u length:sizeof(VjFrame) atIndex:1];
            MTLSize grid = MTLSizeMake(VJ_PARTICLE_COUNT, 1, 1);
            NSUInteger tgSize = g_vj.particleCompute.maxTotalThreadsPerThreadgroup;
            if (tgSize > 256) tgSize = 256;
            [comp dispatchThreads:grid threadsPerThreadgroup:MTLSizeMake(tgSize, 1, 1)];
            [comp endEncoding];
        }

        // PASS 2 + 3: HDR Raymarch + Temporal Feedback + Additive 16,384 Particles
        {
            VjFrame uHdr = u;
            uHdr.width = (float)g_vj.hdrTex[currIdx].width;
            uHdr.height = (float)g_vj.hdrTex[currIdx].height;
            MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
            rp.colorAttachments[0].texture = g_vj.hdrTex[currIdx];
            rp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
            rp.colorAttachments[0].storeAction = MTLStoreActionStore;

            id<MTLRenderCommandEncoder> enc = [cb renderCommandEncoderWithDescriptor:rp];
            [enc setRenderPipelineState:g_vj.raymarchPipe];
            [enc setFragmentBytes:&uHdr length:sizeof(VjFrame) atIndex:0];
            [enc setFragmentTexture:g_vj.hdrTex[prevIdx] atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];

            [enc setRenderPipelineState:g_vj.particlePipe];
            [enc setVertexBuffer:g_vj.particleBuf offset:0 atIndex:0];
            [enc setVertexBytes:&uHdr length:sizeof(VjFrame) atIndex:1];
            [enc drawPrimitives:MTLPrimitiveTypePoint vertexStart:0 vertexCount:VJ_PARTICLE_COUNT];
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
            [enc setFragmentTexture:g_vj.hdrTex[currIdx] atIndex:0];
            [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [enc endEncoding];
        }

        // If recording is active, render clean HUD-free composite into recordTex & blit zero-copy to AVAssetWriter!
        if (vj_rec_is_active() && g_vj.recordTex) {
            VjFrame cleanU = u;
            cleanU.hud_visible = 0u;
            MTLRenderPassDescriptor *rrp = [MTLRenderPassDescriptor renderPassDescriptor];
            rrp.colorAttachments[0].texture = g_vj.recordTex;
            rrp.colorAttachments[0].loadAction = MTLLoadActionDontCare;
            rrp.colorAttachments[0].storeAction = MTLStoreActionStore;

            id<MTLRenderCommandEncoder> renc = [cb renderCommandEncoderWithDescriptor:rrp];
            [renc setRenderPipelineState:g_vj.compositePipe];
            [renc setFragmentBytes:&cleanU length:sizeof(VjFrame) atIndex:0];
            [renc setFragmentTexture:g_vj.hdrTex[currIdx] atIndex:0];
            [renc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [renc endEncoding];

            vj_rec_submit_texture((__bridge void *)cb, (__bridge void *)g_vj.recordTex);
        }

        [cb presentDrawable:drawable];
        [cb commit];
        return 0;
    }
}

void vj_close_window(void) {
    @autoreleasepool {
        vj_gamepad_stop();
        if (vj_rec_is_active()) {
            vj_rec_stop(NULL, 0);
        }
        g_vj.ready = NO;
        g_vj.hudBar = nil;
        g_vj.audioLabel = nil;
        g_vj.sceneLabel = nil;
        g_vj.perfLabel = nil;
        g_vj.hintLabel = nil;
        g_vj.autoBtn = nil;
        for (int i = 0; i < 12; i++) g_vj.sceneBtns[i] = nil;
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
        g_vj.hdrTex[0] = nil;
        g_vj.hdrTex[1] = nil;
        g_vj.recordTex = nil;
        g_vj.particleBuf = nil;
        g_vj.queue = nil;
        g_vj.device = nil;
    }
}
