// AppKit sibling of the operator panel. Only the small interactive targets
// intercept a click. All other points on the stage still play a drop.
#pragma once
#import <AppKit/AppKit.h>
#include "vj_abi.h"

static NSString *cueMode(unsigned mode) {
    return @[@"Off", @"Pulse", @"Guided", @"Conductor"][mode & 3];
}

static NSColor *ink(unsigned rgb, CGFloat alpha) {
    return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.0 green:((rgb >> 8) & 255) / 255.0
                               blue:(rgb & 255) / 255.0 alpha:alpha];
}

static void pill(NSRect r, CGFloat radius, NSColor *color) {
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius] fill];
}

static void cueText(NSString *s, NSRect r, CGFloat size, CGFloat weight, NSColor *color, BOOL center) {
    NSDictionary *attr = @{NSFontAttributeName:[NSFont systemFontOfSize:size weight:weight],
                           NSForegroundColorAttributeName:color};
    NSSize z = [s sizeWithAttributes:attr];
    if (z.width > r.size.width) {
        attr = @{NSFontAttributeName:[NSFont systemFontOfSize:floor(size * r.size.width / z.width) weight:weight],
                 NSForegroundColorAttributeName:color};
        z = [s sizeWithAttributes:attr];
    }
    [s drawAtPoint:NSMakePoint(center ? NSMidX(r) - z.width/2 : r.origin.x, NSMidY(r) - z.height/2)
     withAttributes:attr];
}

// A completed action gets its own line. The main verb always describes
// what the player can try now, even during the previous action's feedback.
static NSString *practiceResponse(VjCue c) {
    switch (c.confirmed) {
        case 1: return @"✓  Tap landed";
        case 2: return @"✓  Charged drop released";
        case 3: return @"✓  Forward hit";
        case 4: return @"✓  Halfway sweep";
        case 5: return @"✓  Two quick taps";
        case 6: return @"✓  Full impact after the rest";
        case 7: return @"✓  Reveal opened";
        case 8: return @"✓  Overdrive trails";
        case 9: return @"✓  Color Burst released";
        case VJ_FREE_RELEASE: return @"✓  Free release";
        case VJ_DEMO_REVEAL: return @"Reveal demo complete";
        case VJ_DEMO_BOOST: return @"Overdrive demo complete";
        case VJ_TRY_TAP: return @"Hold detected · Release faster";
        case VJ_TRY_HOLD: return @"Tap detected · Hold a little longer";
        case VJ_TRY_EARLIER: return @"Late · Release a little sooner";
        case VJ_TRY_LATER: return @"Early · Wait for the line";
        case VJ_TRY_PAIR: return @"Try two taps closer together";
        case VJ_TRY_REST: return @"Give the next tap four beats";
        case VJ_TRY_LT: return @"Squeeze LT past halfway";
        case VJ_TRY_OPEN: return @"Open LT as you release A";
        case VJ_TRY_RT: return @"Keep RT held through release";
        case VJ_TRY_COLOR: return c.pad ? @"Tap Y before you release A" : @"Press P before letting go";
        case VJ_TRY_BEAT: return @"Aim for the next beat";
        case VJ_TRY_HALF: return @"Try halfway between beats";
        case VJ_TRY_DEMO: return @"Press Return for the demo";
        case VJ_FIRST_TAP: return @"First tap detected";
        default: return nil;
    }
}

static NSString *heldControls(VjCue c) {
    if (c.demo > 0) return @"Demo";
    BOOL held = c.marks & 4, lt = c.marks & VJ_DIM_HELD, rt = c.marks & 16;
    if (!held && !lt && !rt) return nil;
    NSString *key = !held ? @"" : c.pad ? @"A" : @"Space";
    if (lt) key = [key stringByAppendingString:held ? @" + LT" : @"LT"];
    if (rt) key = [key stringByAppendingString:key.length ? @" + RT" : @"RT"];
    return [key stringByAppendingString:@" held"];
}

// Contact, timing and pressure are separate. A is timed on release. The
// other voices sound on contact, including presses between two polls.
static NSUInteger voiceIndex(VjCue c) {
    return c.face == VJ_BTN_Y ? 3 : c.face == VJ_BTN_X ? 2 : c.face == VJ_BTN_B ? 1 : 0;
}

static NSString *assistKey(VjCue c) {
    if (c.action >= 6) return c.action < 8 ? @"LS" : @"RS";
    return (c.pad ? @[@"A",@"B",@"X",@"Y"] : @[@"Space",@"D",@"S",@"A"])[voiceIndex(c)];
}

static BOOL assistContact(VjCue c) {
    if (c.action >= 6) return c.amount > .01;
    return (c.face & (VJ_STRIKES(c) | VJ_HELD(c))) || (!voiceIndex(c) && (c.marks & 4));
}

static NSString *assistResponse(VjCue c) {
    BOOL early = c.marks & VJ_CUE_EARLY, late = c.marks & VJ_CUE_LATE;
    BOOL following = c.marks & VJ_FOLLOW_BAR;
    CGFloat left = c.beats + c.duration;
    if (following && c.trigger > 0 && left <= c.trigger + .00001) {
        // A short bar can overlap the start confirmation. Give the next
        // physical action priority and keep the input marker visible.
        if (c.action == 5) {
            if (!(c.marks & VJ_ON_TARGET)) return @"Squeeze LT to the mark";
            return [NSString stringWithFormat:@"Let LT out as you release %@",assistKey(c)];
        }
        if (!(c.marks & VJ_ON_TARGET))
            return c.face == VJ_BTN_A ? @"Squeeze RT to 75% · Release A first" : @"Squeeze RT to the mark";
        if (c.face == VJ_BTN_A) return @"Release A first, then RT";
        return [NSString stringWithFormat:@"Release %@ and RT together",assistKey(c)];
    }
    switch (c.confirmed) {
        case VJ_NEED_RT: return c.face == VJ_BTN_A ? @"Keep RT at 75% · Release A first, then RT" : @"Keep RT at 75% until the diamond";
        case VJ_EASE_LT: return @"Ease LT to 60% · Full pull blacks out";
        case VJ_NEED_DIM: return @"Squeeze LT to the mark first";
        case VJ_OPENING_LT: return @"Let LT out now";
        case VJ_OPEN_LT: return @"Let LT out with the button";
        case VJ_NEED_HOLD: return @"Hold until the diamond reaches the line";
        case VJ_NEED_TAP: return @"For a tap, let go sooner";
        case VJ_LET_GO: return @"Release as the diamond crosses";
        case VJ_NEED_CENTER: return @"Center the stick at the diamond";
        case VJ_HEARD_TAP:
            if (voiceIndex(c)) return early ? @"Early press · Wait for the line" : late ? @"Late press · Press sooner" : @"Pressed on beat";
            return early ? @"Early tap · Wait for the line" : late ? @"Late tap · Let go sooner" : @"Tap on beat";
        case VJ_HEARD_HOLD: case VJ_HEARD_MOVE:
            return early ? @"Early start · Keep holding" : late ? @"Late start · Keep holding" : @"Hold started on beat";
        case VJ_HEARD_CENTER:
            return early ? @"Centered early · Wait for the line" : late ? @"Centered late · Let go sooner" : @"Centered on beat";
        case VJ_HEARD_RELEASE: case VJ_HEARD_BOOST: case VJ_HEARD_DIM:
            if (early) return @"Early release · Wait for the line";
            if (late) return @"Late release · Let go sooner";
            if (c.confirmed == VJ_HEARD_DIM) return @"On beat · Opened LT";
            return c.confirmed == VJ_HEARD_BOOST ? @"On beat · RT boost" : @"Released on beat";
    }
    if (following && c.action == 3 && c.face == VJ_BTN_A) return @"Add RT on the last beat · Release A first";
    if (following) return c.action >= 6 ? @"Center at the diamond" : @"Keep holding until the diamond";
    if ((c.marks & 4) && c.action == 1 && !voiceIndex(c)) return @"Pressed · Release on the line";
    return nil;
}

