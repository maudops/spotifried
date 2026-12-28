#import "Redesigned/Lyrics/LyricsHold.h"
#import "LucidCard.h"
#import "Redesigned/Kit/SGRMusicIcons.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Kit/SGRCoverMotion.h"

static const CGFloat kSmall = 68, kStrip = 72, kBar = 132, kLineIn = 14;   // kBar: the song over the tabs

static CGFloat mix(CGFloat a, CGFloat b, CGFloat t) { return a + (b - a) * t; }
static CGFloat held(CGFloat x) { return MAX(0, MIN(1, x)); }
static CGFloat eased(CGFloat x) { x = held(x); return x * x * (3 - 2 * x); }

// A view the pose moves aside by a transform (the song's words) is placed by its middle and size: a frame set while it
// stands aside would keep that offset once it comes back (2026-12-22: the title off by 46 points after a skip style change).
static void placed(UIView *view, CGRect frame) {
    view.bounds = (CGRect){view.bounds.origin, frame.size};
    view.center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
}

static CALayer *leaf(CALayer *parent) {
    CALayer *layer = [CALayer layer];
    layer.anchorPoint = CGPointZero;
    layer.position = CGPointZero;
    layer.actions = @{@"contents": NSNull.null, @"bounds": NSNull.null, @"position": NSNull.null, @"transform": NSNull.null,
                      @"opacity": NSNull.null, @"cornerRadius": NSNull.null, @"hidden": NSNull.null, @"backgroundColor": NSNull.null};
    [parent addSublayer:layer];
    return layer;
}

static NSString *clockOf(double seconds) {
    long s = isfinite(seconds) ? MAX(0, (long)seconds) : 0;
    return s >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", s / 3600, s / 60 % 60, s % 60] : [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

#pragma mark - the line the song goes along

// Two pictures one over the other, the upper in a clip as wide as the part played: for a line, a thick one and a wave
// alike, all that moves is the clip's width, and Core Animation moves it.
// The fuse (the owner, 2026-12-20: "like a white fuse while the song is playing"): what is left to play a white cord, what
// was played ash, and a spark burning along between them that throws off sparks while the song plays and glows as an ember
// while it stands. The cord's clip is held at the right and the spark goes with its left edge, both by one animation each.
static UIImage *sparkGlow(void) {
    static UIImage *glow;
    if (glow) return glow;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    glow = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(40, 40) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGFloat parts[] = {1, 1, 1, 1,  1, 0.98, 0.94, 0.85,  1, 0.96, 0.9, 0.22,  1, 1, 1, 0};
        CGFloat stops[] = {0, 0.14, 0.42, 1};
        CGGradientRef gradient = CGGradientCreateWithColorComponents(space, parts, stops, 4);
        CGContextDrawRadialGradient(context.CGContext, gradient, CGPointMake(20, 20), 0, CGPointMake(20, 20), 20, 0);
        CGGradientRelease(gradient);
        CGColorSpaceRelease(space);
    }];
    return glow;
}

static UIImage *sparkBit(void) {
    static UIImage *bit;
    if (bit) return bit;
    bit = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.whiteColor setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0, 0, 4, 4)] fill];
    }];
    return bit;
}

// Smoke (the owner's picture, 2026-12-20): what has played is a white line in a haze of grey smoke, and it thins out at its
// head into what is left, a dark line. One picture the whole width, slid along; its last 28 points are the soft head.
static UIImage *smokeOf(CGFloat width, CGFloat line, CGFloat tall) {
    static NSCache *made;
    if (!made) made = [NSCache new];
    NSString *name = [NSString stringWithFormat:@"%.1f %.1f %.1f", width, line, tall];
    UIImage *had = [made objectForKey:name];
    if (had) return had;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(width, tall) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextRef c = context.CGContext;
        CGFloat mid = tall / 2, puff = MIN(tall * 0.34, 10);
        // the haze: puffs drawn far off the picture, only their blurred shadows land on it
        CGContextSaveGState(c);
        for (NSInteger i = 0; i * 5 < width; i++) {
            CGFloat r = puff * (0.55 + 0.45 * fabs(sin(i * 1.37))), a = 0.2 + 0.12 * fabs(cos(i * 0.71)), y = mid + sin(i * 0.53) * puff * 0.25;
            CGContextSetShadowWithColor(c, CGSizeMake(0, 4000), puff * 0.9, [UIColor colorWithWhite:0.62 alpha:a].CGColor);
            [UIColor.blackColor setFill];
            [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(i * 5 - r, y - r * 0.55 - 4000, 2 * r, 1.1 * r)] fill];
        }
        CGContextRestoreGState(c);
        // the line, with a little light of its own
        CGContextSaveGState(c);
        CGContextSetShadowWithColor(c, CGSizeZero, 3, [UIColor colorWithWhite:1 alpha:0.7].CGColor);
        [UIColor.whiteColor setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, mid - line / 2, width, line) cornerRadius:line / 2] fill];
        CGContextRestoreGState(c);
        // the head thins out
        CGContextSetBlendMode(c, kCGBlendModeDestinationOut);
        CGFloat head = MIN(28, width * 0.2);
        for (CGFloat x = width - head; x < width; x += 0.5) {
            [[UIColor colorWithWhite:0 alpha:eased((x - width + head) / head)] setFill];
            CGContextFillRect(c, CGRectMake(x, 0, 0.5, tall));
        }
    }];
    [made setObject:image forKey:name];
    return image;
}
static UIImage *trackOf(CGFloat width, CGFloat line, CGFloat tall) {   // what is left: a dark line
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(width, tall)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithWhite:1 alpha:0.2] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, tall / 2 - line / 2, width, line) cornerRadius:line / 2] fill];
    }];
}

