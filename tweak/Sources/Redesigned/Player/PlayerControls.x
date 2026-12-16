// Player redesign: previous, play and next as bare glyphs, the way the Music app draws them, and the
// timestamps under the slider in digits of one width, so they stop twitching every second.
//
// The glyphs are drawn over Spotify's controls rather than instead of them: each button keeps its
// action, its enabled state, its accessibility and the Gestures zones around it, and the glyph takes no
// touches. Previous and next get theirs inside the button's content view, so the button's own press
// and disabled look carry over; Spotify's icon under it goes transparent on every pass (SPTEncoreIconView
// is a Swift class, which SGRSuppress cannot keep). Play loses its white disc, a plain UIImageView the
// size of the button, which SGRSuppress keeps transparent, and the glyph over it follows the player's state.
//
// Tree (trees/clean/player/01.txt): PlaybackControlsElementsUnit's view holds
// id=SPTNowPlayingPreviousTrackButton 56x56 > UIView > StackView > StackView > SPTEncoreIconView (:257),
// id=SPTNowPlayingPlayButton (PlayButtonView 64x64, :266) > CondensedButton (a UIButton,
// objc-meta-Spotify.txt:207312) > UIImageView 64x64 and a hidden SpinnerView, next to a hidden UIView
// holding a UIImageView (:277), and id=SPTNowPlayingNextTrackButton. DurationElementUnit's view holds
// id=now-playing-time-take-label and id=now-playing-time-remaning-label, SPTEncoreLabels whose UILabel
// is id=...-internal (:227). The sticky header has a play button of its own (:492), which a search
// inside the unit's view never reaches.
#import "Core/Style/SGStyle.h"
#import "Shared/Player/ABLoop.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Player.h"

static const CGFloat kSkipGlyphSize = 32, kPlayGlyphSize = 44;
// A spinner that is still up this long after a state change is buffering, not a track starting.
static const NSTimeInterval kSpinnerCheck = 0.6;

// After a tap the glyph shows what the tap asked for, and a state still saying the opposite is taken for
// one sent before the player caught up, for this long; after it the player's word is final.
static const NSTimeInterval kTapTrust = 1.2;

static char kPreviousKey, kNextKey, kPlayKey, kGlyphKey, kTakeKey, kRemainingKey;
static __weak UIView *sg_playView;
static __weak UIButton *sg_playButton;
static CFTimeInterval sg_tappedUntil;
static BOOL sg_tappedPaused;
static __weak SGRGlyphView *sg_playGlyph;
static __weak UIView *sg_controlsHost;

void SGRPlayerVanish(UIView *view) {
    if (!view) return;
    if (view.alpha != 0) view.alpha = 0;
    view.userInteractionEnabled = NO;
    view.accessibilityElementsHidden = YES;
}

static void logMissing(NSString *what) {
    static NSMutableSet<NSString *> *logged;
    if (!logged) logged = [NSMutableSet set];
    if ([logged containsObject:what]) return;
    [logged addObject:what];
    SGLog(@"redesign player: %@ not found, left as Spotify's", what);
}

