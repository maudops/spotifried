// Each redesigned theme's opening (the Spotify theme, the native look, has its own in Native/Opening; docs/concepts/openings, approved 2026-12-13): once a launch, a window of the mod's over everything
// plays the theme's few seconds, then fades into the app. A tap skips it; Reduce Motion gets the last moment, faded; the
// theme's page has an Opening switch (the option "opening"). Drawn whole each frame from the time alone, past the light
// themes' swap of white (colours from a CGColor), with no labels for the style engine to restyle.
#import <QuartzCore/QuartzCore.h>
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Lucid/LucidOpening.h"
#import "Redesigned/Lucid/LucidStage.h"
#import "Redesigned/Pod/Pod.h"

typedef NS_ENUM(NSInteger, SGROpeningKind) { SGROpeningApple, SGROpeningAmp, SGROpeningTerminal, SGROpeningLucid, SGROpeningPod };

static UIColor *rgb(uint32_t v, CGFloat a) {
    CGFloat parts[4] = {((v >> 16) & 0xFF) / 255.0, ((v >> 8) & 0xFF) / 255.0, (v & 0xFF) / 255.0, a};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGColorRef cg = CGColorCreate(space, parts);
    UIColor *colour = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    CGColorSpaceRelease(space);
    return colour;
}

// 0 before `from`, 1 after `to`, eased between.
static CGFloat phase(CGFloat t, CGFloat from, CGFloat to) {
    CGFloat p = MAX(0, MIN(1, (t - from) / (to - from)));
    return p * p * (3 - 2 * p);
}
static CGFloat mix(CGFloat a, CGFloat b, CGFloat p) { return a + (b - a) * p; }
// overshoots a little past 1 before settling (the concept's cubic-bezier(.3,1.4,.5,1))
static CGFloat spring(CGFloat t, CGFloat from, CGFloat to) {
    CGFloat p = MAX(0, MIN(1, (t - from) / (to - from)));
    return 1 - pow(1 - p, 3) * cos(p * 4.5);
}

static void fill(CGRect r, UIColor *c) { [c setFill]; UIRectFill(r); }
static void round_(CGRect r, CGFloat radius, UIColor *c) { [c setFill]; [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:radius] fill]; }
static void glow(CGPoint middle, CGFloat radius, uint32_t colour, CGFloat alpha) {
    if (radius <= 0 || alpha <= 0) return;
    CGFloat parts[8] = {((colour >> 16) & 0xFF) / 255.0, ((colour >> 8) & 0xFF) / 255.0, (colour & 0xFF) / 255.0, alpha,
                        ((colour >> 16) & 0xFF) / 255.0, ((colour >> 8) & 0xFF) / 255.0, (colour & 0xFF) / 255.0, 0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColorComponents(space, parts, NULL, 2);
    CGContextDrawRadialGradient(UIGraphicsGetCurrentContext(), g, middle, 0, middle, radius, 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(space);
}
static void openingWrite(NSString *text, CGPoint centre, UIFont *font, UIColor *colour, CGFloat kern) {
    NSDictionary *a = @{NSFontAttributeName: font, NSForegroundColorAttributeName: colour, NSKernAttributeName: @(kern)};
    CGSize size = [text sizeWithAttributes:a];
    [text drawAtPoint:CGPointMake(centre.x - size.width / 2, centre.y - size.height / 2) withAttributes:a];
}
static uint32_t hexOf(UIColor *c, uint32_t fallback) {
    CGFloat r, g, b, a;
    if (!c || ![c getRed:&r green:&g blue:&b alpha:&a]) return fallback;
    return ((uint32_t)round(MAX(0, MIN(1, r)) * 255) << 16) | ((uint32_t)round(MAX(0, MIN(1, g)) * 255) << 8) | (uint32_t)round(MAX(0, MIN(1, b)) * 255);
}
// a pane of glass (Apple Music's): a white film, its edge and a light along its top
static void glass(CGRect r, CGFloat alpha) {
    if (alpha <= 0 || r.size.width <= 0) return;
    CGFloat radius = MIN(r.size.width, r.size.height) / 2;
    round_(r, radius, rgb(0xFFFFFF, 0.16 * alpha));
    glow(CGPointMake(CGRectGetMinX(r) + r.size.width * 0.35, CGRectGetMinY(r) + r.size.height * 0.3), MIN(r.size.width, r.size.height) * 0.6, 0xFFFFFF, 0.3 * alpha);
    [rgb(0xFFFFFF, 0.3 * alpha) setStroke];
    UIBezierPath *edge = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, 0.5, 0.5) cornerRadius:radius];
    edge.lineWidth = 1;
    [edge stroke];
}