static NSString *assistPlan(VjCue c) {
    if (c.action == 1) return voiceIndex(c) ? @"Press on the line" : @"Quick tap · Release on the line";
    if (c.action >= 6) return @"Move on the line · Center at the diamond";
    if (c.action == 3 && c.face == VJ_BTN_A) return @"Hold 4 beats · Release A first, then RT";
    NSString *end = c.action == 3 ? @"Add RT on the last beat" :
        c.action == 5 ? (c.trigger > 1 ? @"Add LT for the last two" : @"Add LT on the last beat") :
        @"Release at the diamond";
    return [NSString stringWithFormat:@"Hold %.0f beats · %@",c.duration,end];
}

// The A overdrive samples RT at release. Show a short continuation
// beyond A's diamond, with its leading edge still on the final beat.
static NSRect triggerLane(VjCue c, CGFloat end, CGFloat unit, CGFloat y) {
    CGFloat through = c.action == 3 && c.face == VJ_BTN_A ? 0.32*unit : 0;
    return NSMakeRect(end-c.trigger*unit,y+35,c.trigger*unit+through,29);
}

static CGFloat inputX(VjCue c, CGFloat line, CGFloat unit) {
    // Preserve the sign and event time after the exercise has moved to rest.
    return line + unit*c.progress/MAX(.25f,c.period);
}

// Independent pass-through view at the TV-safe right margin. Only the
// actual struck buttons light. A held voice never disappears mid-gesture.
static const char *kMoodNames[5] = { "JUNGLE", "BEACH", "LOUNGE", "CLUB", "WAREHOUSE" };
static const char *kScenes[VJ_WORLD_COUNT] = {
    "1 TUNNEL", "2 FRACTAL", "3 LATTICE", "4 VORTEX",
    "5 JELLY", "6 CORAL", "7 NEBULA", "8 MYCELIA",
    "9 LASER", "10 CIRCUIT", "11 FLUX", "12 ECLIPSE",
    "13 NEON CORRIDOR", "14 NEON GRID", "15 NEON ORBITAL CAVE", "16 NEON TUNNEL", "17 DISCO BALL",
    "18 SUSPENSION", "19 FERROTIDE", "20 PENDULUM", "21 STEPWELL", "22 GROOVE", "23 FREEFALL"
};
static const char *kPalettes[8] = {
    "BLOOD NEON", "CYBER ACID", "ULTRAVIOLET", "SOLAR MELT",
    "DEEP ABYSS", "BIOLUME", "MYCELIA", "SAKURA"
};
static const char *kColorNames[4] = { "1-TONE", "2-TONE", "3-TONE", "RAINBOW" };

// One noninteractive local readout. Never submitted to the Metal capture pass.
@interface VjControlView : NSView {
    NSString *_title, *_detail;
    double _until;
}
- (void)present:(VjCue)c at:(double)now;
@end

@implementation VjControlView
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (void)present:(VjCue)c at:(double)now {
    if (!(c.marks & VJ_DIAMOND) || c.lesson || VJ_PANEL(c) ||
        (c.marks & (1u | VJ_DARK | VJ_CANCELLED))) {
        _until = 0;
        self.hidden = YES;
        return;
    }
    if (c.notice) {
        // See SHOW_* in tactile.blood. Values describe the requested destination,
        // including when a second tap arrives during a blend.
        unsigned n = c.value;
        switch (c.notice) {
            case 1: _title=@"WORLD"; _detail=@(kScenes[n % VJ_WORLD_COUNT]); break;
            case 2: _title=@"MOOD"; _detail=@(kMoodNames[n % 5]); break;
            case 3: _title=@"COLOR"; _detail=@(kColorNames[n % 4]); break;
            case 4: _title=@"PALETTE"; _detail=@(kPalettes[n % 8]); break;
            case 5: _title=@"MIRROR"; _detail=@[@"Off",@"Horizontal",@"Quad"][n % 3]; break;
            case 6: _title=@"KALEIDOSCOPE"; _detail=@[@"Off",@"4×",@"6×",@"8×"][n % 4]; break;
            case 7: _title=@"TILE"; _detail=@[@"Off",@"2×2",@"3×3"][n % 3]; break;
            case 8: _title=@"WARP"; _detail=@[@"Off",@"Liquid",@"Prism",@"Spiral"][n % 4]; break;
            case 9: _title=@"ENERGY"; _detail=[NSString stringWithFormat:@"%.2f×", n*.01]; break;
            case 10: _title=@"WORLD"; _detail=@"Auto-VJ"; break;
            case 11: _title=@"EFFECTS"; _detail=@"Cleared"; break;
            default: return;
        }
        _until = now + 1.15;
        self.needsDisplay = YES;
    }
    self.hidden = now >= _until;
    if (self.hidden) return;
    NSSize z = self.superview.bounds.size;
    CGFloat k = MIN(z.width / 1920, z.height / 1080);
    NSRect frame = NSMakeRect(round(z.width*.054),round(z.height*.81),440*k,106*k);
    if (!NSEqualRects(self.frame,frame)) {
        self.frame = frame;
        self.bounds = NSMakeRect(0,0,440,106);
    }
    self.alphaValue = MIN(1.,(_until-now)/.35);
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    pill(self.bounds,20,ink(0x070b14,.9));
    cueText(_title,NSMakeRect(22,10,396,35),22,NSFontWeightSemibold,ink(0x63ffcd,1),NO);
    cueText(_detail,NSMakeRect(22,43,396,54),40,NSFontWeightBold,ink(0xffffff,1),NO);
}
@end

