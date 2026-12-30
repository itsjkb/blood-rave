// Run without a window or controller. Exercises the very same edge queue as GC.
#import "../vj_gamepad.m"
#include <assert.h>

// Exercise GameController's own notification path with a writable snapshot.
// D-pad buttons share signed axes, so drive those axes in both directions.
static void check_snapshot(void) {
    GCController *pad = [GCController controllerWithExtendedGamepad];
    pad.handlerQueue = dispatch_get_main_queue();
    watch_buttons(pad, YES);
    g_pad.started = YES;
    g_pad.active = pad;
    g_pad.justConnected = YES;
    VjInput p = {};
    vj_gamepad_poll(&p,NULL,0);
    assert(p.connected && !p.held && !p.pressed);
    GCExtendedGamepad *g = pad.extendedGamepad;
    GCControllerButtonInput *buttons[] = {
        g.buttonA, g.buttonB, g.buttonX, g.buttonY, g.leftShoulder, g.rightShoulder,
        g.leftThumbstickButton, g.rightThumbstickButton, g.dpad.left, g.dpad.right,
        g.dpad.up, g.dpad.down, g.buttonMenu, g.buttonOptions
    };
    unsigned tested = 0;
    for (unsigned i=0; i<14; ++i) {
        if (!buttons[i]) continue;
        if (i >= 8 && i < 12) {
            [g.dpad setValueForXAxis:(i==8 ? -1 : i==9) yAxis:(i==11 ? -1 : i==10)];
            [g.dpad setValueForXAxis:0 yAxis:0];
        } else {
            [buttons[i] setValue:1];
            [buttons[i] setValue:0];
        }
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
        vj_gamepad_poll(&p,NULL,0);
        assert(!p.held && p.pressed == (1u<<i) && p.released == p.pressed);
        vj_gamepad_poll(&p,NULL,0);
        assert(!p.pressed && !p.released);
        ++tested;
    }
    [g.buttonA setValue:1];
    watch_buttons(pad, NO);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];
    assert(!read_edges(&p) && !p.held);
    g_pad.started = NO;
    g_pad.active = nil;
    assert(tested >= 10);
    printf("GameController snapshot passed for %u available buttons.\n",tested);
}

int main(void) {
    @autoreleasepool {
        check_snapshot();
        VjInput out = {};
        for (uint32_t button = 1; button <= VJ_BTN_GUIDE; button <<= 1) {
            reset_edges(0);
            button_change(button, YES);
            button_change(button, YES);
            button_change(button, NO);
            assert(read_edges(&out) && out.pressed == button && out.released == button && !out.held);
            assert(!read_edges(&out) && !out.pressed && !out.released && !out.held);
            reset_edges(button);
            button_change(button, NO);
            button_change(button, YES);
            assert(read_edges(&out) && out.held == button && out.pressed == button && out.released == button);
        }
        reset_edges(0);
        for (int i=0; i<8; ++i) {
            button_change(VJ_BTN_X, YES);
            button_change(VJ_BTN_X, NO);
        }
        for (int i=0; i<8; ++i) assert(read_edges(&out) && out.pressed == VJ_BTN_X && out.released == VJ_BTN_X && !out.held);
        assert(!read_edges(&out));
        button_change(VJ_BTN_VIEW, YES);
        button_change(VJ_BTN_DPAD_UP, YES);
        button_change(VJ_BTN_VIEW, NO);
        button_change(VJ_BTN_DPAD_RIGHT, YES);
        assert(read_edges(&out) && (out.modifiers & VJ_BTN_DPAD_UP) && !(out.modifiers & VJ_BTN_DPAD_RIGHT));
        reset_edges(0);
        button_change(VJ_BTN_VIEW, YES);
        button_change(VJ_BTN_RB, YES);
        button_change(VJ_BTN_VIEW, NO);
        button_change(VJ_BTN_RB, NO);
        button_change(VJ_BTN_LB, YES);
        assert(read_edges(&out) && out.modifiers == (VJ_BTN_RB | ((VJ_BTN_LB | VJ_BTN_RB) << 16)));
        button_change(VJ_BTN_B, YES);
        reset_edges(VJ_BTN_A);
        assert(!read_edges(&out) && !out.pressed && !out.released && out.held == VJ_BTN_A);
        for (int i=0; i<100; ++i) { button_change(VJ_BTN_X, YES); button_change(VJ_BTN_X, NO); }
        while (read_edges(&out)) {}
        assert(out.held == VJ_BTN_A);
        puts("All 16 buttons, tap, re-press, burst, modifier order, reset and overflow passed.");
    }
}
