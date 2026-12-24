#import "Core/SGCore.h"
#import "Core/SGSmooth.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRMusicIcons.h"
#import "SGRLucid.h"
#import "LucidMenu.h"
#import "LucidStage.h"
#import "Core/SGThemeOptions.h"

static const CGFloat kRow = 48, kTallRow = 60, kHead = 76, kKeys = 74, kSide = 18;

// A row or a key: lit while a finger is on it.
@interface SGRLucidMenuKey : UIControl
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *title, *value;
@property (nonatomic, strong) UIView *line;
@end
@implementation SGRLucidMenuKey
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = [UIImageView new];
    _icon.contentMode = UIViewContentModeCenter;
    _icon.tintColor = UIColor.whiteColor;
    _title = [UILabel new];
    _title.textColor = UIColor.whiteColor;
    _value = [UILabel new];
    _value.textColor = [UIColor colorWithWhite:1 alpha:0.55];
    _line = [UIView new];
    _line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    for (UIView *view in @[_icon, _title, _value, _line]) {
        view.userInteractionEnabled = NO;
        [self addSubview:view];
    }
    self.isAccessibilityElement = YES;
    return self;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    UIColor *colour = highlighted ? [UIColor colorWithWhite:1 alpha:0.12] : UIColor.clearColor;
    if (highlighted) self.backgroundColor = colour;
    else [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self.backgroundColor = colour; } completion:nil];
}
@end

static UIImage *symbol(NSString *name, CGFloat size) {
    return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightRegular]];
}

// Three passes of a running mean along a line of pixels, about a gaussian.
static void soften(uint8_t *pixels, size_t count, size_t lines, size_t step, size_t next, int reach) {
    uint8_t *row = malloc(count);
    for (size_t line = 0; line < lines; line++) for (int c = 0; c < 3; c++) for (int pass = 0; pass < 3; pass++) {
        uint8_t *at = pixels + line * next + c;
        for (size_t i = 0; i < count; i++) row[i] = at[i * step];
        int sum = 0, width = 2 * reach + 1;
        for (int i = -reach; i <= reach; i++) sum += row[MAX(0, MIN((int)count - 1, i))];
        for (int i = 0; i < (int)count; i++) {
            at[i * step] = (uint8_t)(sum / width);
            sum += row[MIN((int)count - 1, i + reach + 1)] - row[MAX(0, i - reach)];
        }
    }
    free(row);
}

// The window as it stands, small and softened: one picture, so fading it in costs nothing, and it is there under Reduce
// Transparency too.
static UIImage *blurred(UIWindow *window) {
    CFTimeInterval from = CACurrentMediaTime();
    CGSize size = window.bounds.size;
    size_t wide = 120, tall = (size_t)round(120 * size.height / MAX(1, size.width));
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, wide, tall, 8, wide * 4, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGColorSpaceRelease(space);
    if (!context) return nil;
    CGContextTranslateCTM(context, 0, tall);
    CGContextScaleCTM(context, 1, -1);
    UIGraphicsPushContext(context);
    [window drawViewHierarchyInRect:CGRectMake(0, 0, wide, tall) afterScreenUpdates:NO];
    UIGraphicsPopContext();
    uint8_t *pixels = CGBitmapContextGetData(context);
    soften(pixels, wide, tall, 4, wide * 4, 4);
    soften(pixels, tall, wide, wide * 4, 4, 4);
    CGImageRef made = CGBitmapContextCreateImage(context);
    UIImage *image = [UIImage imageWithCGImage:made];
    CGImageRelease(made);
    CGContextRelease(context);
    SGLog(@"lucid menu: page blurred in %.1f ms", (CACurrentMediaTime() - from) * 1000);
    return image;
}

// The four keys, by what Spotify calls them. In another language none is known and every row stays a row.
static NSInteger keyFor(NSString *name) {
    NSString *said = name.lowercaseString;
    BOOL adds = [said hasPrefix:@"add to"];
    if ([said containsString:@"liked songs"] && (adds || [said hasPrefix:@"remove from"])) return 0;
    if (adds && [said containsString:@"playlist"]) return 1;
    if (adds && [said containsString:@"queue"]) return 2;
    return [said isEqualToString:@"share"] ? 3 : NSNotFound;
}

// The owner chose to have every way of docs/concepts/lucid/playlist.html (2026-12-21) and the card there was.
typedef NS_ENUM(NSInteger, SGRLucidMenuLook) { SGRLucidMenuBar, SGRLucidMenuPage, SGRLucidMenuWords, SGRLucidMenuCard };
static const CGFloat kBarSide = 10, kBarTall = 132, kGrid = 84;

