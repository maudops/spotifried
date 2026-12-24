// The live preview at the top of a theme's page, and the themes in miniature (Themes.h).
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Lucid/LucidPreview.h"
#import "Themes.h"

#pragma mark - the preview

// Amp '97's display with the choices on it, moving as if a song played.
@interface SGTAmpPreview : UIView
@end

@implementation SGTAmpPreview {
    SGTTheme *_theme;
    NSTimer *_timer;
    float _level[18], _cap[18];
    double _started;
}
- (instancetype)initWithTheme:(SGTTheme *)theme {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 300, 74)])) return nil;
    _theme = theme;
    _started = CACurrentMediaTime();
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    for (int i = 0; i < 18; i++) _level[i] = _cap[i] = 0.3f + 0.05f * ((i * 7) % 10);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(setNeedsDisplay) name:SGTOptionChanged object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_timer invalidate];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_timer invalidate];
    _timer = nil;
    if (!self.window || UIAccessibilityIsReduceMotionEnabled()) return;
    __weak SGTAmpPreview *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:1.0 / 20 repeats:YES block:^(NSTimer *timer) {
        SGTAmpPreview *preview = weakSelf;
        if (preview) [preview move];
        else [timer invalidate];
    }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}
- (void)move {
    for (int i = 0; i < 18; i++) {
        float target = arc4random_uniform(1000) / 1000.0f * (1 - i / 36.0f);
        _level[i] += (target - _level[i]) * 0.35f;
        _cap[i] = MAX(_level[i], _cap[i] - 0.025f);
    }
    [self setNeedsDisplay];
}
- (NSInteger)value:(NSString *)name {
    for (SGTGroup *group in _theme.groups) for (SGTOption *option in group.options) if ([option.name isEqualToString:name]) return SGTValue(_theme, option);
    return 1;
}
- (void)drawRect:(CGRect)dirty {
    CGRect r = self.bounds;
    SGTColours c = SGTColoursOf(_theme);
    UIColor *ink = SGTColour(c.ink, 1), *amber = SGTColour(c.accent, 1);
    SGTDisplay(r);
    const long length = 184;
    long at = (108 + (long)(CACurrentMediaTime() - _started)) % length;
    BOOL left = [self value:@"clock"] == 1;
    long shown = left ? length - at : at;
    CGFloat meterWidth = MIN(176, r.size.width - 160);
    SGTDraw([NSString stringWithFormat:@"%@%ld:%02ld", left ? @"-" : @"", shown / 60, shown % 60], CGRectMake(10, 6, 136, 38), SGTFont(SGTLookAmp, 30, 0), amber, NSTextAlignmentLeft);
    SGTDraw(@"YOUR SONG", CGRectMake(10, 48, 136, 18), SGTFont(SGTLookAmp, 11, 0), ink, NSTextAlignmentLeft);
    NSInteger meter = [self value:@"visualizer"];
    CGRect box = CGRectMake(r.size.width - 10 - meterWidth, 10, meterWidth, 54);
    if (meter == 1) {
        float eight[8];
        for (int i = 0; i < 8; i++) eight[i] = _level[i * 2];
        CGContextRef context = UIGraphicsGetCurrentContext();
        CGContextSaveGState(context);
        CGContextTranslateCTM(context, box.origin.x, box.origin.y);
        UIBezierPath *trace = SGComponentsScope(eight, box.size);
        trace.lineWidth = 2;
        [ink setStroke];
        [trace stroke];
        CGContextRestoreGState(context);
    } else if (meter == 0) {
        CGFloat wide = (box.size.width - 17 * 2) / 18, full = box.size.height - 6, foot = CGRectGetMaxY(box);
        BOOL peaks = [self value:@"peaks"] != 0;
        for (int i = 0; i < 18; i++) {
            CGFloat x = box.origin.x + i * (wide + 2), tall = MAX(3, _level[i] * full), from = 0;
            for (int zone = 0; zone < 3 && from < tall; zone++) {
                CGFloat to = MIN(tall, full * (zone == 0 ? 0.6 : zone == 1 ? 0.84 : 1));
                SGTFill(CGRectMake(x, foot - to, wide, to - from), zone == 0 ? ink : zone == 1 ? amber : SGTColour(0xFF3B3B, 1));
                from = to;
            }
            if (peaks) SGTFill(CGRectMake(x, foot - MAX(3, _cap[i] * full) - 4, wide, 2), [UIColor colorWithWhite:0.85 alpha:1]);
        }
    }
    if (![self value:@"scan"]) return;
    UIColor *line = [UIColor colorWithWhite:0 alpha:0.4];
    for (CGFloat y = 4; y < r.size.height - 2; y += 3) SGTFill(CGRectMake(2, y, r.size.width - 4, 1), line);
}
@end


