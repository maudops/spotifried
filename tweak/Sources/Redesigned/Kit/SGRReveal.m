#import "Core/SGCore.h"
#import "SGRReveal.h"
#import "SGRTokens.h"

const NSTimeInterval SGRRevealCap = 1.2;
// A curtain whose page has not said what it waits for by then is not one the redesign lays out.
static const NSTimeInterval kClaim = 0.25;
// The curtain fading off the page, which is whole under it by then.
static const NSTimeInterval kFade = 0.18;
// Above every layer Spotify puts on the page.
static const CGFloat kCurtainZ = 10000;

static char kRevealKey;

UIView *(*SGRRevealBackdrop)(void) = NULL;
UIImage *(*SGRRevealTapped)(void) = NULL;

@interface SGRRevealState : NSObject
@property (nonatomic, weak) UIView *curtain;
@property (nonatomic) SGRRevealPart awaited, arrived;
@property (nonatomic) CFTimeInterval raised;
@property (nonatomic) BOOL lifted;
// When each part arrived, for the log line that says what the page waited on.
@property (nonatomic, readonly) NSMutableDictionary<NSNumber *, NSNumber *> *arrivals;
@end
@implementation SGRRevealState
- (instancetype)init {
    if ((self = [super init])) _arrivals = [NSMutableDictionary dictionary];
    return self;
}
@end

static SGRRevealState *stateOf(UIView *page, BOOL create) {
    if (!page) return nil;
    SGRRevealState *state = objc_getAssociatedObject(page, &kRevealKey);
    if (!state && create) {
        state = [SGRRevealState new];
        objc_setAssociatedObject(page, &kRevealKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static NSArray<NSNumber *> *allParts(void) {
    return @[@(SGRRevealPicture), @(SGRRevealColor), @(SGRRevealHeader), @(SGRRevealList)];
}

static NSString *partName(SGRRevealPart part) {
    switch (part) {
        case SGRRevealPicture: return @"picture";
        case SGRRevealColor: return @"colour";
        case SGRRevealHeader: return @"header";
        case SGRRevealList: return @"list";
        default: return @"?";
    }
}

static NSString *partNames(SGRRevealPart parts) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSNumber *part in allParts()) {
        if (parts & part.unsignedIntegerValue) [names addObject:partName(part.unsignedIntegerValue)];
    }
    return names.count ? [names componentsJoinedByString:@", "] : @"nothing";
}

// "picture 0.04, colour 0.06, header 0.05, list 0.31": when each part came in, from the curtain going up.
static NSString *arrivalTimes(SGRRevealState *state) {
    NSMutableArray<NSString *> *times = [NSMutableArray array];
    for (NSNumber *part in allParts()) {
        NSNumber *at = state.arrivals[part];
        if (at) [times addObject:[NSString stringWithFormat:@"%@ %.2f", partName(part.unsignedIntegerValue), MAX(0, at.doubleValue - state.raised)]];
    }
    return times.count ? [times componentsJoinedByString:@", "] : @"no part in";
}

// The page by what the log can tell apart: a view controller's view by the controller.
static NSString *pageName(UIView *page) {
    UIResponder *owner = page.nextResponder;
    return NSStringFromClass([owner isKindOfClass:UIViewController.class] ? owner.class : page.class);
}

static void lift(UIView *page, SGRRevealState *state, NSString *why) {
    if (state.lifted) return;
    state.lifted = YES;
    UIView *curtain = state.curtain;
    SGTrace(@"reveal", @"%@ shown %.2f s after its first pass, %@ (%@)", pageName(page),
            CACurrentMediaTime() - state.raised, why, arrivalTimes(state));
    static NSUInteger logged;
    if (logged++ < 12) {
        SGLog(@"redesign reveal: %@ shown %.2f s after its first pass, %@ (%@)", pageName(page),
              CACurrentMediaTime() - state.raised, why, arrivalTimes(state));
    }
    if (!curtain) return;
    if (!curtain.window) { [curtain removeFromSuperview]; return; }
    curtain.userInteractionEnabled = NO;
    [UIView animateWithDuration:kFade delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ curtain.alpha = 0; } completion:^(BOOL finished) { [curtain removeFromSuperview]; }];
}

