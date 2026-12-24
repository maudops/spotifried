// The phone driver: commands on the tree server (Diagnostics.x) that work the app the way a finger
// would, so an agent on the Mac can test a FLEX build without anyone touching the phone.
// scripts/phone.py is its client; docs/tweaks.md (Diagnostics) lists the commands.
//
// Debug only: compiled with SG_DRIVER alone (tweak/Makefile; scripts/pipeline.sh sets it for builds that
// carry FLEX, never for make release or the release workflow's .deb), and reached only through the tree
// server, which starts only when FLEX is in the app and listens on 127.0.0.1, never on Wi-Fi.
//
// Threading: a command runs on the server's thread. What reads or touches UIKit goes to main through
// SGRunOnMain (dispatch_async and a semaphore with a timeout, never waited on from main), and the pauses
// between the phases of a touch are slept on the server's thread, so main runs freely between them.
//
// Touches are made the way harness/tabbar/touch.m makes them: a UITouch in the app's touches event,
// carrying the IOHIDEvent UIKit's gesture recognizers read, sent through -[UIApplication sendEvent:].
// Controls get their control events, recognizers recognize, and a button whose menu is its primary action
// opens it on the touch down, as with a finger. The IOHIDEvent functions are looked up at run time, so the
// dylib links nothing new.
//
// Views are addressed the way the tree (GET /tree) prints them: id= (accessibilityIdentifier), a11y=
// (accessibilityLabel), the quoted text of a label, or the class name with an index counting that
// class's views in the tree's order, windows included.
#if SG_DRIVER
#import "Core/SGCore.h"
#import "Diagnostics/SGHangSampler.h"
#import "Core/Style/SGStyle.h"
#import "Core/Style/SGThemePackage.h"
#import "Diagnostics.h"
#import "Headers/SPTPlayer.h"
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <objc/message.h>
#import <objc/runtime.h>

// Defined higher up (App/ModSettings.x, Shared/Player/SpeedPitch.x). Diagnostics may not import those
// layers, so they are declared here, as AGENTS.md allows.
void SGOpenModSettings(UIView *source);
double SGPlayerSpeed(void);
void SGSetPlayerSpeed(double speed);

static const NSTimeInterval kMainTimeout = 5;

NSDictionary *SGLivePatch(NSString *jobFile);   // Live.m
NSDictionary *SGProbe(NSDictionary<NSString *, NSString *> *p);   // Probe.m

// A command that cannot go on throws, and SGDriverRun answers with the reason.
static void fail(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2) __attribute__((noreturn));
static void fail(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *reason = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    @throw [NSException exceptionWithName:@"SGDriver" reason:reason userInfo:nil];
}

// Runs `block` on main and hands back what it returned; an exception inside comes back out here.
static id onMain(id (^block)(void)) {
    __block id result = nil;
    __block NSException *raised = nil;
    BOOL answered = SGRunOnMain(kMainTimeout, ^{
        @try {
            result = block();
        } @catch (NSException *exception) {
            raised = exception;
        }
    });
    if (!answered) fail(@"the main thread did not answer in %.0f s", kMainTimeout);
    if (raised) @throw raised;
    return result;
}

static void pause_(NSTimeInterval seconds) {
    if (seconds > 0) usleep((useconds_t)(seconds * 1e6));
}

#pragma mark - touches

@interface UITouch (SGDriver)
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)setPhase:(UITouchPhase)phase;
- (void)setTimestamp:(NSTimeInterval)timestamp;
- (void)setTapCount:(NSUInteger)count;
- (void)_setLocationInWindow:(CGPoint)location resetPrevious:(BOOL)reset;
- (void)_setIsFirstTouchForView:(BOOL)first;
- (void)_setHidEvent:(void *)event;
- (void)setGestureView:(UIView *)view;
@end

@interface UIEvent (SGDriver)
- (void)_clearTouches;
- (void)_addTouch:(UITouch *)touch forDelayedDelivery:(BOOL)delayed;
- (void)_setHIDEvent:(void *)event;
@end

@interface UIApplication (SGDriver)
- (UIEvent *)_touchesEvent;
@end

typedef void *IOHIDEventRef;
static IOHIDEventRef (*sg_createDigitizer)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, double, double, double,
                                           double, double, Boolean, Boolean, uint32_t);
static IOHIDEventRef (*sg_createFinger)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, double,
                                        double, double, double, double, Boolean, Boolean, uint32_t);
static void (*sg_appendEvent)(IOHIDEventRef, IOHIDEventRef, uint32_t);
static void (*sg_setInteger)(IOHIDEventRef, uint32_t, long);

static void requireTouches(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_createDigitizer = dlsym(RTLD_DEFAULT, "IOHIDEventCreateDigitizerEvent");
        sg_createFinger = dlsym(RTLD_DEFAULT, "IOHIDEventCreateDigitizerFingerEventWithQuality");
        sg_appendEvent = dlsym(RTLD_DEFAULT, "IOHIDEventAppendEvent");
        sg_setInteger = dlsym(RTLD_DEFAULT, "IOHIDEventSetIntegerValue");
    });
    if (!sg_createDigitizer || !sg_createFinger || !sg_appendEvent || !sg_setInteger) fail(@"IOHIDEvent functions not found, touches cannot be made");
    if (![UIApplication.sharedApplication respondsToSelector:@selector(_touchesEvent)] || ![UITouch instancesRespondToSelector:@selector(_setHidEvent:)]) {
        fail(@"UIKit's private touch setters are missing on this iOS");
    }
}

static const uint32_t kDigitizer = 11, kHand = 3, kRange = 1 << 0, kTouch = 1 << 1, kPosition = 1 << 2;
static const uint32_t kDisplayIntegrated = (kDigitizer << 16) + 25;

static IOHIDEventRef hidFor(UITouch *touch) {
    uint64_t now = mach_absolute_time();
    IOHIDEventRef hand = sg_createDigitizer(kCFAllocatorDefault, now, kHand, 0, 0, kTouch, 0, 0, 0, 0, 0, 0, 0, 1, 0);
    sg_setInteger(hand, kDisplayIntegrated, 1);
    BOOL moved = touch.phase == UITouchPhaseMoved, down = touch.phase != UITouchPhaseEnded;
    CGPoint at = [touch locationInView:touch.window];
    IOHIDEventRef finger = sg_createFinger(kCFAllocatorDefault, now, 1, 2, moved ? kPosition : kRange | kTouch, at.x, at.y, 0, 0, 0, 5, 5, 1, 1, 1,
                                           down, down, 0);
    sg_setInteger(finger, kDisplayIntegrated, 1);
    sg_appendEvent(hand, finger, 0);
    CFRelease(finger);
    return hand;
}

static void deliver(UITouch *touch) {
    IOHIDEventRef hid = hidFor(touch);
    [touch _setHidEvent:hid];
    UIEvent *event = [UIApplication.sharedApplication _touchesEvent];
    [event _clearTouches];
    [event _setHIDEvent:hid];
    [event _addTouch:touch forDelayedDelivery:NO];
    CFRelease(hid);
    [UIApplication.sharedApplication sendEvent:event];
}

static NSArray<UIWindow *> *windows(void);

// The window a finger at `screen` lands in: the highest one that takes a touch there.
static UIWindow *windowAt(CGPoint screen) {
    // Highest level first, and of one level the later window, which is the one in front.
    NSArray<UIWindow *> *all = [windows().reverseObjectEnumerator.allObjects sortedArrayWithOptions:NSSortStable
                                                                                    usingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        return a.windowLevel > b.windowLevel ? NSOrderedAscending : a.windowLevel < b.windowLevel ? NSOrderedDescending : NSOrderedSame;
    }];
    for (UIWindow *window in all) {
        if ([window hitTest:[window convertPoint:screen fromWindow:nil] withEvent:nil]) return window;
    }
    return nil;
}

static NSArray *pair(CGPoint p) {
    return @[@(round(p.x * 10) / 10), @(round(p.y * 10) / 10)];
}