@interface VjButtonView : NSView {
    double _hit[4], _last;
    uint32_t _held;
    BOOL _pad;
}
- (void)present:(VjCue)c at:(double)now;
@end

@implementation VjButtonView
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (void)present:(VjCue)c at:(double)now {
    uint32_t strikes = VJ_STRIKES(c);
    if ((c.marks & (1u | VJ_CANCELLED | VJ_DARK)) || !(c.marks & VJ_DIAMOND) || VJ_PANEL(c)) {
        _last = 0;
        _held = 0;
        memset(_hit,0,sizeof(_hit));
        self.hidden = YES;
        return;
    }
    uint32_t down = VJ_HELD(c);
    if (strikes || down || _held) _last = now;
    if (strikes) _pad = c.pad != 0;
    for (int i=0;i<4;i++) if ((strikes | down | _held) & (1u << i)) _hit[i] = now;
    _held = down;
    self.hidden = !_last || now - _last > .75;
    if (self.hidden) return;
    NSSize z = self.superview.bounds.size;
    CGFloat k = MIN(z.width / 1920, z.height / 1080);
    NSRect target = NSMakeRect(round(z.width*.946-198*k),round(z.height*.765-100*k),198*k,198*k);
    if (!NSEqualRects(self.frame,target)) {
        self.frame = target;
        self.bounds = NSMakeRect(0,0,198,198);
    }
    CGFloat fade = MIN(1.0,(.75-(now-_last))/.45);
    self.alphaValue = fade*fade*(3.0-2.0*fade);
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    const NSPoint pos[4] = {{99,159},{159,99},{39,99},{99,39}};
    const unsigned colors[] = {0x87ff9f,0xff796e,0x69caff,0xffd86b};
    NSArray *keys = _pad ? @[@"A",@"B",@"X",@"Y"] : @[@"Space",@"D",@"S",@"A"];
    for (int i=0;i<4;i++) {
        BOOL lit = _hit[i] && (_last - _hit[i] < .18 || (_held & (1u << i)));
        CGFloat r = lit ? 34 : 29;
        NSPoint p = pos[i];
        NSRect face = NSMakeRect(p.x-r,p.y-r,2*r,2*r);
        pill(NSInsetRect(face,-3,-3),r+3,ink(0x090c18,.90));
        pill(face,r,ink(colors[i],lit ? 1 : .21));
        cueText(keys[i], NSInsetRect(face,4,0), 31, NSFontWeightBold, ink(lit ? 0x091123 : 0xffffff,1), YES);
    }
}
@end

// Local, static palette keys identify a look without rendering a second
// scene. These are labels, independent of the live spectrum and lighting.
static void lookSwatch(VjLook k, NSRect rect) {
    static const unsigned colors[8][3] = {
        {0xb21633,0xff2952,0xff772a}, {0x007e8c,0x04e5fb,0xacff38},
        {0x5534bb,0x973aff,0xff49bc}, {0xbf5013,0xff9713,0xffec55},
        {0x2244a4,0x348fff,0x72edf9}, {0x037969,0x27dbb0,0xb7fff6},
        {0x197638,0x3ad95e,0xffdc38}, {0x982571,0xff5095,0xffb791}
    };
    static const unsigned spectrum[7]={0xff4057,0xff983e,0xffeb48,0x5ded83,0x44eaff,0x7873ff,0xf545f4};
    unsigned count = k.spread == 3 ? 7 : k.spread+1;
    CGFloat step = (rect.size.width+4)/count;
    for (unsigned i=0;i<count;i++) {
        unsigned channel = count==1 ? 1 : count==2 ? i*2 : i;
        unsigned color = count==7 ? spectrum[i] : colors[k.palette][channel];
        pill(NSMakeRect(rect.origin.x+step*i,rect.origin.y,step-4,rect.size.height),5,ink(color,1));
    }
}

static NSString *lookWorld(VjLook k) {
    NSString *label = @(kScenes[k.world-1]);
    return [[label substringFromIndex:[label rangeOfString:@" "].location+1] capitalizedString];
}
static NSString *lookEnergy(VjLook k) {
    return [NSString stringWithFormat:@"%.2f×",k.energy];
}
static void drawLookCard(VjLook k, NSString *heading, CGFloat x, NSColor *key, BOOL unreadable) {
    NSColor *paper=ink(0xf3f7ff,1), *muted=ink(0xb9c7db,1);
    pill(NSMakeRect(x,108,571,385),22,ink(0x1b253b,.90));
    x+=26;
    cueText(heading,NSMakeRect(x,121,516,42),25,NSFontWeightBold,key,NO);
    if (!k.world) {
        if (unreadable) {
            cueText(@"Unreadable look",NSMakeRect(x,172,520,77),43,NSFontWeightSemibold,paper,NO);
            cueText(@"Damaged or from a newer version.",NSMakeRect(x,255,520,52),28,NSFontWeightMedium,muted,NO);
            cueText(@"Replace will overwrite",NSMakeRect(x,342,520,46),33,NSFontWeightSemibold,key,NO);
            cueText(@"the stored look.",NSMakeRect(x,388,520,46),33,NSFontWeightSemibold,key,NO);
            return;
        }
        cueText(@"Empty slot",NSMakeRect(x,187,520,96),43,NSFontWeightSemibold,paper,NO);
        cueText(@"Save the look on the right.",NSMakeRect(x,278,520,64),30,NSFontWeightMedium,muted,NO);
        return;
    }
    cueText(lookWorld(k),NSMakeRect(x,162,391,60),42,NSFontWeightBold,paper,NO);
    cueText(lookEnergy(k),NSMakeRect(x+400,162,116,60),34,NSFontWeightBold,key,YES);
    lookSwatch(k,NSMakeRect(x,229,516,12));
    cueText([NSString stringWithFormat:@"%s   ·   %s",kMoodNames[k.mood],kPalettes[k.palette]],
            NSMakeRect(x,251,516,45),28,NSFontWeightSemibold,paper,NO);
    NSString *mirror = @[@"Off",@"Horizontal",@"Quad"][k.mirror];
    NSString *kaleido = @[@"Off",@"4×",@"6×",@"8×"][k.kaleido];
    NSString *tile = @[@"Off",@"2×2",@"3×3"][k.tile];
    NSString *warp = @[@"Off",@"Liquid",@"Prism",@"Spiral"][k.warp];
    NSArray *lines = @[[NSString stringWithFormat:@"%s   ·   Edges %@",kColorNames[k.spread],k.edge ? @"on":@"off"],
        [NSString stringWithFormat:@"Mirror %@   ·   Tile %@",mirror,tile],
        [NSString stringWithFormat:@"Kaleido %@   ·   Warp %@",kaleido,warp]];
    for (unsigned i=0;i<3;i++) cueText(lines[i],NSMakeRect(x,300+55*i,519,49),29,NSFontWeightMedium,muted,NO);
}

