#import "Core/Style/SGStyle.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Menu/DeckSheet.h"
#import "SGRPlayerMenu.h"
#import "Redesigned/Pod/Pod.h"

// Glass: the card. Pod (docs/concepts/ipod/menus.html): a white sheet under a band, bevelled keys, Helvetica. Terminal and
// Amp '97 draw their rows and keys themselves, in a pane and in a window.
typedef NS_ENUM(NSInteger, SGRMenuStyle) { SGRMenuGlass, SGRMenuPod, SGRMenuTerm, SGRMenuAmp };

static SGRMenuStyle style(void) {
    static SGRMenuStyle now;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ now = SGRPodTheme() ? SGRMenuPod : SGRTermTheme() ? SGRMenuTerm : SGRDeckTheme() ? SGRMenuAmp : SGRMenuGlass; });
    return now;
}
static BOOL pod(void) { return style() == SGRMenuPod; }
static BOOL drawn(void) { return style() == SGRMenuTerm || style() == SGRMenuAmp; }

const CGFloat SGRPlayerMenuWidth = 272;

static const CGFloat kCorner = 26;
static const CGFloat kLead = 18, kGlyphBox = 22, kTextX = 54, kTrail = 16, kChevronBox = 12;
static const CGFloat kSectionPadding = 4, kSeparatorInset = 18;
static const CGFloat kTileTop = 14, kTileGlyph = 24, kTileGap = 5, kTileBottom = 8, kTileSide = 6;
static const CGFloat kToggleHeight = 44, kToggleGap = 8, kToggleSide = 14;
static const CGFloat kLoadingHeight = 72;
static const CGFloat kPodBand = 30;
static const CGFloat kTermHead = 106, kTermFoot = 12;   // the song over Terminal's rows; the pane stands 8 under the top
static const CGFloat kAmpHead = 30, kAmpFoot = 12;       // the window's title bar
static NSString *const kBack = @"spotifyglass.back";

// The letter each of Terminal's rows goes by, and for one not known here the first of its own letters still free.
static NSString *letterFor(SGRPlayerMenuItem *item, NSMutableSet<NSString *> *taken) {
    static NSDictionary<NSString *, NSString *> *known;
    if (!known) known = @{@"36": @"a", @"38": @"t", @"spotifyglass.speedPitch": @"s", @"spotifyglass.lyrics": @"l", @"spotifyglass.look": @"k", @"spotifyglass.abLoop": @"b",
                          @"spotifyglass.more": @"m", @"spotifyglass.trash": @"n", @"spotifyglass.editInfo": @"e", @"spotifyglass.jam": @"j"};
    NSString *letter = known[item.key ?: @""];
    if ([letter isEqualToString:@""] || [taken containsObject:letter ?: @""]) letter = nil;
    if (!letter) for (NSUInteger i = 0; i < item.title.length && !letter; i++) {
        unichar c = [item.title.lowercaseString characterAtIndex:i];
        NSString *one = [NSString stringWithCharacters:&c length:1];
        if (c >= 'a' && c <= 'z' && ![taken containsObject:one]) letter = one;
    }
    if (letter) [taken addObject:letter];
    return letter;
}

static UIColor *rowColor(SGRPlayerMenuItem *item) { return item.destructive ? UIColor.systemRedColor : SGRPrimary(); }
static UIFont *titleFont(UIFontWeight weight) { return SGRFont(UIFontTextStyleBody, weight, UIContentSizeCategoryExtraExtraLarge); }
static UIFont *valueFont(void) { return SGRFont(UIFontTextStyleSubheadline, UIFontWeightRegular, UIContentSizeCategoryExtraExtraLarge); }
static UIFont *tileFont(void) { return SGRFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryExtraLarge); }
static CGFloat hairline(UIView *view) { return 1 / MAX(view.traitCollection.displayScale, 1); }

static UIImage *smallSymbol(NSString *name, CGFloat size, UIImageSymbolWeight weight) {
    return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
}

// A symbol keeps the size it was made at; a picture of Spotify's is fitted to the box.
static void placeGlyph(UIImageView *glyph, CGRect box) {
    glyph.contentMode = glyph.image.isSymbolImage ? UIViewContentModeCenter : UIViewContentModeScaleAspectFit;
    glyph.frame = glyph.image.isSymbolImage ? box : CGRectInset(box, 1, 1);
}

// A key of Pod's: white to grey, the menu's blue while it is on, the other way up while it is pressed.
static UIImage *podKey(CGSize size, BOOL down, BOOL on) {
    if (size.width < 4 || size.height < 4) return nil;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGRect r = (CGRect){CGPointZero, size};
        UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, 0.5, 0.5) cornerRadius:8];
        CGContextSaveGState(context.CGContext);
        [shape addClip];
        UIColor *top = on ? SGRPodHighlight(YES) : SGRPodHex(0xFFFFFF, 1), *foot = on ? SGRPodHighlight(NO) : SGRPodHex(0xD4D8DC, 1);
        SGRPodGradient(r, down ? foot : top, down ? top : foot);
        CGContextRestoreGState(context.CGContext);
        shape.lineWidth = 1;
        [SGRPodHex(0x9AA0A6, 1) setStroke];
        [shape stroke];
    }];
}