static SGRGlyphView *glyphFor(UIView *owner, NSString *symbol, CGFloat size) {
    SGRGlyphView *glyph = objc_getAssociatedObject(owner, &kGlyphKey);
    if (!glyph) {
        glyph = [[SGRGlyphView alloc] initWithSymbol:symbol pointSize:size weight:UIImageSymbolWeightRegular];
        objc_setAssociatedObject(owner, &kGlyphKey, glyph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return glyph;
}

// Centered by the autoresizing mask as well as here: the unit lays out before the buttons in its row
// have a size, so a center set then is the middle of nothing, (0, 0), and no later pass of the unit's
// comes to move it (trees/continuous/1.txt, 2026-09-17: glyphs at {-23.7, -14.7} in 56pt buttons).
static void keepOnTop(UIView *view, UIView *host) {
    if (view.superview != host) {
        view.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin
                              | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        [host addSubview:view];
    } else if (host.subviews.lastObject != view) {
        [host bringSubviewToFront:view];
    }
    view.center = CGPointMake(CGRectGetMidX(host.bounds), CGRectGetMidY(host.bounds));
}

#pragma mark - previous and next

static void skipGlyph(UIView *host, NSString *identifier, const void *findKey, NSString *symbol) {
    UIView *button = SGRFindByIdentifier(host, identifier, findKey);
    UIView *content = button.subviews.firstObject;
    if (!content) {
        logMissing(identifier);
        return;
    }
    static Class icon;
    if (!icon) icon = NSClassFromString(@"SPTEncoreIconView");
    SGRGlyphView *glyph = glyphFor(button, symbol, kSkipGlyphSize);
    SGForEachView(content, ^(UIView *view) {
        if (view != glyph && [view isKindOfClass:icon]) SGRPlayerVanish(view);
    });
    keepOnTop(glyph, content);
}

#pragma mark - play

static BOOL spinnerShowing(UIButton *button) {
    for (UIView *sub in button.subviews) {
        if (!sub.hidden && sub.alpha > 0.01 && [NSStringFromClass(sub.class) containsString:@"SpinnerView"]) return YES;
    }
    return NO;
}

static NSString *symbolFor(BOOL paused) {
    return paused ? @"play.fill" : @"pause.fill";
}

// The player's own state, asked now. The published one can lag a pause: after the tap's window it said
// playing while the song was paused, and turned the glyph back (owner's report, 2026-11-25).
static SPTPlayerState *liveState(void) {
    id player = SGKaraokePlayer();
    id state = [player respondsToSelector:@selector(state)] ? [(id<SPTPlayer>)player state] : nil;
    return [state isKindOfClass:objc_getClass("SPTPlayerState")] ? state : SGPlayerState();
}

// What Spotify's own button offers, read off its accessibility label the way the pages' play capsules
// read theirs: "Play" while paused, "Pause" while playing. It turns at the touch, so it is right before
// any state comes back. Nil when the label is neither (another language), and the player's state decides.
static NSString *spotifyWord(UIView *play) {
    __block NSString *word = nil;
    SGForEachView(play, ^(UIView *view) {
        if (!word && view.accessibilityLabel.length) word = view.accessibilityLabel;
    });
    return word;
}

static int spotifySaysPaused(UIView *play) {
    NSString *word = spotifyWord(play);
    static NSString *last;
    static NSUInteger logged;
    if (word && ![word isEqualToString:last] && logged++ < 12) SGLog(@"redesign player: Spotify's play button says \"%@\"", word);
    last = word;
    if ([word caseInsensitiveCompare:@"Play"] == NSOrderedSame) return 1;
    if ([word caseInsensitiveCompare:@"Pause"] == NSOrderedSame) return 0;
    return -1;
}

// -1 when nothing can tell.
static int pausedNow(UIView *play) {
    int said = spotifySaysPaused(play);
    if (said >= 0) return said;
    SPTPlayerState *state = liveState();
    return state ? state.isPaused : -1;
}

// Spotify crossfades a snapshot of its button in when play turns to pause, in a plain UIView beside the button
// or in the button itself. With the glyph inside the button the snapshot holds the glyph as it was, and
// showed it over the turned one (owner's report, 2026-11-26: the glyph's own symbol was right throughout).
// Whatever Spotify lays over or beside the button besides the disc, the spinner and the glyph goes.
static BOOL isStandIn(UIView *view) {
    NSString *name = NSStringFromClass(object_getClass(view));
    return [name containsString:@"Replicant"] || [name containsString:@"Snapshot"] || [name containsString:@"Portal"];
}

static void hideStandIns(UIView *play, UIButton *button, UIView *glyph) {
    for (UIView *sub in play.subviews) {
        if (sub == button || [sub isKindOfClass:UIControl.class]) continue;
        if (object_getClass(sub) == UIView.class || isStandIn(sub)) SGRSuppress(sub);
    }
    for (UIView *sub in button.subviews) {
        if (sub != glyph && isStandIn(sub)) SGRSuppress(sub);
    }
}

// What sits in the play button, for the trace: class and alpha two levels down.
static NSString *playTree(UIView *play) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (UIView *sub in play.subviews) {
        NSMutableArray<NSString *> *inner = [NSMutableArray array];
        for (UIView *child in sub.subviews) [inner addObject:[NSString stringWithFormat:@"%@ %.2f%@", NSStringFromClass(object_getClass(child)), child.alpha, child.hidden ? @" hidden" : @""]];
        [parts addObject:[NSString stringWithFormat:@"%@ %.2f%@ [%@]", NSStringFromClass(object_getClass(sub)), sub.alpha, sub.hidden ? @" hidden" : @"", [inner componentsJoinedByString:@", "]]];
    }
    return [parts componentsJoinedByString:@"; "];
}

// Trace channel `playglyph`: every look the glyph takes, what each source said and what it chose. A look
// that says the same as the one before is left out, so layout passes do not bury the taps.
static void tracePlayGlyph(NSString *why, int paused, NSString *outcome) {
    if (!SGTraceOn(@"playglyph")) return;
    SGRGlyphView *glyph = sg_playGlyph;
    SPTPlayerState *live = liveState(), *published = SGPlayerState();
    CFTimeInterval left = sg_tappedUntil ? sg_tappedUntil - CACurrentMediaTime() : 0;
    NSString *line = [NSString stringWithFormat:@"%@: Spotify's button \"%@\", player paused=%d, published paused=%d -> paused=%d; tap window %@; glyph %@ alpha %.2f %@; %@",
                      why, spotifyWord(sg_playView), live.isPaused, published.isPaused, paused,
                      sg_tappedUntil ? [NSString stringWithFormat:@"%.2f s left for paused=%d", left, sg_tappedPaused] : @"closed",
                      glyph.symbol, glyph.alpha, glyph.window ? @"on screen" : @"off screen", outcome];
    if (![why isEqualToString:@"layout"]) line = [line stringByAppendingFormat:@"; in the button: %@", playTree(sg_playView)];
    static NSString *last;
    if ([why isEqualToString:@"layout"] && [line isEqualToString:last]) return;
    last = line;
    SGTraceMessage(@"playglyph", line);
}

static void refreshPlayGlyphFor(BOOL animated, NSString *why) {
    SGRGlyphView *glyph = sg_playGlyph;
    int paused = pausedNow(sg_playView);
    if (!glyph || paused < 0) {
        tracePlayGlyph(why, paused, glyph ? @"nothing can tell, left" : @"no glyph yet");
        return;
    }
    glyph.alpha = spinnerShowing(sg_playButton) ? 0 : 1;
    hideStandIns(sg_playView, sg_playButton, glyph);
    CFTimeInterval now = CACurrentMediaTime();
    if (sg_tappedUntil) {
        if (paused != sg_tappedPaused) {
            if (now < sg_tappedUntil) {
                tracePlayGlyph(why, paused, @"held for the tap");
                return;
            }
            static NSUInteger logged;
            if (logged++ < 5) SGLog(@"redesign player: %.1f s after the tap paused=%d, not %d (Spotify's button \"%@\", player %d, published %d)", kTapTrust, paused, sg_tappedPaused, spotifyWord(sg_playView), liveState().isPaused, SGPlayerState().isPaused);
        }
        sg_tappedUntil = 0;
    }
    // Set outright: a replace transition is one more layer that can be left showing the old symbol.
    [glyph setSymbol:symbolFor(paused) animated:NO];
    tracePlayGlyph(why, paused, [NSString stringWithFormat:@"set %@", symbolFor(paused)]);
}

static void refreshPlayGlyph(BOOL animated) {
    refreshPlayGlyphFor(animated, @"layout");
}

// The player's state reaches the glyph a beat after the tap (the request goes through the player core
// and comes back as a state), which read as a slow button; Spotify's own disc turns at the touch. So the
// glyph turns at the touch too, to the opposite of the state before the tap, and the state settles it after.
// Not the opposite of what the glyph shows: a state reported inside the tap has turned it already, and the
// tap turned it back and held it there against the state (owner's report, 2026-11-25).
static void playTapped(BOOL wasPaused) {
    SGRGlyphView *glyph = sg_playGlyph;
    if (!glyph || glyph.alpha == 0) return;
    sg_tappedPaused = !wasPaused;
    sg_tappedUntil = CACurrentMediaTime() + kTapTrust;
    [glyph setSymbol:symbolFor(sg_tappedPaused) animated:NO];
    // Spotify's button and the player settle at their own pace; the glyph looks again until they have.
    for (NSNumber *delay in @[@0.1, @0.4, @(kTapTrust), @2.5]) {
        NSString *why = [NSString stringWithFormat:@"%.1f s after the tap", delay.doubleValue];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ refreshPlayGlyphFor(YES, why); });
    }
}