// What a row does in a word, and its sign; the order they stand in. By what Spotify calls them, in English: in another
// language the rows are rows.
static NSInteger shortFor(NSString *name, NSString **word, NSString **sign) {
    static NSArray<NSArray *> *known;
    if (!known) known = @[
        @[@"add to this playlist", @"Add songs", @"plus"], @[@"add to liked songs", @"Like", @"+heart"], @[@"remove from liked songs", @"Liked", @"-heart"],
        @[@"add to playlist", @"Playlist", @"plus"], @[@"share", @"Share", @"square.and.arrow.up"], @[@"edit playlist", @"Edit", @"line.3.horizontal"],
        @[@"add to queue", @"Queue", @"text.line.last.and.arrowtriangle.forward"], @[@"download", @"Download", @"arrow.down"],
        @[@"sort", @"Sort", @"arrow.up.arrow.down"], @[@"name & details", @"Details", @"pencil"], @[@"go to album", @"Album", @"square.stack"],
        @[@"go to artist", @"Artist", @"music.mic"], @[@"start a jam", @"Jam", @"person.2"], @[@"make playlist private", @"Private", @"lock"], @[@"make playlist public", @"Public", @"globe"],
        @[@"go to song radio", @"Radio", @"dot.radiowaves.left.and.right"], @[@"sleep timer", @"Sleep", @"moon"],
        @[@"invite collaborators", @"Invite", @"person.badge.plus"], @[@"add to other playlist", @"Copy to", @"plus.square.on.square"],
    ];
    NSString *said = name.lowercaseString;
    for (NSUInteger i = 0; i < known.count; i++) if ([said isEqualToString:known[i][0]]) {
        if (word) *word = known[i][1];
        if (sign) *sign = [known[i][2] hasSuffix:@"heart"] ? SGRLikedSymbol([known[i][2] hasPrefix:@"-"]) : known[i][2];
        return (NSInteger)i;
    }
    return NSNotFound;
}

@interface SGRLucidMenu () <UIGestureRecognizerDelegate>
@end

@implementation SGRLucidMenu {
    UIView *_shade, *_card;
    UIImageView *_blur, *_pane, *_rim, *_picture;
    UIScrollView *_list;
    CGFloat _tall;
    BOOL _left, _in, _more;
    SGRLucidMenuLook _look;
    UIImageView *_face;          // the light it stands on, but for the card
    UIView *_dark, *_bar;        // _bar: the now playing bar as it stood, at the panel's foot
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    for (UIView *view in self.subviews.copy) [view removeFromSuperview];   // the other themes' sheet
    self.accessibilityIdentifier = @"SGR.LucidMenu";
    _look = (SGRLucidMenuLook)MAX(0, MIN(3, SGThemeChoice(@"lucid.menu", 0)));
    _blur = [UIImageView new];
    _blur.alpha = 0;
    _shade = [UIView new];
    _shade.backgroundColor = [UIColor colorWithWhite:0 alpha:0.42];
    _shade.alpha = 0;
    _shade.isAccessibilityElement = YES;
    _shade.accessibilityLabel = @"Close";
    _shade.accessibilityTraits = UIAccessibilityTraitButton;
    [_shade addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];
    _card = [UIView new];
    _card.alpha = 0;
    _pane = [UIImageView new];
    _rim = [UIImageView new];
    _list = [UIScrollView new];
    _list.showsVerticalScrollIndicator = NO;
    _list.alwaysBounceVertical = NO;
    _list.delaysContentTouches = NO;
    _list.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _list.clipsToBounds = YES;
    for (UIView *view in @[_blur, _shade, _card]) [self addSubview:view];
    if (_look != SGRLucidMenuCard) {
        _face = [UIImageView new];
        _face.contentMode = UIViewContentModeScaleAspectFill;
        _face.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1];
        _face.image = SGRLucidNoArt().light;
        _dark = [UIView new];
        _dark.backgroundColor = [UIColor colorWithWhite:0.02 alpha:_look == SGRLucidMenuBar ? 0.34 : 0.5];
        [_card addSubview:_face];
        [_card addSubview:_dark];
        _card.clipsToBounds = YES;
        _card.layer.cornerCurve = kCACornerCurveContinuous;
    }
    for (UIView *view in @[_pane, _list, _rim]) [_card addSubview:view];
    _pane.hidden = _look != SGRLucidMenuCard;
    _rim.hidden = _look == SGRLucidMenuPage || _look == SGRLucidMenuWords;
    UIPanGestureRecognizer *pull = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pulled:)];
    pull.delegate = self;
    [_card addGestureRecognizer:pull];
    return self;
}

- (CGFloat)height { return _tall; }

- (UILabel *)label:(NSString *)text font:(UIFont *)font white:(CGFloat)alpha in:(UIView *)host {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = font;
    label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
    [host addSubview:label];
    return label;
}

#pragma mark the new ways

- (UIImageView *)pictureAt:(CGRect)frame corner:(CGFloat)corner {
    _picture = [[UIImageView alloc] initWithFrame:frame];
    _picture.contentMode = UIViewContentModeScaleAspectFill;
    _picture.clipsToBounds = YES;
    _picture.layer.cornerRadius = corner;
    _picture.layer.cornerCurve = kCACornerCurveContinuous;
    _picture.image = self.cover.image;
    [_list addSubview:_picture];
    return _picture;
}

- (void)light:(UIImage *)picture {
    if (!picture) return;
    __weak UIImageView *face = _face;
    SGRLucidLight(picture, ^(UIImage *light) { face.image = light; });
}

// The rows that go by one word, in their order, and the rest as Spotify has them.
- (NSArray<NSNumber *> *)known:(NSMutableArray<NSNumber *> *)rest {
    NSMutableArray<NSNumber *> *known = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.names.count; i++) [shortFor(self.names[i], NULL, NULL) == NSNotFound ? rest : known addObject:@(i)];
    [known sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        return [@(shortFor(self.names[a.unsignedIntegerValue], NULL, NULL)) compare:@(shortFor(self.names[b.unsignedIntegerValue], NULL, NULL))];
    }];
    return known;
}