// A quick button's face on glass, drawn: a corner radius on the button itself is taken off again by the theme's styling.
static UIImage *glassKey(CGSize size, BOOL on) {
    if (size.width < 4 || size.height < 4) return nil;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithWhite:1 alpha:on ? 1 : 0.09] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size} cornerRadius:14] fill];
    }];
}

@interface SGRPlayerMenuItem ()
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

- (BOOL)opens { return self.children.count || self.sections.count || self.makeExpansion || self.target; }
@end

@implementation SGRPlayerMenuSection
+ (instancetype)sectionWithItems:(NSArray<SGRPlayerMenuItem *> *)items tiles:(BOOL)tiles {
    SGRPlayerMenuSection *section = [self new];
    section.items = items;
    section.tiles = tiles;
    return section;
}
@end

// Amp '97's glyph for a row of the menu's own, else the one its other menus have for those words.
static NSString *ampGlyph(SGRPlayerMenuItem *item) {
    static NSDictionary<NSString *, NSString *> *names;
    if (!names) names = @{@"spotifyglass.speedPitch": @"quality", @"spotifyglass.look": @"content", @"spotifyglass.trash": @"hide", @"spotifyglass.playerBackground": @"content",
                          @"spotifyglass.movingCover": @"playback", @"spotifyglass.lockScreenStyle": @"privacy", @"spotifyglass.playerLyricsSource": @"lyrics"};
    if ([item.key isEqualToString:@"spotifyglass.more"]) return @"O5 12 2O12 12 2O19 12 2";
    if ([item.key isEqualToString:@"spotifyglass.abLoop"]) return @"M4 11L4 7L19 7M16 4L19 7L16 10M20 13L20 17L5 17M8 14L5 17L8 20";
    return SGRMenuGlyph(names[item.key ?: @""] ?: item.title);
}

#pragma mark - a row

// What a row, a tile and a quick button share. `refresh` shows its item again.
@interface SGRPlayerMenuPart : UIControl
@property (nonatomic, strong) SGRPlayerMenuItem *item;
- (instancetype)initWithItem:(SGRPlayerMenuItem *)item;
- (void)refresh;
@end

@implementation SGRPlayerMenuPart
- (instancetype)initWithItem:(SGRPlayerMenuItem *)item {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _item = item;
    self.enabled = !item.disabled;
    self.alpha = item.disabled ? 0.4 : 1;
    self.isAccessibilityElement = YES;
    if (drawn()) {
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
    }
    return self;
}

- (void)refresh {
    self.accessibilityLabel = self.item.title;
    self.accessibilityValue = self.item.subtitle;
    self.accessibilityTraits = UIAccessibilityTraitButton | (self.item.disabled ? UIAccessibilityTraitNotEnabled : 0) | (self.item.on ? UIAccessibilityTraitSelected : 0);
    [self setNeedsLayout];
    if (drawn()) [self setNeedsDisplay];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (drawn()) [self setNeedsDisplay];
}
@end

@interface SGRPlayerMenuRow : SGRPlayerMenuPart
@property (nonatomic, copy) NSString *letter;
@property (nonatomic) BOOL header;   // the page's name, and the way back
@property (nonatomic) BOOL flush;    // nothing on its page has a glyph: the words start where those would
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation SGRPlayerMenuRow {
    UIView *_highlight, *_line;   // the line: Pod's, under the row
    UIImageView *_glyph, *_chevron;
    UILabel *_title, *_value;
}

- (instancetype)initWithItem:(SGRPlayerMenuItem *)item {
    if (!(self = [super initWithItem:item])) return nil;
    _header = [item.key isEqualToString:kBack];
    if (!drawn()) {
        _highlight = [UIView new];
        _glyph = [UIImageView new];
        _title = [UILabel new];
        _value = [UILabel new];
        _value.textAlignment = NSTextAlignmentRight;
        _highlight.alpha = 0;
        _highlight.backgroundColor = pod() ? SGRPodHighlight(NO) : [UIColor colorWithWhite:1 alpha:0.12];
        _title.font = pod() ? SGRPodFont(16, YES) : titleFont(_header ? UIFontWeightSemibold : UIFontWeightRegular);
        _value.font = pod() ? SGRPodFont(14, NO) : valueFont();
        _chevron = [[UIImageView alloc] initWithImage:smallSymbol(@"chevron.right", pod() ? 13 : 12, UIImageSymbolWeightSemibold)];
        _chevron.contentMode = UIViewContentModeCenter;
        if (pod()) {
            _line = [UIView new];
            _line.backgroundColor = SGRPodHex(0xD9D9D9, 1);
        }
        for (UIView *view in @[_highlight, _glyph, _title, _value, _chevron]) {
            view.userInteractionEnabled = NO;
            [self addSubview:view];
        }
        if (_line) [self addSubview:_line];
    }
    [self refresh];
    return self;
}

- (void)colour:(BOOL)lit {
    UIColor *ink = pod() ? (self.item.destructive ? SGRPodHex(0xC8102E, 1) : SGRPodHex(0x000000, 1)) : rowColor(self.item);
    UIColor *quiet = pod() ? SGRPodHex(0x6B6B6B, 1) : SGRSecondary(), *white = UIColor.whiteColor;
    _title.textColor = lit ? white : ink;
    _value.textColor = _chevron.tintColor = lit ? white : quiet;
    _glyph.tintColor = lit ? white : ink;
}

