// Where the cards stand, what moves them, and Spotify's own player behind them (SGRLucid.h has the whole).
//
// Smoothness is the point of this theme (owner, 2026-12-19), so what moves is settled by three rules:
//
//   One place for everything. Four numbers say where all of it is: how far out, how far thrown to the side, how far the
//   queue is dealt, how far turned over. poseWith:put: works every layer's place out from them, and nothing else does.
//
//   A finger sets layers. Only transforms, opacities and the size of four plain pictures change; nothing is laid out,
//   blurred, masked or drawn while anything moves.
//
//   A spring is Core Animation's. Let go, the same function is asked for every step of the way ahead, and the steps are
//   handed over as keyframes: the render server plays them, so a busy app (Spotify making its player takes a tenth of a
//   second) cannot hold them up. A finger that lands meanwhile finds out where it is from the spring's own formula.
//
// The cards never change parents. The stage stands in Spotify's chrome over the pages, and what Spotify presents comes over
// it by itself. Its player is still presented, out of sight and untouchable, once the card has come to rest: the ⋯ menu,
// the devices and the heart are its. A pull up that is called off never wakes it.
#import <objc/runtime.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import "LucidStage.h"
#import "LucidCard.h"
#import "LucidQueue.h"
#import "LucidOpening.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Core/SGSelectedTab.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRReveal.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/PlayerDeck.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"

enum { kOut, kSide, kFan, kFlip, kWays };
enum { kCards = 5, kNow = 1 };   // the one before, the playing one, three behind it

static const CGFloat kEdge = 10, kPocket = 64, kPocketFoot = 10, kStands = 68, kStrip = 72, kThrow = 400;
static const CGFloat kDamping = 0.86;

static __weak SGRLucidStage *sg_stage;
static __weak UIViewController *sg_player;       // Spotify's, when it has one
// Spotify builds its player the first time it is asked for, 0.3 to 0.4 s of the main thread (sampled on the Mac,
// 2026-12-20): with the card already out, that was a stop just as the player had opened. It is asked for once, out of
// sight, a little after launch, and put away again by matchSpotify as the card is in the pocket.
static BOOL sg_warming, sg_connectWarmed, sg_playerCame;
static const CFTimeInterval kRested = 2.5;   // s without a finger before anything is built ahead
static NSHashTable<UIView *> *sg_items;          // Spotify's tabs

SGRLucidStage *SGRLucidStageNow(void) { return sg_stage; }

BOOL SGRLucidCovered;
NSUInteger SGRLucidReady;
static SGRLucidAhead sg_ahead;
SGRLucidAhead SGRLucidAheadNow(void) { return sg_ahead; }

static CGFloat held(CGFloat x) { return MAX(0, MIN(1, x)); }

static id<SPTPlayer> player(void) {
    id player = SGKaraokePlayer();
    return [player respondsToSelector:@selector(pause:)] ? player : nil;
}

#pragma mark - a spring

// x'' = -w^2 (x - to) - 2 z w x', solved: where it is and how fast at any time, with nothing to step.
typedef struct { CGFloat from, to, speed; CFTimeInterval start; BOOL on; } SGRLucidSpring;

static CGFloat springAt(SGRLucidSpring s, CFTimeInterval time, CGFloat *speed) {
    if (!s.on) {
        if (speed) *speed = 0;
        return s.to;
    }
    CGFloat w = SGRLucidNow()->pace, z = kDamping, d = w * sqrt(1 - z * z), t = MAX(0, time - s.start);
    CGFloat a = s.from - s.to, b = (s.speed + z * w * a) / d, e = exp(-z * w * t), c = cos(d * t), n = sin(d * t);
    if (speed) *speed = e * ((b * d - z * w * a) * c - (a * d + z * w * b) * n);
    return s.to + e * (a * c + b * n);
}

// When nothing of it is left to see: half a point of the longest way there is.
static CFTimeInterval springLasts(SGRLucidSpring s) {
    if (!s.on) return 0;
    CGFloat w = SGRLucidNow()->pace, most = MAX(fabs(s.from - s.to), fabs(s.speed) / w);
    return most < 0.0007 ? 0 : log(most / 0.0007) / (kDamping * w);
}

#pragma mark - the finger

@protocol SGRLucidFingered <NSObject>
- (void)fingerLands;
- (BOOL)fingerMoves:(CGPoint)way on:(UIView *)view;   // the first 7 points: NO when the way is not a card's
- (void)fingerAt:(CGPoint)way;
- (void)fingerLifts:(CGPoint)way speed:(CGPoint)speed moved:(BOOL)moved on:(UIView *)view at:(CGPoint)point;
@end

@interface SGRLucidFinger : UIGestureRecognizer
@property (nonatomic, weak) UIView<SGRLucidFingered> *stage;
@end

@implementation SGRLucidFinger {
    UITouch *_touch;
    CGPoint _from, _began, _was[8];
    CFTimeInterval _when[8];
    NSUInteger _count;
    BOOL _moved, _onKey;
}
- (void)note:(UITouch *)touch {
    _was[_count % 8] = [touch locationInView:_stage];
    _when[_count % 8] = touch.timestamp;
    _count++;
}
- (CGPoint)speed {   // over the last 70 ms; a finger that rested before it lifted throws nothing
    if (_count < 2) return CGPointZero;
    NSUInteger last = _count - 1, first = last;
    while (first > 0 && last - first < 7 && _when[last % 8] - _when[(first - 1) % 8] <= 0.07) first--;
    CFTimeInterval time = _when[last % 8] - _when[first % 8];
    if (time < 0.004 || CACurrentMediaTime() - _when[last % 8] > 0.1) return CGPointZero;
    return CGPointMake((_was[last % 8].x - _was[first % 8].x) / time, (_was[last % 8].y - _was[first % 8].y) / time);
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    if (_touch) {
        for (UITouch *other in touches) [self ignoreTouch:other forEvent:event];
        return;
    }
    for (UIView *v = touch.view; v && v != _stage; v = v.superview) if ([v isKindOfClass:SGRLucidSeek.class]) {
        [self ignoreTouch:touch forEvent:event];
        return;
    }
    _touch = touch;
    _onKey = NO;
    for (UIView *v = touch.view; v && v != _stage; v = v.superview) _onKey = _onKey || [v isKindOfClass:UIControl.class];
    _count = 0;
    _moved = NO;
    _from = [touch locationInView:_stage];
    [self note:touch];
    [_stage fingerLands];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_touch || ![touches containsObject:_touch]) return;
    [self note:_touch];
    CGPoint at = [_touch locationInView:_stage], way = CGPointMake(at.x - _from.x, at.y - _from.y);
    if (!_moved) {
        if (hypot(way.x, way.y) < (_onKey ? 14 : 7)) return;   // a thumb rolls on a key, and the key must still be pressed
        if (![_stage fingerMoves:way on:_touch.view]) {
            [_stage fingerLifts:CGPointZero speed:CGPointZero moved:NO on:nil at:at];
            _touch = nil;
            self.state = UIGestureRecognizerStateFailed;
            return;
        }
        _moved = YES;
        _began = at;   // from here, so the card does not jump by the points it took to be sure
        self.state = UIGestureRecognizerStateBegan;
        return;
    }
    [_stage fingerAt:CGPointMake(at.x - _began.x, at.y - _began.y)];
    self.state = UIGestureRecognizerStateChanged;
}
- (void)lift:(BOOL)cancelled {
    UITouch *touch = _touch;
    if (!touch) return;
    _touch = nil;
    CGPoint at = [touch locationInView:_stage];
    [_stage fingerLifts:CGPointMake(at.x - _began.x, at.y - _began.y) speed:cancelled ? CGPointZero : [self speed] moved:_moved on:cancelled ? nil : touch.view at:at];
    self.state = !_moved ? UIGestureRecognizerStateFailed : cancelled ? UIGestureRecognizerStateCancelled : UIGestureRecognizerStateEnded;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_touch || ![touches containsObject:_touch]) return;
    if (!CGPointEqualToPoint([_touch locationInView:_stage], _was[(_count - 1) % 8])) [self note:_touch];
    [self lift:NO];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_touch && [touches containsObject:_touch]) [self lift:YES];
}
- (void)reset {
    if (_touch) [self lift:YES];
    _touch = nil;
}
@end