- (CGFloat)grid:(NSArray<NSNumber *> *)rows from:(CGFloat)y width:(CGFloat)W side:(CGFloat)side {
    CGFloat wide = floor((W - 2 * side) / 4);
    for (NSUInteger n = 0; n < rows.count; n++) {
        NSUInteger i = rows[n].unsignedIntegerValue;
        NSString *word = nil, *sign = nil;
        shortFor(self.names[i], &word, &sign);
        SGRLucidMenuKey *made = [self keyAt:i];
        made.frame = CGRectMake(side + (n % 4) * wide, y + (n / 4) * kGrid, wide, kGrid - 6);
        made.layer.cornerRadius = 14;
        made.icon.image = symbol(sign, 22);
        made.icon.frame = CGRectMake(0, 10, wide, 30);
        made.title.text = word;
        made.title.font = SGRLucidFont(13, UIFontWeightMedium);
        made.title.textAlignment = NSTextAlignmentCenter;
        made.title.alpha = 0.8;
        made.title.frame = CGRectMake(0, 46, wide, 18);
        made.line.hidden = YES;
        if ([self.premium containsIndex:i]) made.icon.alpha = made.title.alpha = 0.5;
    }
    return y + ((rows.count + 3) / 4) * kGrid;
}

- (CGFloat)row:(NSUInteger)i at:(CGFloat)y width:(CGFloat)W side:(CGFloat)side height:(CGFloat)h icon:(BOOL)icons size:(CGFloat)size {
    NSString *value = [self.premium containsIndex:i] ? @"Premium" : i < self.details.count ? self.details[i] : @"";
    if (![value length] && [self.names[i] hasSuffix:@" Jam"]) value = @"";
    SGRLucidMenuKey *made = [self keyAt:i];
    made.frame = CGRectMake(0, y, W, h);
    made.line.hidden = YES;
    CGFloat x = side + (icons ? 40 : 0), room = W - x - side;
    id icon = icons && i < self.icons.count ? self.icons[i] : nil;
    if ([icon isKindOfClass:UIImage.class]) {
        made.icon.image = icon;
        made.icon.contentMode = ((UIImage *)icon).isSymbolImage ? UIViewContentModeCenter : UIViewContentModeScaleAspectFit;
        made.icon.frame = CGRectMake(side, (h - 23) / 2, 23, 23);
        made.icon.alpha = 0.9;
    }
    BOOL on = [self.on containsIndex:i];
    made.value.font = SGRLucidFont(14, UIFontWeightMedium);
    made.value.text = on ? nil : value;
    CGFloat says = made.value.text.length ? MIN(room * 0.55, ceil([value sizeWithAttributes:@{NSFontAttributeName: made.value.font}].width)) : on ? 24 : 0;
    made.value.textAlignment = NSTextAlignmentRight;
    made.value.frame = CGRectMake(W - side - says, 0, says, h);
    made.title.text = self.names[i];
    made.title.font = size > 24 ? SGRLucidTitleFont(size) : SGRLucidFont(size, UIFontWeightMedium);
    made.title.frame = CGRectMake(x, 0, room - (says ? says + 12 : 0), h);
    if ([self.title isEqualToString:@"Create"] && says && ![self.premium containsIndex:i] && size < 24) {   // the name whole, what it makes under it
        h += 14;
        made.frame = CGRectMake(0, y, W, h);
        if (made.icon.image) made.icon.frame = CGRectMake(side, (h - 23) / 2, 23, 23);
        made.title.frame = CGRectMake(x, 8, room, 24);
        made.value.frame = CGRectMake(x, 32, room, 20);
        made.value.textAlignment = NSTextAlignmentLeft;
        made.value.adjustsFontSizeToFitWidth = YES;
        made.value.minimumScaleFactor = 0.8;
    }
    if (on) {
        UIImageView *tick = [[UIImageView alloc] initWithImage:symbol(@"checkmark", 16)];
        tick.tintColor = UIColor.whiteColor;
        tick.contentMode = UIViewContentModeCenter;
        tick.frame = made.value.frame;
        [made addSubview:tick];
    }
    return y + h;
}

- (BOOL)hasIcons {
    for (id icon in self.icons) if (icon != NSNull.null) return YES;
    return NO;
}

- (UIButton *)button:(NSString *)name at:(CGRect)frame does:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = frame;
    button.accessibilityLabel = name;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [_list addSubview:button];
    return button;
}

