// The player growing out of the now playing bar, Apple Music theme (PlayerGrow.h).
//
// Spotify's CompactOverlayTransition slides the player by 716 pt over 0.3 s, eased in and out (trace of 2026-12-18), and
// PlayerMorph.x chases that slide from a display link. The app is busy for 130 ms as the player is made, so on the first
// open the slide ran without the morph: an empty black sheet came up and the player popped in at its end, and on every
// open one frame of the bare slide showed. Here nothing is chased. Everything is a Core Animation spring with one start
// time, run by the render server, so a busy main thread cannot hold it up, and all of it moves as one:
//
//   sheet    from the card's frame and corners to the screen's, under the player, in the field's colour;
//   player   held at the screen's place: Spotify's slide is additive, so its opposite is added beside it (still:), its
//            content moved and scaled with the sheet (sublayerTransform) and masked to it, faded in once it has drawn;
//   stand    a clip moving with the sheet, over the player: the bar's picture, fading, and the cover flown between the
//            card's artwork and the player's. A player whose picture fills the screen (a clip, Fill) has no cover to fly
//            to: a still copy of that picture grows with the sheet instead, and the player comes in over the same thing.
//
// Spotify's animation is left to run and to complete the transition, over the mod's duration (its transitionDuration).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Player.h"
#import "PlayerGrow.h"

// Springs without overshoot (a sheet past the screen's edges would show them); settled to about a point at the end.
static const CFTimeInterval kOpen = 0.62, kClose = 0.54;
static const CGFloat kOpenPace = 13, kClosePace = 15.5;
// All of it starts this long after it is made. Started at once, the springs were well under way by the first frame on
// screen: filmed on the Mac on 2026-12-19, the sheet's first step was 64 pt opening and 144 pt closing.
static const CFTimeInterval kLead = 0.034;
static const CGFloat kScreenRadius = 55;
static NSString *const kRestKey = @"spotifyglass.redesign.player.coverRest";   // where the player's cover was last, unshrunk
static char kGrowKey;

static ptrdiff_t offsetOf(id object, const char *name) {
    Ivar ivar = object ? class_getInstanceVariable(object_getClass(object), name) : NULL;
    return ivar ? ivar_getOffset(ivar) : 0;
}

static UIView *viewOf(id object, const char *name) {
    ptrdiff_t at = offsetOf(object, name);
    id view = at ? (__bridge id)*(void **)((uint8_t *)(__bridge void *)object + at) : nil;
    return [view isKindOfClass:UIView.class] ? view : nil;
}

static void setDuration(id transition, CFTimeInterval duration) {
    ptrdiff_t at = offsetOf(transition, "transitionDuration");
    if (!at) return;
    double *value = (double *)((uint8_t *)(__bridge void *)transition + at);
    if (*value > 0.05 && *value < 2) *value = duration;   // what it holds is a duration, and not something else's bytes
}

static CGRect shrunk(CGRect rect, CGFloat scale) {
    return CGRectInset(rect, rect.size.width * (1 - scale) / 2, rect.size.height * (1 - scale) / 2);
}

@implementation SGRPlayerGrow {
    __weak UIView *_container, *_overlay;
    __weak id _transition;
    UIView *_sheet, *_stand, *_barPicture;
    UIImageView *_cover;
    CALayer *_mask;
    CADisplayLink *_link;
    CGRect _card, _art, _full, _coverAt;
    CGFloat _cardRadius, _artRadius;
    CFTimeInterval _start, _duration;
    BOOL _closing, _fromPill, _shown, _coverHidden, _done;
}

#pragma mark - animations

// All with the one start, so that one added later (the player's, once it is there) is where the others are.
- (void)add:(CAAnimation *)animation to:(CALayer *)layer key:(NSString *)key {
    animation.beginTime = [layer convertTime:_start fromLayer:nil];
    animation.fillMode = kCAFillModeBoth;
    animation.removedOnCompletion = NO;
    [layer addAnimation:animation forKey:[@"sgr.grow." stringByAppendingString:key]];
}