#pragma mark - the pocket

// The tab bar: clear glass over the card's foot, a dot under the tab that is open. Its keys are Spotify's own
// tabs under the stage, which get the touch (hitTest:).
@interface SGRLucidPocket : UIView
- (void)dress;
- (void)stand:(BOOL)empty;   // no card behind it: dark of its own
@end

@implementation SGRLucidPocket {
    UIImageView *_pane, *_rim;
    UIView *_room;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _room = [UIView new];
    _room.layer.cornerCurve = kCACornerCurveContinuous;
    _pane = [UIImageView new];
    _rim = [UIImageView new];
    for (UIView *part in @[_room, _pane, _rim]) [self addSubview:part];
    [self dress];
    return self;
}
- (void)dress {
    CGFloat corner = MIN(kPocket / 2, MAX(12, SGRLucidNow()->corner));
    UIImage *(^stretched)(UIImage *) = ^(UIImage *image) {
        CGFloat cap = floor(image.size.width / 2) - 1;
        return [image resizableImageWithCapInsets:UIEdgeInsetsMake(cap, cap, cap, cap) resizingMode:UIImageResizingModeStretch];
    };
    _pane.image = stretched(SGRLucidPane(corner));
    _rim.image = stretched(SGRLucidRim(corner));
    _room.layer.cornerRadius = corner;
}
- (void)stand:(BOOL)empty {
    _pane.hidden = _rim.hidden = !empty;   // in the song's card the tabs are its foot, no pane on a pane
    _room.backgroundColor = empty ? [UIColor colorWithRed:0.09 green:0.09 blue:0.1 alpha:0.94] : UIColor.clearColor;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _room.frame = _pane.frame = _rim.frame = self.bounds;
}
@end

@interface SGRLucidTabs : SGRLucidPocket
- (void)refresh;
@end

@implementation SGRLucidTabs {
    NSArray<SGRGlyphView *> *_icons;
    NSArray<UILabel *> *_names;
    NSString *_made;
    UIView *_mark;
    CGFloat _markAt;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _mark = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 4, 4)];
    _mark.backgroundColor = UIColor.whiteColor;
    _mark.layer.cornerRadius = 2;
    [self addSubview:_mark];
    return self;
}
static NSString *symbolOf(NSString *identifier) {
    NSString *name = [identifier componentsSeparatedByString:@"."].lastObject.lowercaseString;   // "Your Library" is no path extension
    return [name isEqualToString:@"home"] ? @"house.fill" : [name isEqualToString:@"search"] ? @"magnifyingglass" : [name hasSuffix:@"library"] ? @"square.stack"
        : [name isEqualToString:@"create"] ? @"plus" : @"square.grid.2x2";
}
- (NSArray<UIView *> *)items {
    NSMutableArray<UIView *> *items = [NSMutableArray array];
    for (UIView *item in sg_items) if (item.window && item.window == self.window && item.bounds.size.width > 20) [items addObject:item];
    return [items sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:self].x) compare:@([b convertPoint:CGPointZero toView:self].x)];
    }];
}
- (void)dress {
    [super dress];
    _made = nil;
    [self refresh];
}
- (void)refresh {
    NSArray<UIView *> *items = [self items];
    if (!items.count || self.bounds.size.width < 100) return;
    BOOL named = SGRLucidNow()->names;
    NSMutableString *made = [NSMutableString stringWithFormat:@"%.0f %d", self.bounds.size.width, named];
    for (UIView *item in items) [made appendFormat:@" %@ %.0f", item.accessibilityIdentifier, [item convertPoint:CGPointZero toView:self].x];
    if (![made isEqualToString:_made]) {
        _made = made;
        for (UIView *old in [(NSArray *)_icons ?: @[] arrayByAddingObjectsFromArray:_names ?: @[]]) [old removeFromSuperview];
        NSMutableArray *icons = [NSMutableArray array], *names = [NSMutableArray array];
        for (UIView *item in items) {
            CGFloat x = CGRectGetMidX([item convertRect:item.bounds toView:self]);
            SGRGlyphView *icon = [[SGRGlyphView alloc] initWithSymbol:symbolOf(item.accessibilityIdentifier) pointSize:named ? 18 : 20 weight:UIImageSymbolWeightRegular];
            icon.tintColor = UIColor.whiteColor;
            icon.center = CGPointMake(x, named ? 25 : kPocket / 2 - 3);
            [self addSubview:icon];
            [icons addObject:icon];
            if (!named) continue;
            __block NSString *word = nil;
            SGForEachView(item, ^(UIView *view) { if (!word.length && [view isKindOfClass:UILabel.class]) word = ((UILabel *)view).text; });
            UILabel *name = [UILabel new];
            name.text = [word componentsSeparatedByString:@" "].lastObject;
            name.font = SGRLucidFont(10.5, UIFontWeightMedium);
            name.textColor = UIColor.whiteColor;
            [name sizeToFit];
            name.center = CGPointMake(x, 46);
            [self addSubview:name];
            [names addObject:name];
        }
        _icons = icons;
        _names = names;
        _markAt = -1;
    }
    for (NSUInteger i = 0; i < items.count && i < _icons.count; i++) {
        BOOL open = [SGSelectedTabItemID(items[i]) isEqualToString:items[i].accessibilityIdentifier];
        _icons[i].alpha = open ? 1 : 0.5;
        if (i < _names.count) _names[i].alpha = open ? 1 : 0.5;
        if (!open || _markAt == _icons[i].center.x) continue;
        BOOL first = _markAt < 0;
        _markAt = _icons[i].center.x;
        CGPoint to = CGPointMake(_markAt, kPocket - 12);
        _mark.hidden = SGRLucidNow()->names;   // the name in white says it
        if (first || SGRReduceMotion()) _mark.center = to;
        else SGRAnimate(SGRMotionRespond, ^{ self->_mark.center = to; }, nil);
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    [self refresh];
}
@end

#pragma mark - the stage

@interface SGRLucidStage () <SGRLucidFingered, SGRLucidCardActions, SGPlayerStateObserver>
- (CGFloat)barHeight;   // from the screen's foot, 0 while the stage is away
@end

@implementation SGRLucidStage {
    SGRLucidSpring _ways[kWays];
    CGFloat _held[kWays];            // where the finger has them
    BOOL _holding;                   // it does
    NSInteger _way;                  // which one it moves, -1 none yet
    CGFloat _was;                    // and where that was
    NSUInteger _run;

    NSArray<SGRLucidCard *> *_cards; // the one before, the playing one, and the ones behind it
    UIView *_veil;
    CAGradientLayer *_foot;          // what scrolls goes dark under the bar
    SGRLucidTabs *_tabs;
    SGRLucidPocket *_keys;           // the queue's: previous, play, next, the queue itself
    SGRGlyphButton *_keysPlay;
    SGRLucidQueue *_queue;
    SGRKaraokeView *_words;
    UILabel *_noWords;
    CGSize _laid;
    CGFloat _low, _high;             // the card's top in the pocket, and over the queue; out it is the screen's

    NSString *_expected;             // thrown to it; Spotify says so a moment later
    CFTimeInterval _expectedUntil, _askedUntil, _seekUntil;
    BOOL _askedPaused, _askedShuffle;
    CFTimeInterval _shuffleUntil;
    double _seekTo;
    NSUInteger _moves;               // of this finger, and what they cost, for the trace
    CFTimeInterval _cost, _most;
    NSTimer *_clock;
    BOOL _asks;                      // Spotify's player has been asked to come or go
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.accessibilityIdentifier = @"SGR.Lucid.Stage";
    _way = -1;
    _foot = [CAGradientLayer layer];
    _foot.colors = @[(id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.55].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.96].CGColor];
    _foot.zPosition = -100;   // under the cards
    [self.layer insertSublayer:_foot atIndex:0];
    _veil = [UIView new];
    _veil.layer.opacity = 0;
    _veil.userInteractionEnabled = NO;
    [self addSubview:_veil];
    _queue = [[SGRLucidQueue alloc] initWithFrame:CGRectZero];
    _queue.hidden = YES;
    [self addSubview:_queue];
    NSMutableArray *cards = [NSMutableArray array];
    __weak SGRLucidStage *weakSelf = self;
    for (NSInteger i = 0; i < kCards; i++) {
        SGRLucidCard *card = [[SGRLucidCard alloc] initWithFrame:CGRectZero];
        card.actions = self;
        card.artCame = ^(SGRLucidCard *of) { [weakSelf artCame:of]; };
        [cards addObject:card];
    }
    _cards = cards;
    for (SGRLucidCard *card in cards.reverseObjectEnumerator) [self addSubview:card];
    for (NSUInteger i = 0; i < kCards; i++) ((SGRLucidCard *)cards[i]).moves = i == kNow;
    _tabs = [SGRLucidTabs new];
    _tabs.userInteractionEnabled = NO;
    [self addSubview:_tabs];
    _keys = [SGRLucidPocket new];
    [self addSubview:_keys];
    [self makeKeys];
    [self order];

    SGRLucidFinger *finger = [SGRLucidFinger new];
    finger.stage = self;
    finger.delaysTouchesEnded = NO;
    [self addGestureRecognizer:finger];
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(asked:) name:SGPlayerAskedNotification object:nil];
    [center addObserver:self selector:@selector(dress) name:SGRLucidLookChanged object:nil];
    [center addObserver:self selector:@selector(artworkCame) name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(wakes) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(sleeps) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(linesCame:) name:SGKaraokeLinesDidChangeNotification object:nil];
    return self;
}