// Out of the bar: the panel stands on it, as wide, and the bar is its foot.
- (void)buildBar {
    CGFloat W = self.bounds.size.width - 2 * kBarSide, y = 14;
    NSString *subject = self.subject.length ? self.subject : self.title;
    if (subject.length) {
        BOOL pictured = self.cover != nil, two = self.about.length > 0;
        if (pictured) [self pictureAt:CGRectMake(18, y + 4, 50, 50) corner:8];
        CGFloat x = pictured ? 82 : 20;
        [self label:subject font:SGRLucidTitleFont(19) white:1 in:_list].frame = CGRectMake(x, two ? y + 5 : y + 16, W - x - 20, 26);
        if (two) [self label:self.about font:SGRLucidFont(14, UIFontWeightMedium) white:0.6 in:_list].frame = CGRectMake(x, y + 31, W - x - 20, 19);
        y += 72;
    }
    NSMutableArray<NSNumber *> *rest = [NSMutableArray array];
    NSArray<NSNumber *> *known = [self known:rest];
    NSUInteger keys = known.count >= 8 ? 8 : known.count >= 4 ? 4 : 0;
    if (keys) y = [self grid:[known subarrayWithRange:NSMakeRange(0, keys)] from:y width:W side:8];
    NSMutableIndexSet *shown = [NSMutableIndexSet indexSet];
    for (NSNumber *i in [known subarrayWithRange:NSMakeRange(0, keys)]) [shown addIndex:i.unsignedIntegerValue];
    NSUInteger left = self.names.count - shown.count;
    BOOL icons = [self hasIcons], folds = keys && left > (keys == 8 ? 2 : 6) && !_more;
    NSUInteger first = !folds ? left : keys == 8 ? 0 : 4;
    for (NSUInteger i = 0; i < self.names.count && first; i++) if (![shown containsIndex:i]) first--, y = [self row:i at:y width:W side:20 height:48 icon:icons size:16.5];
    if (folds) {
        UIButton *more = [self button:@"More" at:CGRectMake(0, y, W, 50) does:@selector(more)];
        UILabel *word = [self label:@"More" font:SGRLucidFont(16.5, UIFontWeightMedium) white:0.85 in:more];
        word.frame = CGRectMake(20, 0, 200, 50);
        UIImageView *go = [[UIImageView alloc] initWithImage:symbol(@"chevron.up", 14)];
        go.tintColor = [UIColor colorWithWhite:1 alpha:0.6];
        go.contentMode = UIViewContentModeCenter;
        go.frame = CGRectMake(W - 44, 0, 24, 50);
        [more addSubview:go];
        y += 50;
    }
    y += 8;
    _tall = y;
    CGFloat foot = _bar ? kBarTall : MAX(0, self.window.safeAreaInsets.bottom - kBarSide), most = self.bounds.size.height - self.window.safeAreaInsets.top - 12 - kBarSide - foot;
    CGFloat shown_ = MIN(y, most), H = shown_ + foot;
    _blur.frame = _shade.frame = self.bounds;
    _card.frame = CGRectMake(kBarSide, self.bounds.size.height - kBarSide - H, W, H);
    _card.layer.cornerRadius = MAX(10, MIN(40, SGRLucidNow()->corner));
    _face.frame = _dark.frame = CGRectMake(0, 0, W, MAX(H, 700));
    _rim.frame = _card.bounds;
    _bar.frame = CGRectMake(0, H - kBarTall, W, kBarTall);
    _list.frame = CGRectMake(0, 0, W, shown_);
    _list.contentSize = CGSizeMake(W, y);
    CGFloat radius = _card.layer.cornerRadius, edge = radius + 3;
    _rim.image = [SGRLucidRim(radius) resizableImageWithCapInsets:UIEdgeInsetsMake(edge, edge, edge, edge) resizingMode:UIImageResizingModeStretch];
}

- (void)more {
    _more = YES;
    UIView *was = [_list snapshotViewAfterScreenUpdates:NO];
    CGRect stood = _card.frame;
    [UIView performWithoutAnimation:^{ [self build]; }];
    CGRect now = _card.frame, bar = _bar.frame;
    _card.frame = stood;
    _bar.frame = CGRectMake(0, stood.size.height - kBarTall, stood.size.width, kBarTall);
    if (was) [_card insertSubview:was aboveSubview:_list];
    _list.alpha = 0;
    SGSmooth(0.5, @"Lucid's menu, more of it");
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self->_card.frame = now;
        self->_bar.frame = bar;
        self->_list.alpha = 1;
        was.alpha = 0;
    } completion:^(BOOL done) { [was removeFromSuperview]; }];
}

// The page itself: the cover stays its head and what can be done stands where the songs were.
- (void)buildPage {
    CGFloat W = self.bounds.size.width, top = self.window.safeAreaInsets.top, y = top + 12;
    BOOL pictured = self.cover.image != nil;
    if (pictured) {
        [self pictureAt:CGRectMake(0, 0, W, W) corner:0];
        CAGradientLayer *fade = [CAGradientLayer layer];
        fade.frame = _picture.bounds;
        fade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0.3].CGColor, (id)UIColor.clearColor.CGColor];
        fade.locations = @[@0, @0.45, @0.8, @1];
        _picture.layer.mask = fade;
        y = W - 112;
    } else y = top + 60;
    NSString *subject = self.subject.length ? self.subject : self.title;
    if (subject.length) {
        UILabel *name = [self label:subject font:SGRLucidTitleFont(38) white:1 in:_list];
        name.adjustsFontSizeToFitWidth = YES;
        name.minimumScaleFactor = 0.6;
        name.frame = CGRectMake(24, y, W - 48, 48);
        y += 52;
        if (self.about.length) [self label:self.about font:SGRLucidFont(15.5, UIFontWeightMedium) white:0.7 in:_list].frame = CGRectMake(24, y, W - 48, 21);
        y += 34;
    }
    NSMutableArray<NSNumber *> *rest = [NSMutableArray array];
    NSArray<NSNumber *> *known = [self known:rest];
    NSMutableIndexSet *shown = [NSMutableIndexSet indexSet];
    if (known.count >= 4) {
        NSArray *four = [known subarrayWithRange:NSMakeRange(0, 4)];
        y = [self grid:four from:y width:W side:10] + 4;
        for (NSNumber *i in four) [shown addIndex:i.unsignedIntegerValue];
    }
    BOOL icons = [self hasIcons];
    for (NSUInteger i = 0; i < self.names.count; i++) if (![shown containsIndex:i]) y = [self row:i at:y width:W side:24 height:46 icon:icons size:17.5];
    [self whole:y];
}