@implementation SGRLucidSeek {
    CALayer *_under, *_clip, *_over;
    CALayer *_fuse, *_cord, *_spark;   // the fuse's: the cord left, in a clip held at the right; the spark at its end
    CAEmitterLayer *_sparks;
    BOOL _burns;
    UIImage *_shape;
    NSString *_made;
    @public NSUInteger _seed;
    double _share;
    void (^_dragged)(double share, BOOL done);
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _under = leaf(self.layer);
    _clip = leaf(self.layer);
    _clip.masksToBounds = YES;
    _over = leaf(_clip);
    _under.opacity = 0.2;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Track position";
    self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    SGRLucidBar bar = SGRLucidNow()->bar;
    BOOL smoke = bar == SGRLucidBarSmoke;
    CGFloat tall = bar == SGRLucidBarWave || smoke ? 34 : bar == SGRLucidBarThick ? 8 : bar == SGRLucidBarFuse ? 6 : 3;
    NSString *made = [NSString stringWithFormat:@"%ld %.1f %lu", (long)bar, size.width, bar == SGRLucidBarWave ? (unsigned long)_seed : 0];
    CGRect place = CGRectMake(0, round((size.height - tall) / 2), size.width, tall);
    if (size.width < 10) return;
    BOOL fuse = bar == SGRLucidBarFuse;
    if (fuse && !_fuse) [self makeFuse];
    _fuse.hidden = _spark.hidden = !fuse;
    _under.hidden = fuse;
    if (![made isEqualToString:_made]) {
        _made = made;
        NSUInteger seed = _seed;
        _shape = [[[UIGraphicsImageRenderer alloc] initWithSize:place.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.whiteColor setFill];
            if (fuse) {   // ash: what the spark has gone over, a dotted grey trail
                for (NSInteger i = 0; i * 4 < place.size.width; i++) {
                    CGFloat r = 0.6 + 0.5 * fabs(sin(i * 1.7));
                    [[UIColor colorWithWhite:1 alpha:0.18 + 0.12 * fabs(cos(i * 2.3))] setFill];
                    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(i * 4 + 1, tall / 2 - r + sin(i * 0.9) * 0.6, 2 * r, 2 * r)] fill];
                }
                return;
            }
            if (bar != SGRLucidBarWave) {
                [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, place.size.width, tall) cornerRadius:tall / 2] fill];
                return;
            }
            // A drawn wave, the song's own only in that each has a different one: Spotify gives no loudness ahead of time.
            for (NSInteger i = 0; i * 4 + 2 <= place.size.width; i++) {
                double x = i + seed % 997, y = 3 + 14 * MIN(1, fabs(sin(x * 0.7) * cos(x * 0.23) + 0.35 * sin(x * 2.9)));
                [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(i * 4, 17 - y, 2, 2 * y) cornerRadius:1] fill];
            }
        }];
        for (CALayer *layer in @[_under, _over]) {
            layer.contents = (id)_shape.CGImage;
            layer.contentsScale = _shape.scale;
        }
        if (smoke) {
            UIImage *track = trackOf(place.size.width, 3, tall), *lit = smokeOf(place.size.width, 3, tall);
            _under.contents = (id)track.CGImage;
            _under.contentsScale = track.scale;
            _over.contents = (id)lit.CGImage;
            _over.contentsScale = lit.scale;
        }
    }
    _under.opacity = smoke ? 1 : 0.2;
    _under.frame = place;
    _clip.position = place.origin;
    _over.bounds = (CGRect){CGPointZero, place.size};   // not its frame: that undoes the smoke's slide
    _over.position = CGPointZero;
    if (smoke) {   // the whole width shows and the smoke slides along under it
        [_clip removeAnimationForKey:@"sgr.go"];
        _clip.bounds = CGRectMake(0, 0, place.size.width, tall);
        if (![_over animationForKey:@"sgr.go"]) _over.transform = CATransform3DMakeTranslation(place.size.width * (_share - 1), 0, 0);
    } else if (![_clip animationForKey:@"sgr.go"]) _clip.bounds = CGRectMake(0, 0, place.size.width * _share, tall);
    if (!smoke) {
        [_over removeAnimationForKey:@"sgr.go"];
        _over.transform = CATransform3DIdentity;
    }
    if (fuse) {
        if (!CGSizeEqualToSize(_cord.bounds.size, place.size)) {
            _cord.contents = (id)[self cordOf:place.size].CGImage;
            _cord.frame = (CGRect){CGPointZero, place.size};
        }
        _fuse.position = CGPointMake(place.size.width, place.origin.y);
        if (![_fuse animationForKey:@"sgr.go"]) [self burnAt:_share];
    }
}

- (void)makeFuse {
    _fuse = leaf(self.layer);
    _fuse.anchorPoint = CGPointMake(1, 0);
    _fuse.masksToBounds = YES;
    _cord = leaf(_fuse);
    _spark = leaf(self.layer);
    _spark.anchorPoint = CGPointMake(0.5, 0.5);
    _spark.bounds = CGRectMake(0, 0, 26, 26);
    _spark.contents = (id)sparkGlow().CGImage;
    _sparks = [CAEmitterLayer layer];
    _sparks.emitterShape = kCAEmitterLayerPoint;
    _sparks.emitterPosition = CGPointMake(13, 13);
    _sparks.renderMode = kCAEmitterLayerAdditive;
    CAEmitterCell *cell = [CAEmitterCell emitterCell];
    cell.contents = (id)sparkBit().CGImage;
    cell.birthRate = 34;
    cell.lifetime = 0.42;
    cell.lifetimeRange = 0.2;
    cell.velocity = 46;
    cell.velocityRange = 30;
    cell.emissionLongitude = -M_PI * 0.62;   // up and back, over what has burnt
    cell.emissionRange = M_PI * 0.55;
    cell.yAcceleration = 150;
    cell.scale = 0.42;
    cell.scaleRange = 0.25;
    cell.scaleSpeed = -0.7;
    cell.alphaSpeed = -2.2;
    _sparks.emitterCells = @[cell];
    _sparks.birthRate = 0;
    [_spark addSublayer:_sparks];
    // the flame is never quite still
    CAKeyframeAnimation *flicker = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    flicker.values = @[@1, @1.16, @0.92, @1.1, @0.97, @1];
    flicker.duration = 0.55;
    flicker.repeatCount = HUGE_VALF;
    flicker.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 30);
    [_spark addAnimation:flicker forKey:@"sgr.flicker"];
}

- (UIImage *)cordOf:(CGSize)size {   // a braided white cord, 3 points thick
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGFloat mid = size.height / 2;
        [[UIColor colorWithWhite:1 alpha:0.92] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, mid - 1.5, size.width, 3) cornerRadius:1.5] fill];
        CGContextSetBlendMode(context.CGContext, kCGBlendModeDestinationOut);
        [[UIColor colorWithWhite:0 alpha:0.45] setStroke];
        for (CGFloat x = 1; x < size.width; x += 4) {
            UIBezierPath *twist = [UIBezierPath bezierPath];
            [twist moveToPoint:CGPointMake(x, mid + 1.5)];
            [twist addLineToPoint:CGPointMake(x + 2, mid - 1.5)];
            twist.lineWidth = 0.7;
            [twist stroke];
        }
    }];
}

// Where the fuse stands: the cord from there to the end, the spark at it.
- (void)burnAt:(double)share {
    CGFloat width = self.bounds.size.width, tall = _cord.bounds.size.height;
    _fuse.bounds = CGRectMake(width * share, 0, width * (1 - share), tall);
    _spark.position = CGPointMake(width * share, _fuse.position.y + tall / 2);
}

