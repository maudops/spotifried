// The engine's own components for the now playing bar (docs/style-engine-plan.md, phase 8): MiniPlayer { -sg-component:
// eq-bars } puts a small spectrum of bars over the bar's right end, and terminal-prompt puts a prompt over its
// information ("> title - artist", a blinking cursor, and under it the song's place as [###---] 1:23/3:45). Both are Core Animation on the render server: no display link,
// nothing on the main thread while they run, and they stop while paused, under Reduce Motion and off screen. The bars
// follow playback, not the sound's levels: this build has no audio reader (Redesigned/Player/SGRSpectrum.h).
#import "SGStyle.h"
#import "Core/SGLog.h"
#import "Core/SGThemeOptions.h"
#import <objc/runtime.h>

static NSString *sg_title, *sg_artist;
static BOOL sg_playing;
static NSHashTable<UIView *> *sg_attached;

// One meter: its bars, the caps after them, and where each stands.
@interface SGEqView : UIView {
@public
    float shown[16], caps[16];
    NSUInteger count;
    BOOL alone;   // placed by its owner (SGComponentsMeter) rather than on a now playing bar
}
@property (nonatomic, copy) NSArray<CALayer *> *capLayers;
@property (nonatomic, strong) CAShapeLayer *scope;   // in place of the bars, for a theme whose owner chose the scope
@end
static NSHashTable<SGEqView *> *sg_meters;   // every meter there is

static char kEqKey, kPromptKey, kProgressKey;
static const NSUInteger kBars = 7;

#pragma mark - Real levels

// The sound's levels, from the redesign's spectrum tap (Redesigned/Player/SGRSpectrumTap.m), declared here and set
// from there (AGENTS.md: a function declared low, defined high). Without it the bars fall back to the loop.
static void (*sg_listen)(BOOL);
static uint64_t (*sg_read)(float *, int);
static int sg_bandCount;

void SGComponentsSetLevels(void (*listen)(BOOL), uint64_t (*read)(float *levels, int count), int bands) {
    sg_listen = listen;
    sg_read = read;
    sg_bandCount = MIN(bands, 32);
}

// While a song plays, the bar is on screen and the app in front, a 30 Hz link reads the bands, groups them into the
// bars (low on the left), puts them against the loudest of late (so a quiet song moves as much as a loud one), eases
// each up fast and down slow, and sets the bars' heights. Off otherwise, and the tap with it.
@interface SGEqMeter : NSObject
@property (nonatomic, strong) CADisplayLink *link;
@end

// ponytail: the tap gives the sound's bands, not its samples, so the trace is those bands as waves: it moves with the
// music and is flat in silence, but is not the true waveform. Samples from SGRSpectrumTap would make it so.
UIBezierPath *SGComponentsScope(const float levels[8], CGSize size) {
    UIBezierPath *path = [UIBezierPath bezierPath];
    double now = CACurrentMediaTime();
    for (CGFloat x = 0; x <= size.width; x += 2) {
        double y = 0, at = x / MAX(1, size.width);
        for (int i = 0; i < 8; i++) y += levels[i] * sin(at * 2 * M_PI * (1.5 + 2.3 * i) + now * (5 + 1.7 * i)) / (1 + 0.35 * i);
        y = size.height / 2 * (1 + 0.92 * tanh(y * 0.55) * sin(M_PI * at));
        if (x == 0) [path moveToPoint:CGPointMake(x, y)];
        else [path addLineToPoint:CGPointMake(x, y)];
    }
    return path;
}

static SGEqMeter *sg_meter;
static float sg_peak = -60;
static uint64_t sg_lastGeneration;
static CFTimeInterval sg_lastNew;

static BOOL appActive(void) {
    return UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
}

