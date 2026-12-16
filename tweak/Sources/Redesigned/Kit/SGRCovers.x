// Cover art: see SGRCovers.h. Spotify draws every cover with one component, Encore's image view
// (Encore_MediaKit, id Encore.ImageView: an image view and a placeholder inside, or the picture in its own layer, trees
// out/map/01-home.tree), so one hook on its layout reaches Home, Search, Library, the pages and the now playing bar.
// The player's cover is its own (Player/PlayerArtwork.x) and is left to it.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "SGRCovers.h"
#import "SGRTokens.h"

#pragma mark - the setting

static NSString *themeName(void) {
    NSURL *file = [SGStyleFolder() URLByAppendingPathComponent:@"theme.json"];
    NSData *data = file ? [NSData dataWithContentsOfURL:file] : nil;
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [json isKindOfClass:NSDictionary.class] && [json[@"name"] isKindOfClass:NSString.class] ? json[@"name"] : @"";
}

static SGRCoversMode themeDefault(void) {
    NSArray<NSString *> *v = SGStyleVariable(@"--covers", NO) ?: SGStyleVariable(@"--covers", YES);
    if (v.count != 1) return SGRCoversShown;
    NSString *word = v[0].lowercaseString;
    if ([word isEqualToString:@"none"] || [word isEqualToString:@"hidden"]) return SGRCoversNone;
    if ([word isEqualToString:@"vinyl"] || [word isEqualToString:@"record"]) return SGRCoversVinyl;
    if ([word isEqualToString:@"characters"] || [word isEqualToString:@"text"]) return SGRCoversCharacters;
    if ([word isEqualToString:@"blocks"] || [word isEqualToString:@"pixels"]) return SGRCoversBlocks;
    return SGRCoversShown;
}

// The user's pick counts only under the theme it was made in.
static NSNumber *storedChoice(void) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id value = [store objectForKey:SGRKeyCovers];
    if (![value isKindOfClass:NSNumber.class]) return nil;
    NSString *under = [store stringForKey:SGRKeyCoversTheme] ?: @"";
    return [under isEqualToString:themeName()] ? @(MAX(0, MIN(4, [value integerValue]))) : nil;
}

static SGRCoversMode currentMode(void) {
    NSNumber *chosen = storedChoice();
    return chosen ? (SGRCoversMode)chosen.integerValue : themeDefault();
}

SGRCoversMode SGRCoversModeNow(void) {
    static SGRCoversMode mode;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        mode = SGRedesignedUI() ? currentMode() : SGRCoversShown;
        if (mode != SGRCoversShown) SGLog(@"covers: %@ (%@)", @[@"shown", @"vinyl", @"none", @"characters", @"blocks"][(NSUInteger)mode], storedChoice() ? @"chosen" : @"the theme's");
    });
    return mode;
}

SGModRow *SGRCoversRow(void) {
    NSArray *names = @[@"Covers", @"Vinyl", @"None", @"Dots", @"Blocks"];
    SGModRow *row = SGMenuRow(@"Cover art", names, ^NSString *{
        return names[(NSUInteger)currentMode()];
    }, ^(NSInteger index) {
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        [store setObject:@(MAX(0, MIN(4, index))) forKey:SGRKeyCovers];
        [store setObject:themeName() forKey:SGRKeyCoversTheme];
    });
    row.subtitle = @"Vinyl draws every cover as a record, None takes them away, Dots and Blocks draw them as a terminal would. The theme picks the default. Restart to apply";
    return row;
}

#pragma mark - the plate (None)

static UIColor *paletteColor(NSString *role, UIColor *fallback) {
    NSNumber *rgb = SGStylePalette()[role];
    if (!rgb) return fallback;
    uint32_t v = rgb.unsignedIntValue;
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
}

UIColor *SGRCoversPlateColor(void) {
    return paletteColor(@"surface-raised", [UIColor colorWithRed:0x1A / 255.0 green:0x1A / 255.0 blue:0x1C / 255.0 alpha:1]);
}

@interface SGRCoverPlate : UIView
@property (nonatomic, strong) UILabel *name;
@property (nonatomic, strong) UIImageView *glyph;
@property (nonatomic, strong) CALayer *fill;
@end