- (void)spring:(CALayer *)layer path:(NSString *)path from:(id)from to:(id)to {
    CGFloat pace = _closing ? kClosePace : kOpenPace;
    CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:path];
    spring.mass = 1;
    spring.stiffness = pace * pace;
    spring.damping = 2 * pace;
    spring.fromValue = from;
    spring.toValue = to;
    spring.duration = _duration;
    [self add:spring to:layer key:path];
}

// Spotify's slide of a view of its own undone: additive, it counts on top of whatever else moves the layer, so a copy of
// it the other way round runs beside it. What is left is the layer's own position, which the animations here add to.
- (void)still:(CALayer *)layer {
    for (NSString *key in [layer.animationKeys copy]) {
        CABasicAnimation *slide = (CABasicAnimation *)[layer animationForKey:key];
        if ([key hasPrefix:@"sgr.grow."] || ![slide isKindOfClass:CABasicAnimation.class] || ![slide.keyPath isEqualToString:@"position"] || !slide.additive) continue;
        CABasicAnimation *back = [slide copy];
        CGPoint from = [slide.fromValue CGPointValue], to = [slide.toValue CGPointValue];
        back.delegate = nil;
        back.fromValue = @(CGPointMake(-from.x, -from.y));
        back.toValue = @(CGPointMake(-to.x, -to.y));
        [layer addAnimation:back forKey:[@"sgr.grow.still." stringByAppendingString:key]];
    }
}

// Spotify's own fade of one of its views taken off; its animator completes on the slide all the same.
- (void)dropFade:(CALayer *)layer {
    for (NSString *key in [layer.animationKeys copy]) {
        CAPropertyAnimation *fade = (CAPropertyAnimation *)[layer animationForKey:key];
        if (![key hasPrefix:@"sgr.grow."] && [fade isKindOfClass:CAPropertyAnimation.class] && [fade.keyPath isEqualToString:@"opacity"]) [layer removeAnimationForKey:key];
    }
}

// The opacity `from` until `a` seconds in, `to` from `b`.
- (void)fade:(CALayer *)layer from:(CGFloat)from to:(CGFloat)to between:(CFTimeInterval)a and:(CFTimeInterval)b {
    CAKeyframeAnimation *fade = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    fade.values = @[@(from), @(from), @(to), @(to)];
    fade.keyTimes = @[@0, @(MIN(1, a / _duration)), @(MIN(1, b / _duration)), @1];
    CAMediaTimingFunction *line = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
    fade.timingFunctions = @[line, [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut], line];
    fade.duration = _duration;
    [self add:fade to:layer key:@"opacity"];
}

// A layer's frame and corners from its place on the bar to its place on the screen, or back.
- (void)move:(CALayer *)layer bar:(CGRect)bar radius:(CGFloat)barRadius screen:(CGRect)screen radius:(CGFloat)screenRadius {
    CGRect from = _closing ? screen : bar, to = _closing ? bar : screen;
    [self spring:layer path:@"position" from:@(CGPointMake(CGRectGetMidX(from), CGRectGetMidY(from))) to:@(CGPointMake(CGRectGetMidX(to), CGRectGetMidY(to)))];
    [self spring:layer path:@"bounds" from:@((CGRect){CGPointZero, from.size}) to:@((CGRect){CGPointZero, to.size})];
    [self spring:layer path:@"cornerRadius" from:@(_closing ? screenRadius : barRadius) to:@(_closing ? barRadius : screenRadius)];
}

#pragma mark - the parts