// A finger down at `from`, moved to `to` over `duration` s at 60 Hz, held still `hold` s, lifted at `to`.
// With no hold the last move is the lift, so a quick one flings.
static NSDictionary *finger(CGPoint from, CGPoint to, NSTimeInterval duration, NSTimeInterval hold) {
    requireTouches();
    __block UITouch *touch = nil;
    NSDictionary *down = onMain(^id {
        UIWindow *window = windowAt(from);
        if (!window) fail(@"no window takes a touch at {%.0f, %.0f}", from.x, from.y);
        CGPoint at = [window convertPoint:from fromWindow:nil];
        UIView *view = [window hitTest:at withEvent:nil];
        touch = [UITouch new];
        [touch setWindow:window];
        [touch _setLocationInWindow:at resetPrevious:YES];
        [touch setView:view];
        if ([touch respondsToSelector:@selector(setGestureView:)]) [touch setGestureView:view];
        [touch setPhase:UITouchPhaseBegan];
        [touch _setIsFirstTouchForView:YES];
        [touch setTapCount:1];
        [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
        deliver(touch);
        return @{@"window" : NSStringFromClass(window.class), @"hit" : NSStringFromClass(view.class) ?: @"nil"};
    });
    void (^move)(CGPoint, UITouchPhase) = ^(CGPoint point, UITouchPhase phase) {
        onMain(^id {
            [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
            [touch _setLocationInWindow:[touch.window convertPoint:point fromWindow:nil] resetPrevious:NO];
            [touch setPhase:phase];
            deliver(touch);
            return nil;
        });
    };
    @try {
        NSUInteger steps = duration > 0 ? MAX(2, (NSUInteger)(duration * 60)) : 0;
        for (NSUInteger i = 1; i <= steps; i++) {
            pause_(1.0 / 60);
            CGFloat t = (CGFloat)i / steps;
            CGPoint at = CGPointMake(from.x + (to.x - from.x) * t, from.y + (to.y - from.y) * t);
            if (i == steps && hold <= 0) {
                move(at, UITouchPhaseEnded);
                return down;
            }
            move(at, UITouchPhaseMoved);
        }
        pause_(hold);
        move(to, UITouchPhaseEnded);
    } @catch (NSException *exception) {
        // A finger left down would hold every later touch; lift it whatever happened.
        dispatch_async(dispatch_get_main_queue(), ^{
            [touch setPhase:UITouchPhaseCancelled];
            deliver(touch);
        });
        @throw exception;
    }
    return down;
}

#pragma mark - finding views

static NSArray<UIWindow *> *windows(void) {
    NSMutableArray<UIWindow *> *all = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden || [NSStringFromClass(window.class) containsString:@"FLEX"]) continue;
            [all addObject:window];
        }
    }
    return all;
}

static UIWindow *keyWindow(void) {
    for (UIWindow *window in windows()) {
        if (window.isKeyWindow) return window;
    }
    return windows().firstObject;
}

static NSString *textOf(UIView *view) {
    if ([view isKindOfClass:UIButton.class]) return ((UIButton *)view).currentTitle;
    if (![view respondsToSelector:@selector(text)] || [view methodSignatureForSelector:@selector(text)].methodReturnType[0] != '@') return nil;
    id text = ((id (*)(id, SEL))objc_msgSend)(view, @selector(text));
    return [text isKindOfClass:NSString.class] ? text : nil;
}

static BOOL isShown(UIView *view) {
    if (!view.window) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha < 0.01) return NO;
    }
    CGRect frame = [view convertRect:view.bounds toView:nil];
    return frame.size.width > 0 && frame.size.height > 0 && CGRectIntersectsRect(frame, view.window.bounds);
}

static CGRect screenFrame(UIView *view) {
    return [view.window convertRect:[view convertRect:view.bounds toView:nil] toWindow:nil];
}

static CGPoint screenCenter(UIView *view) {
    CGRect frame = screenFrame(view);
    return CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
}

static BOOL same(NSString *a, NSString *b, BOOL contains) {
    if (!a || !b) return NO;
    a = [a stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (contains) return [a rangeOfString:b options:NSCaseInsensitiveSearch].location != NSNotFound;
    return [a caseInsensitiveCompare:b] == NSOrderedSame;
}

static BOOL hasSelector(NSDictionary *p) {
    return p[@"id"] || p[@"label"] || p[@"text"] || p[@"class"];
}

static BOOL matches(UIView *view, NSDictionary *p) {
    BOOL contains = p[@"contains"] != nil;
    if (p[@"class"] && ![NSStringFromClass(view.class) isEqualToString:p[@"class"]]) return NO;
    if (p[@"id"] && ![view.accessibilityIdentifier isEqualToString:p[@"id"]]) return NO;
    if (p[@"label"] && !same(view.accessibilityLabel, p[@"label"], contains)) return NO;
    if (p[@"text"] && !same(textOf(view), p[@"text"], contains)) return NO;
    return YES;
}

static UIViewController *topController(NSMutableArray<NSString *> *path, NSMutableArray<NSString *> *presented);

// The view of the page in front: a sheet over the player, Mod Settings over Home.
static UIView *frontView(void) {
    return topController([NSMutableArray array], [NSMutableArray array]).viewIfLoaded;
}

// Every view the selector matches, the page in front's first, then the tree's order: a sheet's rows come after
// the page under it in the windows, and a search capped at 100 would end on that page.
static NSArray<UIView *> *findAll(NSDictionary *p, UIView *root) {
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    for (UIView *top in root ? @[root] : windows()) {
        SGForEachView(top, ^(UIView *view) {
            if (matches(view, p)) [found addObject:view];
        });
    }
    UIView *front = root ? nil : frontView();
    if (!front) return found;
    NSIndexSet *inFront = [found indexesOfObjectsPassingTest:^BOOL(UIView *view, NSUInteger i, BOOL *stop) { return [view isDescendantOfView:front]; }];
    NSMutableArray<UIView *> *ordered = [[found objectsAtIndexes:inFront] mutableCopy];
    [found removeObjectsAtIndexes:inFront];
    [ordered addObjectsFromArray:found];
    return ordered;
}

// The view a selector means: with an index, that one of the matches in the tree's order; without, the
// first one shown.
static UIView *pick(NSDictionary *p, UIView *root) {
    NSArray<UIView *> *found = findAll(p, root);
    if (p[@"index"]) {
        NSInteger index = [p[@"index"] integerValue];
        return index >= 0 && index < (NSInteger)found.count ? found[(NSUInteger)index] : nil;
    }
    for (UIView *view in found) {
        if (isShown(view)) return view;
    }
    return nil;
}

static NSString *selectorText(NSDictionary *p) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (NSString *key in @[@"id", @"label", @"text", @"class", @"index"]) {
        if (p[key]) [parts addObject:[NSString stringWithFormat:@"%@=%@", key, p[key]]];
    }
    return [parts componentsJoinedByString:@" "];
}

static UIView *require(NSDictionary *p, UIView *root) {
    UIView *view = pick(p, root);
    if (view) return view;
    NSUInteger count = findAll(p, root).count;
    if (count) fail(@"%@ matches %lu views, none of them shown (index= takes a hidden one)", selectorText(p), (unsigned long)count);
    fail(@"no view matches %@", selectorText(p));
}

static NSDictionary *describe(UIView *view) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"class"] = NSStringFromClass(view.class);
    CGRect frame = screenFrame(view);
    d[@"frame"] = @[@(round(frame.origin.x)), @(round(frame.origin.y)), @(round(frame.size.width)), @(round(frame.size.height))];
    d[@"shown"] = @(isShown(view));
    if (view.accessibilityIdentifier.length) d[@"id"] = view.accessibilityIdentifier;
    if (view.accessibilityLabel.length) d[@"label"] = view.accessibilityLabel;
    NSString *text = textOf(view);
    if (text.length) d[@"text"] = text;
    if ([view isKindOfClass:UIControl.class]) {
        d[@"enabled"] = @(((UIControl *)view).enabled);
        d[@"selected"] = @(((UIControl *)view).selected);
    }
    if ([view isKindOfClass:UISwitch.class]) d[@"on"] = @(((UISwitch *)view).on);
    // The font a label draws in: its attributed text's when it has one, which wins over its font.
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        UIFont *font = label.font;
        if (label.attributedText.length) font = [label.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL] ?: font;
        if (font) d[@"font"] = [NSString stringWithFormat:@"%@ %.1f", font.fontName, font.pointSize];
    }
    if ([view isKindOfClass:UIScrollView.class]) {
        UIScrollView *scroll = (UIScrollView *)view;
        d[@"contentOffset"] = pair(scroll.contentOffset);
        d[@"contentSize"] = pair(CGPointMake(scroll.contentSize.width, scroll.contentSize.height));
    }
    return d;
}

