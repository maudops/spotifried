#import "Redesigned/Lucid/SGRLucid.h"
#import <objc/runtime.h>
#import "Core/Style/SGStyle.h"
#import "Core/SGCore.h"
#import "SGRAccent.h"
#import "Settings/SGPageStyle.h"
#import "SGRPalette.h"
#import "SGRBridges.h"
#import "SGRTheme.h"

NSNotificationName const SGRAccentDidChangeNotification = @"SGRAccentDidChangeNotification";

static const uint32_t kGreens[] = {0x1ED760, 0x1DB954};

static NSInteger sg_accent = -1;   // 0xRRGGBB once chosen, read at launch

// The redesign's own green until another is picked; Spotify's is a pick of its own, stored as -1.
static const NSInteger kDefaultAccent = 0x37F200;

static NSInteger chosen(void) {
    // a stylesheet's @palette { green: ... } is the accent (Spotify's green is what it swaps), over the stored one
    NSNumber *sheet = SGStylePalette()[@"green"];
    if (sheet) return sheet.integerValue;
    // then the stored accent, then user.css's @palette green (phase 6)
    NSNumber *user = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyAccent] ? nil : SGStyleUserPalette()[@"green"];
    if (user) return user.integerValue;
    NSInteger rgb = SGInt(SGRKeyAccent, kDefaultAccent);
    return rgb >= 0 && rgb <= 0xFFFFFF ? rgb : -1;
}

static void unpack(uint32_t rgb, CGFloat *r, CGFloat *g, CGFloat *b) {
    *r = ((rgb >> 16) & 0xFF) / 255.0;
    *g = ((rgb >> 8) & 0xFF) / 255.0;
    *b = (rgb & 0xFF) / 255.0;
}

#pragma mark - following the song

static UIColor *sg_songAccent;   // the playing cover's, nil before one is read or for a grey cover
static BOOL sg_swapping;          // the swap hooks are on (set at launch)
#define kLastSongAccent @"spotifyglass.redesign.accent.lastSong"

BOOL SGRAccentFollowsSong(void) {
    return SGFlag(SGRKeyAccentFollowsSong, NO);
}

// What Spotify's green becomes: the song's colour while the accent follows it, as the tab bar's (SGRTokens) already
// was. It stayed the launch-time pick before, so a theme following the song (Lucid) showed a blue tab bar beside lime
// ticks and Repeat (the sweep of 2026-12-04: #37F200, the default, under a blue cover).
static NSInteger chosen(void);

// The accents before this one, since launch. Spotify makes many colours and icons once and keeps them, so after the
// accent changes it goes on handing out the old one: the now playing bar's device name and icon stayed pink beside an
// orange tab bar (owner's screenshot, 2026-12-10). Whatever still comes in one of these is painted in the present one,
// as it is set (the hooks below) and across what is on screen as the accent changes (repaint).
enum { kPastMax = 64 };
static NSInteger sg_past[kPastMax];
static NSUInteger sg_pastCount, sg_generation;

// ponytail: the oldest accent is forgotten after 64; what still wears it then keeps it until Spotify makes it again.
static void remember(NSInteger rgb) {
    if (rgb < 0) return;
    // A white or grey accent is the colour of half of Spotify's text: nothing tells what wore it as the accent.
    NSInteger high = MAX(rgb >> 16, MAX((rgb >> 8) & 0xFF, rgb & 0xFF)), low = MIN(rgb >> 16, MIN((rgb >> 8) & 0xFF, rgb & 0xFF));
    if (high - low < 64) return;
    for (NSUInteger i = 0; i < MIN(sg_pastCount, kPastMax); i++) if (sg_past[i] == rgb) return;
    sg_past[sg_pastCount % kPastMax] = rgb;
    sg_pastCount++;
}

static void refreshSwap(void) {
    if (!sg_swapping) return;
    NSInteger before = sg_accent;
    CGFloat r, g, b;
    if (SGRAccentFollowsSong() && [sg_songAccent getRed:&r green:&g blue:&b alpha:NULL]) {
        sg_accent = (lround(r * 255) << 16) | (lround(g * 255) << 8) | lround(b * 255);
        SGSetInt(kLastSongAccent, sg_accent);   // the next launch starts from it, before a cover is read
    } else {
        sg_accent = chosen();
    }
    if (sg_accent == before) return;
    remember(before);
    sg_generation++;
}