static NSRect settingRect(unsigned row) { return NSMakeRect(36,108+70*row,1168,63); }
static NSRect slotRect(unsigned i) { return NSMakeRect(36,103+i*100,1168,92); }
static NSRect lookActionRect(unsigned i) { return NSMakeRect(36+394*i,519,380,72); }
static NSRect panelCloseRect(void) { return NSMakeRect(945,30,257,66); }
static bool showRemoval(VjFavorites f) { return f.page && f.slots[f.slot].world; }

static void drawLooks(VjFavorites f, BOOL pad, BOOL waiting) {
    NSColor *mint=ink(0x63ffcd,1), *paper=ink(0xf1f5ff,1), *muted=ink(0xb9c7db,1);
    NSColor *night=ink(0x0b1122,1), *coral=ink(0xff978f,1), *slate=ink(0x1b253c,.94);
    BOOL editing=f.page!=0, removing=f.page==2;
    VjLook k=f.slots[f.slot];
    BOOL unreadable = (f.unreadable & (1u << f.slot)) != 0;
    NSString *title = editing ? [NSString stringWithFormat:@"%@ favorite %u?",
        removing ? @"Remove" : (k.world || unreadable) ? @"Replace" : @"Save",f.slot+1] : @"Favorites";
    cueText(title,NSMakeRect(50,23,650,72),48,NSFontWeightBold,paper,NO);
    if (!editing && f.result) {
        NSString *result = [NSString stringWithFormat:@"Slot %u %@",f.slot+1,f.result==1 ? @"saved" : @"removed"];
        cueText(result,NSMakeRect(377,29,520,66),32,NSFontWeightSemibold,mint,NO);
    }
    cueText(pad ? @"Menu   Close" : @"Esc   Close",panelCloseRect(),30,NSFontWeightMedium,muted,YES);
    NSString *primary, *alternate;
    if (editing) {
        drawLookCard(k,removing ? @"TO REMOVE" : @"SAVED",36,(removing || unreadable) ? coral : muted,unreadable);
        drawLookCard(f.preview,removing ? @"NOT SAVED" : @"TO SAVE",633,removing ? muted : mint,NO);
        alternate = !k.world ? nil : removing ? @"↑ ↓   Replace instead" : @"↑ ↓   Remove…";
        primary = removing ? @"→   Remove" : (k.world || unreadable) ? @"→   Replace" : @"→   Save";
    } else {
        for (unsigned i=0;i<4;i++) {
            VjLook v=f.slots[i];
            NSRect row=slotRect(i);
            CGFloat y=row.origin.y;
            BOOL selected=f.slot==i;
            if (selected) pill(row,19,mint);
            pill(NSInsetRect(row,3,3),16,selected ? ink(0x183942,1) : slate);
            NSColor *number=selected ? mint : muted;
            cueText([NSString stringWithFormat:@"%02u",i+1],NSMakeRect(46,y,88,92),33,NSFontWeightBold,number,YES);
            if (!v.world) {
                BOOL invalid=(f.unreadable & (1u << i)) != 0;
                cueText(invalid ? @"Unreadable look" : @"Empty slot",NSMakeRect(149,y,390,92),34,NSFontWeightSemibold,invalid ? coral : muted,NO);
                if (selected) cueText(invalid ? @"Preview a replacement" : @"Preview the current look",NSMakeRect(604,y,560,92),30,NSFontWeightMedium,mint,NO);
                continue;
            }
            cueText(lookWorld(v),NSMakeRect(149,y+3,377,49),35,NSFontWeightBold,paper,NO);
            cueText(@(kMoodNames[v.mood]),NSMakeRect(149,y+48,377,38),24,NSFontWeightSemibold,muted,NO);
            lookSwatch(v,NSMakeRect(535,y+25,152,42));
            cueText(@(kPalettes[v.palette]),NSMakeRect(721,y+4,289,48),28,NSFontWeightBold,paper,NO);
            cueText(@(kColorNames[v.spread]),NSMakeRect(721,y+48,289,38),24,NSFontWeightSemibold,muted,NO);
            cueText(lookEnergy(v),NSMakeRect(1007,y,166,92),37,NSFontWeightBold,number,YES);
        }
        alternate=nil;
        primary=k.world ? @"→   Recall" : @"→   Preview";
    }
    if (waiting) {
        cueText(@"Release View and Menu to choose a slot",NSMakeRect(36,519,1168,72),36,NSFontWeightSemibold,mint,YES);
        return;
    }
    NSArray *actions=@[editing ? @"←   Cancel" : @"↑ ↓   Select slot",
                       editing ? (alternate ?: @"") : k.world ? @"←   Manage" : @"←   Preview",primary];
    for (int i=0;i<3;i++) {
        if (![actions[i] length]) continue;
        NSRect rect=lookActionRect(i);
        if (i!=0 || editing) pill(rect,17,i==2 ? ((removing || (editing && unreadable)) ? coral : mint) : slate);
        cueText(actions[i],NSInsetRect(rect,13,0),31,NSFontWeightSemibold,
                i==2 ? night : i==1 && showRemoval(f) && !removing ? coral : paper,YES);
    }
}

@interface VjGuidanceView : NSView
@property(nonatomic) VjFavorites favorites;
@property(nonatomic) VjCue cue;
- (void)present:(VjCue)cue;
- (void)positionAbove:(NSView *)hud;
- (uint32_t)commandAt:(NSPoint)point;
@end

@implementation VjGuidanceView
- (BOOL)isFlipped { return YES; }

