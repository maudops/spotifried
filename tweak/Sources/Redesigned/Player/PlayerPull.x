// The swipe down that closes the player, every redesigned theme (owner, 2026-12-19: "fully rework it to be smooth and
// satisfying").
//
// Until 0.102.68 the morph (PlayerMorph.x) read where Spotify's animator had slid the player and drew round that a frame
// later, with the cover already on its way to the bar while the finger held it, and at the lift Spotify's eased slide took
// over at a speed of its own. Here the finger moves the player itself:
//
//   held      the whole player hangs from the point that was grabbed and goes where the finger goes, smaller the further
//             down, its corners round and the page coming up out of a dim behind it. Placed as the touch is handled, so it
//             is on screen with the finger and not a frame behind it.
//   let go    one spring with the finger's own speed takes everything (the sheet, the player, the cover out of it) into the
//             bar, or back up when Spotify calls the swipe off. Core Animation runs it, so a busy app cannot hold it up.
//
// Spotify keeps its transition: it decides and completes. Its animator is told to take as long as the spring.
#import <objc/runtime.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Player.h"
#import "PlayerPull.h"

static const CGFloat kRadius = 55;          // the player's corners while held
static const CGFloat kShrink = 0.16;        // how much smaller at the end of a long pull
static const CGFloat kSideways = 0.35;      // how much of the finger's way to the side the player goes along with
static const CGFloat kDim = 0.45;           // over the page at the start of the pull
static const CFTimeInterval kSpring = 0.5;  // the spring, start to rest
static const CGFloat kPace = 17, kDamping = 0.9;
static char kPullKey, kFingerKey;

#pragma mark - the finger

// Where the finger on the player is and how fast, from its own touches: it takes none and stops no one's.
@interface SGRPlayerFinger : UIGestureRecognizer <UIGestureRecognizerDelegate>
@property (nonatomic, readonly) CGPoint at;   // window coordinates
- (CGPoint)speed;                              // points a second
@property (nonatomic, copy) void (^moved)(void);
@end

@implementation SGRPlayerFinger {
    __weak UITouch *_touch;
    CGPoint _was[8];
    CFTimeInterval _when[8];
    NSUInteger _count;
}
- (instancetype)init {
    if ((self = [super initWithTarget:nil action:nil])) {
        self.cancelsTouchesInView = self.delaysTouchesBegan = self.delaysTouchesEnded = NO;
        self.delegate = self;
    }
    return self;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (void)note {
    UITouch *touch = _touch;
    if (!touch) return;
    _at = [touch locationInView:nil];
    _was[_count % 8] = _at;
    _when[_count % 8] = touch.timestamp;
    _count++;
}
// Over the last 70 ms: one step alone is a jumpy thing to throw by. A finger that rested before it lifted throws nothing.
- (CGPoint)speed {
    if (_count < 2) return CGPointZero;
    NSUInteger last = _count - 1, first = last;
    while (first > 0 && last - first < 7 && _when[last % 8] - _when[(first - 1) % 8] <= 0.07) first--;
    CFTimeInterval time = _when[last % 8] - _when[first % 8];
    if (time < 0.004 || CACurrentMediaTime() - _when[last % 8] > 0.12) return CGPointZero;
    return CGPointMake((_was[last % 8].x - _was[first % 8].x) / time, (_was[last % 8].y - _was[first % 8].y) / time);
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_touch) return;
    _touch = touches.anyObject;
    _count = 0;
    [self note];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    [self note];
    if (_moved) _moved();
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    if (!CGPointEqualToPoint([_touch locationInView:nil], _at)) [self note];
    _touch = nil;
    self.state = UIGestureRecognizerStateFailed;
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (![touches containsObject:_touch]) return;
    _touch = nil;
    self.state = UIGestureRecognizerStateFailed;
}
- (void)reset {
    _touch = nil;
}
@end

static __weak SGRPlayerFinger *sg_finger;

