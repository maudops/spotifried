#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/Kit/SGRCovers.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Search.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Redesigned/Lucid/LucidPages.h"

// The cards as smoked glass over the page's cover rather than Spotify's solid paint (owner's report 2026-11-23: they
// looked off on the new background): the card's colour, toned down, glows from the leading corner and fades out by
// the far one, so the page shows through; a hairline edge holds the shape. The glass takes a faint tint of it.
static const CGFloat kTintAlpha = 0.16;
static const CGFloat kNearAlpha = 0.55, kFarAlpha = 0.10;
static const CGFloat kNearBrightness = 0.80, kFarBrightness = 0.45, kSaturation = 0.85;
static const CGFloat kEdgeAlpha = 0.10;
// Where the title's top leading corner moves to, clear of the larger corner.
static const CGFloat kTitleInset = 12;
static const CGFloat kPressScale = 0.96;

static char kPartsKey, kRoundedKey;

@interface UIView (SGREncoreBox)
- (BOOL)isHighlighted;
@end

@interface SGRSearchCardPlate : UIView
@end

@implementation SGRSearchCardPlate
+ (Class)layerClass {
    return CAGradientLayer.class;
}
@end

@interface SGRSearchCardParts : NSObject
@property (nonatomic) SGRSearchCardPlate *plate;
@property (nonatomic) UIVisualEffectView *glass;
@property (nonatomic) UIColor *color;
@end

@implementation SGRSearchCardParts
@end

static void logOnce(NSString *what) {
    static NSMutableSet<NSString *> *logged;
    if (!logged) logged = [NSMutableSet set];
    if ([logged containsObject:what]) return;
    [logged addObject:what];
    SGLog(@"redesign search: %@", what);
}

static BOOL isCategoryCard(UIView *box) {
    return [box.superview.accessibilityIdentifier isEqualToString:@"Components.UI.CategoryCardBrowse"];
}

// The Box's animationLayer: a shape layer no view owns.
static CAShapeLayer *fillLayerOf(UIView *box) {
    for (CALayer *layer in box.layer.sublayers) {
        if ([layer isKindOfClass:CAShapeLayer.class] && ![layer.delegate isKindOfClass:UIView.class]) return (CAShapeLayer *)layer;
    }
    return nil;
}

// Any other shape layer of the Box's that paints goes too: the glass is the card's only surface.
static void hideFills(UIView *box) {
    for (CALayer *layer in box.layer.sublayers) {
        if (![layer isKindOfClass:CAShapeLayer.class] || [layer.delegate isKindOfClass:UIView.class] || layer.hidden) continue;
        if (((CAShapeLayer *)layer).fillColor) layer.hidden = YES;
    }
}

// The Box's content view: its one subview of its own size that clips.
static UIView *contentOf(UIView *box) {
    for (UIView *sub in box.subviews) {
        if (sub.clipsToBounds && CGSizeEqualToSize(sub.bounds.size, box.bounds.size)) return sub;
    }
    return nil;
}

static void roundCorners(UIView *view, CGFloat radius) {
    CALayer *layer = view.layer;
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
}

static UIColor *toned(UIColor *color, CGFloat brightnessScale, CGFloat alpha) {
    CGFloat hue = 0, saturation = 0, brightness = 0, own = 1;
    if (![color getHue:&hue saturation:&saturation brightness:&brightness alpha:&own]) return [color colorWithAlphaComponent:alpha];
    return [UIColor colorWithHue:hue saturation:saturation * kSaturation brightness:brightness * brightnessScale alpha:alpha];
}

// Apple Music's tile: its own colour at full strength running into the next one on the wheel.
static UIColor *vivid(UIColor *color, BOOL far) {
    CGFloat hue = 0, saturation = 0, brightness = 0;
    if (![color getHue:&hue saturation:&saturation brightness:&brightness alpha:NULL]) return color;
    if (saturation < 0.12) return [UIColor colorWithHue:hue saturation:saturation brightness:far ? 0.32 : 0.6 alpha:1];
    hue = fmod(hue + (far ? 0.93 : 1.0), 1);
    return [UIColor colorWithHue:hue saturation:MIN(1, saturation * 0.6 + 0.4) brightness:far ? MAX(0.45, brightness * 0.7) : MAX(0.78, brightness) alpha:1];
}

static BOOL glassAllowed(void) {
    if (SGRAppleTheme() || SGRCoversModeNow() == SGRCoversNone) return NO;
    if (SGRReduceTransparency()) return NO;
    if (@available(iOS 26.0, *)) return YES;
    return NO;
}