static void repaintWindows(void);
static NSUInteger repaint(UIView *root);
void SGRAccentChanged(void) {
    NSUInteger before = sg_generation;
    refreshSwap();
    [NSNotificationCenter.defaultCenter postNotificationName:SGRAccentDidChangeNotification object:nil];
    if (sg_generation != before) repaintWindows();
}

// The cover's main colour bright and clear enough to read on the redesign's black, its hue kept, as the player's Follow
// the cover makes it (Player/PlayerCoverAccent.x). A grey cover has no hue to give: nil, the custom colour stands.
static UIColor *readableAccent(UIColor *cover) {
    CGFloat h, s, v, a;
    if (![cover getHue:&h saturation:&s brightness:&v alpha:&a] || s < 0.15) return nil;
    return [UIColor colorWithHue:h saturation:MIN(0.85, MAX(0.45, s)) brightness:MAX(0.9, v) alpha:1];
}

static void readSongAccent(void) {
    if (!SGRAccentFollowsSong()) return;
    UIImage *artwork = SGRNowPlayingArtwork(NULL, NULL);
    if (!artwork) return;
    SGRPaletteRequest request = {0};
    request.flow = YES;
    [SGRPalette paletteForImage:artwork request:request completion:^(SGRPalette *palette) {
        // The last of the flow colours is the cover's main colour overall (SGRPalette.m, flowColorsOf).
        UIColor *accent = readableAccent(palette.flowColors.lastObject);
        // A grey cover left the last song's colour on the ticks (Mac, 0.102.76: green under a black cover); Lucid's are white.
        if (!accent && SGRLucidTheme()) accent = [UIColor colorWithRed:0.95 green:0.95 blue:0.96 alpha:1];
        if (accent == sg_songAccent || [accent isEqual:sg_songAccent]) return;
        sg_songAccent = accent;
        SGRAccentChanged();
    }];
}

void SGRSetAccentFollowsSong(BOOL follows) {
    SGSetEnabled(SGRKeyAccentFollowsSong, follows);
    sg_songAccent = nil;
    SGRAccentChanged();
    readSongAccent();
}

static UIColor *customAccent(void) {
    NSInteger rgb = chosen();
    if (rgb < 0) return nil;
    CGFloat r, g, b;
    unpack((uint32_t)rgb, &r, &g, &b);
    return [UIColor colorWithRed:r green:g blue:b alpha:1];
}

UIColor *SGRAccentColor(void) {
    if (SGRAccentFollowsSong() && sg_songAccent) return sg_songAccent;
    return customAccent();
}

NSString *SGRAccentLabel(void) {
    NSInteger rgb = chosen();
    if (SGRAccentFollowsSong()) return @"Follows the song";
    return rgb < 0 ? @"Spotify green" : [NSString stringWithFormat:@"#%06lX", (long)rgb];
}

#pragma mark - picker

@interface SGRAccentPicker : NSObject <UIColorPickerViewControllerDelegate>
@end

@implementation SGRAccentPicker

- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [picker.selectedColor getRed:&r green:&g blue:&b alpha:&a];
    uint32_t rgb = ((uint32_t)lround(MIN(1, MAX(0, r)) * 255) << 16)
                 | ((uint32_t)lround(MIN(1, MAX(0, g)) * 255) << 8)
                 | (uint32_t)lround(MIN(1, MAX(0, b)) * 255);
    SGSetInt(SGRKeyAccent, rgb);
    SGRAccentChanged();
}

@end

void SGRPickAccent(void) {
    static SGRAccentPicker *delegate;
    if (!delegate) delegate = [SGRAccentPicker new];
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.supportsAlpha = NO;
    picker.selectedColor = customAccent() ?: [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1];
    picker.delegate = delegate;
    [SGTopController() presentViewController:picker animated:YES completion:nil];
}

