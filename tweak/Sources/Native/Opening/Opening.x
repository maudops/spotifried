// The Spotify theme's opening (docs/concepts/openings, approved 2026-12-13), the native look's own copy of
// Redesigned/Opening/Opening.x's: once a launch, a window over everything shows a green circle popping in, three sound
// waves drawn across it, then the green filling the screen, and fades into the app. A tap skips it; Reduce Motion gets
// a plain fade; the theme's page has an Opening switch (the option "opening").
#import <QuartzCore/QuartzCore.h>
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Native/Appearance/Appearance.h"

static UIColor *rgb(uint32_t v, CGFloat a) {
    CGFloat parts[4] = {((v >> 16) & 0xFF) / 255.0, ((v >> 8) & 0xFF) / 255.0, (v & 0xFF) / 255.0, a};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGColorRef cg = CGColorCreate(space, parts);
    UIColor *colour = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    CGColorSpaceRelease(space);
    return colour;
}
static CGFloat phase(CGFloat t, CGFloat from, CGFloat to) {
    CGFloat p = MAX(0, MIN(1, (t - from) / (to - from)));
    return p * p * (3 - 2 * p);
}
static CGFloat spring(CGFloat t, CGFloat from, CGFloat to) {
    CGFloat p = MAX(0, MIN(1, (t - from) / (to - from)));
    return 1 - pow(1 - p, 3) * cos(p * 4.5);
}

@interface SGOpeningView : UIView
@property (nonatomic) CGFloat t;
@property (nonatomic, strong) UIColor *green;
@end

@implementation SGOpeningView
- (void)drawRect:(CGRect)rect {
    CGFloat t = self.t, W = self.bounds.size.width, H = self.bounds.size.height;
    CGContextRef c = UIGraphicsGetCurrentContext();
    [rgb(0x121212, 1) setFill];
    UIRectFill(self.bounds);
    CGFloat pop = spring(t, 0.52, 1.17), grow = phase(t, 1.95, 2.39);
    if (pop <= 0) return;
    CGFloat side = 124 * pop * (1 + 13 * grow);
    CGPoint mid = CGPointMake(W / 2, H / 2);
    [self.green setFill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(mid.x - side / 2, mid.y - side / 2, side, side)] fill];
    CGFloat gone = phase(t, 2.0, 2.2);
    if (t < 1.04 || gone >= 1) return;
    CGFloat k = 124.0 / 100;   // the concept's 70 x 50 waves on its 100 pt circle
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, mid.x - 35 * k, mid.y - 25 * k);
    CGPoint lines[3][3] = {{{5, 10}, {35, -2}, {65, 12}}, {{10, 26}, {35, 16}, {60, 28}}, {{15, 41}, {35, 33}, {55, 43}}};
    for (int i = 0; i < 3; i++) {
        UIBezierPath *wave = [UIBezierPath bezierPath];
        [wave moveToPoint:CGPointMake(lines[i][0].x * k, lines[i][0].y * k)];
        [wave addQuadCurveToPoint:CGPointMake(lines[i][2].x * k, lines[i][2].y * k) controlPoint:CGPointMake(lines[i][1].x * k, lines[i][1].y * k)];
        CGFloat p = phase(t, 1.04 + i * 0.1, 1.69 + i * 0.1);
        CGPathRef part = CGPathCreateCopyByDashingPath(wave.CGPath, NULL, 0, (CGFloat[]){100 * k * p, 1000}, 2);
        CGContextAddPath(c, part);
        CGPathRelease(part);
        CGContextSetStrokeColorWithColor(c, rgb(0x121212, 1 - gone).CGColor);
        CGContextSetLineWidth(c, 9 * k);
        CGContextSetLineCap(c, kCGLineCapRound);
        CGContextStrokePath(c);
    }
    CGContextRestoreGState(c);
}
@end

@interface SGOpeningPlayer : NSObject
@end

static UIWindow *sg_window;
static SGOpeningPlayer *sg_player;
static const CGFloat kLength = 2.6;

@implementation SGOpeningPlayer {
    CADisplayLink *_link;
    CFTimeInterval _start;
    SGOpeningView *_view;
    BOOL _ending;
}
- (instancetype)initWithView:(SGOpeningView *)view {
    if (!(self = [super init])) return nil;
    _view = view;
    if (UIAccessibilityIsReduceMotionEnabled()) {   // the last moment, faded
        view.t = kLength;
        [view setNeedsDisplay];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self end]; });
        return self;
    }
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];   // no rate cap: the system's own
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    return self;
}
- (void)tick:(CADisplayLink *)link {
    if (!_start) _start = link.timestamp;
#if SG_DRIVER
    _view.t = (link.timestamp - _start) / 4;   // test builds: a quarter of the speed, for the screenshots to catch it
#else
    _view.t = link.timestamp - _start;
#endif
    [_view setNeedsDisplay];
    if (_view.t >= kLength) [self end];
}
- (void)end {
    if (_ending) return;
    _ending = YES;
    [UIView animateWithDuration:0.35 animations:^{ sg_window.alpha = 0; } completion:^(BOOL done) {
        [self->_link invalidate];
        sg_window.hidden = YES;
        sg_window = nil;
        sg_player = nil;
    }];
}
@end

%ctor {
    if (!SGNativeUI()) return;
    __block id observer = [NSNotificationCenter.defaultCenter addObserverForName:UISceneWillEnterForegroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (![note.object isKindOfClass:UIWindowScene.class]) return;
        [NSNotificationCenter.defaultCenter removeObserver:observer];
        observer = nil;
        SGTrace(@"opening", @"native, theme %@, on %d", SGThemeNow(), SGThemeFlag(@"opening", YES));
        if (![SGThemeNow() isEqualToString:@"Spotify"] || !SGThemeFlag(@"opening", YES)) return;
        UIWindowScene *scene = note.object;
        sg_window = [[UIWindow alloc] initWithWindowScene:scene];
        sg_window.windowLevel = UIWindowLevelAlert + 50;
        sg_window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        UIViewController *root = [UIViewController new];
        SGOpeningView *view = [[SGOpeningView alloc] initWithFrame:scene.coordinateSpace.bounds];
        view.green = SGAccentColor() ?: rgb(0x1ED760, 1);
        view.contentMode = UIViewContentModeRedraw;
        root.view = view;
        sg_window.rootViewController = root;
        sg_window.hidden = NO;
        sg_player = [[SGOpeningPlayer alloc] initWithView:view];
        [view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:sg_player action:@selector(end)]];
    }];
}