@implementation SGRCoverPlate
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        self.accessibilityIdentifier = @"spotifried-cover-plate";
        // On a layer of its own: a row a theme makes transparent clears the plate's background too, and the cover
        // showed through it (Library, 2026-12-10).
        _fill = [CALayer layer];
        _fill.backgroundColor = SGRCoversPlateColor().CGColor;
        [self.layer addSublayer:_fill];
        self.layer.borderColor = [paletteColor(@"text-secondary", UIColor.grayColor) colorWithAlphaComponent:0.45].CGColor;
        self.layer.zPosition = 900;
        _name = [UILabel new];
        _name.textColor = paletteColor(@"text", paletteColor(@"green", UIColor.whiteColor));   // a theme without a text role (Terminal) writes in its accent
        _name.numberOfLines = 3;
        _name.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_name];
        _glyph = [UIImageView new];
        _glyph.tintColor = paletteColor(@"text-secondary", [UIColor colorWithWhite:1 alpha:0.5]);
        _glyph.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_glyph];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fill.frame = b;
    [CATransaction commit];
    CGFloat side = MIN(b.size.width, b.size.height);
    self.layer.borderWidth = side >= 60 ? 1 : 0;
    CGFloat inset = round(MAX(8, side * 0.09));
    CGFloat size = round(MAX(12, MIN(30, side * 0.13)));
    UIFont *base = [UIFont systemFontOfSize:size weight:UIFontWeightBold];
    UIFont *font = SGStyleLaunchFont(@"Label", base);
    if (font.pointSize != size) font = [font fontWithSize:size];
    if (![_name.font isEqual:font]) _name.font = font;
    BOOL named = _name.text.length > 0 && side >= 60;
    _name.hidden = !named;
    _glyph.hidden = named;
    if (named) {
        CGSize fit = [_name sizeThatFits:CGSizeMake(b.size.width - inset * 2, b.size.height - inset * 2)];
        _name.frame = CGRectMake(inset, b.size.height - inset - fit.height, b.size.width - inset * 2, fit.height);
    } else {
        CGFloat g = round(side * 0.36);
        if (!_glyph.image) _glyph.image = [UIImage systemImageNamed:@"music.note"];
        _glyph.frame = CGRectMake((b.size.width - g) / 2, (b.size.height - g) / 2, g, g);
    }
}
@end

static char kPlateKey;