- (void)present:(VjCue)c {
    _cue = c;
    self.hidden = (c.marks & 1) || (VJ_PANEL(c) && (c.marks & VJ_DARK)) || !(VJ_PANEL(c) || c.invite > 0 || c.lesson || c.toast > 0 || (c.mode && c.strength > 0));
    if (self.hidden) return;
    self.alphaValue = VJ_PANEL(c) ? 1.0 : c.invite > 0 ? c.invite : (c.lesson || c.toast > 0 ? 1.0 : c.strength);
    self.needsDisplay = YES;
}

- (void)positionAbove:(NSView *)hud {
    if (self.hidden) return;
    NSSize size = self.superview.bounds.size;
    CGFloat scale = MIN(size.width / 1920, size.height / 1080);
    CGFloat bottom = MAX(size.height * 0.065, hud && !hud.hidden ? NSMaxY(hud.frame) + 14 : 0);
    NSRect target = NSMakeRect(round(size.width/2 - 620*scale), round(bottom), 1240*scale, 242*scale);
    CGFloat height = VJ_PANEL(_cue) ? 616 : 242;
    if (VJ_PANEL(_cue)) target = NSMakeRect(round(size.width/2-620*scale),round((size.height-height*scale)/2),1240*scale,height*scale);
    if (!NSEqualRects(self.frame, target)) {
        self.frame = target;
        self.bounds = NSMakeRect(0, 0, 1240, height);
    }
}

- (BOOL)hasDemo {
    return !_cue.pad && (_cue.lesson == 7 || _cue.lesson == 8);
}

- (uint32_t)commandAt:(NSPoint)p {
    if (self.hidden || VJ_PANEL(_cue)) return 0;
    if (_cue.invite > 0 && NSPointInRect(p, NSMakeRect(142, 136, 956, 100))) return VJ_LEARN;
    if (!_cue.lesson) return 0;
    if (NSPointInRect(p, NSMakeRect(34, 166, 202, 56))) return VJ_PREVIOUS;
    if (NSPointInRect(p, NSMakeRect(248, 166, 204, 56))) return VJ_NEXT;
    if (NSPointInRect(p, NSMakeRect(990, 166, 210, 56))) return VJ_LEAVE;
    if ((_cue.marks & 64) && _cue.lesson != 10 && NSPointInRect(p, NSMakeRect(466, 166, 360, 56)))
        return VJ_PRACTICE_SYNTH;
    if ((_cue.lesson == 10 || self.hasDemo) && NSPointInRect(p, NSMakeRect(24, 60, 1192, 86)))
        return VJ_ACCEPT;
    return 0;
}

- (uint32_t)panelActionAt:(NSPoint)p {
    if (self.hidden || !VJ_PANEL(_cue)) return 0;
    if (NSPointInRect(p,panelCloseRect())) return VJ_LEAVE;
    if (VJ_PANEL(_cue)==2) {
        for (unsigned i=0;i<6;i++) if (NSPointInRect(p,settingRect(i))) return VJ_SETTING_ROW+i;
    }
    if (VJ_PANEL(_cue)==3) {
        if (_cue.value) return 0;
        if (!_favorites.page) {
            for (unsigned i=0;i<4;i++) if (NSPointInRect(p,slotRect(i))) return VJ_CHOOSE_SLOT+i;
        } else if (NSPointInRect(p,lookActionRect(0))) return VJ_CANCEL_LOOK;
        if (NSPointInRect(p,lookActionRect(1))) {
            if (!_favorites.page) return VJ_EDIT_LOOK;
            if (showRemoval(_favorites)) return VJ_REMOVE_LOOK;
        }
        if (NSPointInRect(p,lookActionRect(2))) return VJ_CONFIRM_LOOK;
    }
    return 0;
}

- (NSView *)hitTest:(NSPoint)point {
    if (!self.hidden && VJ_PANEL(_cue) >= 2 && NSPointInRect(point,self.frame)) return self;
    if ([self panelActionAt:[self convertPoint:point fromView:self.superview]]) return self;
    return [self commandAt:[self convertPoint:point fromView:self.superview]] ? self : nil;
}
- (void)mouseDown:(NSEvent *)event {
    uint32_t action = [self panelActionAt:[self convertPoint:event.locationInWindow fromView:nil]];
    if (action) {
        VjMetalView *parent=(VjMetalView *)self.superview;
        if (action==VJ_LEAVE) [parent guideCommand:VJ_LEAVE];
        else if (event.clickCount<=1) parent.panelClick=action;
        [self.window makeFirstResponder:parent];
        return;
    }
    uint32_t flag = [self commandAt:[self convertPoint:event.locationInWindow fromView:nil]];
    if (flag) [(VjMetalView *)self.superview guideCommand:flag];
}

- (void)drawPanel {
    VjCue c = _cue;
    BOOL settings = VJ_PANEL(c) == 2;
    NSColor *paper = ink(0xf1f5ff,1), *muted = ink(0xb9c7db,1);
    NSColor *mint = ink(0x63ffcd,1), *night = ink(0x0b1122,1);
    pill(self.bounds,36,ink(0x0a0e1b,.97));
    if (VJ_PANEL(c)==3) { drawLooks(_favorites,c.pad,c.value != 0); return; }
    cueText(settings ? @"Performance settings" : @"Play the scene", NSMakeRect(52,26,860,72),49,NSFontWeightBold,paper,NO);
    cueText(c.pad ? @"Menu   Close" : @"Esc   Close", NSMakeRect(945,34,257,60),30,NSFontWeightMedium,muted,YES);
    if (settings) {
        NSArray *names = @[@"Learn the gestures",@"Performance Assist",@"Button diamond and control labels",@"Controller vibration",@"Invert once",@"Favorites"];
        NSArray *values = @[@"Start practice",cueMode(c.mode),c.marks & VJ_DIAMOND ? @"On" : @"Off",
            c.marks & VJ_VIBRATE ? @"On if supported" : @"Off",@"Play",@"Save and recall"];
        for (unsigned i=0;i<6;i++) {
            BOOL selected = VJ_ROW(c) == i;
            CGFloat y = settingRect(i).origin.y;
            pill(settingRect(i),15,selected ? mint : ink(0x1b253c,.66));
            cueText(names[i], NSMakeRect(65,y,675,63),33,NSFontWeightSemibold,selected ? night : paper,NO);
            cueText(values[i], NSMakeRect(820,y,345,63),31,NSFontWeightMedium,selected ? night : muted,YES);
        }
        cueText(c.pad ? @"Release Menu     ·     ↑ ↓   Choose     ·     A   Select" : @"↑ ↓   Choose     ·     Return   Select", NSMakeRect(36,537,1168,58),30,NSFontWeightMedium,muted,YES);
        return;
    }
    NSArray *buttons = @[@"A  /  Space",@"B  /  D",@"X  /  S",@"Y  /  A"];
    NSArray *verbs = @[@"Drop",@"Pulse",@"Scatter",@"Color"];
    const unsigned colors[] = {0x87ff9f,0xff796e,0x69caff,0xffd86b};
    for (int i=0;i<4;i++) {
        CGFloat x = 44+291*i;
        pill(NSMakeRect(x,116,276,122),22,ink(colors[i],.12));
        cueText(buttons[i],NSMakeRect(x,122,276,56),31,NSFontWeightBold,ink(colors[i],1),YES);
        cueText(verbs[i],NSMakeRect(x,174,276,54),36,NSFontWeightSemibold,paper,YES);
    }
    NSArray *labels = @[@"D-pad",@"Hold View",@"Menu + D-pad",@"LT  /  RT",@"LB  /  RB"];
    NSArray *hints = @[@"← →   World          ↑ ↓   Mood",@"← → or LB / RB   Spread      ↑ ↓   Palette",
        @"←  Mirror     →  Kaleido     ↑  Tile     ↓  Warp",@"Contract and dim     /     Expand and accelerate",
        @"Lower and raise energy     ·     Both reset to 1×"];
    for (int i=0;i<5;i++) {
        cueText(labels[i],NSMakeRect(54,257+54*i,312,52),30,NSFontWeightSemibold,mint,NO);
        cueText(hints[i],NSMakeRect(394,257+54*i,807,52),30,NSFontWeightMedium,paper,NO);
    }
    cueText(@"Tap View   Auto    ·    Tap Menu   Clear FX    ·    Hold both   Favorites",NSMakeRect(36,537,1168,58),30,NSFontWeightMedium,muted,YES);
}

