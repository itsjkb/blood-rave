// Native macOS Bluetooth Game Controller support via GameController.framework.
// Delivers raw clamped analog axes (no native dead zone; Blood owns filtering)
// and button bitmasks (held/pressed/released/connected) into VjInput.
// Supports hot-plugging and clean disconnect/reconnect reset while Blood Rave runs.

#include "vj_abi.h"

#import <Foundation/Foundation.h>
#import <GameController/GameController.h>
#import <CoreHaptics/CoreHaptics.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static struct {
    GCController *active;
    id connectObs;
    id disconnectObs;

    uint64_t generation;
    BOOL justConnected;
    BOOL swapPendingDisconnect;
    BOOL started;
} g_pad;

static float clampf_unit(float v, float lo, float hi) {
    if (!isfinite(v)) return 0.0f;
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

// Button notifications and polling share the main queue. Each poll can
// carry both edges of a tap or a re-press. Only a duplicate edge requires
// another frame. Saturating the bounded queue still preserves final state.
typedef struct { uint32_t pressed, released, held, modifiers; } ButtonEdges;
static struct {
    ButtonEdges batch[16];
    uint32_t held, count;
} edges;

static void reset_edges(uint32_t held) {
    memset(&edges, 0, sizeof(edges));
    edges.held = held;
}

static void button_change(uint32_t bit, BOOL down) {
    if (!!(edges.held & bit) == !!down) return;
    if (!edges.count) edges.count = 1;
    ButtonEdges *b = &edges.batch[edges.count - 1];
    if (((down ? b->pressed : b->released) & bit) && edges.count < 16) {
        b = &edges.batch[edges.count++];
        *b = (ButtonEdges){};
    }
    if (down && (bit & (VJ_BTN_LB | VJ_BTN_RB))) {
        b->modifiers |= bit << 16;
        if (edges.held & VJ_BTN_VIEW) b->modifiers |= bit;
    }
    if (down && (bit & 0x0f00u)) {
        b->modifiers |= bit << 8;
        if (edges.held & VJ_BTN_VIEW) b->modifiers |= bit;
        if (edges.held & VJ_BTN_MENU) b->modifiers |= bit << 4;
    }
    if (down) { b->pressed |= bit; edges.held |= bit; }
    else { b->released |= bit; edges.held &= ~bit; }
    b->held = edges.held;
}

static BOOL read_edges(VjInput *p) {
    BOOL any = edges.count > 0;
    ButtonEdges b = any ? edges.batch[0] : (ButtonEdges){.held = edges.held};
    p->pressed = b.pressed;
    p->released = b.released;
    p->held = b.held;
    p->modifiers = b.modifiers;
    if (any) {
        --edges.count;
        memmove(edges.batch, edges.batch + 1, edges.count * sizeof(b));
        edges.batch[edges.count] = (ButtonEdges){};
    }
    return any;
}

// Prefer the controller's own engine. No actuator means no substitute
// vibration on the Mac. Startup is asynchronous and never gates a frame.
static CHHapticEngine *motor;
static BOOL ready;
static NSTimeInterval lastPulse;
static void start_motor(void) {
    __weak CHHapticEngine *engine = motor;
    ready = NO;
    [motor startWithCompletionHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (motor && motor == engine) ready = !error;
        });
    }];
}

static void set_motor(GCController *controller) {
    CHHapticEngine *old = motor;
    motor = nil;
    ready = NO;
    lastPulse = 0;
    [old stopWithCompletionHandler:nil];
    motor = [controller.haptics createEngineWithLocality:GCHapticsLocalityDefault];
    if (!motor) return;
    motor.playsHapticsOnly = YES;
    __weak CHHapticEngine *engine = motor;
    motor.resetHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            if (motor && motor == engine) start_motor();
        });
    };
    motor.stoppedHandler = ^(CHHapticEngineStoppedReason reason) {
        (void)reason;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (motor == engine) ready = NO;
        });
    };
    start_motor();
}