static void playGlyph(UIView *host) {
    UIView *play = SGRFindByIdentifier(host, @"SPTNowPlayingPlayButton", &kPlayKey);
    if (!play) {
        logMissing(@"SPTNowPlayingPlayButton");
        return;
    }
    // Before the player has reported a state the glyph could only guess, so the disc stays.
    SPTPlayerState *state = SGPlayerState();
    if (!state) return;
    UIButton *button = nil;
    for (UIView *sub in play.subviews) {
        if ([sub isKindOfClass:UIButton.class]) button = (UIButton *)sub;
    }
    UIImageView *disc = nil;
    for (UIView *sub in button.subviews) {
        if ([sub isKindOfClass:UIImageView.class] && CGSizeEqualToSize(sub.bounds.size, button.bounds.size)) disc = (UIImageView *)sub;
    }
    if (!disc) {
        logMissing(@"the play button's disc");
        return;
    }
    SGRSuppress(disc);

    // Inside the button, over the disc it replaces, so it follows the button's own press.
    SGRGlyphView *glyph = glyphFor(play, symbolFor(state.isPaused), kPlayGlyphSize);
    // The key's own ink where the theme gives one: Terminal's glyph took the theme's text colour, the key's own green,
    // and vanished into it (2026-12-11).
    static UIColor *ink;
    static dispatch_once_t inked;
    dispatch_once(&inked, ^{ ink = SGStyleLaunchColor(@"PlayerPlay", @"color"); });
    if (ink) glyph.tintColor = ink;
    keepOnTop(glyph, button);
    hideStandIns(play, button, glyph);
    sg_playView = play;
    sg_playButton = button;
    sg_playGlyph = glyph;
    refreshPlayGlyph(NO);

    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign player: play glyph over %@ (disc %@ suppressed), spinner %@", NSStringFromClass(play.class), NSStringFromClass(disc.class), spinnerShowing(button) ? @"showing" : @"hidden"); });
}

