// Core Animation has the whole of it from the start: every way is worked out once and handed over, so a launch that keeps
// the app's own thread busy cannot hold it up. The card's places are the stage's (LucidStage.x), so it ends as the bar.
#import "LucidOpening.h"
#import "Redesigned/Kit/SGRKit.h"

static const CGFloat kEdge = 10, kPocket = 142, kLength = 2.15;

static NSString *fileNamed(NSString *name) {
    return [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:name];
}

void SGRLucidKeepLight(SGRLucidArt *art, NSString *uri) {
    static NSString *kept;
    if (!art || !uri || [uri isEqualToString:kept]) return;
    kept = [uri copy];
    UIImage *light = art.light, *veil = art.veil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [UIImagePNGRepresentation(light) writeToFile:fileNamed(@"lucid-light.png") atomically:YES];
        [UIImagePNGRepresentation(veil) writeToFile:fileNamed(@"lucid-veil.png") atomically:YES];
    });
}

static CGFloat held(CGFloat x) { return MAX(0, MIN(1, x)); }
static CGFloat eased(CGFloat t, CGFloat from, CGFloat to) {
    CGFloat p = held((t - from) / (to - from));
    return p * p * (3 - 2 * p);
}
static CGFloat sprung(CGFloat t, CGFloat from) {   // 0 to 1, as the cards move
    const CGFloat w = 12, z = 0.82, d = w * sqrt(1 - z * z);
    t = MAX(0, t - from);
    return 1 - exp(-z * w * t) * (cos(d * t) + z * w / d * sin(d * t));
}

@implementation SGRLucidOpeningView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) self.backgroundColor = UIColor.clearColor;
    return self;
}

static void run(CALayer *layer, NSString *path, BOOL still, id (^at)(CGFloat t)) {
    [layer setValue:at(still ? 1.2 : kLength) forKeyPath:path];
    if (still) return;
    NSMutableArray *values = [NSMutableArray array];
    const int steps = (int)(kLength * 90);
    for (int i = 0; i <= steps; i++) [values addObject:at(kLength * i / steps)];
    CAKeyframeAnimation *way = [CAKeyframeAnimation animationWithKeyPath:path];
    way.values = values;
    way.duration = kLength;
    way.calculationMode = kCAAnimationLinear;
    way.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    [layer addAnimation:way forKey:path];
}

