// Player redesign: the player as a late 90s desktop player's window, for a theme that sets PlayerDeck { background-color }
// (Amp '97). Built to the concept the owner approved on 2026-12-10 (themes-next/winamp/mockup/player.html, 390x844): a title
// bar between two keys, a panel with an LCD (the time, an analyser, the gliding title), the cover between two level
// meters, the line being sung on a second LCD, a seek groove with a steel thumb, and two rows of keys.
//
// It is one opaque view of the mod's over everything in SPTNowPlayingView (out/map/40-player.tree:1732), so nothing of
// Spotify's is moved or hidden: its controls stay laid out underneath, and a key fires the one it stands for. Play, skip
// and seek go to the player itself, as the landscape lyrics' do (PlayerLandscape.x). Only songs get it: a podcast or an
// ad has other controls, and shows the redesign's usual player.
#import "Redesigned/Kit/SGRCoverMotion.h"
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRCovers.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Lyrics/SGRKaraokeView.h"
#import "Settings/SGMarquee.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Player.h"
#import "PlayerDeck.h"
#import "Redesigned/Lyrics/LyricsDeck.h"
#import "SGRSpectrum.h"
#import "SGRSpectrumTap.h"
#import "Redesigned/Kit/SGRTerm.h"

BOOL SGRDeckTheme(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGStyleLaunchColor(@"PlayerDeck", @"background-color") != nil; });
    return on;
}

// The theme's inks, read once: the meters ask for them thirty times a second.
static UIColor *sg_lime, *sg_amber, *sg_dim, *sg_red;

static void readInks(void) {
    if (sg_lime) return;
    sg_lime = SGStyleLaunchColor(@"PlayerDeckText", @"color") ?: UIColor.greenColor;
    sg_amber = SGStyleLaunchColor(@"PlayerDeckDetail", @"color") ?: UIColor.orangeColor;
    sg_dim = SGStyleLaunchColor(@"PlayerDeckDim", @"color") ?: sg_lime;
    sg_red = [UIColor colorWithRed:1 green:0x3B / 255.0 blue:0x3B / 255.0 alpha:1];
}

#pragma mark - the glyphs

// The concept's glyphs on its 24x24 grid: "M x y" moves, "L x y" draws to, "Z" closes, "O x y r" is a circle.
static UIImage *glyph(NSString *path, CGFloat side, CGFloat stroke) {
    CGFloat s = side / 24;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        UIBezierPath *p = [UIBezierPath bezierPath];
        NSScanner *scan = [NSScanner scannerWithString:path];
        while (!scan.atEnd) {
            unichar op = [path characterAtIndex:scan.scanLocation];
            scan.scanLocation++;
            double x = 0, y = 0, r = 0;
            if (op == 'Z') { [p closePath]; continue; }
            if (![scan scanDouble:&x] || ![scan scanDouble:&y]) break;
            if (op == 'M') [p moveToPoint:CGPointMake(x * s, y * s)];
            else if (op == 'L') [p addLineToPoint:CGPointMake(x * s, y * s)];
            else if ([scan scanDouble:&r]) {
                [p moveToPoint:CGPointMake((x + r) * s, y * s)];
                [p addArcWithCenter:CGPointMake(x * s, y * s) radius:r * s startAngle:0 endAngle:2 * M_PI clockwise:YES];
            }
        }
        p.usesEvenOddFillRule = YES;
        [UIColor.blackColor set];
        if (stroke > 0) {
            p.lineWidth = stroke * s;
            p.lineCapStyle = kCGLineCapSquare;
            [p stroke];
        } else [p fill];
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static NSString *const kShuffle = @"M2 6L6 6L16 18L21 18M18 15L21 18L18 21M2 18L6 18L9 14M13 9L16 6L21 6M18 3L21 6L18 9";
static NSString *const kRepeat = @"M3 11L3 6L20 6M17 3L20 6L17 9M21 13L21 18L4 18M7 21L4 18L7 15";
static NSString *const kRepeatOne = @"M3 11L3 6L20 6M17 3L20 6L17 9M21 13L21 18L4 18M7 21L4 18L7 15M12 10L12 14";
static NSString *const kPrevious = @"M3 4L6 4L6 20L3 20ZM21 4L21 20L7 12Z";
static NSString *const kNext = @"M18 4L21 4L21 20L18 20ZM3 4L3 20L17 12Z";
static NSString *const kDown = @"M4 9L12 16L20 9";
static NSString *const kMore = @"O4 12 2O12 12 2O20 12 2";
static NSString *const kAdded = @"M4 12L10 18L20 6";
static NSString *const kAdd = @"M12 4L12 20M4 12L20 12";
static NSString *const kQueue = @"M3 4L21 4L21 9L3 9ZM3 14L21 14M3 20L21 20";
static NSString *const kWords = @"M3 3L21 3L21 17L11 17L7 21L7 17L3 17ZM8 8L16 8M8 12L13 12";

#pragma mark - the parts

static UIFont *pixels(CGFloat size) {
    return SGStyleLaunchFont(@"PlayerDeckText", [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium]);
}

static UILabel *label(UIView *parent, NSString *identifier, UIColor *color, CGFloat size) {
    UILabel *label = [UILabel new];
    label.font = pixels(size);
    label.textColor = color;
    label.accessibilityIdentifier = identifier;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:label];
    return label;
}

static void say(UILabel *label, NSString *text) {
    text = SGStyleLaunchTransform(@"PlayerDeckText", text ?: @"");
    if (![label.text ?: @"" isEqualToString:text]) label.text = text;
}

static UIView *part(UIView *parent, NSString *identifier) {
    UIView *view = [UIView new];
    view.accessibilityIdentifier = identifier;
    [parent addSubview:view];
    return view;
}

NSString *const SGRDeckGlyphPlay = @"M6 3L6 21L21 12Z", *const SGRDeckGlyphPause = @"M5 3L10 3L10 21L5 21ZM14 3L19 3L19 21L14 21Z",
         *const SGRDeckGlyphDevice = @"M10 18L3 18L3 4L12 4M14 3L21 3L21 21L14 21ZO17.5 14 2";

