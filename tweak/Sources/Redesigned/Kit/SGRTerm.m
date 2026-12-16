#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Core/SGUIMode.h"
#import "Core/Style/SGStyle.h"
#import "SGRCovers.h"
#import "SGRDeck.h"
#import "SGRTerm.h"
#import "SGRTokens.h"

BOOL SGRTermTheme(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGRedesignedUI() && [SGThemeNow() isEqualToString:@"Terminal"]; });
    return on;
}

SGRTermLook SGRTermLookNow(void) {
    static SGRTermLook look;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ look = (SGRTermLook)MAX(0, MIN(2, SGThemeChoice(@"look", 0))); });
    return look;
}

static uint32_t mixed(uint32_t a, uint32_t b, double share) {
    uint32_t out = 0;
    for (int shift = 16; shift >= 0; shift -= 8) {
        double from = (a >> shift) & 0xFF, to = (b >> shift) & 0xFF;
        out |= (uint32_t)lround(from + (to - from) * share) << shift;
    }
    return out;
}

// The sheet's variables (themes-next/terminal/styles.css), which the page's Look and Phosphor replace.
UIColor *SGRTermColor(SGRTermInk ink) {
    static UIColor *colours[8];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *names = @[@"--paper", @"--raised", @"--ink", @"--ink-dim", @"--ink-faint", @"--hot", @"--ontop", @"--key-bg"];
        uint32_t rgb[8] = {0x020604, 0x07130B, 0x33FF66, 0x1F9A42, 0, 0xFFB000, 0x001A08, 0x33FF66};
        for (int i = 0; i < 8; i++) {
            NSString *hex = [SGStyleVariable(names[(NSUInteger)i], NO) componentsJoinedByString:@""];
            if ([hex hasPrefix:@"#"] && hex.length == 7) rgb[i] = (uint32_t)strtoul(hex.UTF8String + 1, NULL, 16);
            else if (i == SGRTermFaint) rgb[i] = mixed(rgb[SGRTermPaper], rgb[SGRTermBright], 0.27);
        }
        for (int i = 0; i < 8; i++)
            colours[i] = [UIColor colorWithRed:((rgb[i] >> 16) & 0xFF) / 255.0 green:((rgb[i] >> 8) & 0xFF) / 255.0 blue:(rgb[i] & 0xFF) / 255.0 alpha:1];
    });
    return colours[ink];
}

UIColor *SGRTermMeter(CGFloat share) {
    switch (SGRTermLookNow()) {
        case SGRTermTmux: return SGRTermColor(SGRTermBright);
        case SGRTermCommander: return SGRTermColor(share > 0.86 ? SGRTermHot : share > 0.62 ? SGRTermBright : SGRTermKeyInk);
        case SGRTermRiced: return share > 0.86 ? [UIColor colorWithRed:0xFB / 255.0 green:0x49 / 255.0 blue:0x34 / 255.0 alpha:1]
                                               : SGRTermColor(share > 0.62 ? SGRTermHot : SGRTermKeyInk);
    }
}

UIFont *SGRTermFont(CGFloat size, BOOL bold) {
    return [UIFont monospacedSystemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightRegular];
}

CGFloat SGRTermEdge(void) { return SGRTermLookNow() == SGRTermCommander ? 3 : 1; }
CGFloat SGRTermRadius(void) { return SGRTermLookNow() == SGRTermRiced ? 9 : 0; }

NSString *SGRTermFolder(NSString *name) {
    return SGThemeFlag(@"folders", YES) && name.length ? [name stringByAppendingString:@"/"] : name;
}
NSString *SGRTermPath(NSString *name) {
    return SGThemeFlag(@"folders", YES) && name.length ? [@"~/" stringByAppendingString:name] : name;
}

#pragma mark - drawing

static NSAttributedString *lineOf(NSString *text, CGFloat size, BOOL bold, SGRTermInk ink, NSTextAlignment way) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    style.alignment = way;
    return [[NSAttributedString alloc] initWithString:(text ?: @"").lowercaseString
                                           attributes:@{NSFontAttributeName: SGRTermFont(size, bold), NSForegroundColorAttributeName: SGRTermColor(ink), NSParagraphStyleAttributeName: style}];
}