- (void)drawLesson {
    VjCue c = _cue;
    BOOL held = c.marks & 4, dim = c.marks & 8, boost = c.marks & 16, color = c.marks & 32;
    NSColor *mint = ink(0x63ffcd, 1), *gold = ink(0xffc572, 1), *paper = ink(0xf5f6ff, 1);
    NSColor *muted = ink(0xb9c7db, 1), *navy = ink(0x0d1220, 1);
    NSString *name = @[@"", @"Drop", @"Drop", @"Timing", @"Timing", @"Space", @"Space",
                        @"Reveal", @"Overdrive", @"Color Burst", @"Practice complete"][MIN(c.lesson,10u)];
    NSString *button = c.pad ? @"A" : @"Space", *verb = @"Tap for a drop";
    BOOL lit = held, charged = c.marks & VJ_CHARGE_READY;
    switch (c.lesson) {
        case 1: if (held) verb = charged ? @"Release, then try a short tap" : @"Let go for a tap"; break;
        case 2: verb = !held ? @"Hold to draw the light in" : charged ? @"Release for a bigger hit" : @"Keep holding to charge"; break;
        case 3: verb = c.strength ? @"Release on the beat to push forward" : @"Try a free release"; break;
        case 4: verb = c.strength ? @"Release halfway for a side sweep" : @"Try another free release"; break;
        case 5: verb = c.marks & 128 ? @"Tap again quickly" : @"Try two quick taps"; break;
        case 6:
            verb = c.marks & 128 ? @"Leave four beats of space" : @"Tap again at full strength";
            if (c.marks & 128) button = @"Rest";
            break;
        case 7:
            if (c.marks & VJ_OPEN_DIMMER) { button = @"LT"; verb = @"Ease LT open now"; }
            else if (held && !dim) { button = @"LT"; verb = @"Squeeze past halfway"; lit = c.marks & VJ_DIM_HELD; }
            else if (held) { button = @"LT + A"; verb = charged ? @"Ease LT open as you release A" : @"Keep holding A and LT"; }
            else verb = @"Hold A to start a reveal";
            break;
        case 8:
            if (held && !boost) { button = @"RT"; verb = @"Squeeze for longer trails"; lit = NO; }
            else if (held) { button = @"RT + A"; verb = charged ? @"Keep RT down and release A" : @"Keep holding A and RT"; }
            else verb = @"Hold A to start overdrive";
            break;
        case 9:
            if (held && !color) { button = c.pad ? @"Y" : @"P"; verb = c.pad ? @"Tap Y while holding A" : @"Change palette while holding"; lit = NO; }
            else if (held) verb = charged ? @"Release to send the color out" : @"Color set · Keep holding";
            else verb = @"Hold to start a color burst";
            break;
        case 10: button = c.pad ? @"A" : @"Return"; verb = @"Continue with Guided"; break;
    }
    if (self.hasDemo) {
        button = @"Return";
        verb = c.lesson == 7 ? @"Watch a reveal demo" : @"Watch an overdrive demo";
    }
    if (c.demo > 0 && self.hasDemo) {
        BOOL reveal = c.lesson == 7;
        button = c.demo < .3 ? @"A" : reveal ? @"LT + A" : @"RT + A";
        lit = c.demo < .68;
        verb = c.demo < .3 ? @"Hold A" : c.demo < .68 ? (reveal ? @"Squeeze LT to dim" : @"Add RT to boost")
                                           : (reveal ? @"Release both to reveal" : @"Release A for trails");
    }
    pill(NSMakeRect(0, 0, 1240, 242), 32, ink(0x0a0e1b, .96));
    NSString *badge = practiceResponse(c), *live = heldControls(c);
    NSColor *accent = c.confirmed >= VJ_TRY_TAP && c.confirmed < VJ_FIRST_TAP ? gold : mint;
    cueText(badge ?: [@"PRACTICE   /   " stringByAppendingString:name],
            NSMakeRect(40, 6, 630, 52), badge ? 34 : 27, NSFontWeightBold, accent, NO);
    if (live) {
        pill(NSMakeRect(688,12,232,41),17,ink(0x193e43,1));
        cueText(live,NSMakeRect(700,12,208,41),25,NSFontWeightBold,mint,YES);
    }
    if (c.strength) {
        // A small marker sweeps left, reaching the fixed line at the requested beat.
        float d = c.phase - (c.lesson == 4 ? .5f : 0.f);
        d -= floorf(d + .5f);
        pill(NSMakeRect(948, 34, 246, 5), 2, ink(0x566981, 1));
        pill(NSMakeRect(1068, 22, 6, 30), 3, paper);
        pill(NSMakeRect(1061 - d * 220, 26, 20, 20), 10, fabs(d) < .1 ? gold : mint);
    } else {
        cueText(@"Free timing", NSMakeRect(938, 19, 258, 36), 24, NSFontWeightSemibold, muted, YES);
    }
    NSColor *key = lit ? mint : gold;
    pill(NSMakeRect(38, 63, 134, 70), 20, key);
    cueText(button, NSMakeRect(46, 63, 118, 70), 40, NSFontWeightHeavy, navy, YES);
    cueText(verb, NSMakeRect(202, 57, c.demo > 0 ? 700 : 996, 72), 46, NSFontWeightBold, paper, NO);
    CGFloat amount = c.demo > 0 ? MIN(1,c.demo/.68) : c.progress;
    if (amount > 0) pill(NSMakeRect(202, 133, 984*amount, 6), 3, mint);
    if (self.hasDemo && c.demo > 0) {
        // A miniature beam and sparks, independent of all performance events.
        CGFloat release = MAX(0, (c.demo - .68) / .32);
        CGFloat width = c.lesson == 7 ? 6 + 122 * release : 10 + 75 * release;
        CGFloat alpha = c.lesson == 7 ? MAX(.08, 1 - amount + release) : .92;
        for (int j=0; j<7; ++j) {
            CGFloat t = j / 6.0;
            pill(NSMakeRect(1085 + (t - .5) * (60 + release * 134) - width/2, 59 + 8*j, width, 5), 2,
                 ink(j%2 ? 0x63ffcd : 0xffc572, alpha));
        }
    }
    pill(NSMakeRect(38, 152, 1162, 1), 0, ink(0x384456, 1));
    cueText(@"←  Repeat", NSMakeRect(34,166,202,56), 28, NSFontWeightMedium, muted, YES);
    cueText(c.lesson == 10 ? @"→  Play freely" : @"→  Skip", NSMakeRect(248,166,204,56), 28, NSFontWeightMedium, muted, YES);
    if ((c.marks & 64) && c.lesson != 10)
        cueText(c.pad ? @"↑   Try synth" : @"M   Try synth", NSMakeRect(466,166,360,56), 28, NSFontWeightSemibold, gold, YES);
    cueText(c.pad ? @"Menu   Exit" : @"G   Exit", NSMakeRect(990,166,210,56), 28, NSFontWeightMedium, muted, YES);
}