// Words alone, the ones used most large.
- (void)buildWords {
    CGFloat W = self.bounds.size.width, y = self.window.safeAreaInsets.top + 16;
    NSString *subject = self.subject.length ? self.subject : self.title;
    BOOL pictured = self.cover != nil, two = self.about.length > 0;
    if (pictured) [self pictureAt:CGRectMake(34, y, 42, 42) corner:7];
    CGFloat x = pictured ? 88 : 34;
    if (subject.length) {
        [self label:subject font:SGRLucidFont(17, UIFontWeightSemibold) white:1 in:_list].frame = CGRectMake(x, two ? y : y + 10, W - x - 80, 22);
        if (two) [self label:self.about font:SGRLucidFont(14, UIFontWeightMedium) white:0.6 in:_list].frame = CGRectMake(x, y + 22, W - x - 80, 19);
    }
    y += 78;
    NSMutableArray<NSNumber *> *rest = [NSMutableArray array];
    NSArray<NSNumber *> *known = [self known:rest];
    NSUInteger large = known.count >= 3 ? MIN(5, known.count) : self.names.count <= 6 ? self.names.count : 0;
    NSMutableIndexSet *shown = [NSMutableIndexSet indexSet];
    for (NSUInteger n = 0; n < large; n++) {
        NSUInteger i = known.count >= 3 ? known[n].unsignedIntegerValue : n;
        y = [self row:i at:y width:W side:34 height:56 icon:NO size:31];
        [shown addIndex:i];
    }
    if (large) y += 14;
    for (NSUInteger i = 0; i < self.names.count; i++) if (![shown containsIndex:i]) {
        y = [self row:i at:y width:W side:34 height:42 icon:NO size:17.5];
        ((SGRLucidMenuKey *)_list.subviews.lastObject).title.alpha = 0.78;
    }
    [self whole:y];
}

- (void)whole:(CGFloat)y {
    CGSize size = self.bounds.size;
    _tall = y;
    _blur.frame = _shade.frame = _card.frame = self.bounds;
    _face.frame = _dark.frame = _list.frame = _card.bounds;
    _list.contentSize = CGSizeMake(size.width, MAX(size.height, y + self.window.safeAreaInsets.bottom + 24));
    UIButton *close = [self button:@"Close" at:CGRectMake(size.width - 64, self.window.safeAreaInsets.top + 4, 52, 52) does:@selector(close)];
    [close setImage:symbol(@"xmark", 20) forState:UIControlStateNormal];
    close.tintColor = UIColor.whiteColor;
}