UIView *SGRDeckPart(UIView *parent, NSString *identifier) { return part(parent, identifier); }
UIImage *SGRDeckGlyph(NSString *path, CGFloat side, CGFloat stroke) { return glyph(path, side, stroke); }
void SGRDeckSay(UILabel *name, NSString *text) { say(name, text); }

UIColor *SGRDeckInk(NSString *identifier) {
    readInks();
    return [identifier hasSuffix:@"Detail"] ? sg_amber : [identifier hasSuffix:@"Dim"] ? sg_dim : sg_lime;
}

UILabel *SGRDeckLabel(UIView *parent, NSString *identifier, CGFloat size) {
    return label(parent, identifier, SGRDeckInk(identifier), size);
}

void SGRDeckScan(UIView *display) {
    static char kScanKey;
    static UIImage *lines;
    UIImageView *scan = objc_getAssociatedObject(display, &kScanKey);
    BOOL on = SGThemeFlag(@"scan", YES);
    if (!scan && !on) return;
    if (!scan) {
        if (!lines) lines = [[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 3)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [[UIColor colorWithWhite:0 alpha:0.4] setFill];
            [context fillRect:CGRectMake(0, 2, 4, 1)];
        }] resizableImageWithCapInsets:UIEdgeInsetsZero resizingMode:UIImageResizingModeTile];
        scan = [[UIImageView alloc] initWithImage:lines];
        objc_setAssociatedObject(display, &kScanKey, scan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [display addSubview:scan];
    }
    scan.hidden = !on;
    CGRect frame = CGRectInset(display.bounds, 2, 2);
    if (!CGRectEqualToRect(scan.frame, frame)) scan.frame = frame;
}

NSString *SGRDeckSong(NSString **artist) {
    SPTPlayerTrack *track = SGPlayerState().track;
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    NSDictionary *edit = track ? SGTrackEditFor(SGURIString(track.URI), metadata[@"album_uri"]) : nil;
    if (artist) *artist = [edit[@"artist"] length] ? edit[@"artist"] : track.artistName;
    return [edit[@"title"] length] ? edit[@"title"] : track.trackTitle;
}

// A steel key: a glyph, a name beside it (the device's) and a light in its corner (shuffle, repeat).
@interface SGRDeckKey : UIControl
@property (nonatomic, readonly) UIImageView *glyphView;
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation SGRDeckKey {
    UIView *_light;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = @"SGR.Deck.Key";
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _glyphView = [UIImageView new];
    _glyphView.contentMode = UIViewContentModeCenter;
    [self addSubview:_glyphView];
    [self addTarget:self action:@selector(sgr_tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)sgr_tapped {
    if (self.onTap) self.onTap();
}
- (BOOL)accessibilityActivate {
    [self sgr_tapped];
    return YES;
}
- (void)setImage:(UIImage *)image color:(UIColor *)color {
    if (_glyphView.image != image) _glyphView.image = image;
    if (![_glyphView.tintColor isEqual:color]) _glyphView.tintColor = color;
    [self setNeedsLayout];
}
- (void)setLit:(BOOL)lit {
    if (!_light) {
        _light = [UIView new];
        _light.userInteractionEnabled = NO;
        [self addSubview:_light];
    }
    _light.backgroundColor = lit ? sg_lime : [sg_lime colorWithAlphaComponent:0.16];
    _light.layer.shadowColor = sg_lime.CGColor;
    _light.layer.shadowOffset = CGSizeZero;
    _light.layer.shadowRadius = 3;
    _light.layer.shadowOpacity = lit ? 1 : 0;
    self.accessibilityValue = lit ? @"On" : @"Off";
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size, image = _glyphView.image.size;
    CGFloat text = _name ? MIN(ceil([_name sizeThatFits:size].width), size.width - image.width - 7 - 16) : 0;
    CGFloat x = round((size.width - image.width - (text > 0 ? text + 7 : 0)) / 2);
    _glyphView.frame = CGRectMake(x, round((size.height - image.height) / 2), image.width, image.height);
    _name.frame = CGRectMake(x + image.width + 7, 0, MAX(0, text), size.height);
    _light.frame = CGRectMake(8, 8, 6, 6);
}
@end

// The analyser on the LCD, or one of the two ladders beside the cover.
@interface SGRDeckGauge : UIView {
@public
    float level[20], cap[20];
}
@property (nonatomic) BOOL ladder;
@property (nonatomic) BOOL scope, bare;   // a trace in place of the bars; bars without their falling peaks
@end

@implementation SGRDeckGauge
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.userInteractionEnabled = NO;
    self.contentMode = UIViewContentModeRedraw;
    return self;
}
- (void)drawRect:(CGRect)rect {
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGSize size = self.bounds.size;
    if (self.ladder) {
        const int rungs = 26;
        CGFloat tall = (size.height - 2 * (rungs - 1)) / rungs;
        UIColor *off = [sg_lime colorWithAlphaComponent:0.16];
        for (int i = 0; i < rungs; i++) {
            UIColor *color = i >= level[0] * rungs ? off : i > 22 ? sg_red : i > 17 ? sg_amber : sg_lime;
            CGContextSetFillColorWithColor(context, color.CGColor);
            CGContextFillRect(context, CGRectMake(0, size.height - (i + 1) * tall - i * 2, size.width, tall));
        }
        return;
    }
    if (self.scope) {
        float eight[8];
        for (int i = 0; i < 8; i++) eight[i] = MAX(level[i * 20 / 8], level[i * 20 / 8 + 1]);
        UIBezierPath *trace = SGComponentsScope(eight, size);
        trace.lineWidth = 2;
        [sg_lime setStroke];
        [trace stroke];
        return;
    }
    const int bars = 20;
    CGFloat wide = (size.width - 2 * (bars - 1)) / bars, full = size.height - 6;
    for (int i = 0; i < bars; i++) {
        CGFloat x = i * (wide + 2), tall = MAX(3, level[i] * full), from = 0;
        // lime to 60 % of the scale, amber to 84 %, red over it
        for (int zone = 0; zone < 3 && from < tall; zone++) {
            CGFloat to = MIN(tall, full * (zone == 0 ? 0.6 : zone == 1 ? 0.84 : 1));
            CGContextSetFillColorWithColor(context, (zone == 0 ? sg_lime : zone == 1 ? sg_amber : sg_red).CGColor);
            CGContextFillRect(context, CGRectMake(x, size.height - to, wide, to - from));
            from = to;
        }
        if (self.bare) continue;
        CGContextSetFillColorWithColor(context, [UIColor colorWithWhite:0.85 alpha:1].CGColor);
        CGContextFillRect(context, CGRectMake(x, size.height - MAX(3, cap[i] * full) - 4, wide, 2));
    }
}
@end

// The seek bar: a groove, the part played, and a thumb that follows the finger. It seeks as the finger lifts.
@implementation SGRDeckSeek {
    UIView *_groove, *_fill, *_thumb;
    CGFloat _grip;   // from the thumb's middle to the finger
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _groove = part(self, @"SGR.Deck.LCD");
    _fill = [UIView new];
    _fill.backgroundColor = sg_amber;
    [self addSubview:_fill];
    _thumb = part(self, @"SGR.Deck.Key");
    for (int i = 0; i < 4; i++) {
        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(10 + i * 4, 8, 1, 12)];
        line.backgroundColor = [UIColor colorWithWhite:0.18 alpha:1];
        [_thumb addSubview:line];
    }
    for (UIView *view in self.subviews) view.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Track position";
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    return self;
}
- (CGFloat)travel {
    return MAX(1, self.bounds.size.width - 32);
}
- (void)setShare:(CGFloat)share {
    share = isfinite(share) ? MIN(1, MAX(0, share)) : 0;
    if (fabs(share - _share) * [self travel] < 0.25) return;
    _share = share;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat middle = round(self.bounds.size.height / 2), x = round(_share * [self travel]);
    _groove.frame = CGRectMake(0, middle - 6, self.bounds.size.width, 12);
    _fill.frame = CGRectMake(2, middle - 4, x, 8);
    _thumb.frame = CGRectMake(x, middle - 14, 32, 28);
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    CGFloat x = [touch locationInView:self].x, at = CGRectGetMidX(_thumb.frame);
    _grip = fabs(x - at) < 26 ? x - at : 0;
    SGRPlayerScrubBegan(self);
    return [self continueTrackingWithTouch:touch withEvent:event];
}
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    self.share = ([touch locationInView:self].x - _grip - 16) / [self travel];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    return YES;
}
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    SGRPlayerScrubEnded();
    if (self.onSeek) self.onSeek(_share);
}
- (void)cancelTrackingWithEvent:(UIEvent *)event {
    SGRPlayerScrubEnded();
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) SGRPlayerScrubEnded();
}
// The player's swipe down to close must not take a scrub (UIKit asks the touched view).
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    return ![recognizer isKindOfClass:UIPanGestureRecognizer.class];
}
- (void)accessibilityIncrement {
    if (self.onSeek) self.onSeek(MIN(1, _share + 0.05));
}
- (void)accessibilityDecrement {
    if (self.onSeek) self.onSeek(MAX(0, _share - 0.05));
}
@end