@interface SGROpeningView : UIView
@property (nonatomic) SGROpeningKind kind;
@property (nonatomic) CGFloat t, length;
@property (nonatomic) CGRect screen;   // Pod's: the little screen, where its opening plays
@end

@implementation SGROpeningView

- (void)drawRect:(CGRect)rect {
    switch (self.kind) {
        case SGROpeningApple: [self apple]; break;
        case SGROpeningAmp: [self amp]; break;
        case SGROpeningTerminal: [self terminal]; break;
        case SGROpeningLucid: break;   // its own view (Lucid/LucidOpening.h)
        case SGROpeningPod: [self pod]; break;
    }
}

// A drop of glass falls, spreads into a pane behind the name in the accent's glow, then settles as the tab bar.
- (void)apple {
    CGFloat t = self.t, W = self.bounds.size.width, H = self.bounds.size.height;
    uint32_t accent = hexOf(SGRAccentColor(), 0xFA2D48);
    fill(self.bounds, rgb(0x000000, 1));
    CGFloat glowIn = phase(t, 1.17, 1.69), glowOut = phase(t, 1.9, 2.6);
    glow(CGPointMake(W / 2, H * 0.4), W * 0.9 * mix(0.4, 1.3, glowIn), accent, 0.35 * glowIn * (1 - glowOut));
    // the name
    CGFloat nameIn = phase(t, 1.04, 1.56), nameOut = phase(t, 2.2, 2.6);
    if (nameIn > 0 && nameOut < 1) {
        UIFont *font = [UIFont systemFontOfSize:mix(38, 42, nameIn) weight:UIFontWeightHeavy];
        CGFloat y = H * 0.37 - 100 * nameOut, alpha = nameIn * (1 - nameOut);
        NSString *name = @"Spotifried";
        CGFloat wide = [name sizeWithAttributes:@{NSFontAttributeName: font, NSKernAttributeName: @(-1)}].width;
        openingWrite(name, CGPointMake(W / 2 - 6, y), font, rgb(0xFFFFFF, alpha), -1);
        openingWrite(@".", CGPointMake(W / 2 - 6 + wide / 2 + 6, y), font, rgb(accent, alpha), 0);
    }
    // the drop: falls (0 to 0.91 s), spreads into a pane (to 1.43), waits, slides down to the tab bar (1.95 to 2.6)
    CGFloat fall = spring(t, 0, 0.91), spread = phase(t, 0.91, 1.43), settle = phase(t, 1.95, 2.6);
    CGFloat bottom = H - self.safeAreaInsets.bottom - 8;
    CGFloat w = mix(mix(50, W * 0.64, spread), W - 32 - 70, settle), h = mix(mix(50, 60, spread), 62, settle);
    CGFloat x = mix(W / 2 - w / 2, 16, settle), y = mix(mix(-80, H * 0.46, fall), bottom - h, settle);
    glass(CGRectMake(x, y, w, h), 1);
    CGFloat pop = spring(t, 2.08, 2.6);
    if (pop > 0) glass(CGRectMake(W - 16 - 62 + 31 * (1 - pop), bottom - 62 + 31 * (1 - pop), 62 * pop, 62 * pop), 1);
}

