#import "LucidPages.h"
#import "SGRLucid.h"
#import "LucidHero.h"
#import "LucidTabs.h"
#import "LucidMenu.h"
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRMusicIcons.h"
#import "Redesigned/Kit/SGRRegrid.h"

static const CGFloat kBand = 104;
static NSString *const kOptionChanged = @"SGTOptionChanged";   // the themes' pages' (App/Themes/Themes.h, a higher layer)
static char kFaceKey, kImageKey, kTitleKey, kArtKey, kHeartKey, kFootKey, kRowKey;

#pragma mark - pictures

// Liked Songs' picture, whatever the app's language calls it: violet at the top left, mint at the bottom right, its heart
// white in the middle.
BOOL SGRIsHeart(UIImage *image) {
    if (!image.CGImage) return NO;
    NSNumber *known = objc_getAssociatedObject(image, &kHeartKey);
    if (known) return known.boolValue;
    enum { N = 12 };
    uint8_t p[N * N * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(p, N, N, 8, N * 4, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGContextDrawImage(context, CGRectMake(0, 0, N, N), image.CGImage);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    const uint8_t *a = p + (N + 1) * 4, *b = p + ((N - 2) * N + N - 2) * 4, *m = p + (6 * N + 6) * 4;
    BOOL heart = a[2] > 170 && a[1] < 110 && a[0] < 150 && b[1] > 150 && b[2] > 150 && m[0] > 215 && m[1] > 215 && m[2] > 215;
    objc_setAssociatedObject(image, &kHeartKey, @(heart), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return heart;
}

// The cover's last quarter in a few pixels and darkened: stretched, it is the blur behind a name.
static UIImage *footOf(UIImage *image) {
    UIImage *foot = objc_getAssociatedObject(image, &kFootKey);
    if (foot || !image.CGImage) return foot;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    foot = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(16, 5) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationHigh);
        [image drawInRect:CGRectMake(0, -11, 16, 16)];
        [[UIColor colorWithWhite:0.04 alpha:0.5] setFill];
        UIRectFillUsingBlendMode(CGRectMake(0, 0, 16, 5), kCGBlendModeNormal);
    }];
    objc_setAssociatedObject(image, &kFootKey, foot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return foot;
}

// A cover that is only a sign, white on one flat colour (Local Files' folder): the wall draws it on its own dark.
static BOOL isSign(UIImage *image) {
    static char kSignKey;
    if (!image.CGImage) return NO;
    NSNumber *known = objc_getAssociatedObject(image, &kSignKey);
    if (known) return known.boolValue;
    enum { N = 16 };
    uint8_t p[N * N * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(p, N, N, 8, N * 4, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGContextDrawImage(context, CGRectMake(0, 0, N, N), image.CGImage);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    BOOL sign = YES;
    const uint8_t *first = p + (N + 1) * 4;
    for (int i = 1; sign && i < N - 1; i++) for (int edge = 0; edge < 4; edge++) {
        int x = edge == 0 ? i : edge == 1 ? i : edge == 2 ? 1 : N - 2, y = edge == 0 ? 1 : edge == 1 ? N - 2 : i;
        const uint8_t *q = p + (y * N + x) * 4;
        if (abs(q[0] - first[0]) + abs(q[1] - first[1]) + abs(q[2] - first[2]) > 24) { sign = NO; break; }
    }
    const uint8_t *m = p + (9 * N + 8) * 4;
    sign = sign && m[0] > 200 && m[1] > 200 && m[2] > 200 && first[0] + first[1] + first[2] < 560;
    objc_setAssociatedObject(image, &kSignKey, @(sign), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return sign;
}

// A category's cover comes in a tile as a square with rounded corners and nothing to its sides: the square alone.
static UIImage *squared(UIImage *image) {
    static char kSquareKey;
    CGFloat w = CGImageGetWidth(image.CGImage), h = CGImageGetHeight(image.CGImage);
    if (h < 8 || w < h * 1.15) return image;
    UIImage *square = objc_getAssociatedObject(image, &kSquareKey);
    if (square) return square;
    CGFloat side = floor(h * 0.92);
    CGImageRef cut = CGImageCreateWithImageInRect(image.CGImage, CGRectMake(floor((w - side) / 2), floor((h - side) / 2), side, side));
    square = [UIImage imageWithCGImage:cut scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(cut);
    objc_setAssociatedObject(image, &kSquareKey, square, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return square;
}

// One flat colour as a picture: the pages' light clears a view's own black (Home/PageBackgrounds.x).
static UIImage *flat(CGFloat white) {
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = YES;
    format.scale = 1;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 4) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithWhite:white alpha:1] setFill];
        UIRectFill(CGRectMake(0, 0, 4, 4));
    }];
}

// Black behind the list in place of the song's light, and the dark its keys stand on over what scrolls under them: `whole`
// of it as dark as it gets, then out over `out`.
static void blackPage(UICollectionView *list, BOOL on, CGFloat dark, CGFloat whole, CGFloat out) {
    static char kBackKey, kShadeKey;
    UIImageView *back = objc_getAssociatedObject(list, &kBackKey), *shade = objc_getAssociatedObject(list, &kShadeKey);
    // iOS 26's own edge is a black band as deep as the header, ending in a line, over the cover that stands under it: the
    // wall could not be seen whole (the owner's iPhone, 2026-12-20). The shade below is in its place.
    if (@available(iOS 26.0, *)) if (list.topEdgeEffect.hidden != on) list.topEdgeEffect.hidden = on;
    if (!on) {
        if (back && list.backgroundView == back) list.backgroundView = nil;
        shade.hidden = YES;
        return;
    }
    if (!back) {
        back = [[UIImageView alloc] initWithImage:flat(0)];
        objc_setAssociatedObject(list, &kBackKey, back, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.opaque = NO;
        format.scale = 1;
        CGFloat tall = whole + out;
        shade = [[UIImageView alloc] initWithImage:[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, tall) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            for (int y = 0; y < tall; y++) {
                CGFloat f = MAX(0, MIN(1, (tall - y) / out));
                [[UIColor colorWithWhite:0 alpha:dark * f * f * (3 - 2 * f)] setFill];
                UIRectFillUsingBlendMode(CGRectMake(0, y, 1, 1), kCGBlendModeCopy);
            }
        }]];
        objc_setAssociatedObject(list, &kShadeKey, shade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (list.backgroundView != back) list.backgroundView = back;
    shade.hidden = NO;
    if (list.superview && shade.superview != list.superview) [list.superview insertSubview:shade aboveSubview:list];
    CGRect frame = CGRectMake(0, list.frame.origin.y, list.bounds.size.width, MAX(list.window.safeAreaInsets.top, MIN(64, list.safeAreaInsets.top)) + whole + out);
    if (!CGRectEqualToRect(shade.frame, frame)) shade.frame = frame;
}

#pragma mark - Liked Songs' cover

// Spotify gives it a heart. The wall shows nine covers from it instead, taken from its own rows the last time it was open.
static NSString *likedPath(void) {
    return [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"lucid-liked.jpg"];
}
static UIImage *sg_liked;
static UIImage *likedCover(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ if (!sg_liked) sg_liked = [UIImage imageWithContentsOfFile:likedPath()]; });
    return sg_liked;
}

static NSString *const kLikedNameKey = @"spotifyglass.redesign.lucid.liked.name";
NSString *SGRLucidLikedName(void) { return [NSUserDefaults.standardUserDefaults stringForKey:kLikedNameKey]; }

void SGRLucidLikedRow(NSInteger row, UIImage *cover) {
    static NSMutableDictionary<NSNumber *, UIImage *> *rows;
    static BOOL drawn;
    if (drawn || !cover.CGImage || row < 0 || row > 40) return;
    if (!rows) rows = [NSMutableDictionary dictionary];
    if ([rows.allValues containsObject:cover]) return;
    rows[@(row)] = cover;
    if (rows.count < 9) return;
    drawn = YES;
    NSMutableArray<UIImage *> *nine = [NSMutableArray array];
    for (NSNumber *key in [rows.allKeys sortedArrayUsingSelector:@selector(compare:)]) if (nine.count < 9) [nine addObject:rows[key]];
    rows = nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.opaque = YES;
        format.scale = 1;
        UIImage *picture = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(600, 600) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationHigh);
            for (NSUInteger i = 0; i < 9; i++) [nine[i] drawInRect:CGRectMake((i % 3) * 200, (i / 3) * 200, 200, 200)];
        }];
        [UIImageJPEGRepresentation(picture, 0.9) writeToFile:likedPath() atomically:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            likedCover();
            sg_liked = picture;
            SGTrace(@"lucid", @"library: Liked Songs has its nine covers");
            [NSNotificationCenter.defaultCenter postNotificationName:SGRLucidLookChanged object:nil];
        });
    });
}

// The dark under a name at a cover's foot, stretched over any tile.
static UIImage *footShade(void) {
    static UIImage *shade;
    if (shade) return shade;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    format.scale = 1;
    shade = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(1, 128) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        for (int y = 0; y < 128; y++) {
            CGFloat f = MAX(0, (y / 127.0 - 0.30) / 0.60);
            f = MIN(1, f);
            [[UIColor colorWithWhite:0 alpha:0.88 * f * f * (3 - 2 * f)] setFill];
            UIRectFillUsingBlendMode(CGRectMake(0, y, 1, 1), kCGBlendModeCopy);
        }
    }];
    return shade;
}

UIImage *SGRLucidFootShade(void) { return footShade(); }

#pragma mark - the face

typedef NS_ENUM(NSInteger, SGRLucidShape) { SGRLucidRow, SGRLucidCover_, SGRLucidLine, SGRLucidCategory, SGRLucidEntry, SGRLucidSmall, SGRLucidWall, SGRLucidName };   // Name: words alone, large; Entry: a row of the library, the cover, the name and a line; Wall: the cover is the tile