#pragma mark - Spotify's controls, fired

// A key's tap handed to Spotify's control as a finger's: both events a finger ends with, in one send, so each handler
// runs once. The ⋯ also carries the mod's own listeners, which alone do not open anything, so without a handler of
// Spotify's the control is asked through accessibility.
static UIControl *handledControl(UIView *source) {
    __block UIControl *found = nil;
    UIControlEvents tap = UIControlEventTouchUpInside | UIControlEventPrimaryActionTriggered;
    SGForEachView(source, ^(UIView *view) {
        if (found || ![view isKindOfClass:UIControl.class]) return;
        [(UIControl *)view enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
            if ((events & tap) && (action || (target && ![NSStringFromClass([target class]) hasPrefix:@"SG"]))) { found = (UIControl *)view; *stop = YES; }
        }];
    });
    return found;
}

void SGRDeckPress(UIView *root, NSString *identifier) {
    UIView *source = SGRFindByIdentifier(root, identifier, NULL);
    __block UIControl *control = source ? handledControl(source) : nil;
    // the player's Connect button is an EncoreButton without a handler (trace 2026-12-11): the same control elsewhere in the
    // window (the now playing bar's, a UIButton with one) takes the tap instead
    if (!control && root.window) SGForEachView(root.window, ^(UIView *view) {
        if (!control && [view.accessibilityIdentifier isEqualToString:identifier] && view != source) control = handledControl(view);
    });
    BOOL handled = control != nil;
    if (!control && source) SGForEachView(source, ^(UIView *view) { if (!control && [view isKindOfClass:UIControl.class]) control = (UIControl *)view; });
    SGTrace(@"deck", @"press %@: %@, %@", identifier, control || source ? NSStringFromClass((control ?: source).class) : @"not found", handled ? @"fired" : @"accessibility");
    [control sendActionsForControlEvents:UIControlEventTouchUpInside | UIControlEventPrimaryActionTriggered];
    if (!handled) [(control ?: source) accessibilityActivate];
}

static id<SPTPlayer> player(void) {
    id player = SGKaraokePlayer();
    return [player respondsToSelector:@selector(pause:)] ? player : nil;
}