void vj_gamepad_feedback(uint32_t strikes, int enabled) {
    if (!enabled || !(strikes & 15u) || !motor) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now - lastPulse < 0.060) return;
    lastPulse = now;
    if (!ready) { start_motor(); return; }
    unsigned i = __builtin_ctz(strikes & 15u);
    const float power[] = {.60f,.42f,.32f,.25f}, edge[] = {.22f,.64f,.93f,.40f};
    NSArray *params = @[
        [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:power[i]],
        [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness value:edge[i]]
    ];
    CHHapticEvent *pulse = [[CHHapticEvent alloc] initWithEventType:CHHapticEventTypeHapticContinuous
                                                       parameters:params relativeTime:0 duration:i ? .031 : .048];
    NSError *err = nil;
    CHHapticPattern *pattern = [[CHHapticPattern alloc] initWithEvents:@[pulse] parameters:@[] error:&err];
    if (!pattern) return;
    id<CHHapticPatternPlayer> player = [motor createPlayerWithPattern:pattern error:&err];
    if (player && ![player startAtTime:CHHapticTimeImmediate error:&err]) ready = NO;
}

static void watch_buttons(GCController *c, BOOL enable) {
    GCExtendedGamepad *g = c.extendedGamepad;
    if (!g) return;
    set_motor(enable ? c : nil);
    GCControllerButtonInput *buttons[] = {
        g.buttonA, g.buttonB, g.buttonX, g.buttonY, g.leftShoulder, g.rightShoulder,
        g.leftThumbstickButton, g.rightThumbstickButton, g.dpad.left, g.dpad.right,
        g.dpad.up, g.dpad.down, g.buttonMenu, g.buttonOptions,
        c.physicalInputProfile.buttons[GCInputButtonShare], g.buttonHome
    };
    uint64_t generation = ++g_pad.generation;
    uint32_t held = 0;
    for (unsigned i = 0; i < 16; ++i) {
        GCControllerButtonInput *button = buttons[i];
        if (!button) continue;
        uint32_t bit = 1u << i;
        if (!enable) { button.pressedChangedHandler = nil; continue; }
        if (button.isPressed) held |= bit;
        button.pressedChangedHandler = ^(GCControllerButtonInput *sender, float value, BOOL down) {
            (void)sender; (void)value;
            if (generation == g_pad.generation) button_change(bit, down);
        };
    }
    reset_edges(held);
}

static void pick_active_controller(void) {
    NSArray<GCController *> *list = [GCController controllers];
    for (GCController *c in list) {
        if (c.extendedGamepad) {
            if (g_pad.active != c) {
                if (g_pad.active != nil) {
                    // Emit one connected=0 frame so Blood clears stale holds/axes on direct pad swap.
                    g_pad.swapPendingDisconnect = YES;
                }
                watch_buttons(g_pad.active, NO);
                g_pad.active = c;
                c.handlerQueue = dispatch_get_main_queue();
                watch_buttons(c, YES);
                g_pad.justConnected = YES;
                NSString *name = c.vendorName ? c.vendorName : @"Bluetooth Controller";
                BOOL hasShare = NO;
                if (@available(macOS 12.0, *)) {
                    hasShare = (c.physicalInputProfile.buttons[GCInputButtonShare] != nil);
                }
                BOOL hasHome = NO;
                if (@available(macOS 11.0, *)) {
                    hasHome = (c.extendedGamepad.buttonHome != nil);
                }
                fprintf(stderr, "bloodrave: Gamepad connected -> %s (share=%d home=%d)\n",
                        name.UTF8String, hasShare ? 1 : 0, hasHome ? 1 : 0);
            }
            return;
        }
    }
    if (g_pad.active) {
        fprintf(stderr, "bloodrave: Gamepad disconnected\n");
        watch_buttons(g_pad.active, NO);
        g_pad.active = nil;
        g_pad.justConnected = NO;
        g_pad.swapPendingDisconnect = YES;
    }
}