- (void)build {
    for (UIView *view in _list.subviews.copy) [view removeFromSuperview];
    if (_look != SGRLucidMenuCard) {
        _picture = nil;
        if (_look == SGRLucidMenuBar) [self buildBar];
        else if (_look == SGRLucidMenuPage) [self buildPage];
        else [self buildWords];
        if (!self.cover) { [self light:SGRNowPlayingArtwork(NULL, NULL)]; return; }
        [self light:self.cover.image];
        // asked for as large as it is shown here: Spotify draws it at its view's size
        UIView *holder = self.cover.superview;
        if (_look == SGRLucidMenuPage && holder.bounds.size.width < 300) holder.bounds = CGRectMake(0, 0, 390, 390);
        __weak SGRLucidMenu *weakSelf = self;
        static char kSeenKey;
        if (objc_getAssociatedObject(self, &kSeenKey)) return;
        objc_setAssociatedObject(self, &kSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRObserveImage(self.cover, ^(UIImageView *view) {
            SGRLucidMenu *menu = weakSelf;
            if (!menu || view != menu.cover || !view.image) return;
            if (menu->_picture) menu->_picture.image = view.image, [menu light:view.image];
            else if (menu->_look == SGRLucidMenuPage) [menu build];
        });
        return;
    }
    _picture = nil;
    CGFloat radius = MAX(10, SGRLucidNow()->corner), W = MIN(self.bounds.size.width - 44, 340), y = 0;
    NSString *subject = self.subject.length ? self.subject : self.title;
    if (subject.length) {
        BOOL pictured = self.cover != nil;
        CGFloat x = kSide + (pictured ? 46 + 13 : 0), wide = W - x - kSide;
        if (pictured) {
            _picture = [[UIImageView alloc] initWithFrame:CGRectMake(kSide, 15, 46, 46)];
            _picture.contentMode = UIViewContentModeScaleAspectFill;
            _picture.clipsToBounds = YES;
            _picture.layer.cornerRadius = MIN(10, radius * 0.4);
            _picture.image = self.cover.image;
            [_list addSubview:_picture];
            __weak SGRLucidMenu *weakSelf = self;
            SGRObserveImage(self.cover, ^(UIImageView *view) {
                SGRLucidMenu *menu = weakSelf;
                if (menu && view == menu.cover && view.image) menu->_picture.image = view.image;
            });
        }
        BOOL two = self.about.length > 0;
        [self label:subject font:SGRLucidTitleFont(17) white:1 in:_list].frame = CGRectMake(x, two ? 17 : 26, wide, 23);
        if (two) [self label:self.about font:SGRLucidFont(13.5, UIFontWeightMedium) white:0.6 in:_list].frame = CGRectMake(x, 41, wide, 18);
        y = kHead;
    }

    NSUInteger at[4] = {NSNotFound, NSNotFound, NSNotFound, NSNotFound}, keys = 0;
    for (NSUInteger i = 0; i < self.names.count; i++) {
        NSInteger key = keyFor(self.names[i]);
        if (key != NSNotFound && at[key] == NSNotFound) at[key] = i, keys++;
    }
    if (keys < 3) keys = 0;   // a row of one or two is not a row of keys
    if (keys) {
        CGFloat wide = (W - 16) / keys, x = 8;
        for (NSInteger key = 0; key < 4; key++) {
            NSUInteger i = at[key];
            if (i == NSNotFound) continue;
            BOOL liked = key == 0 && [self.names[i].lowercaseString hasPrefix:@"remove"];
            NSString *named = @[SGRLikedSymbol(liked), @"plus", @"text.line.last.and.arrowtriangle.forward", @"square.and.arrow.up"][key];
            SGRLucidMenuKey *made = [self keyAt:i];
            made.frame = CGRectMake(x, y, wide, kKeys - 8);
            made.layer.cornerRadius = MIN(14, radius * 0.6);
            made.icon.image = symbol(named, 19);
            made.icon.frame = CGRectMake(0, 10, wide, 26);
            made.title.text = @[liked ? @"Liked" : @"Like", @"Playlist", @"Queue", @"Share"][key];
            made.title.font = SGRLucidFont(11.5, UIFontWeightMedium);
            made.title.textAlignment = NSTextAlignmentCenter;
            made.title.alpha = 0.75;
            made.title.frame = CGRectMake(0, 41, wide, 16);
            made.line.hidden = YES;
            x += wide;
        }
        y += kKeys;
    }

    BOOL icons = NO;
    for (id icon in self.icons) if (icon != NSNull.null) icons = YES;
    for (NSUInteger i = 0; i < self.names.count; i++) {
        if (keys && (i == at[0] || i == at[1] || i == at[2] || i == at[3])) continue;
        NSString *value = [self.premium containsIndex:i] ? @"Premium" : i < self.details.count ? self.details[i] : @"";
        SGRLucidMenuKey *made = [self keyAt:i];
        UIFont *font = SGRLucidFont(16, UIFontWeightMedium), *small = SGRLucidFont(13.5, UIFontWeightMedium);
        CGFloat x = icons ? 54 : kSide, room = W - x - kSide;
        CGFloat says = value.length ? ceil([value sizeWithAttributes:@{NSFontAttributeName: small}].width) : 0;
        CGFloat needs = ceil([self.names[i] sizeWithAttributes:@{NSFontAttributeName: font}].width);
        // Create's rows (concept 2026-12-21): the name whole, what it makes under it in words that wrap, never cut off
        BOOL create = [self.title isEqualToString:@"Create"] && ![self.premium containsIndex:i];
        BOOL under = says > 0 && (create || needs + 12 + says > room), on = [self.on containsIndex:i];
        CGFloat lines = under && create ? ceil([value boundingRectWithSize:CGSizeMake(room, 60) options:NSStringDrawingUsesLineFragmentOrigin attributes:@{NSFontAttributeName: small} context:nil].size.height / small.lineHeight - 0.05) : 1;
        CGFloat h = under ? kTallRow + (MIN(2, MAX(1, lines)) - 1) * 17 : kRow;
        made.frame = CGRectMake(0, y, W, h);
        made.line.frame = CGRectMake(kSide, 0, W - 2 * kSide, 0.5);
        made.line.hidden = y <= 0;
        id icon = i < self.icons.count ? self.icons[i] : nil;
        if ([icon isKindOfClass:UIImage.class]) {
            made.icon.image = icon;
            made.icon.contentMode = ((UIImage *)icon).isSymbolImage ? UIViewContentModeCenter : UIViewContentModeScaleAspectFit;
            made.icon.frame = CGRectMake(kSide, (h - 21) / 2, 21, 21);
            made.icon.alpha = 0.85;
        }
        made.title.text = self.names[i];
        made.title.font = font;
        made.value.text = value;
        made.value.font = small;
        made.value.adjustsFontSizeToFitWidth = YES;
        made.value.minimumScaleFactor = 0.85;
        if (under) {
            made.title.frame = CGRectMake(x, 10, room, 21);
            made.value.frame = CGRectMake(x, 32, room, h - 42);
            made.value.numberOfLines = create ? 2 : 1;
            made.value.adjustsFontSizeToFitWidth = !create;
            made.value.textAlignment = NSTextAlignmentLeft;
        } else {
            made.title.frame = CGRectMake(x, 0, room - (says ? says + 12 : on ? 28 : 0), h);
            made.value.frame = CGRectMake(W - kSide - says, 0, says, h);
            made.value.textAlignment = NSTextAlignmentRight;
        }
        if (on) {
            UIImageView *tick = [[UIImageView alloc] initWithImage:symbol(@"checkmark", 15)];
            tick.tintColor = UIColor.whiteColor;
            tick.contentMode = UIViewContentModeCenter;
            tick.frame = CGRectMake(W - kSide - 20, 0, 20, h);
            [made addSubview:tick];
        }
        y += h;
    }
    y += 6;

    _tall = y;
    UIEdgeInsets safe = self.window.safeAreaInsets;
    CGFloat most = self.bounds.size.height - safe.top - safe.bottom - 130, shown = MIN(y, most);
    _blur.frame = _shade.frame = self.bounds;
    _card.bounds = CGRectMake(0, 0, W, shown);
    _card.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    _pane.frame = _rim.frame = _list.frame = _card.bounds;
    _list.contentSize = CGSizeMake(W, y);
    _list.layer.cornerRadius = radius;
    _list.layer.cornerCurve = kCACornerCurveCircular;   // as the pane is drawn
    CGFloat edge = radius + 3;
    UIEdgeInsets caps = UIEdgeInsetsMake(edge, edge, edge, edge);
    _pane.image = [SGRLucidPane(radius) resizableImageWithCapInsets:caps resizingMode:UIImageResizingModeStretch];
    _rim.image = [SGRLucidRim(radius) resizableImageWithCapInsets:caps resizingMode:UIImageResizingModeStretch];
}

- (SGRLucidMenuKey *)keyAt:(NSUInteger)index {
    SGRLucidMenuKey *made = [SGRLucidMenuKey new];
    made.tag = index;
    made.enabled = ![self.off containsIndex:index];
    made.alpha = made.enabled ? 1 : 0.4;
    NSString *detail = index < self.details.count ? self.details[index] : nil;
    made.accessibilityLabel = detail.length ? [NSString stringWithFormat:@"%@, %@", self.names[index], detail] : self.names[index];
    made.accessibilityTraits = UIAccessibilityTraitButton | ([self.on containsIndex:index] ? UIAccessibilityTraitSelected : 0) | (made.enabled ? 0 : UIAccessibilityTraitNotEnabled);
    [made addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
    [_list addSubview:made];
    return made;
}

// The page blurs at the tap; the card comes as soon as there is something to put on it, a few frames later.
- (void)showIn:(UIWindow *)window {
    if (_left) return;
    if (!self.superview) {
        self.frame = window.bounds;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _blur.image = blurred(window);
        if (_look == SGRLucidMenuBar) [self takeBar:window];
        [window addSubview:self];
        _blur.frame = _shade.frame = self.bounds;
        SGRAnimate(SGRMotionFade, ^{
            self->_blur.alpha = 1;
            self->_shade.alpha = 1;
        }, nil);
    }
    if (!self.names.count) return;
    if (_in) {
        [self build];
        return;
    }
    _in = YES;
    SGSmooth(0.5, @"Lucid's menu in");
    [UIView performWithoutAnimation:^{ [self build]; }];
    if (_look != SGRLucidMenuCard) {
        [self comeIn];
        return;
    }
    if (!SGRReduceMotion()) _card.transform = CGAffineTransformMakeScale(0.9, 0.9);
    UIViewPropertyAnimator *enter = [[UIViewPropertyAnimator alloc] initWithDuration:0 timingParameters:[[UISpringTimingParameters alloc] initWithMass:1 stiffness:420 damping:36 initialVelocity:CGVectorMake(0, 0)]];
    [enter addAnimations:^{ self->_card.transform = CGAffineTransformIdentity; }];
    [enter startAnimation];
    [UIView animateWithDuration:0.14 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_card.alpha = 1; } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _list);
}

// The bar as it stands, for the panel's foot. Not while the player is out, which is over it.
- (void)takeBar:(UIWindow *)window {
    SGRLucidStage *stage = SGRLucidStageNow();
    if (!stage || stage.out || stage.window != window || stage.hidden || stage.alpha < 0.5) return;
    CGPoint top = [window convertPoint:CGPointMake(0, window.bounds.size.height - kBarSide - kBarTall) toView:stage];
    CGRect part = CGRectMake(0, top.y, stage.bounds.size.width, kBarTall);   // of the stage, only the bar is drawn
    __block BOOL drew = NO;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    CFTimeInterval started = CACurrentMediaTime();
    UIImage *drawn = [[[UIGraphicsImageRenderer alloc] initWithSize:part.size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        drew = [stage drawViewHierarchyInRect:CGRectMake(0, -part.origin.y, stage.bounds.size.width, stage.bounds.size.height) afterScreenUpdates:NO];
    }];
    SGTrace(@"lucid", @"menu: the bar drawn %d in %.0f ms", drew, (CACurrentMediaTime() - started) * 1000);
    if (!drew) return;
    UIImageView *whole = [[UIImageView alloc] initWithImage:drawn];
    CGSize size = window.bounds.size;
    _bar = [UIView new];
    _bar.clipsToBounds = YES;
    _bar.userInteractionEnabled = NO;
    CGPoint at = [stage convertPoint:CGPointZero toView:nil];
    whole.frame = CGRectMake(at.x - kBarSide, at.y + part.origin.y - (size.height - kBarSide - kBarTall), part.size.width, part.size.height);
    [_bar addSubview:whole];
    [_card addSubview:_bar];
}

- (void)comeIn {
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _list);
    BOOL still = SGRReduceMotion();
    if (_look != SGRLucidMenuBar) {
        if (!still) _list.transform = CGAffineTransformMakeTranslation(0, 26);
        [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_card.alpha = 1; } completion:nil];
        [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_list.transform = CGAffineTransformIdentity; } completion:nil];
        return;
    }
    CGRect now = _card.frame, bar = _bar.frame;
    _card.alpha = 1;
    if (still) return;
    if (_bar) {
        _card.frame = CGRectMake(now.origin.x, CGRectGetMaxY(now) - kBarTall, now.size.width, kBarTall);
        _bar.frame = CGRectMake(0, 0, now.size.width, kBarTall);
    } else _card.transform = CGAffineTransformMakeTranslation(0, now.size.height + 20);
    _list.alpha = 0;
    [UIView animateWithDuration:0.46 delay:0 usingSpringWithDamping:0.88 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self->_card.transform = CGAffineTransformIdentity;
        self->_card.frame = now;
        self->_bar.frame = bar;
    } completion:nil];
    [UIView animateWithDuration:0.2 delay:0.07 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{ self->_list.alpha = 1; } completion:nil];
}

