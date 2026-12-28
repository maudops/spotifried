// See DrawerArt.h. Numbers are the concept's (322 pt wide there, 351 on the phone: left edges kept, rows stretched).
// Spotify's drawer, from the recorded trees of 2026-12-11 (out/phone-tools/*-5side.tree): SideDrawerView 351x844, the
// profile card (SideDrawer_ProfileCardPluginImpl, its Encore.ListRow says "<your name>, View profile"), then rows in views
// identified SideDrawer.YourSoundCapsule (Listening stats), .Recents, .YourUpdates and .Settings, each holding an
// Encore.ListRow identified Components.UI.NavigationRowSideDrawer. The mod's own row is App/ModSettings.x's
// SGModSettingsRow, a UIControl. Trace `drawer` logs what was found and how each tap was passed on.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Shared/Declutter/Declutter.h"
#import "Settings/SGPage.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "DrawerArt.h"

typedef NS_ENUM(NSInteger, SGRDrawerRow) { SGRRowProfile, SGRRowStats, SGRRowRecents, SGRRowUpdates, SGRRowMod, SGRRowSettings, SGRRowClose };

SGRDrawerStyle SGRDrawerStyleNow(void) {
    static SGRDrawerStyle style;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (SGRAppleTheme()) style = SGRDrawerApple;
        else if (SGRTermTheme()) style = SGRDrawerTerm;
        else if (SGRDeckTheme()) style = SGRDrawerAmp;
        else if ([SGThemeNow() isEqualToString:@"Lucid"]) style = SGRDrawerLucid;
        else style = SGRDrawerNone;
    });
    return style;
}

static NSString *rowName(SGRDrawerRow row) {
    switch (row) {
        case SGRRowStats: return @"Listening stats";
        case SGRRowRecents: return @"Recents";
        case SGRRowUpdates: return @"Your Updates";
        case SGRRowMod: return @"Spotifried";
        case SGRRowSettings: return @"Settings and privacy";
        default: return @"";
    }
}
static NSString *rowSymbol(SGRDrawerRow row) {
    switch (row) {
        case SGRRowStats: return @"chart.bar.fill";
        case SGRRowRecents: return @"clock.fill";
        case SGRRowUpdates: return @"bell.fill";
        case SGRRowMod: return @"star.fill";
        case SGRRowSettings: return @"gearshape.fill";
        default: return @"person.fill";
    }
}
static NSString *rowKey(SGRDrawerRow row) {
    switch (row) {
        case SGRRowStats: return @"s";
        case SGRRowRecents: return @"r";
        case SGRRowUpdates: return @"u";
        case SGRRowMod: return @"m";
        case SGRRowSettings: return @",";
        default: return @"p";
    }
}

#pragma mark - Spotify's drawer, read

static UIView *profileCard(UIView *root) {
    __block UIView *found = nil;
    SGForEachView(root, ^(UIView *v) {
        if (!found && [NSStringFromClass(v.class) containsString:@"SideDrawerProfileCardElement"]) found = v;
    });
    return found;
}

static UIView *profileRow(UIView *root) {
    UIView *card = profileCard(root);
    __block UIView *found = nil;
    if (card) SGForEachView(card, ^(UIView *v) {
        if (!found && [v.accessibilityIdentifier isEqualToString:@"Encore.ListRow"]) found = v;
    });
    return found;
}

static NSString *identifierOf(SGRDrawerRow row) {
    switch (row) {
        case SGRRowStats: return @"SideDrawer.YourSoundCapsule";
        case SGRRowRecents: return @"SideDrawer.Recents";
        case SGRRowUpdates: return @"SideDrawer.YourUpdates";
        case SGRRowSettings: return @"SideDrawer.Settings";
        default: return nil;
    }
}

static UIView *cellOf(UIView *view) {
    for (UIView *up = view; up; up = up.superview) if ([up isKindOfClass:UICollectionViewCell.class]) return up;
    return nil;
}

// The view of Spotify's (or the mod's) a drawn row stands for; nil when the drawer has none, or the mod took it out.
static UIView *targetOf(UIView *root, SGRDrawerRow row) {
    if (row == SGRRowProfile) return profileRow(root);
    if (row == SGRRowMod) {
        Class mod = NSClassFromString(@"SGModSettingsRow");
        __block UIView *found = nil;
        if (mod) SGForEachView(root, ^(UIView *v) { if (!found && [v isKindOfClass:mod]) found = v; });
        return found;
    }
    NSString *identifier = identifierOf(row);
    __block UIView *holder = nil;
    SGForEachView(root, ^(UIView *v) { if (!holder && [v.accessibilityIdentifier isEqualToString:identifier]) holder = v; });
    if (!holder) return nil;
    UIView *cell = cellOf(holder);
    if (cell && cell.alpha < 0.01) return nil;   // dropped by Hide clutter (App/ModSettings.x)
    __block UIView *found = nil;
    SGForEachView(holder, ^(UIView *v) {
        if (!found && [v.accessibilityIdentifier isEqualToString:@"Components.UI.NavigationRowSideDrawer"]) found = v;
    });
    return found ?: holder;
}

