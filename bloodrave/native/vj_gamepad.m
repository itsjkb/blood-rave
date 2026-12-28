// Native macOS Bluetooth Game Controller support via GameController.framework.
// Delivers raw clamped analog axes (no native dead zone; Blood owns filtering)
// and button bitmasks (held/pressed/released/connected) into VjInput.
// Supports hot-plugging and clean disconnect/reconnect reset while Blood Rave runs.

#include "vj_abi.h"

#import <Foundation/Foundation.h>
#import <GameController/GameController.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

static struct {
    GCController *active;
    id connectObs;
    id disconnectObs;

    uint32_t prevHeld;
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

static void pick_active_controller(void) {
    NSArray<GCController *> *list = [GCController controllers];
    for (GCController *c in list) {
        if (c.extendedGamepad) {
            if (g_pad.active != c) {
                if (g_pad.active != nil) {
                    // Emit one connected=0 frame so Blood clears stale holds/axes on direct pad swap.
                    g_pad.swapPendingDisconnect = YES;
                }
                g_pad.active = c;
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
        g_pad.active = nil;
        g_pad.justConnected = NO;
        g_pad.swapPendingDisconnect = NO;
    }
}

void vj_gamepad_start(void) {
    if (g_pad.started) return;
    @autoreleasepool {
        g_pad.active = nil;
        g_pad.connectObs = nil;
        g_pad.disconnectObs = nil;
        g_pad.prevHeld = 0u;
        g_pad.justConnected = NO;
        g_pad.started = YES;

        // Allow receiving controller input even if window briefly loses focus during setup
        if (@available(macOS 11.3, *)) {
            [GCController setShouldMonitorBackgroundEvents:YES];
        }

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        g_pad.connectObs = [nc addObserverForName:GCControllerDidConnectNotification
                                           object:nil
                                            queue:nil
                                       usingBlock:^(NSNotification *note) {
            (void)note;
            pick_active_controller();
        }];
        g_pad.disconnectObs = [nc addObserverForName:GCControllerDidDisconnectNotification
                                              object:nil
                                               queue:nil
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

    if (!g_pad.started) return;

    @autoreleasepool {
        if (!g_pad.active || !g_pad.active.extendedGamepad) {
            pick_active_controller();
        }
        if (g_pad.swapPendingDisconnect) {
            g_pad.swapPendingDisconnect = NO;
            if (g_pad.prevHeld != 0u) {
                io_input->released = g_pad.prevHeld;
                g_pad.prevHeld = 0u;
            }
            return;
        }
        GCController *ctrl = g_pad.active;
        if (!ctrl || !ctrl.extendedGamepad) {
            if (g_pad.prevHeld != 0u) {
                io_input->released = g_pad.prevHeld;
                g_pad.prevHeld = 0u;
            }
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

        // Raw button bitmask (bits 0..15)
        uint32_t held = 0u;
        if (gp.buttonA.isPressed) held |= VJ_BTN_A;
        if (gp.buttonB.isPressed) held |= VJ_BTN_B;
        if (gp.buttonX.isPressed) held |= VJ_BTN_X;
        if (gp.buttonY.isPressed) held |= VJ_BTN_Y;
        if (gp.leftShoulder.isPressed) held |= VJ_BTN_LB;
        if (gp.rightShoulder.isPressed) held |= VJ_BTN_RB;
        if (gp.leftThumbstickButton && gp.leftThumbstickButton.isPressed) held |= VJ_BTN_L3;
        if (gp.rightThumbstickButton && gp.rightThumbstickButton.isPressed) held |= VJ_BTN_R3;
        if (gp.dpad.left.isPressed) held |= VJ_BTN_DPAD_LEFT;
        if (gp.dpad.right.isPressed) held |= VJ_BTN_DPAD_RIGHT;
        if (gp.dpad.up.isPressed) held |= VJ_BTN_DPAD_UP;
        if (gp.dpad.down.isPressed) held |= VJ_BTN_DPAD_DOWN;
        if (gp.buttonMenu.isPressed) held |= VJ_BTN_MENU;
        if (gp.buttonOptions && gp.buttonOptions.isPressed) held |= VJ_BTN_VIEW;

        if (@available(macOS 12.0, *)) {
            GCControllerButtonInput *shareBtn = ctrl.physicalInputProfile.buttons[GCInputButtonShare];
            if (shareBtn && shareBtn.isPressed) held |= VJ_BTN_SHARE;
        }
        if (@available(macOS 11.0, *)) {
            if (gp.buttonHome && gp.buttonHome.isPressed) held |= VJ_BTN_GUIDE;
        }

        // Reconnect neutral: adopt current held state without firing stale pressed edges.
        if (g_pad.justConnected) {
            g_pad.justConnected = NO;
            g_pad.prevHeld = held;
            io_input->held = held;
            io_input->pressed = 0u;
            io_input->released = 0u;
            return;
        }

        io_input->held = held;
        io_input->pressed = held & ~g_pad.prevHeld;
        io_input->released = g_pad.prevHeld & ~held;
        g_pad.prevHeld = held;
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
        g_pad.active = nil;
        g_pad.prevHeld = 0u;
        g_pad.justConnected = NO;
        g_pad.swapPendingDisconnect = NO;
        g_pad.started = NO;
    }
}