static SGRSearchCardParts *partsIn(UIView *box, UIView *content) {
    SGRSearchCardParts *parts = objc_getAssociatedObject(box, &kPartsKey);
    if (!parts) {
        parts = [SGRSearchCardParts new];
        SGRSearchCardPlate *plate = [SGRSearchCardPlate new];
        plate.userInteractionEnabled = NO;
        plate.accessibilityElementsHidden = YES;
        plate.layer.zPosition = -2;
        CAGradientLayer *gradient = (CAGradientLayer *)plate.layer;
        gradient.startPoint = CGPointMake(0, 0);
        gradient.endPoint = CGPointMake(1, 1);
        parts.plate = plate;
        objc_setAssociatedObject(box, &kPartsKey, parts, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // Behind the cover and the title whatever order Spotify keeps its own views in, by depth.
    if (parts.plate.superview != content) [content insertSubview:parts.plate atIndex:0];
    if (glassAllowed() && !parts.glass) {
        UIVisualEffectView *glass = [UIVisualEffectView new];
        glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        glass.userInteractionEnabled = NO;
        glass.accessibilityElementsHidden = YES;
        glass.layer.zPosition = -1;
        parts.glass = glass;
        parts.color = nil;
    }
    if (parts.glass && parts.glass.superview != content) [content insertSubview:parts.glass aboveSubview:parts.plate];
    if (parts.glass) parts.glass.hidden = !glassAllowed();
    return parts;
}

static void paint(SGRSearchCardParts *parts, UIColor *color) {
    if (parts.color && CGColorEqualToColor(parts.color.CGColor, color.CGColor)) return;
    parts.color = color;
    if (SGRCoversModeNow() == SGRCoversNone) return;   // no pictures, no colour: the name in its outline
    if (SGRAppleTheme()) {
        ((CAGradientLayer *)parts.plate.layer).colors = @[(id)vivid(color, NO).CGColor, (id)vivid(color, YES).CGColor];
        return;
    }
    ((CAGradientLayer *)parts.plate.layer).colors = @[(id)toned(color, kNearBrightness, kNearAlpha).CGColor,
                                                       (id)toned(color, kFarBrightness, kFarAlpha).CGColor];
    if (@available(iOS 26.0, *)) {
        if (parts.glass) {
            UIGlassEffect *effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleClear];
            effect.tintColor = [color colorWithAlphaComponent:kTintAlpha];
            parts.glass.effect = effect;
        }
    }
}

// The title's own position, before the move, is where Spotify's layout put its centre.
static void moveTitleIn(UIView *content, CGFloat radius) {
    // The content lays its title out after the Box's own pass; read before that, the title counted as sitting at 0 and
    // was moved 8 pt too far (tree of 2026-12-10).
    [content layoutIfNeeded];
    CGFloat inset = MAX(kTitleInset, radius * 0.6), height = content.bounds.size.height;
    BOOL pill = height <= 2 * radius + 1;   // round ends: the title sits on the middle line
    for (UIView *sub in content.subviews) {
        if (![NSStringFromClass(sub.class) containsString:@"EncoreLabel"]) continue;
        CGPoint origin = CGPointMake(sub.center.x - sub.bounds.size.width / 2, sub.center.y - sub.bounds.size.height / 2);
        CGFloat down = pill ? (height - sub.bounds.size.height) / 2 - origin.y : MAX(0, inset - origin.y);
        CGAffineTransform moved = CGAffineTransformMakeTranslation(MAX(0, inset - origin.x), down);
        if (!CGAffineTransformEqualToTransform(sub.transform, moved)) sub.transform = moved;
    }
}

// Apple Music's tile: the name at the foot, the cover kAppleCover wide leaning out of the far top corner.
static const CGFloat kAppleCover = 78;
static void layApple(UIView *content) {
    [content layoutIfNeeded];
    CGSize size = content.bounds.size;
    for (UIView *sub in content.subviews) {
        CGSize own = sub.bounds.size;
        CGAffineTransform moved;
        if ([NSStringFromClass(sub.class) containsString:@"EncoreLabel"]) {
            moved = CGAffineTransformMakeTranslation(13 - (sub.center.x - own.width / 2), size.height - 11 - own.height / 2 - sub.center.y);
            sub.layer.zPosition = 1;
        } else if ([sub.accessibilityIdentifier isEqualToString:@"Encore.ImageView"] && own.width > 1) {
            CGPoint to = CGPointMake(size.width + 12 - kAppleCover / 2, kAppleCover / 2 - 6);
            moved = CGAffineTransformMakeTranslation(to.x - sub.center.x, to.y - sub.center.y);
            moved = CGAffineTransformScale(CGAffineTransformRotate(moved, 14 * M_PI / 180), kAppleCover / own.width, kAppleCover / own.width);
        } else continue;
        if (!CGAffineTransformEqualToTransform(sub.transform, moved)) sub.transform = moved;
    }
}

static void roundCover(UIView *content) {
    for (UIView *sub in content.subviews) {
        if (![sub.accessibilityIdentifier isEqualToString:@"Encore.ImageView"]) continue;
        if (SGRCoversModeNow() == SGRCoversNone) { sub.alpha = 0; continue; }
        for (UIView *image in sub.subviews) {
            if (![image isKindOfClass:UIImageView.class]) continue;
            roundCorners(image, SGRRadiusThumb);
            if (!image.layer.masksToBounds) image.layer.masksToBounds = YES;
        }
    }
}

static void style(UIView *box) {
    if (!isCategoryCard(box) || SGRDeckTheme()) return;   // Terminal's and Amp's draw over it
    if (SGRLucidTheme()) {
        SGRLucidSearchCard(box);
        return;
    }
    UIView *content = contentOf(box);
    CAShapeLayer *fill = fillLayerOf(box);
    if (!content || !fill) {
        logOnce([NSString stringWithFormat:@"a category card without its %@, left as Spotify's", content ? @"fill layer" : @"content view"]);
        return;
    }
    // A pressed card's fill is Spotify's pressed shade; the colour is taken while it is not pressed.
    CGColorRef fillColor = fill.fillColor;
    SGRSearchCardParts *parts = partsIn(box, content);
    if (fillColor && CGColorGetAlpha(fillColor) > 0 && ![box isHighlighted]) paint(parts, [UIColor colorWithCGColor:fillColor]);
    if (!parts.color) return;
    hideFills(box);

    // A theme's own corner and border on the card (CategoryCard) are the card's: a second, squarer edge inside them
    // read as a doubled outline.
    CALayer *card = box.superview.layer;
    CGFloat radius = card.cornerRadius > 0 ? card.cornerRadius : SGRRadiusCard, border = card.borderWidth > 0 || SGRAppleTheme() ? 0 : 1;
    if (SGRAppleTheme()) radius = 14;
    if (content.layer.cornerRadius != radius && objc_getAssociatedObject(box, &kRoundedKey)) {
        logOnce([NSString stringWithFormat:@"Spotify set a card's content radius back to %.0f; the Box's corner holds", content.layer.cornerRadius]);
    }
    objc_setAssociatedObject(box, &kRoundedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    roundCorners(box, radius);
    if (!box.layer.masksToBounds) box.layer.masksToBounds = YES;
    roundCorners(content, radius);
    if (content.layer.borderWidth != border) {
        content.layer.borderWidth = border;
        content.layer.borderColor = [UIColor colorWithWhite:1 alpha:kEdgeAlpha].CGColor;
    }
    CGRect bounds = content.bounds;
    if (!CGRectEqualToRect(parts.plate.frame, bounds)) parts.plate.frame = bounds;
    if (parts.glass && !CGRectEqualToRect(parts.glass.frame, bounds)) {
        parts.glass.frame = bounds;
        SGShapeGlass(parts.glass, radius, NO);
    }
    if (SGRAppleTheme()) layApple(content);
    else moveTitleIn(content, radius);
    roundCover(content);
    logOnce(parts.glass ? @"category cards on tinted glass" : @"category cards on their colour, no glass");
}

%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box
- (void)layoutSubviews {
    %orig;
    style((UIView *)self);
}

// A theme styles the card as it enters the window, which can be after the Box's only layout.
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window && isCategoryCard((UIView *)self)) [(UIView *)self setNeedsLayout];
}

- (void)setHighlighted:(BOOL)highlighted {
    UIView *box = (UIView *)self;
    BOOL was = [box isHighlighted];
    %orig;
    if (was == highlighted || !isCategoryCard(box)) return;
    if (SGRTermTheme()) {
        SGRTermSearchPressed(box, highlighted);
        return;
    }
    if (SGRDeckTheme()) {
        SGRDeckSearchPressed(box, highlighted);
        return;
    }
    SGRAnimate(SGRMotionPress, ^{
        box.transform = highlighted ? CGAffineTransformMakeScale(kPressScale, kPressScale) : CGAffineTransformIdentity;
    }, nil);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box"]);
}