static void tapSpotify(UIView *root, SGRDrawerRow row) {
    UIView *target = targetOf(root, row);
    if (!target) {
        SGTrace(@"drawer", @"tap %@: nothing of Spotify's under it", rowName(row));
        return;
    }
    if (SGRFireTapRecognizers(target)) {
        SGTrace(@"drawer", @"tap %@: %@'s tap recognizer", rowName(row), target.class);
        return;
    }
    if ([target isKindOfClass:UIControl.class]) {
        [(UIControl *)target sendActionsForControlEvents:UIControlEventTouchUpInside];
        SGTrace(@"drawer", @"tap %@: %@ as a control", rowName(row), target.class);
        return;
    }
    UICollectionViewCell *cell = (UICollectionViewCell *)cellOf(target);
    UICollectionView *list = nil;
    for (UIView *up = cell.superview; up && !list; up = up.superview) if ([up isKindOfClass:UICollectionView.class]) list = (UICollectionView *)up;
    NSIndexPath *path = cell && list ? [list indexPathForCell:cell] : nil;
    if (path && [list.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) {
        [list.delegate collectionView:list didSelectItemAtIndexPath:path];
        SGTrace(@"drawer", @"tap %@: the list's select at %@", rowName(row), path);
        return;
    }
    BOOL done = [target accessibilityActivate];
    SGTrace(@"drawer", @"tap %@: accessibility activate %@ (%d)", rowName(row), target.class, done);
}

#pragma mark - the drawing

static void drawText(NSString *text, CGRect rect, UIFont *font, UIColor *color, NSTextAlignment way) {
    if (!text.length) return;
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = way;
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    CGFloat h = ceil(font.lineHeight);
    CGRect line = CGRectMake(rect.origin.x, round(CGRectGetMidY(rect) - h / 2), rect.size.width, h);
    [text drawInRect:line withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: p}];
}

static void symbol(NSString *name, CGRect rect, CGFloat size, UIColor *color) {
    UIImageSymbolConfiguration *c = [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightSemibold];
    UIImage *image = [[UIImage systemImageNamed:name withConfiguration:c] imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    if (!image) return;
    CGSize s = image.size;
    [image drawInRect:CGRectMake(round(CGRectGetMidX(rect) - s.width / 2), round(CGRectGetMidY(rect) - s.height / 2), s.width, s.height)];
}

static void picture(UIImage *image, CGRect rect, BOOL round_, BOOL pixels) {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    if (round_) [[UIBezierPath bezierPathWithOvalInRect:rect] addClip];
    if (image) {
        if (pixels) CGContextSetInterpolationQuality(c, kCGInterpolationNone);
        CGSize s = image.size;
        CGFloat scale = MAX(rect.size.width / MAX(s.width, 1), rect.size.height / MAX(s.height, 1));
        CGSize d = CGSizeMake(s.width * scale, s.height * scale);
        [image drawInRect:CGRectMake(CGRectGetMidX(rect) - d.width / 2, CGRectGetMidY(rect) - d.height / 2, d.width, d.height)];
    } else {
        [[UIColor colorWithWhite:0.3 alpha:1] setFill];
        UIRectFill(rect);
    }
    CGContextRestoreGState(c);
}

static UIColor *rgba(uint32_t hex, CGFloat a) {
    return [UIColor colorWithRed:((hex >> 16) & 255) / 255.0 green:((hex >> 8) & 255) / 255.0 blue:(hex & 255) / 255.0 alpha:a];
}

@interface SGRDrawerArt : UIView
@property (nonatomic) SGRDrawerStyle style;
@property (nonatomic, weak) UIView *spotify;   // the drawer's view, where Spotify's rows are
@property (nonatomic, copy) NSString *name, *plan;
@property (nonatomic, strong) UIImage *avatar, *cover;
@property (nonatomic, copy) NSArray<NSNumber *> *rows;
@property (nonatomic, copy) void (^onRow)(NSInteger row);   // a stand-in's taps, kept for the drawer to come
- (void)refresh;
- (void)go:(NSInteger)row;
@end

@implementation SGRDrawerArt {
    NSMutableArray<NSValue *> *_hitRects;
    NSMutableArray<NSNumber *> *_hitRows;
    NSInteger _pressed;
    UIImageView *_back;
    UIVisualEffectView *_blur;
    CAGradientLayer *_fade;
    SGRTermArt *_dots;
    UIView *_cursor;
    SGRTermCanvas *_face;   // the drawing, over the backdrop: a view's own drawing sits under its subviews
}

- (instancetype)initWithStyle:(SGRDrawerStyle)style {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _style = style;
    _pressed = -1;
    _hitRects = [NSMutableArray array];
    _hitRows = [NSMutableArray array];
    self.contentMode = UIViewContentModeRedraw;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.accessibilityIdentifier = @"SGR.Drawer";
    if (style == SGRDrawerApple || style == SGRDrawerLucid) {
        self.backgroundColor = UIColor.blackColor;
        _back = [UIImageView new];
        _back.contentMode = UIViewContentModeScaleAspectFill;
        _back.clipsToBounds = YES;
        _back.alpha = style == SGRDrawerApple ? 0.75 : 1;
        [self addSubview:_back];
        _blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:style == SGRDrawerApple ? UIBlurEffectStyleSystemThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialDark]];
        _blur.userInteractionEnabled = NO;
        _blur.hidden = style == SGRDrawerLucid;   // its light is a picture already, so nothing is blurred live as it slides
        [self addSubview:_blur];
        _fade = [CAGradientLayer layer];
        _fade.colors = style == SGRDrawerApple ? @[(id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor]
                                               : @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0.55].CGColor];
        [self.layer addSublayer:_fade];
    }
    _face = [SGRTermCanvas new];
    _face.contentMode = UIViewContentModeRedraw;
    __weak SGRDrawerArt *weak = self;
    _face.draw = ^(CGSize size) { [weak drawFace]; };
    [self addSubview:_face];
    if (style == SGRDrawerTerm) {
        _dots = [SGRTermArt new];
        [self addSubview:_dots];
        _cursor = SGRTermCursor();
        [self addSubview:_cursor];
    }
    return self;
}