%hook _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    SGRPlayerFinger *finger = host ? objc_getAssociatedObject(host, &kFingerKey) : nil;
    if (host && !finger) {
        finger = [SGRPlayerFinger new];
        [host addGestureRecognizer:finger];
        objc_setAssociatedObject(host, &kFingerKey, finger, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (finger && host.window) sg_finger = finger;
}
%end

#pragma mark - whether it closes

// Spotify closes the player at any lift that is not on its way up: 26 pt down and held still was enough (the Mac,
// 2026-12-19). A player pulled less than a fifth of the way and not thrown goes back, as the Music app's does: for that the
// pan Spotify is asking at the lift says that the finger is on its way up.
static const CGFloat kEnough = 0.2, kThrown = 350;
static BOOL sg_goesBack;
static __unsafe_unretained UIPanGestureRecognizer *sg_asked;   // only while Spotify handles its end

%hook UIPanGestureRecognizer
- (CGPoint)velocityInView:(UIView *)view {
    CGPoint speed = %orig;
    if (sg_asked == self) speed.y = -1200;
    return speed;
}
%end

%hook _TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator
- (void)handleDismissPan:(UIPanGestureRecognizer *)pan {
    sg_asked = sg_goesBack && pan.state == UIGestureRecognizerStateEnded ? pan : nil;
    %orig;
    sg_asked = nil;
}
- (void)scrollPanAction:(UIPanGestureRecognizer *)pan {
    sg_asked = sg_goesBack && pan.state == UIGestureRecognizerStateEnded ? pan : nil;
    %orig;
    sg_asked = nil;
}
%end

#pragma mark - the pull

static id held(id object, const char *name, Class kind) {
    Ivar ivar = object ? class_getInstanceVariable(object_getClass(object), name) : NULL;
    if (!ivar) return nil;
    id value = (__bridge id)*(void **)((uint8_t *)(__bridge void *)object + ivar_getOffset(ivar));
    return [value isKindOfClass:kind] ? value : nil;
}

static CGPoint middleOf(CGRect rect) {
    return CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
}

@implementation SGRPlayerPull {
    __weak UIView *_container, *_overlay;
    __weak id _transition;
    __weak id<UIViewControllerContextTransitioning> _context;
    UIView *_dim, *_sheet, *_stand;
    UIImageView *_cover;
    CALayer *_mask;
    CADisplayLink *_link;
    CGRect _card, _art, _full, _rect;
    CGFloat _cardRadius, _scale, _cornerWas;
    CGPoint _from, _grab;
    CFTimeInterval _letGo;
    BOOL _released, _closes, _coverHidden, _done;
}

+ (instancetype)beginWithTransition:(id)transition context:(id<UIViewControllerContextTransitioning>)context {
    if (SGRReduceMotion() || !context.isInteractive) return nil;
    UIViewController *from = [context viewControllerForKey:UITransitionContextFromViewControllerKey];
    if (!from.isBeingDismissed) return nil;
    UIView *container = context.containerView, *overlay = [context viewForKey:UITransitionContextFromViewKey];
    CGSize size = container.bounds.size;
    if (!sg_finger || !container.window || overlay.superview != container || size.width > size.height
        || container.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassRegular) return nil;
    CGFloat radius = 0;
    CGRect card = SGRNowPlayingCardFrameIn(container, &radius);
    if (CGRectIsNull(card) || CGRectIsEmpty(card)) return nil;
    SGRPlayerPull *pull = [[self alloc] initWithTransition:transition context:context overlay:overlay card:card radius:radius];
    objc_setAssociatedObject(transition, &kPullKey, pull, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return pull;
}

- (instancetype)initWithTransition:(id)transition context:(id<UIViewControllerContextTransitioning>)context overlay:(UIView *)overlay card:(CGRect)card radius:(CGFloat)radius {
    if (!(self = [super init])) return nil;
    UIView *container = context.containerView;
    _transition = transition;
    _context = context;
    _container = container;
    _overlay = overlay;
    _card = card;
    _cardRadius = radius;
    _art = SGRNowPlayingArtworkFrameIn(container);
    _full = _rect = container.bounds;
    _scale = 1;
    _from = _grab = sg_finger.at;

    _dim = [[UIView alloc] initWithFrame:_full];
    _dim.backgroundColor = UIColor.blackColor;
    _dim.alpha = kDim;
    _dim.userInteractionEnabled = NO;
    [container insertSubview:_dim belowSubview:overlay];
    _mask = [CALayer layer];
    _mask.backgroundColor = UIColor.blackColor.CGColor;
    _mask.cornerCurve = kCACornerCurveContinuous;
    _mask.cornerRadius = kRadius;
    _mask.frame = _full;
    overlay.layer.mask = _mask;
    // a player as black as the page under it still shows where it ends
    _cornerWas = overlay.layer.cornerRadius;
    overlay.layer.cornerCurve = kCACornerCurveContinuous;
    overlay.layer.cornerRadius = kRadius;
    overlay.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
    overlay.layer.borderWidth = 1;
    ((UIView *)held(transition, "tabBarSnapshotView", UIView.class)).alpha = 0;   // the real one is in view behind
    ((UIView *)held(transition, "npbSnapshotView", UIView.class)).alpha = 0;      // until the player is let go into it
    [self place];

    __weak SGRPlayerPull *weakSelf = self;
    sg_finger.moved = ^{ [weakSelf place]; };
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    // Spotify's end of it: whatever was still to come is done with, and the player is whole for the next time it is shown.
    UIViewController *from = [context viewControllerForKey:UITransitionContextFromViewControllerKey];
    [from.transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> done) {
        [weakSelf finish];
        dispatch_async(dispatch_get_main_queue(), ^{ if (!overlay.window || !from.isBeingDismissed) overlay.layer.opacity = 1; });
    }];
    return self;
}

// Spotify's animator moves and fades the player as well: what it does is taken off, its clock and its end stay.
- (void)takeOver:(CALayer *)layer {
    for (NSString *key in [layer.animationKeys copy]) if (![key hasPrefix:@"sgr.pull."]) [layer removeAnimationForKey:key];
}

- (void)place {
    UIView *overlay = _overlay;
    if (_released || _done || !overlay) return;
    CGPoint now = sg_finger ? sg_finger.at : _from;
    CGFloat down = MAX(0, now.y - _from.y), aside = (now.x - _from.x) * kSideways;
    CGFloat way = MIN(1, down / (_full.size.height * 0.75));
    sg_goesBack = down < _full.size.height * kEnough && sg_finger.speed.y < kThrown;
    _scale = 1 - kShrink * (1 - (1 - way) * (1 - way));   // most of it early, so the player is lifted off at the first points
    // the point grabbed stays under the finger: q goes to grab + way + scale * (q - grab)
    _rect = CGRectMake(_grab.x + aside - _scale * _grab.x, _grab.y + down - _scale * _grab.y, _full.size.width * _scale, _full.size.height * _scale);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self takeOver:overlay.layer];
    overlay.layer.position = middleOf(_full);
    overlay.layer.opacity = 1;
    overlay.layer.transform = [self toRect:_rect];
    _dim.layer.opacity = kDim * (1 - way);
    [CATransaction commit];
}