// The window flickers on, the LCD's marquee scrolls, the meters jump, the keys snap in, LOADING SKIN blinks under it.
- (void)amp {
    CGFloat t = self.t, W = self.bounds.size.width, H = self.bounds.size.height;
    SGRDeckFill(self.bounds, SGRDeckChassis);
    BOOL on = t > 0.22 && !(t > 0.28 && t < 0.34);
    CGRect win = CGRectMake(18, round(H * 0.3), W - 36, 238);
    if (t > 0.22) {
        CGContextSaveGState(UIGraphicsGetCurrentContext());
        CGContextSetAlpha(UIGraphicsGetCurrentContext(), on ? 1 : 0.25);
        SGRDeckWindow(win);
        SGRDeckCaption(CGRectMake(win.origin.x + 5, win.origin.y + 5, win.size.width - 10, 24), @"SPOTIFRIED");
        CGRect lcd = CGRectMake(win.origin.x + 12, win.origin.y + 38, win.size.width - 24, 98);
        SGRDeckLCD(lcd);
        CGContextRef c = UIGraphicsGetCurrentContext();
        CGContextSaveGState(c);
        CGContextClipToRect(c, CGRectInset(lcd, 3, 3));
        NSString *marquee = @"*** SPOTIFRIED *** AMP '97 *** 128 KBPS STEREO ***";
        CGFloat wide = SGRDeckWidth(marquee, 18, 1), go = phase(t, 0.42, 2.1);
        SGRDeckWrite(marquee, CGRectMake(mix(CGRectGetMaxX(lcd), lcd.origin.x - wide, go), lcd.origin.y + 8, wide + 10, 26), 18, 1, SGRDeckLime, NSTextAlignmentLeft);
        // the meters: sixteen bars, each jumping on its own
        CGFloat barW = (lcd.size.width - 20 - 15 * 2) / 16, baseY = CGRectGetMaxY(lcd) - 8, tall = 40;
        for (int i = 0; i < 16; i++) {
            CGFloat level = on ? 0.15 + 0.85 * fabs(sin(t * (5 + i % 5) + i * 1.7)) : 0.1;
            CGFloat high = round(tall * level / 4) * 4;
            for (CGFloat y = 0; y < high; y += 4) {
                CGFloat share = (y + 4) / tall;
                fill(CGRectMake(lcd.origin.x + 10 + i * (barW + 2), baseY - y - 3, barW, 3), rgb(share > 0.84 ? 0xFF3B3B : share > 0.6 ? 0xF7A21B : 0x3CFF4A, 1));
            }
        }
        CGContextRestoreGState(c);
        // the keys, one after another
        CGFloat keyW = (win.size.width - 24 - 4 * 8) / 5;
        for (int i = 0; i < 5; i++) if (t > 0.87 + i * 0.08) SGRDeckKeyFace(CGRectMake(win.origin.x + 12 + i * (keyW + 8), win.origin.y + 150, keyW, 64), NO);
        CGContextRestoreGState(UIGraphicsGetCurrentContext());
    }
    if (t > 0.6 && t < 2.55 && fmod(t, 0.5) < 0.36)
        SGRDeckWrite(@"LOADING SKIN...", CGRectMake(0, CGRectGetMaxY(win) + 30, W, 24), 14, 3, SGRDeckAmber, NSTextAlignmentCenter);
}

// A boot log types itself, each line with its [ OK ], then the login and the cursor, in the look's own colours.
- (void)terminal {
    CGFloat t = self.t, W = self.bounds.size.width;
    fill(self.bounds, SGRTermColor(SGRTermPaper));
    NSArray *lines = @[@"spotifried boot " SG_VERSION, @"[ OK ] mounting library", @"[ OK ] loading theme: terminal", @"[ OK ] queue restored",
                       @"[ OK ] connect: ready", @"", @"spotifried login: you", @"~ $ "];
    CGFloat size = 15, lead = 22, x = 20, y = self.safeAreaInsets.top + 30;
    for (NSUInteger i = 0; i < lines.count; i++) {
        NSString *line = lines[i];
        CGFloat start = i * 0.28, shown = phase(t, start, start + 0.25);
        if (t < start) break;
        NSUInteger count = (NSUInteger)ceil(line.length * MIN(1, (t - start) / 0.25));
        NSString *part = [line substringToIndex:MIN(line.length, count)];
        CGRect box = CGRectMake(x, y + i * lead, W - 2 * x, lead);
        if (i == 0) SGRTermWrite(part, box, size, YES, SGRTermHot, NSTextAlignmentLeft);
        else if ([part hasPrefix:@"[ OK ]"]) {
            CGFloat ok = SGRTermWrite(@"[ OK ]", box, size, YES, SGRTermBright, NSTextAlignmentLeft);
            SGRTermWrite([part substringFromIndex:6], CGRectMake(x + ok, box.origin.y, W - 2 * x - ok, lead), size, NO, SGRTermDim, NSTextAlignmentLeft);
        } else SGRTermWrite(part, box, size, NO, SGRTermBright, NSTextAlignmentLeft);
        // the cursor after the prompt, blinking
        if (i == lines.count - 1 && shown >= 1 && fmod(t, 1) < 0.5)
            fill(CGRectMake(x + SGRTermWidth(line, size, NO), box.origin.y + 3, 9, lead - 6), SGRTermColor(SGRTermHot));
    }
}