- (CGFloat)top {
    return MAX(self.safeAreaInsets.top, self.window.safeAreaInsets.top);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_style == SGRDrawerApple) {
        _back.frame = CGRectMake(-40, -40, size.width + 80, 460);
        _blur.frame = _back.frame;
        _fade.frame = CGRectMake(0, 170, size.width, 250);
    } else if (_style == SGRDrawerLucid) {
        _back.frame = self.bounds;
        _blur.frame = self.bounds;
        _fade.frame = CGRectMake(0, size.height * 0.5, size.width, size.height * 0.5);
    }
    [CATransaction commit];
    _face.frame = self.bounds;
    if (_dots) _dots.frame = CGRectMake(26, self.top + 33, 80, 80);
    [_face setNeedsDisplay];
}

- (void)setNeedsDisplay {
    [super setNeedsDisplay];
    [_face setNeedsDisplay];
}

- (void)refresh {
    if (_style != SGRDrawerLucid) _back.image = _cover;
    else if (!_cover) _back.image = SGRLucidNoArt().light;
    else {
        UIImage *cover = _cover;
        __weak SGRDrawerArt *weak = self;
        SGRLucidLight(cover, ^(UIImage *light) {
            SGRDrawerArt *art = weak;
            if (art && art->_cover == cover) art->_back.image = light;
        });
    }
    if (_dots && _dots.picture != _avatar) _dots.picture = _avatar;
    [self setNeedsDisplay];
}

- (void)hit:(CGRect)rect row:(SGRDrawerRow)row {
    [_hitRects addObject:[NSValue valueWithCGRect:rect]];
    [_hitRows addObject:@(row)];
}

- (void)drawFace {
    [_hitRects removeAllObjects];
    [_hitRows removeAllObjects];
    switch (_style) {
        case SGRDrawerApple: [self drawApple]; break;
        case SGRDrawerTerm: [self drawTerm]; break;
        case SGRDrawerAmp: [self drawAmp]; break;
        case SGRDrawerLucid: [self drawLucid]; break;
        default: break;
    }
}

static NSString *version(void) { return [NSString stringWithFormat:@"Spotifried %s", SG_VERSION]; }

#pragma mark Apple Music: the Music app's account sheet

- (void)drawApple {
    CGFloat W = self.bounds.size.width, top = self.top + 31;
    UIColor *red = rgba(0xFA2D48, 1);
    CGRect face = CGRectMake(round((W - 84) / 2), top, 84, 84);
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    CGContextSetShadowWithColor(c, CGSizeMake(0, 10), 30, [UIColor colorWithWhite:0 alpha:0.5].CGColor);
    [[UIColor blackColor] setFill];
    [[UIBezierPath bezierPathWithOvalInRect:face] fill];
    CGContextRestoreGState(c);
    picture(_avatar, face, YES, NO);
    drawText(_name, CGRectMake(16, top + 100, W - 32, 34), [UIFont systemFontOfSize:28 weight:UIFontWeightBold], UIColor.whiteColor, NSTextAlignmentCenter);
    drawText(@"View Profile", CGRectMake(16, top + 136, W - 32, 20), [UIFont systemFontOfSize:15], red, NSTextAlignmentCenter);
    [self hit:CGRectMake(0, top - 10, W, 172) row:SGRRowProfile];

    NSArray *colours = @[@(0xFA2D48), @(0xFF9500), @(0x5E5CE6)];
    NSMutableArray *first = [NSMutableArray array], *second = [NSMutableArray array];
    for (NSNumber *row in _rows) [(row.integerValue >= SGRRowMod ? second : first) addObject:row];
    CGFloat y = top + 180;
    for (NSArray *group in @[first, second]) {
        if (!group.count) continue;
        CGRect box = CGRectMake(16, y, W - 32, 50 * group.count);
        [rgba(0x2C2C30, 0.72) setFill];
        [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:14] fill];
        for (NSUInteger i = 0; i < group.count; i++) {
            SGRDrawerRow row = [group[i] integerValue];
            CGRect r = CGRectMake(box.origin.x, box.origin.y + 50 * i, box.size.width, 50);
            if ((NSInteger)row == _pressed) {
                CGContextSaveGState(c);
                [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:14] addClip];
                [[UIColor colorWithWhite:1 alpha:0.1] setFill];
                UIRectFill(r);
                CGContextRestoreGState(c);
            }
            if (i) {
                [[UIColor colorWithWhite:1 alpha:0.14] setFill];
                UIRectFill(CGRectMake(r.origin.x + 58, r.origin.y, r.size.width - 58, 0.5));
            }
            uint32_t tone = row == SGRRowMod ? 0xFA2D48 : row == SGRRowSettings ? 0x8E8E93 : (uint32_t)[colours[MIN(i, 2)] unsignedIntValue];
            CGRect tile = CGRectMake(r.origin.x + 14, r.origin.y + 11, 29, 29);
            [rgba(tone, 1) setFill];
            [[UIBezierPath bezierPathWithRoundedRect:tile cornerRadius:7] fill];
            symbol(rowSymbol(row), tile, 14, UIColor.whiteColor);
            drawText(rowName(row), CGRectMake(r.origin.x + 58, r.origin.y, r.size.width - 90, 50), [UIFont systemFontOfSize:17], UIColor.whiteColor, NSTextAlignmentLeft);
            symbol(@"chevron.right", CGRectMake(CGRectGetMaxX(r) - 30, r.origin.y, 16, 50), 13, [UIColor colorWithWhite:0.92 alpha:0.3]);
            [self hit:r row:row];
        }
        y = CGRectGetMaxY(box) + 20;
    }
    drawText(version(), CGRectMake(16, y - 2, W - 32, 18), [UIFont systemFontOfSize:13], [UIColor colorWithWhite:0.92 alpha:0.38], NSTextAlignmentCenter);
}