UIView *SGRCoversPlateIn(UIView *host, NSString *name) {
    SGRCoverPlate *plate = objc_getAssociatedObject(host, &kPlateKey);
    if (!plate) {
        plate = [SGRCoverPlate new];
        objc_setAssociatedObject(host, &kPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (plate.superview != host) [host addSubview:plate];
    else if (host.subviews.lastObject != plate) [host bringSubviewToFront:plate];
    if (!CGRectEqualToRect(plate.frame, host.bounds)) plate.frame = host.bounds;
    // the host's own rounding, or the picture's inside it (Encore rounds the image view, not itself)
    CGFloat radius = host.layer.cornerRadius;
    for (UIView *sub in host.subviews) if (sub != plate) radius = MAX(radius, sub.layer.cornerRadius);
    plate.layer.cornerRadius = MIN(radius, MIN(host.bounds.size.width, host.bounds.size.height) / 2);
    plate.layer.cornerCurve = host.layer.cornerCurve;
    plate.clipsToBounds = YES;
    NSString *text = name.length ? SGStyleLaunchTransform(@"Label", name) : nil;
    if (!(text == plate.name.text || [text isEqualToString:plate.name.text])) {
        plate.name.text = text;
        [plate setNeedsLayout];
    }
    return plate;
}

void SGRCoversRemovePlate(UIView *host) {
    UIView *plate = objc_getAssociatedObject(host, &kPlateKey);
    [plate removeFromSuperview];
    objc_setAssociatedObject(host, &kPlateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - the record (Vinyl)

// A black disc with grooves and a soft sheen, a hole in its middle the picture shows through as the label, and a
// spindle hole at the centre. Drawn as a layer of ours over the view, which is rounded into a circle. The whole picture
// is shrunk to the label, about the record's centre (0.95.11; before, the hole showed the middle of a full-size cover).
static const CGFloat kLabelShare = 0.5;   // the label's width as a share of the record's

@interface SGRVinylLayer : CALayer
@property (nonatomic) CGFloat drawnSide;
@property (nonatomic, strong) CALayer *picture;   // the label's picture, for an image view of ours
@end
@implementation SGRVinylLayer
@end

static char kVinylKey;

static void drawVinyl(SGRVinylLayer *vinyl, CGRect bounds) {
    CGFloat side = MIN(bounds.size.width, bounds.size.height);
    if (fabs(vinyl.drawnSide - side) < 0.5) return;
    vinyl.drawnSide = side;
    vinyl.sublayers = nil;
    CGPoint c = CGPointMake(CGRectGetMidX(bounds) - bounds.origin.x, CGRectGetMidY(bounds) - bounds.origin.y);
    CGFloat r = side / 2, label = r * kLabelShare;
    // the disc, with the label cut out
    UIBezierPath *ring = [UIBezierPath bezierPathWithArcCenter:c radius:r startAngle:0 endAngle:2 * M_PI clockwise:YES];
    [ring appendPath:[UIBezierPath bezierPathWithArcCenter:c radius:label startAngle:0 endAngle:2 * M_PI clockwise:NO]];
    CAShapeLayer *disc = [CAShapeLayer layer];
    disc.path = ring.CGPath;
    disc.fillRule = kCAFillRuleEvenOdd;
    disc.fillColor = [UIColor colorWithWhite:0.06 alpha:1].CGColor;
    [vinyl addSublayer:disc];
    // grooves: fine rings between the label and the rim, fewer on a small record
    NSInteger count = MAX(2, MIN(9, (NSInteger)(side / 14)));
    UIBezierPath *grooves = [UIBezierPath bezierPath];
    for (NSInteger i = 0; i < count; i++) {
        CGFloat gr = label + (r - label) * (0.18 + 0.74 * i / (CGFloat)MAX(1, count - 1));
        [grooves appendPath:[UIBezierPath bezierPathWithArcCenter:c radius:gr startAngle:0 endAngle:2 * M_PI clockwise:YES]];
    }
    CAShapeLayer *lines = [CAShapeLayer layer];
    lines.path = grooves.CGPath;
    lines.fillColor = nil;
    lines.strokeColor = [UIColor colorWithWhite:1 alpha:0.07].CGColor;
    lines.lineWidth = side >= 100 ? 1 : 0.5;
    [vinyl addSublayer:lines];
    // a sheen across the grooves, the light on a record
    CAGradientLayer *sheen = [CAGradientLayer layer];
    sheen.frame = CGRectMake(0, 0, bounds.size.width, bounds.size.height);
    sheen.colors = @[(id)[UIColor colorWithWhite:1 alpha:0.10].CGColor, (id)[UIColor colorWithWhite:1 alpha:0].CGColor,
                     (id)[UIColor colorWithWhite:1 alpha:0].CGColor, (id)[UIColor colorWithWhite:1 alpha:0.07].CGColor];
    sheen.locations = @[@0.15, @0.42, @0.58, @0.85];
    sheen.startPoint = CGPointMake(0, 0);
    sheen.endPoint = CGPointMake(1, 1);
    CAShapeLayer *sheenMask = [CAShapeLayer layer];
    sheenMask.path = ring.CGPath;
    sheenMask.fillRule = kCAFillRuleEvenOdd;
    sheen.mask = sheenMask;
    [vinyl addSublayer:sheen];
    // the label's edge and the spindle hole
    CAShapeLayer *edge = [CAShapeLayer layer];
    edge.path = [UIBezierPath bezierPathWithArcCenter:c radius:label startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath;
    edge.fillColor = nil;
    edge.strokeColor = [UIColor colorWithWhite:0 alpha:0.5].CGColor;
    edge.lineWidth = 1;
    [vinyl addSublayer:edge];
    CGFloat hole = MAX(1.5, r * 0.06);
    CAShapeLayer *spindle = [CAShapeLayer layer];
    spindle.path = [UIBezierPath bezierPathWithArcCenter:c radius:hole startAngle:0 endAngle:2 * M_PI clockwise:YES].CGPath;
    spindle.fillColor = [UIColor colorWithWhite:0.06 alpha:1].CGColor;
    spindle.strokeColor = [UIColor colorWithWhite:1 alpha:0.25].CGColor;
    spindle.lineWidth = 0.5;
    [vinyl addSublayer:spindle];
}

// Shrinks what `view` shows to the label. Its subviews by the layer's sublayerTransform, so Spotify's frames stay and a
// new picture follows by itself; through the key path, which leaves the turn the player puts in the same transform
// alone. A picture in the view's own layer by contentsRect. An image view's own contents are UIKit's to place, so its
// picture is drawn again on a layer of ours: the caller lays the view out again when the image changes.
static BOOL drawsItself(UIView *view) {
    return [view isKindOfClass:UIImageView.class] && !view.subviews.count;
}

static void shrinkPicture(UIView *view, SGRVinylLayer *vinyl, CGFloat scale) {
    CALayer *layer = view.layer;
    if (drawsItself(view)) {
        UIImage *image = ((UIImageView *)view).image;
        if (!vinyl.picture) {
            vinyl.picture = [CALayer layer];
            vinyl.picture.contentsGravity = kCAGravityResizeAspectFill;
            vinyl.picture.masksToBounds = YES;
            vinyl.picture.zPosition = 940;   // over the full-size picture, under the disc
        }
        CGFloat side = MIN(view.bounds.size.width, view.bounds.size.height) * scale;
        vinyl.picture.bounds = CGRectMake(0, 0, side, side);
        vinyl.picture.position = CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds));
        vinyl.picture.contents = (__bridge id)image.CGImage;
        if (vinyl.picture.superlayer != layer) [layer addSublayer:vinyl.picture];
        return;
    }
    [layer setValue:@(scale) forKeyPath:@"sublayerTransform.scale.x"];
    [layer setValue:@(scale) forKeyPath:@"sublayerTransform.scale.y"];
    CGFloat span = 1 / scale;
    layer.contentsRect = CGRectMake((1 - span) / 2, (1 - span) / 2, span, span);
}

static void undressVinyl(UIView *view) {
    SGRVinylLayer *vinyl = objc_getAssociatedObject(view, &kVinylKey);
    if (!vinyl) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [vinyl.picture removeFromSuperlayer];
    [vinyl removeFromSuperlayer];
    if (!vinyl.picture) {
        [view.layer setValue:@1 forKeyPath:@"sublayerTransform.scale.x"];
        [view.layer setValue:@1 forKeyPath:@"sublayerTransform.scale.y"];
        view.layer.contentsRect = CGRectMake(0, 0, 1, 1);
    }
    [CATransaction commit];
    objc_setAssociatedObject(view, &kVinylKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void SGRCoversDressVinyl(UIView *view, BOOL on) {
    if (!on) {
        undressVinyl(view);
        return;
    }
    // One record per cover: a Home tile dresses the box, whose image view the hook below may have dressed already, or
    // would dress later. Two would shrink the label twice.
    UIView *up = view.superview;
    for (NSInteger i = 0; up && i < 4; i++, up = up.superview) {
        if (objc_getAssociatedObject(up, &kVinylKey)) {
            undressVinyl(view);
            return;
        }
    }
    SGRVinylLayer *vinyl = objc_getAssociatedObject(view, &kVinylKey);
    CGRect b = view.bounds;
    CGFloat side = MIN(b.size.width, b.size.height);
    if (side < 1) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!vinyl) {
        SGForEachView(view, ^(UIView *inner) { if (inner != view) undressVinyl(inner); });
        vinyl = [SGRVinylLayer layer];
        vinyl.zPosition = 950;
        objc_setAssociatedObject(view, &kVinylKey, vinyl, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (vinyl.superlayer != view.layer) [view.layer addSublayer:vinyl];
    // the disc itself at full size, whatever the sublayers are scaled by (bounds and position: a frame under a
    // transform is not the layer's own size)
    BOOL scaled = !drawsItself(view);
    vinyl.bounds = CGRectMake(0, 0, b.size.width, b.size.height);
    vinyl.position = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b));
    vinyl.transform = scaled ? CATransform3DMakeScale(1 / kLabelShare, 1 / kLabelShare, 1) : CATransform3DIdentity;
    drawVinyl(vinyl, vinyl.bounds);
    shrinkPicture(view, vinyl, kLabelShare);
    view.layer.cornerRadius = side / 2;
    view.layer.cornerCurve = kCACornerCurveCircular;
    view.layer.masksToBounds = YES;
    [CATransaction commit];
}

#pragma mark - drawn covers (Dots, Blocks)

BOOL SGRCoversDrawn(void) {
    SGRCoversMode mode = SGRCoversModeNow();
    return mode == SGRCoversCharacters || mode == SGRCoversBlocks;
}

// A weak pointer an associated object can hold: a picture's view names the cover it is drawn over.
@interface SGRArtHost : NSObject
@property (nonatomic, weak) UIView *view;
@end
@implementation SGRArtHost
@end

// The drawing over a cover. Its class starts with SGR, so it is never taken for a cover itself.
@interface SGRArtView : UIImageView
@property (nonatomic, copy) NSString *key;   // what it shows: the picture, the mode and the size
@end
@implementation SGRArtView
@end

static char kArtKey, kArtHostKey, kArtRetryKey;

// --ink and --paper as the theme resolves them, else its text and base colours.
static void artColours(uint8_t ink[3], uint8_t paper[3]) {
    static uint8_t i[3] = {0x33, 0xFF, 0x66}, p[3] = {0, 0, 0};
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        uint8_t *into[2] = {i, p};
        NSArray *names = @[@"--ink", @"--paper"], *roles = @[@"text", @"base"];
        for (NSUInteger n = 0; n < 2; n++) {
            NSString *hex = [SGStyleVariable(names[n], NO) componentsJoinedByString:@""];
            unsigned long rgb = 0;
            if ([hex hasPrefix:@"#"] && hex.length == 7) rgb = strtoul(hex.UTF8String + 1, NULL, 16);
            else if (SGStylePalette()[roles[n]]) rgb = SGStylePalette()[roles[n]].unsignedLongValue;
            else continue;
            into[n][0] = (rgb >> 16) & 0xFF;
            into[n][1] = (rgb >> 8) & 0xFF;
            into[n][2] = rgb & 0xFF;
        }
    });
    memcpy(ink, i, 3);
    memcpy(paper, p, 3);
}

// The picture of a cover: the first image view's, or a layer's own contents, at most four levels in.
static CGImageRef pictureIn(UIView *view, NSInteger depth, UIImageView **holder) {
    if (depth > 4 || [view isKindOfClass:SGRArtView.class] || [view isKindOfClass:SGRCoverPlate.class] || view.hidden) return NULL;
    if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image.CGImage) {
        *holder = (UIImageView *)view;
        return ((UIImageView *)view).image.CGImage;
    }
    id contents = view.layer.contents;
    if (contents && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID()) return (__bridge CGImageRef)contents;
    for (UIView *sub in view.subviews) {
        CGImageRef found = pictureIn(sub, depth + 1, holder);
        if (found) return found;
    }
    return NULL;
}

// The picture at cols x rows, RGBA; NULL if it cannot be read.
static uint8_t *samples(CGImageRef picture, size_t cols, size_t rows) {
    uint8_t *px = calloc(cols * rows * 4, 1);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, cols, rows, 8, cols * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!c) { free(px); return NULL; }
    CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
    CGContextDrawImage(c, CGRectMake(0, 0, cols, rows), picture);
    // Spotify hands some covers over with their corners cut round: those are drawn a little larger, to fill the square
    if (px[3] < 128 && px[(cols * (rows / 2)) * 4 + 3] > 128) {
        CGFloat x = cols * 0.04, y = rows * 0.04;
        CGContextDrawImage(c, CGRectMake(-x, -y, cols + 2 * x, rows + 2 * y), picture);
    }
    CGContextRelease(c);
    return px;
}