@implementation SGEqMeter
- (void)tick:(CADisplayLink *)link {
    float bands[32];
    uint64_t generation = sg_read(bands, sg_bandCount);
    CFTimeInterval now = CACurrentMediaTime();
    BOOL fresh = generation != sg_lastGeneration;
    if (fresh) { sg_lastGeneration = generation; sg_lastNew = now; }
    BOOL silent = now - sg_lastNew > 0.3;
    float loudest = -100;
    for (int i = 0; i < sg_bandCount; i++) loudest = MAX(loudest, bands[i]);
    sg_peak = MAX(MAX(loudest, sg_peak - 6 * (float)link.duration), -60);
    for (SGEqView *eq in sg_meters.allObjects) {
        NSArray<CALayer *> *layers = eq.layer.sublayers, *caps = eq.capLayers;
        NSUInteger n = MIN(eq->count, layers.count);
        float *sg_shown = eq->shown, *sg_caps = eq->caps;
        if (!eq.window) continue;
        if (eq.scope) {
            for (int i = 0; i < 8; i++) {
                float level = -100;
                for (int b = i * sg_bandCount / 8; b < (i + 1) * sg_bandCount / 8; b++) level = MAX(level, bands[b]);
                float target = silent ? 0 : MAX(0, MIN(1, (level - (sg_peak - 36)) / 36));
                sg_shown[i] += (target - sg_shown[i]) * 0.4f;
            }
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            eq.scope.path = SGComponentsScope(sg_shown, eq.bounds.size).CGPath;
            [CATransaction commit];
            continue;
        }
        if (!n) continue;
        CGFloat h = eq.bounds.size.height;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        for (NSUInteger i = 0; i < n && i < 16; i++) {
            // each bar takes an even share of the bands, the low ones on the left
            int from = (int)(i * sg_bandCount / n), to = MAX(from + 1, (int)((i + 1) * sg_bandCount / n));
            float level = -100;
            for (int b = from; b < to; b++) level = MAX(level, bands[b]);
            float target = silent ? 0 : MAX(0, MIN(1, (level - (sg_peak - 36)) / 36));
            float rate = target > sg_shown[i] ? 0.55f : 0.18f;
            sg_shown[i] += (target - sg_shown[i]) * rate;
            [layers[i] removeAnimationForKey:@"eq"];
            layers[i].transform = CATransform3DMakeScale(1, 0.12 + 0.88 * sg_shown[i], 1);
            // a hi-fi meter's colours, and a cap held at each bar's peak that falls slower than the bar
            layers[i].backgroundColor = (sg_shown[i] > 0.88 ? UIColor.systemRedColor : sg_shown[i] > 0.62 ? UIColor.systemOrangeColor : eq.tintColor).CGColor;
            sg_caps[i] = MAX(sg_shown[i], sg_caps[i] - 0.45f * (float)link.duration);
            if (i < caps.count) caps[i].position = CGPointMake(layers[i].position.x, MAX(0, h * (0.88 - 0.88 * sg_caps[i]) - 2));
        }
        [CATransaction commit];
    }
}
@end