- (void)burnFrom:(double)share in:(double)seconds {
    if (!_fuse) return;
    [_fuse removeAnimationForKey:@"sgr.go"];
    [_spark removeAnimationForKey:@"sgr.go"];
    [self burnAt:share];
    BOOL burns = seconds > 0 && share < 1 && !SGRReduceMotion();
    if (burns != _burns) {
        _burns = burns;
        _sparks.birthRate = burns ? 1 : 0;
        SGTrace(@"lucid", @"fuse %p: %@ at %.2f, %.0f s left", self, burns ? @"burns" : @"an ember", share, seconds);
        _spark.opacity = burns ? 1 : 0.55;   // an ember while it stands
    }
    if (seconds <= 0) return;
    CGFloat width = self.bounds.size.width, tall = _cord.bounds.size.height;
    CABasicAnimation *cord = [CABasicAnimation animationWithKeyPath:@"bounds"];
    cord.toValue = @(CGRectMake(width, 0, 0, tall));
    CABasicAnimation *spark = [CABasicAnimation animationWithKeyPath:@"position"];
    spark.toValue = @(CGPointMake(width, _spark.position.y));
    for (CABasicAnimation *go in @[cord, spark]) {
        go.duration = seconds;
        go.fillMode = kCAFillModeForwards;
        go.removedOnCompletion = NO;
        go.preferredFrameRateRange = CAFrameRateRangeMake(8, 30, 15);
    }
    [_fuse addAnimation:cord forKey:@"sgr.go"];
    [_spark addAnimation:spark forKey:@"sgr.go"];
}
- (void)goFrom:(double)share in:(double)seconds {   // seconds 0: stands there
    _share = isfinite(share) ? held(share) : 0;
    [self layoutIfNeeded];
    CGFloat tall = _under.bounds.size.height, width = self.bounds.size.width;
    [_clip removeAnimationForKey:@"sgr.go"];
    if (SGRLucidNow()->bar == SGRLucidBarSmoke) {
        [_over removeAnimationForKey:@"sgr.go"];
        _over.transform = CATransform3DMakeTranslation(width * (_share - 1), 0, 0);
        if (seconds <= 0 || width < 10) return;
        CABasicAnimation *go = [CABasicAnimation animationWithKeyPath:@"transform"];
        go.toValue = @(CATransform3DIdentity);
        go.duration = seconds;
        go.fillMode = kCAFillModeForwards;
        go.removedOnCompletion = NO;
        go.preferredFrameRateRange = CAFrameRateRangeMake(8, 30, 15);
        [_over addAnimation:go forKey:@"sgr.go"];
        return;
    }
    _clip.bounds = CGRectMake(0, 0, width * _share, tall);
    if (SGRLucidNow()->bar == SGRLucidBarFuse && width >= 10) [self burnFrom:_share in:seconds];
    if (seconds <= 0 || width < 10) return;
    CABasicAnimation *go = [CABasicAnimation animationWithKeyPath:@"bounds"];
    go.toValue = @(CGRectMake(0, 0, width, tall));
    go.duration = seconds;
    go.fillMode = kCAFillModeForwards;
    go.removedOnCompletion = NO;
    go.preferredFrameRateRange = CAFrameRateRangeMake(8, 30, 15);   // a point takes most of a second
    [_clip addAnimation:go forKey:@"sgr.go"];
}
- (void)drag:(UITouch *)touch done:(BOOL)done {
    double share = held([touch locationInView:self].x / MAX(1, self.bounds.size.width));
    [self goFrom:share in:0];
    if (_dragged) _dragged(share, done);
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return CGRectContainsPoint(CGRectInset(self.bounds, -10, -4), point); }
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { [self drag:touch done:NO]; return YES; }
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { [self drag:touch done:NO]; return YES; }
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { [self drag:touch done:YES]; }
- (void)accessibilityIncrement { if (_dragged) _dragged(held(_share + 0.05), YES); }
- (void)accessibilityDecrement { if (_dragged) _dragged(held(_share - 0.05), YES); }
@end

#pragma mark - the card

void SGRLucidSwap(SGRGlyphView *glyph, NSString *symbol, BOOL seen) {
    if ([glyph.symbol isEqualToString:symbol]) return;
    if (seen) {
        CATransition *fade = [CATransition animation];
        fade.duration = 0.14;
        [glyph.layer addAnimation:fade forKey:@"sgr.swap"];
    }
    [glyph setSymbol:symbol animated:NO];
}

@implementation SGRLucidCard {
    UIView *_front, *_back;
    CALayer *_plate, *_tint, *_shade, *_dark, *_rim, *_grab, *_line, *_lineGo;
    CALayer *_room, *_holder, *_cover, *_fade;      // the cover, scaled as one, in what it may be seen of
    CALayer *_backPlate, *_backRim, *_backCover;
    UIView *_small, *_full;                         // the bar's words, the player's
    UILabel *_smallTitle, *_smallArtist, *_artist, *_played, *_left, *_backTitle, *_backArtist;
    SGMarqueeLabel *_title;
    SGRGlyphButton *_smallPlay, *_play, *_heart, *_more, *_words, *_shuffle, *_devices, *_queue, *_turn;
    CALayer *_ring;
    SGRLucidSeek *_seek, *_backSeek;
    SGRLucidArt *_art;
    NSString *_uri;
    double _at, _length, _speed;
    CFTimeInterval _since;
    BOOL _paused, _liked, _scrubs, _rested, _open;
    double _wander;                                 // how far along its way the light is, in turns
    CFTimeInterval _wanders;                        // since when it moves, 0 standing
    double _turn1;                                  // seconds a turn takes
    CGSize _laid;
    BOOL _short;                                    // a strip over the queue: the rest of it takes no touch
    CGFloat _coverScale, _coverX, _coverY;          // the cover on the player, as the theme's page has it
    CGFloat _coverWas;
    SGRCoverMotionView *_motion;                    // the moving cover, its layer in the cover's: spun, cornered and faded with it
}

- (void)setMoves:(BOOL)moves {
    _moves = moves;
    _motion.idle = !moves;
}

- (SGRGlyphButton *)key:(NSString *)symbol size:(CGFloat)size name:(NSString *)name in:(UIView *)parent tap:(void (^)(SGRLucidCard *card))tap {
    SGRGlyphButton *key = [SGRGlyphButton buttonWithSymbol:symbol pointSize:size title:name];
    key.tintColor = UIColor.whiteColor;
    __weak SGRLucidCard *weakSelf = self;
    key.onTap = ^{ if (weakSelf) tap(weakSelf); };
    [parent addSubview:key];
    return key;
}

