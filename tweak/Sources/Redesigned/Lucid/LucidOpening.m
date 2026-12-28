// Each way is worked out whole and handed to Core Animation, so a launch that keeps the app's own thread busy cannot hold
// it up. The card's places are the player's and the stage's (LucidCard.m, LucidStage.x), so it ends as the bar.
#import "LucidOpening.h"
#import <Accelerate/Accelerate.h>
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"

static const CGFloat kEdge = 10, kPocket = 142, kBar = 132, kThumb = 44;
static const CFTimeInterval kStands = 1.2, kLeaves = 0.8, kStep = 0.42, kLast = 0.25;
enum { kPages = 4, kRibs = 16 };

static NSString *fileNamed(NSString *name) {
    return [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:name];
}

void SGRLucidKeepLight(SGRLucidArt *art, NSString *uri) {
    static NSString *kept;
    if (!art.cover || !uri || [uri isEqualToString:kept]) return;
    kept = [uri copy];
    UIImage *light = art.light, *fade = art.fade, *cover = art.cover;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [UIImagePNGRepresentation(light) writeToFile:fileNamed(@"lucid-light.png") atomically:YES];
        [UIImagePNGRepresentation(fade) writeToFile:fileNamed(@"lucid-fade.png") atomically:YES];
        [UIImageJPEGRepresentation(cover, 0.9) writeToFile:fileNamed(@"lucid-cover.jpg") atomically:YES];
    });
}

static CGFloat held(CGFloat x) { return MAX(0, MIN(1, x)); }
static CGFloat mix(CGFloat a, CGFloat b, CGFloat p) { return a + (b - a) * p; }
static CGFloat eased(CGFloat t, CGFloat from, CGFloat to) {
    CGFloat p = held((t - from) / (to - from));
    return p * p * (3 - 2 * p);
}
static CGFloat sprung(CGFloat t) {   // 0 to 1, as the cards move
    const CGFloat w = 12, z = 0.86, d = w * sqrt(1 - z * z);
    t = MAX(0, t);
    return 1 - exp(-z * w * t) * (cos(d * t) + z * w / d * sin(d * t));
}

// The cover out of focus: small, as nothing fine is left in it, and blurred in three passes of a box. `radius` is in
// points of a cover 498 wide, as the concept's are.
static UIImage *soft(UIImage *cover, CGFloat radius) {
    enum { N = 256 };
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, N, N, 8, N * 4, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(space);
    if (!context) return cover;
    CGContextSetInterpolationQuality(context, kCGInterpolationMedium);
    CGContextDrawImage(context, CGRectMake(0, 0, N, N), cover.CGImage);
    uint8_t *other = malloc(N * N * 4);
    vImage_Buffer a = {CGBitmapContextGetData(context), N, N, CGBitmapContextGetBytesPerRow(context)}, b = {other, N, N, N * 4};
    uint32_t box = (uint32_t)lround(radius * N / 498 * 1.88) | 1;   // three boxes this wide are a Gaussian of that radius
    for (int pass = 0; pass < 2; pass++) {
        vImageBoxConvolve_ARGB8888(&a, &b, NULL, 0, 0, box, box, NULL, kvImageEdgeExtend);
        vImageBoxConvolve_ARGB8888(&b, &a, NULL, 0, 0, box, box, NULL, kvImageEdgeExtend);
    }
    free(other);
    CGImageRef made = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    UIImage *image = [UIImage imageWithCGImage:made];
    CGImageRelease(made);
    return image;
}

static void way(CALayer *layer, NSString *path, CFTimeInterval lasts, id (^at)(CGFloat t)) {
    NSMutableArray *values = [NSMutableArray array];
    const int steps = MAX(2, (int)(lasts * 90));
    for (int i = 0; i <= steps; i++) [values addObject:at(lasts * i / steps)];
    CAKeyframeAnimation *way = [CAKeyframeAnimation animationWithKeyPath:path];
    way.values = values;
    way.duration = lasts;
    way.calculationMode = kCAAnimationLinear;
    way.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
    [layer setValue:values.lastObject forKeyPath:path];
    [layer addAnimation:way forKey:path];
}

static CGFloat flat(CGFloat clear, NSUInteger rib) { return eased(clear * 1.35 - (rib - 1.5) / kRibs, 0, 0.35); }   // from the left