- (void)makeKeys {
    __weak SGRLucidStage *weakSelf = self;
    NSArray *symbols = @[@"backward.fill", @"play.fill", @"forward.fill", @"rectangle.stack"], *names = @[@"Previous track", @"Play", @"Next track", @"Close the queue"];
    for (NSUInteger i = 0; i < 4; i++) {
        SGRGlyphButton *key = [SGRGlyphButton buttonWithSymbol:symbols[i] pointSize:i == 1 ? 24 : 21 title:names[i]];
        key.tag = (NSInteger)i + 1;
        key.onTap = ^{
            SGRLucidStage *stage = weakSelf;
            if (i == 0 || i == 2) [stage cardSkip:i == 2];
            else if (i == 1) [stage cardPlay];
            else [stage cardQueue];
        };
        [_keys addSubview:key];
        if (i == 1) _keysPlay = key;
    }
}

- (void)refreshTabs { [_tabs refresh]; }

- (BOOL)out { return _ways[kOut].to > 0.5; }

#pragma mark layout

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(size, _laid) || size.width < 200) return;
    _laid = size;
    CGFloat W = size.width, H = size.height, pocket = H - kPocketFoot - kPocket;
    _low = pocket - kStands;
    _high = MAX(24, self.window.safeAreaInsets.top - 3);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _veil.frame = self.bounds;
    _foot.frame = CGRectMake(0, H - 200, W, 200);
    for (SGRLucidCard *card in _cards) {
        card.edge = kEdge;
        card.top = _high;
        card.bounds = CGRectMake(0, 0, W, H);
        card.layer.position = CGPointMake(W / 2, 0);
        [card layoutIfNeeded];
    }
    _tabs.bounds = _keys.bounds = CGRectMake(0, 0, W - 2 * kEdge, kPocket);
    _tabs.layer.position = _keys.layer.position = CGPointMake(W / 2, pocket + kPocket / 2);
    for (UIView *key in _keys.subviews) if (key.tag > 0) key.frame = CGRectMake(_keys.bounds.size.width * (key.tag - 0.5) / 4 - 33, 6, 66, 52);
    _queue.frame = CGRectMake(0, _high + kStrip + 12, W, H - _high - kStrip - 12);
    [_queue layoutIfNeeded];
    [CATransaction commit];
    [self settle];
    SGTrace(@"lucid", @"laid out %@, the card from %.0f in the pocket to %.0f over the queue", NSStringFromCGSize(size), _low, _high);
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    _laid = CGSizeZero;
    [self setNeedsLayout];
    if (self.window) [self show];
}

- (void)dress {
    for (SGRLucidCard *card in _cards) {
        [card dress];
        [card layoutIfNeeded];
        [card forgetArt];
    }
    [_tabs dress];
    [_keys dress];
    [_queue dress];
    [self show];
    [self settle];
}

#pragma mark what moves

- (CGFloat)at:(NSInteger)way { return _holding ? _held[way] : springAt(_ways[way], CACurrentMediaTime(), NULL); }

// The one place everything's place is worked out.
- (void)poseWith:(const CGFloat *)ways put:(SGRLucidPut)put {
    CGFloat out = ways[kOut], fan = MAX(-0.2, MIN(1.05, ways[kFan])) * held(out), veil = held(out);
    for (NSInteger i = 0; i < kCards; i++) [_cards[(NSUInteger)i] poseAt:i - kNow - ways[kSide] out:out fan:fan flip:ways[kFlip] size:_laid low:_low high:_high put:put];
    put(_veil.layer, @"opacity", @(veil));
    put(_tabs.layer, @"transform", @(CATransform3DMakeTranslation(0, held(out * 1.8) * 110, 0)));
    put(_keys.layer, @"transform", @(CATransform3DMakeTranslation(0, (1 - held(fan)) * 110, 0)));
    if (!_queue.hidden) [_queue poseAt:fan top:-12 - kStrip / 2 put:put];
}

- (void)set:(const CGFloat *)ways {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self poseWith:ways put:^(CALayer *layer, NSString *path, id value) { [layer setValue:value forKeyPath:path]; }];
    [CATransaction commit];
}

static NSString *const kRun = @"sgr.lucid.";

- (void)pass:(BOOL)on { for (SGRLucidCard *card in _cards) [card passes:on]; }

- (void)stopRun {
    _run++;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CGFloat any[kWays] = {0};
    [self poseWith:any put:^(CALayer *layer, NSString *path, id value) { [layer removeAnimationForKey:[kRun stringByAppendingString:path]]; }];
    [CATransaction commit];
}

// For tests: stands everything where four numbers say, and touches nothing else. Not a finger's, so nothing follows from it.
- (void)standAt:(NSString *)four {
    NSArray<NSString *> *parts = [four componentsSeparatedByString:@","];
    CGFloat ways[kWays];
    for (NSUInteger i = 0; i < kWays; i++) ways[i] = i < parts.count ? parts[i].doubleValue : 0;
    if (ways[kFan] > 0) [self openQueue], _queue.table.clipsToBounds = NO;
    for (SGRLucidCard *card in _cards) [card showBack];
    [self stopRun];
    [self pass:ways[kSide] != 0];
    [self set:ways];
}

