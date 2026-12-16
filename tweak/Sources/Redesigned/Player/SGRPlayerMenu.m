#import "Core/Style/SGStyle.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "SGRPlayerMenu.h"
#import "Redesigned/Pod/Pod.h"

// Pod's (docs/concepts/ipod/menus.html): the song menu's sheet, square and white under a band with the menu's name,
// rows a finger tall in Helvetica with the value grey at the right and a chevron, the tiles bevelled keys.
static BOOL pod(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGRPodTheme(); });
    return on;
}
static const CGFloat kPodRow = 50, kPodBand = 30;

const CGFloat SGRPlayerMenuWidth = 272;

static const CGFloat kCorner = 26;
static const CGFloat kLead = 18, kGlyphBox = 22, kTextX = 54, kTrail = 18, kChevronBox = 20;
static const CGFloat kRowPadding = 9, kRowMin = 40, kSectionPadding = 6;
static const CGFloat kTileTop = 14, kTileGlyph = 24, kTileGap = 6, kTileBottom = 12, kTileSide = 6;
static const CGFloat kSeparatorInset = 20;
static const CGFloat kLoadingHeight = 72;

// Terminal's (docs/concepts/terminal/rebuild.html, ": song"): the pane stands 8 under the card's top, for its title.
static const CGFloat kTermRow = 43.5, kTermHead = 106, kTermFoot = 17;

// The letter each row goes by, and for one not known here the first of its own letters still free.
static NSString *letterFor(SGRPlayerMenuItem *item, NSMutableSet<NSString *> *taken) {
    static NSDictionary<NSString *, NSString *> *known;
    if (!known) known = @{@"19": @"a", @"11": @"q", @"9": @"s", @"spotifyglass.speedPitch": @"r", @"spotifyglass.playerLyricsSource": @"l", @"spotifyglass.abLoop": @"b",
                          @"spotifyglass.sleepTimer": @"z", @"spotifyglass.trash": @"x", @"spotifyglass.editInfo": @"e", @"spotifyglass.more": @"m"};
    NSString *letter = known[item.key ?: @""];
    if (!letter) for (NSUInteger i = 0; i < item.title.length && !letter; i++) {
        unichar c = [item.title.lowercaseString characterAtIndex:i];
        NSString *one = [NSString stringWithCharacters:&c length:1];
        if (c >= 'a' && c <= 'z' && ![taken containsObject:one] && ![known.allValues containsObject:one]) letter = one;
    }
    if (letter) [taken addObject:letter];
    return letter;
}

static UIColor *rowColor(SGRPlayerMenuItem *item) {
    return item.destructive ? UIColor.systemRedColor : SGRPrimary();
}

static UIFont *titleFont(void) {
    return SGRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryExtraExtraLarge);
}

static UIFont *subtitleFont(void) {
    return SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryExtraExtraLarge);
}

static UIFont *tileFont(void) {
    return SGRFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryExtraLarge);
}

static CGFloat hairline(UIView *view) {
    return 1 / MAX(view.traitCollection.displayScale, 1);
}

// A symbol keeps the size it was made at; a picture of Spotify's is fitted to the box.
static void placeGlyph(UIImageView *glyph, CGRect box) {
    glyph.contentMode = glyph.image.isSymbolImage ? UIViewContentModeCenter : UIViewContentModeScaleAspectFit;
    glyph.frame = glyph.image.isSymbolImage ? box : CGRectInset(box, 1, 1);
}

@interface SGRPlayerMenuItem ()
// Opens in place rather than doing something.
@property (nonatomic, readonly) BOOL opens;
@end

@implementation SGRPlayerMenuItem
+ (instancetype)itemWithTitle:(NSString *)title image:(UIImage *)image action:(void (^)(void))action {
    SGRPlayerMenuItem *item = [self new];
    item.title = title;
    item.image = image;
    item.action = action;
    return item;
}

- (BOOL)opens {
    return self.children.count || self.makeExpansion;
}
@end

@implementation SGRPlayerMenuSection
+ (instancetype)sectionWithItems:(NSArray<SGRPlayerMenuItem *> *)items tiles:(BOOL)tiles {
    SGRPlayerMenuSection *section = [self new];
    section.items = items;
    section.tiles = tiles;
    return section;
}
@end

#pragma mark - a row

@interface SGRPlayerMenuRow : UIControl
@property (nonatomic, readonly) SGRPlayerMenuItem *item;
@property (nonatomic) BOOL expanded;
@property (nonatomic, copy) NSString *letter;
- (instancetype)initWithItem:(SGRPlayerMenuItem *)item;
- (CGFloat)heightForWidth:(CGFloat)width;
- (void)showSubtitle:(NSString *)subtitle;
@end

