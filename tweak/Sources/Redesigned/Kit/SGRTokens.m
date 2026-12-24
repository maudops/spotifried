#import "Core/SGSmooth.h"
#import <CoreText/SFNTLayoutTypes.h>
#import <math.h>
#import "Core/SGCore.h"
#import "SGRTokens.h"
#import "SGRAccent.h"
#import "SGRTheme.h"
#import "SGRLayout.h"
#import "SGRApple.h"

const CGFloat SGRSideMargin = 16;
const CGFloat SGRGrid = 8;
CGFloat SGRRadiusArtwork = 12;
CGFloat SGRRadiusCard = 16;
CGFloat SGRRadiusCover = 8;
CGFloat SGRRadiusThumb = 6;
const CGFloat SGRGlassCircleSize = 44;
const CGFloat SGRActionHeight = 48;
const CGFloat SGRActionSpacing = 12;
const CGFloat SGRGlassSpacing = 16;
CGFloat SGRRadiusPill = 12;
const CGFloat SGRPillHeight = 42;
CGFloat SGRRadiusTile = 14;
CGFloat SGRRadiusLargeCard = 26;
const CGFloat SGRAmbientDim = 0.6;
const NSTimeInterval SGRCrossfade = 0.35;

// Glass and shape, as of launch (SGRKeyShape..., SGRKeyGlass...). The defaults are the look as it shipped.
static CGFloat sg_glassOpacity = 0.05, sg_hairline = 0.07, sg_glassBlur = 0;
static NSInteger sg_glassTint = SGRGlassTintWhite;

// A layout spring settles in about this long without overshooting; a press gives a little back.
static const NSTimeInterval kLayoutDuration = 0.45, kPressDuration = 0.32;
static const CGFloat kPressDamping = 0.62;
// A tap bringing something back answers a touch slower and with a little bounce; something leaving goes quickly.
static const NSTimeInterval kRespondDuration = 0.4, kExitDuration = 0.26;
static const CGFloat kRespondDamping = 0.78, kExitDamping = 1;

UIColor *SGRPrimary(void) {
    return UIColor.whiteColor;
}

UIColor *SGRSecondary(void) {
    return [UIColor colorWithWhite:1 alpha:SGRIncreaseContrast() ? 0.80 : 0.65];
}

UIColor *SGRTertiary(void) {
    return [UIColor colorWithWhite:1 alpha:SGRIncreaseContrast() ? 0.60 : 0.40];
}

// Read per call: the accent is stored as it is picked, and the colour row reads it the same way.
UIColor *SGRAccent(void) {
    return SGRAccentColor() ?: [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1];
}

NSInteger SGRAccentRGB(void) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![SGRAccent() getRed:&r green:&g blue:&b alpha:&a]) return -1;
    return ((NSInteger)lround(r * 255) << 16) | ((NSInteger)lround(g * 255) << 8) | (NSInteger)lround(b * 255);
}

NSString *const SGRPlainCheckIdentifier = @"sg.plaincheck";

UIColor *SGRNeutralField(void) {
    return [UIColor colorWithRed:0x12 / 255.0 green:0x12 / 255.0 blue:0x12 / 255.0 alpha:1];
}

// Opaque, as iOS draws its own buttons under Reduce Transparency: white at 16 % was still see-through, a grey ⋯ beside
// the system's near-black back button that all but vanished over a light artist photo (sweep, 2026-12-04: #DDDDDD
// against #19191A).
UIColor *SGRSolidGlassFill(void) {
    return [UIColor colorWithRed:0x1C / 255.0 green:0x1C / 255.0 blue:0x1E / 255.0 alpha:1];
}

UIColor *SGRHairline(void) {
    CGFloat strength = sg_hairline / 0.07;
    return [UIColor colorWithWhite:1 alpha:MIN(1, (SGRIncreaseContrast() ? 0.20 : 0.12) * strength)];
}

// A theme's background, once it is not the default black, else the near-black of the ambient look.
UIColor *SGRAmbientBase(void) {
    return SGRThemeLaunchColor(SGRThemeBackground) ?: [UIColor colorWithRed:5 / 255.0 green:7 / 255.0 blue:6 / 255.0 alpha:1];
}

__attribute__((constructor)) static void loadShape(void) {
    CGFloat radius = MAX(0, MIN(32, SGInt(SGRKeyShapeRadius, 16)));
    if (radius != 16) {
        CGFloat scale = radius / 16;
        SGRRadiusArtwork *= scale;
        SGRRadiusCard *= scale;
        SGRRadiusCover *= scale;
        SGRRadiusThumb *= scale;
        SGRRadiusPill *= scale;
        SGRRadiusTile *= scale;
        SGRRadiusLargeCard *= scale;
    }
    // The layout theme's card shape (SGRLayout.h) over the radius: square corners, or round covers and tiles (a
    // layer's radius stops at half its shorter side) with cards twice as round.
    NSInteger shape = SGInt(SGRKeyLayoutShape, 0);
    if (shape == SGRShapeSquare) {
        SGRRadiusArtwork = SGRRadiusCard = SGRRadiusCover = SGRRadiusThumb = SGRRadiusPill = SGRRadiusTile = SGRRadiusLargeCard = 0;
    } else if (shape == SGRShapeCircle) {
        SGRRadiusCover = SGRRadiusThumb = SGRRadiusTile = SGRRadiusPill = 999;
        SGRRadiusCard *= 2;
        SGRRadiusLargeCard *= 2;
    }
    if (SGRAppleTheme()) SGRRadiusCover = 10;
    sg_glassOpacity = MAX(0, MIN(40, SGInt(SGRKeyGlassOpacity, 5))) / 100.0;
    sg_hairline = MAX(0, MIN(30, SGInt(SGRKeyGlassHairline, 7))) / 100.0;
    sg_glassBlur = MAX(0, MIN(100, SGInt(SGRKeyGlassBlur, 0))) / 100.0;
    sg_glassTint = SGInt(SGRKeyGlassTint, SGRGlassTintWhite);
}