static CGRect seen(CGFloat flat, NSUInteger rib) {   // the part of the cover a rib shows: too much of it, until it is flat
    CGFloat wide = MIN(1, (1 + 4.2 * (1 - flat)) / kRibs), from = held((rib + 0.5) / kRibs - wide / 2);
    return CGRectMake(MIN(1 - wide, from), 0, wide, 1);
}

@implementation SGRLucidOpeningView {
    CALayer *_back, *_card, *_rim, *_holder, *_whole, *_fade, *_word, *_track, *_fill, *_ember;
    NSArray<CALayer *> *_focus;                    // softest first, each over the one before
    NSArray<CALayer *> *_ribs, *_shades;
    CGFloat _side, _lineWide, _from, _to;          // _from, _to: how clear it was and is to be
    CFTimeInterval _since, _lasts;
    NSUInteger _ready;
    BOOL _still, _left;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) self.backgroundColor = UIColor.clearColor;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!CGRectEqualToRect(_back.frame, self.bounds)) _back.frame = self.bounds;
}

static CALayer *layerIn(CALayer *parent, CGRect frame, UIImage *picture) {
    CALayer *layer = [CALayer layer];
    layer.anchorPoint = CGPointZero;
    layer.frame = frame;
    layer.contents = (id)picture.CGImage;
    [parent addSublayer:layer];
    return layer;
}