%hook _TtC20NowPlaying_ModesImpl28PlaybackControlsElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (!host) return;
    // The unit lays out before its row does, and the glyphs are centered on the buttons in it.
    [SGRowIn(host) layoutIfNeeded];
    sg_controlsHost = host;
    skipGlyph(host, @"SPTNowPlayingPreviousTrackButton", &kPreviousKey, @"backward.fill");
    skipGlyph(host, @"SPTNowPlayingNextTrackButton", &kNextKey, @"forward.fill");
    playGlyph(host);
}
%end

@interface SGRPlayerControlsWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGRPlayerControlsWatcher

- (void)playerStateDidChange:(SPTPlayerState *)state {
    // The first state can land after the controls laid out, which left the disc for want of one.
    if (!sg_playGlyph) [sg_controlsHost setNeedsLayout];
    refreshPlayGlyphFor(YES, [NSString stringWithFormat:@"state paused=%d loading=%d", state.isPaused, state.isLoading]);
    // Spotify raises its spinner a moment after a state says loading, and drops it a moment after.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSpinnerCheck * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ refreshPlayGlyphFor(YES, @"spinner check"); });
}

@end

static SGRPlayerControlsWatcher *sg_controlsWatcher;

#pragma mark - times

static UILabel *monospaced(UIView *host, NSString *identifier, const void *findKey) {
    UILabel *label = (UILabel *)SGRFindByIdentifier(host, identifier, findKey);
    if (![label isKindOfClass:UILabel.class]) {
        logMissing(identifier);
        return nil;
    }
    SGRMonospacedDigits(label);
    return label;
}