CGFloat SGRGlassBlurAmount(void) { return sg_glassBlur; }

UIColor *SGRGlassFill(void) {
    switch (sg_glassTint) {
        case SGRGlassTintAccent: return [SGRAccent() colorWithAlphaComponent:sg_glassOpacity];
        case SGRGlassTintBlack: return [UIColor colorWithWhite:0 alpha:MIN(1, sg_glassOpacity * 4)];
        default: return [UIColor colorWithWhite:1 alpha:sg_glassOpacity];
    }
}
UIColor *SGRGlassBorder(void) { return [UIColor colorWithWhite:1 alpha:sg_hairline]; }
UIColor *SGRGlassSeparator(void) { return [UIColor colorWithWhite:1 alpha:sg_hairline]; }
UIColor *SGRMint(void) { return [UIColor colorWithRed:184 / 255.0 green:232 / 255.0 blue:204 / 255.0 alpha:1]; }
UIColor *SGRMintInk(void) { return [UIColor colorWithRed:16 / 255.0 green:39 / 255.0 blue:27 / 255.0 alpha:1]; }

UIColor *SGRElevated(UIColor *field) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![field getRed:&r green:&g blue:&b alpha:&a]) return [UIColor colorWithWhite:1 alpha:0.08];
    // 12% towards white keeps a card on a black field clear of the greys SGRAmoled.x turns black.
    CGFloat lift = 0.12;
    return [UIColor colorWithRed:r + (1 - r) * lift green:g + (1 - g) * lift blue:b + (1 - b) * lift alpha:1];
}

UIFont *SGRFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest) {
    UIContentSizeCategory current = UIApplication.sharedApplication.preferredContentSizeCategory;
    if (largest && UIContentSizeCategoryCompareToCategory(current, largest) == NSOrderedDescending) current = largest;
    UITraitCollection *traits = [UITraitCollection traitCollectionWithPreferredContentSizeCategory:current];
    CGFloat size = [UIFont preferredFontForTextStyle:style compatibleWithTraitCollection:traits].pointSize;
    return [UIFont systemFontOfSize:size weight:weight];
}

UIFont *SGRMonospacedDigitsFont(UIFont *font) {
    if (!font) return nil;
    NSArray *features = @[@{UIFontFeatureTypeIdentifierKey: @(kNumberSpacingType), UIFontFeatureSelectorIdentifierKey: @(kMonospacedNumbersSelector)}];
    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorByAddingAttributes:@{UIFontDescriptorFeatureSettingsAttribute: features}];
    return [UIFont fontWithDescriptor:descriptor size:font.pointSize];
}

BOOL SGRReduceMotion(void) {
    return UIAccessibilityIsReduceMotionEnabled();
}

BOOL SGRReduceTransparency(void) {
    return UIAccessibilityIsReduceTransparencyEnabled();
}

BOOL SGRIncreaseContrast(void) {
    return UIAccessibilityDarkerSystemColorsEnabled();
}

void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished)) {
    if (!animations) return;
    if (motion != SGRMotionFade && SGRReduceMotion()) {
        [UIView performWithoutAnimation:animations];
        if (completion) completion(YES);
        return;
    }
    SGSmooth(motion == SGRMotionFade ? SGRCrossfade : 0.5, @"a spring of the kit's");
    UIViewAnimationOptions options = UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState;
    switch (motion) {
        case SGRMotionLayout:
            [UIView animateWithDuration:kLayoutDuration delay:0 usingSpringWithDamping:1 initialSpringVelocity:0 options:options animations:animations completion:completion];
            break;
        case SGRMotionPress:
            [UIView animateWithDuration:kPressDuration delay:0 usingSpringWithDamping:kPressDamping initialSpringVelocity:0 options:options animations:animations completion:completion];
            break;
        case SGRMotionFade:
            [UIView animateWithDuration:SGRCrossfade delay:0 options:options | UIViewAnimationOptionCurveEaseInOut animations:animations completion:completion];
            break;
        case SGRMotionRespond:
            [UIView animateWithDuration:kRespondDuration delay:0 usingSpringWithDamping:kRespondDamping initialSpringVelocity:0 options:options animations:animations completion:completion];
            break;
        case SGRMotionExit:
            [UIView animateWithDuration:kExitDuration delay:0 usingSpringWithDamping:kExitDamping initialSpringVelocity:0 options:options animations:animations completion:completion];
            break;
    }
}

void SGRAnimateLayout(UIView *host, void (^animations)(void), void (^completion)(BOOL finished)) {
    void (^move)(void) = ^{
        if (animations) animations();
        [host layoutIfNeeded];
    };
    if (SGRReduceMotion()) {
        [UIView performWithoutAnimation:move];
        if (completion) completion(YES);
        return;
    }
    SGSmooth(kLayoutDuration, @"a layout of the kit's");
    UIViewAnimationOptions options = UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
        | UIViewAnimationOptionLayoutSubviews;
    [UIView animateWithDuration:kLayoutDuration delay:0 usingSpringWithDamping:1 initialSpringVelocity:0 options:options animations:move completion:completion];
}