#pragma mark Terminal: whoami, then a menu of keys

- (void)drawTerm {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, top = self.top + 15;
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermFill(CGRectMake(W - 1, 0, 1, H), SGRTermDim);
    SGRTermFill(CGRectMake(W - 4, 0, 1, H), SGRTermDim);
    CGRect who = CGRectMake(12, top, W - 28, 118);
    SGRTermPane(who, @"1", @"whoami", @"~");
    CGFloat x = who.origin.x + 108;
    SGRTermWrite(_name, CGRectMake(x, top + 18, W - x - 26, 22), 17, YES, SGRTermHot, NSTextAlignmentLeft);
    if (_plan.length) SGRTermWrite(_plan.lowercaseString, CGRectMake(x, top + 42, W - x - 26, 18), 13, NO, SGRTermDim, NSTextAlignmentLeft);
    CGRect key = CGRectMake(x, top + 68, MIN(180, W - x - 26), 24);
    SGRTermFill(key, SGRTermBright);
    SGRTermWrite(@"p view profile", key, 13, YES, SGRTermOnTop, NSTextAlignmentCenter);
    [self hit:who row:SGRRowProfile];

    CGFloat y = CGRectGetMaxY(who) + 20;
    CGRect menu = CGRectMake(12, y, W - 28, 14 + 46 * _rows.count);
    SGRTermPane(menu, @"2", @"menu", [NSString stringWithFormat:@"%lu", (unsigned long)_rows.count]);
    NSInteger cursor = _pressed >= 0 ? _pressed : _rows.firstObject.integerValue;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        SGRDrawerRow row = _rows[i].integerValue;
        CGRect r = CGRectMake(menu.origin.x + 3, y + 10 + 46 * i, menu.size.width - 6, 44);
        BOOL on = (NSInteger)row == cursor;
        if (on) SGRTermFill(r, SGRTermRaised);
        SGRTermWrite(rowKey(row), CGRectMake(r.origin.x + 11, r.origin.y, 20, 44), 13, YES, SGRTermHot, NSTextAlignmentLeft);
        SGRTermWrite(rowName(row).lowercaseString, CGRectMake(r.origin.x + 41, r.origin.y, r.size.width - 80, 44), 13, on, on ? SGRTermHot : SGRTermBright, NSTextAlignmentLeft);
        if (on) SGRTermWrite(@"<", CGRectMake(CGRectGetMaxX(r) - 24, r.origin.y, 14, 44), 13, NO, SGRTermHot, NSTextAlignmentLeft);
        [self hit:r row:row];
    }
    CGFloat prompt = CGRectGetMaxY(menu) + 16;
    NSString *line = [NSString stringWithFormat:@"$ open %@", @[@"profile", @"stats", @"recents", @"updates", @"spotifried", @"settings", @"close"][MAX(0, MIN(cursor, SGRRowClose))]];
    CGFloat wide = SGRTermWrite(line, CGRectMake(16, prompt, W - 40, 18), 13, NO, SGRTermBright, NSTextAlignmentLeft);
    SGRTermWrite(@"$", CGRectMake(16, prompt, 10, 18), 13, NO, SGRTermDim, NSTextAlignmentLeft);
    _cursor.frame = CGRectMake(16 + wide + 6, prompt + 1, 8, 15);
    CGRect close = CGRectMake(16, H - 60, 90, 28);
    SGRTermWrite(@"q", close, 13, YES, SGRTermHot, NSTextAlignmentLeft);
    SGRTermWrite(@"close", CGRectOffset(close, 16, 0), 13, NO, SGRTermDim, NSTextAlignmentLeft);
    SGRTermWrite(@SG_VERSION, CGRectMake(W - 130, H - 60, 110, 28), 13, NO, SGRTermDim, NSTextAlignmentRight);
    [self hit:CGRectInset(close, -8, -8) row:SGRRowClose];
}