// The action the play button's own UIButton sends (objc-methods.txt: -[PlayButtonView uiButtonTapped]).
// Only the player's button turns the glyph: the sticky header and every page with a play button of
// its own use the same class.
%hook _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView
- (void)uiButtonTapped {
    BOOL mine = (UIView *)self == sg_playView;
    int wasPaused = mine ? pausedNow((UIView *)self) : -1;
    if (mine) tracePlayGlyph(@"tap, before Spotify", wasPaused, @"");
    %orig;
    if (!mine || wasPaused < 0) return;
    playTapped(wasPaused);
    tracePlayGlyph(@"tap, after Spotify", wasPaused, [NSString stringWithFormat:@"turned to %@ for the tap", symbolFor(!wasPaused)]);
    static NSUInteger logged;
    if (logged++ < 8) SGLog(@"redesign player: play tapped while paused=%d; Spotify's button now \"%@\", the glyph %@", wasPaused, spotifyWord((UIView *)self), sg_playGlyph.symbol);
}
%end

#pragma mark - tap to seek

// Spotify's slider only drags. A tap in the band around it seeks: anywhere across the duration unit's height,
// up to kSeekReach past either end of the bar, moving at most kSeekSlop and lifting within kSeekLongest. A tap
// on the thumb is the thumb's, and a tap on a time is Spotify's, which turns the remaining time into the length.
static const CGFloat kSeekReach = 12, kSeekSlop = 10, kThumbSlop = 6;
static const NSTimeInterval kSeekLongest = 0.5;
// The tap is played to the slider as a short drag, so Spotify's unit seeks the way it does at the end of one.
// Meanwhile the slider says it is still tracking, until the player's position is this near the place tapped or
// for this long at most, so the unit does not put the thumb back to the old place first. A drag that did not
// seek by kSeekCheck is seeked directly.
static const NSInteger kSeekNear = 1500;
static const NSTimeInterval kSeekHold = 2, kSeekCheck = 1;

static char kSliderKey, kSeekTapKey, kTakeTimeKey, kRemainingTimeKey;
static __weak UISlider *sg_seekSlider;
static __weak UISlider *sg_seekDragging;
static NSInteger sg_seekTarget;
static CFTimeInterval sg_seekHeldUntil;

static CGFloat thumbCentre(UISlider *slider, float value) {
    CGRect bounds = slider.bounds;
    return CGRectGetMidX([slider thumbRectForBounds:bounds trackRect:[slider trackRectForBounds:bounds] value:value]);
}

// Where along the song a point on the slider is, over the thumb's travel rather than the slider's width, so
// either end of the bar is the song's start or end exactly.
CGFloat SGRSeekShareAt(UISlider *slider, CGPoint point) {
    CGFloat start = thumbCentre(slider, slider.minimumValue), end = thumbCentre(slider, slider.maximumValue);
    if (end - start < 1) return NAN;
    return MIN(1, MAX(0, (point.x - start) / (end - start)));
}

// Whether a tap at `point` in the duration unit's view seeks.
BOOL SGRSeekTapLands(UIView *unit, UISlider *slider, CGPoint point) {
    if (!slider.window || !slider.enabled || ![slider isDescendantOfView:unit] || !CGRectContainsPoint(unit.bounds, point)) return NO;
    CGRect bar = [unit convertRect:slider.bounds fromView:slider];
    if (point.x < CGRectGetMinX(bar) - kSeekReach || point.x > CGRectGetMaxX(bar) + kSeekReach) return NO;
    CGRect bounds = slider.bounds;
    CGRect thumb = [slider thumbRectForBounds:bounds trackRect:[slider trackRectForBounds:bounds] value:slider.value];
    if (CGRectContainsPoint(CGRectInset([unit convertRect:thumb fromView:slider], -kThumbSlop, -kThumbSlop), point)) return NO;
    for (UIView *time in @[SGRFindByIdentifier(unit, @"now-playing-time-take-label", &kTakeTimeKey) ?: NSNull.null,
                           SGRFindByIdentifier(unit, @"now-playing-time-remaning-label", &kRemainingTimeKey) ?: NSNull.null]) {
        if ([time isKindOfClass:UIView.class] && !time.hidden && CGRectContainsPoint([unit convertRect:time.bounds fromView:time], point)) return NO;
    }
    return YES;
}