static CGPoint parsePoint(NSString *text, NSString *name) {
    NSArray<NSString *> *parts = [text componentsSeparatedByString:@","];
    if (parts.count != 2) fail(@"%@ takes x,y, not %@", name, text);
    return CGPointMake(parts[0].doubleValue, parts[1].doubleValue);
}

static double number(NSDictionary *p, NSString *key, double fallback) {
    return p[key] ? [p[key] doubleValue] : fallback;
}

// Where a command's finger goes: at=x,y, or the middle of the view the selector picks.
static NSDictionary *target(NSDictionary *p) {
    return onMain(^id {
        if (p[@"at"]) return @{@"point" : [NSValue valueWithCGPoint:parsePoint(p[@"at"], @"at")]};
        if (!hasSelector(p)) fail(@"say where: at=x,y, or a view by id, label, text or class (with index)");
        UIView *view = require(p, nil);
        return @{@"point" : [NSValue valueWithCGPoint:screenCenter(view)], @"target" : describe(view)};
    });
}

static NSDictionary *touchAt(NSDictionary *where, NSTimeInterval hold) {
    CGPoint point = [where[@"point"] CGPointValue];
    NSMutableDictionary *result = [finger(point, point, 0, hold) mutableCopy];
    result[@"point"] = pair(point);
    if (where[@"target"]) result[@"target"] = where[@"target"];
    return result;
}

#pragma mark - the app's own parts

static NSString *const kPlayerClass = @"_TtC21NowPlaying_ScrollImpl23NPVScrollViewController";
static NSString *const kBarClass = @"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController";

static BOOL insideController(UIView *view, Class cls) {
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if (cls && [r isKindOfClass:cls]) return YES;
    }
    return NO;
}

// A shown view that is some controller's own view, of class `name`.
static UIView *controllerView(NSString *name) {
    Class cls = NSClassFromString(name);
    if (!cls) return nil;
    for (UIWindow *window in windows()) {
        __block UIView *found = nil;
        SGForEachView(window, ^(UIView *view) {
            if (!found && [view.nextResponder isKindOfClass:cls] && isShown(view)) found = view;
        });
        if (found) return found;
    }
    return nil;
}

static BOOL playerShown(void) {
    return controllerView(kPlayerClass) != nil;
}

// The system's menu, for the menus of UIButton and UIContextMenuInteraction, and the redesign's player ⋯ card
// (SGRPlayerMenuCard, named here since Diagnostics may not import Redesigned), which covers Spotify's own sheet.
static BOOL isMenuPart(UIView *view) {
    NSString *name = NSStringFromClass(view.class);
    return [name hasPrefix:@"_UIContextMenu"] || [name hasPrefix:@"_UIMenu"] || [name isEqualToString:@"SGRPlayerMenuCard"];
}

static UIView *shownMenu(void) {
    for (UIWindow *window in windows()) {
        __block UIView *found = nil;
        SGForEachView(window, ^(UIView *view) {
            NSString *name = NSStringFromClass(view.class);
            BOOL menu = [name hasPrefix:@"_UIContextMenuView"] || [name isEqualToString:@"SGRPlayerMenuCard"];
            if (!found && menu && isShown(view)) found = view;
        });
        if (found) return found;
    }
    return nil;
}

static BOOL insideMenu(UIView *view) {
    for (UIView *v = view; v; v = v.superview) {
        if (isMenuPart(v)) return YES;
    }
    return NO;
}

// The view showing `title`, by its text or its accessibility label, shown and passing `filter`.
static UIView *titled(NSString *title, BOOL (^filter)(UIView *)) {
    for (NSString *key in @[@"text", @"label"]) {
        for (UIView *view in findAll(@{key : title}, nil)) {
            if (isShown(view) && (!filter || filter(view))) return view;
        }
    }
    return nil;
}

// For the style engine's phase 3 (docs/style-engine-plan.md §13, "Next time the phone is on USB", items 5 and 7).
static NSArray<NSString *> *controllerClasses(UIViewController *c, int depth) {
    NSMutableArray *out = [NSMutableArray arrayWithObject:NSStringFromClass(c.class)];
    if (depth > 0) for (UIViewController *child in c.childViewControllers) [out addObjectsFromArray:controllerClasses(child, depth - 1)];
    return out;
}

static UIViewController *findController(UIViewController *c, NSString *name) {
    if ([NSStringFromClass(c.class) isEqualToString:name]) return c;
    for (UIViewController *child in c.childViewControllers) {
        UIViewController *found = findController(child, name);
        if (found) return found;
    }
    return nil;
}

static void collectViews(UIView *view, NSString *prefix, NSMutableArray<UIView *> *out) {
    if ([view.accessibilityIdentifier hasPrefix:prefix]) [out addObject:view];
    for (UIView *sub in view.subviews) collectViews(sub, prefix, out);
}

static NSDictionary *stateOf(UIView *v) {
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject:NSStringFromClass(v.class) forKey:@"class"];
    if ([v respondsToSelector:@selector(isHighlighted)]) d[@"highlighted"] = @(((BOOL (*)(id, SEL))objc_msgSend)(v, @selector(isHighlighted)));
    if ([v respondsToSelector:@selector(isSelected)]) d[@"selected"] = @(((BOOL (*)(id, SEL))objc_msgSend)(v, @selector(isSelected)));
    return d;
}


static UIViewController *topController(NSMutableArray<NSString *> *path, NSMutableArray<NSString *> *presented) {
    UIViewController *top = keyWindow().rootViewController;
    while (top) {
        [path addObject:NSStringFromClass(top.class)];
        UIViewController *next = nil;
        if (top.presentedViewController && !top.presentedViewController.isBeingDismissed) {
            next = top.presentedViewController;
            [presented addObject:NSStringFromClass(next.class)];
        } else if ([top isKindOfClass:UINavigationController.class]) {
            next = ((UINavigationController *)top).topViewController;
        } else if ([top isKindOfClass:UITabBarController.class]) {
            next = ((UITabBarController *)top).selectedViewController;
        } else {
            // A container of Spotify's own: the child that covers most of it, not a bar inside it.
            CGRect own = CGRectIntersection(screenFrame(top.viewIfLoaded), keyWindow().bounds);
            CGFloat best = own.size.width * own.size.height / 2;
            for (UIViewController *child in top.childViewControllers) {
                if (!child.isViewLoaded || !isShown(child.view)) continue;
                CGRect frame = CGRectIntersection(screenFrame(child.view), keyWindow().bounds);
                CGFloat area = frame.size.width * frame.size.height;
                if (area > best) {
                    best = area;
                    next = child;
                }
            }
        }
        if (!next) break;
        top = next;
    }
    return top;
}

static NSDictionary *nowPlaying(void) {
    id player = SGDiagnosticsPlayer();
    SPTPlayerState *state = [player respondsToSelector:@selector(state)] ? [(id<SPTPlayer>)player state] : nil;
    if (!state) return nil;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    SPTPlayerTrack *track = state.track;
    if (track.trackTitle) d[@"title"] = track.trackTitle;
    if (track.artistName) d[@"artist"] = track.artistName;
    if (track.URI) d[@"uri"] = [track.URI description];
    d[@"position"] = @(round((state.isPaused ? state.positionAsOfTimestamp : state.position) * 10) / 10);
    d[@"duration"] = @(round(state.duration * 10) / 10);
    d[@"playing"] = @((BOOL)(state.isPlaying && !state.isPaused));
    d[@"paused"] = @(state.isPaused);
    return d;
}

static id<SPTPlayer> requirePlayer(void) {
    id player = SGDiagnosticsPlayer();
    if (!player) fail(@"no player yet: play something first, or open the app's player once");
    return player;
}

static UIView *firstResponder(void) {
    for (UIWindow *window in windows()) {
        id responder = nil;
        @try {
            responder = [window valueForKey:@"firstResponder"];
        } @catch (NSException *exception) {
        }
        if ([responder isKindOfClass:UIView.class]) return responder;
    }
    return nil;
}

