// The Terminal theme's spectrum under the player's cover (its page: Look), to the concepts of 2026-12-11
// (docs/concepts/terminal/index.html, A and C): five rows of block characters, a column a band. tmux draws it in the
// phosphor, Riced in cava's rows, green at the foot to red at the top; Commander has none (its concept has none).
// Each band against the loudest of late, up fast and down slow, as Amp '97's analyser (PlayerDeck.x). Block
// characters are rectangles, so it is drawn as rectangles cut to eighths of a row, not as text.
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Player/PlayerState.h"
#import "SGRSpectrum.h"
#import "SGRSpectrumTap.h"
#import "Player.h"
#import <objc/runtime.h>

enum { kRows = 5, kColumns = 24 };

static UIColor *rgb(uint32_t v) {
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
}

@interface SGRTermSpectrum : UIView
@end

@implementation SGRTermSpectrum {
    NSTimer *_timer;
    float _level[kColumns], _peak;
    uint64_t _generation;
    CFTimeInterval _lastSound;
    BOOL _listening, _still;
    NSArray<UIColor *> *_rowColours;   // foot first
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.contentMode = UIViewContentModeRedraw;
    _peak = -60;
    if (SGThemeChoice(@"look", 0) == 2) _rowColours = @[rgb(0xB8BB26), rgb(0xB8BB26), rgb(0xFABD2F), rgb(0xFE8019), rgb(0xFB4934)];
    else {
        NSString *hex = [SGStyleVariable(@"--ink", NO) componentsJoinedByString:@""];
        UIColor *ink = [hex hasPrefix:@"#"] && hex.length == 7 ? rgb((uint32_t)strtoul(hex.UTF8String + 1, NULL, 16)) : rgb(0x33FF66);
        _rowColours = @[ink, ink, ink, ink, ink];
    }
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:UIApplicationWillEnterForegroundNotification object:nil];
    // at "will enter foreground" the app still says it is in the background: this is the one that restarts it
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    if (_listening) SGRSpectrumListen(NO);
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self update];
}

// Runs only on screen, in the foreground, with the player not hidden; listens only while a song plays.
- (void)update {
    BOOL run = self.window && !self.hidden && UIApplication.sharedApplication.applicationState != UIApplicationStateBackground && !SGRReduceMotion();
    if (!run) [self listen:NO];
    if (run == (_timer != nil)) return;
    [_timer invalidate];
    _timer = nil;
    if (!run) return;
    __weak SGRTermSpectrum *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *timer) {
        SGRTermSpectrum *me = weakSelf;
        if (me) [me tick];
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
    SPTPlayerState *state = SGPlayerState();
    BOOL playing = state.isPlaying && !state.isPaused;
    [self listen:playing];
    if (!playing && _still) return;   // fallen to nothing: no drawing until a song plays again
    float bands[SGRSpectrumBands];
    uint64_t generation = SGRSpectrumRead(bands);
    CFTimeInterval now = CACurrentMediaTime();
    if (generation != _generation) {
        _generation = generation;
        _lastSound = now;
    }
    BOOL silent = !_listening || now - _lastSound > 0.3;
    float loudest = -100, most = 0;
    for (int i = 0; i < SGRSpectrumBands; i++) loudest = MAX(loudest, bands[i]);
    _peak = MAX(MAX(loudest, _peak - 6 / 30.0f), -60);
    for (int i = 0; i < kColumns; i++) {
        float target = silent ? 0 : MAX(0, MIN(1, (bands[i] - (_peak - 36)) / 36));
        _level[i] += (target - _level[i]) * (target > _level[i] ? 0.55f : 0.18f);
        most = MAX(most, _level[i]);
    }
    _still = !playing && most < 0.01;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    CGFloat slot = size.width / kColumns, row = size.height / kRows, gap = MAX(1, round(slot * 0.18));
    for (int r = 0; r < kRows; r++) {
        [_rowColours[r] setFill];
        CGFloat bottom = size.height - r * row;
        for (int i = 0; i < kColumns; i++) {
            // the column's height in eighths of a row, as ▁▂▃▄▅▆▇█ draw it; this row's share of it
            int eighths = MAX(1, (int)round(_level[i] * kRows * 8)) - r * 8;   // a baseline when silent
            if (eighths <= 0) continue;
            CGFloat h = row * MIN(8, eighths) / 8.0;
            UIRectFill(CGRectMake(round(i * slot), bottom - h, round(slot) - gap, h));
        }
    }
}

@end

static char kSpectrumKey;

BOOL SGRPlayerTermSpectrumOn(void) {
    static NSInteger on = -1;
    if (on < 0) on = [SGThemeNow() isEqualToString:@"Terminal"] && SGThemeChoice(@"look", 0) != 1;
    return on && !SGRReduceMotion();
}

void SGRPlayerTermSpectrum(UIView *tilt, CGFloat scale) {
    if (!SGRPlayerTermSpectrumOn()) return;
    SGRTermSpectrum *spectrum = objc_getAssociatedObject(tilt, &kSpectrumKey);
    if (!spectrum) {
        spectrum = [SGRTermSpectrum new];
        objc_setAssociatedObject(tilt, &kSpectrumKey, spectrum, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // In the tilt view, which moves itself with a 3D layer transform the trees don't show (44 pt up on the phone,
    // 2026-12-11): beside it, the spectrum stayed where the cover's frame says and lay over the cover.
    if (spectrum.superview != tilt) [tilt addSubview:spectrum];
    // Under the cover as it ends up (scaled about the tilt view's middle; not its frame, which an animation may be
    // halfway through), in the 56 pt down to the lyric line (phone, 2026-12-11)
    CGRect bounds = tilt.bounds;
    CGFloat side = bounds.size.width * scale, coverBottom = CGRectGetMidY(bounds) + side / 2;
    CGRect frame = CGRectMake(CGRectGetMidX(bounds) - side / 2, coverBottom + 8, side, 36);
    if (!CGRectEqualToRect(spectrum.frame, frame)) spectrum.frame = frame;
    [spectrum update];
}