NSString *SGRDeckClock(NSInteger ms) {
    long s = MAX(0, ms / 1000);
    return s >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", s / 3600, s / 60 % 60, s % 60] : [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

#pragma mark - the deck

static __weak SGRPlayerDeck *sg_deck;

@implementation SGRPlayerDeck {
    SGRDeckKey *_close, *_more, *_shuffle, *_previous, *_play, *_next, *_repeat, *_words, *_device, *_add, *_queue;
    SGRDeckBar *_bar;
    UIView *_window, *_display, *_stage, *_frame, *_lines, *_full, *_wellL, *_wellR;
    UILabel *_time, *_left, *_artist, *_before, *_now, *_after;
    SGMarqueeLabel *_title;
    UIImageView *_picture;
    SGRDeckGauge *_analyser, *_ladderL, *_ladderR;
    SGRDeckLyricsView *_lyrics;   // the karaoke window (Lyrics/LyricsDeck.m)
    NSDictionary<NSString *, UIImage *> *_glyphs;
    NSTimer *_timer;
    NSUInteger _ticks;
    BOOL _listening, _askedPlaying, _still;
    CFTimeInterval _askedUntil, _seekUntil, _lastSound;
    NSInteger _seekTarget, _shownMs;
    float _peak;
    uint64_t _generation;
    NSString *_shownLine, *_track;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    __weak SGRPlayerDeck *weakSelf = self;
    self.accessibilityIdentifier = @"SGR.Deck";
    self.accessibilityViewIsModal = YES;
    self.backgroundColor = SGStyleLaunchColor(@"PlayerDeck", @"background-color");
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.clipsToBounds = YES;
    _peak = -60;
    _analyser = [SGRDeckGauge new];   // it keeps the levels, whoever draws them
    [self build];
    _seek.onSeek = ^(CGFloat share) { [weakSelf seekTo:share]; };
    [_seek addTarget:self action:@selector(scrubbed) forControlEvents:UIControlEventValueChanged];

    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(asked:) name:SGPlayerAskedNotification object:nil];
    [center addObserver:self selector:@selector(refresh) name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(refresh) name:AVAudioSessionRouteChangeNotification object:nil];
    [center addObserver:self selector:@selector(updateTimer) name:UIApplicationDidBecomeActiveNotification object:nil];
    [center addObserver:self selector:@selector(updateTimer) name:UIApplicationDidEnterBackgroundNotification object:nil];
    return self;
}

// Amp '97's window; Terminal's is PlayerTerm.m.
- (void)build {
    _glyphs = @{@"shuffle": glyph(kShuffle, 24, 2), @"repeat": glyph(kRepeat, 24, 2), @"repeat1": glyph(kRepeatOne, 24, 2),
                @"play": glyph(SGRDeckGlyphPlay, 30, 0), @"pause": glyph(SGRDeckGlyphPause, 30, 0), @"added": glyph(kAdded, 20, 3), @"add": glyph(kAdd, 20, 3)};
    UIColor *white = UIColor.whiteColor, *on = sg_lime;

    _close = [self keyNamed:@"Close" image:glyph(kDown, 24, 3) color:white tap:^(SGRPlayerDeck *deck) { SGRDeckPress(deck.superview, @"now-playing-minimize-button"); }];
    _more = [self keyNamed:@"More" image:glyph(kMore, 24, 0) color:white tap:^(SGRPlayerDeck *deck) {
        // the player's ⋯ menu (PlayerMenu.x) and not Spotify's song menu: it takes over a menu opened from the player
        SGRPlayerMenuComesFrom(deck->_more);
        SGRDeckPress(deck.superview, @"Context menu");
    }];
    _bar = [SGRDeckBar new];
    SGForEachView(_bar, ^(UIView *view) { if ([view isKindOfClass:UILabel.class]) view.accessibilityIdentifier = @"SGR.Deck.Name"; });
    [self addSubview:_bar];

    _window = part(self, @"SGR.Deck.Window");
    _display = part(_window, @"SGR.Deck.LCD");
    [_display addSubview:_analyser];
    _time = label(_display, @"SGR.Deck.Detail", sg_amber, 40);
    _time.adjustsFontSizeToFitWidth = YES;
    _left = label(_display, @"SGR.Deck.Dim", sg_dim, 11);
    _title = [SGMarqueeLabel new];
    _title.font = pixels(17);
    _title.textColor = sg_lime;
    SGForEachView(_title, ^(UIView *view) { if ([view isKindOfClass:UILabel.class]) view.accessibilityIdentifier = @"SGR.Deck.Text"; });
    [_display addSubview:_title];
    _artist = label(_display, @"SGR.Deck.Detail", sg_amber, 12);

    _stage = [UIView new];   // the cover between its ladders
    [_window addSubview:_stage];
    _wellL = part(_stage, @"SGR.Deck.LCD");
    _wellR = part(_stage, @"SGR.Deck.LCD");
    _ladderL = [SGRDeckGauge new];
    _ladderR = [SGRDeckGauge new];
    _ladderL.ladder = _ladderR.ladder = YES;
    [_wellL addSubview:_ladderL];
    [_wellR addSubview:_ladderR];
    _frame = part(_stage, @"SGR.Deck.Frame");
    _cover = _picture = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.isAccessibilityElement = YES;
    _cover.accessibilityLabel = @"Cover art";
    // the moving artwork over the cover while the background style is Animated (Kit/SGRCoverMotion.h)
    SGRCoverMotionView *motion = [[SGRCoverMotionView alloc] initWithFrame:_cover.bounds];
    motion.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_cover addSubview:motion];
    [_stage addSubview:_cover];
    for (NSNumber *direction in @[@(UISwipeGestureRecognizerDirectionLeft), @(UISwipeGestureRecognizerDirectionRight)]) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
        swipe.direction = direction.unsignedIntegerValue;
        [_stage addGestureRecognizer:swipe];
    }

    _lines = part(self, @"SGR.Deck.LCD");
    _before = label(_lines, @"SGR.Deck.Dim", sg_dim, 12);
    _before.alpha = 0.6;
    _now = label(_lines, @"SGR.Deck.Text", sg_lime, 15);
    _after = label(_lines, @"SGR.Deck.Dim", sg_dim, 12);
    for (UILabel *line in @[_now, _after, _before]) {
        line.adjustsFontSizeToFitWidth = YES;
        line.minimumScaleFactor = 0.7;
    }
    [_lines addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(linesTapped)]];

    _seek = [SGRDeckSeek new];
    [self addSubview:_seek];

    _shuffle = [self keyNamed:@"Shuffle" image:_glyphs[@"shuffle"] color:white tap:^(SGRPlayerDeck *deck) { [deck pressState:@"Components.UI.ShuffleButton"]; }];
    _previous = [self keyNamed:@"Previous track" image:glyph(kPrevious, 26, 0) color:on tap:^(SGRPlayerDeck *deck) { [deck skip:NO]; }];
    _play = [self keyNamed:@"Play" image:_glyphs[@"play"] color:on tap:^(SGRPlayerDeck *deck) { [deck togglePlay]; }];
    _next = [self keyNamed:@"Next track" image:glyph(kNext, 26, 0) color:on tap:^(SGRPlayerDeck *deck) { [deck skip:YES]; }];
    _repeat = [self keyNamed:@"Repeat" image:_glyphs[@"repeat"] color:white tap:^(SGRPlayerDeck *deck) { [deck pressState:@"Nowplaying-RepeatButton"]; }];
    _words = [self keyNamed:@"Lyrics" image:glyph(kWords, 20, 2) color:on tap:^(SGRPlayerDeck *deck) { SGRPlayerToggleLyrics(); }];
    _device = [self keyNamed:@"Devices" image:glyph(SGRDeckGlyphDevice, 20, 2) color:on tap:^(SGRPlayerDeck *deck) { SGRDeckPress(deck.superview, @"Components.ConnectButtonOutputSwitcher"); }];
    _device.name = label(_device, @"SGR.Deck.Text", on, 11);
    _add = [self keyNamed:@"Add to playlist" image:_glyphs[@"add"] color:on tap:^(SGRPlayerDeck *deck) { [deck pressState:@"Components.UI.AddToButton"]; }];
    _queue = [self keyNamed:@"Queue" image:glyph(kQueue, 20, 2) color:white tap:^(SGRPlayerDeck *deck) { SGRDeckPress(deck.superview, @"QueueButtonNowPlaying"); }];
}