#pragma mark Amp '97: the deck's user window and main menu

- (void)drawAmp {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, top = self.top + 9;
    SGRDeckFill(self.bounds, SGRDeckChassis);
    [[UIColor colorWithRed:0.016 green:0.031 blue:0.055 alpha:1] setFill];
    UIRectFill(CGRectMake(W - 2, 0, 2, H));
    CGRect user = CGRectMake(8, top, W - 18, 150);
    SGRDeckWindow(user);
    SGRDeckCaption(CGRectMake(user.origin.x, top + 6, user.size.width, 22), @"User");
    CGRect lcd = CGRectMake(user.origin.x + 8, top + 34, user.size.width - 16, 62);
    SGRDeckLCD(lcd);
    picture(_avatar, CGRectMake(lcd.origin.x + 6, lcd.origin.y + 6, 46, 46), NO, YES);
    SGRDeckWrite(_name, CGRectMake(lcd.origin.x + 62, lcd.origin.y + 8, lcd.size.width - 70, 18), 13, 2, SGRDeckLime, NSTextAlignmentLeft);
    if (_plan.length) SGRDeckWrite(_plan, CGRectMake(lcd.origin.x + 62, lcd.origin.y + 30, lcd.size.width - 70, 12), 8, 2, SGRDeckGrey, NSTextAlignmentLeft);
    CGRect key = CGRectMake(user.origin.x + 8, top + 104, user.size.width - 16, 36);
    SGRDeckKeyFace(key, _pressed == SGRRowProfile);
    SGRDeckWrite(@"View profile", key, 10, 2, SGRDeckWhite, NSTextAlignmentCenter);
    [self hit:user row:SGRRowProfile];

    CGFloat y = CGRectGetMaxY(user) + 12;
    CGRect menu = CGRectMake(8, y, W - 18, 34 + 46 * _rows.count + 38);
    SGRDeckWindow(menu);
    SGRDeckCaption(CGRectMake(menu.origin.x, y + 6, menu.size.width, 22), @"Main menu");
    CGRect list = CGRectMake(menu.origin.x + 8, y + 34, menu.size.width - 16, 46 * _rows.count);
    SGRDeckLCD(list);
    NSInteger cursor = _pressed >= 0 ? _pressed : _rows.firstObject.integerValue;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        SGRDrawerRow row = _rows[i].integerValue;
        CGRect r = CGRectMake(list.origin.x + 2, list.origin.y + 46 * i, list.size.width - 4, 46);
        BOOL on = (NSInteger)row == cursor;
        if (on) SGRDeckFill(CGRectInset(r, 0, 1), SGRDeckBlue);
        else {
            [[UIColor colorWithRed:0.078 green:0.118 blue:0.173 alpha:1] setFill];
            UIRectFill(CGRectMake(r.origin.x, CGRectGetMaxY(r) - 1, r.size.width, 1));
        }
        SGRDeckLight(CGPointMake(r.origin.x + 10, r.origin.y + 20), on);
        SGRDeckWrite([NSString stringWithFormat:@"%02lu.", (unsigned long)i + 1], CGRectMake(r.origin.x + 24, r.origin.y, 30, 46), 11, 2, on ? SGRDeckWhite : SGRDeckGrey, NSTextAlignmentLeft);
        symbol(rowSymbol(row), CGRectMake(r.origin.x + 56, r.origin.y + 14, 18, 18), 12, on ? UIColor.whiteColor : SGRDeckColor(SGRDeckAmber));
        SGRDeckWrite(rowName(row), CGRectMake(r.origin.x + 84, r.origin.y, r.size.width - 90, 46), 11, 2, SGRDeckWhite, NSTextAlignmentLeft);
        [self hit:r row:row];
    }
    CGFloat foot = CGRectGetMaxY(list) + 6;
    SGRDeckWrite([NSString stringWithFormat:@"%lu items", (unsigned long)_rows.count], CGRectMake(list.origin.x, foot, 100, 20), 8, 2, SGRDeckGrey, NSTextAlignmentLeft);
    SGRDeckWrite(@"v" SG_VERSION, CGRectMake(CGRectGetMaxX(list) - 140, foot, 140, 20), 8, 2, SGRDeckAmber, NSTextAlignmentRight);
    CGRect close = CGRectMake(8, CGRectGetMaxY(menu) + 12, W - 18, 44);
    SGRDeckKeyFace(close, _pressed == SGRRowClose);
    SGRDeckWrite(@"‹ Close", close, 10, 2, SGRDeckWhite, NSTextAlignmentCenter);
    [self hit:close row:SGRRowClose];
}

#pragma mark Lucid: the song's light, you and your week, plain rows (concept docs/concepts/lucid/sheets.html, 2026-12-21)

