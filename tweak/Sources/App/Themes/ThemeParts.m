// A theme's colours, type and controls, drawn by hand (Themes.h).
#import <CoreText/CoreText.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Themes.h"

#pragma mark - colours and type

UIColor *SGTColour(uint32_t rgb, CGFloat alpha) {
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    const CGFloat parts[4] = {((rgb >> 16) & 0xFF) / 255.0, ((rgb >> 8) & 0xFF) / 255.0, (rgb & 0xFF) / 255.0, alpha};
    CGColorRef cg = CGColorCreate(space, parts);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return color;
}

// Words on a face filled with white: near-black, but under a light theme white is its ink (Kit/SGRAccent.x), so they are white.
UIColor *SGTOnWhite(void) {
    return SGPagesLight() ? SGTColour(0xFFFFFF, 1) : [UIColor colorWithWhite:0.07 alpha:1];
}

uint32_t SGTHex(NSString *hex) {
    return hex.length == 7 ? (uint32_t)strtoul(hex.UTF8String + 1, NULL, 16) : 0;
}

// What a colour choice sets, so a theme's page and its miniature wear it.
static NSDictionary<NSString *, id> *chosen(SGTTheme *theme, NSString *name) {
    for (SGTGroup *group in theme.groups) for (SGTOption *option in group.options)
        if ([option.name isEqualToString:name]) return option.sets[(NSUInteger)SGTValue(theme, option)];
    return nil;
}

SGTColours SGTColoursOf(SGTTheme *theme) {
    switch (theme.look) {
        case SGTLookAmp: {
            NSDictionary *metal = chosen(theme, @"metal"), *display = chosen(theme, @"display");
            return (SGTColours){SGTHex(metal[@"--chassis"]), SGTHex(metal[@"--panel"]), SGTHex(metal[@"--button"]), SGTHex(display[@"--lcd-text"]), 0xF7A21B, SGTHex(display[@"--lcd-dim"])};
        }
        case SGTLookTerminal: {
            NSDictionary *look = chosen(theme, @"look");   // Commander and Riced bring their own colours, tmux the phosphor
            if (look[@"--paper"])
                return (SGTColours){SGTHex(look[@"--paper"]), SGTHex(look[@"--paper"]), SGTHex(look[@"--raised"]), SGTHex(look[@"--ink"]), SGTHex(look[@"--hot"]), SGTHex(look[@"--ink-dim"])};
            NSDictionary *screen = chosen(theme, @"phosphor");
            return (SGTColours){0x000000, 0x000000, 0x0A1F0F, SGTHex(screen[@"--phosphor"]), SGTHex(screen[@"--cursor"]), SGTHex(screen[@"--phosphor-dim"])};
        }
        case SGTLookApple: return (SGTColours){0x000000, 0x1C1C1E, 0x39393D, 0xFFFFFF, SGTHex(SGTAccent(theme)) ?: 0xFA2D48, 0x98989F};
        case SGTLookLucid: return (SGTColours){0x0B0D11, 0x1C1F25, 0x2C3038, 0xFFFFFF, 0xFFFFFF, 0xC2C6CE};
        case SGTLookSpotify: return (SGTColours){0x121212, 0x1F1F1F, 0x2A2A2A, 0xFFFFFF, SGTHex(SGTAccent(theme)), 0xB3B3B3};
        case SGTLookPod: if (SGPagesLight()) return (SGTColours){0xFFFFFF, 0xEEF1F4, 0xD9D9D9, 0x000000, SGTChoice(theme, @"look") == 1 ? 0xC8102E : 0x1A6FD1, 0x6B6B6B};
            return (SGTColours){0x1C1C1E, 0x2C2C2E, 0x3A3A3C, 0xFFFFFF, SGTChoice(theme, @"look") == 1 ? 0xC8102E : 0x1A6FD1, 0x98989F};
    }
}

// Silkscreen comes in Amp '97's package, so its page has it when another theme is on.
static NSString *pixelFont(void) {
    static NSString *name;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSData *data = SGThemeFile(@"Amp '97", @"assets/Silkscreen-Regular.ttf");
        CGDataProviderRef provider = data ? CGDataProviderCreateWithCFData((__bridge CFDataRef)data) : NULL;
        CGFontRef font = provider ? CGFontCreateWithDataProvider(provider) : NULL;
        if (font) {
            name = CFBridgingRelease(CGFontCopyPostScriptName(font));
            if (![UIFont fontWithName:name size:12]) CTFontManagerRegisterGraphicsFont(font, NULL);
            CGFontRelease(font);
        }
        if (provider) CGDataProviderRelease(provider);
    });
    return name;
}