- (void)dealloc {
    [_timer invalidate];
    if (_listening) SGRSpectrumListen(NO);
}

- (SGRDeckKey *)keyNamed:(NSString *)name image:(UIImage *)image color:(UIColor *)color tap:(void (^)(SGRPlayerDeck *deck))tap {
    SGRDeckKey *key = [SGRDeckKey new];
    key.accessibilityLabel = name;
    [key setImage:image color:color];
    __weak SGRPlayerDeck *weakSelf = self;
    key.onTap = ^{
        SGRPlayerDeck *deck = weakSelf;
        if (deck) tap(deck);
    };
    [self addSubview:key];
    return key;
}

#pragma mark layout

- (void)layoutSubviews {
    [super layoutSubviews];
    UIEdgeInsets safe = self.window ? self.window.safeAreaInsets : UIEdgeInsetsMake(47, 0, 34, 0);
    CGFloat W = self.bounds.size.width, wide = W - 16;
    CGFloat top = MAX(20, safe.top), keys = self.bounds.size.height - (safe.bottom > 0 ? safe.bottom + 15 : 12) - 44, transport = keys - 66;

    _close.frame = CGRectMake(8, top, 44, 44);
    _more.frame = CGRectMake(W - 52, top, 44, 44);
    _bar.frame = CGRectMake(56, top, W - 112, 44);

    // what the owner chose on the theme's page; the player is laid out afresh each time it opens
    NSInteger meter = SGThemeChoice(@"visualizer", 0);
    _analyser.scope = meter == 1;
    _analyser.bare = !SGThemeFlag(@"peaks", YES);
    _analyser.hidden = meter == 2;
    _title.held = !SGThemeFlag(@"glide", YES);
    BOOL sung = SGThemeFlag(@"player.lyrics", YES), ladders = SGThemeFlag(@"player.meters", YES), framed = SGThemeFlag(@"player.frame", YES);

    CGFloat linesTop = transport - 124, windowTop = top + 52;
    CGFloat windowBottom = _wordsOpen || !sung ? transport - 48 : linesTop - 8;
    _window.frame = CGRectMake(8, windowTop, wide, windowBottom - windowTop);
    CGFloat inner = wide - 16;
    _display.frame = CGRectMake(8, 8, inner, 116);
    _time.frame = CGRectMake(10, 2, 136, 48);
    _left.frame = CGRectMake(12, 49, 134, 15);
    _analyser.frame = CGRectMake(150, 8, inner - 160, 54);
    _title.frame = CGRectMake(10, 66, inner - 20, 24);
    _artist.frame = CGRectMake(10, 92, inner - 20, 17);

    CGRect block = CGRectMake(0, 132, wide, MAX(0, _window.bounds.size.height - 140));
    _stage.frame = block;
    _wellL.frame = CGRectMake(8, 0, 21, block.size.height);
    _wellR.frame = CGRectMake(wide - 29, 0, 21, block.size.height);
    _ladderL.frame = _ladderR.frame = CGRectInset(_wellL.bounds, 4, 4);
    CGFloat side = floor(MAX(0, MIN(block.size.height - (framed ? 14 : 0), wide - (ladders ? 74 : framed ? 24 : 16))));
    _wellL.hidden = _wellR.hidden = !ladders;
    _frame.hidden = !framed;
    _cover.frame = CGRectMake(round((wide - side) / 2), round((block.size.height - side) / 2), side, side);
    _frame.frame = CGRectInset(_cover.frame, -4, -4);
    _full.frame = CGRectMake(8, 132, inner, block.size.height);
    _stage.hidden = _wordsOpen;
    _lines.hidden = _wordsOpen || !sung;
    _full.hidden = !_wordsOpen;

    _lines.frame = CGRectMake(8, linesTop, wide, 76);
    _before.frame = CGRectMake(10, 6, wide - 20, 18);
    _now.frame = CGRectMake(10, 26, wide - 20, 22);
    _after.frame = CGRectMake(10, 51, wide - 20, 18);

    SGRDeckScan(_display);
    SGRDeckScan(_lines);

    _seek.frame = CGRectMake(8, transport - 44, wide, 36);

    CGFloat unit = (wide - 16) / 358, x = 8;
    NSArray<SGRDeckKey *> *row = @[_shuffle, _previous, _play, _next, _repeat];
    const CGFloat share[] = {62, 72, 90, 72, 62};
    for (NSUInteger i = 0; i < row.count; i++) {
        CGFloat width = i + 1 == row.count ? W - 8 - x : round(share[i] * unit);
        row[i].frame = CGRectMake(x, transport, width, 58);
        x += width + 4;
    }
    CGFloat small = _shuffle.bounds.size.width;
    _words.frame = CGRectMake(8, keys, small, 44);
    _queue.frame = CGRectMake(W - 8 - small, keys, small, 44);
    _add.frame = CGRectMake(CGRectGetMinX(_queue.frame) - 4 - small, keys, small, 44);
    _device.frame = CGRectMake(CGRectGetMaxX(_words.frame) + 4, keys, CGRectGetMinX(_add.frame) - CGRectGetMaxX(_words.frame) - 8, 44);
    SGTrace(@"deck", @"laid out %@, top %.0f, window %@, cover %@", NSStringFromCGSize(self.bounds.size), top, NSStringFromCGRect(_window.frame), NSStringFromCGRect(_cover.frame));
}