// This week at a glance: what the mod's own play log (Shared/ListeningStats) says was listened to on each of the last seven
// days, today last. The log is read on a queue of its own (only its first two columns), at launch and as a drawer opens,
// so the drawer never waits for it; an empty week draws nothing.
static NSArray<NSNumber *> *sg_week;   // seven ms totals, oldest first
static NSArray<NSString *> *sg_weekDays;
static void readWeek(void (^done)(void)) {
    static BOOL reading;
    if (reading) return;
    reading = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
        NSString *text = [NSString stringWithContentsOfFile:[support stringByAppendingPathComponent:@"spoti.pw/Listening.tsv"] encoding:NSUTF8StringEncoding error:nil];
        NSCalendar *calendar = NSCalendar.currentCalendar;
        NSDate *today = [calendar startOfDayForDate:NSDate.date];
        NSTimeInterval first = [[calendar dateByAddingUnit:NSCalendarUnitDay value:-6 toDate:today options:0] timeIntervalSince1970];
        long long ms[7] = {0};
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
            const char *c = line.UTF8String;
            long long end = 0, played = 0;
            if (!c || sscanf(c, "%lld\t%lld", &end, &played) != 2 || end < first) continue;
            NSInteger day = [calendar components:NSCalendarUnitDay fromDate:today toDate:[calendar startOfDayForDate:[NSDate dateWithTimeIntervalSince1970:end]] options:0].day + 6;   // from midnight to midnight: part of a day back counted as none, a day late
            if (day >= 0 && day < 7) ms[day] += played;
        }
        NSMutableArray *week = [NSMutableArray array], *names = [NSMutableArray array];
        NSDateFormatter *format = [NSDateFormatter new];
        format.dateFormat = @"EEEE";
        for (NSInteger i = 0; i < 7; i++) {
            [week addObject:@(ms[i])];
            [names addObject:[format stringFromDate:[calendar dateByAddingUnit:NSCalendarUnitDay value:i - 6 toDate:today options:0]]];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            reading = NO;
            BOOL changed = ![week isEqualToArray:sg_week ?: @[]];
            sg_week = week;
            sg_weekDays = names;
            if (changed && done) done();
        });
    });
}
__attribute__((constructor)) static void weekAhead(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (SGRedesignedUI() && [SGThemeNow() isEqualToString:@"Lucid"]) readWeek(nil);
    });
}
static NSString *spoken(long long ms) {
    long long minutes = ms / 60000;
    return minutes >= 60 ? [NSString stringWithFormat:@"%lld h %lld min", minutes / 60, minutes % 60] : [NSString stringWithFormat:@"%lld min", MAX(1, minutes)];
}

- (void)drawLucid {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, side = 24, y = self.top + 26;
    UIColor *quiet = [UIColor colorWithWhite:1 alpha:0.6];
    UIFont *title = SGRLucidTitleFont(25), *word = SGRLucidFont(18, UIFontWeightMedium), *small = SGRLucidFont(14.5, UIFontWeightMedium);
    // you: the picture at the left, your name and View profile beside it
    picture(_avatar, CGRectMake(side, y, 60, 60), YES, NO);
    BOOL held = _pressed == SGRRowProfile;
    drawText(_name, CGRectMake(side + 74, y + 5, W - 2 * side - 74, 32), title, UIColor.whiteColor, NSTextAlignmentLeft);
    drawText(@"View profile", CGRectMake(side + 74, y + 37, W - 2 * side - 74, 19), small, held ? UIColor.whiteColor : quiet, NSTextAlignmentLeft);
    [self hit:CGRectMake(0, y - 10, W, 80) row:SGRRowProfile];
    y += 84;
    __weak typeof(self) weakSelf = self;
    readWeek(^{ [weakSelf refresh]; });
    long long total = 0, most = 0;
    NSInteger busiest = 6;
    for (NSInteger i = 0; i < (NSInteger)sg_week.count; i++) {
        long long ms = sg_week[i].longLongValue;
        total += ms;
        if (ms > most) most = ms, busiest = i;
    }
    if (total >= 60000) {   // seven slim bars, the busiest day lit, and what they add up to
        CGFloat tall = 50, bar = 14, gap = 12;
        for (NSInteger i = 0; i < 7; i++) {
            CGFloat h = MAX(4, round(tall * sg_week[i].longLongValue / (double)most));
            UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(side + i * (bar + gap), y + tall - h, bar, h) cornerRadius:MIN(7, h / 2)];
            [(i == busiest ? UIColor.whiteColor : [UIColor colorWithWhite:1 alpha:0.2]) setFill];
            [path fill];
        }
        NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:spoken(total) attributes:@{NSFontAttributeName : SGRLucidFont(13.5, UIFontWeightSemibold), NSForegroundColorAttributeName : UIColor.whiteColor}];
        [line appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@" this week \u00B7 most on %@", sg_weekDays[busiest]] attributes:@{NSFontAttributeName : SGRLucidFont(13.5, UIFontWeightMedium), NSForegroundColorAttributeName : quiet}]];
        [line drawWithRect:CGRectMake(side, y + tall + 12, W - 2 * side, 18) options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine context:nil];
        [self hit:CGRectMake(0, y - 6, W, tall + 40) row:SGRRowStats];
        y += tall + 50;
    }
    y += 8;
    for (NSUInteger i = 0; i < _rows.count; i++) {
        SGRDrawerRow row = _rows[i].integerValue;
        CGRect r = CGRectMake(0, y, W, 58);
        if ((NSInteger)row == _pressed) {
            [[UIColor colorWithWhite:1 alpha:0.08] setFill];
            UIRectFillUsingBlendMode(r, kCGBlendModeNormal);
        }
        symbol(rowSymbol(row), CGRectMake(side, y, 24, 58), 17, [UIColor colorWithWhite:1 alpha:0.9]);
        drawText(rowName(row), CGRectMake(side + 42, y, W - 2 * side - 42, 58), word, UIColor.whiteColor, NSTextAlignmentLeft);
        if (i + 1 < _rows.count) {
            [[UIColor colorWithWhite:1 alpha:0.14] setFill];
            UIRectFillUsingBlendMode(CGRectMake(side + 42, y + 57.5, W - 2 * side - 42, 0.5), kCGBlendModeNormal);
        }
        [self hit:r row:row];
        y += 58;
    }
    CGFloat foot = MAX(y + 20, H - MAX(self.safeAreaInsets.bottom, 12) - 34);
    drawText(version(), CGRectMake(side, foot, W - 2 * side, 18), SGRLucidFont(12.5, UIFontWeightMedium), [UIColor colorWithWhite:1 alpha:0.4], NSTextAlignmentLeft);
}