// The tab bar's items, leading first: the redesign's UITabBar, or Spotify's own bar's row.
static NSArray<UIView *> *tabItems(NSMutableArray<NSString *> *titles) {
    for (UIWindow *window in windows()) {
        __block UIView *bar = nil;
        SGForEachView(window, ^(UIView *view) {
            if (bar || !isShown(view)) return;
            if ([view isKindOfClass:UITabBar.class] || [NSStringFromClass(view.class) isEqualToString:@"_TtC23NavigationUI_TabBarImpl10TabBarView"]) bar = view;
        });
        if (!bar) continue;
        NSMutableArray<UIView *> *items = [NSMutableArray array];
        if ([bar isKindOfClass:UITabBar.class]) {
            NSArray<UITabBarItem *> *barItems = ((UITabBar *)bar).items;
            for (UITabBarItem *item in barItems) {
                UIView *view = item.title ? titled(item.title, ^BOOL(UIView *v) { return [v isDescendantOfView:bar]; }) : nil;
                if (!view) continue;
                [items addObject:view];
                [titles addObject:item.title];
            }
            // The redesign's bar draws only the selected tab's title: its buttons instead, leading first.
            if (items.count < barItems.count) {
                [items removeAllObjects];
                [titles removeAllObjects];
                NSMutableArray<UIView *> *buttons = [NSMutableArray array];
                SGForEachView(bar, ^(UIView *v) {
                    if ([v isKindOfClass:UIControl.class] && [NSStringFromClass(v.class) containsString:@"TabButton"] && isShown(v)) [buttons addObject:v];
                });
                [buttons sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
                    return CGRectGetMinX(screenFrame(a)) < CGRectGetMinX(screenFrame(b)) ? NSOrderedAscending : NSOrderedDescending;
                }];
                // The glass bar stacks two buttons on each tab: one a tab, by where it sits.
                for (UIView *button in buttons) {
                    if (items.count && fabs(CGRectGetMidX(screenFrame(button)) - CGRectGetMidX(screenFrame(items.lastObject))) < 4) continue;
                    NSUInteger i = items.count;
                    [items addObject:button];
                    [titles addObject:i < barItems.count ? barItems[i].title ?: button.accessibilityLabel ?: @"" : button.accessibilityLabel ?: @""];
                }
            }
        } else {
            for (UIView *item in SGRowIn(bar).arrangedSubviews) {
                if (!isShown(item)) continue;
                __block NSString *title = item.accessibilityLabel;
                SGForEachView(item, ^(UIView *v) {
                    if (!title.length && textOf(v).length) title = textOf(v);
                });
                [items addObject:item];
                [titles addObject:title ?: @""];
            }
        }
        return items;
    }
    return @[];
}

// The largest scroll view shown in the page in front, the page's own list; the key window's when there is no page.
static UIScrollView *mainScrollView(void) {
    UIView *front = frontView();
    // A table page's view is its list.
    if ([front isKindOfClass:UIScrollView.class] && isShown(front)) return (UIScrollView *)front;
    __block UIScrollView *best = nil;
    __block CGFloat bestArea = 0;
    SGForEachView(front ?: keyWindow(), ^(UIView *view) {
        if (![view isKindOfClass:UIScrollView.class] || !isShown(view)) return;
        CGRect frame = screenFrame(view);
        if (frame.size.width * frame.size.height > bestArea) {
            bestArea = frame.size.width * frame.size.height;
            best = (UIScrollView *)view;
        }
    });
    return best;
}

static CGPoint clampedOffset(UIScrollView *scroll, CGPoint offset) {
    UIEdgeInsets inset = scroll.adjustedContentInset;
    CGFloat maxX = MAX(-inset.left, scroll.contentSize.width + inset.right - scroll.bounds.size.width);
    CGFloat maxY = MAX(-inset.top, scroll.contentSize.height + inset.bottom - scroll.bounds.size.height);
    return CGPointMake(MIN(MAX(offset.x, -inset.left), maxX), MIN(MAX(offset.y, -inset.top), maxY));
}

#pragma mark - commands

typedef NSDictionary *(^SGCommand)(NSDictionary *p);

// The log number when the last command that does something began: a log wait looks from there, so
// `player.more` and then `wait log=...` sees a line that came before the wait did.
static uint64_t sg_actionSeq;