// Pink, orange and violet bloom from the middle and drift apart; the name surfaces through them.
// The player switches on: its little screen dark, a white flash, the name over a loading bar, then its menu slides in.
- (void)pod {
    CGFloat t = self.t;
    if (CGRectIsEmpty(self.screen)) return;   // only Pod's little screen: the face and its wheel are already there under it
    CGRect s = self.screen;
    CGFloat k = s.size.width / 348;
    fill(s, t < 0.48 ? rgb(0x000000, 1) : rgb(0xFFFFFF, 1));
    if (t < 0.48) return;
    CGFloat show = phase(t, 0.54, 0.78) * (1 - phase(t, 1.86, 2.04));
    UIFont *big = SGRPodFont(40 * k, YES);
    if (show > 0) {
        openingWrite(@"Pod", CGPointMake(CGRectGetMidX(s), s.origin.y + s.size.height * 0.4), big, rgb(0x000000, show), 0);
        CGRect bar = CGRectMake(CGRectGetMidX(s) - 90 * k, s.origin.y + s.size.height * 0.4 + 44 * k, 180 * k, 12 * k);
        CGContextSetAlpha(UIGraphicsGetCurrentContext(), show);
        fill(bar, rgb(0x9AA0A6, 1));
        fill(CGRectInset(bar, 1, 1), rgb(0xE3E3E3, 1));
        CGFloat filled = phase(t, 0.72, 1.74);
        if (filled > 0) SGRPodGradient(CGRectMake(bar.origin.x + 1, bar.origin.y + 1, (bar.size.width - 2) * filled, bar.size.height - 2), rgb(0x8FC3F5, 1), rgb(0x2B7AD6, 1));
        CGContextSetAlpha(UIGraphicsGetCurrentContext(), 1);
    }
    // the main menu (Pod.x's own: Home first, the bar on it)
    CGFloat menu = phase(t, 1.98, 2.28);
    if (menu <= 0) return;
    CGFloat shift = 40 * k * (1 - menu), rowH = 36 * k;
    CGContextSetAlpha(UIGraphicsGetCurrentContext(), menu);
    NSArray *rows = @[@"Home", @"Search", @"Your Library", @"Create", @"Settings", @"Now Playing"];
    UIFont *bold = SGRPodFont(15 * k, YES);
    for (NSUInteger i = 0; i < rows.count; i++) {
        CGRect row = CGRectMake(s.origin.x + shift, s.origin.y + i * rowH, s.size.width, rowH);
        if (i == 0) SGRPodGradient(row, SGRPodHighlight(YES), SGRPodHighlight(NO));
        fill(CGRectMake(row.origin.x, CGRectGetMaxY(row) - 1, row.size.width, 1), i == 0 ? SGRPodHighlight(NO) : rgb(0xD9D9D9, 1));
        SGRPodWrite(rows[i], CGRectMake(row.origin.x + 12 * k, row.origin.y + (rowH - 1 - bold.lineHeight) / 2, row.size.width - 40 * k, bold.lineHeight), bold, i == 0 ? rgb(0xFFFFFF, 1) : rgb(0x000000, 1), NSTextAlignmentLeft);
        SGRPodWrite(@"›", CGRectMake(row.origin.x + row.size.width - 22 * k, row.origin.y + (rowH - 1 - bold.lineHeight) / 2, 12 * k, bold.lineHeight), bold, i == 0 ? rgb(0xFFFFFF, 1) : rgb(0x000000, 1), NSTextAlignmentRight);
    }
    CGContextSetAlpha(UIGraphicsGetCurrentContext(), 1);
}
@end

@interface SGROpeningPlayer : NSObject
@end

static UIWindow *sg_window;
static SGROpeningPlayer *sg_player;

@implementation SGROpeningPlayer {
    CADisplayLink *_link;
    CFTimeInterval _start;
    SGROpeningView *_view;
    BOOL _ending;
}

- (instancetype)initWithView:(SGROpeningView *)view {
    if (!(self = [super init])) return nil;
    _view = view;
    if (UIAccessibilityIsReduceMotionEnabled()) {   // the last moment, faded
        view.t = view.length;
        [view setNeedsDisplay];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self end]; });
        return self;
    }
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];   // no rate cap: the system's own
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    return self;
}

// Lucid's plays by itself and stands until the pages behind it are there (LucidStage.x): 3 s for them to begin, 6 in all.
- (instancetype)initWithLucid:(SGRLucidOpeningView *)lucid pace:(CGFloat)pace {
    if ((self = [super init])) {
        CFTimeInterval began = CACurrentMediaTime(), stands = [lucid play] / pace;
        [self wait:lucid since:began atLeast:stands pace:pace];
    }
    return self;
}