- (CFTimeInterval)play {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, S = _side = SGRLucidCoverSide(self.bounds.size) * W;
    BOOL wide = W > 500;
    _still = SGRReduceMotion();
    UIImage *cover = [UIImage imageWithContentsOfFile:fileNamed(@"lucid-cover.jpg")];
    UIImage *light = [UIImage imageWithContentsOfFile:fileNamed(@"lucid-light.png")] ?: SGRLucidNoArt().light;
    UIImage *fade = [UIImage imageWithContentsOfFile:fileNamed(@"lucid-fade.png")];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    _back = layerIn(self.layer, self.bounds, nil);
    _back.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
    _card = layerIn(self.layer, self.bounds, light);
    _card.cornerCurve = kCACornerCurveContinuous;
    _card.masksToBounds = YES;

    if (cover) {
        CGRect square = CGRectMake(0, 0, S, S);
        _holder = layerIn(_card, CGRectMake((W - S) / 2, 0, S, S), nil);
        _holder.masksToBounds = YES;
        _holder.cornerCurve = kCACornerCurveContinuous;
        if (SGThemeChoice(@"lucid.opening", 0) == 1 && !_still) {
            NSMutableArray *ribs = [NSMutableArray array], *shades = [NSMutableArray array];
            for (NSUInteger i = 0; i < kRibs; i++) {
                CALayer *rib = layerIn(_holder, CGRectMake(S * i / kRibs, 0, S / kRibs + 0.5, S), cover);
                rib.contentsRect = seen(0, i);
                CAGradientLayer *shade = [CAGradientLayer layer];   // light on one edge, dark on the other: it is round
                shade.frame = rib.bounds;
                shade.startPoint = CGPointMake(0, 0.5), shade.endPoint = CGPointMake(1, 0.5);
                shade.colors = @[(__bridge id)[UIColor colorWithWhite:1 alpha:0.2].CGColor, (__bridge id)[UIColor colorWithWhite:1 alpha:0].CGColor,
                                 (__bridge id)[UIColor colorWithWhite:0 alpha:0].CGColor, (__bridge id)[UIColor colorWithWhite:0 alpha:0.42].CGColor];
                shade.locations = @[@0, @0.12, @0.55, @1];
                [rib addSublayer:shade];
                [ribs addObject:rib];
                [shades addObject:shade];
            }
            _ribs = ribs;
            _shades = shades;
        } else {
            NSMutableArray *focus = [NSMutableArray array];
            const CGFloat radii[kPages] = {28, 17.7, 9.2, 3};
            for (NSUInteger i = 0; i < kPages; i++) [focus addObject:layerIn(_holder, square, soft(cover, radii[i]))];
            [focus addObject:layerIn(_holder, square, cover)];
            for (NSUInteger i = 1; i < focus.count; i++) ((CALayer *)focus[i]).opacity = 0;
            _focus = focus;
        }
        _whole = layerIn(_holder, square, cover);
        _whole.hidden = YES;
        if (wide) {   // as high as the screen or higher: the words stand on it
            CAGradientLayer *under = [CAGradientLayer layer];
            under.frame = CGRectMake(0, H * 0.4, S, H * 0.6);
            under.colors = @[(__bridge id)[UIColor colorWithWhite:0 alpha:0].CGColor, (__bridge id)[UIColor colorWithWhite:0 alpha:0.7].CGColor];
            [_holder addSublayer:under];
        } else _fade = layerIn(_holder, CGRectMake((S - W) / 2, S * 0.58, W, S * 0.42 + 1), fade);
    }

    _rim = layerIn(_card, self.bounds, nil);
    UIImage *edge = SGRLucidRim(SGRLucidNow()->corner);
    CGFloat cap = floor(edge.size.width / 2) - 1;
    _rim.contents = (id)edge.CGImage;
    _rim.contentsScale = edge.scale;
    _rim.contentsCenter = CGRectMake(cap / edge.size.width, cap / edge.size.height, 1 - 2 * cap / edge.size.width, 1 - 2 * cap / edge.size.height);
    _rim.opacity = 0;

    // The name and the line, where the player has the song's.
    NSAttributedString *word = [[NSAttributedString alloc] initWithString:@"Lucid" attributes:@{NSFontAttributeName: SGRLucidTitleFont(46), NSKernAttributeName: @(-1.6), NSForegroundColorAttributeName: UIColor.whiteColor}];
    CGSize size = word.size;
    UIImage *drawn = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(ceil(size.width) + 4, ceil(size.height))] imageWithActions:^(UIGraphicsImageRendererContext *context) { [word drawAtPoint:CGPointMake(2, 0)]; }];
    CGFloat line = H - 259;
    _word = layerIn(_card, CGRectMake(22, line - 20 - drawn.size.height, drawn.size.width, drawn.size.height), drawn);
    _lineWide = W - 48;
    _track = layerIn(_card, CGRectMake(24, line, _lineWide, 3), nil);
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    _track.cornerRadius = 1.5;
    _fill = layerIn(_track, CGRectMake(0, 0, 0, 3), nil);
    _fill.backgroundColor = [UIColor colorWithWhite:1 alpha:1].CGColor;
    _fill.cornerRadius = 1.5;
    CAGradientLayer *ember = [CAGradientLayer layer];
    ember.type = kCAGradientLayerRadial;
    ember.startPoint = CGPointMake(0.5, 0.5), ember.endPoint = CGPointMake(1, 1);
    ember.bounds = CGRectMake(0, 0, 16, 16);
    ember.position = CGPointMake(0, 1.5);
    ember.colors = @[(__bridge id)[UIColor colorWithWhite:1 alpha:1].CGColor, (__bridge id)[UIColor colorWithWhite:1 alpha:1].CGColor, (__bridge id)[UIColor colorWithWhite:1 alpha:0.44].CGColor, (__bridge id)[UIColor colorWithWhite:1 alpha:0].CGColor];
    ember.locations = @[@0, @0.18, @0.34, @0.7];
    [_track addSublayer:_ember = ember];

    way(_card, @"opacity", 0.45, ^id(CGFloat t) { return @(eased(t, 0, 0.45)); });
    way(_word, @"opacity", 0.75, ^id(CGFloat t) { return @(eased(t, 0.25, 0.75)); });
    way(_track, @"opacity", 0.8, ^id(CGFloat t) { return @(eased(t, 0.3, 0.8)); });
    BOOL still = _still;
    if (!still) way(_word, @"transform", 0.75, ^id(CGFloat t) { return @(CATransform3DMakeTranslation(0, 14 * (1 - eased(t, 0.25, 0.75)), 0)); });
    [CATransaction commit];
    return kStands;
}

- (CGFloat)now {   // how clear it is, in the layer's own time (a test build may slow it)
    CFTimeInterval at = [self.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    return _lasts > 0 ? mix(_from, _to, eased(at - _since, 0, _lasts)) : _to;
}

- (CFTimeInterval)clear:(NSUInteger)ready {
    ready = MIN(ready, kPages);
    CFTimeInterval at = [self.layer convertTime:CACurrentMediaTime() fromLayer:nil];
    if (ready <= _ready || _left) return MAX(0, _since + _lasts - at);
    _ready = ready;
    CGFloat from = [self now], to = (CGFloat)ready / kPages, wide = _lineWide;
    CFTimeInterval lasts = ready == kPages ? kLast : kStep;
    _from = from, _to = to, _since = at, _lasts = lasts;
    CGFloat (^clear)(CGFloat) = ^CGFloat(CGFloat t) { return mix(from, to, eased(t, 0, lasts)); };
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 1; i < _focus.count; i++) way(_focus[i], @"opacity", lasts, ^id(CGFloat t) { return @(held(clear(t) * kPages - (i - 1.0))); });
    for (NSUInteger i = 0; i < _ribs.count; i++) {
        if (flat(from, i) == flat(to, i)) continue;
        way(_ribs[i], @"contentsRect", lasts, ^id(CGFloat t) { return @(seen(flat(clear(t), i), i)); });
        way(_shades[i], @"opacity", lasts, ^id(CGFloat t) { return @(1 - flat(clear(t), i)); });
    }
    way(_fill, @"bounds", lasts, ^id(CGFloat t) { return @(CGRectMake(0, 0, wide * clear(t), 3)); });
    way(_ember, @"position", lasts, ^id(CGFloat t) { return @(CGPointMake(wide * clear(t), 1.5)); });
    [CATransaction commit];
    return lasts;
}