static BOOL seekHeld(void) {
    if (!sg_seekHeldUntil) return NO;
    NSInteger at = SGKaraokePositionMs();
    if (CACurrentMediaTime() < sg_seekHeldUntil && (at < 0 || labs(at - sg_seekTarget) >= kSeekNear)) return YES;
    sg_seekHeldUntil = 0;
    return NO;
}

// Whether Spotify listens to the slider's control events, which is how a played drag reaches it.
static BOOL listensToSlider(UISlider *slider) {
    __block BOOL listens = NO;
    [slider enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
        if (events & (UIControlEventTouchUpInside | UIControlEventValueChanged)) listens = *stop = YES;
    }];
    return listens;
}

static void seekTo(UISlider *slider, CGFloat share) {
    SPTPlayerState *state = SGPlayerState();
    if (!state || state.duration <= 0 || isnan(share)) return;
    NSInteger ms = (NSInteger)(share * state.duration * 1000);
    SGPlayFeedback(SGFeedbackSkip);
    BOOL played = listensToSlider(slider);
    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"redesign player: a tap seeks to %.3f of the song, %@", share, played ? @"played to the slider as a drag" : @"directly (nothing listens to the slider)");
    if (!played) {
        SGKaraokeSeek(ms);
        return;
    }
    [slider setValue:slider.minimumValue + share * (slider.maximumValue - slider.minimumValue) animated:NO];
    sg_seekSlider = slider;
    sg_seekTarget = ms;
    sg_seekHeldUntil = CACurrentMediaTime() + kSeekHold;
    [slider sendActionsForControlEvents:UIControlEventTouchDown];
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
    [slider sendActionsForControlEvents:UIControlEventTouchUpInside];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kSeekCheck * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        NSInteger at = SGKaraokePositionMs();
        if (sg_seekTarget != ms || at < 0 || labs(at - ms) < kSeekNear) return;
        SGLog(@"redesign player: the played drag did not seek (at %ld ms, not %ld), seeking directly", (long)at, (long)ms);
        sg_seekHeldUntil = 0;
        SGKaraokeSeek(ms);
    });
}

// A recognizer of its own rather than a tap: UIKit lets a slider keep a single tap from a tap recognizer
// over it, and the band reaches past the slider.
@interface SGRSeekTap : UIGestureRecognizer
@property (nonatomic, weak) UISlider *slider;
@end

@implementation SGRSeekTap {
    CGPoint _start;
    CFTimeInterval _began;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UIView *unit = self.view;
    UITouch *touch = touches.anyObject;
    CGPoint point = [touch locationInView:unit];
    if (touches.count > 1 || [event touchesForGestureRecognizer:self].count > 1 || !SGRSeekTapLands(unit, self.slider, point)) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    _start = point;
    _began = CACurrentMediaTime();
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint point = [touches.anyObject locationInView:self.view];
    if (hypot(point.x - _start.x, point.y - _start.y) > kSeekSlop) self.state = UIGestureRecognizerStateFailed;
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    BOOL tap = CACurrentMediaTime() - _began <= kSeekLongest;
    self.state = tap ? UIGestureRecognizerStateEnded : UIGestureRecognizerStateFailed;
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    self.state = UIGestureRecognizerStateFailed;
}

- (void)sgr_seek {
    UISlider *slider = self.slider;
    if (slider) seekTo(slider, SGRSeekShareAt(slider, [self.view convertPoint:_start toView:slider]));
}
@end

// Spotify's slider drags only from its thumb, which Music's look hides, and early in a song the thumb sits on the
// bar's leading end, so the bar could not be dragged (owner's report, 2026-11-22). A sideways drag anywhere along the
// band moves the position from where it is, the way Music's scrubber does; the thumb itself still drags as Spotify's.
@interface SGRSeekPan : UIPanGestureRecognizer
@property (nonatomic, weak) UISlider *slider;
@end