// The player's own transform that draws it in `rect` (its width sets the scale), its layer at the screen's middle.
- (CATransform3D)toRect:(CGRect)rect {
    CGFloat scale = rect.size.width / _full.size.width;
    CGPoint middle = middleOf(_full);
    return CATransform3DScale(CATransform3DMakeTranslation(rect.origin.x + scale * middle.x - middle.x, rect.origin.y + scale * middle.y - middle.y, 0), scale, scale, 1);
}

- (void)tick {
    UIView *container = _container, *overlay = _overlay;
    if (!container.window || overlay.superview != container) {
        [self finish];
        return;
    }
    id<UIViewControllerContextTransitioning> context = _context;
    if (!_released) {
        if (context.isInteractive) [self place];
        else [self releaseInto:!context.transitionWasCancelled];
        return;
    }
    if (_coverHidden) SGRPlayerSetCoverHidden(YES);   // a song coming on meanwhile makes the cover again
    if (CACurrentMediaTime() - _letGo > kSpring + 0.02) [self finish];
}

#pragma mark - let go

- (void)add:(CAAnimation *)animation to:(CALayer *)layer {
    NSString *path = ((CAPropertyAnimation *)animation).keyPath;
    animation.beginTime = [layer convertTime:_letGo fromLayer:nil];
    animation.fillMode = kCAFillModeBoth;
    animation.removedOnCompletion = NO;
    [layer addAnimation:animation forKey:[@"sgr.pull." stringByAppendingString:path]];
}

