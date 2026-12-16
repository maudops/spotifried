#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "SGRDeck.h"
#import "SGRDeckDraw.h"
#import "SGRTerm.h"
#import "SGRTokens.h"

UIColor *SGRDeckColor(SGRDeckTone tone) {
    static NSMutableDictionary<NSNumber *, UIColor *> *read;
    if (!read) read = [NSMutableDictionary dictionary];
    UIColor *color = read[@(tone)];
    if (color) return color;
    UIColor *(^hex)(uint32_t) = ^(uint32_t v) { return [UIColor colorWithRed:(v >> 16 & 255) / 255.0 green:(v >> 8 & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1]; };
    switch (tone) {
        case SGRDeckChassis: color = SGStyleLaunchColor(@"PlayerDeck", @"background-color") ?: hex(0x1B1B24); break;
        case SGRDeckPanel: color = SGStyleLaunchColor(@"PlayerDeckWindow", @"background-color") ?: hex(0x2E2E3C); break;
        case SGRDeckButton: color = SGStyleLaunchColor(@"PlayerDeckKey", @"background-color") ?: hex(0x4A4A5E); break;
        case SGRDeckScreen: color = SGStyleLaunchColor(@"PlayerDeckLCD", @"background-color") ?: UIColor.blackColor; break;
        case SGRDeckLime: color = SGRDeckInk(@"SGR.Deck.Text"); break;
        case SGRDeckAmber: color = SGRDeckInk(@"SGR.Deck.Detail"); break;
        case SGRDeckFaint: color = SGRDeckInk(@"SGR.Deck.Dim"); break;
        case SGRDeckWhite: color = hex(0xE4E4EE); break;
        case SGRDeckGrey: color = hex(0x8A8AA4); break;
        // Home's playing row (HomeDeck.x)
        case SGRDeckBlue: color = hex(0x0000A8); break;
        case SGRDeckGold: color = SGStyleLaunchColor(@"HeaderBar", @"border-color") ?: hex(0xB8A86A); break;
    }
    read[@(tone)] = color;
    return color;
}

void SGRDeckFill(CGRect rect, SGRDeckTone tone) {
    [SGRDeckColor(tone) setFill];
    UIRectFillUsingBlendMode(rect, kCGBlendModeNormal);
}

void SGRDeckBevel(CGRect r, BOOL sunken) {
    CGFloat b = 2, x = r.origin.x, y = r.origin.y, w = r.size.width, h = r.size.height;
    UIBezierPath *first = [UIBezierPath bezierPath], *second = [UIBezierPath bezierPath];
    [first moveToPoint:CGPointMake(x, y)];
    for (NSValue *p in @[@(CGPointMake(x + w, y)), @(CGPointMake(x + w - b, y + b)), @(CGPointMake(x + b, y + b)), @(CGPointMake(x + b, y + h - b)), @(CGPointMake(x, y + h))]) [first addLineToPoint:p.CGPointValue];
    [second moveToPoint:CGPointMake(x + w, y + h)];
    for (NSValue *p in @[@(CGPointMake(x, y + h)), @(CGPointMake(x + b, y + h - b)), @(CGPointMake(x + w - b, y + h - b)), @(CGPointMake(x + w - b, y + b)), @(CGPointMake(x + w, y))]) [second addLineToPoint:p.CGPointValue];
    UIColor *light = [UIColor colorWithWhite:1 alpha:0.3], *shade = [UIColor colorWithWhite:0 alpha:0.6];
    [(sunken ? shade : light) setFill];
    [first fill];
    [(sunken ? light : shade) setFill];
    [second fill];
}

void SGRDeckWindow(CGRect rect) {
    SGRDeckFill(rect, SGRDeckPanel);
    SGRDeckBevel(rect, NO);
}

void SGRDeckLCD(CGRect rect) {
    SGRDeckFill(rect, SGRDeckScreen);
    SGRDeckBevel(rect, YES);
}

void SGRDeckKeyFace(CGRect rect, BOOL down) {
    SGRDeckFill(rect, down ? SGRDeckPanel : SGRDeckButton);
    SGRDeckBevel(rect, down);
}

void SGRDeckLight(CGPoint corner, BOOL lit) {
    UIColor *lime = SGRDeckColor(SGRDeckLime);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    if (lit) CGContextSetShadowWithColor(context, CGSizeZero, 3, lime.CGColor);
    [(lit ? lime : [lime colorWithAlphaComponent:0.16]) setFill];
    UIRectFillUsingBlendMode(CGRectMake(corner.x, corner.y, 6, 6), kCGBlendModeNormal);
    CGContextRestoreGState(context);
}

static NSDictionary *attributes(CGFloat size, CGFloat kern, UIColor *color, NSTextAlignment way) {
    static NSMutableDictionary<NSNumber *, UIFont *> *fonts;
    if (!fonts) fonts = [NSMutableDictionary dictionary];
    UIFont *font = fonts[@(size)];
    if (!font) {
        UIFont *fallback = [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium];
        font = fonts[@(size)] = [SGStyleLaunchFont(@"PlayerDeckText", fallback) fontWithSize:size];
    }
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    style.alignment = way;
    return @{NSFontAttributeName: font, NSKernAttributeName: @(kern), NSParagraphStyleAttributeName: style, NSForegroundColorAttributeName: color ?: UIColor.whiteColor};
}

static NSString *cased(NSString *text) {
    return SGStyleLaunchTransform(@"PlayerDeckText", text ?: @"");
}

CGFloat SGRDeckWidth(NSString *text, CGFloat size, CGFloat kern) {
    return [cased(text) sizeWithAttributes:attributes(size, kern, nil, NSTextAlignmentLeft)].width;
}

CGFloat SGRDeckWrite(NSString *text, CGRect rect, CGFloat size, CGFloat kern, SGRDeckTone tone, NSTextAlignment way) {
    if (!text.length || rect.size.width < 1) return 0;
    NSDictionary *a = attributes(size, kern, SGRDeckColor(tone), way);
    NSString *words = cased(text);
    CGSize fits = [words sizeWithAttributes:a];
    CGFloat high = ceil(fits.height);
    [words drawWithRect:CGRectMake(rect.origin.x, round(CGRectGetMidY(rect) - high / 2), rect.size.width, high)
                options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine attributes:a context:nil];
    return MIN(fits.width, rect.size.width);
}

static NSDictionary *wrapping(CGFloat size, CGFloat kern, SGRDeckTone tone) {
    NSMutableDictionary *a = [attributes(size, kern, SGRDeckColor(tone), NSTextAlignmentLeft) mutableCopy];
    NSMutableParagraphStyle *style = [a[NSParagraphStyleAttributeName] mutableCopy];
    style.lineBreakMode = NSLineBreakByWordWrapping;
    style.lineSpacing = round(size * 0.3);
    a[NSParagraphStyleAttributeName] = style;
    return a;
}

CGFloat SGRDeckWrapHeight(NSString *text, CGFloat width, CGFloat size, CGFloat kern) {
    if (!text.length || width < 1) return 0;
    return ceil([cased(text) boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:wrapping(size, kern, SGRDeckLime) context:nil].size.height);
}

void SGRDeckWrapWrite(NSString *text, CGRect rect, CGFloat size, CGFloat kern, SGRDeckTone tone) {
    if (!text.length) return;
    [cased(text) drawWithRect:rect options:NSStringDrawingUsesLineFragmentOrigin attributes:wrapping(size, kern, tone) context:nil];
}

void SGRDeckCaption(CGRect rect, NSString *name) {
    CGFloat size = 11, kern = 3, wide = MIN(SGRDeckWidth(name, size, kern), rect.size.width - 40);
    CGFloat x = round(CGRectGetMidX(rect) - wide / 2), middle = round(CGRectGetMidY(rect));
    SGRDeckWrite(name, CGRectMake(x, rect.origin.y, wide + kern, rect.size.height), size, kern, SGRDeckWhite, NSTextAlignmentLeft);
    CGFloat run = x - 10 - (rect.origin.x + 8);
    if (run < 4) return;
    for (int side = 0; side < 2; side++) {
        CGFloat from = side ? x + wide + 10 : rect.origin.x + 8;
        SGRDeckFill(CGRectMake(from, middle - 4, run, 2), SGRDeckGold);
        SGRDeckFill(CGRectMake(from, middle + 2, run, 2), SGRDeckGold);
    }
}

void SGRDeckDrawGlyph(NSString *path, CGRect rect, CGFloat side, CGFloat stroke, SGRDeckTone tone) {
    static NSMutableDictionary<NSString *, UIImage *> *made;
    if (!made) made = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%@|%.1f|%.1f|%ld", path, side, stroke, (long)tone];
    UIImage *image = made[key];
    if (!image) {
        UIImage *mask = SGRDeckGlyph(path, side, stroke);
        image = made[key] = [mask imageWithTintColor:SGRDeckColor(tone) renderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    [image drawAtPoint:CGPointMake(round(CGRectGetMidX(rect) - side / 2), round(CGRectGetMidY(rect) - side / 2))];
}

void SGRDeckRedraw(UIView *view, BOOL fade) {
    if (!fade || !view.window || SGRReduceMotion()) {
        [view setNeedsDisplay];
        return;
    }
    [UIView transitionWithView:view duration:0.2
                       options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                    animations:^{
                        [view setNeedsDisplay];
                        [view.layer displayIfNeeded];
                    }
                    completion:nil];
}

void SGRSquareSheet(UIViewController *controller, UIView *from) {
    UIViewController *outer = controller;
    while (outer.parentViewController) outer = outer.parentViewController;
    NSMutableArray<NSString *> *found = SGTraceOn(@"sheet") ? [NSMutableArray array] : nil;
    UIPresentationController *presentation = outer.presentationController;
    if ([presentation isKindOfClass:UISheetPresentationController.class]) {
        UISheetPresentationController *sheet = (UISheetPresentationController *)presentation;
        if (sheet.preferredCornerRadius != 0) sheet.preferredCornerRadius = 0;
    } else if ([presentation respondsToSelector:@selector(setPreferredCornerRadius:)]) {
        [(id)presentation setPreferredCornerRadius:0];
    }
    [found addObject:[NSString stringWithFormat:@"presentation %@", NSStringFromClass(presentation.class)]];
    // views up to the container, and the layers between them (a sheet's corners can sit on a layer that backs no view)
    for (UIView *view = from; view && ![view isKindOfClass:UIWindow.class]; view = view.superview) {
        NSString *name = NSStringFromClass(view.class);
        if ([name isEqualToString:@"UITransitionView"]) break;
        // iOS 26 rounds a sheet with its views' corner configuration, which no cornerRadius shows (the Queue and the song
        // menu stayed round on the Mac after this walk, 2026-12-15)
        if (@available(iOS 26.0, *)) {
            if ([view respondsToSelector:@selector(effectiveRadiusForCorner:)] && [view effectiveRadiusForCorner:UIRectCornerTopLeft] > 0) {
                [found addObject:[NSString stringWithFormat:@"%@ corner configuration %.1f", name, [view effectiveRadiusForCorner:UIRectCornerTopLeft]]];
                view.cornerConfiguration = [UICornerConfiguration configurationWithRadius:[UICornerRadius fixedRadius:0]];
            }
            SGRHoldSquare(view);
        }
        for (CALayer *layer = view.layer; layer && layer != view.superview.layer; layer = layer.superlayer) {
            if (layer.cornerRadius > 0) {
                [found addObject:[NSString stringWithFormat:@"%@ r=%.1f", name, layer.cornerRadius]];
                layer.cornerRadius = 0;
            }
            if (layer.mask) {
                [found addObject:[NSString stringWithFormat:@"%@ mask %@ %@", name, NSStringFromClass(layer.mask.class), NSStringFromCGRect(layer.mask.frame)]];
                if (CGRectEqualToRect(layer.mask.frame, layer.bounds) || [layer.mask isKindOfClass:CAShapeLayer.class]) layer.mask = nil;
            }
        }
        for (UIView *sibling in view.superview.subviews) {
            if (sibling != view && sibling.layer.cornerRadius > 0 && CGRectEqualToRect(sibling.frame, view.frame)) {
                [found addObject:[NSString stringWithFormat:@"beside %@: %@ r=%.1f", name, NSStringFromClass(sibling.class), sibling.layer.cornerRadius]];
                sibling.layer.cornerRadius = 0;
            }
        }
    }
    if (found.count > 1) SGTrace(@"sheet", @"%@ squared: %@", NSStringFromClass(controller.class), [found componentsJoinedByString:@"; "]);
}

#pragma mark - the plate

// A key at the plate's end: the profile's picture or a glyph.
@implementation SGRDeckPlateKey
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _art = [SGRTermArt new];
    _art.userInteractionEnabled = NO;
    _art.hidden = YES;
    [self addSubview:_art];
    [self addTarget:self action:@selector(sgr_tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)sgr_tapped { if (self.onTap) self.onTap(); }
- (BOOL)accessibilityActivate { [self sgr_tapped]; return YES; }
- (void)setHighlighted:(BOOL)highlighted {
    BOOL was = self.highlighted;
    [super setHighlighted:highlighted];
    if (was != highlighted) SGRDeckRedraw(self, !highlighted);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _art.frame = CGRectInset(self.bounds, 4, 4);
}
- (void)drawRect:(CGRect)rect {
    SGRDeckKeyFace(self.bounds, self.highlighted);
    if (_art.hidden && _glyph) SGRDeckDrawGlyph(_glyph, self.bounds, 22, 0, SGRDeckWhite);
}
@end

@implementation SGRDeckPlate {
    SGRTermCanvas *_middle;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _left = [SGRDeckPlateKey new];
    _right = [SGRDeckPlateKey new];
    _middle = [SGRTermCanvas new];
    __weak SGRDeckPlate *weakSelf = self;
    _middle.draw = ^(CGSize size) {
        CGRect box = CGRectMake(0, 0, size.width, size.height);
        SGRDeckFill(box, SGRDeckPanel);
        SGRDeckBevel(box, YES);
        NSString *title = weakSelf.title;
        CGFloat wide = MIN(SGRDeckWidth(title, 17, 6), size.width - 60), x = round((size.width - wide) / 2), middle = round(size.height / 2);
        SGRDeckWrite(title, CGRectMake(x, 0, wide + 6, size.height), 17, 6, SGRDeckAmber, NSTextAlignmentLeft);
        CGFloat run = x - 26;
        if (run < 4) return;
        for (int side = 0; side < 2; side++) {
            CGFloat from = side ? x + wide + 10 : 16;
            SGRDeckFill(CGRectMake(from, middle - 4, run, 2), SGRDeckGold);
            SGRDeckFill(CGRectMake(from, middle + 2, run, 2), SGRDeckGold);
        }
    };
    _middle.isAccessibilityElement = YES;
    _middle.accessibilityTraits = UIAccessibilityTraitHeader;
    for (UIView *part in @[_middle, _left, _right]) [self addSubview:part];
    return self;
}
- (void)setTitle:(NSString *)title {
    if ([_title isEqualToString:title]) return;
    _title = [title copy];
    _middle.accessibilityLabel = title;
    [_middle setNeedsDisplay];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _left.frame = CGRectMake(8, 0, H, H);
    _right.frame = CGRectMake(W - 8 - H, 0, H, H);
    _middle.frame = CGRectMake(8 + H + 6, 0, MAX(0, W - 2 * (8 + H + 6)), H);
}
@end

UIView *SGRDeckPlateMake(NSString *title, NSString *rightGlyph, NSString *rightLabel, void (^left)(void), void (^right)(void)) {
    SGRDeckPlate *plate = [SGRDeckPlate new];
    plate.title = title;
    plate.left.accessibilityLabel = @"Your profile and settings";
    plate.left.onTap = left;
    plate.right.glyph = rightGlyph;
    plate.right.accessibilityLabel = rightLabel;
    plate.right.onTap = right;
    return plate;
}

void SGRDeckPlateFace(UIView *plate, UIView *face) {
    SGRDeckPlateKey *key = ((SGRDeckPlate *)plate).left;
    key.hidden = !face;
    key.art.hidden = !face;
    if (face) [key.art showPictureOf:face];
}