static UILabel *words(UIView *parent, CGFloat alpha) {
    UILabel *label = [UILabel new];
    label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:label];
    return label;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.accessibilityIdentifier = @"SGR.Lucid.Card";
    self.layer.anchorPoint = CGPointMake(0.5, 0);
    _front = [UIView new];
    _back = [UIView new];
    for (UIView *side in @[_back, _front]) {
        side.layer.doubleSided = NO;
        side.layer.allowsGroupOpacity = NO;
        [self addSubview:side];
    }
    _back.hidden = YES;

    _plate = leaf(_front.layer);
    _shade = leaf(_front.layer);               // the bar is quieter than the player
    _shade.backgroundColor = UIColor.blackColor.CGColor;
    _room = leaf(_front.layer);
    _holder = leaf(_room);
    _cover = leaf(_holder);
    _fade = leaf(_holder);
    // The view hangs on the card for a window, which it plays in; its layer is drawn as the cover is, on the bar and the
    // player, a disc's turn and a skip's way included (Customize > Player > Moving cover).
    _motion = [SGRCoverMotionView new];
    [_front insertSubview:_motion atIndex:0];
    _motion.host = _cover;
    _tint = leaf(_front.layer);
    _line = leaf(_front.layer);
    _lineGo = leaf(_line);
    _small = [UIView new];
    _full = [UIView new];
    for (UIView *face in @[_small, _full]) {
        face.layer.allowsGroupOpacity = NO;   // nothing on them overlaps, and a group of its own is a pass of its own
        face.layer.anchorPoint = CGPointZero;
        [_front addSubview:face];
    }
    _grab = leaf(_front.layer);
    _rim = leaf(_front.layer);
    _dark = leaf(_front.layer);
    for (CALayer *part in @[_plate, _cover, _tint, _shade, _dark]) {
        part.masksToBounds = YES;             // each a picture with corners and nothing in it: no pass for that either
        part.cornerCurve = kCACornerCurveContinuous;
    }
    _cover.contentsGravity = kCAGravityResizeAspectFill;
    _cover.minificationFilter = kCAFilterTrilinear;
    _line.masksToBounds = YES;
    _line.cornerRadius = 1;
    _line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    _lineGo.backgroundColor = UIColor.whiteColor.CGColor;
    _dark.backgroundColor = UIColor.blackColor.CGColor;
    _grab.backgroundColor = [UIColor colorWithWhite:1 alpha:0.55].CGColor;

    _smallTitle = words(_small, 1);
    _smallArtist = words(_small, 0.62);
    _smallPlay = [self key:@"play.fill" size:20 name:@"Play" in:_small tap:^(SGRLucidCard *card) { [card.actions cardPlay]; }];

    _title = [SGMarqueeLabel new];
    _title.textColor = UIColor.whiteColor;
    [_full addSubview:_title];
    _artist = words(_full, 0.6);
    _played = words(_full, 0.55);
    _left = words(_full, 0.55);
    _left.textAlignment = NSTextAlignmentRight;
    _heart = [self key:SGRLikedSymbol(NO) size:22 name:@"Add to Liked Songs" in:_full tap:^(SGRLucidCard *card) { [card.actions cardLike]; }];
    _more = [self key:@"ellipsis" size:21 name:@"More" in:_full tap:^(SGRLucidCard *card) { [card.actions cardMore:card->_more]; }];
    _ring = leaf(_full.layer);
    SGRGlyphButton *previous = [self key:@"backward.fill" size:27 name:@"Previous track" in:_full tap:^(SGRLucidCard *card) { [card.actions cardSkip:NO]; }];
    SGRGlyphButton *next = [self key:@"forward.fill" size:27 name:@"Next track" in:_full tap:^(SGRLucidCard *card) { [card.actions cardSkip:YES]; }];
    previous.tag = 1, next.tag = 2;
    _play = [self key:@"play.fill" size:42 name:@"Play" in:_full tap:^(SGRLucidCard *card) { [card.actions cardPlay]; }];
    _words = [self key:@"quote.bubble" size:20 name:@"Lyrics" in:_full tap:^(SGRLucidCard *card) { [card.actions cardWords]; }];
    SGRLyricsHoldOn(_words);
    _shuffle = [self key:@"shuffle" size:19 name:@"Shuffle" in:_full tap:^(SGRLucidCard *card) { [card.actions cardShuffle]; }];
    _devices = [self key:@"airplayaudio" size:20 name:@"Devices" in:_full tap:^(SGRLucidCard *card) { [card.actions cardDevices]; }];
    _queue = [self key:@"rectangle.stack" size:20 name:@"Queue" in:_full tap:^(SGRLucidCard *card) { [card.actions cardQueue]; }];
    for (UIView *key in @[_words, _shuffle, _devices, _queue]) key.alpha = 0.62;

    _backPlate = leaf(_back.layer);
    _backPlate.masksToBounds = YES;
    _backPlate.cornerCurve = kCACornerCurveContinuous;
    _backCover = leaf(_back.layer);
    _backCover.masksToBounds = YES;
    _backCover.contentsGravity = kCAGravityResizeAspectFill;
    _backCover.minificationFilter = kCAFilterTrilinear;
    _backTitle = words(_back, 1);
    _backArtist = words(_back, 0.6);
    _wordsRoom = [UIView new];
    [_back addSubview:_wordsRoom];
    _turn = [self key:@"arrow.triangle.2.circlepath" size:20 name:@"Turn over" in:_back tap:^(SGRLucidCard *card) { [card.actions cardWords]; }];
    _backRim = leaf(_back.layer);

    __weak SGRLucidCard *weakSelf = self;
    void (^dragged)(double, BOOL) = ^(double share, BOOL done) { [weakSelf scrubbed:share done:done]; };
    _seek = [SGRLucidSeek new];
    _backSeek = [SGRLucidSeek new];
    _seek->_dragged = _backSeek->_dragged = dragged;
    [_full addSubview:_seek];
    [_back addSubview:_backSeek];
    [self dress];
    return self;
}

- (UIView *)moreKey { return _more; }

- (void)dress {
    const SGRLucidLook *look = SGRLucidNow();
    _smallTitle.font = SGRLucidFont(15, UIFontWeightSemibold);
    _smallArtist.font = SGRLucidFont(13, UIFontWeightMedium);
    _title.font = SGRLucidTitleFont(25);
    _artist.font = SGRLucidFont(16, UIFontWeightMedium);
    _played.font = _left.font = SGRMonospacedDigitsFont(SGRLucidFont(12, UIFontWeightMedium));
    _backTitle.font = SGRLucidFont(17, UIFontWeightSemibold);
    _backArtist.font = SGRLucidFont(15, UIFontWeightMedium);
    UIImage *rim = SGRLucidRim(look->corner), *tint = [self tintPicture];
    for (CALayer *layer in @[_rim, _backRim]) {
        layer.contents = (id)rim.CGImage;
        layer.contentsScale = rim.scale;
        layer.contentsCenter = CGRectMake(0.5 - 0.5 / rim.size.width, 0.5 - 0.5 / rim.size.height, 1 / rim.size.width, 1 / rim.size.height);
    }
    _tint.contents = (id)tint.CGImage;
    for (CALayer *part in @[_plate, _tint, _shade, _dark, _backPlate]) part.cornerRadius = look->corner;
    _backCover.cornerRadius = look->corner * 0.3;
    _ring.hidden = look->key == SGRLucidKeyBare;
    _ring.borderWidth = look->key == SGRLucidKeyRing ? 1.2 : 0;
    _ring.borderColor = [UIColor colorWithWhite:1 alpha:0.65].CGColor;
    _ring.backgroundColor = look->key == SGRLucidKeySolid ? UIColor.whiteColor.CGColor : nil;
    _play.tintColor = _play.glyph.tintColor = look->key == SGRLucidKeySolid ? [UIColor colorWithWhite:0.07 alpha:1] : UIColor.whiteColor;
    _play.glyph.transform = look->key == SGRLucidKeyBare ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.64, 0.64);
    _laid = CGSizeZero;
    [self setNeedsLayout];
    [_seek setNeedsLayout];
    [_backSeek setNeedsLayout];
    [self spin];
    [self wander];
}

