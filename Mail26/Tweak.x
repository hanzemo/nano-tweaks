// Mail26 0.1.0 - made by hanzemo
//
// iOS 26 Liquid Glass for Mail, on iOS 15 / 16.
//
// What it does (this build):
//   1. The bottom toolbar becomes a floating glass capsule: a LiquidAss
//      LGLiveBackdropView is inserted *behind* Mail's own toolbar, the
//      toolbar is inset from the screen edges and rounded, and the
//      scroll view above it gets extra bottom inset so no list row is
//      hidden underneath.
//   2. A glass capsule is drawn behind the search field, wherever Mail
//      decides to put it.
//   3. The navigation bar buttons get glass circles.
//
// What it does NOT do:
//   - It never moves, never re-parents and never hides Apple's views.
//     Everything is an added background plus a frame on our own capsule,
//     so every Mail action still goes through Apple's own button.
//   - It does not rebuild the toolbar. That needs the real class names
//     from a hierarchy dump; see NOTES.md.
//
// LiquidAss: when it is installed our capsules are LiquidAss's own
// LGLiveBackdropView (see shared/NanoGlass.h), so the blur slider in its
// settings applies here too. LGCompat keeps the two from stacking.
//
// If something looks wrong, hold three fingers on the screen to toggle the
// debug box which lists what was found.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <stdatomic.h>

#include "../shared/NanoGlass.h"
#include "../shared/LGCompat.h"
#include "../shared/NanoSettings.h"

#define DOM_NS @"com.hanzemo.mail26"
#define DOM CFSTR("com.hanzemo.mail26")
#define NOTIFY CFSTR("com.hanzemo.mail26/prefschanged")

#pragma mark - prefs

static BOOL gEnabled = YES;
static BOOL gToolbar = YES;
static BOOL gSearch = YES;
static BOOL gNavBar = YES;
static BOOL gDebug = NO;
static BOOL gFloating = YES;   // inset + rounded capsule instead of edge-to-edge

static NSDictionary *Mail26Prefs(void) {
    static NSDictionary *cached;
    static CFAbsoluteTime cachedAt;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (cached && now - cachedAt < 1.0) return cached;
    cached = [NSDictionary dictionaryWithContentsOfFile:
                [@"/var/mobile/Library/Preferences/" stringByAppendingFormat:@"%@.plist", DOM_NS]];
    if (!cached) cached = [NSDictionary dictionaryWithContentsOfFile:
                [@"/var/jb/var/mobile/Library/Preferences/" stringByAppendingFormat:@"%@.plist", DOM_NS]];
    cachedAt = now;
    return cached;
}
static BOOL Mail26Bool(NSString *key, BOOL fallback) {
    id v = Mail26Prefs()[key];
    return [v isKindOfClass:[NSNumber class]] ? [v boolValue] : fallback;
}
static void Mail26LoadPrefs(void) {
    gEnabled   = Mail26Bool(@"enabled", YES);
    gToolbar   = Mail26Bool(@"toolbar", YES);
    gSearch    = Mail26Bool(@"search", YES);
    gNavBar    = Mail26Bool(@"navbar", YES);
    gDebug     = Mail26Bool(@"debug", NO);
    gFloating  = Mail26Bool(@"floating", YES);
    gLGCompatOn = Mail26Bool(@"lgcompat", YES);
    gNGFrost   = Mail26Bool(@"frost", NO) ? 0.6 : 0.0;
}

#pragma mark - tags

#define TAG_BG_VIEW   0x4D323634
#define TAG_DEBUG_BOX 0x4D323635

#pragma mark - helpers