static float lumAt(const uint8_t *px, size_t i) {
    return (0.2126f * px[i * 4] + 0.7152f * px[i * 4 + 1] + 0.0722f * px[i * 4 + 2]) / 255.0f;
}

static int byValue(const void *a, const void *b) {
    float x = *(const float *)a, y = *(const float *)b;
    return x < y ? -1 : x > y;
}

// A picture at one pixel a dot. Blocks keep its own colours; dots have the ink at four strengths, the ones between made by
// a 4x4 pattern, after its darkest and lightest twenty-fifths are cut off so a pale cover uses the whole range.
static UIImage *drawing(CGImageRef picture, CGFloat side, BOOL ownColours) {
    CGFloat dot = ownColours ? (side > 200 ? 3 : MAX(2, side / 60)) : side <= 40 ? 1.5 : 2;
    size_t n = (size_t)MAX(8, MIN(200, round(side / dot)));
    uint8_t *px = samples(picture, n, n);
    if (!px) return nil;
    uint8_t ink[3], paper[3];
    artColours(ink, paper);
    if (ownColours) {
        for (size_t i = 0; i < n * n; i++) {
            float a = px[i * 4 + 3] / 255.0f;
            for (int k = 0; k < 3; k++) px[i * 4 + k] = (uint8_t)(px[i * 4 + k] + paper[k] * (1 - a));   // premultiplied over the paper
            px[i * 4 + 3] = 255;
        }
    } else {
        static const uint8_t pattern[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
        float *lum = malloc(n * n * sizeof(float)), *sorted = malloc(n * n * sizeof(float));
        for (size_t i = 0; i < n * n; i++) lum[i] = lumAt(px, i);
        memcpy(sorted, lum, n * n * sizeof(float));
        qsort(sorted, n * n, sizeof(float), byValue);
        float low = sorted[(size_t)(n * n * 0.04)], high = MAX(low + 0.004f, sorted[(size_t)(n * n * 0.96)]);
        for (size_t i = 0; i < n * n; i++) {
            float v = powf(MAX(0, MIN(1, (lum[i] - low) / (high - low))), 0.9f);
            float step = MIN(1, floorf(v * 3 + (pattern[(i / n) % 4 * 4 + i % n % 4] + 0.5f) / 16) / 3);
            for (int k = 0; k < 3; k++) px[i * 4 + k] = (uint8_t)(paper[k] + (ink[k] - paper[k]) * step);
            px[i * 4 + 3] = 255;
        }
        free(lum);
        free(sorted);
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, n, n, 8, n * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGImageRef made = c ? CGBitmapContextCreateImage(c) : NULL;
    CGColorSpaceRelease(space);
    if (c) CGContextRelease(c);
    free(px);
    UIImage *image = made ? [UIImage imageWithCGImage:made] : nil;
    if (made) CGImageRelease(made);
    return image;
}

static NSCache<NSString *, UIImage *> *artCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [NSCache new];
        cache.countLimit = 200;
    });
    return cache;
}