#pragma mark touch

- (NSInteger)rowAt:(CGPoint)point {
    // the last laid wins: rows sit inside the profile's window in none of the styles, but the close key may
    for (NSInteger i = (NSInteger)_hitRects.count - 1; i >= 0; i--) {
        if (CGRectContainsPoint(_hitRects[(NSUInteger)i].CGRectValue, point)) return _hitRows[(NSUInteger)i].integerValue;
    }
    return -1;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _pressed = [self rowAt:[touches.anyObject locationInView:self]];
    [self setNeedsDisplay];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    NSInteger now = [self rowAt:[touches.anyObject locationInView:self]];
    if (now == _pressed) return;
    _pressed = now;
    [self setNeedsDisplay];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    _pressed = -1;
    [self setNeedsDisplay];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    NSInteger row = [self rowAt:[touches.anyObject locationInView:self]];
    _pressed = -1;
    [self setNeedsDisplay];
    if (row < 0) return;
    if (_onRow) _onRow(row);
    else [self go:row];
}

- (void)go:(NSInteger)row {
    if (row == SGRRowClose) {
        UIViewController *presented = [self presentedController];
        SGTrace(@"drawer", @"close: dismissing %@", presented.class);
        [presented.presentingViewController dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    // the week drawn above the rows is the mod's own count, so both open its page (Lucid/LucidStats.x), not Spotify's
    if (row == SGRRowStats && _style == SGRDrawerLucid && SGListeningStatsLook) {
        UIViewController *presenting = [self presentedController].presentingViewController;
        if (presenting) {
            SGShowUnderDrawer(presenting, SGListeningStatsPage());
            return;
        }
    }
    if (row == SGRRowMod && !targetOf(self.spotify, SGRRowMod)) {
        UIViewController *presenting = [self presentedController].presentingViewController;
        SGTrace(@"drawer", @"tap Spotifried: no row of the mod's, dismissing to %@", presenting.class);
        [presenting dismissViewControllerAnimated:YES completion:^{ SGOpenModSettings(presenting.view); }];
        return;
    }
    tapSpotify(self.spotify, row);
}

- (UIViewController *)presentedController {
    UIViewController *owner = nil;
    for (UIResponder *r = self; r && !owner; r = r.nextResponder) if ([r isKindOfClass:UIViewController.class]) owner = (UIViewController *)r;
    while (owner.parentViewController) owner = owner.parentViewController;
    return owner;
}
@end

#pragma mark - applying

static char kArtKey;

static NSString *nameIn(UIView *root) {
    NSString *spoken = profileRow(root).accessibilityLabel;   // "<your name>, View profile"
    NSRange comma = [spoken rangeOfString:@", " options:NSBackwardsSearch];
    return comma.location == NSNotFound ? spoken : [spoken substringToIndex:comma.location];
}

static NSString *planIn(UIView *root) {
    // Your plan's badge ("Spotify Free"), in the row App/ModSettings.x keeps unseen
    UIView *badge = SGRFindByIdentifier(root, @"Components.UI.SideDrawer.BadgeLabel-internal", NULL);
    return [badge isKindOfClass:UILabel.class] ? ((UILabel *)badge).text : nil;
}

// What the last drawer showed, kept over a launch (the picture only within one): a new drawer is empty for its first
// tenths, and the stand-in (DrawerLead.x) is drawn before Spotify has built anything.
static NSString *const kLastKey = @"spotifyglass.redesign.drawer.last";
static NSString *sg_lastName, *sg_lastPlan;
static NSArray<NSNumber *> *sg_lastRows;
static UIImage *sg_lastAvatar;

static void readLast(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *last = [NSUserDefaults.standardUserDefaults dictionaryForKey:kLastKey];
        if (![last[@"name"] isKindOfClass:NSString.class] || ![last[@"rows"] isKindOfClass:NSArray.class]) return;
        sg_lastName = last[@"name"];
        sg_lastPlan = last[@"plan"];
        sg_lastRows = last[@"rows"];
    });
}