CGFloat SGRTermWidth(NSString *text, CGFloat size, BOOL bold) {
    return ceil([lineOf(text, size, bold, SGRTermBright, NSTextAlignmentLeft) size].width);
}

CGFloat SGRTermWrite(NSString *text, CGRect rect, CGFloat size, BOOL bold, SGRTermInk ink, NSTextAlignment way) {
    if (!text.length || rect.size.width < 4) return 0;
    NSAttributedString *shown = lineOf(text, size, bold, ink, way);
    CGContextRef context = UIGraphicsGetCurrentContext();
    static BOOL glow;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ glow = SGRTermLookNow() == SGRTermTmux && SGThemeFlag(@"glow", YES); });
    CGContextSaveGState(context);
    if (glow && ink != SGRTermOnTop && ink != SGRTermPaper && ink != SGRTermFaint)
        CGContextSetShadowWithColor(context, CGSizeZero, 7, [SGRTermColor(ink == SGRTermHot ? SGRTermHot : SGRTermBright) colorWithAlphaComponent:0.4].CGColor);
    CGFloat tall = ceil(SGRTermFont(size, bold).lineHeight);
    [shown drawWithRect:CGRectMake(rect.origin.x, round(CGRectGetMidY(rect) - tall / 2), rect.size.width, tall)
                options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine context:nil];
    CGContextRestoreGState(context);
    return MIN(rect.size.width, ceil(shown.size.width));
}

void SGRTermFill(CGRect rect, SGRTermInk ink) {
    [SGRTermColor(ink) setFill];
    UIRectFill(rect);
}

static void boxLines(CGRect rect, CGFloat radius) {
    [SGRTermColor(SGRTermDim) setStroke];
    for (int i = 0; i < (SGRTermLookNow() == SGRTermCommander ? 2 : 1); i++) {
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(rect, 0.5 + 2 * i, 0.5 + 2 * i) cornerRadius:radius];
        path.lineWidth = 1;
        [path stroke];
    }
}

void SGRTermBox(CGRect rect) {
    CGFloat radius = MIN(SGRTermRadius(), rect.size.height / 2);
    [SGRTermColor(SGRTermPaper) setFill];
    [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius] fill];
    boxLines(rect, radius);
}

void SGRTermPane(CGRect rect, NSString *mark, NSString *title, NSString *hint) {
    SGRTermBox(rect);
    CGFloat edge = SGRTermEdge(), x = CGRectGetMinX(rect) + edge + 10, y = CGRectGetMinY(rect) + edge - 8, end = CGRectGetMaxX(rect) - edge - 10;
    CGFloat number = mark.length ? SGRTermWidth(mark, 12, YES) + 5 : 0, name = title.length ? SGRTermWidth(title, 12, YES) : 0;
    if (number + name > 0) {
        CGFloat wide = MIN(number + name, MAX(0, end - x - 12));
        SGRTermFill(CGRectMake(x, y, wide + 12, 14), SGRTermPaper);
        SGRTermWrite(mark, CGRectMake(x + 6, y, number, 14), 12, YES, SGRTermHot, NSTextAlignmentLeft);
        SGRTermWrite(title, CGRectMake(x + 6 + number, y, wide - number, 14), 12, YES, SGRTermBright, NSTextAlignmentLeft);
        x += wide + 12 + 14;
    }
    CGFloat said = hint.length ? SGRTermWidth(hint, 12, NO) : 0;
    CGFloat room = end - x - 12;
    if (said <= 0 || room < 24) return;
    said = MIN(said, room);
    SGRTermFill(CGRectMake(end - said - 12, y, said + 12, 14), SGRTermPaper);
    SGRTermWrite(hint, CGRectMake(end - said - 6, y, said, 14), 12, NO, SGRTermDim, NSTextAlignmentLeft);
    if ([hint hasSuffix:@"✓"]) {
        CGFloat tick = SGRTermWidth(@"✓", 12, NO);
        SGRTermFill(CGRectMake(end - 6 - tick, y, tick, 14), SGRTermPaper);
        SGRTermWrite(@"✓", CGRectMake(end - 6 - tick, y, tick, 14), 12, NO, SGRTermHot, NSTextAlignmentLeft);
    }
}