- (void)goOut {
    SGSmooth(0.35, @"Lucid's menu out");
    BOOL still = SGRReduceMotion();
    if (_look != SGRLucidMenuBar || still) {
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
            self->_blur.alpha = self->_shade.alpha = self->_card.alpha = 0;
            if (!still) self->_list.transform = CGAffineTransformMakeTranslation(0, 18);
        } completion:^(BOOL finished) { [self removeFromSuperview]; }];
        return;
    }
    [UIView animateWithDuration:0.12 animations:^{ self->_list.alpha = 0; }];
    [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_blur.alpha = self->_shade.alpha = 0;
        self->_card.transform = CGAffineTransformIdentity;
        CGRect now = self->_card.frame;
        CGFloat foot = self.bounds.size.height - kBarSide;
        if (self->_bar) {
            self->_card.frame = CGRectMake(now.origin.x, foot - kBarTall, now.size.width, kBarTall);
            self->_bar.frame = CGRectMake(0, 0, now.size.width, kBarTall);
        } else self->_card.transform = CGAffineTransformMakeTranslation(0, now.size.height + 20);
    } completion:^(BOOL finished) { [self removeFromSuperview]; }];
}

- (void)leaveBy:(CGFloat)down then:(dispatch_block_t)then {
    if (_left) return;
    _left = YES;
    self.userInteractionEnabled = NO;
    if (_look != SGRLucidMenuCard) {
        [self goOut];
        if (then) then();
        return;
    }
    SGSmooth(0.25, @"Lucid's menu out");
    [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_blur.alpha = 0;
        self->_shade.alpha = 0;
        self->_card.alpha = 0;
        if (!SGRReduceMotion()) self->_card.transform = down > 0 ? CGAffineTransformMakeTranslation(0, down + 140) : CGAffineTransformMakeScale(0.94, 0.94);
    } completion:^(BOOL finished) { [self removeFromSuperview]; }];
    if (then) then();
}