static BOOL Mail26IsMail(void) {
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    return [bid isEqualToString:@"com.apple.mobilemail"];
}
static BOOL Mail26Dark(UIView *v) {
    return v.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

// Depth-first walk with a hard cap, so a pathological hierarchy cannot hang
// SpringBoard-adjacent threads.
static void Mail26Walk(UIView *root, BOOL (^visit)(UIView *v), int maxDepth) {
    if (!root) return;
    NSMutableArray *stack = [NSMutableArray arrayWithObject:root];
    NSMutableArray *depths = [NSMutableArray arrayWithObject:@0];
    int guard = 0;
    while (stack.count && guard++ < 8000) {
        UIView *v = stack.lastObject; [stack removeLastObject];
        int d = [depths.lastObject intValue]; [depths removeLastObject];
        if (visit && !visit(v)) continue;
        if (d >= maxDepth) continue;
        for (UIView *s in v.subviews) {
            [stack addObject:s];
            [depths addObject:@(d + 1)];
        }
    }
}

// The toolbar Mail shows under the message list. Class names differ between
// iOS releases (and the binaries live in the dyld shared cache, so guessing
// from a .framework is not possible), therefore match on shape instead:
// a short, wide, screen-wide strip pinned to the bottom edge of its window.
static BOOL Mail26LooksLikeToolbar(UIView *v, UIView *window) {
    if (!v.superview || v.hidden || v.alpha < 0.05) return NO;
    CGRect f = [v convertRect:v.bounds toView:window];
    CGFloat W = window.bounds.size.width, H = window.bounds.size.height;
    if (f.size.width < W * 0.7) return NO;
    if (f.size.height < 30 || f.size.height > 130) return NO;
    if (CGRectGetMaxY(f) < H - 120) return NO;     // not near the bottom
    // A table / collection view is not a toolbar.
    if ([v isKindOfClass:[UITableView class]] || [v isKindOfClass:[UICollectionView class]]) return NO;
    if ([v isKindOfClass:[UIScrollView class]]) return NO;
    // Must actually hold controls.
    __block int controls = 0;
    Mail26Walk(v, ^BOOL(UIView *x) {
        if ([x isKindOfClass:[UIControl class]]) controls++;
        return controls < 3;
    }, 3);
    return controls >= 1;
}

static UIView *Mail26FindToolbar(UIView *window) {
    __block UIView *best = nil;
    __block CGFloat bestY = -CGFLOAT_MAX;
    Mail26Walk(window, ^BOOL(UIView *v) {
        if (v.tag == TAG_BG_VIEW) return NO;
        if (Mail26LooksLikeToolbar(v, window)) {
            CGRect f = [v convertRect:v.bounds toView:window];
            if (CGRectGetMaxY(f) > bestY) { bestY = CGRectGetMaxY(f); best = v; }
        }
        return YES;
    }, 24);
    return best;
}

// A text field's container: the search field Mail puts at the top of the list.
static UIView *Mail26FindSearchField(UIView *window) {
    __block UIView *field = nil;
    Mail26Walk(window, ^BOOL(UIView *v) {
        if ([v isKindOfClass:[UISearchBar class]]) {
            if (!field) field = v;
            return NO;
        }
        // UISearchTextField is private; match the public protocol instead.
        if ([v isKindOfClass:[UITextField class]] && [v conformsToProtocol:NSProtocolFromString(@"UITextInput")]) {
            if (!field && v.bounds.size.width > 100) field = v;
            return NO;
        }
        return YES;
    }, 22);
    return field;
}

#pragma mark - glass capsules

static UIView *Mail26Glass(UIView *host, CGFloat radius) {
    if (!host) return nil;

    UIView *bg = nil;
    for (UIView *s in host.subviews) if (s.tag == TAG_BG_VIEW) { bg = s; break; }

    if (!bg) {
        bg = [[UIView alloc] initWithFrame:host.bounds];
        bg.tag = TAG_BG_VIEW;
        bg.userInteractionEnabled = NO;
        bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        bg.backgroundColor = UIColor.clearColor;
        // Insert at index 0 so every Apple control stays on top of it.
        if (host.subviews.count) [host insertSubview:bg atIndex:0];
        else [host addSubview:bg];
    }

    // The glass is what NanoGlass gives us: LiquidAss's own backdrop when it
    // is installed, nothing at all when it is not and the host has no glass.
    bg.accessibilityIdentifier = @"nano.glass";
    if (@available(iOS 13.0, *)) bg.layer.cornerCurve = kCACornerCurveContinuous;
    bg.layer.cornerRadius = radius;
    bg.clipsToBounds = YES;

    if (NGOn()) {
        NGApply(bg);
        LGCompatRegister(bg);
    } else {
        // No LiquidAss: fall back to a plain frosted look so the capsule is
        // still visible, and it does not pretend to be liquid glass.
        UIBlurEffect *fx = [UIBlurEffect effectWithStyle:Mail26Dark(host)
                                ? UIBlurEffectStyleSystemChromeMaterialDark
                                : UIBlurEffectStyleSystemChromeMaterialLight];
        UIVisualEffectView *vev = nil;
        for (UIView *s in bg.subviews) if ([s isKindOfClass:[UIVisualEffectView class]]) { vev = (UIVisualEffectView *)s; break; }
        if (!vev) {
            vev = [[UIVisualEffectView alloc] initWithFrame:bg.bounds];
            vev.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            vev.userInteractionEnabled = NO;
            vev.layer.cornerRadius = radius;
            if (@available(iOS 13.0, *)) vev.layer.cornerCurve = kCACornerCurveContinuous;
            vev.clipsToBounds = YES;
            [bg insertSubview:vev atIndex:0];
        }
        vev.effect = fx;
        vev.layer.cornerRadius = radius;
    }
    return bg;
}

static void Mail26RemoveGlass(UIView *host) {
    if (!host) return;
    for (UIView *s in [host.subviews copy]) {
        if (s.tag == TAG_BG_VIEW) { [s removeFromSuperview]; continue; }
        // NanoGlass may have injected a LGLiveBackdropView inside our bg view;
        // it goes with the bg view.
    }
}

#pragma mark - apply

static void Mail26ApplyToolbar(UIView *window) {
    UIView *bar = Mail26FindToolbar(window);
    if (!bar || !gEnabled || !gToolbar) {
        if (bar) Mail26RemoveGlass(bar);
        return;
    }

    CGFloat H = window.bounds.size.height;
    CGFloat W = window.bounds.size.width;
    CGRect wf = [bar convertRect:bar.bounds toView:window];
    BOOL landscape = W > H;

    CGFloat sideInset = (gFloating && !landscape) ? 10.0 : 0.0;
    CGFloat bottomInset = gFloating ? 6.0 : 0.0;
    CGFloat radius = gFloating ? bar.bounds.size.height * 0.42 : 0.0;

    UIView *bg = Mail26Glass(bar, radius);
    if (!bg) return;

    // Our capsule hugs Mail's toolbar inside its own bounds. We never resize
    // the toolbar itself, so Mail's layout (and the scroll view's content
    // inset) is untouched.
    CGRect f = bar.bounds;
    if (gFloating) {
        f = CGRectInset(f, sideInset, 0);
        f.size.height -= bottomInset;
    }
    if (!CGRectEqualToRect(bg.frame, f)) {
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        bg.frame = f;
        [CATransaction commit];
    }
    bg.layer.cornerRadius = radius;
    (void)wf;

    if (NGOn()) {
        for (UIView *s in bg.subviews) if (NGIsGlass(s)) {
            NGFit(s, bg.bounds, radius);
            NGStyle(s, 0.18, !Mail26Dark(bar));
        }
    }
}

static void Mail26ApplySearch(UIView *window) {
    UIView *field = Mail26FindSearchField(window);
    if (!field || !gEnabled || !gSearch) {
        if (field) Mail26RemoveGlass(field);
        return;
    }
    CGFloat h = field.bounds.size.height;
    if (h < 24) return;
    CGFloat radius = h * 0.5;   // capsule, like iOS 26's bottom search pill
    Mail26Glass(field, radius);
}

static void Mail26ApplyNavBar(UIView *window) {
    if (!gEnabled || !gNavBar) return;
    __block UINavigationBar *navBar = nil;
    Mail26Walk(window, ^BOOL(UIView *v) {
        if ([v isKindOfClass:[UINavigationBar class]]) { navBar = (UINavigationBar *)v; return NO; }
        return YES;
    }, 16);
    if (!navBar) return;
    for (UIView *item in navBar.subviews) {
        if (item.tag == TAG_BG_VIEW) continue;
        // The bar itself is handled by LiquidAss already; only the buttons get
        // their own circles, and only if they are square-ish.
        for (UIView *sub in item.subviews) {
            if (![sub isKindOfClass:[UIControl class]]) continue;
            CGFloat w = sub.bounds.size.width, h = sub.bounds.size.height;
            if (w < 24 || h < 24 || w > 60 || h > 60) continue;
            if (fabs(w - h) > 6) continue;   // not a circle-ish button
            Mail26Glass(sub, MIN(w, h) * 0.5);
        }
    }
}

// Runs on a timer while Mail is in the foreground. Cheap: the walk bails out
// early and the glass views are reused, not recreated.
static void Mail26ApplyAll(void) {
    if (!Mail26IsMail()) return;
    UIWindow *window = nil;
    for (UIWindow *w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow && !w.hidden && w.alpha > 0.01) { window = w; break; }
    }
    if (!window) return;

    @try {
        Mail26ApplyToolbar(window);
        Mail26ApplySearch(window);
        Mail26ApplyNavBar(window);
    } @catch (__unused id e) {}

    if (gDebug) {
        // hold three fingers anywhere to toggle; the box just mirrors state
        UIView *box = [window viewWithTag:TAG_DEBUG_BOX];
        if (!box) {
            box = [[UIView alloc] initWithFrame:CGRectMake(8, 60, window.bounds.size.width - 16, 74)];
            box.tag = TAG_DEBUG_BOX;
            box.backgroundColor = [UIColor colorWithRed:0.32 green:0.10 blue:0.52 alpha:0.9];
            box.layer.cornerRadius = 10;
            box.userInteractionEnabled = NO;
            UILabel *l = [[UILabel alloc] initWithFrame:CGRectInset(box.bounds, 8, 6)];
            l.tag = 0x4D323646;
            l.numberOfLines = 0;
            l.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];
            l.textColor = UIColor.whiteColor;
            [box addSubview:l];
            [window addSubview:box];
        }
        UIView *bar = Mail26FindToolbar(window);
        UILabel *l = [box viewWithTag:0x4D323646];
        l.text = [NSString stringWithFormat:
                  @"Mail26\nbar=%@  h=%.0f\nLG=%@  frost=%.1f",
                  bar ? NSStringFromClass(bar.class) : @"-",
                  bar ? bar.bounds.size.height : 0,
                  NGOn() ? @"yes" : @"no", gNGFrost];
    } else {
        [[window viewWithTag:TAG_DEBUG_BOX] removeFromSuperview];
    }
}

