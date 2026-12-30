// AppKit event routing and layout without taking focus or opening a window.
// Build from native. See VALIDATION.md for the framework list.
#import "../vj_metal.m"
#include <assert.h>

static NSEvent *key(unsigned short code, NSString *s, BOOL repeat) {
    return [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0
                         timestamp:0 windowNumber:0 context:nil characters:s charactersIgnoringModifiers:s
                         isARepeat:repeat keyCode:code];
}

static void checkRouting(VjMetalView *stage) {
    for (NSString *s in @[@"d", @"s", @"a"]) {
        NSEvent *e = key(0, s, NO);
        uint32_t mask = [s isEqualToString:@"d"] ? VJ_BTN_B : [s isEqualToString:@"s"] ? VJ_BTN_X : VJ_BTN_Y;
        [stage keyDown:e];
        assert([stage takePendingInput].key_faces == (mask | mask << 4));
        [stage keyDown:key(0, s, YES)];
        assert([stage takePendingInput].key_faces == mask << 4);
        [stage keyUp:e];
        assert([stage takePendingInput].key_faces == 0);
        [stage keyDown:e];
        [stage keyUp:e];
        assert([stage takePendingInput].key_faces == mask);
        [stage keyDown:e];
        [stage cancelDrop];
        assert([stage takePendingInput].key_faces == 0);
    }
    [stage keyDown:key(31, @"o", NO)];
    assert([stage takePendingInput].flags == VJ_SETTINGS);
    [stage keyDown:key(5, @"g", NO)];
    assert([stage takePendingInput].flags == VJ_LEARN);
    [stage keyDown:key(38, @"j", NO)];
    assert([stage takePendingInput].flags == VJ_ASSIST);
    stage.learning = YES;
    [stage keyDown:key(123, @"←", NO)];
    [stage keyDown:key(124, @"→", NO)];
    assert([stage takePendingInput].flags == (VJ_NEXT | VJ_PREVIOUS));
    for (int i=0;i<60;i++) {
        [stage keyDown:key(124, @"→", YES)];
        [stage keyDown:key(125, @"↓", YES)];
        [stage keyDown:key(36, @"\r", YES)];
        assert(![stage takePendingInput].flags);
    }
    [stage keyDown:key(33, @"[", NO)];
    [stage keyDown:key(30, @"]", NO)];
    assert([stage takePendingInput].flags == (32u | 64u));
    [stage keyDown:key(53, @"\033", NO)];
    VjInput leave = [stage takePendingInput];
    assert(!leave.quit && leave.flags == VJ_LEAVE);
    stage.learning = NO;
    [stage keyDown:key(53, @"\033", YES)];
    assert(![stage takePendingInput].quit);
    [stage keyDown:key(53, @"\033", NO)];
    assert([stage takePendingInput].quit);
}

// Optional PNG gallery for TV-safe inset and legibility review.
static void render(NSView *view, NSString *name) {
    NSString *dest = NSProcessInfo.processInfo.environment[@"VJ_CUE_GALLERY"];
    if (!dest) return;
    NSSize size = view.superview.frame.size;
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:size.width pixelsHigh:size.height bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
        isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:32];
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    CGContextRef cg = context.CGContext;
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:YES];
    NSRect r = view.frame;
    CGContextTranslateCTM(cg, r.origin.x, NSMaxY(r));
    CGContextScaleCTM(cg, r.size.width / view.bounds.size.width, -r.size.height / view.bounds.size.height);
    [view drawRect:view.bounds];
    [NSGraphicsContext restoreGraphicsState];
    NSString *file = [NSString stringWithFormat:@"%@-%d.png",name,(int)size.height];
    NSData *data = [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    assert([data writeToFile:[dest stringByAppendingPathComponent:file] atomically:YES]);
}