- (void)setWordsOpen:(BOOL)open {
    if (_wordsOpen == open) return;
    _wordsOpen = open;
    if (open && !_lyrics) {
        _full = [self wordsHost];
        // a view of its own around the lines: they fade whatever stands next to them, the LCD's edge included
        UIView *room = [[UIView alloc] initWithFrame:CGRectInset(CGRectMake(0, 0, 300, 300), 2, 2)];
        _full.frame = CGRectMake(0, 0, 300, 300);
        room.clipsToBounds = YES;
        room.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_full addSubview:room];
        _lyrics = [[SGRDeckLyricsView alloc] initWithFrame:room.bounds];
        _lyrics.autoresizingMask = room.autoresizingMask;
        [room addSubview:_lyrics];
    }
    [self setNeedsLayout];
    [self layoutIfNeeded];
    [self refresh];
}

- (UIView *)wordsHost {
    return part(_window, @"SGR.Deck.LCD");
}

#pragma mark what plays

- (BOOL)playing {
    if (CACurrentMediaTime() < _askedUntil) return _askedPlaying;
    SPTPlayerState *state = SGPlayerState();
    return state.isPlaying && !state.isPaused;
}

- (void)askedPlaying:(BOOL)playing {
    _askedPlaying = playing;
    _askedUntil = CACurrentMediaTime() + 2.5;
    [self showPlaying];
}

- (void)asked:(NSNotification *)note {
    [self askedPlaying:![note.object boolValue]];
}

- (void)showPlaying {
    BOOL playing = [self playing];
    [_play setImage:_glyphs[playing ? @"pause" : @"play"] color:sg_lime];
    _play.accessibilityLabel = playing ? @"Pause" : @"Play";
}

- (void)togglePlay {
    BOOL pause = [self playing];
    [self askedPlaying:!pause];
    if (pause) [player() pause:nil];
    else [player() resume:nil];
}

- (void)skip:(BOOL)next {
    SGPlayFeedback(SGFeedbackSkip);
    if (next) [player() skipToNextTrackWithOptions:nil];
    else [player() skipToPreviousTrackWithOptions:nil];
}

- (void)swiped:(UISwipeGestureRecognizer *)swipe {
    [self skip:swipe.direction == UISwipeGestureRecognizerDirectionLeft];
}

- (void)linesTapped {
    SGRPlayerToggleLyrics();
}

// A control whose state shows on its key: looked at again once Spotify has answered.
- (void)pressState:(NSString *)identifier {
    SGRDeckPress(self.superview, identifier);
    for (NSNumber *wait in @[@0.1, @0.5, @1.5]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self refresh]; });
    }
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *track = SGURIString(state.track.URI);
    if (track && ![track isEqualToString:_track]) {
        _track = track;
        _seekUntil = 0;
        // The name and the saved mark are Spotify's views', which follow a moment later.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self refresh]; });
    }
    SGRPlayerDeckUpdate();
    [self refresh];
}

- (void)refresh {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
        return;
    }
    if (!self.window) return;
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *track = state.track;
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    NSDictionary *edit = track ? SGTrackEditFor(SGURIString(track.URI), metadata[@"album_uri"]) : nil;
    NSString *title = [edit[@"title"] length] ? edit[@"title"] : track.trackTitle, *artist = edit[@"artist"];
    if (!artist.length) {
        NSMutableArray *names = [NSMutableArray array];
        for (int i = 0; i < 8; i++) {
            NSString *name = metadata[i ? [NSString stringWithFormat:@"artist_name:%d", i] : @"artist_name"];
            if ([name isKindOfClass:NSString.class] && name.length) [names addObject:name];
        }
        artist = names.count ? [names componentsJoinedByString:@", "] : track.artistName;
    }
    NSString *album = metadata[@"album_title"];
    [self showTitle:title artist:artist album:[album isKindOfClass:NSString.class] ? album : nil];
    [self showArt:SGRCoversModeNow() == SGRCoversNone ? nil : SGRNowPlayingArtwork(NULL, NULL)];

    // where the song plays from: the name is the one Spotify's header shows
    __block NSString *from = nil;
    UIView *header = SGRFindByIdentifier(self.superview, @"now-playing-navigation-unit-title-label", NULL);
    if (header) SGForEachView(header, ^(UIView *view) {
        if (!from.length && [view isKindOfClass:UILabel.class] && !view.hidden) from = ((UILabel *)view).text;
    });
    NSString *context = SGURIString(state.contextURI) ?: @"", *of = nil;
    for (NSString *kind in @[@"playlist", @"album", @"artist"]) {
        if (from.length && [context containsString:[NSString stringWithFormat:@":%@:", kind]]) of = kind;
    }
    [self showFrom:from kind:of];

    [self showPlaying];
    SPTPlayerOptions *options = state.options;
    BOOL shuffling = options.shufflingContext, one = options.repeatingTrack, repeating = one || options.repeatingContext;
    // ponytail: Spotify says whether the song is saved only in its button's spoken name, which starts with "Added" in
    // English; another language shows the plus always.
    NSString *saved = SGRFindByIdentifier(self.superview, @"Components.UI.AddToButton", NULL).accessibilityLabel;
    [self showShuffle:shuffling repeat:repeating one:one saved:saved device:[self deviceName] words:SGRPlayerLyricsAvailable() || _wordsOpen];
    _shownLine = nil;
    [self showLine];
    [self updateTimer];
}