// For tests: a throw that nobody tells Spotify about. A second later the old song is still the playing one and comes back.
- (void)tryThrow {
    [self slide:YES];
    [self run];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self show]; });
}

// Everything on its way to where its springs go, the steps worked out now and played by the render server.
- (void)run {
    CFTimeInterval now = CACurrentMediaTime(), lasts = 0;
    for (NSInteger i = 0; i < kWays; i++) lasts = MAX(lasts, _ways[i].on ? _ways[i].start - now + springLasts(_ways[i]) : 0);
    CGFloat rest[kWays];
    for (NSInteger i = 0; i < kWays; i++) rest[i] = _ways[i].to;
    [self stopRun];
    if (lasts < 0.01 || SGRReduceMotion() || !self.window) {
        for (NSInteger i = 0; i < kWays; i++) _ways[i].on = NO;
        [self set:rest];
        [self rested];
        return;
    }
    if (_ways[kSide].on) [self pass:YES];
    NSInteger steps = MAX(8, (NSInteger)ceil(lasts * 90));
    NSMutableArray<CALayer *> *layers = [NSMutableArray array];
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSMutableArray<NSMutableArray *> *values = [NSMutableArray array];
    for (NSInteger step = 0; step <= steps; step++) {
        CGFloat ways[kWays];
        for (NSInteger i = 0; i < kWays; i++) ways[i] = step == steps ? _ways[i].to : springAt(_ways[i], now + lasts * step / steps, NULL);
        __block NSUInteger n = 0;
        [self poseWith:ways put:^(CALayer *layer, NSString *path, id value) {   // always the same ones in the same order
            if (step == 0) {
                [layers addObject:layer];
                [paths addObject:path];
                [values addObject:[NSMutableArray arrayWithCapacity:(NSUInteger)steps + 1]];
            }
            if (n < values.count) [values[n] addObject:value];
            n++;
        }];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self set:rest];
    NSUInteger moved = 0;
    for (NSUInteger n = 0; n < layers.count; n++) {
        NSArray *of = values[n];
        id first = of.firstObject;
        BOOL still = YES;
        for (id value in of) if (![value isEqual:first]) { still = NO; break; }
        if (still) continue;
        CAKeyframeAnimation *way = [CAKeyframeAnimation animationWithKeyPath:paths[n]];
        way.values = of;
        way.calculationMode = kCAAnimationLinear;
        way.duration = lasts;
        way.beginTime = [layers[n] convertTime:now fromLayer:nil];
        way.fillMode = kCAFillModeBackwards;
        way.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
        [layers[n] addAnimation:way forKey:[kRun stringByAppendingString:paths[n]]];
        moved++;
    }
    [CATransaction commit];
    SGTrace(@"lucid", @"a spring of %.2f s: %lu layers' ways, %ld steps, worked out in %.1f ms", lasts, (unsigned long)moved, (long)steps, (CACurrentMediaTime() - now) * 1000);
    NSUInteger run = _run;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((lasts + 0.01) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (run != self->_run || self->_holding) return;
        for (NSInteger i = 0; i < kWays; i++) self->_ways[i].on = NO;
        [self rested];
    });
}

- (void)send:(NSInteger)way to:(CGFloat)to speed:(CGFloat)speed {
    CFTimeInterval now = CACurrentMediaTime();
    CGFloat moving = 0, at = _holding ? _held[way] : springAt(_ways[way], now, &moving);
    _ways[way] = (SGRLucidSpring){at, to, _holding ? speed : moving + speed, now, YES};
}

// At rest where everything was going, with no animation.
- (void)settle {
    if (_laid.width < 200 || _holding) return;
    [self stopRun];
    CGFloat rest[kWays];
    for (NSInteger i = 0; i < kWays; i++) {
        _ways[i].on = NO;
        rest[i] = _ways[i].to;
    }
    [self set:rest];
    [self rested];
}

- (void)touchable {
    BOOL out = self.out, fan = _ways[kFan].to > 0.5, flip = _ways[kFlip].to > 0.5;
    for (NSUInteger i = 0; i < kCards; i++) [_cards[i] restOut:out fan:fan flip:flip && i == kNow front:i == kNow];
    _queue.userInteractionEnabled = fan;
    _keys.userInteractionEnabled = fan;
    _keys.accessibilityElementsHidden = !fan;
    self.accessibilityViewIsModal = out;
}

// Everything stands still.
- (void)rested {
    [self pass:NO];
    [self touchable];
    if (_ways[kFan].to < 0.5) _queue.hidden = YES;
    _queue.table.clipsToBounds = !_queue.hidden;   // dealt out, the strips stay below the keys
    if (_ways[kFlip].to < 0.5) [_words removeFromSuperview];
    [self runClock];
    [self matchSpotify];
}

#pragma mark the cards

static BOOL sameSong(SPTPlayerTrack *a, SPTPlayerTrack *b) {
    NSString *x = SGURIString(a.URI), *y = SGURIString(b.URI);
    return x == y || [x isEqualToString:y];
}

static SPTPlayerTrack *songAt(NSArray *list, NSUInteger index) {
    NSUInteger n = 0;
    if (![list isKindOfClass:NSArray.class]) return nil;
    for (SPTPlayerTrack *track in list) {
        if (![track isKindOfClass:objc_getClass("SPTPlayerTrack")] || [SGURIString(track.URI) isEqualToString:@"spotify:delimiter"] || !track.trackTitle.length) continue;
        if (n++ == index) return track;
        if (n > 8) break;
    }
    return nil;
}

// By depth, not by place among the views: a view put elsewhere among its own loses what moves on it.
- (void)order {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < kCards; i++) _cards[i].layer.zPosition = -(CGFloat)i * 10;
    _queue.layer.zPosition = -100;
    _veil.layer.zPosition = -110;
    _tabs.layer.zPosition = _keys.layer.zPosition = 10;
    [CATransaction commit];
}

// The cards one further on, and the spring with them: each is drawn where it was, and goes on to its new place.
- (void)slide:(BOOL)next {
    CFTimeInterval now = CACurrentMediaTime();
    CGFloat speed = 0, at = springAt(_ways[kSide], now, &speed);
    [self turnCards:next];
    _ways[kSide] = (SGRLucidSpring){at + (next ? -1 : 1), 0, speed, now, YES};
}

// One further along the cards, the one that falls out at one end put at the other. Nothing is seen to move.
- (void)turnCards:(BOOL)next {
    NSMutableArray *cards = [_cards mutableCopy];
    if (next) {
        [cards addObject:cards.firstObject];
        [cards removeObjectAtIndex:0];
    } else {
        [cards insertObject:cards.lastObject atIndex:0];
        [cards removeLastObject];
    }
    _cards = cards;
    for (NSUInteger i = 0; i < kCards; i++) ((SGRLucidCard *)cards[i]).moves = i == kNow;   // the moving cover is the playing song's
    [self order];
}

- (void)fillCards {
    SPTPlayerState *state = SGPlayerState();
    [_cards[0] show:songAt(state.reverse, 0)];
    [_cards[kNow] show:state.track];
    for (NSUInteger i = 0; i < 3; i++) [_cards[kNow + 1 + i] show:songAt(state.future, i)];
}