void SGRTermDots(CGFloat x, CGFloat y, CGFloat width) {
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(x, y + 0.5)];
    [path addLineToPoint:CGPointMake(x + width, y + 0.5)];
    const CGFloat dash[] = {1, 1};
    [path setLineDash:dash count:2 phase:0];
    path.lineWidth = 1;
    [SGRTermColor(SGRTermFaint) setStroke];
    [path stroke];
}

NSString *const SGRTermPlay = @"M3 1l12 7-12 7z", *const SGRTermPause = @"M2 1h4v14H2zM10 1h4v14h-4z", *const SGRTermPrevious = @"M1 1h2v14H1zM15 1v14L4 8z",
    *const SGRTermNext = @"M13 1h2v14h-2zM1 1l11 7L1 15z",
    *const SGRTermShuffle = @"M1 3h3l6 8h2V9l4 3-4 3v-2H9L3 5H1zM1 11h2l1.5-2 1.2 1.6L4 13H1zM9 3h3V1l4 3-4 3V5h-2L8.7 6.7 7.5 5.1z",
    *const SGRTermRepeat = @"M4 3h8v2h2V1H4V0L0 2l4 3zM12 13H4v-2H2v4h10v1l4-2-4-3z", *const SGRTermDown = @"M1 4h3l4 5 4-5h3L8 13z",
    *const SGRTermBack = @"M11 1L4 8l7 7 2-2-5-5 5-5z", *const SGRTermPlus = @"M7 1h2v6h6v2H9v6H7V9H1V7h6z",
    *const SGRTermFind = @"O6 6 5M9.5 9.5L14.5 14.5", *const SGRTermGet = @"M7 1h2v7h3l-4 4-4-4h3zM2 13h12v2H2z",
    *const SGRTermMore = @"M1 7h3v3H1zM6.5 7h3v3h-3zM12 7h3v3h-3z", *const SGRTermSettings = @"M1 3h8V1h3v2h3v2h-3v2H9V5H1zM1 11h3V9h3v2h8v2H7v2H4v-2H1z",
    *const SGRTermCheck = @"M1 8l2-2 3 3 7-7 2 2-9 9z";

// SVG's M, L, H, V and Z, with their small letters relative to the last point and their numbers repeated; "O" is the deck's
// circle (Player/PlayerDeck.x), which only the magnifying glass has, and it is stroked.
static UIBezierPath *shape(NSString *path) {
    static NSMutableDictionary<NSString *, UIBezierPath *> *made;
    if (!made) made = [NSMutableDictionary dictionary];
    if (made[path]) return made[path];
    UIBezierPath *p = [UIBezierPath bezierPath];
    NSScanner *scan = [NSScanner scannerWithString:path];
    unichar op = 0;
    CGPoint at = CGPointZero, start = CGPointZero;
    while (!scan.atEnd) {
        unichar c = [path characterAtIndex:scan.scanLocation];
        if (isalpha(c)) {
            op = c;
            scan.scanLocation++;
            if (op == 'z' || op == 'Z') { [p closePath]; at = start; }
            continue;
        }
        double a = 0, b = 0, r = 0;
        if (![scan scanDouble:&a]) break;
        unichar kind = (unichar)toupper(op);
        BOOL relative = op != kind;
        if (kind == 'H') at.x = a + (relative ? at.x : 0);
        else if (kind == 'V') at.y = a + (relative ? at.y : 0);
        else {
            if (![scan scanDouble:&b]) break;
            if (kind == 'O' && [scan scanDouble:&r]) {
                [p moveToPoint:CGPointMake(a + r, b)];
                [p addArcWithCenter:CGPointMake(a, b) radius:r startAngle:0 endAngle:2 * M_PI clockwise:YES];
                continue;
            }
            at = CGPointMake(a + (relative ? at.x : 0), b + (relative ? at.y : 0));
        }
        if (kind == 'M') { [p moveToPoint:at]; start = at; op = relative ? 'l' : 'L'; }
        else [p addLineToPoint:at];
    }
    made[path] = p;
    return p;
}