static NSDictionary<NSString *, SGCommand> *commands(void) {
    static NSDictionary<NSString *, SGCommand> *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        all = @{
            @"tap" : ^NSDictionary *(NSDictionary *p) {
                return touchAt(target(p), 0.08);
            },
            // during=tree: the screen's tree read halfway through the hold, while the finger is still down (for the
            // style engine's :pressed rules), returned as "during".
            @"longpress" : ^NSDictionary *(NSDictionary *p) {
                NSTimeInterval duration = number(p, @"duration", 1.0);
                __block NSString *during = nil;
                if ([p[@"during"] isEqualToString:@"tree"]) {
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration / 2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        during = SGScreenTree();
                    });
                }
                NSMutableDictionary *result = [touchAt(target(p), duration) mutableCopy];
                if (during) result[@"during"] = during;
                return result;
            },
            @"swipe" : ^NSDictionary *(NSDictionary *p) {
                NSDictionary *start = p[@"from"] ? @{@"point" : [NSValue valueWithCGPoint:parsePoint(p[@"from"], @"from")]} : target(p);
                CGPoint from = [start[@"point"] CGPointValue];
                CGPoint to;
                if (p[@"to"]) {
                    to = parsePoint(p[@"to"], @"to");
                } else if (p[@"by"]) {
                    CGPoint by = parsePoint(p[@"by"], @"by");
                    to = CGPointMake(from.x + by.x, from.y + by.y);
                } else {
                    fail(@"swipe takes to=x,y or by=dx,dy");
                }
                BOOL drag = [p[@"drag"] boolValue];
                NSMutableDictionary *result = [finger(from, to, number(p, @"duration", drag ? 0.6 : 0.2), number(p, @"hold", drag ? 0.3 : 0)) mutableCopy];
                result[@"from"] = pair(from);
                result[@"to"] = pair(to);
                if (start[@"target"]) result[@"target"] = start[@"target"];
                return result;
            },
            @"scroll" : ^NSDictionary *(NSDictionary *p) {
                if (!p[@"by"]) fail(@"scroll takes by=dx,dy");
                CGPoint by = parsePoint(p[@"by"], @"by");
                return onMain(^id {
                    UIView *view = nil;
                    if (hasSelector(p)) {
                        view = require(p, nil);
                    } else if (p[@"at"]) {
                        CGPoint at = parsePoint(p[@"at"], @"at");
                        UIWindow *window = windowAt(at);
                        view = [window hitTest:[window convertPoint:at fromWindow:nil] withEvent:nil];
                    } else {
                        view = mainScrollView();
                    }
                    while (view && ![view isKindOfClass:UIScrollView.class]) view = view.superview;
                    if (!view) fail(@"no scroll view there");
                    UIScrollView *scroll = (UIScrollView *)view;
                    CGPoint before = scroll.contentOffset;
                    CGPoint after = clampedOffset(scroll, CGPointMake(before.x + by.x, before.y + by.y));
                    [scroll setContentOffset:after animated:[p[@"animated"] boolValue]];
                    return @{@"scrollView" : describe(scroll), @"before" : pair(before), @"after" : pair(after)};
                });
            },
            @"type" : ^NSDictionary *(NSDictionary *p) {
                NSString *text = p[@"text"] ?: p[@"arg"];
                if (!text) fail(@"type takes the text");
                return onMain(^id {
                    UIView *responder = firstResponder();
                    if (![responder conformsToProtocol:@protocol(UIKeyInput)]) fail(@"nothing takes typing: tap a text field first");
                    [(id<UIKeyInput>)responder insertText:text];
                    return @{@"into" : describe(responder)};
                });
            },
            @"find" : ^NSDictionary *(NSDictionary *p) {
                if (!hasSelector(p)) fail(@"find takes id, label, text or class");
                return onMain(^id {
                    NSMutableArray *views = [NSMutableArray array];
                    NSArray<UIView *> *found = findAll(p, nil);
                    for (NSUInteger i = 0; i < found.count && i < 100; i++) {
                        NSMutableDictionary *d = [describe(found[i]) mutableCopy];
                        d[@"index"] = @(i);
                        [views addObject:d];
                    }
                    return @{@"count" : @(found.count), @"views" : views};
                });
            },
            // the accessibility elements under a view (SwiftUI draws text no tree shows): label, value, traits, frame
            @"ax" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    NSMutableArray *out = [NSMutableArray array];
                    __block void (^walk)(id, NSInteger);
                    __block __weak void (^weakWalk)(id, NSInteger);
                    walk = ^(id e, NSInteger depth) {
                        if (out.count > 400 || depth > 40) return;
                        NSString *label = [e accessibilityLabel], *value = [e accessibilityValue];
                        BOOL isElement = [e isAccessibilityElement];
                        if (isElement || label.length) {
                            CGRect f = [e accessibilityFrame];
                            [out addObject:[NSString stringWithFormat:@"%*s%@ el=%d \"%@\" val=\"%@\" traits=%llx {%.0f,%.0f,%.0f,%.0f} acts=%lu",
                                (int)depth, "", NSStringFromClass([e class]), isElement, label ?: @"", value ?: @"",
                                (unsigned long long)[e accessibilityTraits], f.origin.x, f.origin.y, f.size.width, f.size.height,
                                (unsigned long)[[e accessibilityCustomActions] count]]];
                        }
                        NSInteger n = [e accessibilityElementCount];
                        if (n != NSNotFound && n > 0) {
                            for (NSInteger i = 0; i < n; i++) weakWalk([e accessibilityElementAtIndex:i], depth + 1);
                        } else if ([e isKindOfClass:UIView.class]) {
                            for (UIView *sub in ((UIView *)e).subviews) weakWalk(sub, depth + 1);
                        }
                    };
                    weakWalk = walk;
                    // force=1 turns on (force=0 off) the app's accessibility the way automation does, so SwiftUI builds its elements
                    if (p[@"force"]) {
                        Boolean want = [p[@"force"] boolValue];
                        void *ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
                        void (*on)(Boolean) = ax ? (void (*)(Boolean))dlsym(ax, "_AXSApplicationAccessibilitySetEnabled") : NULL;
                        void (*auto_)(Boolean) = ax ? (void (*)(Boolean))dlsym(ax, "_AXSSetAutomationEnabled") : NULL;
                        if (on) on(want);
                        if (auto_) auto_(want);
                        [out addObject:[NSString stringWithFormat:@"force: lib %d on %d automation %d", ax != NULL, on != NULL, auto_ != NULL]];
                    }
                    UIView *root = hasSelector(p) ? require(p, nil) : keyWindow();
                    walk(root, 0);
                    return @{@"count" : @(out.count), @"elements" : out};
                });
            },
            // a class's or protocol's methods and properties, from the runtime: name= (a class or protocol), meta=1 for class methods
            @"objc" : ^NSDictionary *(NSDictionary *p) {
                NSString *name = p[@"name"] ?: p[@"arg"];
                NSMutableArray *out = [NSMutableArray array];
                Class cls = NSClassFromString(name);
                if (cls) {
                    [out addObject:[NSString stringWithFormat:@"class %@ : %@", name, NSStringFromClass(class_getSuperclass(cls))]];
                    unsigned n = 0;
                    Protocol * __unsafe_unretained *protos = class_copyProtocolList(cls, &n);
                    for (unsigned i = 0; i < n; i++) [out addObject:[NSString stringWithFormat:@"<%s>", protocol_getName(protos[i])]];
                    free(protos);
                    objc_property_t *props = class_copyPropertyList(cls, &n);
                    for (unsigned i = 0; i < n; i++) [out addObject:[NSString stringWithFormat:@"@property %s %s", property_getName(props[i]), property_getAttributes(props[i])]];
                    free(props);
                    Ivar *ivars = class_copyIvarList(cls, &n);
                    for (unsigned i = 0; i < n; i++) [out addObject:[NSString stringWithFormat:@"ivar %s %s", ivar_getName(ivars[i]), ivar_getTypeEncoding(ivars[i]) ?: ""]];
                    free(ivars);
                    Method *methods = class_copyMethodList([p[@"meta"] boolValue] ? object_getClass(cls) : cls, &n);
                    for (unsigned i = 0; i < n; i++) [out addObject:[NSString stringWithFormat:@"- %s %s", sel_getName(method_getName(methods[i])), method_getTypeEncoding(methods[i]) ?: ""]];
                    free(methods);
                }
                Protocol *proto = NSProtocolFromString(name);
                if (proto) {
                    [out addObject:[NSString stringWithFormat:@"protocol %@", name]];
                    for (int req = 1; req >= 0; req--) for (int inst = 1; inst >= 0; inst--) {
                        unsigned n = 0;
                        struct objc_method_description *d = protocol_copyMethodDescriptionList(proto, req, inst, &n);
                        for (unsigned i = 0; i < n; i++) [out addObject:[NSString stringWithFormat:@"%s%s %s %s", req ? "" : "@optional ", inst ? "-" : "+", sel_getName(d[i].name), d[i].types ?: ""]];
                        free(d);
                    }
                    unsigned n = 0;
                    objc_property_t *props = protocol_copyPropertyList(proto, &n);
                    for (unsigned i = 0; i < n; i++) [out addObject:[NSString stringWithFormat:@"@property %s %s", property_getName(props[i]), property_getAttributes(props[i])]];
                    free(props);
                }
                if (!cls && !proto) fail(@"no class or protocol named %@", name);
                return @{@"lines" : out};
            },
            @"state" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    NSMutableArray<NSString *> *path = [NSMutableArray array], *presented = [NSMutableArray array];
                    UIViewController *top = topController(path, presented);
                    NSMutableDictionary *d = [NSMutableDictionary dictionary];
                    d[@"top"] = top ? NSStringFromClass(top.class) : [NSNull null];
                    if (top.title.length) d[@"topTitle"] = top.title;
                    d[@"controllers"] = path;
                    d[@"presented"] = presented;
                    d[@"menu"] = @((BOOL)(shownMenu() != nil));
                    d[@"player"] = @(playerShown());
                    d[@"nowPlaying"] = nowPlaying() ?: [NSNull null];
                    // the accessibility settings the style engine follows (@media, the automatic fallbacks)
                    d[@"a11y"] = @{@"reduceTransparency" : @(UIAccessibilityIsReduceTransparencyEnabled()),
                                   @"reduceMotion" : @(UIAccessibilityIsReduceMotionEnabled()),
                                   @"increaseContrast" : @(UIAccessibilityDarkerSystemColorsEnabled()),
                                   @"boldText" : @(UIAccessibilityIsBoldTextEnabled()),
                                   @"textSize" : UIApplication.sharedApplication.preferredContentSizeCategory ?: @""};
                    d[@"appState"] = @(UIApplication.sharedApplication.applicationState);   // 0 active, 1 inactive, 2 background
                    UIView *responder = firstResponder();
                    if (responder) d[@"firstResponder"] = NSStringFromClass(responder.class);
                    d[@"keyWindow"] = NSStringFromClass(keyWindow().class) ?: [NSNull null];
                    d[@"logSeq"] = @(SGLogLastSeq());
                    return d;
                });
            },
            @"screenshot" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    UIWindow *key = keyWindow();
                    if (!key) fail(@"no window");
                    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
                    if (p[@"scale"]) format.scale = [p[@"scale"] doubleValue];
                    // Every window, lowest level first, so a menu in a window of its own is in the picture.
                    NSArray<UIWindow *> *all = [windows() sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
                        return a.windowLevel < b.windowLevel ? NSOrderedAscending : a.windowLevel > b.windowLevel ? NSOrderedDescending : NSOrderedSame;
                    }];
                    // The display, not the key window: Pod puts Spotify's window in a small screen under a face window of
                    // its own, and the picture was that screen alone (702x888 at 2x).
                    CGRect display = key.windowScene ? key.windowScene.coordinateSpace.bounds : key.bounds;
                    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithBounds:display format:format];
                    NSData *png = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) {
                        for (UIWindow *window in all) {
                            // The keyboard is drawn by another process: its window draws as a white sheet over all.
                            NSString *name = NSStringFromClass(window.class);
                            if (window.hidden || window.alpha < 0.01 || [name containsString:@"Keyboard"] || [name containsString:@"TextEffects"]) continue;
                            [window drawViewHierarchyInRect:window.frame afterScreenUpdates:NO];
                        }
                    }];
                    return @{@"png" : [png base64EncodedStringWithOptions:0], @"size" : pair(CGPointMake(display.size.width * format.scale, display.size.height * format.scale))};
                });
            },
            @"log" : ^NSDictionary *(NSDictionary *p) {
                uint64_t last = SGLogLastSeq();
                uint64_t since = p[@"since"] ? (uint64_t)[p[@"since"] longLongValue] : (last > 100 ? last - 100 : 0);
                return @{@"lines" : SGLogRecent(since), @"last" : @(last)};
            },
            @"wait" : ^NSDictionary *(NSDictionary *p) {
                NSTimeInterval timeout = number(p, @"timeout", 5);
                NSDate *start = NSDate.date;
                BOOL gone = [p[@"gone"] boolValue];
                if (!p[@"log"] && !hasSelector(p) && !p[@"menu"]) fail(@"wait takes log=text, menu=1, or a view by id, label, text or class");
                uint64_t since = p[@"since"] ? (uint64_t)[p[@"since"] longLongValue] : sg_actionSeq;
                while (YES) {
                    if (p[@"log"]) {
                        for (NSDictionary *line in SGLogRecent(since)) {
                            if ([line[@"text"] containsString:p[@"log"]]) return @{@"line" : line, @"after" : @(-start.timeIntervalSinceNow)};
                        }
                    } else {
                        NSDictionary *seen = onMain(^id {
                            UIView *view = p[@"menu"] ? shownMenu() : pick(p, nil);
                            if (view && !isShown(view)) view = nil;
                            if (gone) return view ? nil : @{};
                            return view ? describe(view) : nil;
                        });
                        if (seen) return @{@"view" : seen.count ? seen : [NSNull null], @"after" : @(-start.timeIntervalSinceNow)};
                    }
                    if (-start.timeIntervalSinceNow > timeout) {
                        if (p[@"log"]) fail(@"no log line with \"%@\" within %.1f s", p[@"log"], timeout);
                        NSString *what = p[@"menu"] ? @"the menu" : selectorText(p);
                        fail(@"%@ %@ after %.1f s", what, gone ? @"still shown" : @"not shown", timeout);
                    }
                    pause_(0.1);
                }
            },
            @"player.open" : ^NSDictionary *(NSDictionary *p) {
                NSDictionary *where = onMain(^id {
                    if (playerShown()) return @{};
                    UIView *bar = controllerView(kBarClass);
                    if (!bar) fail(@"no now playing bar shown");
                    // Left of the middle: the artwork and the title, away from the bar's buttons.
                    CGRect frame = screenFrame(bar);
                    return @{@"point" : [NSValue valueWithCGPoint:CGPointMake(CGRectGetMinX(frame) + frame.size.width * 0.3, CGRectGetMidY(frame))],
                             @"target" : describe(bar)};
                });
                if (!where.count) return @{@"note" : @"the player was already open"};
                return touchAt(where, 0.08);
            },
            @"player.close" : ^NSDictionary *(NSDictionary *p) {
                NSDictionary *where = onMain(^id {
                    for (NSString *identifier in @[@"now-playing-minimize-button", @"mobile-nowplaying-close-button"]) {
                        UIView *button = pick(@{@"id" : identifier}, nil);
                        if (button) return @{@"point" : [NSValue valueWithCGPoint:screenCenter(button)], @"target" : describe(button)};
                    }
                    if (!playerShown()) return @{};
                    fail(@"the player is open but its down arrow is not found");
                });
                if (!where.count) return @{@"note" : @"the player was not open"};
                return touchAt(where, 0.08);
            },
            @"player.more" : ^NSDictionary *(NSDictionary *p) {
                NSDictionary *where = onMain(^id {
                    Class player = NSClassFromString(kPlayerClass);
                    UIView *more = nil;
                    for (UIView *view in findAll(@{@"id" : @"Context menu"}, nil)) {
                        if (isShown(view) && insideController(view, player)) more = view;
                    }
                    if (!more) fail(@"%@", playerShown() ? @"the player's ⋯ (id=Context menu) is not shown" : @"the player is not open (player.open)");
                    return @{@"point" : [NSValue valueWithCGPoint:screenCenter(more)], @"target" : describe(more)};
                });
                return touchAt(where, 0.08);
            },
            @"menu.pick" : ^NSDictionary *(NSDictionary *p) {
                NSString *title = p[@"title"] ?: p[@"arg"];
                if (!title) fail(@"menu.pick takes the row's title");
                NSDictionary *where = onMain(^id {
                    if (!shownMenu()) fail(@"no menu is up");
                    UIView *row = titled(title, ^BOOL(UIView *v) { return insideMenu(v); });
                    if (!row) fail(@"the menu has no row \"%@\"", title);
                    return @{@"point" : [NSValue valueWithCGPoint:screenCenter(row)], @"target" : describe(row)};
                });
                return touchAt(where, 0.08);
            },
            // `seek 42` goes to 42 s; `seek --by -15` moves by 15 s back, the way Spotify's relative seeks do.
            @"seek" : ^NSDictionary *(NSDictionary *p) {
                double seconds = [(p[@"seconds"] ?: p[@"arg"]) doubleValue];
                NSString *by = p[@"by"];
                return onMain(^id {
                    id player = requirePlayer();
                    SEL relative = NSSelectorFromString(@"seekTo:relative:");
                    if (by && ![player respondsToSelector:relative]) fail(@"this player has no relative seek");
                    // Spotify's `relative`, as measured on 9.1.90: 0 from the start, 1 from the end, 2 from where it plays.
                    if (by) ((id (*)(id, SEL, double, long long))objc_msgSend)(player, relative, by.doubleValue, 2);
                    else [player seekTo:seconds];
                    return by ? @{@"by" : @(by.doubleValue)} : @{@"seconds" : @(seconds)};
                });
            },
            // Playback speed, 1 when normal: speed 1.5.
            @"speed" : ^NSDictionary *(NSDictionary *p) {
                double speed = [(p[@"value"] ?: p[@"arg"]) doubleValue];
                if (speed <= 0) fail(@"speed takes a rate, 1 when normal");
                return onMain(^id {
                    SGSetPlayerSpeed(speed);
                    return @{@"speed" : @(SGPlayerSpeed())};
                });
            },
            @"play" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    [requirePlayer() resume:nil];
                    return @{};
                });
            },
            @"pause" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    [requirePlayer() pause:nil];
                    return @{};
                });
            },
            @"next" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    [requirePlayer() skipToNextTrackWithOptions:nil];
                    return @{};
                });
            },
            @"tab" : ^NSDictionary *(NSDictionary *p) {
                NSString *which = p[@"title"] ?: p[@"index"] ?: p[@"arg"];
                if (!which) fail(@"tab takes an index (0 is the leading tab) or a title");
                NSDictionary *where = onMain(^id {
                    NSMutableArray<NSString *> *titles = [NSMutableArray array];
                    NSArray<UIView *> *items = tabItems(titles);
                    if (!items.count) fail(@"no tab bar shown");
                    NSUInteger index = [titles indexOfObjectPassingTest:^BOOL(NSString *t, NSUInteger i, BOOL *stop) { return same(t, which, NO); }];
                    if (index == NSNotFound && !p[@"title"] && [which rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound) {
                        index = (NSUInteger)which.integerValue;
                    }
                    if (index == NSNotFound || index >= items.count) fail(@"no tab %@; the tabs are %@", which, [titles componentsJoinedByString:@", "]);
                    return @{@"point" : [NSValue valueWithCGPoint:screenCenter(items[index])], @"target" : describe(items[index]), @"tabs" : titles};
                });
                NSMutableDictionary *result = [touchAt(where, 0.08) mutableCopy];
                result[@"tabs"] = where[@"tabs"];
                return result;
            },
            // One of the settings, for a test that needs a setting changed and Spotify relaunched rather than
            // a picker driven: --key spotifyglass.x --value 6 (a whole number), or --text for a string, or --remove 1.
            @"pref" : ^NSDictionary *(NSDictionary *p) {
                NSString *key = p[@"key"];
                if (![key hasPrefix:@"spotifyglass."]) fail(@"pref takes --key spotifyglass.<name>");
                NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
                if (p[@"remove"]) [store removeObjectForKey:key];
                else if (p[@"json"]) {
                    id value = [NSJSONSerialization JSONObjectWithData:[p[@"json"] dataUsingEncoding:NSUTF8StringEncoding] options:NSJSONReadingFragmentsAllowed error:nil];
                    if (!value) fail(@"pref json= is not JSON");
                    [store setObject:value forKey:key];
                }
                else if (p[@"bool"]) [store setBool:[p[@"bool"] boolValue] forKey:key];
                else if (p[@"text"]) [store setObject:p[@"text"] forKey:key];
                else if (p[@"value"]) [store setInteger:[p[@"value"] integerValue] forKey:key];
                return @{@"key" : key, @"now" : [store objectForKey:key] ?: [NSNull null]};
            },
            // The style engine's Reload theme row, waited for: the new status and the reload's problems.
            // Mod Settings' "Use <theme>", without its page: themes drawn in their own frame (Pod's iPod) take no taps
            // from here. SGUseTheme lives in App, above this layer, so it is found by name. Restart after it.
            // A changed source file taken into the running app (Live.m); scripts/live.py writes the job.
            @"live" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id { return SGLivePatch(p[@"job"] ?: p[@"arg"]); });
            },
            @"probe" : ^NSDictionary *(NSDictionary *p) { return onMain(^id { return SGProbe(p); }); },
            // FLEX's toolbar off the screen.
            @"flex.hide" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    id manager = [objc_getClass("FLEXManager") valueForKey:@"sharedManager"];
                    if ([manager respondsToSelector:NSSelectorFromString(@"hideExplorer")]) ((void (*)(id, SEL))objc_msgSend)(manager, NSSelectorFromString(@"hideExplorer"));
                    return @{@"found" : @(manager != nil)};
                });
            },
            @"theme.use" : ^NSDictionary *(NSDictionary *p) {
                NSString *name = p[@"name"] ?: p[@"arg"];
                if (!name.length) fail(@"theme.use takes the theme's name");
                void (*use)(NSString *) = (void (*)(NSString *))dlsym(RTLD_DEFAULT, "SGUseTheme");
                if (!use) fail(@"SGUseTheme is not in this build");
                return onMain(^id {   // off main it stopped half way, the old theme gone and the new one not in (2026-12-19)
                    use(name);
                    return @{@"asked" : name};
                });
            },
            // Pod's wheel (Redesigned/Pod/Pod.x), pressed through the face's own methods, found at runtime:
            // button=menu|prev|next|play|select|hold, or turn=n (the ring, n steps, minus goes up). Always returns the
            // face's state: menu shown and its row, player shown.
            @"pod" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    UIView *face = nil;
                    for (UIWindow *window in windows())
                        if ([NSStringFromClass(window.class) isEqualToString:@"SGRPodWindow"]) face = [window valueForKey:@"face"];
                    if (!face) fail(@"no Pod face: the theme in use is not Pod");
                    NSString *button = p[@"button"] ?: p[@"arg"];
                    if (p[@"turn"]) {
                        ((void (*)(id, SEL, NSInteger))objc_msgSend)(face, NSSelectorFromString(@"turn:"), [p[@"turn"] integerValue]);
                    } else if ([button isEqualToString:@"select"] || [button isEqualToString:@"hold"]) {
                        ((void (*)(id, SEL))objc_msgSend)(face, NSSelectorFromString(button));
                    } else if (button) {
                        if (![@[@"menu", @"prev", @"next", @"play"] containsObject:button]) fail(@"button is menu, prev, next, play, select or hold");
                        ((void (*)(id, SEL, id))objc_msgSend)(face, NSSelectorFromString(@"press:"), button);
                    }
                    return @{@"menuShown" : [face valueForKey:@"menuShown"], @"menuRow" : [face valueForKey:@"menuRow"],
                             @"playerShown" : [face valueForKey:@"playerShown"]};
                });
            },
            @"open" : ^NSDictionary *(NSDictionary *p) {
                // A spotify: link handed to the app delegate as a tapped link arrives: reaches an album or artist page
                // the walk needs without finding it on screen.
                NSURL *url = [NSURL URLWithString:p[@"uri"] ?: p[@"arg"] ?: @""];
                if (!url.scheme.length) fail(@"open takes uri=spotify:album:...");
                // on the main queue: Spotify's link handler asserts it (the Mac copy stopped on dispatch_assert_queue)
                NSNumber *taken = onMain(^id {
                    UIApplication *app = UIApplication.sharedApplication;
                    id<UIApplicationDelegate> delegate = app.delegate;
                    return @([delegate respondsToSelector:@selector(application:openURL:options:)]
                             && [delegate application:app openURL:url options:@{}]);
                });
                return @{@"uri" : url.absoluteString, @"taken" : taken};
            },
            @"style.reload" : ^NSDictionary *(NSDictionary *p) {
                dispatch_semaphore_t finished = dispatch_semaphore_create(0);
                __block BOOL swapped = NO;
                SGStyleReload(^(BOOL ok) {
                    swapped = ok;
                    dispatch_semaphore_signal(finished);
                });
                if (dispatch_semaphore_wait(finished, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC))) fail(@"the reload did not finish in 5 s");
                return onMain(^id {
                    return @{@"swapped" : @(swapped), @"status" : SGStyleStatus(), @"problems" : SGStyleProblems()};
                });
            },
            // The tab container's children in order, each with its controllers (root first) and which is selected.
            // profile seconds=5 every=2: where the main thread's time goes (Diagnostics/SGHangSampler.m)
            @"profile" : ^NSDictionary *(NSDictionary *p) {
                if (NSThread.isMainThread) fail(@"profile cannot run on the main thread");
                dispatch_sync(dispatch_get_main_queue(), ^{ SGHangSamplerStart(@"profile", 0.1); });
                return SGProfileMainThread(MIN(30, number(p, @"seconds", 5)), number(p, @"every", 2));
            },
            @"tabs.probe" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    UIViewController *container = findController(keyWindow().rootViewController, @"NavigationUI_TabBarImpl.TabBarContainerImpl");
                    if (!container) fail(@"no TabBarContainerImpl");
                    id selected = [container respondsToSelector:@selector(selectedViewController)] ? [container valueForKey:@"selectedViewController"] : nil;
                    NSMutableArray *tabs = [NSMutableArray array];
                    for (UIViewController *child in container.childViewControllers) {
                        NSMutableDictionary *t = [NSMutableDictionary dictionaryWithDictionary:@{@"class" : NSStringFromClass(child.class), @"selected" : @(child == selected)}];
                        if ([child isKindOfClass:UINavigationController.class]) {
                            NSArray *stack = ((UINavigationController *)child).viewControllers;
                            NSMutableArray *names = [NSMutableArray array];
                            for (UIViewController *c in stack) [names addObject:NSStringFromClass(c.class)];
                            t[@"stack"] = names;
                            if (stack.count) t[@"root"] = controllerClasses(stack.firstObject, 4);
                        }
                        [tabs addObject:t];
                    }
                    return @{@"container" : NSStringFromClass(container.class), @"selectedClass" : selected ? NSStringFromClass([selected class]) : NSNull.null, @"tabs" : tabs};
                });
            },
            // Views whose identifier starts with `prefix`: their own isHighlighted/isSelected and those of the
            // nearest UIControl or cell above them, for `:pressed` and `:selected`.
            @"states.probe" : ^NSDictionary *(NSDictionary *p) {
                NSString *prefix = p[@"prefix"] ?: p[@"arg"];
                if (!prefix.length) fail(@"states.probe takes an identifier prefix");
                return onMain(^id {
                    NSMutableArray<UIView *> *views = [NSMutableArray array];
                    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                        if ([scene isKindOfClass:UIWindowScene.class]) for (UIWindow *w in ((UIWindowScene *)scene).windows) collectViews(w, prefix, views);
                    }
                    NSMutableArray *out = [NSMutableArray array];
                    for (UIView *v in views) {
                        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:stateOf(v)];
                        d[@"id"] = v.accessibilityIdentifier;
                        for (UIView *up = v.superview; up; up = up.superview) {
                            if ([up isKindOfClass:UIControl.class] || [up isKindOfClass:UICollectionViewCell.class] || [up isKindOfClass:UITableViewCell.class]) {
                                d[@"host"] = stateOf(up);
                                break;
                            }
                        }
                        [out addObject:d];
                    }
                    return @{@"count" : @(out.count), @"views" : out};
                });
            },
            // Theme files for the style engine's phone tests over the remote link, where USB file pushes are not
            // available: write one .css into Themes/current, or empty the folder. Nothing outside it is touched.
            @"style.put" : ^NSDictionary *(NSDictionary *p) {
                // text= for a sheet; b64= (with append=1 for the next chunks) for an asset under assets/ (a font, a picture)
                NSString *name = p[@"name"], *text = p[@"text"], *b64 = p[@"b64"];
                NSRegularExpression *safe = [NSRegularExpression regularExpressionWithPattern:@"^(assets/)?[A-Za-z0-9_.-]+\\.(css|ttf|otf|png|jpg|jpeg|json)$" options:0 error:nil];
                if (!name || [name containsString:@".."] || ![safe firstMatchInString:name options:0 range:NSMakeRange(0, name.length)]) fail(@"style.put takes name=<file>.css or name=assets/<file>");
                if (!text && !b64) fail(@"style.put takes text= or b64=");
                NSURL *file = [SGStyleFolder() URLByAppendingPathComponent:name];
                [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
                NSData *data = text ? [text dataUsingEncoding:NSUTF8StringEncoding] : [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
                if (!data) fail(@"b64= is not base64");
                if ([p[@"append"] boolValue] && [NSFileManager.defaultManager fileExistsAtPath:file.path]) {
                    NSFileHandle *h = [NSFileHandle fileHandleForWritingToURL:file error:nil];
                    [h seekToEndOfFile];
                    [h writeData:data];
                    [h closeFile];
                } else if (![data writeToURL:file atomically:YES]) {
                    fail(@"could not write %@", name);
                }
                NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil];
                return @{@"wrote" : name, @"bytes" : attrs[NSFileSize] ?: @(data.length)};
            },
            // Installs a .spotifriedtheme package given as text= (the route a file opened from Files takes, Core/Style/
            // SGThemePackage.h), and exports the current folder as one (its JSON back, for checking).
            @"style.install" : ^NSDictionary *(NSDictionary *p) {
                NSString *text = p[@"text"];
                if (!text.length) fail(@"style.install takes text=<package JSON>");
                __block NSString *why = nil;
                __block BOOL ok = NO;
                onMain(^id { ok = SGStyleInstallPackage([text dataUsingEncoding:NSUTF8StringEncoding], &why); return nil; });
                if (!ok) fail(@"%@", why ?: @"not installed");
                return @{@"installed" : @YES};
            },
            @"style.export" : ^NSDictionary *(NSDictionary *p) {
                NSURL *file = onMain(^id { return SGStyleExportPackage(p[@"name"] ?: @"Exported"); });
                NSString *text = file ? [NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:nil] : nil;
                if (!text) fail(@"nothing to export (no styles.css)");
                return @{@"file" : file.lastPathComponent, @"bytes" : @(text.length), @"package" : text};
            },
            @"style.clear" : ^NSDictionary *(NSDictionary *p) {
                NSURL *folder = SGStyleFolder();
                NSMutableArray *removed = [NSMutableArray array];
                for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil]) {
                    if ([NSFileManager.defaultManager removeItemAtURL:file error:nil]) [removed addObject:file.lastPathComponent];
                }
                return @{@"removed" : removed};
            },
            @"style.list" : ^NSDictionary *(NSDictionary *p) {
                NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:SGStyleFolder() includingPropertiesForKeys:nil options:0 error:nil];
                return @{@"files" : [files valueForKey:@"lastPathComponent"] ?: @[]};
            },
            // Read-only: a view found the way tap finds one (id=, text=, class= ... or at=), with the values of the key
            // paths in keys= (comma separated, e.g. keys=layer.shadowOpacity,layer.cornerRadius,highlighted), its class
            // chain and its view controller. For probing without a new build; reads only, never sets.
            @"inspect" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    UIView *view = nil;
                    if (p[@"at"]) {
                        CGPoint at = parsePoint(p[@"at"], @"at");
                        UIWindow *window = windowAt(at);
                        view = [window hitTest:[window convertPoint:at fromWindow:nil] withEvent:nil];
                    } else {
                        view = require(p, frontView());
                    }
                    if (!view) fail(@"no view there");
                    NSMutableDictionary *values = [NSMutableDictionary dictionary];
                    for (NSString *key in [p[@"keys"] ?: @"" componentsSeparatedByString:@","]) {
                        if (!key.length) continue;
                        @try {
                            id v = [view valueForKeyPath:key];
                            values[key] = v ? [v description] : @"nil";
                        } @catch (NSException *e) {
                            values[key] = [@"! " stringByAppendingString:e.reason ?: e.name];
                        }
                    }
                    NSMutableArray *chain = [NSMutableArray array];
                    for (Class c = view.class; c && chain.count < 8; c = class_getSuperclass(c)) [chain addObject:NSStringFromClass(c)];
                    UIResponder *r = view;
                    while (r && ![r isKindOfClass:UIViewController.class]) r = r.nextResponder;
                    return @{@"target" : describe(view), @"classes" : chain, @"controller" : r ? NSStringFromClass(r.class) : NSNull.null, @"values" : values};
                });
            },
            // A setting as the app reads it: the theme's value (SGThemeSettingValue) and the stored one.
            @"setting" : ^NSDictionary *(NSDictionary *p) {
                NSString *key = p[@"key"] ?: p[@"arg"];
                if (!key.length) fail(@"setting takes key=");
                id theme = SGThemeSettingValue(key), stored = [NSUserDefaults.standardUserDefaults objectForKey:key];
                return @{@"key" : key, @"theme" : theme ? [theme description] : NSNull.null, @"stored" : stored ? [stored description] : NSNull.null};
            },
            @"settings.open" : ^NSDictionary *(NSDictionary *p) {
                return onMain(^id {
                    UIViewController *top = topController([NSMutableArray array], [NSMutableArray array]);
                    SGOpenModSettings(top.viewIfLoaded ?: keyWindow());
                    return @{};
                });
            },
            @"settings.page" : ^NSDictionary *(NSDictionary *p) {
                NSString *title = p[@"title"] ?: p[@"arg"];
                if (!title) fail(@"settings.page takes the row's title");
                NSDictionary *where = onMain(^id {
                    UIView *row = titled(title, nil);
                    UIScrollView *list = mainScrollView();
                    // Down the page a screen at a time until the row is laid out.
                    if (!row && list) {
                        CGPoint offset = clampedOffset(list, CGPointMake(list.contentOffset.x, -CGFLOAT_MAX));
                        for (NSUInteger step = 0; step < 50 && !row; step++) {
                            [list setContentOffset:offset animated:NO];
                            [list layoutIfNeeded];
                            row = titled(title, nil);
                            CGPoint next = clampedOffset(list, CGPointMake(offset.x, offset.y + list.bounds.size.height * 0.6));
                            if (CGPointEqualToPoint(next, offset)) break;
                            offset = next;
                        }
                    }
                    if (!row) fail(@"no row \"%@\" on this page", title);
                    if (list && [row isDescendantOfView:list]) {
                        CGRect frame = [row convertRect:row.bounds toView:list];
                        CGPoint offset = clampedOffset(list, CGPointMake(list.contentOffset.x, CGRectGetMidY(frame) - list.bounds.size.height / 2));
                        [list setContentOffset:offset animated:NO];
                        [list layoutIfNeeded];
                    }
                    return @{@"point" : [NSValue valueWithCGPoint:screenCenter(row)], @"target" : describe(row)};
                });
                return touchAt(where, 0.08);
            },
        };
    });
    return all;
}