static void checkFeedback(VjGuidanceView *view) {
    // Assert the status row can fit real labels before text scaling, even
    // at 1080p. The next instruction and navigation live on separate rows.
    NSDictionary *font = @{NSFontAttributeName:[NSFont systemFontOfSize:34 weight:NSFontWeightBold]};
    VjCue c = {.lesson=2,.pad=1,.strength=1,.confirmed=1,.marks=4};
    for (unsigned code=1;code<=VJ_FIRST_TAP;code++) {
        c.confirmed = code;
        for (unsigned pad=0;pad<2;pad++) {
            c.pad = pad;
            NSString *s = practiceResponse(c);
            assert(s.length && [s sizeWithAttributes:font].width <= 630);
        }
    }
    c.confirmed = 1;
    assert([practiceResponse(c) containsString:@"Tap"]);
    assert([heldControls(c) containsString:@"A"]);
    vj_present_cue(&c);
    render(view,@"tap-into-charge");
    c = (VjCue){.lesson=8,.pad=1,.strength=1,.confirmed=VJ_TRY_RT,.marks=4|16|VJ_CHARGE_READY,.progress=.64};
    vj_present_cue(&c);
    assert([heldControls(c) isEqualToString:@"A + RT held"]);
    render(view,@"retry-overdrive");
    for (unsigned mode=2;mode<=3;mode++) {
        c = (VjCue){.mode=mode,.pad=mode==3,.strength=1,.action=4,.period=.5,.confirmed=VJ_HEARD_TAP};
        for (int sign=-1;sign<=1;sign++) {
            c.marks = sign < 0 ? VJ_CUE_EARLY : sign > 0 ? VJ_CUE_LATE : 0;
            c.progress = sign*.12;
            CGFloat x = inputX(c,326,170);
            assert(sign == 0 ? x == 326 : sign < 0 ? x < 326 : x > 326);
            NSString *s = assistResponse(c);
            assert([s containsString:sign < 0 ? @"Early" : sign > 0 ? @"Late" : @"on beat"]);
            vj_present_cue(&c);
            assert(![view commandAt:NSMakePoint(x,205)]);
            render(view,[NSString stringWithFormat:@"%@-tap-%d",cueMode(mode),sign+1]);
        }
        for (unsigned code=VJ_HEARD_TAP;code<=VJ_LET_GO;code++) {
            c.confirmed = code;
            NSString *s = assistResponse(c);
            assert(s.length && [s sizeWithAttributes:font].width <= 726);
        }
    }
    c = (VjCue){.mode=3,.strength=1,.action=3,.pad=1,.duration=4,.trigger=1,
                .period=.5,.beats=-3.45,.marks=4|16|VJ_FOLLOW_BAR};
    assert([assistResponse(c) containsString:@"RT"]);
    vj_present_cue(&c);
    render(view,@"hold-with-RT");
    c.action = 4;
    c.duration = c.trigger = 0;
    c.marks = 0;
    c.confirmed = VJ_NEED_RT;
    assert([assistResponse(c) containsString:@"RT"] && ![assistResponse(c) containsString:@"on beat"]);
    vj_present_cue(&c);
    render(view,@"missing-RT");
    for (int i=0;i<4;i++) @autoreleasepool {
        c = (VjCue){.mode=2,.pad=1,.action=1,.face=1u<<i,.beats=.50,.strength=1,.period=.5};
        assert([assistPlan(c) containsString:i ? @"Press" : @"Release"]);
        c.marks = i ? c.face << 21 : 4;
        assert(assistContact(c));
        if (!i) assert([assistResponse(c) containsString:@"Release"]);
        vj_present_cue(&c);
        render(view,[NSString stringWithFormat:@"contact-%@",assistKey(c)]);
        c.pad = c.marks = 0;
        assert([assistKey(c) isEqualToString:(@[@"Space",@"D",@"S",@"A"])[i]]);
        vj_present_cue(&c);
        render(view,[NSString stringWithFormat:@"keyboard-%@",assistKey(c)]);
    }
    for (unsigned i=3;i<=9;i++) @autoreleasepool {
        if (i==4) continue;
        c = (VjCue){.mode=3,.action=i,.pad=1,.strength=1,.duration=i==3 ? 4 : 2,
                    .trigger=i<6,.period=.5,.beats=2.99,.face=i==3 ? 1 : i==5 ? 2 : 0,
                    .aim=i==3 ? .75 : .60};
        vj_present_cue(&c);
        render(view,[NSString stringWithFormat:@"plan-%u",i]);
        assert(![view commandAt:NSMakePoint(432,199)]);
        if (i>=6) continue;
        c.beats=.64-c.duration;
        c.amount=.48;
        c.marks=VJ_FOLLOW_BAR|(c.face<<25);
        c.confirmed=VJ_HEARD_HOLD;
        assert([assistResponse(c) containsString:@"Squeeze"]);
        vj_present_cue(&c);
        render(view,[NSString stringWithFormat:@"pressure-%u",i]);
        c.marks |= VJ_ON_TARGET;
        c.amount=.8;
        assert(![assistResponse(c) containsString:@"Squeeze"]);
        vj_present_cue(&c);
        render(view,[NSString stringWithFormat:@"through-%u",i]);
    }
    c = (VjCue){.mode=3,.action=3,.pad=1,.strength=1,.face=VJ_BTN_A,.aim=.75,.amount=.81,
        .period=.5,.duration=4,.trigger=1,.beats=-3.8,.marks=4|VJ_ON_TARGET|VJ_FOLLOW_BAR};
    assert([assistResponse(c) containsString:@"Release A first, then RT"]);
    assert([assistPlan(c) containsString:@"Release A first, then RT"]);
    NSRect tail = triggerLane(c,1170,105,136);
    assert(NSMinX(tail)==1065 && NSMaxX(tail)>1190 && NSMaxX(tail)<1219);
    vj_present_cue(&c);
    render(view,@"release-A-first");
    c.face=VJ_BTN_X;
    assert([assistResponse(c) containsString:@"X and RT together"]);
    assert(NSMaxX(triggerLane(c,1170,105,136))==1170);
    c = (VjCue){.mode=3,.action=4,.pad=1,.face=VJ_BTN_B,.strength=1,.confirmed=VJ_OPENING_LT};
    assert([assistResponse(c) containsString:@"LT"] && ![assistResponse(c) containsString:@"beat"]);
    c = (VjCue){.mode=3,.action=4,.pad=1,.face=VJ_BTN_B,.strength=1,.confirmed=VJ_EASE_LT};
    assert([assistResponse(c) containsString:@"60%"] && ![assistResponse(c) containsString:@"beat"]);
    vj_present_cue(&c);
    render(view,@"ease-lt");
    c.marks = 1;
    vj_present_cue(&c);
    assert(view.hidden);
}