#pragma mark - miniatures

static CGGradientRef gradientOf(UIColor *from, UIColor *to) {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(id)from.CGColor, (id)to.CGColor], NULL);
    CGColorSpaceRelease(space);
    return gradient;
}

// A stand-in for a cover: a diagonal of two colours.
static void cover(CGRect rect, CGFloat radius, uint32_t from, uint32_t to) {
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius] addClip];
    CGGradientRef gradient = gradientOf(SGTColour(from, 1), SGTColour(to, 1));
    CGContextDrawLinearGradient(context, gradient, rect.origin, CGPointMake(CGRectGetMaxX(rect), CGRectGetMaxY(rect)), 0);
    CGGradientRelease(gradient);
    CGContextRestoreGState(context);
}

static void glow(CGPoint at, CGFloat radius, uint32_t rgb) {
    CGGradientRef gradient = gradientOf(SGTColour(rgb, 0.95), SGTColour(rgb, 0));
    CGContextDrawRadialGradient(UIGraphicsGetCurrentContext(), gradient, at, 0, at, radius, 0);
    CGGradientRelease(gradient);
}

@interface SGTAppleFront : UIView
@end
@implementation SGTAppleFront
- (void)drawRect:(CGRect)dirty {
    CGRect r = self.bounds;
    cover(CGRectMake(18, 18, 114, 114), 12, 0x8A5CF0, 0x2A1650);
    CGFloat x = 146, wide = r.size.width - x - 12;
    SGTDraw(@"Your song", CGRectMake(x, 30, wide, 24), SGTFont(SGTLookApple, 19, UIFontWeightBold), UIColor.whiteColor, NSTextAlignmentLeft);
    SGTDraw(@"An artist", CGRectMake(x, 54, wide, 20), SGTFont(SGTLookApple, 15, UIFontWeightRegular), [UIColor colorWithWhite:1 alpha:0.7], NSTextAlignmentLeft);
    for (NSString *name in @[@"backward.fill", @"pause.fill", @"forward.fill"]) {
        UIImage *glyph = [[UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:22]] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        [glyph drawAtPoint:CGPointMake(x, 102 - glyph.size.height / 2)];
        x += glyph.size.width + 18;
    }
}
@end

// Apple Music's: a card with the song's colours moving behind it, as the player has them.
@interface SGTApplePreview : UIView
@end

@implementation SGTApplePreview {
    SGTTheme *_theme;
    CAGradientLayer *_colours;
}
- (instancetype)initWithTheme:(SGTTheme *)theme {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 300, 150)])) return nil;
    _theme = theme;
    self.backgroundColor = UIColor.blackColor;
    self.layer.cornerRadius = 24;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    _colours = [CAGradientLayer layer];
    _colours.type = kCAGradientLayerConic;
    _colours.startPoint = CGPointMake(0.5, 0.5);
    _colours.endPoint = CGPointMake(0.5, 0);
    _colours.colors = @[(id)SGTColour(0x6B4BC8, 1).CGColor, (id)SGTColour(0x2A1650, 1).CGColor, (id)SGTColour(0xB0568C, 1).CGColor, (id)SGTColour(0x3A2A6E, 1).CGColor, (id)SGTColour(0x6B4BC8, 1).CGColor];
    [self.layer addSublayer:_colours];
    SGTAppleFront *front = [[SGTAppleFront alloc] initWithFrame:self.bounds];
    front.opaque = NO;
    front.contentMode = UIViewContentModeRedraw;
    front.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:front];
    [self show];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(show) name:SGTOptionChanged object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = 4 * MAX(self.bounds.size.width, self.bounds.size.height);
    _colours.bounds = CGRectMake(0, 0, side, side);
    _colours.position = CGPointMake(self.bounds.size.width * 0.9, -self.bounds.size.height * 0.5);
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self show];
}
- (void)show {
    NSInteger kind = SGTChoice(_theme, @"playerBackground");   // moving, blurred, black
    _colours.hidden = kind == 2;
    [_colours removeAnimationForKey:@"turn"];
    if (kind || !self.window || UIAccessibilityIsReduceMotionEnabled()) return;
    CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    turn.byValue = @(2 * M_PI);
    turn.duration = 22;
    turn.repeatCount = HUGE_VALF;
    [_colours addAnimation:turn forKey:@"turn"];
}
@end