- (void)spring:(CALayer *)layer path:(NSString *)path from:(id)from to:(id)to speed:(CGFloat)speed {
    CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:path];
    spring.mass = 1;
    spring.stiffness = kPace * kPace;
    spring.damping = 2 * kDamping * kPace;
    spring.initialVelocity = speed;
    spring.fromValue = from;
    spring.toValue = to;
    spring.duration = kSpring;
    [self add:spring to:layer];
}

- (void)fade:(CALayer *)layer from:(CGFloat)from to:(CGFloat)to between:(CFTimeInterval)a and:(CFTimeInterval)b {
    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = @[@(from), @(from), @(to), @(to)];
    fade.keyTimes = @[@0, @(a / kSpring), @(MIN(1, b / kSpring)), @1];
    CAMediaTimingFunction *line = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    fade.timingFunctions = @[line, [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut], line];
    fade.duration = kSpring;
    [self add:fade to:layer];
}

- (void)move:(CALayer *)layer from:(CGRect)from radius:(CGFloat)fromRadius to:(CGRect)to radius:(CGFloat)toRadius speed:(CGFloat)speed {
    [self spring:layer path:@"position" from:@(middleOf(from)) to:@(middleOf(to)) speed:speed];
    [self spring:layer path:@"bounds" from:@((CGRect){CGPointZero, from.size}) to:@((CGRect){CGPointZero, to.size}) speed:speed];
    [self spring:layer path:@"cornerRadius" from:@(fromRadius) to:@(toRadius) speed:speed];
}

- (void)releaseInto:(BOOL)closes {
    UIView *overlay = _overlay;
    [self place];
    _released = YES;
    _closes = closes;
    sg_finger.moved = nil;
    _letGo = CACurrentMediaTime();
    CGRect end = closes ? _card : _full;
    // The finger's speed as the spring counts it: ways a second, along the way there. Past the spring's own pace it would
    // shoot through the bar.
    CGFloat way = end.origin.y - _rect.origin.y, speed = fabs(way) > 1 ? sg_finger.speed.y / way : 0;
    speed = MAX(-4, MIN(kPace * 0.8, speed));
    UIViewPropertyAnimator *animator = held(_transition, "animator", UIViewPropertyAnimator.class);
    SGTrace(@"morph", @"pull let go at %.0f, %.0f pt/s, %@; Spotify's animator %@ at %.2f of %.2f s, running %d", _rect.origin.y, sg_finger.speed.y, closes ? @"into the bar" : @"back up",
            animator ? @"is there" : @"is not there", animator.fractionComplete, animator.duration, animator.running);
    if (animator.duration > 0.01 && animator.state == UIViewAnimatingStateActive) {
        BOOL back = animator.reversed;
        [animator pauseAnimation];
        animator.reversed = back;
        [animator continueAnimationWithTimingParameters:nil durationFactor:kSpring / animator.duration];
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self takeOver:overlay.layer];
    CGFloat small = end.size.width / _full.size.width;
    [self spring:overlay.layer path:@"transform" from:@(overlay.layer.transform) to:@([self toRect:end]) speed:speed];
    if (closes) {
        _mask.frame = _full;
        [self move:_mask from:_full radius:kRadius to:CGRectMake(0, 0, _full.size.width, _card.size.height / small) radius:_cardRadius / small speed:speed];
        [self fall:speed];
    }
    [self fade:_dim.layer from:_dim.layer.opacity to:closes ? 0 : kDim between:0 and:0.3];
    [CATransaction commit];
}