@implementation SGRSeekPan {
    CGPoint _start;
    float _from;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint point = [touches.anyObject locationInView:self.view];
    if (touches.count > 1 || !SGRSeekTapLands(self.view, self.slider, point)) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    _start = point;
    [super touchesBegan:touches withEvent:event];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    // Up and down stays the player's (its close by a swipe down).
    CGPoint point = [touches.anyObject locationInView:self.view];
    if (self.state == UIGestureRecognizerStatePossible && fabs(point.y - _start.y) > fabs(point.x - _start.x)) {
        self.state = UIGestureRecognizerStateFailed;
        return;
    }
    [super touchesMoved:touches withEvent:event];
}

- (void)sgr_drag {
    UISlider *slider = self.slider;
    if (!slider) return;
    float min = slider.minimumValue, max = slider.maximumValue;
    switch (self.state) {
        case UIGestureRecognizerStateBegan:
            _from = slider.value;
            sg_seekDragging = slider;
            [slider setNeedsLayout];
            [slider sendActionsForControlEvents:UIControlEventTouchDown];
            break;
        case UIGestureRecognizerStateChanged: {
            CGFloat travel = MAX(1, thumbCentre(slider, max) - thumbCentre(slider, min));
            float value = _from + [self translationInView:slider].x / travel * (max - min);
            [slider setValue:MIN(max, MAX(min, value)) animated:NO];
            [slider sendActionsForControlEvents:UIControlEventValueChanged];
            break;
        }
        case UIGestureRecognizerStateEnded:
            sg_seekDragging = nil;
            [slider setNeedsLayout];
            if (max > min) seekTo(slider, (slider.value - min) / (max - min));
            break;
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            sg_seekDragging = nil;
            [slider setNeedsLayout];
            [slider setValue:_from animated:NO];
            [slider sendActionsForControlEvents:UIControlEventTouchUpOutside];
            break;
        default:
            break;
    }
}
@end

static void watchSlider(UIView *host) {
    UISlider *slider = (UISlider *)SGRFindByIdentifier(host, @"SPTNowPlayingSliderV2", &kSliderKey);
    if (![slider isKindOfClass:UISlider.class]) return;
    SGRSeekTap *tap = objc_getAssociatedObject(host, &kSeekTapKey);
    if (!tap) {
        tap = [[SGRSeekTap alloc] initWithTarget:nil action:nil];
        [tap addTarget:tap action:@selector(sgr_seek)];
        [host addGestureRecognizer:tap];
        objc_setAssociatedObject(host, &kSeekTapKey, tap, OBJC_ASSOCIATION_ASSIGN);
        SGLog(@"redesign player: a tap around the progress bar seeks");
    }
    tap.slider = slider;
    static char kSeekPanKey;
    SGRSeekPan *pan = objc_getAssociatedObject(host, &kSeekPanKey);
    if (!pan) {
        pan = [[SGRSeekPan alloc] initWithTarget:nil action:nil];
        [pan addTarget:pan action:@selector(sgr_drag)];
        pan.maximumNumberOfTouches = 1;
        [host addGestureRecognizer:pan];
        objc_setAssociatedObject(host, &kSeekPanKey, pan, OBJC_ASSOCIATION_ASSIGN);
    }
    pan.slider = slider;
    // Music's look, asked from a pass outside the slider's own layout.
    slider.minimumTrackTintColor = UIColor.whiteColor;
    slider.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.24];
    slider.thumbTintColor = UIColor.clearColor;
}

// Music's scrubber: the volume row's numbers again — a 7pt capsule at rest, 18pt while held, white fill
// over a dimmed capsule, and the thumb white while held, gone at rest. The tints are set from the watch
// pass, the window attach and the tracking calls only: setting a slider tint inside its own layout lays
// it out again and again, and the app hangs.
static const CGFloat kSeekTrackRest = 7, kSeekTrackHeld = 18;

// The A–B loop (Shared/Player/ABLoop.h) on the bar: the stretch between A and B in the accent colour, over the track.
static char kLoopBandKey;
static __weak UISlider *sg_progressSlider;