// Terminal's: the prompt with the choices on it.
@interface SGTTermPreview : UIView
@end

@implementation SGTTermPreview {
    SGTTheme *_theme;
    NSTimer *_timer;
    BOOL _dark;
}
- (instancetype)initWithTheme:(SGTTheme *)theme {
    if (!(self = [super initWithFrame:CGRectMake(0, 0, 300, 96)])) return nil;
    _theme = theme;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(setNeedsDisplay) name:SGTOptionChanged object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_timer invalidate];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_timer invalidate];
    _timer = nil;
    if (!self.window || UIAccessibilityIsReduceMotionEnabled()) return;
    __weak SGTTermPreview *weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.6 repeats:YES block:^(NSTimer *timer) {
        SGTTermPreview *preview = weakSelf;
        if (!preview) return;
        preview->_dark = !preview->_dark;
        [preview setNeedsDisplay];
    }];
}
- (void)drawRect:(CGRect)dirty {
    CGRect r = self.bounds;
    SGTColours c = SGTColoursOf(_theme);
    UIColor *ink = SGTColour(c.ink, 1);
    if (SGTChoice(_theme, @"glow")) {
        CGContextSaveGState(UIGraphicsGetCurrentContext());
        UIRectClip(r);
        CGGradientRef light = gradientOf(SGTColour(c.ink, 0.2), SGTColour(c.ink, 0));
        CGContextDrawRadialGradient(UIGraphicsGetCurrentContext(), light, CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)), 0, CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)), r.size.width * 0.6, 0);
        CGGradientRelease(light);
        CGContextRestoreGState(UIGraphicsGetCurrentContext());
    }
    UIFont *font = SGTFont(SGTLookTerminal, 14, UIFontWeightRegular);
    NSArray *bars = @[@"[##########------]", @"[\u2588\u2588\u2588\u2588\u2588\u2588\u2588\u2588\u2588\u2588\u2591\u2591\u2591\u2591\u2591\u2591]", @"[=========>......]"];
    BOOL shown = !_dark || !SGTChoice(_theme, @"prompt.blink");
    NSArray *lines = @[@"$ play your song", shown ? @"> your song \u2588" : @"> your song", [bars[(NSUInteger)SGTChoice(_theme, @"prompt.progress")] stringByAppendingString:@" 1:48"]];
    [lines enumerateObjectsUsingBlock:^(NSString *line, NSUInteger i, BOOL *stop) {
        SGTDraw(line, CGRectMake(12, 12 + i * 24, r.size.width - 24, 24), font, i ? ink : SGTColour(c.accent, 1), NSTextAlignmentLeft);
    }];
    if (SGTChoice(_theme, @"scan")) for (CGFloat y = 2; y < r.size.height; y += 3) SGTFill(CGRectMake(0, y, r.size.width, 1), [UIColor colorWithWhite:0 alpha:0.4]);
    [SGTColour(c.dim, 1) setStroke];
    [[UIBezierPath bezierPathWithRect:CGRectInset(r, 0.5, 0.5)] stroke];
}
@end

UIView *SGTLucidPage(void) { return SGRLucidBackdrop(); }

UIView *SGTPreview(SGTTheme *theme) {
    if (theme.look == SGTLookApple) return [[SGTApplePreview alloc] initWithTheme:theme];
    if (theme.look == SGTLookLucid) return SGRLucidPreview();
    if (theme.look == SGTLookTerminal) return [[SGTTermPreview alloc] initWithTheme:theme];
    return theme.look == SGTLookAmp ? [[SGTAmpPreview alloc] initWithTheme:theme] : nil;
}