static NSSet<NSString *> *readOnly(void) {
    return [NSSet setWithArray:@[@"find", @"state", @"screenshot", @"log", @"wait", @"style.list", @"tabs.probe", @"states.probe", @"inspect", @"setting"]];
}

BOOL SGDriverHandles(NSString *command) {
    return commands()[command] != nil;
}

// The screen stays on while the driver is in use, so a test does not end on a locked phone: each command holds
// the idle timer off for kAwakeFor, and the phone locks as usual once the commands stop.
static const NSTimeInterval kAwakeFor = 600;

static void stayAwake(void) {
    static NSUInteger sg_awake;   // main queue only
    dispatch_async(dispatch_get_main_queue(), ^{
        NSUInteger mine = ++sg_awake;
        UIApplication.sharedApplication.idleTimerDisabled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAwakeFor * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (mine == sg_awake) UIApplication.sharedApplication.idleTimerDisabled = NO;
        });
    });
}

NSData *SGDriverRun(NSString *command, NSDictionary<NSString *, NSString *> *params) {
    stayAwake();
    NSMutableDictionary *answer = [NSMutableDictionary dictionaryWithObject:command forKey:@"cmd"];
    if (![readOnly() containsObject:command]) sg_actionSeq = SGLogLastSeq();
    @try {
        [answer addEntriesFromDictionary:commands()[command](params) ?: @{}];
        answer[@"ok"] = @YES;
    } @catch (NSException *exception) {
        answer[@"ok"] = @NO;
        answer[@"error"] = exception.reason ?: exception.name;
    }
    NSData *json = [NSJSONSerialization isValidJSONObject:answer] ? [NSJSONSerialization dataWithJSONObject:answer options:0 error:nil] : nil;
    if (!json) json = [NSJSONSerialization dataWithJSONObject:@{@"cmd" : command, @"ok" : @NO, @"error" : @"the answer was not JSON"} options:0 error:nil];
    return json;
}
#endif