static dispatch_queue_t artQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifyglass.covers.art", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

// ponytail: keyed by the CGImage's address; a freed picture's address reused for another the same size would show the old
// drawing until the next change. A content hash would rule it out at the cost of reading every picture. Terminal's covers
// (`SGRCoversDrawing`) are keyed by content since 0.99.1, as that happened there; this one runs on the main thread.
static NSString *artKey(CGImageRef picture, CGFloat side) {
    return [NSString stringWithFormat:@"%p-%zu-%d-%ld", picture, CGImageGetWidth(picture), SGRCoversModeNow() == SGRCoversBlocks, (long)round(side / 4) * 4];
}

// By what the picture shows, read at 8x8: Spotify reloads a list's covers when a Library filter is cleared, and the new
// pictures land on the freed ones' addresses, so `artKey` handed each row its neighbour's drawing (trace termart, 0.99.0).
static NSString *contentKey(CGImageRef picture, CGFloat side) {
    uint8_t *px = samples(picture, 8, 8);
    if (!px) return nil;
    uint64_t hash = 1469598103934665603ULL;
    for (size_t i = 0; i < 8 * 8 * 4; i++) hash = (hash ^ px[i]) * 1099511628211ULL;
    free(px);
    return [NSString stringWithFormat:@"c%016llx-%zux%zu-%d-%ld", hash, CGImageGetWidth(picture), CGImageGetHeight(picture), SGRCoversModeNow() == SGRCoversBlocks, (long)round(side / 4) * 4];
}