static void checkFavoriteStorage(VjMetalView *stage) {
    VjFavorites shelf = {0};
    vj_load_favorites(&shelf);
    assert(!shelf.unreadable);
    for (unsigned i=0; i<4; i++) assert(!shelf.slots[i].world);
    VjLook k={23,4,7,3,2.2f,2,3,2,3,1};
    NSDictionary *good=lookRecord(k);
    for (NSString *field in good) {
        NSMutableDictionary *bad=[good mutableCopy];
        [bad removeObjectForKey:field];
        assert(!readLook(bad).world);
        for (id wrong in @[@"0", @YES, @(-1), @65536, @(NAN), @(INFINITY), @[], @{}]) {
            bad[field]=wrong;
            assert(!readLook(bad).world);
        }
        if (![field isEqualToString:@"energy"]) {
            bad[field]=@0.1;
            assert(!readLook(bad).world);
        }
    }
    assert(!readLook(@"invalid").world && !readLook(nil).world);
    for (unsigned i=0;i<4;i++) {
        shelf.slot=i;
        k.energy=(float[]){.40f,1.3675f,1.f,2.20f}[i];
        k.world=i==3?23:i+1;
        shelf.slots[i]=k;
        shelf.write=1;
        vj_present_favorites(&shelf);
    }
    VjFavorites loaded;
    vj_load_favorites(&loaded);
    assert(!memcmp(shelf.slots,loaded.slots,sizeof(loaded.slots)));
    for (NSString *name in @[@"world",@"version"]) {
        NSMutableDictionary *bad=[good mutableCopy];
        bad[name]=[name isEqual:@"world"]?@24:@2;
        [g_vj.preferences setObject:bad forKey:lookKey(1)];
        vj_load_favorites(&loaded);
        assert(loaded.unreadable == 2);
        assert(!loaded.slots[1].world && loaded.slots[0].world==1 && loaded.slots[3].world==23);
        assert([[g_vj.preferences objectForKey:lookKey(1)] isEqual:bad]);
    }
    shelf.write=2;
    vj_present_favorites(&shelf);
    vj_load_favorites(&loaded);
    assert(!loaded.slots[3].world && loaded.slots[2].world==3);
    for (unsigned i=0;i<4;i++) [g_vj.preferences removeObjectForKey:lookKey(i)];
    [stage favorites:nil];
    assert(vj_panel_click()==VJ_OPEN_FAVORITES && !vj_panel_click());
    assert([stage takePendingInput].flags == 0);
}