static void meterOn(BOOL on) {
    if (on == (sg_meter != nil)) return;
    if (on) {
        sg_meter = [SGEqMeter new];
        sg_meter.link = [CADisplayLink displayLinkWithTarget:sg_meter selector:@selector(tick:)];
        sg_meter.link.preferredFrameRateRange = CAFrameRateRangeMake(20, 30, 30);
        [sg_meter.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        sg_listen(YES);
    } else {
        [sg_meter.link invalidate];
        sg_meter = nil;
        sg_listen(NO);
        // the next start rises from the floor, as the bars are drawn while off, not from where they stopped
        for (SGEqView *eq in sg_meters.allObjects) {
            memset(eq->shown, 0, sizeof eq->shown);
            memset(eq->caps, 0, sizeof eq->caps);
        }
        sg_peak = -60;
    }
}

static void refreshMeter(void);

static CAAnimation *bounce(NSUInteger i) {
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
    a.fromValue = @(0.25 + 0.1 * (i % 3));
    a.toValue = @(1.0 - 0.12 * (i % 4));
    a.duration = 0.22 + 0.05 * ((i * 7) % 5);
    a.autoreverses = YES;
    a.repeatCount = HUGE_VALF;
    a.timeOffset = 0.07 * i;
    a.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    return a;
}

static SGEqView *newMeter(NSUInteger bars) {
    SGEqView *eq = [SGEqView new];
    eq->count = MIN(bars, 16);
    if (!sg_meters) sg_meters = [NSHashTable weakObjectsHashTable];
    [sg_meters addObject:eq];
    eq.userInteractionEnabled = NO;
    eq.isAccessibilityElement = NO;
    for (NSUInteger i = 0; i < eq->count; i++) {
        CALayer *b = [CALayer layer];
        b.anchorPoint = CGPointMake(0.5, 1);
        [eq.layer addSublayer:b];
    }
    // the peak caps, after the bars; only the real levels move them, so without those there are none
    NSMutableArray *caps = [NSMutableArray array];
    for (NSUInteger i = 0; sg_read && SGThemeFlag(@"peaks", YES) && i < eq->count; i++) {
        CALayer *cap = [CALayer layer];
        cap.backgroundColor = [UIColor colorWithWhite:0.85 alpha:1].CGColor;
        [eq.layer addSublayer:cap];
        [caps addObject:cap];
    }
    eq.capLayers = caps;
    return eq;
}

static SGEqView *eqBars(UIView *bar) {
    SGEqView *eq = objc_getAssociatedObject(bar, &kEqKey);
    if (eq) return eq;
    eq = newMeter(kBars);
    eq.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    objc_setAssociatedObject(bar, &kEqKey, eq, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return eq;
}

static void placeBars(SGEqView *eq, UIColor *colour) {
    CGFloat w = eq.bounds.size.width, h = eq.bounds.size.height;
    NSArray<CALayer *> *bars = [eq.layer.sublayers subarrayWithRange:NSMakeRange(0, eq->count)];
    CGFloat step = w / bars.count;
    NSArray<CALayer *> *caps = eq.capLayers;
    for (NSUInteger i = 0; !sg_meter && i < caps.count; i++) {
        caps[i].bounds = CGRectMake(0, 0, step - 1.5, 1.5);
        caps[i].position = CGPointMake(step * i + step / 2, h * 0.88 - 2);
    }
    if (eq.scope && !sg_meter) eq.scope.path = SGComponentsScope((float[8]){0}, eq.bounds.size).CGPath;
    BOOL moving = sg_playing && !UIAccessibilityIsReduceMotionEnabled() && eq.window;
    if (sg_read) {
        // real levels: the meter sets the heights; here only the bars' places and colour
        for (NSUInteger i = 0; i < bars.count; i++) {
            CALayer *b = bars[i];
            b.backgroundColor = colour.CGColor;
            b.bounds = CGRectMake(0, 0, step - 1.5, h);
            b.position = CGPointMake(step * i + step / 2, h);
            [b removeAnimationForKey:@"eq"];
            if (!sg_meter) b.transform = CATransform3DMakeScale(1, 0.12, 1);
        }
        refreshMeter();
        return;
    }
    for (NSUInteger i = 0; i < bars.count; i++) {
        CALayer *b = bars[i];
        b.backgroundColor = colour.CGColor;
        b.bounds = CGRectMake(0, 0, step - 1.5, h);
        b.position = CGPointMake(step * i + step / 2, h);
        if (moving && ![b animationForKey:@"eq"]) [b addAnimation:bounce(i) forKey:@"eq"];
        if (!moving) {
            [b removeAnimationForKey:@"eq"];
            b.transform = CATransform3DMakeScale(1, 0.2 + 0.08 * (i % 3), 1);
        } else {
            b.transform = CATransform3DIdentity;
        }
    }
}

// The row Spotify's bar lays its track info and buttons out in (trees: a UIStackView, the InformationContainer first).
static UIStackView *rowIn(UIView *view) {
    if ([view isKindOfClass:UIStackView.class]) {
        UIStackView *row = (UIStackView *)view;
        if ([NSStringFromClass(row.arrangedSubviews.firstObject.class) containsString:@"InformationContainer"]) return row;
    }
    for (UIView *sub in view.subviews) {
        UIStackView *row = rowIn(sub);
        if (row) return row;
    }
    return nil;
}

// The meter has a place of its own in that row, after the track info, so the title ends (and scrolls) before it: laid
// over the bar, a long title ran under the bars (owner's screenshot, 0.95.12). Over the bar only where there is no row.
static void layoutEq(UIView *bar, SGEqView *eq, UIColor *colour) {
    static char kSlotKey;
    CGFloat w = 36, h = 18;
    UIView *slot = objc_getAssociatedObject(eq, &kSlotKey);
    UIStackView *row = slot.superview && [slot isDescendantOfView:bar] ? (UIStackView *)slot.superview : rowIn(bar);
    if (row) {
        if (!slot) {
            slot = [UIView new];
            slot.userInteractionEnabled = NO;
            [slot.widthAnchor constraintEqualToConstant:w].active = YES;
            objc_setAssociatedObject(eq, &kSlotKey, slot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (slot.superview != row) {
            [row insertArrangedSubview:slot atIndex:1];
            [row setCustomSpacing:8 afterView:row.arrangedSubviews.firstObject];
        }
        if (eq.superview != slot) {
            [slot addSubview:eq];
            eq.translatesAutoresizingMaskIntoConstraints = NO;
            [NSLayoutConstraint activateConstraints:@[[eq.widthAnchor constraintEqualToConstant:w], [eq.heightAnchor constraintEqualToConstant:h],
                                                      [eq.centerXAnchor constraintEqualToAnchor:slot.centerXAnchor], [eq.centerYAnchor constraintEqualToAnchor:slot.centerYAnchor]]];
        }
        eq.bounds = CGRectMake(0, 0, w, h);
    } else {
        if (eq.superview != bar) [bar addSubview:eq];
        eq.translatesAutoresizingMaskIntoConstraints = YES;
        eq.frame = CGRectMake(bar.bounds.size.width - w - 118, (bar.bounds.size.height - h) / 2, w, h);
    }
    eq.tintColor = colour;
    placeBars(eq, colour);
}

@implementation SGEqView
- (void)layoutSubviews {
    [super layoutSubviews];
    if (alone) placeBars(self, self.tintColor);
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!alone) return;
    [self setNeedsLayout];
    refreshMeter();
}
@end

UIView *SGComponentsMeter(UIColor *colour, NSUInteger bars) {
    NSInteger kind = SGThemeChoice(@"visualizer", 0);   // bars, scope, off
    if (kind == 2) return [UIView new];
    SGEqView *eq = newMeter(kind == 1 && sg_read ? 0 : bars);
    eq->alone = YES;
    eq.tintColor = colour;
    if (kind == 1 && sg_read) {
        eq.scope = [CAShapeLayer layer];
        eq.scope.fillColor = NULL;
        eq.scope.strokeColor = colour.CGColor;
        eq.scope.lineWidth = 2;
        [eq.layer addSublayer:eq.scope];
    }
    return eq;
}

static UILabel *prompt(UIView *bar) {
    UILabel *label = objc_getAssociatedObject(bar, &kPromptKey);
    if (label) return label;
    label = [UILabel new];
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    label.userInteractionEnabled = NO;
    label.isAccessibilityElement = NO;
    label.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    objc_setAssociatedObject(bar, &kPromptKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return label;
}

// Where the song is, under the prompt: [#######-------] 1:23/3:45, as many cells as the line has room for.
static double (*sg_clock)(double *);
static NSTimer *sg_second;

void SGComponentsSetClock(double (*position)(double *duration)) {
    sg_clock = position;
}

static NSString *minutes(double seconds) {
    long s = MAX(0, (long)seconds);
    return [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

static NSString *progressLine(CGFloat width, UIFont *font) {
    double duration = 0, position = sg_clock ? sg_clock(&duration) : 0;
    if (!(duration > 0) || !isfinite(position)) return @"";
    position = MAX(0, MIN(duration, position));
    NSString *times = [NSString stringWithFormat:@" %@/%@", minutes(position), minutes(duration)];
    CGFloat cell = [@"#" sizeWithAttributes:@{NSFontAttributeName : font}].width;
    NSInteger cells = MIN(40, (NSInteger)(width / MAX(1, cell)) - (NSInteger)times.length - 2);
    if (cells < 4) return [times substringFromIndex:1];
    NSInteger done = (NSInteger)(cells * position / duration), kind = SGThemeChoice(@"prompt.progress", 0);   // Terminal's page
    NSString *full = kind == 1 ? @"\u2588" : kind == 2 ? @"=" : @"#", *rest = kind == 1 ? @"\u2591" : kind == 2 ? @"." : @"-";
    NSString *passed = [@"" stringByPaddingToLength:done withString:full startingAtIndex:0];
    if (kind == 2 && done) passed = [[passed substringFromIndex:1] stringByAppendingString:@">"];
    return [NSString stringWithFormat:@"[%@%@]%@", passed, [@"" stringByPaddingToLength:cells - done withString:rest startingAtIndex:0], times];
}

// The line's text only, once a second while a song plays on a bar on screen.
static void tickProgress(void) {
    for (UIView *bar in sg_attached.allObjects) {
        UILabel *line = objc_getAssociatedObject(bar, &kProgressKey);
        if (line.window) line.text = progressLine(line.bounds.size.width, line.font);
    }
}

static void refreshSecond(void) {
    BOOL shown = NO;
    for (UIView *bar in sg_attached.allObjects) if (bar.window && objc_getAssociatedObject(bar, &kProgressKey)) shown = YES;
    BOOL on = shown && sg_playing;
    if (on == (sg_second != nil)) return;
    [sg_second invalidate];
    sg_second = nil;
    if (!on) return;
    sg_second = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { tickProgress(); }];
    sg_second.tolerance = 0.1;
    [NSRunLoop.mainRunLoop addTimer:sg_second forMode:NSRunLoopCommonModes];
}

static void layoutPrompt(UIView *bar, UILabel *label, UIColor *colour) {
    CGFloat width = MAX(0, bar.bounds.size.width - 140), middle = bar.bounds.size.height / 2;
    UILabel *under = objc_getAssociatedObject(bar, &kProgressKey);
    if (!under) {
        under = [UILabel new];
        under.userInteractionEnabled = NO;
        under.isAccessibilityElement = NO;
        under.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
        under.lineBreakMode = NSLineBreakByClipping;
        objc_setAssociatedObject(bar, &kProgressKey, under, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (under.superview != bar) [bar addSubview:under];
    under.textColor = [colour colorWithAlphaComponent:0.7];
    under.frame = CGRectMake(12, middle + 1, width, 18);
    under.text = progressLine(width, under.font);
    refreshSecond();
    // one line in the middle until there is a song to show the place of
    label.frame = under.text.length ? CGRectMake(12, middle - 19, width, 20) : CGRectMake(12, 0, width, bar.bounds.size.height);
    NSString *line = sg_title.length ? [NSString stringWithFormat:@"> %@ - %@", sg_title, sg_artist ?: @""] : @"> _";
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:[line stringByAppendingString:@" "] attributes:@{NSForegroundColorAttributeName : colour, NSFontAttributeName : label.font}];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"█" attributes:@{NSForegroundColorAttributeName : colour, NSFontAttributeName : label.font}]];
    label.attributedText = text;
    if (![label.layer animationForKey:@"cursor"] && !UIAccessibilityIsReduceMotionEnabled() && SGThemeFlag(@"prompt.blink", YES)) {
        // the whole line blinks softly rather than the cursor alone: one animation, nothing per character
        CABasicAnimation *blink = [CABasicAnimation animationWithKeyPath:@"opacity"];
        blink.fromValue = @1;
        blink.toValue = @0.78;
        blink.duration = 0.6;
        blink.autoreverses = YES;
        blink.repeatCount = HUGE_VALF;
        [label.layer addAnimation:blink forKey:@"cursor"];
    }
}

// The meter runs while any attached bar with bars is on screen, a song plays and the app is in front.
static void refreshMeter(void) {
    if (!sg_read) return;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSString *name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{ refreshMeter(); });
            }];
        }
    });
    BOOL shown = NO;
    for (SGEqView *eq in sg_meters.allObjects) if (eq.window) shown = YES;
    meterOn(shown && sg_playing && appActive() && !UIAccessibilityIsReduceMotionEnabled());
}