// Spotify's greens become the accent; the rest of its palette, the theme's colours (SGRTheme.m).
static BOOL swap(CGFloat *r, CGFloat *g, CGFloat *b) {
    for (size_t i = 0; sg_accent >= 0 && i < sizeof(kGreens) / sizeof(kGreens[0]); i++) {
        CGFloat gr, gg, gb;
        unpack(kGreens[i], &gr, &gg, &gb);
        if (fabs(*r - gr) > 0.01 || fabs(*g - gg) > 0.01 || fabs(*b - gb) > 0.01) continue;
        CGFloat ar, ag, ab;
        unpack((uint32_t)sg_accent, &ar, &ag, &ab);
        CGFloat factor = MAX(gr, MAX(gg, gb)) / (0xD7 / 255.0);
        *r = MIN(1, ar * factor);
        *g = MIN(1, ag * factor);
        *b = MIN(1, ab * factor);
        return YES;
    }
    return SGRThemeSwapRGB(r, g, b);
}

// One of the accents before this one, in either of the greens' two strengths, becomes the present one.
static BOOL renew(CGFloat *r, CGFloat *g, CGFloat *b, CGFloat near) {
    static const CGFloat kStrengths[] = {1, (CGFloat)0xB9 / 0xD7};
    if (sg_accent < 0) return NO;
    CGFloat ar, ag, ab;
    unpack((uint32_t)sg_accent, &ar, &ag, &ab);
    for (NSUInteger i = 0; i < MIN(sg_pastCount, kPastMax); i++) {
        if (sg_past[i] == sg_accent) continue;
        CGFloat pr, pg, pb;
        unpack((uint32_t)sg_past[i], &pr, &pg, &pb);
        for (size_t k = 0; k < 2; k++) {
            CGFloat f = kStrengths[k];
            if (fabs(*r - pr * f) > near || fabs(*g - pg * f) > near || fabs(*b - pb * f) > near) continue;
            *r = ar * f;
            *g = ag * f;
            *b = ab * f;
            return YES;
        }
    }
    return NO;
}

// On what is already painted: Spotify's colours in it have been swapped once, and a theme's colour can be another's source.
static BOOL renewOnly(CGFloat *r, CGFloat *g, CGFloat *b) {
    return renew(r, g, b, 0.01);
}

static BOOL swapOrRenew(CGFloat *r, CGFloat *g, CGFloat *b) {
    return swap(r, g, b) || renew(r, g, b, 0.01);
}

static UIColor *sg_ink;   // the light theme's ink (phase 9), nil otherwise
static BOOL nearWhite(CGFloat r, CGFloat g, CGFloat b);

%hook UIColor
- (UIColor *)initWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    if (sg_ink && nearWhite(r, g, b)) [sg_ink getRed:&r green:&g blue:&b alpha:NULL];
    else swap(&r, &g, &b);
    return %orig(r, g, b, a);
}
+ (UIColor *)colorWithRed:(CGFloat)r green:(CGFloat)g blue:(CGFloat)b alpha:(CGFloat)a {
    if (sg_ink && nearWhite(r, g, b)) [sg_ink getRed:&r green:&g blue:&b alpha:NULL];
    else swap(&r, &g, &b);
    return %orig(r, g, b, a);
}
%end

typedef BOOL (*SGRSwap)(CGFloat *r, CGFloat *g, CGFloat *b);

static CGColorRef copyBy(SGRSwap change, CGColorRef color) {
    if (!color || CFGetTypeID(color) != CGColorGetTypeID() || CGColorGetNumberOfComponents(color) != 4) return NULL;
    const CGFloat *c = CGColorGetComponents(color);
    CGFloat r = c[0], g = c[1], b = c[2];
    if (!change(&r, &g, &b)) return NULL;
    CGFloat out[] = {r, g, b, c[3]};
    return CGColorCreate(CGColorGetColorSpace(color), out);
}

static CGColorRef swappedCopy(CGColorRef color) {
    return copyBy(swapOrRenew, color);
}

static id swappedValue(id value) {
    CGColorRef swapped = swappedCopy((__bridge CGColorRef)value);
    if (!swapped) return value;
    id boxed = (__bridge_transfer id)swapped;
    return boxed;
}

%hook CAShapeLayer
- (void)setFillColor:(CGColorRef)color {
    CGColorRef swapped = swappedCopy(color);
    CGColorRef used = swapped ?: color;
    %orig(used);
    if (swapped) CGColorRelease(swapped);
}
- (void)setStrokeColor:(CGColorRef)color {
    CGColorRef swapped = swappedCopy(color);
    CGColorRef used = swapped ?: color;
    %orig(used);
    if (swapped) CGColorRelease(swapped);
}
%end