+ (instancetype)beginWithTransition:(id)transition context:(id<UIViewControllerContextTransitioning>)context {
    if (!SGRAppleTheme() || SGRReduceMotion() || !context || context.isInteractive) return nil;
    SGRPlayerGrow *grow = [[self alloc] initWithTransition:transition context:context];
    if (grow) objc_setAssociatedObject(transition, &kGrowKey, grow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return grow;
}

- (instancetype)initWithTransition:(id)transition context:(id<UIViewControllerContextTransitioning>)context {
    UIView *container = context.containerView;
    UIViewController *to = [context viewControllerForKey:UITransitionContextToViewControllerKey], *from = [context viewControllerForKey:UITransitionContextFromViewControllerKey];
    BOOL opening = to.isBeingPresented;
    UIView *overlay = [context viewForKey:opening ? UITransitionContextToViewKey : UITransitionContextFromViewKey];
    CGSize size = container.bounds.size;
    if (!overlay || !container.window || size.width > size.height || container.traitCollection.horizontalSizeClass == UIUserInterfaceSizeClassRegular) return nil;
    CGRect card = CGRectNull, art = CGRectNull;
    CGFloat radius = 0;
    UIView *bar = viewOf(transition, "npbView");
    UIView *pill = opening ? SGRNowPlayingPillTapped(container, &card, &art) : nil;   // the small bar in the tab bar's row
    if (pill) {
        radius = card.size.height / 2;
    } else {
        card = SGRNowPlayingCardFrameIn(container, &radius);
        art = SGRNowPlayingArtworkFrameIn(container);
    }
    if (CGRectIsNull(card) || CGRectIsEmpty(card)) return nil;
    if (!(self = [super init])) return nil;
    _transition = transition;
    _container = container;
    _overlay = overlay;
    _closing = !opening;
    _fromPill = pill != nil;
    _card = card;
    _art = art;
    _cardRadius = radius;
    _artRadius = SGRNowPlayingArtworkRadius();
    _full = container.bounds;
    _duration = _closing ? kClose : kOpen;
    setDuration(transition, _duration + kLead);
    // What takes time to make, before the clock starts.
    CFTimeInterval began = CACurrentMediaTime();
    UIView *picture = SGRPlayerPictureCopy(_full.size);
    UIImage *artwork = SGRNowPlayingArtwork(NULL, NULL);
    if (opening) _barPicture = pill ?: [bar snapshotViewAfterScreenUpdates:NO];
    _start = CACurrentMediaTime() + kLead;
    SGTrace(@"morph", @"%@ made ready in %.0f ms", opening ? @"open" : @"close", (CACurrentMediaTime() - began) * 1000);

    UIColor *glass = [UIColor colorWithWhite:0.11 alpha:1], *field = SGRPlayerField().fieldColor ?: glass;
    _sheet = [[UIView alloc] initWithFrame:_full];
    _stand = [[UIView alloc] initWithFrame:_full];
    for (UIView *part in @[_sheet, _stand]) {
        part.userInteractionEnabled = NO;
        part.clipsToBounds = YES;
        part.layer.cornerCurve = kCACornerCurveContinuous;
        [self move:part.layer bar:_card radius:_cardRadius screen:_full radius:kScreenRadius];
    }
    _sheet.backgroundColor = field;
    if (picture) {
        CGFloat small = _card.size.width / _full.size.width;
        picture.layer.anchorPoint = CGPointZero;
        picture.layer.position = CGPointZero;
        [_sheet addSubview:picture];
        [self spring:picture.layer path:@"transform.scale" from:@(_closing ? 1 : small) to:@(_closing ? small : 1)];
        // out of the bar's dark glass and back into it
        if (_closing) [self fade:picture.layer from:1 to:0 between:0.14 and:0.34];
        else [self fade:picture.layer from:0 to:1 between:0 and:0.2];
    }

    // The player shows nothing before it is in place: Spotify's slide is committed while it is still being made.
    _mask = [CALayer layer];
    _mask.backgroundColor = UIColor.blackColor.CGColor;
    _mask.cornerCurve = kCACornerCurveContinuous;
    _mask.frame = _full;
    // In the content's own space: the sublayerTransform that takes the content to the sheet takes the mask with it.
    CGFloat scale = _card.size.width / _full.size.width;
    [self move:_mask bar:CGRectMake(0, 0, _full.size.width, _card.size.height / scale) radius:_cardRadius / scale screen:_full radius:kScreenRadius];

    if (artwork && !picture && !CGRectIsNull(_art)) {
        _cover = [[UIImageView alloc] initWithImage:artwork];
        _cover.contentMode = UIViewContentModeScaleAspectFill;
        _cover.clipsToBounds = YES;
        _cover.layer.cornerCurve = kCACornerCurveContinuous;
        [_stand addSubview:_cover];
        CGRect known = SGRPlayerCoverFrameIn(overlay);
        if (_closing && !CGRectIsNull(known)) _coverAt = known;
        else _coverAt = [self restingCover];
        [self moveCover];
    }

    if (opening) {
        [container insertSubview:_sheet atIndex:0];
        [container addSubview:_stand];
        CABasicAnimation *paint = [CABasicAnimation animationWithKeyPath:@"backgroundColor"];
        paint.fromValue = (id)glass.CGColor;
        paint.duration = 0.2;
        [self add:paint to:_sheet.layer key:@"backgroundColor"];
        if (_barPicture) {
            CGRect place = pill ? card : [container convertRect:bar.bounds fromView:bar];
            _barPicture.frame = CGRectOffset(place, -_card.origin.x, -_card.origin.y);
            [_stand insertSubview:_barPicture atIndex:0];
            _barPicture.alpha = 0;
            [self fade:_barPicture.layer from:1 to:0 between:0.02 and:0.14];
        }
        [self hold];
        if (pill) bar.alpha = 0;   // the tab bar has grown back by now, and the full bar with it: not beside the pill
        [CATransaction flush];   // on its way before the player is made, which keeps the app busy for a tenth of a second
    } else {
        [container insertSubview:_sheet belowSubview:overlay];
        CABasicAnimation *paint = [CABasicAnimation animationWithKeyPath:@"backgroundColor"];
        paint.toValue = (id)glass.CGColor;
        paint.duration = 0.3;
        [self add:paint to:_sheet.layer key:@"backgroundColor"];
        [container addSubview:_stand];
        [self takeCover];
    }
    id<UIViewControllerTransitionCoordinator> coordinator = (opening ? to : from).transitionCoordinator;
    __weak SGRPlayerGrow *weakSelf = self;
    [coordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> done) { [weakSelf finish]; }];
    // and if nothing says it is over, a mask left on the player would keep its glass from drawing
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((_duration + 0.6) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self finish]; });
    return self;
}