- (void)show {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self show]; });
        return;
    }
    SPTPlayerState *state = SGPlayerState();
    BOOL any = state.track.trackTitle.length > 0;
    for (SGRLucidCard *card in _cards) card.hidden = !any;
    [_tabs stand:!any];
    [_keys stand:YES];   // the list goes on behind it
    if (!any) return;
    CFTimeInterval now = CACurrentMediaTime();
    if (_expected && now < _expectedUntil && ![SGURIString(state.track.URI) isEqualToString:_expected]) return;   // still the song before the throw
    _expected = nil;
    SGRLucidCard *playing = _cards[kNow];
    if (playing.track && !sameSong(playing.track, state.track) && !_holding) {
        // The song ended, or was changed elsewhere: its card leaves by itself
        BOOL next = sameSong(_cards[kNow + 1].track, state.track), back = !next && _cards[0].track && sameSong(_cards[0].track, state.track);
        _seekUntil = 0;
        if (next || back) {
            [self slide:next];
            [self fillCards];
            [self run];
        }
    }
    [self fillCards];
    [self showMarks];
    [self showTime];
    [self light];
}

- (BOOL)paused {
    SPTPlayerState *state = SGPlayerState();
    return CACurrentMediaTime() < _askedUntil ? _askedPaused : !state.isPlaying || state.isPaused;
}

- (void)showMarks {
    SPTPlayerState *state = SGPlayerState();
    BOOL paused = [self paused], shuffles = CACurrentMediaTime() < _shuffleUntil ? _askedShuffle : state.options.shufflingContext;
    for (NSUInteger i = 0; i < kCards; i++) {
        SGRLucidCard *card = _cards[i];
        // the playing one's as Spotify has it now: the card's own track is from when the song came, before it was looked up
        SPTPlayerTrack *track = i == kNow && sameSong(card.track, state.track) ? state.track : card.track;
        NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
        BOOL liked = [metadata[@"collection.in_collection"] isEqual:@"true"];
        // Spotify's own heart knows best, once its player is there; it says so only in its spoken name, in English
        if (i == kNow && sg_player.viewIfLoaded.window) liked = liked || [SGRFindByIdentifier(sg_player.view, @"Components.UI.AddToButton", NULL).accessibilityLabel hasPrefix:@"Added"];
        [card showPaused:paused];
        [card showShuffle:shuffles liked:liked];
    }
    SGRLucidSwap(_keysPlay.glyph, paused ? @"play.fill" : @"pause.fill", _ways[kFan].to > 0.5 && !_ways[kFan].on);
    _keysPlay.accessibilityLabel = paused ? @"Play" : @"Pause";
    [_keysPlay setNeedsLayout];
}

- (void)showTime {
    SPTPlayerState *state = SGPlayerState();
    double length = state.duration, at = SGKaraokePositionMs() / 1000.0;
    CFTimeInterval now = CACurrentMediaTime();
    if (at < 0) at = state.isPaused ? state.positionAsOfTimestamp : state.position;
    if (now < _seekUntil) {
        if (fabs(at - _seekTo) > 1.5) at = _seekTo;
        else _seekUntil = 0;
    }
    double speed = [self paused] ? 0 : state.playbackSpeed > 0.1 ? state.playbackSpeed : 1;
    for (NSUInteger i = 0; i < kCards; i++) {
        if (i == kNow) [_cards[i] showTime:at of:length speed:speed];
        else [_cards[i] showTime:0 of:[_cards[i].track.metadata[@"duration"] doubleValue] / 1000 speed:0];
    }
}

- (void)light {
    SGRLucidKeepLight(_cards[kNow].art, SGURIString(_cards[kNow].track.URI));
    id light = (id)(_cards[kNow].art ?: SGRLucidNoArt()).veil.CGImage;
    if (_veil.layer.contents == light) return;
    if (_veil.layer.contents && self.out && !SGRReduceMotion()) {
        CABasicAnimation *over = [CABasicAnimation animationWithKeyPath:@"contents"];
        over.fromValue = _veil.layer.contents;
        over.duration = 0.7;
        [_veil.layer addAnimation:over forKey:@"sgr.light"];
    }
    _veil.layer.contents = light;
    _veil.layer.opaque = YES;
}

- (void)artCame:(SGRLucidCard *)card { if (card == _cards[kNow]) [self light]; }
- (void)artworkCame { if (!_cards[kNow].art) [_cards[kNow] forgetArt]; }

- (void)playerStateDidChange:(SPTPlayerState *)state { [self show]; }

- (void)asked:(NSNotification *)note {
    _askedPaused = [note.object boolValue];
    _askedUntil = CACurrentMediaTime() + 2.5;
    [self showMarks];
    [self showTime];
}

- (void)wakes {
    [self show];
    [self runClock];
}

- (void)sleeps {
    [_clock invalidate];
    _clock = nil;
}

// The two times say another second only while the player is out; the lines go by themselves.
- (void)runClock {
    BOOL runs = self.window && self.out && UIApplication.sharedApplication.applicationState != UIApplicationStateBackground;
    if (runs == (_clock != nil)) return;
    [_clock invalidate];
    _clock = nil;
    if (!runs) return;
    __weak SGRLucidStage *weakSelf = self;
    _clock = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *timer) {
        SGRLucidStage *stage = weakSelf;
        if (stage) [stage->_cards[kNow] tickTime];
        else [timer invalidate];
    }];
    _clock.tolerance = 0.05;
    [NSRunLoop.mainRunLoop addTimer:_clock forMode:NSRunLoopCommonModes];
}

#pragma mark the finger

- (CGFloat)barHeight { return self.hidden || _laid.height <= 0 ? 0 : _laid.height - _low; }

- (CGRect)standing {   // what can be touched of the card in the pocket
    return CGRectMake(kEdge, _low - 8, _laid.width - 2 * kEdge, kStands + 8);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || _laid.width < 200) return nil;
    BOOL any = !_cards[kNow].hidden;
    if (any && (self.out || [self at:kOut] > 0.04)) return [super hitTest:point withEvent:event] ?: self;
    CGFloat top = _low + kStands;
    if (point.y >= top - 2) {
        // Spotify's tab under the glass, whose place is not quite the pocket's
        UIView *bar = nil;
        for (UIView *item in sg_items) if (item.window == self.window && item.window) { bar = item; break; }
        while (bar && ![bar.accessibilityIdentifier isEqualToString:@"elements-tabs-view-identifier"]) bar = bar.superview;
        if (!bar) return nil;
        CGPoint in = [self convertPoint:point toView:bar];
        in.y = MAX(8, MIN(40, in.y));
        return [bar hitTest:in withEvent:event];
    }
    if (!any || !CGRectContainsPoint([self standing], point)) return nil;
    return [super hitTest:point withEvent:event] ?: self;
}

// Whatever is on its way stops where it is, under the finger.
- (void)fingerLands {
    CFTimeInterval now = CACurrentMediaTime();
    BOOL moving = NO;
    for (NSInteger i = 0; i < kWays; i++) {
        moving = moving || (_ways[i].on && now - _ways[i].start < springLasts(_ways[i]));
        _held[i] = springAt(_ways[i], now, NULL);
    }
    _way = -1;
    if (!moving) return;
    _holding = YES;
    [self stopRun];
    [self set:_held];
}

- (void)readyWay {
    if (_way == kFan) [self openQueue], _queue.table.clipsToBounds = NO;
    if (_way == kOut || _way == kSide) [_cards[kNow] layoutIfNeeded];
}