@implementation SGRPlayerMenuRow {
    UIView *_highlight;
    UIImageView *_glyph, *_chevron;
    UILabel *_title, *_subtitle;
    UIView *_line;   // Pod's hairline under the row
}

- (instancetype)initWithItem:(SGRPlayerMenuItem *)item {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _item = item;
    UIColor *color = rowColor(item);

    _highlight = [UIView new];
    _highlight.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _highlight.alpha = 0;
    _highlight.userInteractionEnabled = NO;
    [self addSubview:_highlight];

    _glyph = [[UIImageView alloc] initWithImage:[item.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    _glyph.tintColor = color;
    _title = [UILabel new];
    _title.font = titleFont();
    _title.textColor = color;
    _title.numberOfLines = 2;
    _title.text = item.title;
    _subtitle = [UILabel new];
    _subtitle.font = subtitleFont();
    _subtitle.textColor = item.destructive ? [color colorWithAlphaComponent:0.7] : SGRSecondary();
    _subtitle.text = item.subtitle;
    if (pod()) {
        UIColor *ink = item.destructive ? SGRPodHex(0xC8102E, 1) : SGRPodHex(0x000000, 1);
        _title.font = SGRPodFont(16, YES);
        _title.textColor = ink;
        _title.numberOfLines = 1;
        _subtitle.font = SGRPodFont(14, NO);
        _subtitle.textColor = SGRPodHex(0x6B6B6B, 1);
        _subtitle.textAlignment = NSTextAlignmentRight;
        _glyph.tintColor = item.destructive ? ink : SGRPodHex(0x2B2B2B, 1);
        _highlight.backgroundColor = SGRPodHighlight(NO);
        _line = [UIView new];
        _line.backgroundColor = SGRPodHex(0xD9D9D9, 1);
        _line.userInteractionEnabled = NO;
    }
    if (SGRTermTheme()) {   // drawn (drawRect:), the labels only keep the words
        [_highlight removeFromSuperview];
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
    } else for (UIView *view in @[_glyph, _title, _subtitle]) {
        view.userInteractionEnabled = NO;
        [self addSubview:view];
    }
    if (_line) [self addSubview:_line];
    if ((item.opens || pod()) && !SGRTermTheme()) {
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:pod() ? UIImageSymbolWeightBold : UIImageSymbolWeightSemibold];
        _chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:pod() ? @"chevron.right" : @"chevron.down" withConfiguration:config]];
        _chevron.tintColor = pod() ? SGRPodHex(0x000000, 1) : SGRSecondary();
        _chevron.contentMode = UIViewContentModeCenter;
        _chevron.userInteractionEnabled = NO;
        [self addSubview:_chevron];
    }

    self.enabled = !item.disabled;
    self.alpha = item.disabled ? 0.4 : 1;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton | (item.disabled ? UIAccessibilityTraitNotEnabled : 0);
    [self describe];
    return self;
}

- (void)drawRect:(CGRect)rect {
    if (!SGRTermTheme()) return;
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    BOOL on = self.highlighted;
    if (on) SGRTermFill(CGRectMake(4, 0, W - 8, H), SGRTermBright);
    SGRTermWrite(self.letter, CGRectMake(18, 0, 16, H), 13, YES, on ? SGRTermOnTop : SGRTermHot, NSTextAlignmentLeft);
    NSString *value = _subtitle.text.length ? [_subtitle.text stringByReplacingOccurrencesOfString:@"…" withString:@""]
                    : [self.item.key isEqualToString:@"spotifyglass.speedPitch"] ? @"off" : self.item.opens ? (self.expanded ? @"v" : @">") : nil;
    CGFloat name = SGRTermWidth(self.item.title, 14, NO), room = W - 48 - 18, said = value ? MIN(SGRTermWidth(value, 13, NO), MAX(room - name - 12, room * 0.35)) : 0;
    SGRTermWrite(self.item.title, CGRectMake(48, 0, room - (said ? said + 12 : 0), H), 14, NO, on ? SGRTermOnTop : SGRTermBright, NSTextAlignmentLeft);
    if (said) SGRTermWrite(value, CGRectMake(W - 18 - said, 0, said, H), 13, NO, on ? SGRTermOnTop : SGRTermDim, NSTextAlignmentRight);
}