%hook CALayer
- (void)setBackgroundColor:(CGColorRef)color {
    CGColorRef swapped = swappedCopy(color);
    CGColorRef used = swapped ?: color;
    %orig(used);
    if (swapped) CGColorRelease(swapped);
}
%end

%hook CABasicAnimation
- (void)setFromValue:(id)value {
    id used = swappedValue(value);
    %orig(used);
}
- (void)setToValue:(id)value {
    id used = swappedValue(value);
    %orig(used);
}
%end

%hook CAKeyframeAnimation
- (void)setValues:(NSArray *)values {
    NSMutableArray *mapped = nil;
    for (NSUInteger i = 0; i < values.count; i++) {
        id swapped = swappedValue(values[i]);
        if (swapped == values[i] && !mapped) continue;
        if (!mapped) mapped = [values mutableCopy];
        mapped[i] = swapped;
    }
    NSArray *used = mapped ?: values;
    %orig(used);
}
%end

// The theme's text colours (SGRTheme.m): Spotify's Encore labels take theirs on the label, the secondary grey
// among them, not through the initialisers above (trees of 2026-11-26: #B3B3B3 stayed under a theme that swapped it).
static UIColor *textColorBy(SGRSwap change, UIColor *color, UITraitCollection *traits) {
    if (!color) return nil;
    UIColor *resolved = traits ? [color resolvedColorWithTraitCollection:traits] : color;
    CGFloat r, g, b, a;
    if (![resolved getRed:&r green:&g blue:&b alpha:&a] || !change(&r, &g, &b)) return nil;
    return [UIColor colorWithRed:r green:g blue:b alpha:a];
}

static UIColor *swappedTextColor(UIColor *color, UITraitCollection *traits) {
    return textColorBy(swapOrRenew, color, traits);
}

static NSAttributedString *textBy(SGRSwap change, NSAttributedString *text, UITraitCollection *traits) {
    if (!text.length) return nil;
    __block NSMutableAttributedString *copy = nil;
    [text enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0, text.length) options:0
                  usingBlock:^(id value, NSRange range, BOOL *stop) {
        UIColor *swapped = [value isKindOfClass:UIColor.class] ? textColorBy(change, value, traits) : nil;
        if (!swapped) return;
        if (!copy) copy = [text mutableCopy];
        [copy addAttribute:NSForegroundColorAttributeName value:swapped range:range];
    }];
    return copy;
}

static NSAttributedString *swappedText(NSAttributedString *text, UITraitCollection *traits) {
    return textBy(swapOrRenew, text, traits);
}

%group SGRThemeText
// A view's own colour as well as its layer's (CALayer, above): Spotify's #1F1F1F surfaces are set on the view, which
// keeps answering the colour it was given.
%hook UIView
- (void)setBackgroundColor:(UIColor *)color {
    UIColor *swapped = swappedTextColor(color, nil);
    %orig(swapped ?: color);
}
%end
%hook UILabel
- (void)setTextColor:(UIColor *)color {
    UIColor *swapped = swappedTextColor(color, self.traitCollection);
    %orig(swapped ?: color);
}
- (void)setAttributedText:(NSAttributedString *)text {
    NSAttributedString *swapped = swappedText(text, self.traitCollection);
    %orig(swapped ?: text);
}
%end
%end

#pragma mark - what was painted in an accent before this one