// Called off the main thread only (SGRTermArt's queue), where the 8x8 read costs little beside the drawing.
UIImage *SGRCoversDrawing(UIImage *picture, CGFloat side) {
    if (!picture.CGImage) return nil;
    NSString *key = contentKey(picture.CGImage, side);
    if (!key) return nil;
    UIImage *made = [artCache() objectForKey:key];
    SGTrace(@"termart", @"drawing %@ cached %d", key, made != nil);
    if (!made && (made = drawing(picture.CGImage, side, SGRCoversModeNow() == SGRCoversBlocks))) [artCache() setObject:made forKey:key];
    return made;
}

void SGRCoversDressArt(UIView *view, BOOL on) {
    SGRArtView *art = objc_getAssociatedObject(view, &kArtKey);
    if (!on) {
        [art removeFromSuperview];
        return;
    }
    CGFloat side = MIN(view.bounds.size.width, view.bounds.size.height);
    if (side < 12) return;
    if (!art) {
        art = [SGRArtView new];
        art.userInteractionEnabled = NO;
        art.accessibilityElementsHidden = YES;
        art.contentMode = UIViewContentModeScaleToFill;
        objc_setAssociatedObject(view, &kArtKey, art, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (art.superview != view) [view addSubview:art];
    else if (view.subviews.lastObject != art) [view bringSubviewToFront:art];
    if (!CGRectEqualToRect(art.frame, view.bounds)) art.frame = view.bounds;
    CGFloat radius = view.layer.cornerRadius;
    for (UIView *sub in view.subviews) if (sub != art) radius = MAX(radius, sub.layer.cornerRadius);
    art.layer.cornerRadius = MIN(radius, side / 2);
    art.layer.masksToBounds = YES;

    UIImageView *holder = nil;
    CGImageRef picture = pictureIn(view, 0, &holder);
    if (holder) {
        SGRArtHost *host = objc_getAssociatedObject(holder, &kArtHostKey) ?: [SGRArtHost new];
        host.view = view;
        objc_setAssociatedObject(holder, &kArtHostKey, host, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!picture) {
        // not loaded yet: the drawing waits, and looks again once if no image view will say so
        art.hidden = YES;
        art.key = nil;
        if (!holder && ![objc_getAssociatedObject(view, &kArtRetryKey) boolValue]) {
            objc_setAssociatedObject(view, &kArtRetryKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak UIView *weakView = view;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakView.window) SGRCoversDressArt(weakView, YES);
            });
        }
        return;
    }
    BOOL blocks = SGRCoversModeNow() == SGRCoversBlocks;
    NSString *key = artKey(picture, side);
    art.hidden = NO;
    if ([art.key isEqualToString:key] && art.image) return;
    art.key = key;
    art.layer.magnificationFilter = kCAFilterNearest;
    UIImage *made = [artCache() objectForKey:key];
    if (made) {
        art.image = made;
        return;
    }
    art.image = nil;
    art.backgroundColor = nil;
    CGImageRetain(picture);
    __weak SGRArtView *weakArt = art;
    dispatch_async(artQueue(), ^{
        UIImage *drawn = drawing(picture, side, blocks);
        CGImageRelease(picture);
        if (!drawn) return;
        [artCache() setObject:drawn forKey:key];
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([weakArt.key isEqualToString:key]) weakArt.image = drawn;
        });
    });
}