- (void)describe {
    self.accessibilityLabel = self.item.title;
    NSMutableArray<NSString *> *value = [NSMutableArray array];
    if (_subtitle.text.length) [value addObject:_subtitle.text];
    if (self.item.opens) [value addObject:self.expanded ? @"Expanded" : @"Collapsed"];
    self.accessibilityValue = value.count ? [value componentsJoinedByString:@", "] : nil;
}

- (void)setExpanded:(BOOL)expanded {
    _expanded = expanded;
    _chevron.transform = expanded ? CGAffineTransformMakeRotation(pod() ? M_PI_2 : M_PI - 0.0001) : CGAffineTransformIdentity;
    [self describe];
    if (SGRTermTheme()) [self setNeedsDisplay];
}

- (void)showSubtitle:(NSString *)subtitle {
    if ([_subtitle.text isEqualToString:subtitle] || (!_subtitle.text.length && !subtitle.length)) return;
    _subtitle.text = subtitle;
    [self describe];
    [self setNeedsLayout];
    if (SGRTermTheme()) [self setNeedsDisplay];
}

- (CGFloat)textWidth:(CGFloat)width {
    return MAX(0, width - kTextX - kTrail - (_chevron ? kChevronBox + 4 : 0));
}

- (CGFloat)heightForWidth:(CGFloat)width {
    if (SGRTermTheme()) return kTermRow;
    if (pod()) return kPodRow;
    CGFloat text = [self textWidth:width];
    CGFloat height = ceil([_title sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height);
    if (_subtitle.text.length) height += 1 + ceil([_subtitle sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height);
    return MAX(kRowMin, height + 2 * kRowPadding);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    _highlight.frame = bounds;
    placeGlyph(_glyph, CGRectMake(kLead, round((bounds.size.height - kGlyphBox) / 2), kGlyphBox, kGlyphBox));
    CGFloat text = [self textWidth:bounds.size.width];
    CGFloat titleHeight = ceil([_title sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height);
    CGFloat subtitleHeight = _subtitle.text.length ? ceil([_subtitle sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height) : 0;
    CGFloat y = round((bounds.size.height - titleHeight - (subtitleHeight ? subtitleHeight + 1 : 0)) / 2);
    _title.frame = CGRectMake(kTextX, y, text, titleHeight);
    _subtitle.frame = CGRectMake(kTextX, y + titleHeight + 1, text, subtitleHeight);
    _subtitle.hidden = subtitleHeight == 0;
    _chevron.frame = CGRectMake(bounds.size.width - kTrail - kChevronBox, round((bounds.size.height - kChevronBox) / 2), kChevronBox, kChevronBox);
    if (pod()) {
        // the name at the left on one line, the value grey at the right before the chevron
        CGFloat x = 54, right = bounds.size.width - 14 - kChevronBox - 4, value = _subtitle.text.length ? MIN(ceil([_subtitle sizeThatFits:CGSizeMake(CGFLOAT_MAX, 20)].width), (right - x) * 0.45) : 0;
        _title.frame = CGRectMake(x, 0, right - x - (value ? value + 8 : 0), bounds.size.height);
        _subtitle.frame = CGRectMake(right - value, 0, value, bounds.size.height);
        _subtitle.hidden = value == 0;
        placeGlyph(_glyph, CGRectMake(16, round((bounds.size.height - kGlyphBox) / 2), kGlyphBox, kGlyphBox));
        _chevron.frame = CGRectMake(bounds.size.width - 14 - kChevronBox, round((bounds.size.height - kChevronBox) / 2), kChevronBox, kChevronBox);
        _line.frame = CGRectMake(0, bounds.size.height - 1, bounds.size.width, 1);
    }
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (SGRTermTheme()) [self setNeedsDisplay];
    if (pod()) {
        // the bar: white words on it, at once, as the player's own list does
        UIColor *white = SGRPodHex(0xFFFFFF, 1);
        _title.textColor = highlighted ? white : self.item.destructive ? SGRPodHex(0xC8102E, 1) : SGRPodHex(0x000000, 1);
        _subtitle.textColor = highlighted ? white : SGRPodHex(0x6B6B6B, 1);
        _glyph.tintColor = highlighted ? white : self.item.destructive ? SGRPodHex(0xC8102E, 1) : SGRPodHex(0x2B2B2B, 1);
        _chevron.tintColor = highlighted ? white : SGRPodHex(0x000000, 1);
        _highlight.alpha = highlighted ? 1 : 0;
        return;
    }
    if (highlighted) _highlight.alpha = 1;
    else [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_highlight.alpha = 0; } completion:nil];
}

@end

#pragma mark - a tile

@interface SGRPlayerMenuTile : UIControl
@property (nonatomic, readonly) SGRPlayerMenuItem *item;
- (instancetype)initWithItem:(SGRPlayerMenuItem *)item;
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation SGRPlayerMenuTile {
    UIImageView *_key;   // Pod's bevelled key
    UIView *_highlight;
    UIImageView *_glyph;
    UILabel *_title;
}

- (instancetype)initWithItem:(SGRPlayerMenuItem *)item {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _item = item;
    UIColor *color = rowColor(item);
    _highlight = [UIView new];
    _highlight.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _highlight.layer.cornerRadius = 14;
    _highlight.layer.cornerCurve = kCACornerCurveContinuous;
    _highlight.alpha = 0;
    [self addSubview:_highlight];
    UIImage *image = item.image;
    if (image.isSymbolImage) {
        image = [image imageByApplyingSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium]];
    }
    _glyph = [[UIImageView alloc] initWithImage:[image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    _glyph.tintColor = color;
    _title = [UILabel new];
    _title.font = tileFont();
    _title.textColor = color;
    _title.textAlignment = NSTextAlignmentCenter;
    _title.numberOfLines = 2;
    _title.text = item.title;
    for (UIView *view in @[_highlight, _glyph, _title]) view.userInteractionEnabled = NO;
    if (pod()) {
        _key = [UIImageView new];
        _key.userInteractionEnabled = NO;
        [self insertSubview:_key atIndex:0];
        _highlight.hidden = YES;
        _glyph.tintColor = SGRPodHex(0x2B2B2B, 1);
        _title.textColor = SGRPodHex(0x2B2B2B, 1);
        _title.font = SGRPodFont(11, YES);
    }
    [self addSubview:_glyph];
    [self addSubview:_title];
    self.enabled = !item.disabled;
    self.alpha = item.disabled ? 0.4 : 1;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton | (item.disabled ? UIAccessibilityTraitNotEnabled : 0);
    self.accessibilityLabel = item.title;
    return self;
}

- (CGFloat)heightForWidth:(CGFloat)width {
    CGFloat text = ceil([_title sizeThatFits:CGSizeMake(MAX(0, width - 2 * kTileSide), CGFLOAT_MAX)].height);
    if (_key) return 8 + 58 + 8;
    return kTileTop + kTileGlyph + kTileGap + text + kTileBottom;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    _highlight.frame = CGRectInset(bounds, 4, 4);
    if (_key) [self drawKey];
    CGFloat top = _key ? 16 : kTileTop, gap = _key ? 3 : kTileGap;
    placeGlyph(_glyph, CGRectMake(round((bounds.size.width - kTileGlyph) / 2), top, kTileGlyph, kTileGlyph));
    CGFloat width = MAX(0, bounds.size.width - 2 * kTileSide - (_key ? 10 : 0));
    CGFloat text = ceil([_title sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    _title.frame = CGRectMake(round((bounds.size.width - width) / 2), top + kTileGlyph + gap, width, text);
}

- (void)drawKey {
    CGRect frame = CGRectInset(self.bounds, 5, 8);
    if (CGRectIsEmpty(frame)) return;
    BOOL down = self.highlighted;
    _key.frame = frame;
    _key.image = [[[UIGraphicsImageRenderer alloc] initWithSize:frame.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGRect r = CGRectMake(0, 0, frame.size.width, frame.size.height);
        UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, 0.5, 0.5) cornerRadius:8];
        CGContextSaveGState(context.CGContext);
        [shape addClip];
        UIColor *top = SGRPodHex(0xFFFFFF, 1), *foot = SGRPodHex(0xD4D8DC, 1);
        SGRPodGradient(r, down ? foot : top, down ? top : foot);
        CGContextRestoreGState(context.CGContext);
        shape.lineWidth = 1;
        [SGRPodHex(0x9AA0A6, 1) setStroke];
        [shape stroke];
    }];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (_key) [self drawKey];
    if (highlighted) _highlight.alpha = 1;
    else [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_highlight.alpha = 0; } completion:nil];
}

@end

// Up to three tiles side by side.
@interface SGRPlayerMenuTiles : UIView
@end

@implementation SGRPlayerMenuTiles
@end

#pragma mark - what a row opens onto

// Clips what it holds to the height it is given, so it can open from nothing.
@interface SGRPlayerMenuExpansion : UIView
@property (nonatomic, weak) SGRPlayerMenuRow *row;
@property (nonatomic, strong) UIView *content;   // the caller's view, or nil for rows
@property (nonatomic, copy) NSArray<SGRPlayerMenuRow *> *rows;
@end

@implementation SGRPlayerMenuExpansion

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.clipsToBounds = YES;
    return self;
}

- (CGFloat)fullHeightForWidth:(CGFloat)width {
    if (self.content || self.row.item.makeExpansion) return self.row.item.expansionHeight;
    CGFloat height = 0;
    for (SGRPlayerMenuRow *row in self.rows) height += [row heightForWidth:width];
    return height;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    // Laid out at their full height whatever the clip shows, so they slide into view rather than squash.
    if (self.content) self.content.frame = CGRectMake(0, 0, width, self.row.item.expansionHeight);
    CGFloat y = 0;
    for (SGRPlayerMenuRow *row in self.rows) {
        CGFloat height = [row heightForWidth:width];
        row.frame = CGRectMake(0, y, width, height);
        y += height;
    }
}

@end

#pragma mark - the card

@implementation SGRPlayerMenuCard {
    UIView *_backdrop;
    UIScrollView *_scroll;
    NSMutableArray *_plan;
    NSMutableSet<NSString *> *_expanded;
    UIActivityIndicatorView *_spinner;
    CGPoint _anchor;
    NSString *_song, *_artist, *_album;   // Terminal's
    SGRTermArt *_cover;
    UIImageView *_band;   // Pod's
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    // Glass takes the appearance it inherits, and this is not in a navigation stack Spotify made dark.
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tintColor = SGRPrimary();
    self.accessibilityViewIsModal = YES;
    _plan = [NSMutableArray array];
    _expanded = [NSMutableSet set];

    self.accessibilityIdentifier = @"SGR.PlayerMenu";   // a theme's PlayerMenu (registry.json)
    UIColor *themed = SGStyleLaunchColor(@"PlayerMenu", @"background-color");
    if (SGRTermTheme()) {
        SGRTermCanvas *pane = [SGRTermCanvas new];
        __weak SGRPlayerMenuCard *weakSelf = self;
        pane.draw = ^(CGSize size) { [weakSelf drawPane:size]; };
        _backdrop = pane;
        _cover = [SGRTermArt new];
        [pane addSubview:_cover];
    } else if (pod()) {
        _backdrop = [UIView new];
        _backdrop.backgroundColor = SGRPodHex(0xFFFFFF, 1);
        self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        _band = [UIImageView new];
    } else if (themed || SGRReduceTransparency()) {
        _backdrop = [UIView new];
        _backdrop.backgroundColor = themed ?: [UIColor colorWithWhite:0.13 alpha:1];
        _backdrop.layer.cornerRadius = kCorner;
        _backdrop.layer.cornerCurve = kCACornerCurveContinuous;
    } else {
        UIVisualEffect *effect = SGGlassEffect();
        // A dark film in the glass, so white words read over the brightest cover behind it.
        if ([effect respondsToSelector:@selector(setTintColor:)]) [(id)effect setTintColor:[UIColor colorWithWhite:0 alpha:0.28]];
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:effect];
        _backdrop = glass;
    }
    _backdrop.userInteractionEnabled = NO;
    [self addSubview:_backdrop];

    _scroll = [UIScrollView new];
    _scroll.backgroundColor = UIColor.clearColor;
    _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = NO;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scroll.layer.cornerRadius = SGRTermTheme() || pod() ? 0 : kCorner;
    if (_band) [self addSubview:_band];
    _scroll.layer.cornerCurve = kCACornerCurveContinuous;
    _scroll.clipsToBounds = YES;
    [self addSubview:_scroll];
    return self;
}

- (BOOL)accessibilityPerformEscape {
    if (self.onEscape) self.onEscape();
    return self.onEscape != nil;
}

- (void)showSong:(NSString *)title artist:(NSString *)artist album:(NSString *)album cover:(UIImage *)cover {
    _song = [title copy];
    _artist = [artist copy];
    _album = [album copy];
    _cover.picture = cover;
    _cover.hidden = !cover;
    [_backdrop setNeedsDisplay];
}

- (void)drawPane:(CGSize)size {
    CGFloat edge = SGRTermEdge(), y = 8 + edge, x = edge + (_cover.hidden ? 14 : 100), wide = size.width - x - 14 - edge;
    CGRect pane = CGRectMake(0, 8, size.width, size.height - 8);
    SGRTermFill(pane, SGRTermPaper);
    SGRTermPane(pane, @":", _song, _artist);
    SGRTermWrite(_song, CGRectMake(x, y + 24, wide, 20), 17, YES, SGRTermHot, NSTextAlignmentLeft);
    SGRTermWrite(_artist, CGRectMake(x, y + 48, wide, 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
    SGRTermWrite(_album, CGRectMake(x, y + 66, wide, 16), 13, NO, SGRTermDim, NSTextAlignmentLeft);
    SGRTermDots(edge + 4, y + kTermHead - 1, size.width - 2 * edge - 8);
}

#pragma mark building

- (void)clear {
    for (id entry in _plan) {
        if ([entry isKindOfClass:UIView.class]) [(UIView *)entry removeFromSuperview];
    }
    [_plan removeAllObjects];
    [_spinner removeFromSuperview];
    _spinner = nil;
}

- (UIView *)separator {
    UIView *line = [UIView new];
    line.backgroundColor = SGRHairline();
    line.userInteractionEnabled = NO;
    line.isAccessibilityElement = NO;
    return line;
}

- (SGRPlayerMenuRow *)rowFor:(SGRPlayerMenuItem *)item {
    SGRPlayerMenuRow *row = [[SGRPlayerMenuRow alloc] initWithItem:item];
    [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
    return row;
}

- (void)showSections:(NSArray<SGRPlayerMenuSection *> *)sections {
    [self clear];
    BOOL first = YES, term = SGRTermTheme();
    NSMutableSet<NSString *> *letters = [NSMutableSet set];
    for (SGRPlayerMenuSection *section in sections) {
        if (!section.items.count) continue;
        if (!first && !term && !pod()) [_plan addObject:[self separator]];
        first = NO;
        if (section.tiles && !term) {
            SGRPlayerMenuTiles *tiles = [SGRPlayerMenuTiles new];
            for (SGRPlayerMenuItem *item in [section.items subarrayWithRange:NSMakeRange(0, MIN(3, section.items.count))]) {
                SGRPlayerMenuTile *tile = [[SGRPlayerMenuTile alloc] initWithItem:item];
                [tile addTarget:self action:@selector(tileTapped:) forControlEvents:UIControlEventTouchUpInside];
                [tiles addSubview:tile];
            }
            [_plan addObject:tiles];
            continue;
        }
        if (!term && !pod()) [_plan addObject:NSNull.null];
        for (SGRPlayerMenuItem *item in section.items) {
            SGRPlayerMenuRow *row = [self rowFor:item];
            if (term) row.letter = letterFor(item, letters);
            [_plan addObject:row];
            if (!item.opens) continue;
            SGRPlayerMenuExpansion *expansion = [SGRPlayerMenuExpansion new];
            expansion.row = row;
            if (item.children.count) {
                // A shade darker than the pane, so the rows it opens onto read as its own.
                expansion.backgroundColor = pod() ? SGRPodHex(0xEEF1F4, 1) : [UIColor colorWithWhite:0 alpha:0.14];
                NSMutableArray *rows = [NSMutableArray array];
                for (SGRPlayerMenuItem *child in item.children) {
                    SGRPlayerMenuRow *childRow = [self rowFor:child];
                    [expansion addSubview:childRow];
                    [rows addObject:childRow];
                }
                expansion.rows = rows;
            }
            // Pod: what a row opens onto (sliders, choices) is drawn in light words, so it sits on a graphite panel
            if (pod() && !item.children.count) expansion.backgroundColor = SGRPodHex(0x2C2C2E, 1);
            BOOL open = item.key && [_expanded containsObject:item.key];
            row.expanded = open;
            if (open) [self fill:expansion];
            expansion.alpha = open ? 1 : 0;
            expansion.accessibilityElementsHidden = !open;
            [_plan addObject:expansion];
        }
        if (!term && !pod()) [_plan addObject:NSNull.null];
    }
    for (id entry in _plan) {
        if ([entry isKindOfClass:UIView.class]) [_scroll addSubview:entry];
    }
    [self setNeedsLayout];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
}

- (void)showLoading {
    [self clear];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = SGRSecondary();
    [_spinner startAnimating];
    [_scroll addSubview:_spinner];
    [self setNeedsLayout];
}

// The caller's view, made the first time its row opens.
- (void)fill:(SGRPlayerMenuExpansion *)expansion {
    SGRPlayerMenuItem *item = expansion.row.item;
    if (expansion.content || !item.makeExpansion) return;
    expansion.content = item.makeExpansion();
    if (expansion.content) [expansion addSubview:expansion.content];
}

- (void)setSubtitle:(NSString *)subtitle forKey:(NSString *)key {
    for (id entry in _plan) {
        if (![entry isKindOfClass:SGRPlayerMenuRow.class] || ![((SGRPlayerMenuRow *)entry).item.key isEqualToString:key]) continue;
        SGRPlayerMenuRow *row = entry;
        CGFloat before = [row heightForWidth:SGRPlayerMenuWidth];
        row.item.subtitle = subtitle;
        [row showSubtitle:subtitle];
        if (fabs([row heightForWidth:SGRPlayerMenuWidth] - before) > 0.5) {
            [self setNeedsLayout];
            [self layoutIfNeeded];
            if (self.sizeChanged) self.sizeChanged(self);
        }
    }
}

- (void)setExpansionHeight:(CGFloat)height forKey:(NSString *)key {
    for (id entry in _plan) {
        if (![entry isKindOfClass:SGRPlayerMenuRow.class] || ![((SGRPlayerMenuRow *)entry).item.key isEqualToString:key]) continue;
        SGRPlayerMenuRow *row = entry;
        if (fabs(row.item.expansionHeight - height) < 0.5) continue;
        if (!row.expanded) {
            row.item.expansionHeight = height;
            continue;
        }
        [self layoutIfNeeded];
        SGRAnimate(SGRMotionLayout, ^{
            row.item.expansionHeight = height;
            [self setNeedsLayout];
            [self layoutIfNeeded];
            if (self.sizeChanged) self.sizeChanged(self);
            [self layoutIfNeeded];
        }, nil);
    }
}

#pragma mark taps

- (void)tileTapped:(SGRPlayerMenuTile *)tile {
    if (tile.item.action) tile.item.action();
}

- (void)rowTapped:(SGRPlayerMenuRow *)row {
    if (!row.item.opens) {
        if (row.item.action) row.item.action();
        return;
    }
    SGRPlayerMenuExpansion *expansion = nil;
    for (id entry in _plan) {
        if ([entry isKindOfClass:SGRPlayerMenuExpansion.class] && ((SGRPlayerMenuExpansion *)entry).row == row) expansion = entry;
    }
    if (!expansion) return;
    BOOL open = !row.expanded;
    if (row.item.key) {
        if (open) [_expanded addObject:row.item.key];
        else [_expanded removeObject:row.item.key];
    }
    if (open) [self fill:expansion];
    [self layoutIfNeeded];
    SGRAnimate(SGRMotionLayout, ^{
        row.expanded = open;
        expansion.alpha = open ? 1 : 0;
        [self setNeedsLayout];
        [self layoutIfNeeded];
        if (self.sizeChanged) self.sizeChanged(self);
        [self layoutIfNeeded];
    }, ^(BOOL finished) {
        if (open) [self->_scroll scrollRectToVisible:[self->_scroll convertRect:expansion.bounds fromView:expansion] animated:YES];
    });
    expansion.accessibilityElementsHidden = !open;
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, open ? expansion : nil);
}

#pragma mark layout

// One pass over the plan: the content's height, and the frames when `apply`.
- (CGFloat)pass:(BOOL)apply width:(CGFloat)width {
    if (_spinner) {
        if (apply) _spinner.center = CGPointMake(width / 2, kLoadingHeight / 2);
        return kLoadingHeight;
    }
    CGFloat y = 0;
    for (id entry in _plan) {
        if (entry == NSNull.null) {
            y += kSectionPadding;
        } else if ([entry isKindOfClass:SGRPlayerMenuRow.class]) {
            CGFloat height = [(SGRPlayerMenuRow *)entry heightForWidth:width];
            if (apply) ((UIView *)entry).frame = CGRectMake(0, y, width, height);
            y += height;
        } else if ([entry isKindOfClass:SGRPlayerMenuExpansion.class]) {
            SGRPlayerMenuExpansion *expansion = entry;
            CGFloat height = expansion.row.expanded ? [expansion fullHeightForWidth:width] : 0;
            if (apply) expansion.frame = CGRectMake(0, y, width, height);
            y += height;
        } else if ([entry isKindOfClass:SGRPlayerMenuTiles.class]) {
            UIView *tiles = entry;
            NSUInteger count = tiles.subviews.count;
            CGFloat tileWidth = (width - 2 * kTileSide) / count, height = 0;
            for (SGRPlayerMenuTile *tile in tiles.subviews) height = MAX(height, [tile heightForWidth:tileWidth]);
            if (apply) {
                tiles.frame = CGRectMake(0, y, width, height);
                [tiles.subviews enumerateObjectsUsingBlock:^(UIView *tile, NSUInteger i, BOOL *stop) {
                    tile.frame = CGRectMake(kTileSide + i * tileWidth, 0, tileWidth, height);
                }];
            }
            y += height;
        } else {
            // A hairline between two groups.
            if (apply) ((UIView *)entry).frame = CGRectMake(kSeparatorInset, y, width - 2 * kSeparatorInset, hairline(self));
            y += hairline(self);
        }
    }
    return ceil(y);
}

- (CGFloat)preferredHeight {
    if (SGRTermTheme()) return [self pass:NO width:SGRPlayerMenuWidth] + 8 + 2 * SGRTermEdge() + kTermHead + kTermFoot;
    if (pod()) return [self pass:NO width:SGRPlayerMenuWidth] + kPodBand;
    return [self pass:NO width:SGRPlayerMenuWidth];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    _backdrop.frame = bounds;
    if ([_backdrop isKindOfClass:UIVisualEffectView.class]) SGShapeGlass(_backdrop, kCorner, NO);
    _scroll.frame = bounds;
    if (SGRTermTheme()) {
        CGFloat edge = SGRTermEdge();
        _cover.frame = CGRectMake(edge + 14, 8 + edge + 18, 72, 72);
        _scroll.frame = bounds = CGRectMake(edge, 8 + edge + kTermHead, bounds.size.width - 2 * edge, MAX(0, bounds.size.height - 8 - 2 * edge - kTermHead - 4));
    }
    if (_band) {
        CGRect band = CGRectMake(0, 0, bounds.size.width, kPodBand);
        if (!CGSizeEqualToSize(_band.bounds.size, band.size)) _band.image = [[[UIGraphicsImageRenderer alloc] initWithSize:band.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            BOOL black = SGRPodBlack();
            SGRPodGradient(band, black ? SGRPodHex(0x4A4A4E, 1) : SGRPodHex(0xFDFDFD, 1), black ? SGRPodHex(0x1C1C1E, 1) : SGRPodHex(0xC9CDD2, 1));
            [(black ? SGRPodHex(0x000000, 1) : SGRPodHex(0x8E959C, 1)) setFill];
            UIRectFill(CGRectMake(0, 0, band.size.width, 1));
            UIRectFill(CGRectMake(0, band.size.height - 1, band.size.width, 1));
            NSAttributedString *name = [[NSAttributedString alloc] initWithString:@"NOW PLAYING MENU" attributes:@{NSFontAttributeName: SGRPodFont(13, YES),
                NSForegroundColorAttributeName: black ? SGRPodHex(0xFFFFFF, 1) : SGRPodHex(0x000000, 1), NSKernAttributeName: @1.5}];
            CGSize size = name.size;
            [name drawAtPoint:CGPointMake(round((band.size.width - size.width) / 2), round((band.size.height - size.height) / 2))];
        }];
        _band.frame = band;
        _scroll.frame = bounds = CGRectMake(0, kPodBand, bounds.size.width, MAX(0, bounds.size.height - kPodBand));
    }
    CGFloat height = [self pass:YES width:bounds.size.width];
    _scroll.contentSize = CGSizeMake(bounds.size.width, height);
    _scroll.scrollEnabled = height > bounds.size.height + 0.5;
    _scroll.showsVerticalScrollIndicator = _scroll.scrollEnabled;
}

#pragma mark coming and going

// A scale of `scale` about `anchor`, a point in the card's own coordinates.
- (CGAffineTransform)scale:(CGFloat)scale about:(CGPoint)anchor {
    CGSize size = self.bounds.size;
    CGFloat dx = anchor.x - size.width / 2, dy = anchor.y - size.height / 2;
    return CGAffineTransformTranslate(CGAffineTransformScale(CGAffineTransformMakeTranslation(dx, dy), scale, scale), -dx, -dy);
}

- (void)growFrom:(CGPoint)anchor {
    _anchor = anchor;
    self.alpha = 0;
    if (SGRReduceMotion()) {
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ self.alpha = 1; } completion:nil];
        return;
    }
    self.transform = [self scale:0.35 about:anchor];
    [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.8 initialSpringVelocity:0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        self.transform = CGAffineTransformIdentity;
    } completion:nil];
    [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                     animations:^{ self.alpha = 1; } completion:nil];
}

- (void)shrinkAway:(void (^)(void))completion {
    self.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn
                     animations:^{
        self.alpha = 0;
        if (!SGRReduceMotion()) self.transform = [self scale:0.6 about:self->_anchor];
    } completion:^(BOOL finished) {
        if (completion) completion();
    }];
}

@end