- (void)wait:(SGRLucidOpeningView *)lucid since:(CFTimeInterval)began atLeast:(CFTimeInterval)least pace:(CGFloat)pace {
    if (_ending) return;
    CFTimeInterval so = CACurrentMediaTime() - began;
    SGRLucidAhead ahead = SGRLucidAheadNow();
    [lucid clear:SGRLucidReady];
    BOOL wide = lucid.bounds.size.width > 500;   // no stage there to make anything ready
    if (so < least || (!wide && ahead == SGRLucidAheadBusy && so < 6) || (!wide && ahead == SGRLucidAheadNot && so < 3)) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self wait:lucid since:began atLeast:least pace:pace]; });
        return;
    }
    SGTrace(@"opening", @"lifts after %.2f s, ahead %ld", so, (long)ahead);
    CFTimeInterval clears = [lucid clear:4] / pace;   // whatever was not ready in time: it goes clear
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(clears * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (self->_ending) return;
        SGRLucidCovered = NO;
        CFTimeInterval lasts = [lucid leave] / pace;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(lasts * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self end]; });
    });
}

- (void)tick:(CADisplayLink *)link {
    // Pod's: its little screen, once Pod has placed it (it may not have when the scene first activates)
    if (_view.kind == SGROpeningPod && CGRectIsEmpty(_view.screen)) {
        CGRect hole = SGRPodHoleOnScreen();   // this window covers the display, so its points are the display's
        if (CGRectIsEmpty(hole)) return;
        _view.screen = hole;
        SGTrace(@"opening", @"Pod's screen %@", NSStringFromCGRect(hole));
    }
    if (!_start) _start = link.timestamp;
#if SG_DRIVER
    _view.t = (link.timestamp - _start) / 4;   // test builds: a quarter of the speed, for the screenshots to catch it
#else
    _view.t = link.timestamp - _start;
#endif
    [_view setNeedsDisplay];
    if (_view.t >= _view.length) [self end];
}

- (void)end {
    if (_ending) return;
    _ending = YES;
    SGRLucidCovered = NO;
    [UIView animateWithDuration:0.35 animations:^{ sg_window.alpha = 0; } completion:^(BOOL done) {
        [self->_link invalidate];
        sg_window.hidden = YES;
        sg_window = nil;
        sg_player = nil;
    }];
}
@end

static void play(UIWindowScene *scene) {
    NSString *theme = SGThemeNow();
    NSDictionary<NSString *, NSNumber *> *kinds = @{@"Apple Music": @(SGROpeningApple), @"Amp '97": @(SGROpeningAmp), @"Terminal": @(SGROpeningTerminal),
                                                    @"Lucid": @(SGROpeningLucid), @"Pod": @(SGROpeningPod)};
    NSNumber *kind = theme ? kinds[theme] : nil;
    SGTrace(@"opening", @"theme %@, kind %@, on %d", theme, kind, SGThemeFlag(@"opening", YES));
    if (!kind || !SGThemeFlag(@"opening", YES)) return;
    CGFloat lengths[5] = {2.6, 2.8, 2.8, 2.8, 2.6};
    sg_window = [[UIWindow alloc] initWithWindowScene:scene];
    sg_window.windowLevel = UIWindowLevelAlert + 50;
    sg_window.backgroundColor = UIColor.clearColor;
    sg_window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    UIViewController *root = [UIViewController new];
    if (kind.integerValue == SGROpeningLucid) {
        SGRLucidOpeningView *lucid = [[SGRLucidOpeningView alloc] initWithFrame:scene.coordinateSpace.bounds];
        root.view = lucid;
        sg_window.rootViewController = root;
        sg_window.hidden = NO;
        CGFloat pace = 1;
#if SG_DRIVER
        if (getenv("SG_SLOW_OPENING")) pace = 0.25;   // for the screenshots to catch it
#endif
        lucid.layer.speed = pace;
        SGRLucidCovered = YES;
        sg_player = [[SGROpeningPlayer alloc] initWithLucid:lucid pace:pace];
        [lucid addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:sg_player action:@selector(end)]];
        return;
    }
    SGROpeningView *view = [[SGROpeningView alloc] initWithFrame:scene.coordinateSpace.bounds];
    view.kind = kind.integerValue;
    view.length = lengths[view.kind];
    view.opaque = NO;
    view.backgroundColor = UIColor.clearColor;
    view.contentMode = UIViewContentModeRedraw;
    root.view = view;
    sg_window.rootViewController = root;
    sg_window.hidden = NO;
    sg_player = [[SGROpeningPlayer alloc] initWithView:view];
    // a tap skips it
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:sg_player action:@selector(end)];
    [view addGestureRecognizer:tap];
}

%ctor {
    if (!SGRedesignedUI()) return;
    __block id observer = [NSNotificationCenter.defaultCenter addObserverForName:UISceneWillEnterForegroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (![note.object isKindOfClass:UIWindowScene.class]) return;
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        observer = nil;
        play(note.object);
    }];
}