- (void)refresh {
    [super refresh];
    if (self.header) self.accessibilityHint = @"Back to the menu";
    if (drawn()) return;
    UIImage *image = self.header ? smallSymbol(@"chevron.left", 16, UIImageSymbolWeightSemibold) : self.item.choice ? (self.item.on ? smallSymbol(@"checkmark", 15, UIImageSymbolWeightSemibold) : nil) : self.item.image;
    if (image) _glyph.image = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    _glyph.hidden = !image;   // an image set to nil stayed on screen (a tick, Mac, 2026-12-19)
    _title.text = self.item.title;
    _value.text = self.item.subtitle;
    _chevron.hidden = !self.item.opens;
    [self colour:NO];
}

- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    BOOL down = self.highlighted, tick = self.item.choice && self.item.on;
    NSString *value = self.item.subtitle;
    if (style() == SGRMenuTerm) {
        if (down) SGRTermFill(CGRectMake(4, 0, W - 8, H), SGRTermBright);
        SGRTermWrite(self.header ? @"<" : self.item.choice ? (tick ? @"*" : @"") : self.letter, CGRectMake(18, 0, 16, H), 13, YES, down ? SGRTermOnTop : SGRTermHot, NSTextAlignmentLeft);
        if (!value.length && self.item.opens) value = @">";
        CGFloat room = W - 48 - 18, name = SGRTermWidth(self.item.title, 14, self.header), said = value.length ? MIN(SGRTermWidth(value, 13, NO), MAX(room - name - 12, room * 0.35)) : 0;
        SGRTermWrite(self.item.title, CGRectMake(48, 0, room - (said ? said + 12 : 0), H), 14, self.header, down ? SGRTermOnTop : self.item.destructive || self.header || tick ? SGRTermHot : SGRTermBright, NSTextAlignmentLeft);
        if (said) SGRTermWrite(value, CGRectMake(W - 18 - said, 0, said, H), 13, NO, down ? SGRTermOnTop : SGRTermDim, NSTextAlignmentRight);
        if (self.header) SGRTermDots(4, H - 1, W - 8);
    } else if (style() == SGRMenuAmp) {
        CGRect row = CGRectMake(10, 0, W - 20, H);
        if (down) SGRDeckFill(row, SGRDeckBlue);
        SGRDeckTone ink = down ? SGRDeckWhite : tick || self.header ? SGRDeckLime : self.item.destructive ? SGRDeckAmber : SGRDeckWhite;
        CGFloat x = row.origin.x + 10, end = CGRectGetMaxX(row) - 10;
        if (self.header) SGRDeckWrite(@"<", CGRectMake(x, 0, 22, H), 12, 0, SGRDeckAmber, NSTextAlignmentCenter);
        else if (self.item.choice) SGRDeckLight(CGPointMake(x + 8, round(H / 2 - 3)), tick);
        else SGRDeckDrawGlyph(ampGlyph(self.item), CGRectMake(x, 0, 22, H), 18, 2, SGRDeckAmber);
        x += 34;
        if (self.item.opens) {
            SGRDeckWrite(@">", CGRectMake(end - 10, 0, 12, H), 10, 0, SGRDeckGrey, NSTextAlignmentRight);
            end -= 18;
        }
        CGFloat name = SGRDeckWidth(self.item.title, 11, 1), said = value.length ? MIN(SGRDeckWidth(value, 9, 1), MAX(end - x - name - 10, (end - x) * 0.35)) : 0;
        if (said) SGRDeckWrite(value, CGRectMake(end - said, 0, said, H), 9, 1, SGRDeckGrey, NSTextAlignmentRight);
        SGRDeckWrite(self.item.title, CGRectMake(x, 0, end - x - (said ? said + 10 : 0), H), 11, 1, ink, NSTextAlignmentLeft);
        SGRDeckFill(CGRectMake(row.origin.x, H - 1, row.size.width, 1), SGRDeckPanel);
    }
}

- (CGFloat)heightForWidth:(CGFloat)width {
    if (style() == SGRMenuTerm) return 38;
    if (style() == SGRMenuAmp) return 38;
    if (pod()) return 46;
    return MAX(43, ceil(_title.font.lineHeight) + 18);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (drawn()) return;
    CGSize size = self.bounds.size;
    _highlight.frame = self.bounds;
    placeGlyph(_glyph, CGRectMake(kLead - (self.header ? 4 : 0), round((size.height - kGlyphBox) / 2), kGlyphBox, kGlyphBox));
    CGFloat x = self.flush && !self.header ? kLead : kTextX, right = size.width - kTrail;
    _chevron.frame = CGRectMake(right - kChevronBox, 0, kChevronBox, size.height);
    if (!_chevron.hidden) right -= kChevronBox + 8;
    CGFloat room = right - x, name = ceil([_title sizeThatFits:CGSizeMake(CGFLOAT_MAX, size.height)].width);
    CGFloat value = _value.text.length ? MIN(ceil([_value sizeThatFits:CGSizeMake(CGFLOAT_MAX, size.height)].width), MAX(room - name - 10, room * 0.35)) : 0;
    _value.frame = CGRectMake(right - value, 0, value, size.height);
    _title.frame = CGRectMake(x, 0, room - (value ? value + 10 : 0), size.height);
    _line.frame = CGRectMake(0, size.height - 1, size.width, 1);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (drawn()) return;
    if (pod()) {   // the bar, white words on it, at once as the player's own list does
        [self colour:highlighted];
        _highlight.alpha = highlighted;
    } else if (highlighted) _highlight.alpha = 1;
    else [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_highlight.alpha = 0; } completion:nil];
}
@end