static void keepLast(NSString *name, NSString *plan, NSArray<NSNumber *> *rows, UIImage *avatar) {
    if (avatar) sg_lastAvatar = avatar;
    if (!name.length || ([name isEqualToString:sg_lastName] && [rows isEqualToArray:sg_lastRows] && (plan == sg_lastPlan || [plan isEqualToString:sg_lastPlan]))) return;
    sg_lastName = name;
    sg_lastPlan = plan;
    sg_lastRows = rows;
    NSMutableDictionary *last = [@{@"name" : name, @"rows" : rows} mutableCopy];
    if (plan) last[@"plan"] = plan;
    [NSUserDefaults.standardUserDefaults setObject:last forKey:kLastKey];
}

UIView *SGRDrawerArtStandIn(UIView *face, void (^onRow)(NSInteger row)) {
    SGRDrawerStyle style = SGRDrawerStyleNow();
    readLast();
    if (style == SGRDrawerNone || !sg_lastName.length) return nil;
    SGRDrawerArt *art = [[SGRDrawerArt alloc] initWithStyle:style];
    art.name = sg_lastName;
    art.plan = sg_lastPlan;
    art.rows = sg_lastRows;
    art.avatar = sg_lastAvatar ?: (face ? SGRTermPicture(face) : nil);
    if (style == SGRDrawerApple || style == SGRDrawerLucid) art.cover = SGRNowPlayingArtwork(NULL, NULL);
    art.onRow = onRow;
    [art refresh];
    return art;
}

void SGRDrawerArtGo(UIView *root, NSInteger row) {
    SGRDrawerArt *art = objc_getAssociatedObject(root, &kArtKey);
    [art go:row];
}

void SGRDrawerArtApply(UIView *root) {
    SGRDrawerStyle style = SGRDrawerStyleNow();
    if (style == SGRDrawerNone || !root) return;
    CFTimeInterval began = CACurrentMediaTime();
    static char kOpenedKey;
    SGRDrawerArt *art = objc_getAssociatedObject(root, &kArtKey);
    if (!art) {
        objc_setAssociatedObject(root, &kOpenedKey, @(began), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        art = [[SGRDrawerArt alloc] initWithStyle:style];
        art.spotify = root;
        objc_setAssociatedObject(root, &kArtKey, art, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (art.superview != root || root.subviews.lastObject != art) [root addSubview:art];
    if (!CGRectEqualToRect(art.frame, root.bounds)) art.frame = root.bounds;

    NSMutableArray<NSNumber *> *rows = [NSMutableArray array];
    for (NSNumber *row in @[@(SGRRowStats), @(SGRRowRecents), @(SGRRowUpdates), @(SGRRowMod), @(SGRRowSettings)]) {
        if (row.integerValue == SGRRowMod || targetOf(root, row.integerValue)) [rows addObject:row];
    }
    NSString *name = nameIn(root) ?: @"";
    NSString *plan = planIn(root);
    UIView *card = profileCard(root);
    UIImage *avatar = card ? SGRTermPicture(card) : nil;
    readLast();
    if (!name.length && sg_lastName.length) {   // nothing of Spotify's is in yet
        name = sg_lastName;
        plan = sg_lastPlan;
        rows = [sg_lastRows mutableCopy];
    } else {
        // The badge comes a moment after the name: until then the last one, if it is the same account.
        if (!plan && [name isEqualToString:sg_lastName]) plan = sg_lastPlan;
        keepLast(name, plan, rows, avatar);
    }
    if (!avatar) avatar = art.avatar ?: sg_lastAvatar;
    UIImage *cover = style == SGRDrawerApple || style == SGRDrawerLucid ? SGRNowPlayingArtwork(NULL, NULL) : nil;
    BOOL changed = ![art.rows isEqualToArray:rows] || ![art.name isEqualToString:name] || (art.plan != plan && ![art.plan isEqualToString:plan])
                || art.avatar != avatar || art.cover != cover;
    if (!changed) return;
    art.rows = rows;
    art.name = name;
    art.plan = plan;
    if (avatar) art.avatar = avatar;
    if (cover) art.cover = cover;
    [art refresh];
    SGTrace(@"drawer", @"%@: \"%@\" (%@), rows %@, avatar %@, cover %@, %.0f ms after the first pass, drawn in %.1f ms",
            @[@"none", @"apple", @"term", @"amp", @"lucid"][style], name, plan, [rows componentsJoinedByString:@","],
            avatar ? NSStringFromCGSize(avatar.size) : @"none", cover ? @"yes" : @"none",
            (began - [objc_getAssociatedObject(root, &kOpenedKey) doubleValue]) * 1000, (CACurrentMediaTime() - began) * 1000);
}