- (UIImage *)tintPicture {
    static UIImage *made;
    if (!made) made = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 160)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        for (int y = 0; y < 160; y++) {
            CGFloat t = y / 159.0;
            [[UIColor colorWithRed:mix(0x26, 0x14, t) / 255 green:mix(0x27, 0x15, t) / 255 blue:mix(0x2B, 0x18, t) / 255 alpha:1] setFill];
            [context fillRect:CGRectMake(0, y, 4, 1)];
        }
    }];
    return made;
}

// Once for a size: nothing here changes while the card moves.
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    if (CGSizeEqualToSize(size, _laid) || size.width < 100) return;
    _laid = size;
    const SGRLucidLook *look = SGRLucidNow();
    CGFloat w = size.width, h = size.height;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (UIView *side in @[_front, _back]) {
        side.bounds = (CGRect){CGPointZero, size};
        side.layer.position = CGPointMake(w / 2, h / 2);
    }
    CGRect all = (CGRect){CGPointZero, size};
    for (CALayer *part in @[_plate, _tint, _shade, _dark, _rim, _backPlate, _backRim]) part.bounds = all;

    // The player: drawn for 370 x 778; what a taller phone has over goes between the rows, a shorter one's comes off the cover
    // Filling the screen its rows stand where the smaller card had them; only the cover goes on to the edges and the top.
    CGFloat edge = self.edge, top = self.top, foot0 = h - edge, tall = foot0 - top, in = w - 2 * edge;
    CGFloat over = tall - (778 + in - 370), y = in - 370 + top;
    BOOL framed = look->cover != SGRLucidCoverFull || over < -40;
    CGFloat side = framed ? MIN(0.8, (tall - 400) / w) : 1, give = MAX(0, over);
    CGFloat foot = over < 0 ? over : 0;   // everything under the cover moves up by it
    // A card taller than it was drawn for spread its rows over the room, far apart (the owner, 2026-12-20: "a lot of
    // exposed space"). They stand together from the foot now and the cover takes what is over: a full one grows past
    // the card's sides, centred, a framed one up to 0.88 of the width.
    BOOL packed = over > 0;
    CGFloat rowY = foot0 - 84, keysY = rowY - 80, line = keysY - 84, titleY = line - 82;
    if (!packed) titleY = 388 + y + foot;
    if (!framed && (packed || top > 0)) side = packed && edge > 0 ? SGRLucidCoverSide(size) : MAX(1, MIN(1.35, (titleY - 14) / w));
    if (packed && framed) side = MAX(side, MIN(0.88, (titleY - top - 24 - 34) / w));
    _coverScale = side;
    if (_coverWas != side) {
        _coverWas = side;
        [self wander];
    }
    _coverX = (w - side * w) / 2;
    _coverY = framed ? (look->cover == SGRLucidCoverFull ? 34 : 34 + MAX(0, 16 + give * 0.2)) : 0;
    if (packed && framed) _coverY = 34 + MAX(0, floor((titleY - top - 24 - 34 - side * w) / 2));
    if (framed) _coverY += top;
    _room.mask = nil;
    _room.bounds = CGRectMake(0, 0, w, framed ? _coverY + side * w * 1.4 : w * side);
    // a cover grown past the card's sides is cut to them, as the card's own corners
    _room.masksToBounds = side > 1 || (edge > 0 && !framed);
    _room.cornerRadius = _room.masksToBounds ? look->corner : 0;
    _holder.bounds = CGRectMake(0, 0, w, w);
    _cover.bounds = CGRectMake(0, 0, w, w);
    _cover.anchorPoint = CGPointMake(0.5, 0.5);
    _cover.position = CGPointMake(w / 2, w / 2);
    [_motion fitHost];
    _fade.frame = CGRectMake((w - w / MAX(1, side)) / 2, w * 0.58, w / MAX(1, side), w * 0.42 + 1);   // the card's width, whatever the cover grew to: it is the card's light
    _fade.hidden = framed;
    y += foot;

    _small.bounds = CGRectMake(0, 0, in, kSmall);
    _full.bounds = all;
    _small.layer.position = CGPointMake(edge, 0);
    _full.layer.position = CGPointZero;
    placed(_smallTitle, CGRectMake(68, 15, in - 68 - 66, 19));
    placed(_smallArtist, CGRectMake(68, 34, in - 68 - 66, 18));
    _smallPlay.frame = CGRectMake(in - 58, 12, 44, 44);
    CGFloat lineTall = look->smokeLine ? 16 : 2, lineWide = in - 2 * kLineIn;
    _line.frame = CGRectMake(edge + kLineIn, kSmall - 1 - lineTall / 2, lineWide, lineTall);
    _line.cornerRadius = look->smokeLine ? 0 : 1;
    _line.backgroundColor = look->smokeLine ? nil : [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    _line.contents = look->smokeLine ? (id)trackOf(lineWide, 2, lineTall).CGImage : nil;
    _line.contentsScale = UIScreen.mainScreen.scale;
    _lineGo.backgroundColor = look->smokeLine ? nil : UIColor.whiteColor.CGColor;
    _lineGo.contents = look->smokeLine ? (id)smokeOf(lineWide, 2, lineTall).CGImage : nil;
    _lineGo.contentsScale = UIScreen.mainScreen.scale;

    CGFloat a = y + give * 0.12, b = y + give * 0.3, c = y + give * 0.55, d = y + give * 0.9;
    if (packed) a = titleY - 388, b = line - 483.5, c = keysY - 584, d = rowY - 690;
    placed(_title, CGRectMake(24, 388 + a, w - 24 - 112, 36));
    placed(_artist, CGRectMake(24, 424 + a, w - 24 - 112, 22));
    _heart.frame = CGRectMake(w - 102, 396 + a, 44, 44);
    _more.frame = CGRectMake(w - 57, 396 + a, 44, 44);
    _seek.frame = CGRectMake(24, (look->bar == SGRLucidBarWave ? 469 : 483.5) - 17 + b, w - 48, 34);
    _played.frame = CGRectMake(24, 494 + b, 80, 18);
    _left.frame = CGRectMake(w - 104, 494 + b, 80, 18);
    CGFloat middle = 584 + c;
    for (UIView *key in _full.subviews) {
        if (key.tag == 1) key.frame = CGRectMake(44, middle - 33, 66, 66);
        if (key.tag == 2) key.frame = CGRectMake(w - 110, middle - 33, 66, 66);
    }
    _play.frame = CGRectMake(w / 2 - 36, middle - 36, 72, 72);
    _ring.frame = _play.frame;
    _ring.cornerRadius = 36;
    NSArray<UIView *> *row = @[_words, _shuffle, _devices, _queue];
    for (NSUInteger i = 0; i < row.count; i++) row[i].frame = CGRectMake(30 + (w - 60 - 48) * i / 3, 690 + d, 48, 44);
    _grab.frame = CGRectMake((w - 30) / 2, top + 9, 30, 3.5);
    _grab.cornerRadius = 1.75;

    _backCover.frame = CGRectMake(22, top + 24, 48, 48);
    _backTitle.frame = CGRectMake(82, top + 27, w - 104, 21);
    _backArtist.frame = CGRectMake(82, top + 49, w - 104, 19);
    _wordsRoom.frame = CGRectMake(0, top + 88, w, tall - 88 - 92);
    _turn.frame = CGRectMake(w - 60, foot0 - 68, 44, 44);
    _backSeek.frame = CGRectMake(22, foot0 - 63, w - 22 - 76, 34);
    [CATransaction commit];
    [self showTime:_at of:_length speed:_speed];
}