// Called by the engine as the bar is styled (SGStyle.m, apply), with the bar's text colour or nil.
void SGComponentsStyleBar(UIView *bar, UIColor *colour) {
    NSString *component = SGStyleComponent(@"MiniPlayer");
    BOOL eqOn = [component isEqualToString:@"eq-bars"], promptOn = [component isEqualToString:@"terminal-prompt"];
    if (!eqOn && !promptOn) return;
    if (!sg_attached) sg_attached = [NSHashTable weakObjectsHashTable];
    [sg_attached addObject:bar];
    UIColor *ink = colour ?: UIColor.whiteColor;
    if (eqOn) {
        SGEqView *eq = eqBars(bar);
        layoutEq(bar, eq, ink);
    }
    if (promptOn) {
        UILabel *label = prompt(bar);
        if (label.superview != bar) [bar addSubview:label];
        layoutPrompt(bar, label, ink);
        // Spotify's own title and artist give way to the prompt
        for (UIView *sub in bar.subviews) if ([sub.accessibilityIdentifier isEqualToString:@"now-playing-bar-content"]) sub.alpha = 0;
    }
}

// The song or its playing state changed (Shared/Player/StylePlaying.m): the bars start or stop, the prompt's line.
void SGStyleNowPlaying(NSString *title, NSString *artist, BOOL playing) {
    sg_title = title;
    sg_artist = artist;
    sg_playing = playing;
    refreshMeter();
    for (SGEqView *eq in sg_meters.allObjects) if (eq->alone) [eq setNeedsLayout];
    for (UIView *bar in sg_attached.allObjects) {
        SGEqView *eq = objc_getAssociatedObject(bar, &kEqKey);
        UILabel *label = objc_getAssociatedObject(bar, &kPromptKey);
        UIColor *ink = UIColor.whiteColor;
        if (label.attributedText.length) ink = [label.attributedText attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] ?: ink;
        if (eq) layoutEq(bar, eq, eq.tintColor ?: ink);
        if (label) layoutPrompt(bar, label, ink);
    }
}