#pragma mark - a tile

@interface SGRPlayerMenuTile : SGRPlayerMenuPart
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation SGRPlayerMenuTile {
    UIImageView *_key, *_glyph;   // the key: Pod's
    UIView *_highlight;
    UILabel *_title;
}

- (instancetype)initWithItem:(SGRPlayerMenuItem *)item {
    if (!(self = [super initWithItem:item])) return nil;
    if (!drawn()) {
        UIImage *image = item.image;
        if (image.isSymbolImage) image = [image imageByApplyingSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium]];
        _highlight = [UIView new];
        _highlight.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
        _highlight.layer.cornerRadius = 14;
        _highlight.layer.cornerCurve = kCACornerCurveContinuous;
        _highlight.alpha = 0;
        _highlight.hidden = pod();
        _key = [UIImageView new];
        _glyph = [[UIImageView alloc] initWithImage:[image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        _title = [UILabel new];
        _title.text = item.title;
        _title.font = pod() ? SGRPodFont(11, YES) : tileFont();
        _title.textColor = _glyph.tintColor = pod() ? SGRPodHex(0x2B2B2B, 1) : rowColor(item);
        _title.textAlignment = NSTextAlignmentCenter;
        _title.numberOfLines = 2;
        for (UIView *view in @[_key, _highlight, _glyph, _title]) {
            view.userInteractionEnabled = NO;
            [self addSubview:view];
        }
    }
    [self refresh];
    return self;
}

- (CGFloat)heightForWidth:(CGFloat)width {
    if (style() == SGRMenuTerm) return 42;
    if (style() == SGRMenuAmp) return 58;
    if (pod()) return 8 + 54;
    return kTileTop + kTileGlyph + kTileGap + ceil([_title sizeThatFits:CGSizeMake(MAX(0, width - 2 * kTileSide), CGFLOAT_MAX)].height) + kTileBottom;
}

- (void)drawRect:(CGRect)rect {
    BOOL down = self.highlighted;
    if (style() == SGRMenuTerm) {
        CGRect box = CGRectInset(self.bounds, 4, 5);
        SGRTermBox(box);
        if (down) SGRTermFill(box, SGRTermBright);
        SGRTermWrite(self.item.title.lowercaseString, CGRectInset(box, 4, 0), 13, NO, down ? SGRTermOnTop : SGRTermBright, NSTextAlignmentCenter);
    } else if (style() == SGRMenuAmp) {
        CGRect key = CGRectInset(self.bounds, 3, 4);
        SGRDeckKeyFace(key, down);
        SGRDeckDrawGlyph(SGRMenuGlyph([self.item.key isEqualToString:@"19"] ? @"add to" : self.item.title), CGRectMake(key.origin.x, key.origin.y + 6, key.size.width, 20), 18, 2, SGRDeckAmber);
        SGRDeckWrite(self.item.title, CGRectMake(key.origin.x + 4, key.origin.y + 30, key.size.width - 8, 14), 9, 1, SGRDeckWhite, NSTextAlignmentCenter);
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (drawn()) return;
    CGRect bounds = self.bounds;
    _highlight.frame = CGRectInset(bounds, 4, 4);
    CGFloat top = pod() ? 13 : kTileTop, gap = pod() ? 1 : kTileGap;
    if (pod()) [self drawKey];
    placeGlyph(_glyph, CGRectMake(round((bounds.size.width - kTileGlyph) / 2), top, kTileGlyph, kTileGlyph));
    CGFloat width = MAX(0, bounds.size.width - 2 * kTileSide - (pod() ? 10 : 0));
    _title.frame = CGRectMake(round((bounds.size.width - width) / 2), top + kTileGlyph + gap, width, ceil([_title sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height));
}

- (void)drawKey {
    _key.frame = CGRectMake(4, 8, MAX(0, self.bounds.size.width - 8), MAX(0, self.bounds.size.height - 8));
    _key.image = podKey(_key.bounds.size, self.highlighted, NO);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (drawn()) return;
    if (pod()) [self drawKey];
    if (highlighted) _highlight.alpha = 1;
    else [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self->_highlight.alpha = 0; } completion:nil];
}
@end

#pragma mark - a quick button

@interface SGRPlayerMenuToggle : SGRPlayerMenuPart
@end

@implementation SGRPlayerMenuToggle {
    UIImageView *_key, *_glyph;
    UILabel *_face, *_badge;
}

- (instancetype)initWithItem:(SGRPlayerMenuItem *)item {
    if (!(self = [super initWithItem:item])) return nil;
    if (!drawn()) {
        _key = [UIImageView new];
        _glyph = [UIImageView new];
        _glyph.contentMode = UIViewContentModeCenter;
        _face = [UILabel new];
        _face.textAlignment = NSTextAlignmentCenter;
        _face.adjustsFontSizeToFitWidth = YES;
        _face.minimumScaleFactor = 0.7;
        _face.font = pod() ? SGRPodFont(14, YES) : [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold];
        _badge = [UILabel new];
        _badge.font = [UIFont systemFontOfSize:9 weight:UIFontWeightBold];
        for (UIView *view in @[_key, _glyph, _face, _badge]) {
            view.userInteractionEnabled = NO;
            [self addSubview:view];
        }
    }
    [self refresh];
    return self;
}

- (void)refresh {
    [super refresh];
    if (drawn()) return;
    BOOL on = self.item.on;
    UIColor *ink = pod() ? (on ? UIColor.whiteColor : SGRPodHex(0x2B2B2B, 1)) : on ? UIColor.blackColor : SGRPrimary();
    _glyph.image = self.item.face ? nil : [self.item.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    _glyph.tintColor = _face.textColor = _badge.textColor = ink;
    _face.text = self.item.face;
    _badge.text = self.item.badge;
    [self drawKey];
}

- (void)drawKey {
    CGSize size = self.bounds.size;
    _key.image = pod() ? podKey(size, self.highlighted, self.item.on) : glassKey(size, self.item.on);
}

- (void)drawRect:(CGRect)rect {
    BOOL on = self.item.on, down = self.highlighted;
    NSString *words = self.item.face ?: self.item.title;
    if (self.item.badge) words = [words stringByAppendingFormat:@" %@", self.item.badge];
    if (style() == SGRMenuTerm) {
        CGRect box = CGRectInset(self.bounds, 0, 4);
        SGRTermBox(box);   // paints its inside, so the light goes on after it
        if (on || down) SGRTermFill(box, down ? SGRTermBright : SGRTermHot);
        SGRTermWrite(words.lowercaseString, CGRectInset(box, 3, 0), 13, on, on || down ? SGRTermOnTop : SGRTermBright, NSTextAlignmentCenter);
    } else if (style() == SGRMenuAmp) {
        SGRDeckKeyFace(self.bounds, down);
        SGRDeckLight(CGPointMake(7, 7), on);
        SGRDeckWrite(words, CGRectMake(3, 8, self.bounds.size.width - 6, self.bounds.size.height - 8), 9, 0.5, on ? SGRDeckLime : SGRDeckWhite, NSTextAlignmentCenter);
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (drawn()) return;
    CGRect bounds = self.bounds;
    if (!CGSizeEqualToSize(_key.bounds.size, bounds.size)) [self drawKey];
    _key.frame = _glyph.frame = bounds;
    _face.frame = CGRectInset(bounds, 4, 0);
    _badge.frame = CGRectMake(bounds.size.width - 15, 5, 10, 11);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (drawn()) return;
    if (pod()) [self drawKey];
    else if (highlighted) self.alpha = 0.6;
    else [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{ self.alpha = self.item.disabled ? 0.4 : 1; } completion:nil];
}
@end

// Parts side by side: tiles, or quick buttons.
@interface SGRPlayerMenuLine : UIView
@property (nonatomic) BOOL toggles;
@end
@implementation SGRPlayerMenuLine
@end

#pragma mark - the card

@implementation SGRPlayerMenuCard {
    UIView *_backdrop;
    UIScrollView *_scroll;
    UIView *_page;              // what the plan's views are in
    SGRTermCanvas *_lcd;        // Amp '97's, behind the rows
    NSMutableArray *_plan;
    NSArray<SGRPlayerMenuSection *> *_sections;
    NSMutableArray<NSString *> *_path;   // the keys of the pages gone into
    UIView *_content;           // the caller's view on this page
    UIActivityIndicatorView *_spinner;
    CGPoint _anchor;
    NSString *_song, *_artist, *_album;   // Terminal's
    SGRTermArt *_cover;
    UIImageView *_band;         // Pod's
    NSString *_bandName;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    // Glass takes the appearance it inherits, and this is not in a navigation stack Spotify made dark.
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tintColor = SGRPrimary();
    self.accessibilityViewIsModal = YES;
    _plan = [NSMutableArray array];
    _path = [NSMutableArray array];

    self.accessibilityIdentifier = @"SGR.PlayerMenu";   // a theme's PlayerMenu (registry.json)
    UIColor *themed = SGStyleLaunchColor(@"PlayerMenu", @"background-color");
    if (drawn()) {
        SGRTermCanvas *pane = [SGRTermCanvas new];
        __weak SGRPlayerMenuCard *weakSelf = self;
        pane.draw = ^(CGSize size) { style() == SGRMenuTerm ? [weakSelf drawPane:size] : [weakSelf drawWindow:size]; };
        _backdrop = pane;
        if (style() == SGRMenuTerm) {
            _cover = [SGRTermArt new];
            [pane addSubview:_cover];
        }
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
        _backdrop = [[UIVisualEffectView alloc] initWithEffect:effect];
    }
    _backdrop.userInteractionEnabled = NO;
    [self addSubview:_backdrop];

    _scroll = [UIScrollView new];
    _scroll.backgroundColor = UIColor.clearColor;
    _scroll.showsHorizontalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = NO;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scroll.layer.cornerRadius = style() == SGRMenuGlass ? kCorner : 0;
    _scroll.layer.cornerCurve = kCACornerCurveContinuous;
    _scroll.clipsToBounds = YES;
    if (_band) [self addSubview:_band];
    [self addSubview:_scroll];
    return self;
}

// VoiceOver's escape: a page back, then out.
- (BOOL)accessibilityPerformEscape {
    if (_path.count) {
        [self goBack];
        return YES;
    }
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

- (void)drawWindow:(CGSize)size {
    SGRDeckWindow((CGRect){CGPointZero, size});
    SGRDeckCaption(CGRectMake(4, 5, size.width - 8, 22), [self pageItem].title ?: @"Song menu");
}

#pragma mark the pages

static SGRPlayerMenuItem *itemIn(NSArray<SGRPlayerMenuItem *> *items, NSString *key, void (^each)(SGRPlayerMenuItem *));

static SGRPlayerMenuItem *itemInSections(NSArray<SGRPlayerMenuSection *> *sections, NSString *key, void (^each)(SGRPlayerMenuItem *)) {
    SGRPlayerMenuItem *found = nil;
    for (SGRPlayerMenuSection *section in sections) found = found ?: itemIn(section.items, key, each);
    return found;
}

// The first item by that key anywhere under `items`; `each` is told of all of them.
static SGRPlayerMenuItem *itemIn(NSArray<SGRPlayerMenuItem *> *items, NSString *key, void (^each)(SGRPlayerMenuItem *)) {
    SGRPlayerMenuItem *found = nil;
    for (SGRPlayerMenuItem *item in items) {
        if ([item.key isEqualToString:key]) {
            if (each) each(item);
            found = found ?: item;
        }
        SGRPlayerMenuItem *inside = itemIn(item.children, key, each) ?: itemInSections(item.sections, key, each);
        found = found ?: inside;
    }
    return found;
}

- (SGRPlayerMenuItem *)pageItem { return _path.count ? itemInSections(_sections, _path.lastObject, nil) : nil; }

- (void)clear {
    [_plan removeAllObjects];
    [_page removeFromSuperview];
    _page = nil;
    _lcd = nil;
    _content = nil;
    _spinner = nil;
}

- (UIView *)separator {
    UIView *line = [UIView new];
    line.backgroundColor = SGRHairline();
    line.userInteractionEnabled = NO;
    line.isAccessibilityElement = NO;
    return line;
}

- (void)addRows:(NSArray<SGRPlayerMenuItem *> *)items letters:(NSMutableSet<NSString *> *)letters {
    BOOL flush = YES;
    for (SGRPlayerMenuItem *item in items) if (item.image || item.choice) flush = NO;
    if (!drawn() && !pod()) [_plan addObject:NSNull.null];
    for (SGRPlayerMenuItem *item in items) {
        SGRPlayerMenuRow *row = [[SGRPlayerMenuRow alloc] initWithItem:item];
        row.flush = flush;
        if (style() == SGRMenuTerm && !row.header) row.letter = letterFor(item, letters);
        [row addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        [_plan addObject:row];
    }
    if (!drawn() && !pod()) [_plan addObject:NSNull.null];
}

- (void)addSections:(NSArray<SGRPlayerMenuSection *> *)sections letters:(NSMutableSet<NSString *> *)letters after:(BOOL)after {
    for (SGRPlayerMenuSection *section in sections) {
        if (!section.items.count) continue;
        if (after && !section.toggles && !drawn() && !pod()) [_plan addObject:[self separator]];
        after = YES;
        if (!section.tiles && !section.toggles) {
            [self addRows:section.items letters:letters];
            continue;
        }
        SGRPlayerMenuLine *line = [SGRPlayerMenuLine new];
        line.toggles = section.toggles;
        for (SGRPlayerMenuItem *item in section.items) {
            SGRPlayerMenuPart *part = [(section.toggles ? SGRPlayerMenuToggle.class : SGRPlayerMenuTile.class) alloc];
            part = [part initWithItem:item];
            [part addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
            [line addSubview:part];
        }
        [_plan addObject:line];
    }
}

// The plan of the page `_path` is at, in a view of its own.
- (void)build {
    [self clear];
    while (_path.count && !self.pageItem.opens) [_path removeLastObject];
    SGRPlayerMenuItem *page = self.pageItem;
    NSMutableSet<NSString *> *letters = [NSMutableSet set];
    _page = [UIView new];
    if (style() == SGRMenuAmp) {
        _lcd = [SGRTermCanvas new];
        _lcd.draw = ^(CGSize size) { SGRDeckLCD((CGRect){CGPointZero, size}); };
        [_page addSubview:_lcd];
    }
    if (page) {
        SGRPlayerMenuItem *back = [SGRPlayerMenuItem itemWithTitle:style() == SGRMenuAmp ? @"Back" : page.title image:nil action:nil];   // its window has the name
        back.key = kBack;
        BOOL ticked = NO;
        for (SGRPlayerMenuItem *item in page.children) ticked |= item.choice && item.on;
        back.subtitle = ticked || page.makeExpansion ? nil : page.subtitle;
        [self addRows:@[back] letters:letters];
        if (!drawn() && !pod()) [_plan addObject:[self separator]];
        if (page.makeExpansion) {
            _content = page.makeExpansion();
            if (_content) [_plan addObject:_content];
            if (page.children.count && !drawn() && !pod()) [_plan addObject:[self separator]];
        }
        if (page.children.count) [self addRows:page.children letters:letters];
        [self addSections:page.sections letters:letters after:page.children.count || page.makeExpansion];
    } else {
        [self addSections:_sections letters:letters after:NO];
    }
    for (id entry in _plan) if ([entry isKindOfClass:UIView.class]) [_page addSubview:entry];
    [_scroll addSubview:_page];
    _scroll.contentOffset = CGPointZero;
    _scroll.accessibilityElements = nil;
    [_backdrop setNeedsDisplay];
    [self setNeedsLayout];
}

- (void)showSections:(NSArray<SGRPlayerMenuSection *> *)sections {
    _sections = [sections copy];
    [self build];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
}

- (void)showLoading {
    [self clear];
    _page = [UIView new];
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.color = SGRSecondary();
    [_spinner startAnimating];
    [_page addSubview:_spinner];
    [_scroll addSubview:_page];
    [self setNeedsLayout];
}

// The page `_path` now names takes the old one's place: in from the right going in, from the left coming back.
- (void)turn:(CGFloat)way {
    UIView *old = _page;
    CGFloat offset = _scroll.contentOffset.y, step = SGRReduceMotion() || drawn() ? 0 : 36;   // a program's pages change at once
    [self build];
    [_scroll insertSubview:old atIndex:0];
    old.userInteractionEnabled = NO;
    old.center = CGPointMake(old.center.x, old.center.y - offset);
    [UIView performWithoutAnimation:^{ [self layoutIfNeeded]; }];
    if (drawn()) {
        [old removeFromSuperview];
        if (self.sizeChanged) self.sizeChanged(self);
        [self layoutIfNeeded];
    } else {
        UIView *page = _page;
        page.alpha = 0;
        page.transform = CGAffineTransformMakeTranslation(way * step, 0);
        [UIView animateWithDuration:0.16 animations:^{ old.alpha = 0; }];
        SGRAnimate(SGRMotionLayout, ^{
            old.transform = CGAffineTransformMakeTranslation(-way * step, 0);
            page.alpha = 1;
            page.transform = CGAffineTransformIdentity;
            if (self.sizeChanged) self.sizeChanged(self);
            [self layoutIfNeeded];
        }, ^(BOOL finished) { [old removeFromSuperview]; });
    }
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _page);
}

- (void)goBack {
    if (!_path.count) return;
    [_path removeLastObject];
    [self turn:-1];
}

#pragma mark changes in place

- (void)eachPart:(void (^)(SGRPlayerMenuPart *part))block {
    for (id entry in _plan) {
        if ([entry isKindOfClass:SGRPlayerMenuPart.class]) block(entry);
        else if ([entry isKindOfClass:SGRPlayerMenuLine.class]) for (SGRPlayerMenuPart *part in ((UIView *)entry).subviews) block(part);
    }
}

- (void)update:(NSString *)key with:(void (^)(SGRPlayerMenuItem *item))change {
    itemInSections(_sections, key, change);
    [self eachPart:^(SGRPlayerMenuPart *part) { if ([part.item.key isEqualToString:key]) [part refresh]; }];
}

- (void)setSubtitle:(NSString *)subtitle forKey:(NSString *)key {
    [self update:key with:^(SGRPlayerMenuItem *item) { item.subtitle = subtitle; }];
}

- (void)setExpansionHeight:(CGFloat)height forKey:(NSString *)key {
    SGRPlayerMenuItem *page = self.pageItem;
    BOOL shown = _content && [page.key isEqualToString:key] && fabs(page.expansionHeight - height) > 0.5;
    if (shown) [self layoutIfNeeded];
    itemInSections(_sections, key, ^(SGRPlayerMenuItem *item) { item.expansionHeight = height; });
    if (!shown) return;
    SGRAnimate(SGRMotionLayout, ^{
        [self setNeedsLayout];
        if (self.sizeChanged) self.sizeChanged(self);
        [self layoutIfNeeded];
    }, nil);
}

- (void)tapped:(SGRPlayerMenuPart *)part {
    SGRPlayerMenuItem *item = part.item;
    if ([item.key isEqualToString:kBack]) {
        [self goBack];
        return;
    }
    if (item.opens) {
        NSString *key = (item.target ?: item).key;
        if (!key) return;
        [_path addObject:key];
        [self turn:1];
        return;
    }
    if (item.choice) {
        for (SGRPlayerMenuItem *other in self.pageItem.children) if (other.choice) other.on = other == item;
        [self eachPart:^(SGRPlayerMenuPart *one) { if (one.item.choice) [one refresh]; }];
    }
    if (item.action) item.action();
}

#pragma mark layout

// One pass over the plan: the content's height, and the frames when `apply`.
- (CGFloat)pass:(BOOL)apply width:(CGFloat)width {
    if (_spinner) {
        if (apply) _spinner.center = CGPointMake(width / 2, kLoadingHeight / 2);
        return kLoadingHeight;
    }
    CGFloat y = drawn() ? 4 : 0;
    CGRect rows = CGRectNull;
    for (id entry in _plan) {
        CGRect frame = CGRectMake(0, y, width, 0);
        if (entry == NSNull.null) {
            y += kSectionPadding;
            continue;
        }
        if ([entry isKindOfClass:SGRPlayerMenuRow.class]) {
            frame.size.height = [(SGRPlayerMenuRow *)entry heightForWidth:width];
            if (_lcd && CGRectIsNull(rows)) y = frame.origin.y += 5;
            rows = CGRectUnion(rows, frame);
        } else if (entry == _content) {
            frame.size.height = self.pageItem.expansionHeight;
            if (_lcd) frame = CGRectInset(frame, 10, 0);
            rows = CGRectUnion(rows, frame);
        } else if ([entry isKindOfClass:SGRPlayerMenuLine.class]) {
            SGRPlayerMenuLine *line = entry;
            NSUInteger count = line.subviews.count;
            CGFloat side = line.toggles ? (style() == SGRMenuAmp ? 11 : kToggleSide) : style() == SGRMenuGlass ? kTileSide : 10, gap = line.toggles ? kToggleGap : 0;
            CGFloat each = (width - 2 * side - gap * (count - 1)) / count, top = !line.toggles ? 0 : y > 1 || drawn() ? 4 : 12, tall = line.toggles ? (drawn() ? 38 : kToggleHeight) : 0;
            if (!line.toggles) for (SGRPlayerMenuTile *tile in line.subviews) tall = MAX(tall, [tile heightForWidth:each]);
            frame.size.height = top + tall + (line.toggles ? (drawn() ? 6 : 12) : 0);
            if (apply) [line.subviews enumerateObjectsUsingBlock:^(UIView *part, NSUInteger i, BOOL *stop) {
                part.frame = CGRectMake(side + i * (each + gap), top, each, tall);
            }];
        } else {   // a hairline between two groups
            frame = CGRectMake(kSeparatorInset, y, width - 2 * kSeparatorInset, hairline(self));
        }
        if (apply) ((UIView *)entry).frame = frame;
        y = CGRectGetMaxY(frame);
    }
    if (_lcd && apply) _lcd.frame = CGRectIsNull(rows) ? CGRectZero : CGRectMake(8, CGRectGetMinY(rows) - 3, width - 16, rows.size.height + 6);
    return ceil(y) + (_lcd ? 4 : 0);
}

- (CGFloat)widthNow { return self.bounds.size.width > 0 ? self.bounds.size.width : SGRPlayerMenuWidth; }

- (CGFloat)preferredHeight {
    CGFloat edge = style() == SGRMenuTerm ? SGRTermEdge() : 0, height = [self pass:NO width:[self widthNow] - 2 * edge];
    switch (style()) {
        case SGRMenuTerm: return height + 8 + 2 * edge + kTermHead + kTermFoot;
        case SGRMenuAmp: return height + kAmpHead + kAmpFoot;
        case SGRMenuPod: return height + kPodBand;
        default: return height;
    }
}

- (void)drawBand {
    CGRect band = CGRectMake(0, 0, self.bounds.size.width, kPodBand);
    NSString *name = @"NOW PLAYING MENU";
    if (CGSizeEqualToSize(_band.bounds.size, band.size) && [name isEqualToString:_bandName]) return;
    _bandName = name;
    _band.frame = band;
    _band.image = [[[UIGraphicsImageRenderer alloc] initWithSize:band.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        BOOL black = SGRPodBlack();
        SGRPodGradient(band, black ? SGRPodHex(0x4A4A4E, 1) : SGRPodHex(0xFDFDFD, 1), black ? SGRPodHex(0x1C1C1E, 1) : SGRPodHex(0xC9CDD2, 1));
        [(black ? SGRPodHex(0x000000, 1) : SGRPodHex(0x8E959C, 1)) setFill];
        UIRectFill(CGRectMake(0, 0, band.size.width, 1));
        UIRectFill(CGRectMake(0, band.size.height - 1, band.size.width, 1));
        NSAttributedString *words = [[NSAttributedString alloc] initWithString:name attributes:@{NSFontAttributeName: SGRPodFont(13, YES),
            NSForegroundColorAttributeName: black ? SGRPodHex(0xFFFFFF, 1) : SGRPodHex(0x000000, 1), NSKernAttributeName: @1.5}];
        CGSize size = words.size;
        [words drawAtPoint:CGPointMake(round((band.size.width - size.width) / 2), round((band.size.height - size.height) / 2))];
    }];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds, room = bounds;
    _backdrop.frame = bounds;
    if ([_backdrop isKindOfClass:UIVisualEffectView.class]) SGShapeGlass(_backdrop, kCorner, NO);
    if (style() == SGRMenuTerm) {
        CGFloat edge = SGRTermEdge();
        _cover.frame = CGRectMake(edge + 14, 8 + edge + 18, 72, 72);
        room = CGRectMake(edge, 8 + edge + kTermHead, bounds.size.width - 2 * edge, MAX(0, bounds.size.height - 8 - 2 * edge - kTermHead - 4));
    } else if (style() == SGRMenuAmp) {
        room = CGRectMake(0, kAmpHead, bounds.size.width, MAX(0, bounds.size.height - kAmpHead - 4));
    } else if (_band) {
        [self drawBand];
        room = CGRectMake(0, kPodBand, bounds.size.width, MAX(0, bounds.size.height - kPodBand));
    }
    _scroll.frame = room;
    CGFloat height = [self pass:YES width:room.size.width];
    // Bounds and centre: the page may be under way, under a transform.
    _page.bounds = CGRectMake(0, 0, room.size.width, height);
    _page.center = CGPointMake(room.size.width / 2, height / 2);
    _scroll.contentSize = CGSizeMake(room.size.width, height);
    _scroll.scrollEnabled = height > room.size.height + 0.5;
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