#pragma mark what it shows

- (void)show:(SPTPlayerTrack *)track {
    NSString *uri = SGURIString(track.URI), *title = SGRLucidTitle(track), *artist = SGRLucidArtist(track);
    _track = track;
    if (![_smallTitle.text ?: @"" isEqualToString:title ?: @""]) _smallTitle.text = _title.text = _backTitle.text = title;
    if (![_smallArtist.text ?: @"" isEqualToString:artist ?: @""]) _smallArtist.text = _artist.text = _backArtist.text = artist;
    self.accessibilityLabel = title;
    BOOL same = uri == _uri || [uri isEqualToString:_uri];
    if (same && _art) return;
    if (!same) {
        _uri = [uri copy];
        _art = nil;
        _seek->_seed = uri.hash;
        [_seek setNeedsLayout];
        [self wear:SGRLucidNoArt()];
    }
    if (!track) return;
    __weak SGRLucidCard *weakSelf = self;
    SGRLucidLoadArt(track, ^(SGRLucidArt *art) {
        SGRLucidCard *card = weakSelf;
        if (!card || ![card->_uri isEqualToString:uri]) return;
        card->_art = art;
        [card wear:art];
        if (card.artCame) card.artCame(card);
    });
}

- (void)wear:(SGRLucidArt *)art {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _cover.contents = _backCover.contents = (id)art.cover.CGImage;
    _cover.backgroundColor = art.cover ? nil : [UIColor colorWithWhite:1 alpha:0.08].CGColor;
    _plate.contents = _backPlate.contents = (id)art.light.CGImage;
    _fade.contents = (id)art.fade.CGImage;
    [CATransaction commit];
}

- (SGRLucidArt *)art { return _art; }

// The light wanders over the open player while the song plays: the part of the picture that shows moves over it, which the
// render server does by itself. The fade over the cover's foot goes along sideways, so the two never part; up and down only
// where no cover runs into the light.
- (CGRect)lightAt:(double)turn {
    if (SGRLucidNow()->drift <= 0) return CGRectMake(0, 0, 1, 1);
    double a = turn * 2 * M_PI, x = 0.2 + 0.2 * sin(a);
    return _coverScale >= 1 ? CGRectMake(x, 0, 0.6, 1) : CGRectMake(x, 0.15 + 0.15 * sin(2 * a + 1), 0.6, 0.7);
}

- (void)wander {
    CGFloat drift = SGRLucidNow()->drift;
    BOOL goes = _open && !_paused && drift > 0 && !SGRReduceMotion();
    NSArray<CALayer *> *lit = @[_plate, _fade];
    if (_wanders) _wander = fmod(_wander + (CACurrentMediaTime() - _wanders) / _turn1, 1);
    _wanders = goes ? CACurrentMediaTime() : 0;
    _turn1 = 44 - 34 * drift;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CALayer *layer in lit) {
        layer.contentsRect = [self lightAt:_wander];
        [layer removeAnimationForKey:@"sgr.wander"];
        if (!goes) continue;
        NSMutableArray<NSValue *> *way = [NSMutableArray array];
        for (int i = 0; i <= 72; i++) [way addObject:@([self lightAt:_wander + i / 72.0])];
        CAKeyframeAnimation *move = [CAKeyframeAnimation animationWithKeyPath:@"contentsRect"];
        move.values = way;
        move.duration = _turn1;
        move.repeatCount = HUGE_VALF;
        move.removedOnCompletion = NO;
        move.preferredFrameRateRange = CAFrameRateRangeMake(15, 60, 30);
        [layer addAnimation:move forKey:@"sgr.wander"];
    }
    [CATransaction commit];
}

- (void)forgetArt {
    _art = nil;
    [self show:_track];
}

- (BOOL)seen:(UIView *)face { return _rested && self.userInteractionEnabled && face.userInteractionEnabled && face.layer.opacity > 0.9; }

- (void)showPaused:(BOOL)paused {
    _paused = paused;
    for (SGRGlyphButton *key in @[_play, _smallPlay]) {
        SGRLucidSwap(key.glyph, paused ? @"play.fill" : @"pause.fill", [self seen:key.superview]);
        key.accessibilityLabel = paused ? @"Play" : @"Pause";
        [key setNeedsLayout];
    }
    [self spin];
    if (paused == (_wanders != 0)) [self wander];
}

// The disc turns by itself; paused, it stops where it is.
- (void)spin {
    BOOL turns = SGRLucidNow()->cover == SGRLucidCoverDisc && !SGRReduceMotion();
    CABasicAnimation *had = (CABasicAnimation *)[_cover animationForKey:@"sgr.spin"];
    if (!turns) {
        [_cover removeAnimationForKey:@"sgr.spin"];
        _cover.speed = 1, _cover.timeOffset = _cover.beginTime = 0;
        return;
    }
    if (!had) {
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.byValue = @(2 * M_PI);
        spin.duration = 14;
        spin.repeatCount = HUGE_VALF;
        spin.removedOnCompletion = NO;
        [_cover addAnimation:spin forKey:@"sgr.spin"];
    }
    if (_paused && _cover.speed != 0) {
        CFTimeInterval now = [_cover convertTime:CACurrentMediaTime() fromLayer:nil];
        _cover.speed = 0;
        _cover.timeOffset = now;
    } else if (!_paused && _cover.speed == 0) {
        CFTimeInterval was = _cover.timeOffset;
        _cover.speed = 1, _cover.timeOffset = 0, _cover.beginTime = 0;
        _cover.beginTime = [_cover convertTime:CACurrentMediaTime() fromLayer:nil] - was;
    }
}

- (void)showShuffle:(BOOL)on liked:(BOOL)liked {
    _shuffle.alpha = on ? 1 : 0.62;
    _shuffle.accessibilityValue = on ? @"On" : @"Off";
    _liked = liked;
    SGRLucidSwap(_heart.glyph, SGRLikedSymbol(liked), [self seen:_full]);
    _heart.accessibilityLabel = liked ? @"In Liked Songs" : @"Add to Liked Songs";
    [_heart setNeedsLayout];
}