static void checkFavoritesPanel(VjGuidanceView *view, VjMetalView *stage) {
    VjCue cue={.marks=2<<14,.pad=1};
    vj_present_cue(&cue);
    [view positionAbove:nil];
    for (unsigned r=0;r<6;r++) assert([view panelActionAt:NSMakePoint(48,124+70*r)]==VJ_SETTING_ROW+r);
    VjFavorites f={.slots={{19,3,2,2,2.20f,2,3,2,3,1},{5,1,5,0,.4f},{0},{23,2,7,3,1.2f}},
                   .preview={15,4,1,3,1.45f,1,0,1,2,0}};
    cue.marks=3<<14;
    vj_present_favorites(&f);
    vj_present_cue(&cue);
    [view positionAbove:nil];
    assert(!view.hidden && stage.learning && NSContainsRect(stage.bounds,view.frame));
    assert([view hitTest:NSMakePoint(NSMidX(view.frame),NSMidY(view.frame))]==view);
    assert(![view hitTest:NSMakePoint(0,0)]);
    assert([view panelActionAt:NSMakePoint(1010,55)]==VJ_LEAVE);
    for (unsigned r=0;r<4;r++) assert([view panelActionAt:NSMakePoint(102,120+100*r)]==VJ_CHOOSE_SLOT+r);
    assert([view panelActionAt:NSMakePoint(590,557)]==VJ_EDIT_LOOK);
    render(view,@"favorites");
    for (unsigned page=1;page<=2;page++) {
        f.page=page;
        vj_present_favorites(&f);
        assert(![view panelActionAt:NSMakePoint(102,120)]);
        assert([view panelActionAt:NSMakePoint(190,557)]==VJ_CANCEL_LOOK);
        assert([view panelActionAt:NSMakePoint(590,557)]==VJ_REMOVE_LOOK);
        assert([view panelActionAt:NSMakePoint(980,557)]==VJ_CONFIRM_LOOK);
        render(view,page==1 ? @"replace" : @"remove");
    }
    f.page=1;
    f.slot=2;
    vj_present_favorites(&f);
    assert(![view panelActionAt:NSMakePoint(590,557)]);
    render(view,@"save");
    f.unreadable=4;
    f.page=0;
    vj_present_favorites(&f);
    render(view,@"unreadable");
    f.page=1;
    vj_present_favorites(&f);
    assert(![view panelActionAt:NSMakePoint(590,557)]);
    assert([view panelActionAt:NSMakePoint(980,557)]==VJ_CONFIRM_LOOK);
    render(view,@"warning");
    cue.marks|=VJ_DARK;
    vj_present_cue(&cue);
    assert(view.hidden && ![view panelActionAt:NSMakePoint(980,557)]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        VjMetalView *stage = [[VjMetalView alloc] initWithFrame:NSMakeRect(0,0,1920,1080)];
        checkRouting(stage);
        VjGuidanceView *view = [[VjGuidanceView alloc] initWithFrame:NSZeroRect];
        [stage addSubview:view];
        // An ephemeral suite keeps test dismissal out of first use.
        NSUserDefaults *prefs = [[NSUserDefaults alloc] initWithSuiteName:NSUUID.UUID.UUIDString];
        g_vj.preferences = prefs;
        g_vj.guidance = view;
        g_vj.view = stage;
        VjButtonView *buttons = [[VjButtonView alloc] initWithFrame:NSZeroRect];
        [stage addSubview:buttons];
        g_vj.buttons = buttons;
        VjControlView *control = [[VjControlView alloc] initWithFrame:NSZeroRect];
        [stage addSubview:control];
        g_vj.control = control;
        checkFavoriteStorage(stage);
        VjCue invite = {.invite = 1};
        vj_present_cue(&invite);
        assert(!view.hidden && ![prefs boolForKey:@"invited23"]);
        VjCue dismissed = {.marks = 2};
        vj_present_cue(&dismissed);
        assert(view.hidden && [prefs boolForKey:@"invited23"]);
        [prefs removeObjectForKey:@"invited23"];
        for (int scale=1;scale<=2;++scale) @autoreleasepool {
            stage.frame = NSMakeRect(0,0,1920*scale,1080*scale);
            VjCue change = {.marks=VJ_DIAMOND,.notice=9,.value=120};
            [control present:change at:1.0];
            assert(!control.hidden && ![control hitTest:NSZeroPoint] && NSContainsRect(stage.bounds,control.frame));
            render(control,@"energy");
            change.notice=1;
            change.value=14;
            [control present:change at:1.5];
            render(control,@"world");
            change.notice=0;
            [control present:change at:2.4];
            assert(!control.hidden && control.alphaValue>0 && control.alphaValue<1);
            [control present:change at:2.7];
            assert(control.hidden);
            change.notice=3;
            change.marks |= VJ_DARK;
            [control present:change at:3.0];
            assert(control.hidden);
            for (int i=1;i<=2;i++) {
                VjCue card = {.marks=(i<<14)|(2<<16)|VJ_DIAMOND|VJ_VIBRATE,.pad=1};
                vj_present_cue(&card);
                [view positionAbove:nil];
                assert(!view.hidden && buttons.hidden && stage.learning && NSContainsRect(stage.bounds, view.frame));
                render(view, i==1 ? @"controls" : @"settings");
                card.marks |= VJ_DARK;
                vj_present_cue(&card);
                assert(view.hidden);
            }
            for (int pad=0;pad<2;pad++) {
                VjCue strike = {.marks = VJ_DIAMOND | (1u<<21) | (4u<<25), .pad=pad};
                [buttons present:strike at:1.0];
                assert(!buttons.hidden && buttons.alphaValue==1 && ![buttons hitTest:NSZeroPoint]);
                assert(NSContainsRect(stage.bounds,buttons.frame));
                render(buttons,pad ? @"buttons" : @"keys");
                strike.marks &= ~(1u<<21);
                [buttons present:strike at:2.0];
                assert(!buttons.hidden);
                strike.marks = VJ_DIAMOND;
                [buttons present:strike at:2.1];
                [buttons present:strike at:2.6];
                assert(buttons.alphaValue>0 && buttons.alphaValue<1);
                [buttons present:strike at:3.0];
                assert(buttons.hidden);
                for (int i=0;i<4;++i) {
                    unsigned mask[] = {0,VJ_DIAMOND|VJ_CANCELLED,VJ_DIAMOND|VJ_DARK,VJ_DIAMOND|1u};
                    strike.marks = mask[i] | (15u<<21);
                    [buttons present:strike at:4+i];
                    assert(buttons.hidden);
                }
            }
            for (unsigned i=0;i<=10;++i) @autoreleasepool {
                VjCue c = {.lesson=i, .invite=i==0, .pad=i%2, .phase=.18f, .strength=1,
                           .marks=i==7 ? 12u : i==9 ? 36u : 0u, .progress=i==7 ? .76f : 0};
                vj_present_cue(&c);
                [view positionAbove:nil];
                assert(NSMinX(view.frame) >= 0.05 * stage.frame.size.width);
                assert(NSMinY(view.frame) >= 0.05 * stage.frame.size.height);
                assert(NSMaxY(view.frame) <= stage.frame.size.height/3);
                assert(!view.hidden && stage.learning == (i!=0));
                if (i) {
                    assert([view commandAt:NSMakePoint(90,185)] == VJ_PREVIOUS);
                    assert([view commandAt:NSMakePoint(310,185)] == VJ_NEXT);
                    assert([view commandAt:NSMakePoint(1100,185)] == VJ_LEAVE);
                }
                assert(![view commandAt:NSMakePoint(2,2)]);
                render(view,[NSString stringWithFormat:@"lesson-%02u",i]);
                c.marks |= 1;
                vj_present_cue(&c);
                assert(view.hidden && ![view commandAt:NSMakePoint(90,185)]);
            }
            for (unsigned m=1;m<=3;++m) @autoreleasepool {
                VjCue c = {.mode=m,.pad=m==3,.strength=1,.phase=.66f,.action=m,.beats=m==3 ? -1.66f : 1.34f,
                           .duration=m==3 ? 4 : 0,.trigger=m==3 ? 1 : 0};
                if (m==2) c.action = 1;
                vj_present_cue(&c);
                [view positionAbove:nil];
                assert(!view.hidden && !stage.learning && ![view commandAt:NSMakePoint(310,185)]);
                render(view,cueMode(m));
            }
            checkFavoritesPanel(view,stage);
            checkFeedback(view);
        }
        const int keys[] = {18,19,20,21,23};
        for (int i=0; i<5; ++i) {
            NSString *s = [NSString stringWithFormat:@"%d",i+1];
            [stage keyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:NSEventModifierFlagShift
                timestamp:0 windowNumber:0 context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:keys[i]]];
            VjInput next=[stage takePendingInput];
            assert(next.mood_request==(uint32_t)i+1 && next.scene_key==-1);
        }
        puts("Shift+1..5 selects each mood and leaves world unchanged");
        build_hud_overlay(stage);
        NSArray *names = @[@"Tunnel", @"Fractal", @"Lattice", @"Vortex", @"Jelly", @"Coral", @"Nebula", @"Mycelia", @"Laser", @"Circuit", @"Flux", @"Eclipse", @"Neon Corridor", @"Neon Grid", @"Neon Orbital Cave", @"Neon Tunnel", @"Disco Ball", @"Suspension", @"Ferrotide", @"Pendulum", @"Stepwell", @"Groove", @"Freefall"];
        for (int scale=1; scale<=2; ++scale) {
            stage.frame = NSMakeRect(0,0,1920*scale,1080*scale);
            NSRect boxes[VJ_WORLD_COUNT];
            for (int i=0; i<VJ_WORLD_COUNT; i++) {
                NSButton *button = g_vj.sceneBtns[i];
                assert([button.title hasSuffix:names[i]]);
                assert([NSApp sendAction:button.action to:button.target from:button]);
                assert([stage takePendingInput].scene_key == i+1);
                VjFrame f = {.hud_visible=1, .scene_a=i, .scene_b=i};
                g_vj.lastHudUpdate = 0;
                update_hud_text(&f);
                assert([g_vj.sceneLabel.stringValue.uppercaseString containsString:[names[i] uppercaseString]]);
                [stage layoutSubtreeIfNeeded];
                boxes[i] = [button convertRect:button.bounds toView:stage];
                assert(NSContainsRect(stage.bounds, boxes[i]) && !button.isHiddenOrHasHiddenAncestor);
                assert(NSWidth(boxes[i]) >= button.intrinsicContentSize.width-1.);
                for (int j=0; j<i; ++j) assert(!NSIntersectsRect(boxes[i], boxes[j]));
            }
        }
        puts("23 H buttons, targets, labels and geometry at 1080p and 4K passed");
        puts("Favorites validation, controls, confirmation, removal and 1080p/4K panel checks passed");
        puts("AppKit key routing, private invitation, click targets, 1080p/4K feedback, panels, button fade, cancellation, offsets and bounds passed");
    }
}