// Where the player's cover will be: where it last was, at the size a paused one has.
- (CGRect)restingCover {
    CGRect rest = CGRectZero;
    NSString *kept = [NSUserDefaults.standardUserDefaults stringForKey:kRestKey];
    if (kept) rest = CGRectFromString(kept);
    if (rest.size.width < 100 || CGRectGetMaxX(rest) > _full.size.width + 1) {
        CGFloat side = _full.size.width - 48;
        rest = CGRectMake(24, _full.size.height * 0.13, side, side);
    }
    return shrunk(rest, SGRPlayerCoverScale());
}

- (void)moveCover {
    CGRect bar = CGRectOffset(_art, -_card.origin.x, -_card.origin.y);
    CGRect screen = _coverAt;
    _cover.layer.bounds = (CGRect){CGPointZero, (_closing ? bar : screen).size};
    [self move:_cover.layer bar:bar radius:_artRadius screen:screen radius:SGRRadiusArtwork * SGRPlayerCoverScale()];
}

// The player's own cover out of the way, and the flown one headed for where that one really is.
- (void)takeCover {
    if (_coverHidden || !_cover) return;
    CGRect real = SGRPlayerCoverFrameIn(_overlay);
    if (CGRectIsNull(real) || real.size.width < 100) return;
    SGRPlayerSetCoverHidden(YES);
    _coverHidden = YES;
    CGFloat scale = SGRPlayerCoverScale();
    if (scale > 0.1) [NSUserDefaults.standardUserDefaults setObject:NSStringFromCGRect(shrunk(real, 1 / scale)) forKey:kRestKey];
    if (fabs(real.origin.y - _coverAt.origin.y) < 1 && fabs(real.size.width - _coverAt.size.width) < 1) return;
    SGTrace(@"morph", @"cover is at %@, was sent to %@", NSStringFromCGRect(real), NSStringFromCGRect(_coverAt));
    _coverAt = real;
    [self moveCover];
}

- (void)hold {
    CALayer *player = _overlay.layer;
    player.mask = _mask;
    CABasicAnimation *hidden = [CABasicAnimation animationWithKeyPath:@"opacity"];
    hidden.fromValue = hidden.toValue = @0;
    hidden.duration = _duration;
    [self add:hidden to:player key:@"opacity"];
}