// An icon drawn in an old accent, drawn in this one; nil for every other picture. Icons are small and one colour
// throughout, which is read once at 16 by 16 and kept on the image.
static UIImage *renewedIcon(UIImage *image) {
    if (!image.CGImage || !sg_pastCount || image.size.width > 40 || image.size.height > 40) return nil;
    if (image.renderingMode == UIImageRenderingModeAlwaysTemplate) return nil;
    static char kInkKey;
    id known = objc_getAssociatedObject(image, &kInkKey);
    if (!known) {
        enum { kSide = 16 };
        uint8_t px[kSide * kSide * 4] = {0};
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef context = CGBitmapContextCreate(px, kSide, kSide, 8, kSide * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        known = NSNull.null;
        if (context) {
            CGContextDrawImage(context, CGRectMake(0, 0, kSide, kSide), image.CGImage);
            double low[3] = {1, 1, 1}, high[3] = {0, 0, 0}, sum[3] = {0, 0, 0};
            NSUInteger n = 0;
            for (int i = 0; i < kSide * kSide; i++) {
                double alpha = px[i * 4 + 3];
                if (alpha < 128) continue;
                n++;
                for (int c = 0; c < 3; c++) {
                    double v = px[i * 4 + c] / alpha;
                    low[c] = MIN(low[c], v), high[c] = MAX(high[c], v), sum[c] += v;
                }
            }
            CGContextRelease(context);
            if (n >= 4 && high[0] - low[0] < 0.06 && high[1] - low[1] < 0.06 && high[2] - low[2] < 0.06)
                known = @[@(sum[0] / n), @(sum[1] / n), @(sum[2] / n)];
        }
        objc_setAssociatedObject(image, &kInkKey, known, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (known == NSNull.null) return nil;
    CGFloat r = [known[0] doubleValue], g = [known[1] doubleValue], b = [known[2] doubleValue];
    if (!renew(&r, &g, &b, 0.02)) return nil;
    return [image imageWithTintColor:[UIColor colorWithRed:r green:g blue:b alpha:1] renderingMode:UIImageRenderingModeAlwaysOriginal];
}

static UIColor *renewedColor(UIColor *color) {
    return sg_pastCount ? textColorBy(renewOnly, color, nil) : nil;
}

%group SGRAccentRenewed
%hook UIImageView
- (void)setImage:(UIImage *)image {
    UIImage *renewed = renewedIcon(image);
    %orig(renewed ?: image);
}
%end
%hook UIButton
- (void)setImage:(UIImage *)image forState:(UIControlState)state {
    UIImage *renewed = renewedIcon(image);
    %orig(renewed ?: image, state);
}
%end
%hook UIView
- (void)setTintColor:(UIColor *)color {
    UIColor *renewed = renewedColor(color);
    %orig(renewed ?: color);
}
%end
// A page that was out of the windows as the accent changed (another tab's), as it comes back.
%hook UIViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    static char kGenerationKey;
    if (!sg_generation) return;
    if ([objc_getAssociatedObject(self, &kGenerationKey) unsignedIntegerValue] == sg_generation) return;
    objc_setAssociatedObject(self, &kGenerationKey, @(sg_generation), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (self.viewIfLoaded) repaint(self.view);
}
%end
%end

static NSUInteger repaintLayers(CALayer *layer) {
    NSUInteger painted = 0;
    CGColorRef color = copyBy(renewOnly, layer.backgroundColor);
    if (color) { layer.backgroundColor = color; CGColorRelease(color); painted++; }
    if ([layer isKindOfClass:CAShapeLayer.class]) {
        CAShapeLayer *shape = (CAShapeLayer *)layer;
        if ((color = copyBy(renewOnly, shape.fillColor))) { shape.fillColor = color; CGColorRelease(color); painted++; }
        if ((color = copyBy(renewOnly, shape.strokeColor))) { shape.strokeColor = color; CGColorRelease(color); painted++; }
        // Lottie colours its shapes (the saved tick) with keyframes, which show over the layer's own value.
        for (NSString *key in shape.animationKeys) {
            CAKeyframeAnimation *keyframes = (CAKeyframeAnimation *)[shape animationForKey:key];
            if (![keyframes isKindOfClass:CAKeyframeAnimation.class]) continue;
            if (![keyframes.keyPath isEqualToString:@"fillColor"] && ![keyframes.keyPath isEqualToString:@"strokeColor"]) continue;
            BOOL stale = NO;
            NSMutableArray *values = [NSMutableArray arrayWithCapacity:keyframes.values.count];
            for (id value in keyframes.values) {
                id renewed = (__bridge_transfer id)copyBy(renewOnly, (__bridge CGColorRef)value);
                stale |= renewed != nil;
                [values addObject:renewed ?: value];
            }
            if (!stale) continue;
            CAKeyframeAnimation *made = [keyframes copy];
            made.values = values;
            [shape addAnimation:made forKey:key];
            painted++;
        }
    }
    for (CALayer *sub in layer.sublayers.copy) painted += repaintLayers(sub);
    return painted;
}

static NSUInteger repaint(UIView *root) {
    __block NSUInteger painted = 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    SGForEachView(root, ^(UIView *view) {
        UIColor *tint = renewedColor(view.tintColor);
        if (tint) { view.tintColor = tint; painted++; }
        if ([view isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)view;
            NSAttributedString *text = textBy(renewOnly, label.attributedText, label.traitCollection);
            __block BOOL mixed = NO;
            [text enumerateAttribute:NSForegroundColorAttributeName inRange:NSMakeRange(0, text.length) options:0
                          usingBlock:^(id value, NSRange range, BOOL *stop) { mixed |= range.length < text.length; }];
            UIColor *color = mixed ? nil : textColorBy(renewOnly, label.textColor, label.traitCollection);
            if (mixed) label.attributedText = text;
            else if (color) label.textColor = color;
            if (mixed || color) painted++;
        } else if ([view isKindOfClass:UIButton.class]) {
            UIButton *button = (UIButton *)view;
            for (NSNumber *state in @[@(UIControlStateNormal), @(UIControlStateSelected), @(UIControlStateHighlighted), @(UIControlStateDisabled)]) {
                UIImage *icon = renewedIcon([button imageForState:state.unsignedIntegerValue]);
                if (icon) { [button setImage:icon forState:state.unsignedIntegerValue]; painted++; }
            }
        } else if ([view isKindOfClass:UIImageView.class]) {
            UIImage *icon = renewedIcon(((UIImageView *)view).image);
            if (icon) { ((UIImageView *)view).image = icon; painted++; }
        }
    });
    painted += repaintLayers(root.layer);
    [CATransaction commit];
    return painted;
}

static void repaintWindows(void) {
    CFTimeInterval began = CACurrentMediaTime();
    NSUInteger painted = 0;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) painted += repaint(window);
    }
    SGTrace(@"accent", @"now #%06lX, %lu before it: %lu painted again in %.0f ms", (long)MAX(0, sg_accent), (unsigned long)sg_pastCount,
            (unsigned long)painted, (CACurrentMediaTime() - began) * 1000);
}

// (No initWithWhite:alpha: hook: re-initialising self from a Logos hook over-released it under ARC and crashed at
// launch, 0.93.0.)
// A light theme (phase 9): the palette's `text` role is the ink Spotify's white text becomes. Spotify's text is white
// from +whiteColor, colorWithWhite:alpha: and near-white RGB, all made here; layers keep their colours (a white
// background is rare and stays). The status bar turns dark with `look: light` (theme.json).
static BOOL nearWhite(CGFloat r, CGFloat g, CGFloat b) {
    return r >= 0.94 && g >= 0.94 && b >= 0.94;
}

%group SGRLightText
%hook UIColor
+ (UIColor *)whiteColor {
    return sg_ink;
}
+ (UIColor *)colorWithWhite:(CGFloat)white alpha:(CGFloat)alpha {
    if (white >= 0.94) return [sg_ink colorWithAlphaComponent:alpha];
    return %orig;
}
%end
%end

%group SGRLightStatusBar
%hook UIViewController
- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleDarkContent;
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (SGRThemeSwapsAnything() || chosen() >= 0) %init(SGRThemeText);
    NSNumber *ink = SGStylePalette()[@"text"];
    if (ink) {
        uint32_t v = ink.unsignedIntValue;
        sg_ink = [[UIColor alloc] initWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
        %init(SGRLightText);
    }
    if ([SGStyleLook() isEqualToString:@"light"]) %init(SGRLightStatusBar);
    [NSNotificationCenter.defaultCenter addObserverForName:SGRNowPlayingArtworkDidChangeNotification object:nil
                                                      queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        readSongAccent();
    }];
    dispatch_async(dispatch_get_main_queue(), ^{ readSongAccent(); });
    sg_accent = chosen();
    if (sg_accent >= 0 || SGRThemeSwapsAnything()) {
        %init(_ungrouped);
        sg_swapping = sg_accent >= 0;
        NSInteger last = SGInt(kLastSongAccent, -1);
        if (sg_swapping && SGRAccentFollowsSong() && last >= 0 && last <= 0xFFFFFF) sg_accent = last;
        if (sg_swapping) {
            // What is painted before the first cover is read takes the custom colour (SGRAccentColor).
            remember(chosen());
            %init(SGRAccentRenewed);
        }
    }
}