- (void)showTime:(double)seconds of:(double)length speed:(double)speed {
    _at = seconds, _length = length, _speed = speed;
    _since = CACurrentMediaTime();
    if (_scrubs || _laid.width < 100) return;
    double share = length > 0 ? held(seconds / length) : 0, left = speed > 0 && length > 0 ? MAX(0, length - seconds) / speed : 0;
    [_seek goFrom:share in:left];
    [_backSeek goFrom:share in:left];
    CGFloat w = _laid.width - 2 * (self.edge + kLineIn);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_lineGo removeAnimationForKey:@"sgr.go"];
    _lineGo.bounds = CGRectMake(0, 0, w, _line.bounds.size.height);
    _lineGo.position = CGPointMake(w * (share - 1), 0);
    if (left > 0) {
        CABasicAnimation *go = [CABasicAnimation animationWithKeyPath:@"position"];
        go.toValue = @(CGPointZero);
        go.duration = left;
        go.fillMode = kCAFillModeForwards;
        go.removedOnCompletion = NO;
        go.preferredFrameRateRange = CAFrameRateRangeMake(8, 30, 15);
        [_lineGo addAnimation:go forKey:@"sgr.go"];
    }
    [CATransaction commit];
    [self tickTime];
}

- (void)tickTime {
    if (_scrubs) return;
    double now = MIN(_length, _at + (CACurrentMediaTime() - _since) * _speed);
    [self sayTime:now];
}

- (void)sayTime:(double)seconds {
    NSString *played = clockOf(seconds), *left = _length > 0 ? [@"-" stringByAppendingString:clockOf(_length - floor(seconds))] : @"";
    if (![_played.text isEqualToString:played]) _played.text = played;
    if (![_left.text isEqualToString:left]) _left.text = left;
    _seek.accessibilityValue = played;
}

- (void)scrubbed:(double)share done:(BOOL)done {
    _scrubs = !done;
    [self sayTime:share * _length];
    if (!done) return;
    [self showTime:share * _length of:_length speed:_speed];
    [self.actions cardSeek:share];
}

#pragma mark where it stands

// The player stands still as its songs change (the owner, 2026-12-20): of a skip that is not the pages' only the cover goes
// anywhere. Its way from where it stands, about `middle` of it, `k` songs from the playing one; `wide` is its side.
static CATransform3D coverWay(SGRLucidSkip skip, CGFloat k, CGFloat wide, CGFloat card, CGPoint middle, CGFloat *show) {
    CGFloat far = MIN(1, fabs(k));
    CATransform3D way = CATransform3DIdentity;
    *show = 1;
    switch (skip) {
        case SGRLucidSkipMelt:
            way = CATransform3DMakeTranslation(k * wide * 0.16, 0, 0);
            *show = k < 0 ? 1 - eased(far * 1.15) : held((1 - far) * 2.2);
            break;
        case SGRLucidSkipZoom: {    // past the eye, the next one from the deep
            CGFloat scale = k < 0 ? 1 + far * 0.4 : 1 - far * 0.3;
            way = CATransform3DMakeScale(scale, scale, 1);
            *show = k < 0 ? 1 - eased(far * 1.3) : held((1 - far) * 1.8);
            break;
        }
        case SGRLucidSkipCube: {    // two sides of one block
            CATransform3D eye = CATransform3DIdentity;
            eye.m34 = -1 / 1100.0;
            way = CATransform3DTranslate(eye, 0, 0, -wide / 2);
            way = CATransform3DRotate(way, MAX(-1, MIN(1, k)) * M_PI_2, 0, 1, 0);
            way = CATransform3DTranslate(way, 0, 0, wide / 2);
            way = CATransform3DConcat(way, CATransform3DMakeScale(1, 1, 0.0001));   // flat again once drawn in depth, or it would cut through the rest
            *show = 1 - far * 0.45;
            break;
        }
        case SGRLucidSkipWheel: {   // round a hub under it
            CGFloat hub = wide * 1.5;
            way = CATransform3DTranslate(CATransform3DRotate(CATransform3DMakeTranslation(0, hub, 0), k * 0.8, 0, 0, 1), 0, -hub, 0);
            *show = held((1 - far) * 5);
            break;
        }
        default: way = CATransform3DMakeTranslation(k * (wide + (card - wide) / 2), 0, 0);   // slide: one after the other, as on a strip
    }
    return CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-middle.x, -middle.y, 0), way), CATransform3DMakeTranslation(middle.x, middle.y, 0));
}

// While covers pass one another they are cut to the card and run out at its foot by themselves; standing, the light drawn
// over the foot does the same without a mask. One picture for all the cards.
- (void)passes:(BOOL)on {
    const SGRLucidLook *look = SGRLucidNow();
    if (look->skip == SGRLucidSkipPages) on = NO;
    if (on == (_room.mask != nil) || _laid.width < 100) return;
    BOOL bled = _coverScale >= 1;
    _fade.hidden = on || !bled;
    if (!on) {
        _room.mask = nil;
        return;
    }
    static UIImage *shape;
    static NSString *made;
    CGSize size = _room.bounds.size;
    NSString *name = [NSString stringWithFormat:@"%@ %.1f %d", NSStringFromCGSize(size), look->corner, bled];
    if (![name isEqualToString:made]) {
        made = name;
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.opaque = NO;
        format.scale = 2;
        CGFloat corner = self.edge > 0 ? 0 : look->corner;   // covers pass on the open player, which has none
        shape = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            [UIColor.blackColor setFill];
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height + corner * 2) cornerRadius:corner] fill];
            if (!bled) return;
            for (CGFloat y = floor(size.height * 0.58); y < size.height; y += 0.5) {   // as the light's own (SGRLucid.m)
                [[UIColor colorWithWhite:0 alpha:1 - eased((y / size.height - 0.58) / 0.40)] setFill];
                UIRectFillUsingBlendMode(CGRectMake(0, y, size.width, 0.5), kCGBlendModeCopy);
            }
        }];
    }
    CALayer *mask = [CALayer layer];
    mask.frame = (CGRect){CGPointZero, size};
    mask.contents = (id)shape.CGImage;
    _room.mask = mask;
}