@interface SGRLucidFace : UIView
@property (nonatomic) SGRLucidShape shape;
@property (nonatomic) CGFloat spare;   // left empty under it
@property (nonatomic, weak) UIImageView *source;
@property (nonatomic) BOOL atLeft;                      // of the wall: its words stand where the page's do
@property (nonatomic) BOOL adds;                        // a plus for its picture, its words quieter
- (void)showTitle:(NSString *)title line:(NSString *)line;
- (void)takeCover;
- (void)hold;
@property (nonatomic, readonly) int picture;             // 1: a cover, -1: only a sign (a heart, a folder), 0: not there yet
@end

@implementation SGRLucidFace {
    UIView *_body;
    UIImageView *_pane, *_rim, *_cover, *_foot;
    SGRGlyphView *_heart, *_plus;
    UILabel *_title, *_line;
    UIImage *_shown;
    UIImage *_waived;   // another's picture, shown as this one's after all: it had no other
    CALayer *_hair;
}

// The wall's tiles there are. One of them once kept another playlist's cover after its own had come (Local Files, 2026-12-20,
// one launch in five, not seen again): each is held to its view's picture as the list is laid out.
static NSHashTable<SGRLucidFace *> *sg_wall;

- (void)hold {
    if (_source.image != _shown) [self takeCover];
    if (_cover.image && _cover.image != _shown && _cover.image != likedCover()) _shown = nil, [self takeCover];
}

- (int)picture { return !_shown ? 0 : SGRIsHeart(_shown) || isSign(_shown) ? -1 : 1; }

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _body = [UIView new];
    _body.clipsToBounds = YES;
    _body.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_body];
    _pane = [UIImageView new];
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    _foot = [UIImageView new];
    _heart = [[SGRGlyphView alloc] initWithSymbol:SGRLikedSymbol(YES) pointSize:120 weight:UIImageSymbolWeightRegular];
    _heart.contentMode = UIViewContentModeScaleAspectFit;
    _heart.tintColor = [UIColor colorWithWhite:1 alpha:0.94];
    _plus = [[SGRGlyphView alloc] initWithSymbol:@"plus" pointSize:17 weight:UIImageSymbolWeightRegular];
    _plus.contentMode = UIViewContentModeCenter;
    _plus.tintColor = [UIColor colorWithWhite:1 alpha:0.7];
    _plus.hidden = YES;
    _title = [UILabel new];
    _line = [UILabel new];
    _rim = [UIImageView new];
    for (UIView *part in @[_pane, _cover, _foot, _heart, _plus, _title, _line, _rim]) [_body addSubview:part];
    _title.textColor = UIColor.whiteColor;
    _line.textColor = [UIColor colorWithWhite:1 alpha:0.66];
    _hair = [CALayer layer];
    _hair.backgroundColor = [UIColor colorWithWhite:1 alpha:0.16].CGColor;
    [self.layer addSublayer:_hair];
    [self dress];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dress) name:SGRLucidLookChanged object:nil];
    return self;
}

- (void)dress {
    CGFloat radius = [self radius];
    if (_shape == SGRLucidWall) [self takeCover];   // Liked Songs may have its covers now
    UIEdgeInsets caps = UIEdgeInsetsMake(radius + 3, radius + 3, radius + 3, radius + 3);
    _pane.image = [SGRLucidPane(radius) resizableImageWithCapInsets:caps resizingMode:UIImageResizingModeStretch];
    if (_shape == SGRLucidWall || _shape == SGRLucidCategory) {
        static UIImage *plain;
        _pane.image = plain ?: (plain = flat(0.085));
    }
    CGFloat edge = MAX(radius, 8) + 3;
    _rim.image = [SGRLucidRim(radius) resizableImageWithCapInsets:UIEdgeInsetsMake(edge, edge, edge, edge) resizingMode:UIImageResizingModeStretch];
    _body.layer.cornerRadius = radius;
    _title.font = _shape == SGRLucidSmall ? SGRLucidFont(15, UIFontWeightSemibold) : _shape == SGRLucidEntry ? SGRLucidFont(16.5, _adds ? UIFontWeightMedium : UIFontWeightSemibold) : SGRLucidTitleFont(_shape == SGRLucidCategory ? 28 : _shape == SGRLucidName ? 27 : _shape == SGRLucidWall ? (self.bounds.size.width > 300 ? 34 : 19) : 16);
    _line.font = SGRLucidFont(_shape == SGRLucidEntry ? 13.5 : 13, UIFontWeightMedium);
    _plus.hidden = !_adds;
    _title.textColor = [UIColor colorWithWhite:1 alpha:_adds ? 0.7 : 1];
    _line.textColor = [UIColor colorWithWhite:1 alpha:0.62];
    [self setNeedsLayout];
}

- (CGFloat)radius {
    return _shape == SGRLucidCategory || _shape == SGRLucidWall ? 0 : round(SGRLucidNow()->corner * 0.62);
}

- (void)setShape:(SGRLucidShape)shape {
    if (_shape == shape) return;
    _shape = shape;
    if (shape == SGRLucidWall) [sg_wall ?: (sg_wall = [NSHashTable weakObjectsHashTable]) addObject:self];
    _shown = nil;   // a card's picture has a foot, the others none
    [self takeCover];
    [self dress];
}

- (void)takeCover {
    UIImage *image = _source.image;
    if (!image.CGImage) {
        if (_shown) _shown = _cover.image = _foot.image = nil, [self setNeedsLayout];
        return;
    }
    // Spotify gives a place to another playlist with its name at once and the last one's picture until its own has come,
    // so Liked Songs showed another playlist's covers, then its heart, then the covers again as the page scrolled (the owner's
    // iPhone, 2026-12-20). A picture belongs to the name it was first shown under, and is not shown under another for a while.
    static NSMapTable<UIImage *, NSString *> *owners;
    if (!owners) owners = [NSMapTable weakToStrongObjectsMapTable];
    BOOL library = _shape == SGRLucidWall || _shape == SGRLucidEntry || _shape == SGRLucidSmall;
    NSString *name = library ? _title.text : nil, *owner = name ? [owners objectForKey:image] : nil;
    if (owner && name.length && ![owner isEqualToString:name] && image != _waived) {
        if (_cover.image || !_heart.hidden) {
            SGTrace(@"lucid", @"tile %@: %@'s picture left out", name, owner);
            _shown = _cover.image = _foot.image = nil, _heart.hidden = YES, [self setNeedsLayout];
        }
        __weak SGRLucidFace *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            SGRLucidFace *face = weakSelf;
            if (!face || face->_source.image != image || ![face->_title.text isEqualToString:name]) return;
            face->_waived = image;   // two that share one picture
            [face takeCover];
        });
        return;
    }
    if (!owner && name.length) [owners setObject:name forKey:image];
    if (image == _shown && !(_shape == SGRLucidWall && SGRIsHeart(image) && _cover.image != likedCover())) return;
    _shown = image;
    BOOL heart = SGRIsHeart(image), sign = _shape == SGRLucidWall && !heart && isSign(image);
    if (_shape == SGRLucidWall) [_heart setSymbol:sign ? @"folder.fill" : SGRLikedSymbol(YES) animated:NO];
    UIImage *liked = heart && _shape == SGRLucidWall ? likedCover() : nil;
    if (liked) image = liked;
    heart = (heart && !liked) || sign;
    _cover.image = heart || _shape == SGRLucidCategory || _shape == SGRLucidName ? nil : image;
    if (_shape == SGRLucidCategory) [self drawCategory];
    _heart.hidden = !heart;
    _foot.image = _shape == SGRLucidWall ? (heart ? nil : footShade()) : heart || _shape != SGRLucidCover_ ? nil : footOf(image);
    [self setNeedsLayout];
}

// One picture for the whole band: nothing to blend as the page scrolls.
- (void)drawCategory {
    UIImage *shown = _shown, *from = shown && SGRIsHeart(shown) ? likedCover() : shown;
    CGSize size = self.bounds.size;
    if (!from || size.width < 100) return;   // a band, or a tile of a grid (Search's See all, 2026-12-20)
    __weak SGRLucidFace *weakSelf = self;
    SGRLucidBandPicture(squared(from), size, ^(UIImage *picture) {
        SGRLucidFace *face = weakSelf;
        if (!face || face->_shown != shown || face->_shape != SGRLucidCategory || face->_cover.image == picture) return;
        BOOL first = !face->_cover.image;
        face->_cover.image = picture;
        [face setNeedsLayout];
        if (!first || !face.window) return;
        CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
        in.fromValue = @0;
        in.duration = 0.22;
        [face->_cover.layer addAnimation:in forKey:@"in"];
    });
}