- (void)dismiss { [self leaveBy:0 then:nil]; }
- (void)close { [self closeBy:0]; }
- (void)closeBy:(CGFloat)down {
    void (^cancel)(void) = self.cancel;
    [self leaveBy:down then:^{ if (cancel) cancel(); }];
}
- (BOOL)accessibilityPerformEscape {
    [self close];
    return YES;
}

- (void)picked:(SGRLucidMenuKey *)key {
    void (^pick)(NSUInteger) = self.pick;
    NSUInteger index = key.tag;
    [self leaveBy:0 then:^{ if (pick) pick(index); }];
}

#pragma mark pulled down

- (BOOL)gestureRecognizerShouldBegin:(UIPanGestureRecognizer *)pull {
    CGPoint v = [pull velocityInView:self];
    return v.y > fabs(v.x) && _list.contentOffset.y <= 0;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)one shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return other == _list.panGestureRecognizer;
}
- (void)pulled:(UIPanGestureRecognizer *)pull {
    CGFloat dy = [pull translationInView:self].y;
    if (dy < 0) dy = dy * 0.2;
    if (pull.state == UIGestureRecognizerStateChanged) _card.transform = CGAffineTransformMakeTranslation(0, dy);
    else if (pull.state == UIGestureRecognizerStateEnded && (dy > 90 || [pull velocityInView:self].y > 900)) [self closeBy:dy];
    else if (pull.state >= UIGestureRecognizerStateEnded) SGRAnimate(SGRMotionRespond, ^{ self->_card.transform = CGAffineTransformIdentity; }, nil);
}
@end