// One fixed timing line. All distances, including the visible pressure
// span, use the same scale. No channel here can dispatch a performance event.
- (void)drawAssist {
    VjCue c = _cue;
    NSColor *mint = ink(0x66ffda,1), *amber = ink(0xffcb77,1);
    NSColor *paper = ink(0xf6f8ff,1), *dark = ink(0x080f1c,1), *muted = ink(0xbdcadd,1);
    BOOL quiet = c.mode == 1 || !c.action || (c.action == 4 && !c.confirmed);
    BOOL bar = c.duration > 0, stick = c.action >= 6, analog = c.trigger > 0;
    BOOL feedback = c.confirmed >= VJ_HEARD_TAP, rest = c.action == 4;
    BOOL down = assistContact(c);
    BOOL retry = (c.confirmed >= VJ_NEED_RT && c.confirmed <= VJ_LET_GO)
        || c.confirmed == VJ_NEED_DIM || c.confirmed == VJ_OPEN_LT || c.confirmed == VJ_NEED_CENTER
        || (c.marks & (VJ_CUE_EARLY | VJ_CUE_LATE));
    NSColor *accent = retry ? amber : mint;
    CGFloat top = quiet ? 176 : analog ? 56 : 99;
    if (c.toast > 0 && !feedback) {
        NSRect r = NSMakeRect(466, c.mode && c.strength > 0 ? top - 54 : 164, 308, 48);
        pill(r,22,dark);
        cueText([@"Assist   /   " stringByAppendingString:cueMode(c.mode)],r,26,NSFontWeightSemibold,mint,YES);
    }
    if (!c.mode || c.strength <= 0) return;
    [NSGraphicsContext saveGraphicsState];
    if (c.toast > 0) CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext,c.strength);
    CGFloat unit = 105;
    CGFloat mark = c.mode == 1 ? 620 : 435;
    CGFloat tick = quiet ? 206 : 215;
    CGFloat left = quiet ? mark-234 : 327, right = quiet ? mark+234 : 1207;
    NSRect slab = NSMakeRect(quiet ? mark-258 : 4, top, quiet ? 516 : 1232, 238-top);
    pill(slab,26,ink(0xb3d9ff,.36));
    pill(NSInsetRect(slab,1.5,1.5),25,ink(0x050c19,quiet ? .82 : .95));
    if (quiet && rest) {
        cueText(@"Rest",NSMakeRect(mark-238,top,92,60),26,NSFontWeightMedium,muted,YES);
        left = mark-132;
    }
    pill(NSMakeRect(left,tick-1,right-left,2),1,ink(0x768ea8,.58));
    for (int n=-2;n<=8;n++) {
        CGFloat x = mark + (n-c.phase)*unit;
        if (x < left+7 || x > right-7) continue;
        CGFloat r = 4 + 5*MAX(0,1-fabs(x-mark)/32);
        pill(NSMakeRect(x-r,tick-r,2*r,2*r),r,paper);
    }
    CGFloat y = top+80;
    CGFloat from = quiet ? tick-19 : top+51;
    CGFloat glow = MAX(0, 1-MIN(c.phase,1-c.phase)*6);
    pill(NSMakeRect(mark-11,from,22,tick+13-from),8,ink(0x63ffcd,.08+.2*glow));
    pill(NSMakeRect(mark-2.5,from,5,tick+15-from),2,mint);
    if (quiet) { [NSGraphicsContext restoreGraphicsState]; return; }

    const unsigned hues[] = {0x73eb91,0xff786d,0x67bdff,0xffda60};
    unsigned hue = c.confirmed == VJ_EASE_LT ? 0x86d8ff : stick || (rest && !c.face) ? 0xc4b0ff : hues[voiceIndex(c)];
    NSColor *voice = ink(hue,1);
    NSString *key = assistKey(c);
    NSString *verb = stick ? @[@"Steer left",@"Steer right",@"Zoom in",@"Zoom out"][c.action-6]
        : c.action == 1 ? @"Tap" : c.face == VJ_BTN_A ? @"Charge" : @"Hold";
    if (rest) verb = @"Rest";
    if (c.confirmed == VJ_OPENING_LT) { key = @"LT"; verb = @"Release"; }
    if (c.confirmed == VJ_EASE_LT) { key = @"LT"; verb = @"Ease"; }
    CGFloat mid = analog ? top+56 : top+69;
    NSRect disc = NSMakeRect(28,mid-35,70,70);
    if (!c.pad) disc = NSMakeRect(23,mid-29,98,58);
    CGFloat radius = c.pad ? 35 : 15;
    if (down || (rest && !retry)) pill(NSInsetRect(disc,-9,-9),radius+9,ink(hue,.25));
    pill(disc,radius,voice);
    if (!(down || rest)) pill(NSInsetRect(disc,4,4),radius-4,dark);
    cueText(rest && !c.face ? @"↔" : key,NSInsetRect(disc,5,0),38,NSFontWeightHeavy,down || rest ? dark : voice,YES);
    CGFloat labelX = c.pad ? 116 : 135;
    cueText(verb,NSMakeRect(labelX,mid-41,298-labelX,46),35,NSFontWeightBold,paper,NO);
    NSString *detail = c.confirmed == VJ_OPENING_LT ? @"Open LT" : c.confirmed == VJ_EASE_LT ? @"Aim for 60%" : rest ? @"Take a breath" : stick ? @"2 beats" :
        (down ? @"Pressed" : @[@"Drop",@"Pulse",@"Scatter",@"Color"][voiceIndex(c)]);
    cueText(detail,NSMakeRect(labelX,mid+3,298-labelX,36),26,NSFontWeightSemibold,down ? voice : muted,NO);
    pill(NSMakeRect(306,top+20,2,200-top),1,ink(0x6588a5,.42));
    NSString *response = assistResponse(c);
    cueText(response ?: assistPlan(c),NSMakeRect(331,top+4,875,45),32,NSFontWeightSemibold,
            response ? accent : paper,NO);

    NSColor *trigger = c.action == 5 ? ink(0x86d8ff,1) : amber;
    if (analog) {
        BOOL dim = c.action == 5;
        NSString *level = [NSString stringWithFormat:@"%@   %.0f%%",dim ? @"LT" : @"RT",100*c.aim];
        cueText(level,NSMakeRect(31,top+99,210,36),26,NSFontWeightBold,trigger,NO);
        NSRect gauge = NSMakeRect(32,top+144,244,14);
        pill(gauge,7,ink(0x33445b,1));
        CGFloat x = NSMinX(gauge)+gauge.size.width*MIN(1,MAX(0,c.amount));
        if (x > NSMinX(gauge)) {
            NSRect fill = NSMakeRect(NSMinX(gauge),NSMinY(gauge),x-NSMinX(gauge),gauge.size.height);
            NSGradient *g = [[NSGradient alloc] initWithStartingColor:[trigger colorWithAlphaComponent:.35] endingColor:trigger];
            [g drawInBezierPath:[NSBezierPath bezierPathWithRoundedRect:fill xRadius:5 yRadius:5] angle:0];
        }
        pill(NSMakeRect(NSMinX(gauge)+gauge.size.width*c.aim-2.5,NSMinY(gauge)-8,5,30),2,paper);
        pill(NSMakeRect(x-8,NSMidY(gauge)-8,16,16),8,trigger);
    }
    [NSBezierPath clipRect:NSMakeRect(319,top+48,901,191)];
    CGFloat start = mark + c.beats*unit, end = start + unit*c.duration;
    if (bar) {
        pill(NSMakeRect(start,y-8,end-start,16),8,ink(hue,(c.marks & VJ_FOLLOW_BAR) ? 1 : .58));
        if (analog) {
            NSRect r = triggerLane(c,end,unit,y);
            NSGradient *ramp = [[NSGradient alloc] initWithStartingColor:[trigger colorWithAlphaComponent:.48] endingColor:trigger];
            [ramp drawInBezierPath:[NSBezierPath bezierPathWithRoundedRect:r xRadius:14 yRadius:14] angle:0];
            cueText(c.action == 5 ? @"LT" : @"RT",r,23,NSFontWeightHeavy,dark,YES);
        }
        NSBezierPath *diamond = [NSBezierPath bezierPath];
        [diamond moveToPoint:NSMakePoint(end,y-21)];
        [diamond lineToPoint:NSMakePoint(end+21,y)];
        [diamond lineToPoint:NSMakePoint(end,y+21)];
        [diamond lineToPoint:NSMakePoint(end-21,y)];
        [diamond closePath]; [voice setFill]; [diamond fill];
        if (end+155 < right) {
            NSString *finish = stick ? @"Center" : c.action == 3 && c.face == VJ_BTN_A ? @"A first" : @"Release";
            cueText(finish,NSMakeRect(end+31,y-23,124,46),27,NSFontWeightSemibold,voice,NO);
        }
    }
    if (!rest) {
        NSString *sign = stick ? @[@"←",@"→",@"↑",@"↓"][c.action-6] : key;
        CGFloat w = sign.length > 2 ? 104 : 54;
        NSRect node = NSMakeRect(start-w/2,y-26,w,52);
        pill(NSInsetRect(node,-3,-3),29,dark);
        pill(node,26,voice);
        cueText(sign,node,stick ? 39 : 31,NSFontWeightHeavy,dark,YES);
        if (!bar) cueText(voiceIndex(c) ? @"Press" : @"Release",NSMakeRect(start+w/2+16,y-23,135,46),28,NSFontWeightSemibold,voice,NO);
    }
    if (feedback && c.confirmed != VJ_EASE_LT && c.confirmed != VJ_LET_GO && c.confirmed != VJ_NEED_CENTER && fabs(c.progress) <= .16001f) {
        CGFloat x = inputX(c,mark,unit);
        pill(NSMakeRect(x-14,tick-14,28,28),14,dark);
        pill(NSMakeRect(x-11,tick-11,22,22),11,accent);
        pill(NSMakeRect(x-5,tick-5,10,10),5,dark);
    }
    [NSGraphicsContext restoreGraphicsState];
}

- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    if (VJ_PANEL(_cue)) {
        [self drawPanel];
    } else if (_cue.invite > 0) {
        pill(NSMakeRect(142,136,956,100), 30, ink(0x0a0e1b, .95));
        cueText(@"Want to play along?", NSMakeRect(176,140,342,92), 33, NSFontWeightBold, ink(0xf3f6ff, 1), NO);
        cueText(_cue.pad ? @"Hold Menu, release, then tap A" : @"Press G to learn",
                NSMakeRect(529,140,541,92), 32, NSFontWeightSemibold, ink(0x63ffcd,1), YES);
    } else if (_cue.lesson) {
        [self drawLesson];
    } else {
        [self drawAssist];
    }
}
@end