#pragma mark - Spotify's covers

typedef NS_ENUM(NSInteger, SGRCoverKind) { SGRCoverUnknown, SGRCoverSkip, SGRCoverSmall, SGRCoverLarge };
static char kKindKey, kShiftedKey, kFadedKey;

static const CGFloat kSmallCover = 72;   // a row's or a tile's picture; larger is a card's, a grid's or a header's

// Not a cover: the player's (its own code), one on its side (a Search category's tilted art), a picture ours already.
// Decided once per view; small or large is asked each pass (a cell can be reused at another size).
static SGRCoverKind kindOf(UIView *image) {
    CGSize size = image.bounds.size;
    CGFloat side = MIN(size.width, size.height);
    if (side < 16) return SGRCoverUnknown;   // not laid out yet: asked again on the next pass
    CGFloat aspect = size.width / MAX(1, size.height);
    if (aspect < 0.75 || aspect > 1.34) return SGRCoverSkip;
    NSNumber *skip = objc_getAssociatedObject(image, &kKindKey);
    if (!skip) {
        BOOL out = !CGAffineTransformIsIdentity(image.transform);
        for (UIView *v = image.superview; v && !out; v = v.superview) {
            NSString *name = NSStringFromClass(v.class);
            if ([name containsString:@"CoverArtTilt"] || [name containsString:@"CoverArtCell"] || [name hasPrefix:@"SGR"] || [name containsString:@"Canvas"]) out = YES;
            else if (!CGAffineTransformIsIdentity(v.transform) && v.bounds.size.width < 200) out = YES;
            if ([v isKindOfClass:UICollectionViewCell.class] || [v isKindOfClass:UITableViewCell.class]) break;
        }
        skip = @(out);
        objc_setAssociatedObject(image, &kKindKey, skip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (skip.boolValue) return SGRCoverSkip;
    return side > kSmallCover ? SGRCoverLarge : SGRCoverSmall;
}

// The name a large cover's plate shows: the first words in its card, else the card's accessibility label.
static NSString *firstWords(UIView *view, NSInteger depth) {
    if (depth > 8 || view.hidden || view.alpha < 0.01 || [view isKindOfClass:SGRCoverPlate.class]) return nil;
    if ([view isKindOfClass:UILabel.class] && ((UILabel *)view).text.length) return ((UILabel *)view).text;
    for (UIView *sub in view.subviews) {
        NSString *found = firstWords(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

static NSString *nameFor(UIView *image) {
    UIView *cell = image.superview;
    for (NSInteger i = 0; cell && i < 10 && ![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class]; i++) cell = cell.superview;
    if (![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class]) return nil;
    NSString *words = firstWords(cell, 0);
    if (words.length) return words;
    NSString *label = cell.accessibilityLabel;
    return label.length ? [label componentsSeparatedByString:@", "].firstObject : nil;
}

// A small cover's slot: the image view, or the box around it that is the same size (the shortcut tile's rounded box).
static UIView *slotOf(UIView *image) {
    UIView *slot = image;
    CGSize size = image.bounds.size;
    for (NSInteger i = 0; i < 2; i++) {
        UIView *up = slot.superview;
        if (!up || [up isKindOfClass:UICollectionViewCell.class] || [up isKindOfClass:UITableViewCell.class]) break;
        CGSize around = up.bounds.size;
        if (around.width > size.width + 16 || around.height > size.height + 16) break;
        slot = up;
    }
    return slot;
}

// The words beside a small cover move left into its place: the views just right of the slot at the level where it has
// neighbours, each shifted by the same amount. Trailing buttons further right stay where they are.
static void closeGap(UIView *slot) {
    NSHashTable *before = objc_getAssociatedObject(slot, &kShiftedKey);
    for (UIView *v in before) v.transform = CGAffineTransformIdentity;
    NSHashTable *shifted = [NSHashTable weakObjectsHashTable];
    UIView *branch = slot;
    for (NSInteger level = 0; level < 5 && branch.superview; level++) {
        UIView *parent = branch.superview;
        CGRect mine = branch.frame;
        NSMutableArray<UIView *> *right = [NSMutableArray array];
        CGFloat nearest = CGFLOAT_MAX;
        for (UIView *sib in parent.subviews) {
            if (sib == branch || sib.hidden || sib.alpha < 0.01) continue;
            CGRect f = sib.frame;
            if (CGRectGetMinX(f) < CGRectGetMaxX(mine) - 1) continue;
            if (CGRectGetMaxY(f) <= CGRectGetMinY(mine) || CGRectGetMinY(f) >= CGRectGetMaxY(mine)) continue;
            if (CGRectGetMinX(f) > CGRectGetMaxX(mine) + 28) continue;   // not adjacent: a trailing control
            [right addObject:sib];
            nearest = MIN(nearest, CGRectGetMinX(f));
        }
        if (right.count) {
            CGFloat dx = nearest - CGRectGetMinX(mine);
            for (UIView *v in right) {
                v.transform = CGAffineTransformMakeTranslation(-dx, 0);
                [shifted addObject:v];
            }
            break;
        }
        if ([parent isKindOfClass:UICollectionViewCell.class] || [parent isKindOfClass:UITableViewCell.class]) break;
        if (parent.bounds.size.width > slot.bounds.size.width * 1.5 && level > 0) break;
        branch = parent;
    }
    objc_setAssociatedObject(slot, &kShiftedKey, shifted, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void dressNone(UIView *image, SGRCoverKind kind) {
    UIView *slot = slotOf(image);
    if (kind == SGRCoverLarge) {
        if ([objc_getAssociatedObject(slot, &kFadedKey) boolValue]) {
            objc_setAssociatedObject(slot, &kFadedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(image, &kFadedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            slot.alpha = 1;
            image.alpha = 1;
            for (UIView *v in (NSHashTable *)objc_getAssociatedObject(slot, &kShiftedKey)) v.transform = CGAffineTransformIdentity;
            objc_setAssociatedObject(slot, &kShiftedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        SGRCoversPlateIn(image, nameFor(image));
        return;
    }
    SGRCoversRemovePlate(image);
    // The picture itself goes too, not only its slot: a slot around it is a box of Spotify's whose alpha setAlpha
    // below does not guard, and Spotify showing it again brought the cover back under words already moved onto it.
    BOOL first = ![objc_getAssociatedObject(image, &kFadedKey) boolValue];
    if (first) SGTrace(@"covers", @"none: faded %@ in %@, slot %@ a=%.2f", NSStringFromCGRect(image.frame), NSStringFromClass(image.superview.class),
                       slot == image ? @"is the image" : NSStringFromClass(slot.class), slot.alpha);
    objc_setAssociatedObject(slot, &kFadedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(image, &kFadedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (slot.alpha > 0.01) slot.alpha = 0;
    if (image.alpha > 0.01) image.alpha = 0;
    closeGap(slot);
}

static void dressVinyl(UIView *image) {
    // an artist's picture is already round: a person, not a record
    CGFloat side = MIN(image.bounds.size.width, image.bounds.size.height);
    for (UIView *sub in image.subviews) {
        if (sub.layer.cornerRadius < side / 2 - 1) continue;
        SGRCoversDressVinyl(image, NO);   // a record's view reused for an artist
        return;
    }
    SGRCoversDressVinyl(image, YES);
    // the box behind a small cover (a tile's) rounded with it, so no square corners show around the record
    UIView *slot = slotOf(image);
    if (slot != image) {
        CGFloat s = MIN(slot.bounds.size.width, slot.bounds.size.height);
        slot.layer.cornerRadius = s / 2;
        slot.layer.cornerCurve = kCACornerCurveCircular;
    }
}

%hook _TtCE15Encore_MediaKitO16EncoreFoundation6Encore9ImageView
- (void)layoutSubviews {
    %orig;
    UIView *image = (UIView *)self;
    SGRCoverKind kind = kindOf(image);
    if (kind == SGRCoverUnknown || kind == SGRCoverSkip) return;
    if (SGRCoversModeNow() == SGRCoversNone) dressNone(image, kind);
    else if (SGRCoversDrawn()) SGRCoversDressArt(image, YES);
    else dressVinyl(image);
}
// Spotify shows a cell's picture again on reuse: under None it stays out.
- (void)setAlpha:(CGFloat)alpha {
    if (alpha > 0.01 && [objc_getAssociatedObject(self, &kFadedKey) boolValue]) alpha = 0;
    %orig(alpha);
}
%end

// A drawn cover follows its picture: a cell reused for another song sets a new image without laying the cover out.
%hook UIImageView
- (void)setImage:(UIImage *)image {
    %orig;
    SGRArtHost *host = objc_getAssociatedObject(self, &kArtHostKey);
    if (host.view) SGRCoversDressArt(host.view, YES);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (SGRCoversModeNow() == SGRCoversShown) return;
    %init;
}