- (void)showTitle:(NSString *)title artist:(NSString *)artist album:(NSString *)album {
    NSString *shown = SGStyleLaunchTransform(@"PlayerDeckText", title ?: @"");
    if (![_title.text ?: @"" isEqualToString:shown]) _title.text = shown;
    say(_artist, artist);
}

- (void)showArt:(UIImage *)art {
    if (_picture.image != art) _picture.image = art;
}

- (void)showFrom:(NSString *)from kind:(NSString *)kind {
    if (kind) from = [NSString stringWithFormat:@"%@: %@", kind, from];
    from = (from.length ? from : @"Spotifried").localizedUppercaseString;
    if (![_bar.name isEqualToString:from]) _bar.name = from;
}

- (void)showShuffle:(BOOL)shuffling repeat:(BOOL)repeating one:(BOOL)one saved:(NSString *)saved device:(NSString *)device words:(BOOL)words {
    [_shuffle setImage:_glyphs[@"shuffle"] color:shuffling ? sg_lime : UIColor.whiteColor];
    [_shuffle setLit:shuffling];
    [_repeat setImage:_glyphs[one ? @"repeat1" : @"repeat"] color:repeating ? sg_lime : UIColor.whiteColor];
    [_repeat setLit:repeating];
    [_add setImage:_glyphs[[saved hasPrefix:@"Added"] ? @"added" : @"add"] color:sg_lime];
    if (saved.length) _add.accessibilityLabel = saved;
    say(_device.name, device);
    [_device setNeedsLayout];
    _words.enabled = words;
    _words.glyphView.alpha = words ? 1 : 0.35;
    _words.accessibilityValue = _wordsOpen ? @"On" : @"Off";
}

// Spotify's name for a remote device, else what the phone plays through.
- (NSString *)deviceName {
    __block NSString *name = nil;
    UIView *connect = SGRFindByIdentifier(self.superview, @"Components.ConnectButtonOutputSwitcher", NULL);
    if (connect) SGForEachView(connect, ^(UIView *view) {
        if (!name.length && [view isKindOfClass:UILabel.class]) name = ((UILabel *)view).text;
    });
    if (name.length) return name;
    AVAudioSessionPortDescription *port = AVAudioSession.sharedInstance.currentRoute.outputs.firstObject;
    return !port || [port.portType isEqualToString:AVAudioSessionPortBuiltInSpeaker] ? @"This phone" : port.portName;
}

#pragma mark the line being sung

- (void)showLine {
    if (_wordsOpen) return;
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    NSString *before = @"", *now, *after = @"";
    NSInteger at = -1;
    if (!lines.count) now = track && SGKaraokeLooking(track) ? @"Looking for lyrics" : @"No lyrics for this song";
    else if (SGKaraokeLinesTiming(lines) == SGKaraokeTimingNone) now = @"Tap to read the lyrics";
    else {
        at = SGKaraokeLeadLine(lines, _shownMs + SGKaraokeDelayMs());
        NSString *(^text)(NSInteger) = ^NSString *(NSInteger i) {
            return i >= 0 && i < (NSInteger)lines.count ? SGKaraokeLineText(lines[(NSUInteger)i]) ?: @"" : @"";
        };
        before = text(at - 1);
        now = text(at);
        after = text(at + 1);
        if (!now.length) now = @"...";
    }
    NSString *key = [NSString stringWithFormat:@"%@|%ld|%@", track, (long)at, now];
    if ([key isEqualToString:_shownLine]) return;
    _shownLine = key;
    [self showBefore:before now:now after:after line:at of:lines];
}

- (void)showBefore:(NSString *)before now:(NSString *)now after:(NSString *)after line:(NSInteger)at of:(NSArray<SGKaraokeLine *> *)lines {
    say(_before, before);
    say(_now, [@"> " stringByAppendingString:now]);
    say(_after, after);
}

#pragma mark the clock and the meters

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self setNeedsLayout];
    if (self.window) [self refresh];
    [self updateTimer];
}

// Runs while the player is on screen. A timer, not a display link: one capped under 120 Hz drags the player's own
// transitions down to it (AGENTS.md).
- (void)updateTimer {
    BOOL run = self.window && UIApplication.sharedApplication.applicationState != UIApplicationStateBackground;
    if (run == (_timer != nil)) return;
    [_timer invalidate];
    _timer = nil;
    if (!run) {
        [self listen:NO];
        return;
    }
    __weak SGRPlayerDeck *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *timer) {
        SGRPlayerDeck *deck = weakSelf;
        if (deck) [deck tick];
        else [timer invalidate];
    }];
    _timer.tolerance = 0.005;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)listen:(BOOL)on {
    if (on == _listening) return;
    _listening = on;
    SGRSpectrumListen(on);
}

- (void)tick {
    UIView *host = self.superview;
    if (host.subviews.lastObject != self) [host bringSubviewToFront:self];   // Spotify and the footer add views later
    BOOL playing = [self playing];
    [self listen:playing && !SGRReduceMotion()];
    [self moveMeters:playing];
    if (_ticks++ % 3) return;
    if (_ticks % 30 == 1) [self showPlaying];   // once a held answer to a tap runs out
    if (!_seek.tracking) [self showClock:playing];
    [self showLine];
}

- (void)showClock:(BOOL)playing {
    double length = SGPlayerState().duration * 1000;
    NSInteger ms = SGKaraokePositionMs();
    CFTimeInterval now = CACurrentMediaTime();
    if (now < _seekUntil) {
        if (labs(ms - _seekTarget) > 1500) ms = _seekTarget;
        else _seekUntil = 0;
    } else if (!playing && now < _askedUntil) ms = _shownMs;   // paused at the touch; Spotify's clock runs on a moment
    if (length > 0) ms = MIN(ms, (NSInteger)length);
    [self showMs:MAX(0, ms) of:length];
    _seek.share = length > 0 ? _shownMs / length : 0;
}