void SGRTermGlyph(NSString *path, CGRect rect, CGFloat side, SGRTermInk ink) {
    UIBezierPath *p = [shape(path) copy];
    CGFloat scale = side / 16;
    [p applyTransform:CGAffineTransformMakeScale(scale, scale)];
    [p applyTransform:CGAffineTransformMakeTranslation(round(CGRectGetMidX(rect) - side / 2), round(CGRectGetMidY(rect) - side / 2))];
    if ([path hasPrefix:@"O"]) {
        p.lineWidth = 2 * scale;
        [SGRTermColor(ink) setStroke];
        [p stroke];
        return;
    }
    [SGRTermColor(ink) setFill];
    [p fill];
}

void SGRTermDigits(NSString *time, CGPoint at, CGFloat cell) {
    // three cells by five, a bit each, the top row first
    static const uint16_t digits[10] = {075557, 026227, 071747, 071717, 055711, 074717, 074757, 071111, 075757, 075717};
    [SGRTermColor(SGRTermHot) setFill];
    CGFloat x = at.x;
    for (NSUInteger i = 0; i < time.length; i++) {
        unichar c = [time characterAtIndex:i];
        BOOL digit = c >= '0' && c <= '9';
        if (!digit && c != ':') continue;
        for (int row = 0; row < 5; row++) for (int col = 0; col < (digit ? 3 : 1); col++) {
            BOOL lit = digit ? (digits[c - '0'] >> ((4 - row) * 3 + 2 - col)) & 1 : row == 1 || row == 3;
            if (lit) UIRectFill(CGRectMake(x + col * cell, at.y + row * cell, cell - 1.5, cell - 1.5));
        }
        x += (digit ? 4 : 2) * cell;
    }
}

// By the room it is shown in, then by its own size: Spotify's blank profile is a 300x300 picture at 16 pt over the photo's 64x64 at 36.
static UIImage *largest(UIView *view, CGFloat *shown) {
    *shown = 0;
    if (view.hidden) return nil;
    if ([NSStringFromClass(view.class) hasPrefix:@"SGR"]) return nil;
    UIImage *best = nil;
    if ([view isKindOfClass:UIImageView.class]) best = ((UIImageView *)view).image;
    else if ([view.accessibilityIdentifier isEqualToString:@"Encore.ImageView"]) {
        id contents = view.layer.contents;
        if (contents && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID()) best = [UIImage imageWithCGImage:(__bridge CGImageRef)contents];
    }
    if (best) *shown = view.bounds.size.width * view.bounds.size.height;
    for (UIView *sub in view.subviews) {
        CGFloat room = 0;
        UIImage *found = largest(sub, &room);
        if (!found || (best && room < *shown - 1)) continue;
        if (best && room < *shown + 1 && found.size.width * found.size.height <= best.size.width * best.size.height) continue;
        best = found;
        *shown = room;
    }
    return best;
}
UIImage *SGRTermPicture(UIView *view) {
    CGFloat shown;
    return view ? largest(view, &shown) : nil;
}

// As the owner set Cover art; `picture` is already drawn in dots where they are on.
static void cover(UIImage *picture, CGRect rect) {
    SGRCoversMode mode = SGRCoversModeNow();
    if (!picture || mode == SGRCoversNone) return;
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    if (SGRCoversDrawn()) CGContextSetInterpolationQuality(context, kCGInterpolationNone);
    CGFloat radius = mode == SGRCoversVinyl ? rect.size.width / 2 : SGRTermLookNow() == SGRTermRiced ? MIN(5, rect.size.width / 4) : 0;
    if (radius > 0) [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius] addClip];
    [picture drawInRect:rect];
    CGContextRestoreGState(context);
}

#pragma mark - views

@implementation SGRTermCanvas
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.backgroundColor = nil;
    self.contentMode = UIViewContentModeRedraw;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    return self;
}
- (void)drawRect:(CGRect)rect {
    if (self.draw) self.draw(self.bounds.size);
}
@end

