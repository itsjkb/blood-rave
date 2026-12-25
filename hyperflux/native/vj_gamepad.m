// Native macOS Bluetooth Game Controller support via GameController.framework.
// Works out of the box with PlayStation DualSense / DS4, Xbox Wireless, Switch Pro, and 8BitDo.
// Supports hot-plugging while Hyperflux is running.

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

    // Previous frame button states for crisp edge-triggered actions
    BOOL prevA;
    BOOL prevB;
    BOOL prevX;
    BOOL prevY;
    BOOL prevL1;
    BOOL prevR1;
    BOOL prevDpadL;
    BOOL prevDpadR;
    BOOL prevDpadU;
    BOOL prevDpadD;
    BOOL prevR3;
    BOOL prevMenu;
    BOOL prevR2Fire;
    BOOL started;
} g_pad;

static float apply_deadzone(float v, float dz) {
    float a = fabsf(v);
    if (a <= dz) return 0.0f;
    float scaled = (a - dz) / (1.0f - dz);
    return (v < 0.0f) ? -scaled : scaled;
}

static void pick_active_controller(void) {
    NSArray<GCController *> *list = [GCController controllers];
    for (GCController *c in list) {
        if (c.extendedGamepad) {
            if (g_pad.active != c) {
                g_pad.active = c;
                NSString *name = c.vendorName ? c.vendorName : @"Bluetooth Controller";
                fprintf(stderr, "hyperflux: Gamepad connected -> %s\n", name.UTF8String);
            }
            return;
        }
    }
    if (g_pad.active) {
        fprintf(stderr, "hyperflux: Gamepad disconnected\n");
        g_pad.active = nil;
    }
}

void vj_gamepad_start(void) {
    if (g_pad.started) return;
    @autoreleasepool {
        memset(&g_pad, 0, sizeof(g_pad));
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
    float dt_sec,
    float *out_roll_rate,
    float *out_analog_blackout,
    char *out_name,
    uint32_t name_cap
) {
    if (out_roll_rate) *out_roll_rate = 0.0f;
    if (out_analog_blackout) *out_analog_blackout = 0.0f;
    if (out_name && name_cap > 0) out_name[0] = '\0';
    if (!io_input || !g_pad.started) return;

    @autoreleasepool {
        if (!g_pad.active || !g_pad.active.extendedGamepad) {
            pick_active_controller();
        }
        GCController *ctrl = g_pad.active;
        if (!ctrl || !ctrl.extendedGamepad) {
            return;
        }
        GCExtendedGamepad *gp = ctrl.extendedGamepad;

        io_input->flags |= 128u; // bit 7 = pad_connected
        if (out_name && name_cap > 0) {
            NSString *name = ctrl.vendorName ? ctrl.vendorName : @"Gamepad";
            snprintf(out_name, name_cap, "%s", name.UTF8String);
        }

        // --- Left Analog Stick: Smooth 3D Camera Steering ---
        float lx = apply_deadzone(gp.leftThumbstick.xAxis.value, 0.12f);
        float ly = apply_deadzone(gp.leftThumbstick.yAxis.value, 0.12f);
        if (lx != 0.0f || ly != 0.0f) {
            io_input->pointer_x = lx;
            io_input->pointer_y = -ly; // push stick up = steer up cleanly
            io_input->flags |= 1u;     // pointer_active
        }

        // --- Right Analog Stick: Y dials Intensity, X adds live Camera Roll spin ---
        float rx = apply_deadzone(gp.rightThumbstick.xAxis.value, 0.14f);
        float ry = apply_deadzone(gp.rightThumbstick.yAxis.value, 0.14f);
        if (ry != 0.0f) {
            io_input->scroll_dy += ry * dt_sec * 65.0f;
        }
        if (out_roll_rate) {
            *out_roll_rate = rx * 1.9f;
        }

        // --- Analog Triggers: L2 = Smooth Blackout Dimmer, R2 = Drop Blast Trigger ---
        float l2 = gp.leftTrigger.value;
        float r2 = gp.rightTrigger.value;
        if (out_analog_blackout) {
            *out_analog_blackout = (l2 > 0.06f) ? l2 : 0.0f;
        }
        BOOL r2Fire = (r2 > 0.72f);
        if (r2Fire && !g_pad.prevR2Fire) {
            io_input->drop_trigger = 1;
        }
        g_pad.prevR2Fire = r2Fire;

        // --- Face Buttons: A/Cross = Drop, B/Circle = Palette, X/Square = Colors, Y/Triangle = Auto-VJ ---
        BOOL btnA = gp.buttonA.isPressed;
        BOOL btnB = gp.buttonB.isPressed;
        BOOL btnX = gp.buttonX.isPressed;
        BOOL btnY = gp.buttonY.isPressed;

        if (btnA && !g_pad.prevA) io_input->drop_trigger = 1;
        if (btnB && !g_pad.prevB) io_input->palette_next = 1;
        if (btnX && !g_pad.prevX) io_input->flags |= 16u; // cycle_color_spread
        if (btnY && !g_pad.prevY) io_input->scene_key = 0; // resume Auto-VJ

        g_pad.prevA = btnA;
        g_pad.prevB = btnB;
        g_pad.prevX = btnX;
        g_pad.prevY = btnY;

        // --- Shoulders L1 / R1: Previous / Next 3D Scene (1..8) ---
        BOOL l1 = gp.leftShoulder.isPressed;
        BOOL r1 = gp.rightShoulder.isPressed;
        if (l1 && !g_pad.prevL1) io_input->flags |= 32u; // prev_scene
        if (r1 && !g_pad.prevR1) io_input->flags |= 64u; // next_scene
        g_pad.prevL1 = l1;
        g_pad.prevR1 = r1;

        // --- D-Pad: Left = Mirror, Right = Kaleido, Up = Tile Grid, Down = Warp FX ---
        BOOL dL = gp.dpad.left.isPressed;
        BOOL dR = gp.dpad.right.isPressed;
        BOOL dU = gp.dpad.up.isPressed;
        BOOL dD = gp.dpad.down.isPressed;
        if (dL && !g_pad.prevDpadL) io_input->flags |= 256u; // cycle_mirror (H-Mir/Quad)
        if (dR && !g_pad.prevDpadR) io_input->flags |= 4u;   // cycle_kaleido
        if (dU && !g_pad.prevDpadU) io_input->flags |= 512u; // cycle_tile (2x2/3x3)
        if (dD && !g_pad.prevDpadD) io_input->flags |= 8u;   // cycle_warp (Liquid/Prism/Spiral)
        g_pad.prevDpadL = dL;
        g_pad.prevDpadR = dR;
        g_pad.prevDpadU = dU;
        g_pad.prevDpadD = dD;

        // --- R3 (Right Stick Click) = Toggle Neon Edge Sharpen ---
        BOOL r3 = (gp.rightThumbstickButton && gp.rightThumbstickButton.isPressed);
        if (r3 && !g_pad.prevR3) io_input->flags |= 1024u; // toggle_edge
        g_pad.prevR3 = r3;

        // --- Menu / Options = Toggle HUD (recording is keyboard R / HUD click only) ---
        BOOL menuBtn = gp.buttonMenu.isPressed;
        if (menuBtn && !g_pad.prevMenu) io_input->toggle_hud = 1;
        g_pad.prevMenu = menuBtn;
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
        g_pad.started = NO;
    }
}