- (BOOL)fingerMoves:(CGPoint)way on:(UIView *)view {
    BOOL side = fabs(way.x) > fabs(way.y), fan = _ways[kFan].to > 0.5, out = self.out, flip = _ways[kFlip].to > 0.5;
    if ([view isDescendantOfView:_queue.table]) {   // the list's, until it is pulled down past its top
        if (side || way.y < 0 || _queue.table.contentOffset.y > 0.5) return NO;
        for (UIView *v = view; v && v != _queue; v = v.superview) if ([NSStringFromClass(v.class) hasSuffix:@"ReorderControl"]) return NO;
    }
    if (_words.superview && [view isDescendantOfView:_words] && !side) return NO;   // the lyrics scroll
    if (side) {
        if (fan || flip) return NO;
        _way = kSide;
    } else if (fan || (out && way.y < 0 && !flip)) _way = kFan;
    else _way = kOut;
    _holding = YES;
    _was = _held[_way];
    [self stopRun];
    [self readyWay];
    [self set:_held];
    return YES;
}

- (void)fingerAt:(CGPoint)way {
    if (_way < 0) return;
    CGFloat x = _was;
    if (_way == kSide) {
        [self pass:YES];
        x -= way.x / kThrow;
        BOOL none = x > 0 ? !_cards[kNow + 1].track : !_cards[0].track;
        x = none ? x * 0.25 : MAX(-0.96, MIN(0.96, x));
    } else if (_way == kOut) {
        x -= way.y / _low;
        if (x > 1) x = 1 + (x - 1) * 0.2;
        if (x < 0) x *= 0.15;
    } else {
        x -= way.y / 300;
        if (x < 0) x *= 0.2;
        if (x > 1) x = 1 + (x - 1) * 0.1;
    }
    _held[_way] = x;
    CFTimeInterval began = CACurrentMediaTime();
    [self set:_held];
    CFTimeInterval cost = CACurrentMediaTime() - began;
    _moves++, _cost += cost, _most = MAX(_most, cost);
}

- (void)fingerLifts:(CGPoint)way speed:(CGPoint)speed moved:(BOOL)moved on:(UIView *)view at:(CGPoint)point {
    if (!moved) {
        BOOL held = _holding;
        if (held) {   // it stopped something: that goes on
            for (NSInteger i = 0; i < kWays; i++) [self send:i to:_ways[i].to speed:0];
            _holding = NO;
        }
        BOOL key = NO;
        for (UIView *v = view; v && v != self; v = v.superview) key = key || [v isKindOfClass:UIControl.class] || [v isKindOfClass:UITableViewCell.class];
        if (view && !key) {
            if (!self.out) [self sendWay:kOut to:1];
            else if (_ways[kFan].to > 0.5 && CGRectContainsPoint(CGRectMake(0, _high, _laid.width, kStrip), point)) [self sendWay:kFan to:0];
            else if (held) [self run];
        } else if (held) [self run];
        return;
    }
    NSInteger by = _way;
    _way = -1;
    if (_moves) SGTrace(@"lucid", @"a finger's %lu moves, %.2f ms each, %.2f at most; let go at %.2f, %.0f pt/s", (unsigned long)_moves, _cost / _moves * 1000, _most * 1000, _held[by], by == kSide ? speed.x : speed.y);
    _moves = 0, _cost = _most = 0;
    CGFloat x = _held[by];
    if (by == kSide) {
        CGFloat v = -speed.x / kThrow, going = x + v * 0.16;
        NSInteger to = going > 0.26 && _cards[kNow + 1].track ? 1 : going < -0.26 && _cards[0].track ? -1 : 0;
        if (to) {
            [self turnCards:to > 0];
            _held[kSide] -= to;
        }
        [self letGo:kSide to:0 speed:v];
        if (to) [self thrown:to > 0];
    } else if (by == kOut) {
        CGFloat v = -speed.y / _low;
        BOOL out = x + v * 0.16 > (_was > 0.5 ? 0.72 : 0.28);
        if (!out) _ways[kFan].to = _ways[kFlip].to = 0;
        [self letGo:kOut to:out speed:v];
    } else if (by == kFan) {
        CGFloat v = -speed.y / 300;
        [self letGo:kFan to:x + v * 0.16 > (_was > 0.5 ? 0.7 : 0.3) speed:v];
    }
}

- (void)letGo:(NSInteger)way to:(CGFloat)to speed:(CGFloat)speed {
    for (NSInteger i = 0; i < kWays; i++) [self send:i to:i == way ? to : _ways[i].to speed:i == way ? MAX(-12, MIN(12, speed)) : 0];
    _holding = NO;
    if (way != kSide && fabs(to - _was) > 0.5) SGPlayFeedback(SGFeedbackDetent);
    [self touchable];
    [self run];
}

- (void)sendWay:(NSInteger)way to:(CGFloat)to {
    if (_holding) return;
    [self send:way to:to speed:0];
    if (way == kOut && to < 0.5) {
        [self send:kFan to:0 speed:0];
        [self send:kFlip to:0 speed:0];
    }
    [self touchable];
    [self run];
}

- (void)sendOut:(BOOL)out animated:(BOOL)animated {
    if (out == self.out || _holding) return;
    [self sendWay:kOut to:out];
    if (!animated) [self settle];
}

#pragma mark what it does

- (void)thrown:(BOOL)next {
    _expected = SGURIString(_cards[kNow].track.URI);
    _expectedUntil = CACurrentMediaTime() + 3;
    _seekUntil = 0;
    SGPlayFeedback(SGFeedbackSkip);
    id<SPTPlayer> to = player();
    if (next) [to skipToNextTrackWithOptions:nil];
    else {
        // Spotify's previous goes back to the song's start past its first seconds: from the start it goes a song back
        BOOL late = SGKaraokePositionMs() > 2500;
        if (late) SGKaraokeSeek(0);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(late ? 0.12 * NSEC_PER_SEC : 0)), dispatch_get_main_queue(), ^{ [to skipToPreviousTrackWithOptions:nil]; });
    }
    for (NSUInteger i = 0; i < kCards; i++) if (i != kNow) [_cards[i] showTime:0 of:0 speed:0];
    [_cards[kNow] showTime:0 of:[_cards[kNow].track.metadata[@"duration"] doubleValue] / 1000 speed:0];
    [self light];
    // if Spotify never says so (a skip it does not allow), the song that plays comes back
    __weak SGRLucidStage *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (weakSelf) [weakSelf show]; });
}

// Once the asking has run out the key says what Spotify says, followed or not.
- (void)checkPlay {
    if (CACurrentMediaTime() < _askedUntil - 0.02) return;   // asked again since
    SPTPlayerState *state = SGPlayerState();
    if ((!state.isPlaying || state.isPaused) != _askedPaused) SGLog(@"lucid: asked to %@, and Spotify did not follow", _askedPaused ? @"pause" : @"play");
    [self showMarks];
    [self showTime];
}

- (void)cardPlay {
    BOOL pause = ![self paused];
    _askedPaused = pause;
    _askedUntil = CACurrentMediaTime() + 2.5;
    [self showMarks];
    [self showTime];
    SPTPlayerState *state = SGPlayerState();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self checkPlay]; });
    SGTrace(@"lucid", @"play key: asks for %@ of %@ (playing %d, paused %d)", pause ? @"pause" : @"resume", [(id)player() class], state.isPlaying, state.isPaused);
#if SG_DRIVER
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"sgr.lucid.dry"]) return;   // a test's: nothing plays on the owner's devices
#endif
    if (!player()) {   // not asked for its state yet: the key of Spotify's own bar, which is still there under the stage
        SGLog(@"lucid: no player to ask, Spotify's own play button is pressed");
        SGRDeckPress(self.superview, @"SPTNowPlayingPlayButton");
    } else if (pause) [player() pause:nil];
    else [player() resume:nil];
}

