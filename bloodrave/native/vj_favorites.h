// Companion to favorites.blood. Slots are independent, versioned preferences.
// A bad or future record stays on disk until the owner explicitly writes it.
#pragma once
#import <Foundation/Foundation.h>
#include "vj_abi.h"

typedef struct {
    uint32_t world, mood, palette, spread;
    float energy;
    uint32_t mirror, kaleido, tile, warp, edge;
} VjLook;
typedef struct {
    VjLook slots[4], preview;
    uint32_t slot, page, result, write, click, unreadable;
} VjFavorites;
_Static_assert(sizeof(VjLook)==40 && offsetof(VjLook,energy)==16 &&
               sizeof(VjFavorites)==224 && offsetof(VjFavorites,slot)==200, "favorites ABI");

enum { VJ_OPEN_FAVORITES=1, VJ_CHOOSE_SLOT=10, VJ_EDIT_LOOK=20, VJ_CONFIRM_LOOK,
       VJ_CANCEL_LOOK, VJ_REMOVE_LOOK, VJ_SETTING_ROW=30 };

static NSString *lookKey(unsigned i) {
    return [NSString stringWithFormat:@"favorite.%u",i+1];
}

static bool lookNumber(id n, double min, double max, bool integer) {
    if (![n isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)n) == CFBooleanGetTypeID()) return false;
    double x = [n doubleValue];
    return isfinite(x) && x >= min && x <= max && (!integer || trunc(x) == x);
}

static VjLook readLook(id record) {
    if (![record isKindOfClass:NSDictionary.class]) return (VjLook){0};
    NSDictionary *r = record;
    if (!lookNumber(r[@"version"],1,1,true) || !lookNumber(r[@"world"],1,VJ_WORLD_COUNT,true) ||
        !lookNumber(r[@"mood"],0,4,true) || !lookNumber(r[@"palette"],0,7,true) ||
        !lookNumber(r[@"spread"],0,3,true) || !lookNumber(r[@"energy"],.40,2.20f,false) ||
        !lookNumber(r[@"mirror"],0,2,true) || !lookNumber(r[@"kaleido"],0,3,true) ||
        !lookNumber(r[@"tile"],0,2,true) || !lookNumber(r[@"warp"],0,3,true) ||
        !lookNumber(r[@"edge"],0,1,true)) return (VjLook){0};
    return (VjLook){[r[@"world"] unsignedIntValue],[r[@"mood"] unsignedIntValue],
        [r[@"palette"] unsignedIntValue],[r[@"spread"] unsignedIntValue],[r[@"energy"] floatValue],
        [r[@"mirror"] unsignedIntValue],[r[@"kaleido"] unsignedIntValue],
        [r[@"tile"] unsignedIntValue],[r[@"warp"] unsignedIntValue],[r[@"edge"] unsignedIntValue]};
}

static NSDictionary *lookRecord(VjLook k) {
    return @{@"version":@1, @"world":@(k.world), @"mood":@(k.mood),
             @"palette":@(k.palette), @"spread":@(k.spread), @"energy":@(k.energy),
             @"mirror":@(k.mirror), @"kaleido":@(k.kaleido), @"tile":@(k.tile),
             @"warp":@(k.warp), @"edge":@(k.edge)};
}