UIFont *SGTFont(SGTLook look, CGFloat size, UIFontWeight weight) {
    if (look == SGTLookAmp) return (pixelFont() ? [UIFont fontWithName:pixelFont() size:size] : nil) ?: [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium];
    if (look == SGTLookTerminal) return [UIFont monospacedSystemFontOfSize:size weight:weight];
    UIFont *font = [UIFont systemFontOfSize:size weight:weight];
    if (look != SGTLookLucid) return font;
    UIFontDescriptor *round = [font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    return round ? [UIFont fontWithDescriptor:round size:size] : font;
}

#pragma mark - drawing

void SGTDraw(NSString *text, CGRect rect, UIFont *font, UIColor *color, NSTextAlignment alignment) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = alignment;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    CGFloat height = ceil(font.lineHeight);
    [text drawInRect:CGRectMake(rect.origin.x, rect.origin.y + round((rect.size.height - height) / 2), rect.size.width, height)
      withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: style}];
}

void SGTFill(CGRect rect, UIColor *color) {
    [color setFill];
    UIRectFillUsingBlendMode(rect, kCGBlendModeNormal);
}

void SGTRoundFill(CGRect rect, CGFloat radius, UIColor *color) {
    [color setFill];
    [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius] fill];
}

// The style engine's bevel (SGStyle.m, SGBevelView): 2 pt of light from the top left, shade from the bottom right.
void SGTBevel(CGRect r, BOOL sunken) {
    CGFloat x = CGRectGetMinX(r), y = CGRectGetMinY(r), X = CGRectGetMaxX(r), Y = CGRectGetMaxY(r), b = 2;
    CGPoint sides[2][6] = {{{x, y}, {X, y}, {X - b, y + b}, {x + b, y + b}, {x + b, Y - b}, {x, Y}},
                           {{X, Y}, {x, Y}, {x + b, Y - b}, {X - b, Y - b}, {X - b, y + b}, {X, y}}};
    for (int side = 0; side < 2; side++) {
        UIBezierPath *path = [UIBezierPath bezierPath];
        [path moveToPoint:sides[side][0]];
        for (int i = 1; i < 6; i++) [path addLineToPoint:sides[side][i]];
        [((side == 0) != sunken ? [UIColor colorWithWhite:1 alpha:0.3] : [UIColor colorWithWhite:0 alpha:0.6]) setFill];
        [path fill];
    }
}

void SGTDisplay(CGRect rect) {
    SGTFill(rect, UIColor.blackColor);
    SGTBevel(rect, YES);
}

#pragma mark - keys

@implementation SGTKey {
    SGTFace _face;
    SGTTheme *_theme;
    NSString *_text;
}

- (instancetype)initWithFace:(SGTFace)face theme:(SGTTheme *)theme text:(NSString *)text {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _face = face;
    _theme = theme;
    _text = text;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = text;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

- (void)tapped {
    if (self.onTap) self.onTap();
}

- (BOOL)accessibilityActivate {
    [self tapped];
    return YES;
}

// 44 pt tall to the finger, however small it is drawn.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    return CGRectContainsPoint(CGRectInset(self.bounds, -2, MIN(0, (self.bounds.size.height - 44) / 2)), point);
}

- (void)setOn:(BOOL)on {
    _on = on;
    if (_face == SGTFaceToggle) self.accessibilityValue = on ? @"On" : @"Off";
    else self.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
    [self setNeedsDisplay];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [self setNeedsDisplay];
}

- (UIFont *)font {
    if (_theme.look == SGTLookAmp) return SGTFont(SGTLookAmp, 11, 0);
    if (_theme.look == SGTLookTerminal) return SGTFont(SGTLookTerminal, 15, UIFontWeightRegular);
    return SGTFont(_theme.look, 14, UIFontWeightSemibold);
}

- (NSString *)shown {
    return _theme.look == SGTLookAmp ? _text.localizedUppercaseString : _theme.look == SGTLookTerminal ? _text.localizedLowercaseString : _text;
}

- (CGSize)wanted {
    BOOL terminal = _theme.look == SGTLookTerminal;
    if (_face == SGTFaceSwatch) return terminal ? CGSizeMake(28, 24) : CGSizeMake(30, 30);
    if (_face == SGTFaceToggle) return terminal ? CGSizeMake(32, 24) : CGSizeMake(64, 28);
    CGFloat text = ceil([[self shown] sizeWithAttributes:@{NSFontAttributeName: [self font]}].width);
    return CGSizeMake(text + (terminal ? 12 : _theme.look == SGTLookAmp ? 18 : 26), terminal ? 24 : _theme.look == SGTLookLucid ? 36 : 32);
}