- (void)cardSkip:(BOOL)next {
    if (!next && SGKaraokePositionMs() > 3000) {   // the key's, as everywhere: the song from its start
        [self cardSeek:0];
        return;
    }
    if (!(next ? _cards[kNow + 1] : _cards[0]).track || _holding) {
        if (next) [player() skipToNextTrackWithOptions:nil];
        else [player() skipToPreviousTrackWithOptions:nil];
        return;
    }
    [self slide:next];
    [self run];
    [self thrown:next];
}

- (void)cardSeek:(double)share {
    double length = SGPlayerState().duration;
    if (length <= 0) return;
    _seekTo = share * length;
    _seekUntil = CACurrentMediaTime() + 2;
    SGKaraokeSeek((NSInteger)(_seekTo * 1000));
    [self showTime];
}

- (void)press:(NSString *)identifier {
    if (sg_player.viewIfLoaded.window) SGRDeckPress(sg_player.view, identifier);
    else SGLog(@"lucid: %@ asked for before Spotify's player was there", identifier);
}

- (void)cardLike {
    [self press:@"Components.UI.AddToButton"];
    for (NSNumber *wait in @[@0.15, @0.6, @1.5])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self showMarks]; });
}

- (void)cardMore:(UIView *)from {
    SGRPlayerMenuComesFrom(from);
    [self press:@"Context menu"];
}

- (void)cardDevices { [self press:@"Components.ConnectButtonOutputSwitcher"]; }

- (void)cardShuffle {
    _askedShuffle = !(CACurrentMediaTime() < _shuffleUntil ? _askedShuffle : SGPlayerState().options.shufflingContext);
    _shuffleUntil = CACurrentMediaTime() + 1.5;
    [player() setShufflingContext:_askedShuffle];
    [self showMarks];
}

- (void)openQueue {
    if (!_queue.hidden) return;
    [UIView performWithoutAnimation:^{
        self->_queue.hidden = NO;
        [self->_queue.table setContentOffset:CGPointZero animated:NO];
        [self->_queue refresh];
        [self->_queue layoutIfNeeded];
    }];
}

- (void)cardQueue {
    BOOL open = _ways[kFan].to > 0.5;
    if (!open) [self openQueue];
    _queue.table.clipsToBounds = NO;
    [self sendWay:kFan to:!open];
}

- (void)cardWords {
    BOOL open = _ways[kFlip].to > 0.5;
    if (!open) {
        UIView *room = _cards[kNow].wordsRoom;
        if (!_words) {
            _words = [[SGRKaraokeView alloc] initWithFrame:room.bounds];
            _words.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            _words.extrasHidden = YES;
            [_words useCompactFontSize:round(27 * SGRLucidNow()->size)];
            _noWords = [UILabel new];
            _noWords.textColor = [UIColor colorWithWhite:1 alpha:0.5];
            _noWords.textAlignment = NSTextAlignmentCenter;
            _noWords.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        }
        _words.frame = room.bounds;
        _noWords.frame = room.bounds;
        _noWords.font = SGRLucidFont(17, UIFontWeightMedium);
        [room addSubview:_noWords];
        [room addSubview:_words];
        [self nameWords];
        [_cards[kNow] showBack];
    }
    [self sendWay:kFlip to:!open];
}

- (void)nameWords {
    NSString *track = SGKaraokePlayingTrack();
    BOOL any = track && SGKaraokeLinesForTrack(track).count > 0;
    _words.hidden = !any;
    _noWords.hidden = any;
    _noWords.text = track && SGKaraokeLooking(track) ? @"Looking for lyrics" : @"No lyrics for this song";
    if (track && !any && !SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
}

- (void)linesCame:(NSNotification *)note { if (_words.superview) [self nameWords]; }

#pragma mark Spotify's own player

static BOOL playerThere(void) {
    UIViewController *vc = sg_player;
    return vc.viewIfLoaded.window != nil && !vc.isBeingDismissed;
}

// The card at rest, Spotify's player is had or let go to match: behind the card, where the work cannot be seen.
- (void)matchSpotify {
    if (_asks || _cards[kNow].hidden || playerThere() == self.out) return;
    _asks = YES;
    CFTimeInterval began = CACurrentMediaTime();
    if (self.out) [self callPlayer];
    else SGRDeckPress(sg_player.view, @"now-playing-minimize-button");
    SGTrace(@"lucid", @"Spotify's player asked to %@, %.0f ms", self.out ? @"come" : @"go", (CACurrentMediaTime() - began) * 1000);
    __weak SGRLucidStage *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRLucidStage *stage = weakSelf;
        if (!stage) return;
        stage->_asks = NO;
        [stage showMarks];
        if (playerThere() != stage.out) SGLog(@"lucid: Spotify's player is %@ and the card is %@", playerThere() ? @"there" : @"not there", stage.out ? @"out" : @"in the pocket");
    });
}

// It can take longer than the half second above: a card put away meanwhile takes it along.
- (void)spotifyCame {
    _asks = NO;
    // built ahead: the Connect sheet is too (Spotify's SwiftUI, 0.3 to 0.4 s the first time), before the player goes again
    sg_playerCame = YES;
    if (sg_warming && !sg_connectWarmed && !SGRLucidCovered && SGRSinceTouch() > kRested && sg_player.viewIfLoaded.window) {
        sg_connectWarmed = YES;
        SGRConnectWarming = YES;
        [self press:@"Components.ConnectButtonOutputSwitcher"];
        __weak SGRLucidStage *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SGRConnectWarming = NO;
            [weakSelf spotifyCame];
        });
        return;
    }
    if (!_holding && !_ways[kOut].on) [self matchSpotify];
}

static UIView *tabNamed(NSString *end) {
    for (UIView *item in sg_items) if (item.window && [item.accessibilityIdentifier hasSuffix:end]) return item;
    return nil;
}

// Under the opening: each page is asked for, given a moment to build, and Home is shown again before it lifts.
- (void)lookAhead:(NSUInteger)step since:(CFTimeInterval)began {
    static NSArray<NSString *> *pages;
    if (!pages) pages = @[@"Library", @"Search", @"Home"];
    CFTimeInterval wait = 0.1;
    UIView *home = tabNamed(@"Home");
    BOOL atHome = home && [SGSelectedTabItemID(home) isEqualToString:home.accessibilityIdentifier];
    if (!SGRLucidCovered) {   // lifted by a tap: no page changes in sight, but the way back to Home
        if (step > 0 && step < pages.count && !atHome) SGRTapTabItem(home);
        if (step) sg_ahead = SGRLucidAheadDone;
        return;
    }
    if (step == 0) {
        if (CACurrentMediaTime() - began > 4) return;
        // only from Home as it starts, with nothing opened by a link
        if (atHome && tabNamed(@"Library") && tabNamed(@"Search") && self.window && !self.hidden && !self.out) {
            sg_ahead = SGRLucidAheadBusy;
            step = 1;
        }
    }
    if (step > 0 && step <= pages.count) {
        SGRLucidReady = step;   // the page before this one has had its moment
        SGRTapTabItem(tabNamed(pages[step - 1]));
        SGTrace(@"opening", @"ahead: %@ at %.2f s", pages[step - 1], CACurrentMediaTime() - began);
        wait = step < pages.count ? 0.4 : 0.1;
        step++;
    } else if (step == pages.count + 1) {
        [self warmPlayer];
        step++;
    } else if (step > pages.count + 1 && (!sg_warming || sg_playerCame || playerThere())) {
        SGTrace(@"opening", @"ahead: all there at %.2f s", CACurrentMediaTime() - began);
        SGRLucidReady = 4;
        sg_ahead = SGRLucidAheadDone;
        return;
    }
    __weak SGRLucidStage *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf lookAhead:step since:began]; });
}