- (CFTimeInterval)leave {
    if (_left) return 0;
    _left = YES;
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, S = _side;
    if (_still || W > 500) return 0;   // no bar of Lucid's to go to on a wide screen, or not to be moved: it fades
    const SGRLucidLook *look = SGRLucidNow();
    CGFloat corner = look->corner, thumb = look->cover == SGRLucidCoverDisc ? kThumb / 2 : corner * 0.28;
    CGRect (^shape)(CGFloat) = ^CGRect(CGFloat t) {
        CGFloat q = held(sprung(t));
        return CGRectMake(kEdge * q, 0, W - 2 * kEdge * q, mix(H, kBar, q));
    };
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _whole.hidden = NO;   // the picture in one piece: the ribs would show their seams as they shrink
    for (CALayer *part in [(NSArray *)_ribs ?: @[] arrayByAddingObjectsFromArray:_focus ?: @[]]) part.hidden = YES;
    way(_back, @"opacity", kLeaves, ^id(CGFloat t) { return @(1 - eased(t, 0.05, 0.45)); });
    way(_card, @"bounds", kLeaves, ^id(CGFloat t) { return @(shape(t)); });
    way(_card, @"position", kLeaves, ^id(CGFloat t) { return @(CGPointMake(shape(t).origin.x, (H - kPocket) * sprung(t))); });
    way(_card, @"cornerRadius", kLeaves, ^id(CGFloat t) { return @(corner * held(sprung(t) * 5)); });
    way(_rim, @"bounds", kLeaves, ^id(CGFloat t) { return @((CGRect){CGPointZero, shape(t).size}); });
    way(_rim, @"position", kLeaves, ^id(CGFloat t) { return @(shape(t).origin); });
    way(_rim, @"opacity", kLeaves, ^id(CGFloat t) { return @(held(sprung(t) * 5)); });
    CGFloat (^side)(CGFloat) = ^CGFloat(CGFloat t) { return mix(S, kThumb, held(sprung(t))); };
    way(_holder, @"transform", kLeaves, ^id(CGFloat t) { return @(CATransform3DMakeScale(side(t) / S, side(t) / S, 1)); });
    way(_holder, @"position", kLeaves, ^id(CGFloat t) { CGFloat q = held(sprung(t)); return @(CGPointMake(mix((W - S) / 2, kEdge + 12, q), 12 * q)); });
    way(_holder, @"cornerRadius", kLeaves, ^id(CGFloat t) { return @(thumb * held(sprung(t)) * S / side(t)); });
    way(_fade, @"opacity", kLeaves, ^id(CGFloat t) { return @(1 - eased(sprung(t), 0.3, 0.9)); });
    CGFloat wordY = _word.position.y, lineY = _track.position.y;
    way(_word, @"position", kLeaves, ^id(CGFloat t) { return @(CGPointMake(22, mix(wordY, 14, held(sprung(t))))); });
    way(_word, @"transform", kLeaves, ^id(CGFloat t) { CGFloat k = mix(1, 0.5, held(sprung(t))); return @(CATransform3DMakeScale(k, k, 1)); });
    way(_word, @"opacity", kLeaves, ^id(CGFloat t) { return @(1 - held(sprung(t) * 2.6)); });
    way(_track, @"position", kLeaves, ^id(CGFloat t) { return @(CGPointMake(24, mix(lineY, 66, held(sprung(t))))); });
    way(_track, @"opacity", kLeaves, ^id(CGFloat t) { return @(1 - held((sprung(t) - 0.3) / 0.5)); });   // the bar's own says how far the song is
    [CATransaction commit];
    return 0.42;   // near enough there: the bar comes through as it lands
}
@end