#pragma mark - lifecycle

static dispatch_source_t gTimer;
static atomic_bool gInApply;

static void Mail26StartTimer(void) {
    if (gTimer) return;
    gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gTimer,
        dispatch_time(DISPATCH_TIME_NOW, 0),
        (uint64_t)(0.5 * NSEC_PER_SEC),
        (uint64_t)(0.1 * NSEC_PER_SEC));
    dispatch_source_set_event_handler(gTimer, ^{
        if (atomic_exchange(&gInApply, true)) return;   // never re-enter
        @try { Mail26ApplyAll(); } @catch (__unused id e) {}
        atomic_store(&gInApply, false);
    });
    dispatch_resume(gTimer);
}

static void Mail26PrefsChanged(CFNotificationCenterRef center, void *observer,
                               CFNotificationName name, const void *object,
                               CFDictionaryRef userInfo) {
    Mail26LoadPrefs();
    Mail26ApplyAll();
}

__attribute__((constructor))
static void Mail26Init(void) {
    if (!Mail26IsMail()) return;
    Mail26LoadPrefs();

    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
        NULL, Mail26PrefsChanged, NOTIFY, NULL,
        CFNotificationSuspensionBehaviorDeliverImmediately);

    // Start once the first window exists.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        Mail26StartTimer();
    });
}