void vj_gamepad_start(void) {
    if (g_pad.started) return;
    @autoreleasepool {
        watch_buttons(g_pad.active, NO);
        g_pad.active = nil;
        g_pad.connectObs = nil;
        g_pad.disconnectObs = nil;
        reset_edges(0);
        g_pad.justConnected = NO;
        g_pad.started = YES;

        // Allow receiving controller input even if window briefly loses focus during setup
        if (@available(macOS 11.3, *)) {
            [GCController setShouldMonitorBackgroundEvents:YES];
        }

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        g_pad.connectObs = [nc addObserverForName:GCControllerDidConnectNotification
                                           object:nil
                                            queue:NSOperationQueue.mainQueue
                                       usingBlock:^(NSNotification *note) {
            (void)note;
            pick_active_controller();
        }];
        g_pad.disconnectObs = [nc addObserverForName:GCControllerDidDisconnectNotification
                                              object:nil
                                               queue:NSOperationQueue.mainQueue
                                          usingBlock:^(NSNotification *note) {
            (void)note;
            pick_active_controller();
        }];

        [GCController startWirelessControllerDiscoveryWithCompletionHandler:nil];
        pick_active_controller();
    }
}

void vj_gamepad_poll(
    VjInput *io_input,
    char *out_name,
    uint32_t name_cap
) {
    if (out_name && name_cap > 0) out_name[0] = '\0';
    if (!io_input) return;

    io_input->lx = 0.0f;
    io_input->ly = 0.0f;
    io_input->rx = 0.0f;
    io_input->ry = 0.0f;
    io_input->lt = 0.0f;
    io_input->rt = 0.0f;
    io_input->held = 0u;
    io_input->pressed = 0u;
    io_input->released = 0u;
    io_input->connected = 0u;
    io_input->modifiers = 0u;

    if (!g_pad.started) return;

    @autoreleasepool {
        if (!g_pad.active || !g_pad.active.extendedGamepad) {
            pick_active_controller();
        }
        if (g_pad.swapPendingDisconnect) {
            g_pad.swapPendingDisconnect = NO;
            return;
        }
        GCController *ctrl = g_pad.active;
        if (!ctrl || !ctrl.extendedGamepad) {
            return;
        }
        GCExtendedGamepad *gp = ctrl.extendedGamepad;

        io_input->connected = 1u;
        if (out_name && name_cap > 0) {
            NSString *name = ctrl.vendorName ? ctrl.vendorName : @"Gamepad";
            snprintf(out_name, name_cap, "%s", name.UTF8String);
        }

        // Raw clamped sticks [-1, 1], +X right, +Y up (Blood owns the 15% radial dead zone)
        io_input->lx = clampf_unit(gp.leftThumbstick.xAxis.value, -1.0f, 1.0f);
        io_input->ly = clampf_unit(gp.leftThumbstick.yAxis.value, -1.0f, 1.0f);
        io_input->rx = clampf_unit(gp.rightThumbstick.xAxis.value, -1.0f, 1.0f);
        io_input->ry = clampf_unit(gp.rightThumbstick.yAxis.value, -1.0f, 1.0f);

        // Raw clamped triggers [0, 1] (Blood owns trigger dead zone / filtering)
        io_input->lt = clampf_unit(gp.leftTrigger.value, 0.0f, 1.0f);
        io_input->rt = clampf_unit(gp.rightTrigger.value, 0.0f, 1.0f);

        if (g_pad.justConnected) {
            g_pad.justConnected = NO;
            // First snapshot is always neutral for actions, including held keys.
            reset_edges(edges.held);
        }
        if (io_input->flags & VJ_DROP_CANCEL) reset_edges(edges.held);
        read_edges(io_input);
    }
}

void vj_gamepad_stop(void) {
    if (!g_pad.started) return;
    @autoreleasepool {
        [GCController stopWirelessControllerDiscovery];
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        if (g_pad.connectObs) [nc removeObserver:g_pad.connectObs];
        if (g_pad.disconnectObs) [nc removeObserver:g_pad.disconnectObs];
        g_pad.connectObs = nil;
        g_pad.disconnectObs = nil;
        watch_buttons(g_pad.active, NO);
        g_pad.active = nil;
        reset_edges(0);
        g_pad.justConnected = NO;
        g_pad.swapPendingDisconnect = NO;
        g_pad.started = NO;
    }
}