@implementation SGRTermArt {
    UIImage *_drawn;
    __weak UIView *_source;
    NSUInteger _turn;
}
- (void)setPicture:(UIImage *)picture {
    if (_picture == picture || (picture.CGImage && _picture.CGImage == picture.CGImage)) return;
    _picture = picture;
    [self make];
}
- (void)setFrame:(CGRect)frame {
    BOOL other = fabs(frame.size.width - self.bounds.size.width) > 0.5;
    [super setFrame:frame];
    if (other) [self make];
}
- (void)make {
    UIImage *picture = _picture;
    CGFloat side = self.bounds.size.width;
    if (!picture || side < 1 || !SGRCoversDrawn()) {
        _drawn = picture;
        [self setNeedsDisplay];
        return;
    }
    static dispatch_queue_t queue;
    if (!queue) queue = dispatch_queue_create("spotifyglass.term.art", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    dispatch_async(queue, ^{
        UIImage *drawn = SGRCoversDrawing(picture, side);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.picture != picture || self.bounds.size.width != side) return;
            self->_drawn = drawn;
            [self setNeedsDisplay];
        });
    });
}
- (void)showPictureOf:(UIView *)source {
    _source = source;
    NSUInteger turn = ++_turn;
    __weak SGRTermArt *weakSelf = self;
    for (NSNumber *wait in @[@0, @0.3, @1, @3, @8]) {
        void (^look)(void) = ^{
            SGRTermArt *me = weakSelf;
            UIView *from = me ? me->_source : nil;
            if (!from || me->_turn != turn) return;
            UIImage *found = SGRTermPicture(from);
            SGTrace(@"termart", @"art %p turn %lu wait %@ source %p found %p cg %p %zux%zu kept %p", me, (unsigned long)turn, wait, from, found, found.CGImage, CGImageGetWidth(found.CGImage), CGImageGetHeight(found.CGImage), me.picture.CGImage);
            if (found) me.picture = found;
        };
        if (wait.doubleValue == 0) look();
        else dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), look);
    }
}
- (void)drawRect:(CGRect)rect {
    cover(_drawn, self.bounds);
}
@end

@implementation SGRTermKey {
    SGRTermArt *_art;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.backgroundColor = nil;
    self.contentMode = UIViewContentModeRedraw;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _glyphSide = 16;
    _light = -1;
    [self addTarget:self action:@selector(sgr_tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)sgr_tapped {
    if (self.onTap) self.onTap();
}
- (BOOL)accessibilityActivate {
    [self sgr_tapped];
    return YES;
}
- (void)setGlyph:(NSString *)glyph {
    if ([_glyph isEqualToString:glyph]) return;
    _glyph = [glyph copy];
    [self setNeedsDisplay];
}
- (void)setName:(NSString *)name {
    if ([_name isEqualToString:name]) return;
    _name = [name copy];
    [self setNeedsDisplay];
}
- (void)showPictureOf:(UIView *)source {
    if (!_art) [self addSubview:_art = [SGRTermArt new]];
    _art.frame = CGRectInset(self.bounds, 3, 3);
    [_art showPictureOf:source];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _art.frame = CGRectInset(self.bounds, 3, 3);
}
- (void)setFilled:(BOOL)filled {
    if (_filled == filled) return;
    _filled = filled;
    [self setNeedsDisplay];
}
- (void)setLight:(NSInteger)light {
    if (_light == light) return;
    _light = light;
    if (light >= 0) self.accessibilityValue = light ? @"On" : @"Off";
    [self setNeedsDisplay];
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [self setNeedsDisplay];
}
- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    self.alpha = enabled ? 1 : 0.4;
}
- (void)drawRect:(CGRect)rect {
    CGRect box = self.bounds;
    // a press turns the key over: an empty one fills, the full one empties
    BOOL full = self.filled != self.highlighted;
    SGRTermInk ink = full ? SGRTermOnTop : SGRTermBright;
    if (full) {
        [SGRTermColor(SGRTermKeyInk) setFill];
        [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:SGRTermRadius()] fill];
    } else SGRTermBox(box);
    if (self.light >= 0) SGRTermFill(CGRectMake(SGRTermEdge() + 5, SGRTermEdge() + 5, 5, 5), full ? SGRTermOnTop : self.light ? SGRTermHot : SGRTermFaint);
    if (_art) return;
    if (self.letter) {
        CGFloat letter = SGRTermWidth(self.letter, 12, NO) + SGRTermWidth(@" ", 12, NO), name = MIN(SGRTermWidth(self.name, 12, NO), box.size.width - letter - 10);
        CGFloat x = round((box.size.width - letter - name) / 2);
        SGRTermWrite(self.letter, CGRectMake(x, 0, letter, box.size.height), 12, NO, full ? SGRTermOnTop : SGRTermHot, NSTextAlignmentLeft);
        SGRTermWrite(self.name, CGRectMake(x + letter, 0, name, box.size.height), 12, NO, ink, NSTextAlignmentLeft);
        return;
    }
    if (self.glyph && self.name.length) {
        CGFloat name = SGRTermWidth(self.name, 13, YES), x = round((box.size.width - self.glyphSide - 8 - name) / 2);
        SGRTermGlyph(self.glyph, CGRectMake(x, 0, self.glyphSide, box.size.height), self.glyphSide, ink);
        SGRTermWrite(self.name, CGRectMake(x + self.glyphSide + 8, 0, name, box.size.height), 13, YES, ink, NSTextAlignmentLeft);
    } else if (self.glyph) SGRTermGlyph(self.glyph, box, self.glyphSide, ink);
}
@end