- (void)showTitle:(NSString *)title line:(NSString *)line {
    if ([_title.text ?: @"" isEqualToString:title ?: @""] && [_line.text ?: @"" isEqualToString:line ?: @""]) return;
    BOOL renamed = _title.text.length && title.length && ![_title.text isEqualToString:title];
    _title.text = title;
    _line.text = line;
    if (renamed) _shown = nil, _waived = nil;   // the picture it has may be the last one's
    if (title.length) [self takeCover];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = CGSizeMake(self.bounds.size.width, self.bounds.size.height - self.spare);
    if (size.height < 10) return;
    CGFloat radius = [self radius], w = size.width, h = size.height;
    _body.frame = (CGRect){CGPointZero, size};
    _pane.frame = _rim.frame = _body.bounds;
    if (_shape == SGRLucidCategory && _shown && !CGSizeEqualToSize(_cover.image.size, self.bounds.size)) [self drawCategory];
    BOOL line = _shape == SGRLucidLine, card = _shape == SGRLucidCover_, bare = _shape == SGRLucidEntry || _shape == SGRLucidSmall, wall = _shape == SGRLucidWall, named = _shape == SGRLucidName;
    _pane.hidden = line || bare || named || ((card || wall || _shape == SGRLucidCategory) && _cover.image);
    _rim.hidden = line || bare || wall || named || _shape == SGRLucidCategory;
    _body.layer.cornerRadius = bare ? 0 : radius;
    _foot.hidden = !(card || wall) || !_foot.image;
    _cover.backgroundColor = bare && _shown && !_cover.image ? [UIColor colorWithWhite:1 alpha:0.12] : nil;
    if (_shown) _heart.hidden = _cover.image != nil || _shape == SGRLucidCategory || named;
    else _heart.hidden = YES;
    if (wall) _heart.alpha = 0.9;
    _line.hidden = !(card || bare || wall || named || _shape == SGRLucidCategory) || !_line.text.length;
    if (wall) {
        UIFont *font = SGRLucidTitleFont(w > 300 ? 34 : 19);
        if (![_title.font isEqual:font]) _title.font = font;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _hair.hidden = (!line && _shape != SGRLucidEntry) || _adds;
    _hair.frame = _shape == SGRLucidEntry ? CGRectMake(h + 2, h - 0.5, w - h - 2, 0.5) : CGRectMake(0, h - 0.5, w, 0.5);
    [CATransaction commit];
    CGRect art;
    CGFloat round_ = MAX(radius * 0.45, 0);
    CGFloat titleLine = ceil(_title.font.lineHeight);
    _title.numberOfLines = 1;
    if (card) {
        CGFloat foot = _line.hidden ? 42 : 56;
        art = CGRectMake(0, 0, w, MIN(h, w));
        round_ = 0;
        _foot.frame = CGRectMake(0, h - foot, w, foot);
        CGFloat y = h - foot + (_line.hidden ? (foot - titleLine) / 2 : 9);
        _title.frame = CGRectMake(13, y, w - 24, titleLine);
        _line.frame = CGRectMake(13, CGRectGetMaxY(_title.frame) + 1, w - 24, ceil(_line.font.lineHeight));
        _heart.frame = CGRectInset(CGRectMake(0, 0, w, h - foot), w * 0.27, MAX(0, (h - foot - w * 0.46) / 2));
    } else if (_shape == SGRLucidEntry) {   // the picture, the name and its line beside it
        CGFloat side = h - 12, x = side + 14, wide = w - x, lineHeight = _line.hidden ? 0 : ceil(_line.font.lineHeight) + 1;
        art = CGRectMake(0, 6, side, side);
        round_ = MIN(9, SGRLucidNow()->corner);
        _title.frame = CGRectMake(x, floor((h - titleLine - lineHeight) / 2), wide, titleLine);
        _line.frame = CGRectMake(x, CGRectGetMaxY(_title.frame) + 1, wide, MAX(0, lineHeight - 1));
        _heart.frame = CGRectInset(art, side * 0.27, side * 0.27);
        _plus.frame = art;
        if (_adds) _plus.frame = CGRectMake(0, 0, 20, h), _title.frame = CGRectMake(36, (h - titleLine) / 2, w - 36, titleLine);
    } else if (_shape == SGRLucidSmall) {
        art = CGRectMake(0, 0, w, w);
        round_ = MIN(12, SGRLucidNow()->corner);
        _title.frame = CGRectMake(0, w + 7, w, titleLine);
        _line.frame = CGRectMake(0, CGRectGetMaxY(_title.frame), w, ceil(_line.font.lineHeight));
        _heart.frame = CGRectInset(art, w * 0.27, w * 0.27);
    } else if (wall) {
        CGFloat lineHeight = _line.hidden ? 0 : ceil(_line.font.lineHeight) + (w > 300 ? 3 : 1), foot = w > 300 ? 18 : 13;
        CGFloat in = w > 300 || self.atLeft ? SGRLucidPageIn : 14;
        art = _body.bounds;
        _foot.frame = w > 300 ? CGRectMake(0, h * 0.5, w, h * 0.5) : art;
        _cover.layer.contentsRect = CGRectMake(0.015, 0.015, 0.97, 0.97);   // past the corners Spotify rounds in the picture
        _title.frame = CGRectMake(in, h - foot - lineHeight - titleLine, w - in - 12, titleLine);
        _line.frame = CGRectMake(in, h - foot - ceil(_line.font.lineHeight), w - in - 12, ceil(_line.font.lineHeight));
        CGFloat sign = MIN(w, h) * 0.26;
        _heart.frame = CGRectMake((w - sign) / 2, (h - sign) / 2 - 16, sign, sign);
    } else if (_shape == SGRLucidCategory) {
        art = _body.bounds;
        // Half the page (Genres' See all): a name in two words went off as "Instrum…" at the band's 28 pt
        UIFont *font = SGRLucidTitleFont(w > 300 ? 28 : 21);
        if (![_title.font isEqual:font]) _title.font = font;
        _title.adjustsFontSizeToFitWidth = YES;
        _title.minimumScaleFactor = 0.62;
        CGFloat lineHeight = _line.hidden ? 0 : ceil(_line.font.lineHeight) + 1;
        _title.frame = CGRectMake(SGRLucidPageIn, floor((h - titleLine - lineHeight) / 2), w - 2 * SGRLucidPageIn, titleLine);
        _line.frame = CGRectMake(SGRLucidPageIn, CGRectGetMaxY(_title.frame) + 1, w - 2 * SGRLucidPageIn, MAX(0, lineHeight - 1));
    } else if (named) {
        art = CGRectZero;
        CGFloat lineHeight = _line.hidden ? 0 : ceil(_line.font.lineHeight) + 1;
        _title.frame = CGRectMake(0, floor((h - titleLine - lineHeight) / 2), w, titleLine);
        _line.frame = CGRectMake(0, CGRectGetMaxY(_title.frame) + 1, w, MAX(0, lineHeight - 1));
    } else {
        CGFloat side = line ? 42 : 38, in = (h - side) / 2;
        art = CGRectMake(line ? 0 : w - in - side, in, side, side);
        if (line) _title.frame = CGRectMake(side + 14, 0, w - side - 14, h);
        else {
            _title.frame = CGRectMake(16, 0, MAX(0, CGRectGetMinX(art) - 8 - 14), h);
        }
        _heart.frame = CGRectInset(art, 5, 5);
    }
    _cover.frame = art;
    _cover.layer.cornerRadius = round_;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end

// A label's words as they change: a tile used again gets its next name after it has been laid out.
@interface SGRLucidWords : NSObject
@property (nonatomic, weak) UIView *host;
@property (nonatomic, unsafe_unretained) UILabel *label;   // owns this
@property (nonatomic, copy) void (^changed)(UIView *host);
@end
@implementation SGRLucidWords
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    UIView *host = self.host;
    if (host && self.changed && NSThread.isMainThread && [self.label isDescendantOfView:host]) self.changed(host);
}
@end

static void follow(UILabel *label, UIView *host, void (^changed)(UIView *host)) {
    static char kWordsKey;
    if (!label) return;
    SGRLucidWords *words = objc_getAssociatedObject(label, &kWordsKey);
    if (!words) {
        words = [SGRLucidWords new];
        words.label = label;
        objc_setAssociatedObject(label, &kWordsKey, words, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [label addObserver:words forKeyPath:@"text" options:0 context:NULL];
        [label addObserver:words forKeyPath:@"attributedText" options:0 context:NULL];
    }
    words.host = host;
    words.changed = changed;
}

static UIImageView *pictureIn(UIView *holder) {
    for (UIView *sub in holder.subviews) if ([sub isKindOfClass:UIImageView.class]) return (UIImageView *)sub;
    return nil;
}

// The face over `host`, what Spotify draws in it unseen.
static SGRLucidFace *faceOn(UIView *host, UIImageView *picture, SGRLucidShape shape) {
    SGRLucidFace *face = objc_getAssociatedObject(host, &kFaceKey);
    if (!face) {
        face = [[SGRLucidFace alloc] initWithFrame:host.bounds];
        face.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;   // a cell may get its width after
        objc_setAssociatedObject(host, &kFaceKey, face, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (face.superview != host) [host addSubview:face];
    else if (host.subviews.lastObject != face) [host bringSubviewToFront:face];
    for (UIView *sub in host.subviews) if (sub != face && sub.alpha != 0) sub.alpha = 0;
    if (!CGRectEqualToRect(face.frame, host.bounds)) face.frame = host.bounds;
    face.shape = shape;
    if (picture && face.source != picture) {
        face.source = picture;
        __weak SGRLucidFace *weakFace = face;
        SGRObserveImage(picture, ^(UIImageView *view) { if (weakFace.source == view) [weakFace takeCover]; });
    }
    [face takeCover];
    return face;
}

#pragma mark - Home

static NSInteger homeLayout(void) {
    return MAX(0, MIN(2, SGThemeChoice(@"lucid.home", 0)));
}

static UIView *tileIn(UIView *view) {
    if ([view.accessibilityIdentifier isEqualToString:@"Shortcut.Card.Home"]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = tileIn(sub);
        if (found) return found;
    }
    return nil;
}

static char kHeroKey;

static void heroItem(SGRLucidHero *hero, UIView *tile, UIImageView *picture, NSInteger item) {
    for (UIView *sub in tile.subviews) if (sub.alpha != 0) sub.alpha = 0;
    UIImage *image = picture.image;
    [hero item:item name:SGRHomeTileName(tile) picture:image.CGImage ? image : nil heart:SGRIsHeart(image) tile:tile];
}

// The tile of the shortcut: unseen over the top's cover, or with a face of its own.
static void tile(UIView *tile, NSInteger item, SGRLucidHero *hero) {
    static char kItemKey, kSeenKey;
    UIImageView *picture = pictureIn(SGRFindByIdentifier(tile, @"Encore.ImageView", &kImageKey));
    UIView *name = SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.title-internal", &kTitleKey);
    tile.backgroundColor = UIColor.clearColor;   // the theme's own corner and Spotify's fill would show round it
    tile.layer.cornerRadius = 0;
    objc_setAssociatedObject(tile, &kItemKey, @(item), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (hero) {
        [(UIView *)objc_getAssociatedObject(tile, &kFaceKey) removeFromSuperview];
        objc_setAssociatedObject(tile, &kFaceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        heroItem(hero, tile, picture, item);
        __weak SGRLucidHero *weakHero = hero;
        __weak UIView *weakTile = tile;
        void (^again)(void) = ^{
            UIView *shown = weakTile;
            if (shown && weakHero) heroItem(weakHero, shown, pictureIn(SGRFindByIdentifier(shown, @"Encore.ImageView", &kImageKey)), [objc_getAssociatedObject(shown, &kItemKey) integerValue]);
        };
        if (picture && !objc_getAssociatedObject(picture, &kSeenKey)) {
            objc_setAssociatedObject(picture, &kSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGRObserveImage(picture, ^(UIImageView *view) { again(); });
        }
        if ([name isKindOfClass:UILabel.class]) follow((UILabel *)name, tile, ^(UIView *host) { again(); });
        return;
    }
    SGRLucidFace *face = faceOn(tile, picture, homeLayout() == SGRLucidHomeCovers ? SGRLucidCover_ : SGRLucidLine);
    [face showTitle:SGRHomeTileName(tile) line:nil];
    if ([name isKindOfClass:UILabel.class]) follow((UILabel *)name, tile, ^(UIView *host) {
        [(SGRLucidFace *)objc_getAssociatedObject(host, &kFaceKey) showTitle:SGRHomeTileName(host) line:nil];
    });
}

// The chosen shortcut's tile alone takes the touch.
static void heroTouches(UICollectionView *grid, NSInteger chosen) {
    for (UICollectionViewCell *cell in grid.visibleCells) {
        NSIndexPath *path = [grid indexPathForCell:cell];
        BOOL on = chosen < 0 || (path && path.section == 0 && path.item == chosen);
        if (cell.userInteractionEnabled != on) cell.userInteractionEnabled = on;
        cell.accessibilityElementsHidden = !on;
    }
}

// Where the top stands in the grid: at the screen's own top and edges, above and beside the grid.
static SGRLucidHero *heroIn(UICollectionView *grid) {
    UIView *cell = grid.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    UICollectionView *page = (UICollectionView *)cell.superview;
    if (![page isKindOfClass:UICollectionView.class] || !grid.window) return nil;
    SGRLucidHero *hero = objc_getAssociatedObject(grid, &kHeroKey);
    if (!hero) {
        hero = [SGRLucidHero new];
        objc_setAssociatedObject(grid, &kHeroKey, hero, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UICollectionView *weakGrid = grid;
        hero.chose = ^(NSInteger item) { if (weakGrid) heroTouches(weakGrid, item); };
    }
    if (hero.superview != grid) [grid insertSubview:hero atIndex:0];
    else if (grid.subviews.firstObject != hero) [grid sendSubviewToBack:hero];
    for (UIView *v = grid; v && v != page; v = v.superview) if (v.clipsToBounds) v.clipsToBounds = NO;
    CGPoint at = [grid convertPoint:CGPointZero toView:page];
    CGFloat width = grid.window.bounds.size.width;
    CGFloat top = -(page.adjustedContentInset.top + at.y + grid.bounds.origin.y);
    CGRect frame = CGRectMake(-at.x, round(top), width, SGRLucidHeroHeight(width));
    if (!CGRectEqualToRect(hero.frame, frame)) hero.frame = frame;
    return hero;
}

void SGRLucidShortcuts(UICollectionView *grid) {
    static __weak UICollectionView *shown;
    if (shown != grid) {
        shown = grid;
        static id observer;
        if (!observer) observer = [NSNotificationCenter.defaultCenter addObserverForName:@"SGTOptionChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            UICollectionView *list = shown;
            if (!list) return;
            SGRLucidShortcuts(list);
            [list reloadData];
        }];
    }
    NSInteger layout = homeLayout();
    CGFloat width = grid.bounds.size.width;
    SGRLucidHero *hero = layout == SGRLucidHomeHero ? heroIn(grid) : nil;
    if (layout == SGRLucidHomeHero) {
        if (!hero) return;
        SGRRegridStack(grid, CGRectMake(0, 0, width, MAX(100, hero.frame.origin.y + hero.frame.size.width)), CGRectGetMaxY(hero.frame));
        hero.count = grid.numberOfSections ? [grid numberOfItemsInSection:0] : 0;
    } else {
        [(UIView *)objc_getAssociatedObject(grid, &kHeroKey) removeFromSuperview];
        if (layout == SGRLucidHomeCovers) {
            SGRRegrid(grid, 2, 12, floor((width - 12) / 2));
            SGRRegridTop(grid, 0);
        }
        else SGRRegridRows(grid, 60, 0, 0, 0);
    }
    for (UICollectionViewCell *cell in grid.visibleCells) {
        UIView *found = tileIn(cell.contentView);
        NSIndexPath *path = [grid indexPathForCell:cell];
        if (found && path) tile(found, path.section * 100 + path.item, hero);
    }
    heroTouches(grid, hero ? hero.chosen : -1);
}

#pragma mark - Search

// Bands from edge to edge on black, under the field alone: the page's name is the field's own word. The headings are kept
// where one has more to open ("See all"), and the first sections go without.
static const CGFloat kTitleRoom = 56;   // Spotify's title over the field, which goes

typedef NS_ENUM(NSInteger, SGRLucidSearchLook) { SGRLucidSearchBands, SGRLucidSearchWall, SGRLucidSearchNames, SGRLucidSearchSmall };
static NSInteger searchLook(void) { return MAX(0, MIN(3, SGThemeChoice(@"lucid.search", 0))); }
static CGFloat rowTall(void);

void SGRLucidSearch(UICollectionView *list) {
    static __weak UICollectionView *shown;
    static id observer;
    shown = list;
    if (!observer) observer = [NSNotificationCenter.defaultCenter addObserverForName:@"SGTOptionChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        UICollectionView *page = shown;
        if (!page) return;
        SGRLucidSearch(page);
        [page reloadData];
    }];
    NSInteger look = searchLook();
    CGFloat width = list.bounds.size.width;
    SGRRegridRows(list, kBand, -kTitleRoom, 58, 0);
    SGRRegridRowHeadings(list, 3);
    BOOL wall = look == SGRLucidSearchWall;
    SGRRegridRowTiles(list, look == SGRLucidSearchBands ? 0 : NSIntegerMax, wall ? 2 : 1, wall ? round(width / 2) : rowTall(), 0, wall ? 0 : SGRLucidPageIn, 0);
    blackPage(list, YES, 0.97, 48, 36);   // whole as far as the field's word reaches: a band's name went through it
}

// The field stands where the title was from the start, which is where Spotify takes it as the page scrolls.
static void placeBar(UIView *bar, UIScrollView *list) {
    CGFloat up = kTitleRoom - MAX(0, MIN(kTitleRoom, list.contentOffset.y + list.adjustedContentInset.top));
    CGAffineTransform move = CGAffineTransformMakeTranslation(0, -up);
    if (!CGAffineTransformEqualToTransform(bar.transform, move)) bar.transform = move;
    // Moved up it is out of the view that holds it, and no finger reached it there (the owner's iPhone, 2026-12-20): the stack
    // of it and the header takes the tap for it.
    static char kTapKey;
    UIView *header = bar.superview;
    while (header && ![header isKindOfClass:UIStackView.class]) header = header.superview;
    if (!header || ![bar isKindOfClass:UIControl.class]) return;
    UIButton *tap = objc_getAssociatedObject(bar, &kTapKey);
    if (!tap) {
        tap = [UIButton buttonWithType:UIButtonTypeCustom];
        tap.accessibilityElementsHidden = YES;
        __weak UIControl *field = (UIControl *)bar;
        [tap addAction:[UIAction actionWithHandler:^(UIAction *action) {
            SGTrace(@"lucid", @"search: the field pressed");
            [field sendActionsForControlEvents:UIControlEventTouchUpInside];
        }] forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(bar, &kTapKey, tap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (tap.superview != header) [header addSubview:tap];
    CGRect over = CGRectInset([bar convertRect:bar.bounds toView:header], -8, -6);
    if (!CGRectEqualToRect(tap.frame, over)) tap.frame = over;
}

@interface SGRLucidScroll : NSObject
@property (nonatomic, weak) UIView *bar;
@end
@implementation SGRLucidScroll
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (self.bar) placeBar(self.bar, object);
}
@end

void SGRLucidSearchBar(UIView *bar, UIScrollView *list) {
    static char kScrollKey;
    SGRLucidScroll *scroll = list ? objc_getAssociatedObject(list, &kScrollKey) : nil;
    if (list && !scroll) {
        scroll = [SGRLucidScroll new];
        objc_setAssociatedObject(list, &kScrollKey, scroll, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [list addObserver:scroll forKeyPath:@"contentOffset" options:0 context:NULL];
    }
    scroll.bar = bar;
    if (list) placeBar(bar, list);
    for (UIView *sub in bar.subviews) if ([sub isKindOfClass:UIVisualEffectView.class] && !sub.hidden) ((UIVisualEffectView *)sub).effect = nil, sub.hidden = YES;
    bar.backgroundColor = UIColor.clearColor;
    bar.layer.cornerRadius = 0;
    bar.layer.borderWidth = 0;
    UIView *words = SGRFindByIdentifier(bar, @"SearchHeaderFind.InputFieldLabel-internal", &kTitleKey);
    if (![words isKindOfClass:UILabel.class]) return;
    UILabel *label = (UILabel *)words;
    UIFont *font = SGRLucidTitleFont(24);
    if (![label.font isEqual:font]) label.font = font;
    UIColor *ink = [UIColor colorWithWhite:1 alpha:0.55];
    if (![label.textColor isEqual:ink]) label.textColor = ink;
    if (![label.text isEqualToString:@"Search"]) label.text = @"Search";
    UIView *row = label;
    while (row && ![row isKindOfClass:UIStackView.class] && row != bar) row = row.superview;
    if ([row isKindOfClass:UIStackView.class]) row.transform = CGAffineTransformMakeTranslation(-16, 0);
}

void SGRLucidSearchCard(UIView *box) {
    for (CALayer *layer in box.layer.sublayers) {
        if ([layer isKindOfClass:CAShapeLayer.class] && ![layer.delegate isKindOfClass:UIView.class] && !layer.hidden) layer.hidden = YES;
    }
    UIView *label = SGRFindByIdentifier(box, @"Encore.Label-internal", &kTitleKey);
    UIView *holder = SGRFindByIdentifier(box, @"Encore.ImageView", &kImageKey);
    // Spotify draws the picture at its view's size, a tile's corner: it is asked for at a band's.
    CGFloat side = MIN(400, box.bounds.size.width);
    if (side > 150 && fabs(holder.bounds.size.width - side) > 1) holder.bounds = CGRectMake(0, 0, side, side);
    static const SGRLucidShape kShapes[] = {SGRLucidCategory, SGRLucidWall, SGRLucidName, SGRLucidEntry};
    SGRLucidFace *face = faceOn(box, pictureIn(holder), searchLook() == SGRLucidSearchWall && box.bounds.size.width > 300 ? SGRLucidCategory : kShapes[searchLook()]);
    BOOL left = box.window && [box convertPoint:CGPointZero toView:nil].x < 4;
    if (face.atLeft != left) face.atLeft = left, [face setNeedsLayout];
    if (![label isKindOfClass:UILabel.class]) return;
    [face showTitle:((UILabel *)label).text line:nil];
    follow((UILabel *)label, box, ^(UIView *host) { SGRLucidSearchCard(host); });
}

#pragma mark - Your Library

static char kSortKey;
static UIView *sortIn(UICollectionView *list) {
    return SGRFindByIdentifier(list, @"YourLibraryContent.sort", &kSortKey);
}
static __weak UICollectionView *sg_library;

// A wall of covers from edge to edge: the first one as wide as the screen, up under the page's own keys, the rest two across.
// The theme's page has one even list, and covers three across, as well. Spotify's own rows (its list view) stay Spotify's.
typedef NS_ENUM(NSInteger, SGRLucidShelfs) { SGRLucidLibraryWall, SGRLucidLibraryRows, SGRLucidLibrarySmall, SGRLucidLibraryBands, SGRLucidLibraryNames };
static const CGFloat kEntry = 68;
static CGFloat rowTall(void) { return searchLook() == SGRLucidSearchNames ? 54 : kEntry; }
static NSString *const kFirstKey = @"spotifyglass.redesign.lucid.library.first";

static NSInteger libraryLook(void) { return MAX(0, MIN(4, SGThemeChoice(@"lucid.library", 0))); }

// The first of the list with a picture of its own: Liked Songs, pinned over the rest, has a heart. What it was last time is
// taken until the pictures are there, so the page does not change under the eye.
static NSIndexPath *firstCover(UICollectionView *list) {
    NSInteger kept = [NSUserDefaults.standardUserDefaults integerForKey:kFirstKey], count = list.numberOfSections ? [list numberOfItemsInSection:0] : 0, found = -1;
    for (NSInteger item = 0; item < count; item++) {
        UICollectionViewCell *cell = [list cellForItemAtIndexPath:[NSIndexPath indexPathForItem:item inSection:0]];
        SGRLucidFace *face = nil;
        if (cell) for (SGRLucidFace *each in sg_wall) if ([each isDescendantOfView:cell]) { face = each; break; }
        int picture = face ? face.picture : 0;
        if (picture < 0) continue;
        if (picture > 0) found = item;
        break;
    }
    if (found >= 0 && found != kept) [NSUserDefaults.standardUserDefaults setInteger:kept = found forKey:kFirstKey];
    return [NSIndexPath indexPathForItem:kept < count ? kept : 0 inSection:0];
}

void SGRLucidLibrary(UICollectionView *list) {
    sg_library = list;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSNotificationCenter.defaultCenter addObserverForName:kOptionChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { [sg_library setNeedsLayout]; }];
    });
    CGFloat width = list.bounds.size.width;
    if (width < 200) return;
    NSInteger look = libraryLook(), across = look == SGRLucidLibraryWall ? 2 : look == SGRLucidLibrarySmall ? 3 : 1;
    BOOL wall = look == SGRLucidLibraryWall, bands = look == SGRLucidLibraryBands;
    CGFloat gap = across == 1 || wall ? 0 : 14, side = floor((width - 2 * SGRLucidPageIn - gap * (across - 1)) / across);
    SGRRegrid(list, across, gap, wall ? round(width / 2) : bands ? kBand : across == 1 ? kEntry : side + 48);
    SGRRegridShape(list, 0, wall ? 0 : across == 1 ? 0.01 : 16, wall ? width : 0);
    if (wall) for (SGRLucidFace *face in sg_wall) if (face.window && face.shape == SGRLucidWall) [face hold];
    SGRRegridWall(list, wall || bands, wall ? firstCover(list) : nil);
    SGRRegridFill(list, wall, 1, kEntry);   // what can be added is a section of its own, and one row
    BOOL covers = SGRRegridMoves(list);
    SGRRegridTop(list, !covers ? 0 : -36);
    blackPage(list, covers, 0.66, 40, 90);
    // The header measures itself while the page opens, and the list is held to its top until it has.
    static char kOpenedKey;
    NSNumber *opened = objc_getAssociatedObject(list, &kOpenedKey);
    if (!opened && list.window && list.visibleCells.count) objc_setAssociatedObject(list, &kOpenedKey, opened = @(CACurrentMediaTime()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (opened && CACurrentMediaTime() - opened.doubleValue > 1.5) opened = nil;
    CGFloat first = -list.adjustedContentInset.top;
    if (opened && !list.tracking && !list.decelerating && fabs(list.contentOffset.y - first) > 0.5 && fabs(list.contentOffset.y - first) < 200) list.contentOffset = CGPointMake(0, first);
    if (SGTraceOn(@"lucid") && !list.dragging && !list.decelerating) {   // at rest only: a scroll wrote a line a frame
        static NSString *was;
        NSString *now = [NSString stringWithFormat:@"offset %.1f inset %.1f (own %.1f, safe %.1f) window %.1f moved %d cells %lu", list.contentOffset.y, list.adjustedContentInset.top, list.contentInset.top, list.safeAreaInsets.top, list.window.safeAreaInsets.top, covers, (unsigned long)list.visibleCells.count];
        if (![was isEqualToString:now]) SGTrace(@"lucid", @"library: %@", was = now);
    }
    UIView *sort = sortIn(list), *row = sort;
    while (row && row.superview != list) row = row.superview;
    if (row && row.alpha != (covers ? 0 : 1)) row.alpha = covers ? 0 : 1;
}

void SGRLucidLibraryKeys(UIView *header, CGFloat right, CGFloat middle) {
    static char kKeyKey;
    SGRGlyphButton *key = objc_getAssociatedObject(header, &kKeyKey);
    if (!key) {
        key = [SGRGlyphButton buttonWithSymbol:@"arrow.up.arrow.down" pointSize:19 title:@"Sort"];
        key.glyph.tintColor = UIColor.whiteColor;
        objc_setAssociatedObject(header, &kKeyKey, key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        key.onTap = ^{
            UICollectionView *list = sg_library;
            UIView *sort = list ? sortIn(list) : nil;
            if ([sort isKindOfClass:UIControl.class]) [(UIControl *)sort sendActionsForControlEvents:UIControlEventTouchUpInside];
            else if (![sort accessibilityActivate]) SGLog(@"lucid: no way to sort the library (%@)", [sort class]);
        };
        [header addSubview:key];
    }
    key.frame = CGRectMake(right - 44, middle - 22, 44, 44);
}

static void libraryCard(UIView *card) {
    UIImageView *picture = pictureIn(SGRFindByIdentifier(card, @"Components.UI.CardLibrary.Artwork", &kArtKey));
    if (!picture) return;
    NSMutableArray<UILabel *> *words = [NSMutableArray array];
    SGRLucidFace *had = objc_getAssociatedObject(card, &kFaceKey);
    SGForEachView(card, ^(UIView *v) {
        if (words.count > 1 || ![v isKindOfClass:UILabel.class] || !((UILabel *)v).text.length || (had && [v isDescendantOfView:had])) return;
        for (UIView *up = v; up && up != card; up = up.superview) if (up.hidden) return;
        [words addObject:(UILabel *)v];
    });
    NSInteger look = libraryLook();
    SGRLucidFace *face = faceOn(card, picture, (SGRLucidShape[]){SGRLucidWall, SGRLucidEntry, SGRLucidSmall, SGRLucidCategory, SGRLucidName}[look]);
    BOOL left = card.window && [card convertPoint:CGPointZero toView:nil].x < 4;
    if (face.atLeft != left) face.atLeft = left, [face setNeedsLayout];
    NSString *name = words.firstObject.text;
    if (name && picture.image && SGRIsHeart(picture.image) && ![name isEqualToString:SGRLucidLikedName()]) [NSUserDefaults.standardUserDefaults setObject:name forKey:kLikedNameKey];
    [face showTitle:name line:words.count > 1 ? words[1].text : nil];
    for (UILabel *label in words) follow(label, card, ^(UIView *host) { libraryCard(host); });
}

static BOOL isAdd(UIView *card) {
    return [card.accessibilityIdentifier hasSuffix:@"CardLibrary"] && ![card.accessibilityIdentifier isEqualToString:@"Components.UI.CardLibrary"];
}

static void addsIn(UIView *view, NSMutableArray<UIControl *> *into) {
    if (isAdd(view) && [view isKindOfClass:UIControl.class]) { [into addObject:(UIControl *)view]; return; }
    for (UIView *sub in view.subviews) addsIn(sub, into);
}

static void offerAdds(UIView *card) {
    if (!card.window) return;
    UICollectionView *list = sg_library;
    NSMutableArray<UIControl *> *adds = [NSMutableArray array];
    for (UICollectionViewCell *cell in [list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UICollectionViewCell *a, UICollectionViewCell *b) { return [[list indexPathForCell:a] compare:[list indexPathForCell:b]]; }]) addsIn(cell, adds);
    NSMutableArray *names = [NSMutableArray array], *icons = [NSMutableArray array];
    for (UIControl *add in adds) {
        NSString *kind = add.accessibilityIdentifier;
        NSString *symbol = [kind containsString:@"Artist"] ? @"music.mic" : [kind containsString:@"Podcast"] ? @"dot.radiowaves.left.and.right" : [kind containsString:@"Event"] ? @"ticket" : [kind containsString:@"Import"] ? @"square.and.arrow.down" : @"plus";
        [names addObject:add.accessibilityLabel ?: @""];
        [icons addObject:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular]] ?: NSNull.null];
    }
    SGTrace(@"lucid", @"library: %lu to add", (unsigned long)names.count);
    if (!names.count) return;
    SGRLucidMenu *menu = [SGRLucidMenu new];
    menu.title = @"Add to your library";
    menu.names = names;
    menu.icons = icons;
    menu.pick = ^(NSUInteger index) {
        SGTrace(@"lucid", @"library: row %lu, %@, is %@", (unsigned long)index, names[index], adds[index].accessibilityIdentifier);
        [adds[index] sendActionsForControlEvents:UIControlEventTouchUpInside];
    };
    [menu showIn:card.window];
}

// Spotify's "Add artists", "Add podcasts" and the like, four large circles with a plus, as one row with a menu of them. They
// all lie in that row with the first one shown (Kit/SGRRegrid.h), so each is there to be pressed.
static void addCard(UIView *card) {
    static char kButtonKey;
    SGRLucidFace *face = faceOn(card, nil, SGRLucidEntry);
    UIButton *button = objc_getAssociatedObject(card, &kButtonKey);
    if (!button) {
        face.adds = YES;
        face.userInteractionEnabled = YES;
        face.accessibilityElementsHidden = NO;
        [face dress];
        [face showTitle:@"Add to your library" line:nil];
        button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.accessibilityLabel = @"Add to your library";
        __weak UIView *weakCard = card;
        [button addAction:[UIAction actionWithHandler:^(UIAction *action) { offerAdds(weakCard); }] forControlEvents:UIControlEventTouchUpInside];
        button.frame = face.bounds;
        button.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [face addSubview:button];
        objc_setAssociatedObject(card, &kButtonKey, button, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// Spotify's filters as words, the one that filters white. A chosen chip's word goes dark on its light glass, which
// is how it is told.
static void chip(UIView *chip);

// Spotify redraws a chip without laying it out again: what it puts back is seen here, and the chip drawn once more.
@interface SGRLucidChipWatch : NSObject
@property (nonatomic, weak) UIView *chip;
@property (nonatomic) BOOL waiting;
@end
@implementation SGRLucidChipWatch
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (self.waiting || !NSThread.isMainThread) return;
    self.waiting = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.waiting = NO;
        if (self.chip) chip(self.chip);
    });
}
@end

static void watchChip(UIView *chip, NSObject *part, NSString *path) {
    static char kWatchKey;
    if (objc_getAssociatedObject(part, &kWatchKey)) return;
    SGRLucidChipWatch *watch = [SGRLucidChipWatch new];
    watch.chip = chip;
    objc_setAssociatedObject(part, &kWatchKey, watch, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [part addObserver:watch forKeyPath:path options:0 context:NULL];
}

static void chip(UIView *chip) {
    UIView *row = chip;
    while (row && ![row.accessibilityIdentifier isEqualToString:@"Components.UI.FilterChips"] && ![row.accessibilityIdentifier isEqualToString:@"Components.UI.FiltersView"]) row = row.superview;
    CGAffineTransform aside = CGAffineTransformMakeTranslation(16 + 16 - SGRLucidPageIn, 0);   // the row's room and the chip's own, without its glass
    aside.tx = -aside.tx;
    if (row && !CGAffineTransformEqualToTransform(row.transform, aside)) row.transform = aside;
    __block UILabel *word = nil;
    SGForEachView(chip, ^(UIView *v) {
        if (!word && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) word = (UILabel *)v;
        if (![NSStringFromClass(v.class) hasSuffix:@"ChipGlassView"] && ![NSStringFromClass(v.class) hasSuffix:@"FrostedChipView"]) return;
        if (!v.hidden) v.hidden = YES;   // its glass goes on drawing at no alpha
        if (v.superview.layer.backgroundColor && CGColorGetAlpha(v.superview.layer.backgroundColor) > 0) v.superview.backgroundColor = UIColor.clearColor;
        watchChip(chip, v, @"hidden");
        watchChip(chip, v.superview, @"backgroundColor");
    });
    if (!word) return;
    CGFloat white = 1;
    // The chosen one's white is a hair off Spotify's, which is how the next pass knows it from one let go.
    static UIColor *lit;
    if (!lit) lit = [UIColor colorWithWhite:0.99 alpha:1];
    watchChip(chip, word, @"textColor");
    CGFloat red = 1, green = 1, blue = 1;
    if ([word.textColor getRed:&red green:&green blue:&blue alpha:NULL]) white = (red + green + blue) / 3;
    BOOL chosen = white < 0.5 || [word.textColor isEqual:lit];
    UIColor *ink = chosen ? lit : [UIColor colorWithWhite:1 alpha:libraryLook() == SGRLucidLibraryWall ? 0.74 : 0.5];
    if (![word.textColor isEqual:ink]) word.textColor = ink;
}

#pragma mark - a playlist

SGRLucidPlaylistLook SGRLucidPlaylist(void) { return (SGRLucidPlaylistLook)MAX(0, MIN(2, SGThemeChoice(@"lucid.playlist", 0))); }

static BOOL plays(UIView *cell) { return [cell.accessibilityIdentifier hasSuffix:@".Active"]; }

CGFloat SGRLucidTrackHeight(UIView *cell) {
    switch (SGRLucidPlaylist()) {
        case SGRLucidPlaylistStrips: return plays(cell) ? 124 : 76;
        case SGRLucidPlaylistWords: return 62;
        default: return plays(cell) ? 92 : 64;   // Spotify's own, which its cover is square in
    }
}

// A song as a strip of its cover, or as words with its number; under Spotify's own row, which keeps the touch and its ⋯.
@interface SGRLucidTrack : UIView
- (void)show:(UIImage *)cover title:(NSString *)title line:(NSString *)line number:(NSInteger)number plays:(BOOL)plays words:(BOOL)words;
@end
@implementation SGRLucidTrack {
    UIImageView *_band;
    UILabel *_title, *_line, *_number;
    SGRGlyphView *_sign;
    UIImage *_from;
    BOOL _plays, _words;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _band = [UIImageView new];
    _band.clipsToBounds = YES;
    _band.contentMode = UIViewContentModeScaleAspectFill;
    _title = [UILabel new];
    _line = [UILabel new];
    _number = [UILabel new];
    _number.textColor = [UIColor colorWithWhite:1 alpha:0.42];
    _line.textColor = [UIColor colorWithWhite:1 alpha:0.64];
    _sign = [[SGRGlyphView alloc] initWithSymbol:@"waveform" pointSize:17 weight:UIImageSymbolWeightSemibold];
    _sign.contentMode = UIViewContentModeCenter;
    _sign.tintColor = UIColor.whiteColor;
    for (UIView *part in @[_band, _title, _line, _number, _sign]) [self addSubview:part];
    return self;
}
- (void)show:(UIImage *)cover title:(NSString *)title line:(NSString *)line number:(NSInteger)number plays:(BOOL)plays words:(BOOL)words {
    _plays = plays;
    _words = words;
    if (_from != cover) _from = cover, _band.image = nil;
    _title.text = title;
    _line.text = line;
    _number.text = number > 0 ? [NSString stringWithFormat:@"%ld", (long)number] : nil;
    _title.font = SGRLucidTitleFont(words ? 19 : plays ? 26 : 18);
    _title.textColor = [UIColor colorWithWhite:1 alpha:words && !plays ? 0.88 : 1];
    _line.font = SGRLucidFont(plays && !words ? 15 : 13.5, UIFontWeightMedium);
    _number.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightMedium];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    CGFloat x = _words ? 58 : 16, wide = MAX(0, size.width - x - 64), a = ceil(_title.font.lineHeight), b = _line.text.length ? ceil(_line.font.lineHeight) + 1 : 0;
    _number.hidden = !_words || _plays;
    _sign.hidden = !_plays;
    _band.hidden = _words;
    if (!_words && _plays) _sign.frame = CGRectMake(16, 12, 22, 20), wide -= 10;
    else _sign.frame = CGRectMake(16, 0, 26, size.height);
    _number.frame = CGRectMake(16, 0, 36, size.height);
    CGFloat y = !_words && _plays ? size.height - 12 - a - b : floor((size.height - a - b) / 2);
    _title.frame = CGRectMake(x, y, wide, a);
    _line.frame = CGRectMake(x, y + a + 1, wide, MAX(0, b - 1));
    _band.frame = self.bounds;
    if (_words || !_from || size.width < 200 || CGSizeEqualToSize(_band.image.size, size)) return;
    UIImage *from = _from;
    BOOL first = !_band.image;
    __weak SGRLucidTrack *weakSelf = self;
    SGRLucidBandPicture(from, size, ^(UIImage *picture) {
        SGRLucidTrack *track = weakSelf;
        if (!track || track->_from != from || track->_band.image == picture) return;
        track->_band.image = picture;
        if (!first || !track.window) return;
        CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
        in.fromValue = @0;
        in.duration = 0.2;
        [track->_band.layer addAnimation:in forKey:@"in"];
    });
}
@end

static __weak UICollectionView *sg_songs;

NSString *SGRLucidURLAt(const void *place, NSInteger room);   // LucidCover.swift

// A song's cover as large as a strip is. Spotify loads a row's at 120 px, which a strip showed in blocks; the same picture
// at 300 is asked of the same place. nil until it is here, and `done` then.
static UIImage *largeCover(UIView *art, BOOL full, void (^done)(void)) {
    static NSCache<NSString *, UIImage *> *kept;
    static NSMutableDictionary<NSString *, NSMutableArray *> *waiting;
    static NSURLSession *session;
    if (!kept) {
        kept = [NSCache new];
        kept.countLimit = 120;
        waiting = [NSMutableDictionary dictionary];
        NSURLSessionConfiguration *how = NSURLSessionConfiguration.defaultSessionConfiguration;
        NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        how.URLCache = [[NSURLCache alloc] initWithMemoryCapacity:0 diskCapacity:40 * 1024 * 1024 directoryURL:[caches URLByAppendingPathComponent:@"lucid-covers"]];
        how.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad;   // a picture's address is its own digest
        how.timeoutIntervalForRequest = 15;
        session = [NSURLSession sessionWithConfiguration:how];
    }
    Ivar url = class_getInstanceVariable(object_getClass(art), "previousLoadedURL"), next = class_getInstanceVariable(object_getClass(art), "image");
    if (!url || !next) return nil;
    ptrdiff_t at = ivar_getOffset(url), room = ivar_getOffset(next) - at;
    NSString *address = room > 0 && room <= 32 ? SGRLucidURLAt((const char *)(__bridge const void *)art + at, room) : nil;
    if (![address hasPrefix:@"https://"]) return pictureIn(art).image;   // a local file's: as it is
    for (NSString *small in @[@"ab67616d00004851", @"ab67616d00001e02"]) address = [address stringByReplacingOccurrencesOfString:small withString:full ? @"ab67616d0000b273" : @"ab67616d00001e02"];   // 640, 300
    UIImage *had = [kept objectForKey:address];
    if (had) return had;
    if (waiting[address]) { [waiting[address] addObject:[done copy]]; return nil; }
    waiting[address] = [NSMutableArray arrayWithObject:[done copy]];
    [[session dataTaskWithURL:[NSURL URLWithString:address] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (image) [kept setObject:image forKey:address];
            NSArray *all = waiting[address];
            [waiting removeObjectForKey:address];
            if (image) for (dispatch_block_t one in all) one();
            else SGTrace(@"lucid", @"playlist: no large cover (%@)", error.localizedDescription);
        });
    }] resume];
    return nil;
}

void SGRLucidPlaylistRow(UIView *cell, UIView *row) {
    static char kActiveKey, kTrackTitleKey, kTrackLineKey, kTrackArtKey, kSeenKey, kMediaKey;
    if (![cell.accessibilityIdentifier hasPrefix:@"Playlist.ItemCell"]) {
        ((UIView *)objc_getAssociatedObject(cell, &kRowKey)).hidden = YES;
        return;
    }
    UICollectionView *list = [cell.superview isKindOfClass:UICollectionView.class] ? (UICollectionView *)cell.superview : nil;
    if (list && list != sg_songs) {
        sg_songs = list;
        static id observer;
        if (!observer) observer = [NSNotificationCenter.defaultCenter addObserverForName:@"SGTOptionChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            static NSInteger was = -1;
            NSInteger now = SGRLucidPlaylist();
            if (now == was || !sg_songs) return;
            was = now;
            for (UICollectionViewCell *shown in sg_songs.visibleCells) [shown setNeedsLayout], [shown invalidateIntrinsicContentSize];
            [sg_songs.collectionViewLayout invalidateLayout];
        }];
    }
    BOOL active = plays(cell);
    NSNumber *was = objc_getAssociatedObject(cell, &kActiveKey);
    if (!was || was.boolValue != active) {
        objc_setAssociatedObject(cell, &kActiveKey, @(active), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (fabs(cell.bounds.size.height - SGRLucidTrackHeight(cell)) > 0.5) [(UICollectionViewCell *)cell invalidateIntrinsicContentSize];
    }
    SGRLucidPlaylistLook look = SGRLucidPlaylist();
    BOOL drawn = look != SGRLucidPlaylistCovers || active;
    SGRLucidTrack *track = objc_getAssociatedObject(cell, &kRowKey);
    UIView *art = SGRFindByIdentifier(row, @"Encore.ImageView", &kTrackArtKey), *media = SGRFindByIdentifier(row, @"TrackRowElement.Media", &kMediaKey);
    UIView *title = SGRFindByIdentifier(row, @"Track.Row.Content.Title-internal", &kTrackTitleKey), *line = SGRFindByIdentifier(row, @"Track.Row.Content.Subtitle-internal", &kTrackLineKey);
    if (!title) return;
    UIView *words = title;   // the two lines' stack: up to the one that stands beside the picture
    while (words.superview && media && ![media isDescendantOfView:words.superview] && words != row) words = words.superview;
    if (words == row || !media) words = nil;
    CGFloat seen = drawn ? 0 : 1;
    if (media.alpha != seen) media.alpha = seen;
    if (words.alpha != seen) words.alpha = seen;
    if (!drawn) {
        track.hidden = YES;
        return;
    }
    if (!track) {
        track = [SGRLucidTrack new];
        objc_setAssociatedObject(cell, &kRowKey, track, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    track.hidden = NO;
    if (track.superview != cell) [cell insertSubview:track atIndex:0];
    else if (cell.subviews.firstObject != track) [cell sendSubviewToBack:track];
    if (!CGRectEqualToRect(track.frame, cell.bounds)) track.frame = cell.bounds;
    if (track.alpha != row.alpha) track.alpha = row.alpha;
    UIImageView *picture = pictureIn(art);
    NSIndexPath *path = [list indexPathForCell:(UICollectionViewCell *)cell];
    NSString *(^said)(UIView *) = ^NSString *(UIView *label) { return [label isKindOfClass:UILabel.class] ? ((UILabel *)label).text : nil; };
    __weak UIView *weakRow = row, *weakHost = cell;
    void (^again)(UIView *) = ^(UIView *host) { if (weakRow) SGRLucidPlaylistRow(host, weakRow); };
    UIImage *cover = look == SGRLucidPlaylistWords || !picture.image ? nil : largeCover(art, NO, ^{ if (weakHost) again(weakHost); });
    [track show:cover title:said(title) line:said(line) number:path ? path.item + 1 : 0 plays:active words:look == SGRLucidPlaylistWords];
    if ([title isKindOfClass:UILabel.class]) follow((UILabel *)title, cell, again);
    if ([line isKindOfClass:UILabel.class]) follow((UILabel *)line, cell, again);
    if (picture && !objc_getAssociatedObject(picture, &kSeenKey)) {
        objc_setAssociatedObject(picture, &kSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weakCell = cell;
        SGRObserveImage(picture, ^(UIImageView *view) { if (weakCell) again(weakCell); });
    }
}

void SGRLucidPills(UIView *toolbar) {
    if (!toolbar) return;
    SGForEachView(toolbar, ^(UIView *v) {
        if ([v isKindOfClass:UIVisualEffectView.class]) {
            if (!v.hidden) v.hidden = YES;
        } else if ([v isKindOfClass:UILabel.class]) {
            UIColor *ink = [UIColor colorWithWhite:1 alpha:0.82];
            if (![((UILabel *)v).textColor isEqual:ink]) ((UILabel *)v).textColor = ink;
        } else if ([v isKindOfClass:UIScrollView.class]) {   // the words from the page's own edge, without a box to stand in
            CGAffineTransform aside = CGAffineTransformMakeTranslation(-12, 0);
            for (UIView *held in v.subviews) if (held.bounds.size.width > 100 && !CGAffineTransformEqualToTransform(held.transform, aside)) held.transform = aside;
        }
    });
}

void SGRLucidFade(UIView *picture, CGFloat height) {
    CAGradientLayer *mask = (CAGradientLayer *)picture.layer.mask;
    if (![mask isKindOfClass:CAGradientLayer.class]) {
        mask = [CAGradientLayer layer];
        mask.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0.28].CGColor, (id)UIColor.clearColor.CGColor];
        picture.layer.mask = mask;
    }
    CGFloat whole = MAX(1, picture.bounds.size.height);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    mask.frame = picture.bounds;
    mask.locations = @[@0, @(MAX(0, (whole - height) / whole)), @(MAX(0, (whole - height * 0.38) / whole)), @1];
    [CATransaction commit];
}

%hook _TtC12Element_List21SupplementaryItemView
- (void)layoutSubviews {
    %orig;
    UIView *view = (UIView *)self;
    UICollectionView *list = (UICollectionView *)view.superview;
    if (![list isKindOfClass:UICollectionView.class] || ![list.accessibilityIdentifier isEqualToString:@"BrowsePage.ContentScrollView"]) return;
    // the bands go from edge to edge, the words between them do not
    for (UIView *sub in view.subviews) {
        CGRect frame = CGRectInset(view.bounds, SGRLucidPageIn, 0);
        if (frame.size.width > 100 && !CGRectEqualToRect(sub.frame, frame)) sub.frame = frame;
    }
}
%end

%hook _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton
- (void)layoutSubviews {
    %orig;
    if ([((UIView *)self).accessibilityIdentifier isEqualToString:@"Components.UI.CardLibrary"]) libraryCard((UIView *)self);
    else if (isAdd((UIView *)self)) addCard((UIView *)self);
}
%end

%hook _TtC28EncoreConsumerMobile_BaseKit14FilterChipView
- (void)layoutSubviews {
    %orig;
    chip((UIView *)self);
}
%end

%ctor {
    if (!SGRLucidTheme()) return;
    %init;
}

#pragma mark - Home's songs

// "Your recent rotation": three songs, Spotify's three rows of 64. They are tiles of the wall here in the same room, the first
// as tall as the three were and the other two beside it; strips; or, for Cards, the same tiles apart and round.
@interface SGRLucidSong : UIView
@property (nonatomic, weak) UIControl *menu;   // Spotify's own ⋯, which ours presses
- (void)show:(UIImage *)cover title:(NSString *)title line:(NSString *)line plays:(BOOL)plays;
@end
@implementation SGRLucidSong {
    UIImageView *_cover, *_foot;
    UILabel *_title, *_line;
    SGRGlyphView *_sign;
    UIButton *_more;
    UIImage *_from;
    BOOL _plays;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _foot = [[UIImageView alloc] initWithImage:SGRLucidFootShade()];
    _title = [UILabel new];
    _title.textColor = UIColor.whiteColor;
    _line = [UILabel new];
    _line.textColor = [UIColor colorWithWhite:1 alpha:0.66];
    _sign = [[SGRGlyphView alloc] initWithSymbol:@"waveform" pointSize:15 weight:UIImageSymbolWeightSemibold];
    _sign.tintColor = UIColor.whiteColor;
    _sign.contentMode = UIViewContentModeCenter;
    _more = [UIButton buttonWithType:UIButtonTypeSystem];
    [_more setImage:[UIImage systemImageNamed:@"ellipsis" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    _more.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
    _more.layer.shadowOpacity = 0.5;   // seen on a light cover too
    _more.layer.shadowRadius = 4;
    _more.layer.shadowOffset = CGSizeZero;
    _more.accessibilityLabel = @"More options";
    [_more addTarget:self action:@selector(more) forControlEvents:UIControlEventTouchUpInside];
    for (UIView *part in @[_cover, _foot, _title, _line, _sign, _more]) [self addSubview:part];
    return self;
}
- (void)more { [self.menu sendActionsForControlEvents:UIControlEventTouchUpInside]; }
// All but the ⋯ is Spotify's row's, under this.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == _more ? hit : nil;
}
- (void)show:(UIImage *)cover title:(NSString *)title line:(NSString *)line plays:(BOOL)plays {
    if (_from != cover) {
        BOOL first = !_from && self.window;
        _from = cover;
        _cover.image = cover;
        if (first && cover) {
            CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
            in.fromValue = @0;
            in.duration = 0.22;
            [_cover.layer addAnimation:in forKey:@"in"];
        }
    }
    _plays = plays;
    _title.text = title;
    _line.text = line;
    _more.hidden = !self.menu;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    SGRLucidRowsLook look = SGRLucidRows();
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    BOOL strip = look == SGRLucidRowsStrips, large = !strip && h > 150;
    self.layer.cornerRadius = look == SGRLucidRowsCards ? 13 : 0;
    UIFont *font = strip ? SGRLucidTitleFont(18) : SGRLucidTitleFont(large ? 22 : 15), *small = SGRLucidFont(large || strip ? 13.5 : 12, UIFontWeightMedium);
    if (![_title.font isEqual:font]) _title.font = font;
    if (![_line.font isEqual:small]) _line.font = small;
    CGFloat in = large || strip ? 14 : 11, a = ceil(font.lineHeight), b = _line.text.length ? ceil(small.lineHeight) : 0;
    _cover.frame = _foot.frame = self.bounds;
    _foot.hidden = strip;
    _sign.hidden = !_plays;
    _more.frame = strip ? CGRectMake(w - 46, 0, 46, h) : CGRectMake(w - 42, 0, 42, 40);
    CGFloat y = strip ? floor((h - a - b) / 2) : h - in - a - b + 3, x = in;
    if (_plays) {
        _sign.frame = strip ? CGRectMake(in, 0, 22, h) : CGRectMake(in, 10, 22, 20);
        if (strip) x += 32;
    }
    CGFloat wide = MAX(0, w - x - (strip ? 50 : in));
    _title.frame = CGRectMake(x, y, wide, a);
    _line.frame = CGRectMake(x, y + a, wide, b);
    if (!strip) {
        if (_cover.image != _from) _cover.image = _from;
        return;
    }
    if (!_from || CGSizeEqualToSize(_cover.image.size, self.bounds.size)) return;
    UIImage *from = _from;
    __weak SGRLucidSong *weakSelf = self;
    SGRLucidBandPicture(from, self.bounds.size, ^(UIImage *picture) {
        SGRLucidSong *song = weakSelf;
        if (song && song->_from == from && SGRLucidRows() == SGRLucidRowsStrips) song->_cover.image = picture;
    });
}
@end

// The list of Home's songs a cell is in; nil for any other cell.
static UICollectionView *songsOf(UIView *cell) {
    UIView *list = cell.superview;
    if (list && ![list isKindOfClass:UICollectionView.class]) list = list.superview;   // it scrolls in a view of its own
    return [list isKindOfClass:UICollectionView.class] && [list.accessibilityIdentifier isEqualToString:@"ContentEvaluationListCarouselElement"] ? (UICollectionView *)list : nil;
}

// Where a row stands as a tile: three rows make a page, and a page that is not full stays in rows.
static CGRect songPlace(UICollectionView *list, UICollectionViewLayoutAttributes *a) {
    CGRect row = a.frame;
    NSInteger at = a.indexPath.item % 3, count = [list numberOfItemsInSection:a.indexPath.section];
    if (SGRLucidRows() == SGRLucidRowsStrips || a.indexPath.item - at + 3 > count || row.size.height < 40 || row.size.height > 90 || row.size.width < 260) return row;
    CGFloat gap = SGRLucidRows() == SGRLucidRowsCards ? 8 : 0, tall = row.size.height * 3, top = row.origin.y - at * row.size.height, half = (tall - gap) / 2;
    if (at == 0) return CGRectMake(row.origin.x, top, tall, tall);
    return CGRectMake(row.origin.x + tall + gap, top + (at - 1) * (half + gap), row.size.width - tall - gap, half);
}

static void homeSong(UICollectionViewCell *cell, UICollectionView *list) {
    static char kSongKey, kRowViewKey, kArtViewKey, kNameKey, kByKey, kMenuKey, kPlayKey, kSeenKey;
    UIView *props = cell.contentView.subviews.firstObject;
    if (![NSStringFromClass(object_getClass(props)) containsString:@"RetrievalRowProps"]) return;
    SGRLucidSong *song = objc_getAssociatedObject(cell, &kSongKey);
    if (!song) {
        song = [SGRLucidSong new];
        objc_setAssociatedObject(cell, &kSongKey, song, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (song.superview != cell.contentView) [cell.contentView addSubview:song];
    else if (cell.contentView.subviews.lastObject != song) [cell.contentView bringSubviewToFront:song];
    if (!CGRectEqualToRect(song.frame, cell.bounds)) song.frame = cell.bounds;
    UIView *row = SGRFindByIdentifier(props, @"Components.UI.RetrievalRowElementUI_Loaded", &kRowViewKey);
    if (!row) {   // Spotify's grey row until the song is there
        for (UIView *sub in props.subviews) if (sub.alpha != 0) sub.alpha = 0;
        [song show:nil title:nil line:nil plays:NO];
        return;
    }
    for (UIView *sub in props.subviews) if ((sub == row || [row isDescendantOfView:sub]) && sub.alpha != 1) sub.alpha = 1;
    for (UIView *sub in row.subviews) if (sub.alpha != 0) sub.alpha = 0;   // the row itself takes the touch
    UIView *art = SGRFindByIdentifier(row, @"Encore.ImageView", &kArtViewKey), *title = SGRFindByIdentifier(row, @"Encore.Label-internal", &kNameKey);
    UIView *by = SGRFindByIdentifier(row, @"RetrievalRowElementUI.Subtitle.Label-internal", &kByKey), *play = SGRFindByIdentifier(row, @"Components.UI.PlayIndicator", &kPlayKey);
    UIView *menu = SGRFindByIdentifier(row, @"Components.UI.ContextMenuButton*", &kMenuKey);
    song.menu = [menu isKindOfClass:UIControl.class] ? (UIControl *)menu : nil;
    UIImageView *picture = pictureIn(art);
    __weak UICollectionViewCell *weakCell = cell;
    void (^again)(void) = ^{
        UICollectionViewCell *now = weakCell;
        UICollectionView *in = now ? songsOf(now) : nil;
        if (in) homeSong(now, in);
    };
    UIImage *cover = picture.image ? largeCover(art, YES, again) : nil;
    [song show:cover title:[title isKindOfClass:UILabel.class] ? ((UILabel *)title).text : nil line:[by isKindOfClass:UILabel.class] ? ((UILabel *)by).text : nil plays:play && !play.hidden];
    if ([title isKindOfClass:UILabel.class]) follow((UILabel *)title, cell, ^(UIView *host) { again(); });
    if ([by isKindOfClass:UILabel.class]) follow((UILabel *)by, cell, ^(UIView *host) { again(); });
    if (picture && !objc_getAssociatedObject(picture, &kSeenKey)) {
        objc_setAssociatedObject(picture, &kSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRObserveImage(picture, ^(UIImageView *view) { again(); });
    }
}

%group LucidSongs
%hook _TtC12Element_List18CollectionViewCell
- (void)applyLayoutAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionView *list = songsOf((UIView *)self);
    if (!list) { %orig; return; }
    UICollectionViewLayoutAttributes *tile = [attributes copy];
    tile.frame = songPlace(list, attributes);
    %orig(tile);
}
- (void)layoutSubviews {
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UICollectionView *list = songsOf(cell);
    if (list) {   // a new cell is given its place before it is in the list
        NSIndexPath *path = [list indexPathForCell:cell];
        UICollectionViewLayoutAttributes *a = path ? [list layoutAttributesForItemAtIndexPath:path] : nil;
        if (a) {
            CGRect place = songPlace(list, a);
            if (!CGRectEqualToRect(cell.frame, place)) cell.frame = place;
        }
    }
    %orig;
    if (list) homeSong(cell, list);
}
%end

// The layout still has them as rows: which song stands at a point is asked of the tiles.
%hook UICollectionView
- (NSIndexPath *)indexPathForItemAtPoint:(CGPoint)point {
    UICollectionView *list = (UICollectionView *)self;
    if (![list.accessibilityIdentifier isEqualToString:@"ContentEvaluationListCarouselElement"]) return %orig;
    for (UICollectionViewCell *cell in list.visibleCells) if (CGRectContainsPoint([cell convertRect:cell.bounds toView:list], point)) return [list indexPathForCell:cell];
    return %orig;
}
%end
%end

%ctor {
    if (!SGRedesignedUI() || !SGRLucidTheme()) return;
    %init(LucidSongs);
}