- (NSValue *)contentAt:(CGRect)rect {
    CGFloat scale = rect.size.width / _full.size.width, x = _full.size.width / 2, y = _full.size.height / 2;
    return @(CATransform3DScale(CATransform3DMakeTranslation(rect.origin.x - x + scale * x, rect.origin.y - y + scale * y, 0), scale, scale, 1));
}

- (void)joined {
    UIView *container = _container, *overlay = _overlay;
    if (_done || !container || overlay.superview != container) {
        [self finish];
        return;
    }
    CALayer *player = overlay.layer;
    if (player.mask != _mask) player.mask = _mask;
    [self still:player];
    CABasicAnimation *pin = [CABasicAnimation animationWithKeyPath:@"position"];
    pin.fromValue = pin.toValue = @(CGPointMake(CGRectGetMidX(_full), CGRectGetMidY(_full)));
    pin.duration = _duration;
    [self add:pin to:player key:@"position"];
    [self spring:player path:@"sublayerTransform" from:[self contentAt:_closing ? _full : _card] to:[self contentAt:_closing ? _card : _full]];
    viewOf(_transition, "tabBarSnapshotView").alpha = 0;   // the real one stays in view round the sheet
    UIView *bar = viewOf(_transition, "npbSnapshotView");
    if (_closing) {
        [self dropFade:player];
        [self fade:player from:1 to:0 between:0.05 and:0.24];
        // Spotify's picture of the bar, on its glass (BarTransition.x), comes in with the sheet and is left as the sheet goes
        CGRect rest = [container convertRect:viewOf(_transition, "npbView").bounds fromView:viewOf(_transition, "npbView")];
        if (bar && rest.size.height > 0) {
            CGPoint at = CGPointMake(CGRectGetMidX(rest), CGRectGetMidY(rest));
            [self still:bar.layer];
            [self spring:bar.layer path:@"position" from:@(CGPointMake(at.x, at.y - _card.origin.y)) to:@(at)];
            [self dropFade:bar.layer];
            [self fade:bar.layer from:0 to:1 between:0.14 and:0.28];
            [container bringSubviewToFront:bar];
        }
        [self fade:_sheet.layer from:1 to:0 between:0.32 and:0.46];
    } else {
        bar.hidden = YES;
        if (_fromPill) viewOf(_transition, "npbView").alpha = 0;   // the full bar is back by now, behind the pill that grows
        [self dropFade:player];
        [self hold];   // over Spotify's own fade in, until the player has drawn
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    [container bringSubviewToFront:_stand];
}

// The first frame after the player was made: it has laid out and drawn, and comes in from now.
- (void)tick {
    // Again on every frame: the first open makes the cover's view more than once, and the new one came up grey behind.
    if (_coverHidden) SGRPlayerSetCoverHidden(YES);
    else [self takeCover];
    if (_shown) return;
    _shown = YES;
    CFTimeInterval in = CACurrentMediaTime() - _start, from = MAX(0.05, in);
    if (in < _duration - 0.06) [self fade:_overlay.layer from:0 to:1 between:from and:MIN(_duration - 0.02, from + 0.2)];
    else [_overlay.layer removeAnimationForKey:@"sgr.grow.opacity"];
    SGTrace(@"morph", @"player there %.0f ms after the tap's transition began", in * 1000);
}

- (void)finish {
    if (_done) return;
    _done = YES;
    [_link invalidate];
    _link = nil;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CALayer *player = _overlay.layer;
    for (NSString *key in [player.animationKeys copy]) if ([key hasPrefix:@"sgr.grow."]) [player removeAnimationForKey:key];
    if (player.mask == _mask) player.mask = nil;
    if (_coverHidden) SGRPlayerSetCoverHidden(NO);
    if (_fromPill) viewOf(_transition, "npbView").alpha = 1;
    [_sheet removeFromSuperview];
    [_stand removeFromSuperview];
    [CATransaction commit];
    SGTrace(@"morph", @"%@ over after %.0f ms", _closing ? @"close" : @"open", (CACurrentMediaTime() - _start) * 1000);
    if (_transition) objc_setAssociatedObject(_transition, &kGrowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end