UIView *SGRTermCursor(void) {
    UIView *cursor = [UIView new];
    cursor.backgroundColor = SGRTermColor(SGRTermHot);
    cursor.userInteractionEnabled = NO;
    if (!SGThemeFlag(@"prompt.blink", YES) || SGRReduceMotion()) return cursor;
    CAKeyframeAnimation *blink = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
    blink.values = @[@1, @0];
    blink.keyTimes = @[@0, @0.5, @1];
    blink.calculationMode = kCAAnimationDiscrete;
    blink.duration = 1.05;
    blink.repeatCount = HUGE_VALF;
    blink.removedOnCompletion = NO;
    [cursor.layer addAnimation:blink forKey:@"blink"];
    return cursor;
}

@implementation SGRTermTop {
    NSString *_title, *_before;
    UIView *_cursor;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    _left = [SGRTermKey new];
    _right = [SGRTermKey new];
    [self addSubview:_left];
    [self addSubview:_right];
    return self;
}
- (void)setTitle:(NSString *)title before:(NSString *)before cursor:(BOOL)cursor {
    if (cursor && !_cursor) [self addSubview:_cursor = SGRTermCursor()];
    _cursor.hidden = !cursor;
    if ([_title isEqualToString:title] && (_before == before || [_before isEqualToString:before])) return;
    _title = [title copy];
    _before = [before copy];
    [self setNeedsDisplay];
    [self setNeedsLayout];
}
// The words in the middle box: where they start, and how wide each part is.
- (CGFloat)measure:(CGFloat *)before title:(CGFloat *)title {
    CGFloat tail = _cursor && !_cursor.hidden ? 14 : 0, room = self.bounds.size.width - 112 - 24 - tail;
    *before = _before.length ? SGRTermWidth([_before stringByAppendingString:@" "], 13, YES) : 0;
    *title = MIN(SGRTermWidth(_title, 13, YES), room - *before);
    return round((self.bounds.size.width - *before - *title - tail) / 2);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, before = 0, title = 0, x = [self measure:&before title:&title];
    _left.frame = CGRectMake(12, 0, H, H);
    _right.frame = CGRectMake(W - 12 - H, 0, H, H);
    _cursor.frame = CGRectMake(x + before + title + 6, round(H / 2) - 8, 8, 15);
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, before = 0, title = 0, x = [self measure:&before title:&title];
    SGRTermBox(CGRectMake(20 + H, 0, W - 40 - 2 * H, H));
    SGRTermWrite(_before, CGRectMake(x, 0, before, H), 13, NO, SGRTermDim, NSTextAlignmentLeft);
    SGRTermWrite(_title, CGRectMake(x + before, 0, title, H), 13, YES, SGRTermBright, NSTextAlignmentLeft);
}
@end