static void liftIfComplete(UIView *page, SGRRevealState *state) {
    if (state.lifted || !state.curtain || !state.awaited) return;
    if ((state.arrived & state.awaited) == state.awaited) lift(page, state, @"everything in");
}

UIView *SGRRevealCurtain(UIView *page) {
    SGRRevealState *state = stateOf(page, NO);
    return state.lifted ? nil : state.curtain;
}

void SGRRevealHold(UIView *page, SGRRevealPart parts) {
    SGRRevealState *state = stateOf(page, YES);
    if (!state || state.lifted) return;
    state.awaited |= parts;

    UIView *curtain = state.curtain;
    if (!curtain) {
        curtain = [[UIView alloc] initWithFrame:page.bounds];
        curtain.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        // The theme's background (SGRAmoled.x swaps the grey for it), under what the page is to be seen loading on.
        curtain.backgroundColor = SGRNeutralField();
        UIView *backdrop = SGRRevealBackdrop ? SGRRevealBackdrop() : nil;
        if (backdrop) {
            backdrop.frame = curtain.bounds;
            backdrop.autoresizingMask = curtain.autoresizingMask;
            [curtain addSubview:backdrop];
        }
        curtain.layer.zPosition = kCurtainZ;
        // Nothing under it is there to be touched yet.
        curtain.userInteractionEnabled = YES;
        curtain.accessibilityElementsHidden = YES;
        [page addSubview:curtain];
        state.curtain = curtain;
        state.raised = CACurrentMediaTime();

        __weak UIView *weakPage = page;
        __weak SGRRevealState *weakState = state;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kClaim * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weakPage && weakState && !weakState.awaited) lift(weakPage, weakState, @"claimed by nothing");
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(SGRRevealCap * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SGRRevealState *late = weakState;
            if (!weakPage || !late || late.lifted) return;
            lift(weakPage, late, [@"still without " stringByAppendingString:partNames(late.awaited & ~late.arrived)]);
        });
    }
    if (curtain.superview != page) [page addSubview:curtain];
    else if (page.subviews.lastObject != curtain) [page bringSubviewToFront:curtain];
    if (!CGRectEqualToRect(curtain.frame, page.bounds)) curtain.frame = page.bounds;
    liftIfComplete(page, state);
}

void SGRRevealMark(UIView *page, SGRRevealPart part) {
    SGRRevealState *state = stateOf(page, YES);
    if (!state || state.lifted || (state.arrived & part) == part) return;
    state.arrived |= part;
    state.arrivals[@(part)] = @(CACurrentMediaTime());
    liftIfComplete(page, state);
}

BOOL SGRRevealWaitsFor(UIView *page, SGRRevealPart part) {
    if (!page) return NO;
    SGRRevealState *state = stateOf(page, NO);
    return !state || (!state.lifted && (state.arrived & part) != part);
}

void SGRRevealBringToFront(UIView *page, UIView *view) {
    if (!page || view.superview != page) return;
    UIView *curtain = stateOf(page, NO).curtain;
    NSArray<UIView *> *subviews = page.subviews;
    if (curtain.superview != page) {
        if (subviews.lastObject != view) [page bringSubviewToFront:view];
        return;
    }
    NSUInteger count = subviews.count;
    if (count >= 2 && subviews[count - 1] == curtain && subviews[count - 2] == view) return;
    [page bringSubviewToFront:curtain];
    [page insertSubview:view belowSubview:curtain];
}

BOOL SGRRevealShowsText(UIView *root) {
    __block BOOL shows = NO;
    SGForEachView(root, ^(UIView *v) {
        if (shows || ![v isKindOfClass:UILabel.class] || v.hidden) return;
        NSString *text = ((UILabel *)v).text;
        shows = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length > 0;
    });
    return shows;
}