- (void)poseAt:(CGFloat)k out:(CGFloat)p fan:(CGFloat)q flip:(CGFloat)f size:(CGSize)size low:(CGFloat)low high:(CGFloat)high put:(SGRLucidPut)put {
    const SGRLucidLook *look = SGRLucidNow();
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, full = held(p), dealt = held(q) * full;
    CGFloat behind = MAX(0, k), depth = MIN(behind, 3);
    CGFloat show = k < -0.97 || k > 3.2 ? 0 : behind > 2 ? held(3 - behind) : 1;
    if (k > 0.5) show *= 1 - held(dealt * 3);
    // Edge to edge once it is out: its sides, corners and rim go with the way there, and come back over the queue.
    CGFloat edge = self.edge, wide = edge > 0 ? full * (1 - dealt) : 0, in = edge * (1 - wide), square = held((wide - 0.8) / 0.2);
    CGFloat stood = mix(low, 0, MIN(1, p)) + high * dealt;   // never past the top: its foot would leave the screen's
    CGFloat y = stood - depth * mix(6, 10.5, full) * (1 - dealt), scale = 1 - depth * 0.045, x = 0, turned = 0;
    if (k < 0) x = k * (size.width + 110), turned = k * 7 * M_PI / 180;
    CATransform3D place = CATransform3DMakeTranslation(x, y, 0);
    if (turned) place = CATransform3DRotate(place, turned, 0, 0, 1);
    place = CATransform3DScale(place, scale, scale, 1);
    show *= MIN(1, 1 - MIN(1, behind) + held(p * 5));   // in the bar the song stands alone; the ones behind it come as it opens
    CGFloat grey = held((behind - 0.5) / 0.4), dark = depth * 0.17 * (1 - dealt), stays = 1, seen = 1, aside = 0;
    if (look->skip != SGRLucidSkipPages) {
        CGFloat far = MIN(1, fabs(k));
        grey = dark = 0;
        place = CATransform3DMakeTranslation(0, stood, 0);
        show = held((1 - far) * 14);
        stays = k < 0 ? 1 - eased(far * 2) : 1;   // the upper of two fades, the lower is whole under it
        seen = held(1 - far * 2.1);               // one song's words at a time
        aside = k;
    }
    put(self.layer, @"transform", @(place));
    put(self.layer, @"opacity", @(show));

    // Over: each side turns by itself about the card's middle, and shows only its face.
    CATransform3D eye = CATransform3DIdentity;
    eye.m34 = -1 / 1500.0;
    BOOL turns = fabs(k) < 0.5;
    put(_front.layer, @"transform", @(CATransform3DRotate(eye, (turns ? f : 0) * M_PI, 0, 1, 0)));
    put(_back.layer, @"transform", @(CATransform3DRotate(eye, ((turns ? f : 0) - 1) * M_PI, 0, 1, 0)));

    CGFloat tall = mix(mix(kBar, h, full), kStrip, dealt);   // its foot stays where it stands as it opens
    NSValue *plate = @(CGRectMake(0, 0, w - 2 * in, tall)), *at = @(CGPointMake(in, 0)), *round = @(look->corner * (1 - square));
    for (CALayer *part in @[_plate, _tint, _shade, _rim, _dark]) {
        put(part, @"bounds", plate);
        if (edge > 0) put(part, @"position", at);
        if (edge > 0 && part != _rim) put(part, @"cornerRadius", round);
    }
    if (edge > 0) {
        put(_room, @"bounds", @(CGRectMake(in, 0, w - 2 * in, _room.bounds.size.height)));   // what is in it stays where it is
        put(_room, @"position", at);
        if (_room.masksToBounds) put(_room, @"cornerRadius", round);
        put(_backPlate, @"cornerRadius", round);
        put(_backRim, @"opacity", @(1 - square));
    }

    // How much of the player is on it: all by three tenths of the way, so what the finger holds is whole.
    CGFloat s = eased(p / 0.3) * (1 - eased(dealt / 0.75));   // the cover keeps inside the plate as that shortens
    CGFloat cover = mix(44 / w, _coverScale, s), cx = mix(edge + 12, _coverX, s), cy = mix(mix(12, 14, dealt), _coverY, s);
    BOOL disc = look->cover == SGRLucidCoverDisc, bled = _coverScale >= 1;
    CGFloat corner = mix(disc ? 22 : look->corner * 0.28, disc ? w * _coverScale / 2 : bled ? (edge > 0 ? 0 : look->corner) : look->corner * 0.5, s) / cover;
    CATransform3D stands = CATransform3DScale(CATransform3DMakeTranslation(cx, cy, 0), cover, cover, 1);
    CGFloat left = 1;
    if (aside && s > 0.5) stands = CATransform3DConcat(stands, coverWay(look->skip, k, w * cover, w, CGPointMake(cx + w * cover / 2, cy + w * cover / 2), &left));
    else if (aside) stands = CATransform3DConcat(stands, CATransform3DMakeTranslation(aside * 40, 0, 0)), left = seen;   // the bar's
    put(_holder, @"transform", @(stands));
    put(_cover, @"cornerRadius", @(corner));
    put(_fade, @"opacity", @(held((s - 0.5) / 0.5)));

    CGFloat on = 1 - grey;
    put(_plate, @"opacity", @(stays));
    put(_holder, @"opacity", @(left));
    put(_tint, @"opacity", @(grey));
    put(_shade, @"opacity", @(0.42 * (1 - s) * (1 - dealt) * stays));
    put(_rim, @"opacity", @(mix(0.35, 1, s) * stays * (1 - square)));
    put(_small.layer, @"opacity", @(held(1 - s * 9) * on));   // gone before the cover grows over it
    put(_small.layer, @"transform", @(CATransform3DMakeTranslation(0, 2 * dealt, 0)));
    put(_full.layer, @"opacity", @(held((s - 0.45) / 0.5) * on * (1 - held(dealt * 5))));
    put(_full.layer, @"transform", @(CATransform3DMakeTranslation(0, (1 - s) * 26, 0)));
    // The keys of two cards lie over one another and are the same: only what is the song's own changes between them.
    NSValue *beside = @(CATransform3DMakeTranslation(aside * 46, 0, 0));
    for (UIView *word in @[_title, _artist, _smallTitle, _smallArtist]) {
        put(word.layer, @"opacity", @(seen));
        put(word.layer, @"transform", beside);
    }
    for (UIView *own in @[_heart, _seek, _played, _left]) put(own.layer, @"opacity", @(stays));
    put(_grab, @"opacity", @(s * on));
    put(_line, @"opacity", @(fabs(k) < 0.5 ? held(1 - s * 12) : 0));
    put(_dark, @"opacity", @(dark));
}

// What can be touched, once it stands still.
- (void)restOut:(BOOL)out fan:(BOOL)fan flip:(BOOL)flip front:(BOOL)first {
    self.userInteractionEnabled = first;
    _rested = YES;
    _short = fan;
    BOOL open = out && first && !flip;
    if (open != _open) {
        _open = open;
        [self wander];
    }
    _small.userInteractionEnabled = !out || fan;
    _full.userInteractionEnabled = out && !fan && !flip;
    _front.userInteractionEnabled = !flip;   // its back is drawn over the other side's keys
    _back.hidden = !flip;
    _back.userInteractionEnabled = flip;
    self.accessibilityElementsHidden = !first;
    _title.held = !first || !out;
    _small.accessibilityElementsHidden = out && !fan;
    _full.accessibilityElementsHidden = !out || fan || flip;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return [super pointInside:point withEvent:event] && (!_short || point.y < kStrip); }
- (void)showBack { _back.hidden = NO; }
@end