- (CFTimeInterval)play {
    const SGRLucidLook *look = SGRLucidNow();
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, high = MAX(24, self.window.safeAreaInsets.top - 3), low = H - kPocket;
    CGFloat w = W - 2 * kEdge, h = H - high - kEdge, corner = look->corner;
    BOOL still = SGRReduceMotion(), wide = W > 500;   // the stage is not there on a wide screen: the card only fades
    UIImage *light = [UIImage imageWithContentsOfFile:fileNamed(@"lucid-light.png")] ?: SGRLucidNoArt().light;
    UIImage *veil = [UIImage imageWithContentsOfFile:fileNamed(@"lucid-veil.png")] ?: SGRLucidNoArt().veil;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    CALayer *back = [CALayer layer];
    back.frame = self.bounds;
    back.backgroundColor = [UIColor colorWithCGColor:UIColor.blackColor.CGColor].CGColor;
    [self.layer addSublayer:back];
    CALayer *glow = [CALayer layer];
    glow.frame = self.bounds;
    glow.contents = (id)veil.CGImage;
    [back addSublayer:glow];
    run(glow, @"opacity", still, ^id(CGFloat t) { return @(eased(t, 0.1, 0.9)); });
    run(back, @"opacity", still, ^id(CGFloat t) { return @(1 - eased(t, 1.5, 1.95)); });

    for (NSInteger i = 2; i >= 0; i--) {
        CALayer *card = [CALayer layer];
        card.anchorPoint = CGPointMake(0.5, 0);
        card.bounds = CGRectMake(0, 0, w, h);
        card.position = CGPointMake(W / 2, 0);
        card.cornerRadius = corner;
        card.cornerCurve = kCACornerCurveContinuous;
        card.masksToBounds = YES;
        if (i == 0) card.contents = (id)light.CGImage;
        else card.backgroundColor = [UIColor colorWithRed:0.11 green:0.11 blue:0.13 alpha:1].CGColor;
        [self.layer addSublayer:card];
        CGFloat scale = 1 - i * 0.045;
        run(card, @"transform", still, ^id(CGFloat t) {
            CGFloat up = sprung(t, 0.08 + i * 0.09), down = wide ? 0 : sprung(t, 1.42);
            CGFloat y = H + 30 + (high - i * 10.5 - H - 30) * up;
            y += (low - i * 6 - (high - i * 10.5)) * down;
            return @(CATransform3DScale(CATransform3DMakeTranslation(0, y, 0), scale, scale, 1));
        });
        // into the bar: as tall as it, the ones behind gone
        if (!wide && !i) run(card, @"bounds", still, ^id(CGFloat t) { return @(CGRectMake(0, 0, w, h + (132 - h) * held(sprung(t, 1.42)))); });
        if (!wide && i) run(card, @"opacity", still, ^id(CGFloat t) { return @(1 - eased(t, 1.42, 1.62)); });
        if (wide) run(card, @"opacity", still, ^id(CGFloat t) { return @(1 - eased(t, 1.5, 1.95)); });

        CALayer *rim = [CALayer layer];
        rim.frame = card.bounds;
        UIImage *edge = SGRLucidRim(corner);
        rim.contents = (id)edge.CGImage;
        rim.contentsScale = edge.scale;
        CGFloat cap = floor(edge.size.width / 2) - 1;
        rim.contentsCenter = CGRectMake(cap / edge.size.width, cap / edge.size.height, 1 - 2 * cap / edge.size.width, 1 - 2 * cap / edge.size.height);
        [card addSublayer:rim];
        if (i) continue;

        // light over the glass, once
        CAGradientLayer *sheen = [CAGradientLayer layer];
        sheen.bounds = CGRectMake(0, 0, w * 0.7, h * 1.5);
        sheen.position = CGPointMake(w / 2, h / 2);
        sheen.startPoint = CGPointMake(0, 0.5), sheen.endPoint = CGPointMake(1, 0.5);
        CGColorRef clear = [UIColor colorWithWhite:1 alpha:0].CGColor, lit = [UIColor colorWithWhite:1 alpha:0.2].CGColor;
        sheen.colors = @[(__bridge id)clear, (__bridge id)lit, (__bridge id)clear];
        [card addSublayer:sheen];
        run(sheen, @"transform", still, ^id(CGFloat t) { return @(CATransform3DRotate(CATransform3DMakeTranslation(-w * 1.2 + w * 2.4 * eased(t, 0.5, 1.4), 0, 0), 0.35, 0, 0, 1)); });
        if (still) sheen.hidden = YES;

        UIFont *font = SGRLucidTitleFont(46);
        NSAttributedString *word = [[NSAttributedString alloc] initWithString:@"Lucid" attributes:@{NSFontAttributeName: font, NSKernAttributeName: @(-1.5), NSForegroundColorAttributeName: [UIColor colorWithCGColor:UIColor.whiteColor.CGColor]}];
        CGSize size = [word size];
        UIImage *drawn = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(ceil(size.width) + 4, ceil(size.height))] imageWithActions:^(UIGraphicsImageRendererContext *context) { [word drawAtPoint:CGPointMake(2, 0)]; }];
        CALayer *name = [CALayer layer];
        name.bounds = (CGRect){CGPointZero, drawn.size};
        name.position = CGPointMake(w / 2, h * 0.45);
        name.contents = (id)drawn.CGImage;
        name.contentsScale = drawn.scale;
        [card addSublayer:name];
        run(name, @"opacity", still, ^id(CGFloat t) { return @(eased(t, 0.5, 0.9) * (1 - eased(t, 1.36, 1.56))); });
        run(name, @"transform", still, ^id(CGFloat t) { return @(CATransform3DMakeTranslation(0, 22 * (1 - sprung(t, 0.5)), 0)); });
    }
    [CATransaction commit];
    return still ? 0.8 : kLength;
}
@end