// Into the bar: a sheet in the player's colour under it, the cover out of it on its own way, the bar coming in as it lands.
- (void)fall:(CGFloat)speed {
    UIView *container = _container, *overlay = _overlay;
    UIColor *glass = [UIColor colorWithWhite:0.11 alpha:1], *field = SGRPlayerField().fieldColor ?: glass;
    _sheet = [[UIView alloc] initWithFrame:_card];
    _stand = [[UIView alloc] initWithFrame:_card];
    for (UIView *part in @[_sheet, _stand]) {
        part.userInteractionEnabled = NO;
        part.clipsToBounds = YES;
        part.layer.cornerCurve = kCACornerCurveContinuous;
        part.layer.cornerRadius = _cardRadius;
        [self move:part.layer from:_rect radius:kRadius * _scale to:_card radius:_cardRadius speed:speed];
    }
    _sheet.backgroundColor = field;
    [container insertSubview:_sheet belowSubview:overlay];
    [container addSubview:_stand];
    CABasicAnimation *paint = [CABasicAnimation animationWithKeyPath:@"backgroundColor"];
    paint.toValue = (id)glass.CGColor;
    paint.duration = 0.28;
    [self add:paint to:_sheet.layer];
    [self fade:_sheet.layer from:1 to:0 between:0.32 and:0.46];

    UIImage *artwork = SGRNowPlayingArtwork(NULL, NULL);
    BOOL fills = !SGRPlayerDeckNow().on && SGRPlayerPictureFills();
    CGRect here = SGRPlayerSmallCoverIn(container);
    BOOL little = !CGRectIsNull(here);
    if (little) fills = NO;
    else here = SGRPlayerCoverFrameIn(container);
    if (artwork && !fills && !CGRectIsNull(_art) && !CGRectIsNull(here) && here.size.width > 30) {
        CGRect from = CGRectOffset(here, -_rect.origin.x, -_rect.origin.y), to = CGRectOffset(_art, -_card.origin.x, -_card.origin.y);
        _cover = [[UIImageView alloc] initWithImage:artwork];
        _cover.contentMode = UIViewContentModeScaleAspectFill;
        _cover.clipsToBounds = YES;
        _cover.layer.cornerCurve = kCACornerCurveContinuous;
        _cover.frame = to;
        _cover.layer.cornerRadius = SGRNowPlayingArtworkRadius();
        [_stand addSubview:_cover];
        [self move:_cover.layer from:from radius:little ? SGRRadiusCover * _scale : SGRPlayerDeckNow().on ? 0 : SGRRadiusArtwork * SGRPlayerCoverScale() * _scale to:to radius:SGRNowPlayingArtworkRadius() speed:speed];
        if (little) {
            SGRPlayerSmallCoverHidden(YES);
        } else {
            SGRPlayerSetCoverHidden(YES);
            _coverHidden = YES;
        }
    }
    [self fade:overlay.layer from:1 to:0 between:0.02 and:fills ? 0.26 : 0.18];

    UIView *bar = held(_transition, "npbSnapshotView", UIView.class), *real = held(_transition, "npbView", UIView.class);
    if (bar && real) {
        CGPoint at = middleOf([container convertRect:real.bounds fromView:real]);
        [self takeOver:bar.layer];
        bar.hidden = NO;
        bar.alpha = 1;
        [self spring:bar.layer path:@"position" from:@(CGPointMake(at.x, at.y + _rect.origin.y - _card.origin.y)) to:@(at) speed:speed];
        [self fade:bar.layer from:0 to:1 between:0.14 and:0.28];
        [container bringSubviewToFront:bar];
    }
    [container bringSubviewToFront:_stand];
}

- (void)finish {
    if (_done) return;
    _done = YES;
    [_link invalidate];
    _link = nil;
    if (!_released) sg_finger.moved = nil;
    sg_goesBack = NO;
    UIView *overlay = _overlay;
    BOOL gone = _closes && _released;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    // Closed, the player stays out of sight until Spotify takes it away, a frame or two from now.
    if (gone && overlay.window) overlay.layer.opacity = 0;
    for (NSString *key in [overlay.layer.animationKeys copy]) if ([key hasPrefix:@"sgr.pull."]) [overlay.layer removeAnimationForKey:key];
    overlay.layer.transform = CATransform3DIdentity;
    overlay.layer.borderWidth = 0;
    overlay.layer.cornerRadius = _cornerWas;
    if (overlay.layer.mask == _mask) overlay.layer.mask = nil;
    if (_coverHidden) SGRPlayerSetCoverHidden(NO);
    [_dim removeFromSuperview];
    [_sheet removeFromSuperview];
    [_stand removeFromSuperview];
    [CATransaction commit];
    SGTrace(@"morph", @"pull over %.0f ms after the finger, %@", _released ? (CACurrentMediaTime() - _letGo) * 1000 : 0, _released ? (_closes ? @"closed" : @"back") : @"never let go");
    if (_transition) objc_setAssociatedObject(_transition, &kPullKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC19NowPlaying_ViewImpl24NowPlayingViewController", @"_TtC19MainUI_TabBarUIImpl25CompactGestureCoordinator"]);
}