- (void)drawRect:(CGRect)dirty {
    CGRect r = self.bounds;
    if (_face == SGTFaceSwatch) {
        [self drawSwatch:r];
        return;
    }
    if (_face == SGTFaceFilled || _face == SGTFacePlain) {   // the gallery's and the root's, the same whatever the theme
        BOOL filled = _face == SGTFaceFilled;
        SGTRoundFill(r, r.size.height / 2, [UIColor colorWithWhite:filled && self.highlighted ? 0.8 : 1 alpha:filled ? 1 : self.highlighted ? 0.2 : 0.12]);
        SGTDraw(_text, r, [UIFont systemFontOfSize:14 weight:UIFontWeightBold], [filled ? SGTOnWhite() : UIColor.whiteColor colorWithAlphaComponent:self.enabled ? 1 : 0.6], NSTextAlignmentCenter);
        return;
    }
    if (_theme.look == SGTLookTerminal) [self drawTerminal:r];
    else if (_theme.look == SGTLookAmp) [self drawAmp:r];
    else {   // Apple Music, Lucid and Spotify: capsules, the chosen one white
        SGTRoundFill(r, r.size.height / 2, [UIColor colorWithWhite:1 alpha:_on ? 1 : self.highlighted ? 0.2 : 0.11]);
        SGTDraw([self shown], r, [self font], _on ? SGTOnWhite() : UIColor.whiteColor, NSTextAlignmentCenter);
    }
}

- (void)drawTerminal:(CGRect)r {
    SGTColours c = SGTColoursOf(_theme);
    if (_face == SGTFaceToggle) {
        SGTDraw(_on ? @"[x]" : @"[ ]", r, [self font], SGTColour(c.ink, 1), NSTextAlignmentRight);
        return;
    }
    if (_on) SGTFill(r, SGTColour(c.ink, 1));
    SGTDraw([self shown], r, [self font], _on ? UIColor.blackColor : SGTColour(c.dim, 1), NSTextAlignmentCenter);
}

- (void)drawAmp:(CGRect)r {
    SGTColours c = SGTColoursOf(_theme);
    if (_face == SGTFaceToggle) {
        SGTDisplay(r);
        SGTDraw(_on ? @"ON" : @"OFF", CGRectMake(_on ? 4 : 31, 0, 29, r.size.height), [self font], _on ? SGTColour(c.ink, 1) : [UIColor colorWithWhite:0.55 alpha:1], NSTextAlignmentCenter);
        CGRect knob = CGRectMake(_on ? r.size.width - 29 : 3, 3, 26, r.size.height - 6);
        SGTFill(knob, SGTColour(c.key, 1));
        SGTBevel(knob, NO);
        return;
    }
    if (_on) SGTDisplay(r);
    else {
        SGTFill(r, SGTColour(self.highlighted ? c.panel : c.key, 1));
        SGTBevel(r, self.highlighted);
    }
    SGTDraw([self shown], r, [self font], _on ? SGTColour(c.accent, 1) : UIColor.whiteColor, NSTextAlignmentCenter);
}

- (void)drawSwatch:(CGRect)r {
    CGRect face = CGRectInset(r, 4, 4), edge = CGRectInset(r, 1, 1);
    BOOL square = _theme.look == SGTLookAmp || _theme.look == SGTLookTerminal;
    if ([_text isEqualToString:@"song"]) {   // the song's own colour: every colour at once
        CGPoint middle = CGPointMake(CGRectGetMidX(face), CGRectGetMidY(face));
        for (int i = 0; i < 24; i++) {
            UIBezierPath *slice = [UIBezierPath bezierPath];
            [slice moveToPoint:middle];
            [slice addArcWithCenter:middle radius:face.size.width / 2 startAngle:i * M_PI / 12 endAngle:(i + 1.1) * M_PI / 12 clockwise:YES];
            [[UIColor colorWithHue:i / 24.0 saturation:0.75 brightness:1 alpha:1] setFill];
            [slice fill];
        }
    } else {
        SGTRoundFill(face, square ? 0 : face.size.height / 2, SGTColour(SGTHex(_text), 1));
        if (_theme.look == SGTLookAmp) SGTBevel(face, NO);
    }
    if (!_on) return;
    UIBezierPath *ring = square ? [UIBezierPath bezierPathWithRect:edge] : [UIBezierPath bezierPathWithOvalInRect:edge];
    ring.lineWidth = 2;
    [UIColor.whiteColor setStroke];
    [ring stroke];
}

@end