@interface SGTMini : UIView
@property (nonatomic, strong) SGTTheme *theme;
@end

@implementation SGTMini
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.layer.cornerRadius = 14;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;
    self.opaque = NO;
    self.userInteractionEnabled = NO;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(setNeedsDisplay) name:SGTOptionChanged object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)drawRect:(CGRect)dirty {
    SGTLook look = self.theme.look;
    SGTColours c = SGTColoursOf(self.theme);
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    UIColor *ink = SGTColour(c.ink, 1), *accent = SGTColour(c.accent, 1), *white = UIColor.whiteColor;
    SGTFill(self.bounds, SGTColour(c.page, 1));
    if (look == SGTLookAmp) {
        CGRect window = CGRectMake(6, 6, W - 12, H - 12);
        SGTFill(window, SGTColour(c.panel, 1));
        SGTBevel(window, NO);
        SGTDisplay(CGRectMake(10, 11, W - 20, 40));
        SGTDraw(@"2:42", CGRectMake(14, 13, 40, 18), SGTFont(look, 13, 0), accent, NSTextAlignmentLeft);
        for (int i = 0; i < 9; i++) {
            CGFloat tall = 7 + (i * 37) % 19;
            SGTFill(CGRectMake(W - 54 + i * 4.5, 47 - tall, 3.5, tall), ink);
        }
        cover(CGRectMake((W - 58) / 2, 56, 58, 58), 0, 0x8F1D1D, 0x1A0A0A);
        for (int i = 0; i < 5; i++) {
            CGRect key = CGRectMake(10 + i * 17, H - 28, 16, 17);
            SGTFill(key, SGTColour(c.key, 1));
            SGTBevel(key, NO);
        }
    } else if (look == SGTLookTerminal) {
        NSArray *lines = @[@"~/home", @"$ ls recent", @"├ mixes", @"├ liked songs", @"├ houdini", @"└ summer", @"$ ls mixes", @"├ mix 2", @"└ mix 5"];
        [lines enumerateObjectsUsingBlock:^(NSString *line, NSUInteger i, BOOL *stop) {
            BOOL entry = [line hasPrefix:@"├"] || [line hasPrefix:@"└"];
            SGTDraw(line, CGRectMake(8, 9 + i * 12, W - 14, 12), SGTFont(look, 8, UIFontWeightRegular), entry ? ink : accent, NSTextAlignmentLeft);
        }];
        [SGTColour(c.dim, 1) setStroke];
        [[UIBezierPath bezierPathWithRect:CGRectMake(6.5, H - 23.5, W - 13, 16)] stroke];
        SGTDraw(@"> song ###--", CGRectMake(10, H - 23, W - 20, 15), SGTFont(look, 8, UIFontWeightRegular), ink, NSTextAlignmentLeft);
    } else if (look == SGTLookApple) {
        SGTDraw(@"Home", CGRectMake(8, 9, 80, 16), SGTFont(look, 13, UIFontWeightHeavy), white, NSTextAlignmentLeft);
        cover(CGRectMake(8, 32, 60, 72), 6, 0xC78B5A, 0x3A2018);
        cover(CGRectMake(73, 32, 60, 72), 6, 0x8A5CF0, 0x2A1650);
        UIColor *glass = SGTColour(0x3A3A40, 1);
        SGTRoundFill(CGRectMake(6, H - 38, W - 12, 14), 7, glass);
        SGTRoundFill(CGRectMake(6, H - 21, W - 30, 15), 7.5, glass);
        SGTRoundFill(CGRectMake(W - 21, H - 21, 15, 15), 7.5, glass);
        SGTRoundFill(CGRectMake(11, H - 17, 14, 7), 3.5, accent);
    } else if (look == SGTLookLucid) {
        // a song's card out of its pocket: the cover, its light under it, the name and the keys
        SGTFill(self.bounds, SGTColour(0x0B1626, 1));
        CGRect card = CGRectMake(8, 10, W - 16, H - 18);
        SGTRoundFill(CGRectMake(14, 7, W - 28, 20), 8, [UIColor colorWithWhite:1 alpha:0.1]);
        CGContextRef context = UIGraphicsGetCurrentContext();
        CGContextSaveGState(context);
        UIBezierPath *edge = [UIBezierPath bezierPathWithRoundedRect:card cornerRadius:11];
        [edge addClip];
        SGTFill(card, SGTColour(0x1B3A5C, 1));
        glow(CGPointMake(W * 0.35, 40), 62, 0x8FC3E8);
        glow(CGPointMake(W * 0.8, 62), 46, 0x4A7FB5);
        CGContextRestoreGState(context);
        [[UIColor colorWithWhite:1 alpha:0.3] setStroke];
        [edge stroke];
        SGTRoundFill(CGRectMake(16, 92, 44, 6), 3, white);
        SGTRoundFill(CGRectMake(16, 102, 28, 4), 2, [UIColor colorWithWhite:1 alpha:0.55]);
        SGTRoundFill(CGRectMake(16, 114, W - 32, 2), 1, [UIColor colorWithWhite:1 alpha:0.25]);
        SGTRoundFill(CGRectMake(16, 114, (W - 32) * 0.4, 2), 1, white);
        for (int i = -1; i < 2; i++) SGTRoundFill(CGRectMake(W / 2 + i * 22 - (i ? 3 : 4.5), 126 - (i ? 3 : 4.5), i ? 6 : 9, i ? 6 : 9), i ? 3 : 4.5, white);
    } else if (look == SGTLookPod) {
        // the player itself: its face, the little screen with a list and the blue bar, the wheel (SGTColour: past the swap)
        BOOL black = SGTChoice(self.theme, @"look") == 1;
        SGTFill(self.bounds, SGTColour(black ? 0x1C1C1E : 0xE9E9EB, 1));
        CGRect screen = CGRectMake(8, 8, W - 16, 66);
        SGTRoundFill(screen, 4, SGTColour(0xFFFFFF, 1));
        SGTFill(CGRectMake(screen.origin.x, screen.origin.y, screen.size.width, 11), SGTColour(0xE3E6EA, 1));
        UIFont *small = [UIFont fontWithName:@"HelveticaNeue-Bold" size:6.5] ?: [UIFont boldSystemFontOfSize:6.5];
        NSArray *names = @[@"Playlists", @"Artists", @"Songs", @"Search"];
        for (int i = 0; i < 4; i++) {
            CGRect row = CGRectMake(screen.origin.x, screen.origin.y + 12 + i * 13, screen.size.width, 13);
            if (i == 1) SGTFill(row, accent);
            SGTDraw(names[i], CGRectInset(row, 5, 0), small, SGTColour(i == 1 ? 0xFFFFFF : 0x000000, 1), NSTextAlignmentLeft);
        }
        CGFloat d = 62, cy = 82 + (H - 82) / 2;
        SGTRoundFill(CGRectMake((W - d) / 2, cy - d / 2, d, d), d / 2, SGTColour(black ? 0x2C2C2E : 0xFFFFFF, 1));
        SGTRoundFill(CGRectMake((W - 22) / 2, cy - 11, 22, 22), 11, SGTColour(black ? 0x1C1C1E : 0xE9E9EB, 1));
    } else {
        SGTDraw(@"Good evening", CGRectMake(7, 8, 90, 13), SGTFont(look, 9, UIFontWeightBold), white, NSTextAlignmentLeft);
        for (int i = 0; i < 6; i++) SGTRoundFill(CGRectMake(7 + i % 2 * 46, 28 + i / 2 * 20, 43, 17), 3, SGTColour(0x2A2A2A, 1));
        cover(CGRectMake(7, 92, 43, 40), 3, 0xC78B5A, 0x3A2018);
        cover(CGRectMake(53, 92, 43, 40), 3, 0x3D91F4, 0x12304F);
        SGTRoundFill(CGRectMake(7, H - 12, 26, 6), 3, accent);
    }
}
@end

UIView *SGTMiniature(SGTTheme *theme) {
    SGTMini *mini = [[SGTMini alloc] initWithFrame:CGRectMake(0, 0, 104, 150)];
    mini.theme = theme;
    return mini;
}