- (void)showMs:(NSInteger)ms of:(double)length {
    _shownMs = ms;
    _seek.accessibilityValue = SGRDeckClock(ms);
    [self drawMs:ms of:length];
}

- (void)drawMs:(NSInteger)ms of:(double)length {
    NSString *played = SGRDeckClock(ms), *left = length > 0 ? [@"-" stringByAppendingString:SGRDeckClock((NSInteger)length - ms / 1000 * 1000)] : nil;
    BOOL countsDown = left && SGThemeChoice(@"clock", 0) == 1;
    say(_time, countsDown ? left : played);
    say(_left, countsDown ? [played stringByAppendingString:@" played"] : left ? [left stringByAppendingString:@" left"] : @"");
}

- (void)scrubbed {
    double length = SGPlayerState().duration * 1000;
    [self showMs:(NSInteger)(_seek.share * length) of:length];
}

- (void)seekTo:(CGFloat)share {
    double length = SGPlayerState().duration * 1000;
    if (length <= 0) return;
    _seekTarget = (NSInteger)(share * length);
    _seekUntil = CACurrentMediaTime() + 2;
    SGKaraokeSeek(_seekTarget);
}

// Each band against the loudest of late, so a quiet song moves as much as a loud one, up fast and down slow, as the now
// playing bar's meter does (Core/Style/SGComponents.m).
- (void)moveMeters:(BOOL)playing {
    if (!playing && _still) return;
    float bands[SGRSpectrumBands];
    uint64_t generation = SGRSpectrumRead(bands);
    CFTimeInterval now = CACurrentMediaTime();
    if (generation != _generation) {
        _generation = generation;
        _lastSound = now;
    }
    BOOL silent = !_listening || now - _lastSound > 0.3;
    float loudest = -100, most = 0, left = 0, right = 0;
    for (int i = 0; i < SGRSpectrumBands; i++) loudest = MAX(loudest, bands[i]);
    _peak = MAX(MAX(loudest, _peak - 6 / 30.0f), -60);
    for (int i = 0; i < 20; i++) {
        int from = i * SGRSpectrumBands / 20, to = MAX(from + 1, (i + 1) * SGRSpectrumBands / 20);
        float loud = -100;
        for (int b = from; b < to; b++) loud = MAX(loud, bands[b]);
        float target = silent ? 0 : MAX(0, MIN(1, (loud - (_peak - 36)) / 36));
        _analyser->level[i] += (target - _analyser->level[i]) * (target > _analyser->level[i] ? 0.55f : 0.18f);
        _analyser->cap[i] = MAX(_analyser->level[i], _analyser->cap[i] - 0.45f / 30);
        most = MAX(most, _analyser->cap[i]);
        if (i < 8) left += _analyser->level[i] / 8;
        if (i >= 3 && i < 11) right += _analyser->level[i] / 8;
    }
    _still = !playing && most < 0.01;
    [self showLevels:_analyser->level left:left * 1.15f right:right * 1.15f];
}

- (void)showLevels:(const float *)level left:(float)left right:(float)right {
    _ladderL->level[0] = left;
    _ladderR->level[0] = right;
    [_analyser setNeedsDisplay];
    if (_wordsOpen) return;
    [_ladderL setNeedsDisplay];
    [_ladderR setNeedsDisplay];
}

@end

#pragma mark - on the player

static char kDeckKey;
static __weak UIView *sg_host;

SGRPlayerDeckPlace SGRPlayerDeckNow(void) {
    SGRPlayerDeck *deck = sg_deck;
    UIView *host = deck.superview;
    if (!host) return (SGRPlayerDeckPlace){NO, CGRectNull, nil};
    return (SGRPlayerDeckPlace){YES, [deck.cover convertRect:deck.cover.bounds toView:host], host};
}

void SGRPlayerDeckHideCover(BOOL hidden) {
    sg_deck.cover.alpha = hidden ? 0 : 1;
}

void SGRPlayerDeckShowWords(BOOL open) {
    sg_deck.wordsOpen = open;
}

// Puts the deck over the player for a song on a phone held upright, and takes it away for anything else.
void SGRPlayerDeckUpdate(void) {
    UIView *host = sg_host;
    if (!host) return;
    SGRPlayerDeck *deck = objc_getAssociatedObject(host, &kDeckKey);
    NSString *uri = SGURIString(SGPlayerState().track.URI);
    CGSize size = host.bounds.size;
    BOOL song = !uri || [uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:local:"];
    if (!song || size.width > 500 || size.height < 600) {
        if (!deck.superview) return;
        SGTrace(@"deck", @"away: %@, %@", song ? @"not an upright phone" : @"not a song", NSStringFromCGSize(size));
        if (deck.wordsOpen) SGRPlayerToggleLyrics();
        [deck removeFromSuperview];
        return;
    }
    if (!deck) {
        deck = [(SGRTermTheme() ? [SGRTermDeck alloc] : [SGRPlayerDeck alloc]) initWithFrame:host.bounds];
        objc_setAssociatedObject(host, &kDeckKey, deck, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"redesign player: the deck is on the player %.0fx%.0f", size.width, size.height);
    }
    sg_deck = deck;
    if (!CGRectEqualToRect(deck.frame, host.bounds)) deck.frame = host.bounds;
    if (deck.superview != host) [host addSubview:deck];
    else if (host.subviews.lastObject != deck) [host bringSubviewToFront:deck];
    [deck layoutIfNeeded];
}

%hook _TtC19NowPlaying_ViewImpl24NowPlayingViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (!host || host.bounds.size.height < 200) return;
    sg_host = host;
    SGRPlayerDeckUpdate();
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [sg_deck refresh];   // the header's name and the buttons' states are there by now
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRDeckTheme()) return;
    readInks();
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:SGKaraokeLinesDidChangeNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) { [sg_deck refresh]; }];
}