- (void)warmPlayer {
    static BOOL done;
    static NSUInteger tries;
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"sgr.lucid.nowarm"]) return;   // to measure without it
    if (done || playerThere() || self.out || _holding || _cards[kNow].hidden || !_cards[kNow].track || !self.window) return;
    __block UIScrollView *busy = nil;
    for (UIView *v = self.superview; v && !busy; v = nil) SGForEachView(v, ^(UIView *each) { if (!busy && [each isKindOfClass:UIScrollView.class] && (((UIScrollView *)each).tracking || ((UIScrollView *)each).decelerating)) busy = (UIScrollView *)each; });
    // It stops the app for up to a quarter of a second at a time: not while a finger is about, only once it has rested.
    if (busy || SGRSinceTouch() < kRested) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self warmPlayer]; });
        return;
    }
    done = YES;
    sg_warming = YES;
    CFTimeInterval began = CACurrentMediaTime();
    [self callPlayer];
    SGTrace(@"lucid", @"Spotify's player built ahead, %.0f ms", (CACurrentMediaTime() - began) * 1000);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        sg_warming = NO;
        if (sg_connectWarmed || ++tries > 4) return;
        done = NO;                       // a finger came between the two: the Connect sheet when it next rests
        [self warmPlayer];
    });
}

- (void)callPlayer {
    UIView *chrome = self.superview, *bar = nil;
    for (NSString *name in @[@"now-playing-bar-content", @"SPTNowPlayingBar"]) if (!bar) bar = SGRFindByIdentifier(chrome, name, NULL);
    for (UIView *v = bar; v && v != chrome; v = v.superview) if (SGRFireTapRecognizers(v)) return;
    SGLog(@"lucid: no tap on Spotify's bar to open its player with (%@)", bar.class);
}

@end

BOOL SGRLucidTakesTransition(id transition, id<UIViewControllerContextTransitioning> context) {
    SGRLucidStage *stage = sg_stage;
    if (!SGRLucidTheme() || !stage.window || stage.hidden) return NO;
    UIView *container = context.containerView;
    UIViewController *to = [context viewControllerForKey:UITransitionContextToViewControllerKey];
    BOOL comes = to.isBeingPresented;
    container.alpha = 0;                         // and so out of touch's way as well
    container.userInteractionEnabled = NO;
    Ivar ivar = class_getInstanceVariable(object_getClass(transition), "transitionDuration");
    double *lasts = ivar ? (double *)((uint8_t *)(__bridge void *)transition + ivar_getOffset(ivar)) : NULL;
    if (lasts && *lasts > 0.05 && *lasts < 2) *lasts = 0.01;
    if (sg_warming) return YES;   // built ahead, out of sight: the card stays where it is
    // asked for elsewhere (a link, the lock screen, Go to album): the card goes the same way
    dispatch_async(dispatch_get_main_queue(), ^{ [stage sendOut:comes animated:YES]; });
    return YES;
}

#pragma mark - in Spotify

// Over the pages and under the bar's own place: the chrome's children are the pages, two notices and the bar.
static void place(UIView *holder) {
    UIView *chrome = holder.superview;
    if (!chrome || chrome.bounds.size.height < 400) return;
    SGRLucidStage *stage = sg_stage;
    BOOL fits = chrome.bounds.size.width < 500 && chrome.bounds.size.height > chrome.bounds.size.width;
    if (!fits) {
        stage.hidden = YES;
        holder.alpha = 1;
        return;
    }
    if (!stage) {
        static char kStageKey;
        stage = [[SGRLucidStage alloc] initWithFrame:chrome.bounds];
        stage.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(chrome, &kStageKey, stage, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        sg_stage = stage;
        SGLog(@"lucid: the stage is in %@ %@", chrome.class, NSStringFromCGRect(chrome.bounds));
        __weak SGRLucidStage *weakStage = stage;
        if (SGRLucidCovered) [stage lookAhead:0 since:CACurrentMediaTime()];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakStage warmPlayer]; });
    }
    stage.hidden = NO;
    if (stage.superview != chrome) [chrome insertSubview:stage aboveSubview:holder];
    else if ([chrome.subviews indexOfObjectIdenticalTo:stage] < [chrome.subviews indexOfObjectIdenticalTo:holder]) [chrome insertSubview:stage aboveSubview:holder];
    if (!CGRectEqualToRect(stage.frame, chrome.bounds)) stage.frame = chrome.bounds;
    if (holder.alpha != 0) holder.alpha = 0;
}

%hook _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *holder = ((UIViewController *)self).viewIfLoaded;
    while (holder && ![NSStringFromClass(holder.class) containsString:@"TouchPassthroughView"]) holder = holder.superview;
    if (holder) dispatch_async(dispatch_get_main_queue(), ^{ place(holder); });
}
%end

// The holder is the view of Spotify's CompactNowPlayingViewController, whose presentReducedUIWithAnimation:completion: and
// dismissReducedUIWithAnimation:completion: write its alpha back to 1 with no layout after them (`probe bar=show`,
// 2026-12-27): Spotify's bar then stood under Lucid's until something laid it out. While the stage is up it stays at 0.
%hook _TtC22NowPlaying_BarPageImplP33_CCC0D2EEA6D4725EECD8965E8C38C86D20TouchPassthroughView
- (void)setAlpha:(CGFloat)alpha {
    SGRLucidStage *stage = sg_stage;
    %orig(stage && !stage.hidden ? 0 : alpha);
}
%end

%hook _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (void)viewDidLayoutSubviews {
    %orig;
    sg_player = (UIViewController *)self;
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    sg_player = (UIViewController *)self;
    dispatch_async(dispatch_get_main_queue(), ^{
        [sg_stage showMarks];
        [sg_stage spotifyCame];
    });
}
%end

static void keepItem(UIView *item) {
    if (!sg_items) sg_items = [NSHashTable weakObjectsHashTable];
    [sg_items addObject:item];
    UIView *bar = item;
    while (bar && ![bar.accessibilityIdentifier isEqualToString:@"elements-tabs-view-identifier"]) bar = bar.superview;
    for (UIView *part in bar.subviews) if (part.alpha != 0.02) part.alpha = 0.02;   // out of sight, and still touched
    SGRLucidStage *stage = sg_stage;
    if (stage) dispatch_async(dispatch_get_main_queue(), ^{ [stage refreshTabs]; });
}

%hook _TtC23NavigationUI_TabBarImpl21TabBarItemElementView
- (void)layoutSubviews {
    %orig;
    keepItem((UIView *)self);
}
%end

%hook _TtC25CreateMenu_TabBarItemImpl24CreateMenuTabBarItemView
- (void)layoutSubviews {
    %orig;
    keepItem((UIView *)self);
}
%end

%hook _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl
- (void)viewDidLayoutSubviews {
    %orig;
    [sg_stage refreshTabs];
}
- (void)addChildViewController:(UIViewController *)child {
    %orig;
    // the page names its tab only once it has its own page in it
    for (NSNumber *wait in @[@0, @0.15, @0.5, @1]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [sg_stage refreshTabs]; });
}
%end

static CGFloat ownBar(void) { return sg_stage.barHeight; }

%ctor {
    if (!SGRLucidTheme()) return;
    %init;
    SGOwnBarHeight = ownBar;
    SGRequireClasses(@[
        @"_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController",
        @"_TtC22NowPlaying_BarPageImplP33_CCC0D2EEA6D4725EECD8965E8C38C86D20TouchPassthroughView",
        @"_TtC19NowPlaying_ViewImpl24NowPlayingViewController",
        @"_TtC23NavigationUI_TabBarImpl21TabBarItemElementView",
        @"_TtC25CreateMenu_TabBarItemImpl24CreateMenuTabBarItemView",
    ]);
}