static void placeLoopBand(UISlider *slider) {
    UIView *band = objc_getAssociatedObject(slider, &kLoopBandKey);
    NSInteger a = SGABLoopA(), b = SGABLoopB();
    double duration = SGPlayerState().duration;
    if (a < 0 || duration <= 0) { band.hidden = YES; return; }
    if (!band) {
        band = [UIView new];
        band.userInteractionEnabled = NO;
        band.accessibilityIdentifier = @"spotifried-ab-loop";
        band.layer.cornerCurve = kCACornerCurveContinuous;
        objc_setAssociatedObject(slider, &kLoopBandKey, band, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (band.superview != slider) [slider addSubview:band];
    [slider bringSubviewToFront:band];
    CGRect track = [slider trackRectForBounds:slider.bounds];
    double ms = duration * 1000;
    CGFloat x0 = CGRectGetMinX(track) + track.size.width * MIN(1, a / ms);
    CGFloat x1 = b >= 0 ? CGRectGetMinX(track) + track.size.width * MIN(1, b / ms) : x0 + 3;
    CGFloat height = track.size.height + 4;
    band.frame = CGRectMake(x0, CGRectGetMidY(track) - height / 2, MAX(3, x1 - x0), height);
    band.layer.cornerRadius = height / 2;
    band.backgroundColor = [SGRAccent() colorWithAlphaComponent:0.75];
    band.hidden = NO;
}

%hook _TtCO17NowPlaying_ECMKit11ProgressBar6Slider
- (void)layoutSubviews {
    %orig;
    sg_progressSlider = (UISlider *)self;
    placeLoopBand((UISlider *)self);
}
- (BOOL)isTracking {
    return (UISlider *)self == sg_seekDragging || ((UISlider *)self == sg_seekSlider && seekHeld()) || %orig;
}
- (CGRect)trackRectForBounds:(CGRect)bounds {
    CGRect track = %orig;
    UISlider *slider = (UISlider *)self;
    CGFloat height = slider.isTracking ? kSeekTrackHeld : kSeekTrackRest, midY = CGRectGetMidY(track);
    return CGRectMake(track.origin.x, midY - height / 2, track.size.width, height);
}
- (void)didMoveToWindow {
    %orig;
    UISlider *slider = (UISlider *)self;
    slider.minimumTrackTintColor = UIColor.whiteColor;
    slider.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.24];
    slider.thumbTintColor = slider.isTracking ? UIColor.whiteColor : UIColor.clearColor;
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    BOOL began = %orig;
    if (began) {
        UISlider *slider = (UISlider *)self;
        slider.minimumTrackTintColor = UIColor.whiteColor;
        slider.maximumTrackTintColor = [UIColor colorWithWhite:1 alpha:0.24];
        slider.thumbTintColor = UIColor.whiteColor;
        [slider setNeedsLayout];
    }
    return began;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    %orig;
    UISlider *slider = (UISlider *)self;
    slider.thumbTintColor = UIColor.clearColor;
    [slider setNeedsLayout];
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    %orig;
    UISlider *slider = (UISlider *)self;
    slider.thumbTintColor = UIColor.clearColor;
    [slider setNeedsLayout];
}
%end

%hook _TtC20NowPlaying_ModesImpl19DurationElementUnit
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (!host) return;
    watchSlider(host);
    UILabel *taken = monospaced(host, @"now-playing-time-take-label-internal", &kTakeKey);
    monospaced(host, @"now-playing-time-remaning-label-internal", &kRemainingKey);
    // Whether Spotify's font has digits of one width shows in the descriptor's feature settings.
    if (!taken) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign player: monospaced times in %@ %.0fpt, features %@", taken.font.fontName, taken.font.pointSize, taken.font.fontDescriptor.fontAttributes[UIFontDescriptorFeatureSettingsAttribute]); });
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:SGABLoopDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) { UISlider *slider = sg_progressSlider; if (slider) placeLoopBand(slider); }];
    sg_controlsWatcher = [SGRPlayerControlsWatcher new];
    SGAddPlayerStateObserver(sg_controlsWatcher);
    SGRequireClasses(@[
        @"_TtC20NowPlaying_ModesImpl28PlaybackControlsElementsUnit",
        @"_TtC20NowPlaying_ModesImpl19DurationElementUnit",
        @"_TtC28EncoreConsumerMobile_BaseKit14PlayButtonView",
        @"SPTEncoreIconView",
        @"_TtCO17NowPlaying_ECMKit11ProgressBar6Slider",
    ]);
}
