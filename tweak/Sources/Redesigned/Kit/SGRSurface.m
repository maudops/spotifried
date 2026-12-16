#import <objc/runtime.h>
#import "SGRSurface.h"
#import "SGRTokens.h"

static char kSeparatorKey, kBlurKey;

// Glass blur (SGRTokens.h): a backdrop layer at the back of the surface blurring what lies behind it, by the radius
// set. A UIVisualEffectView there drew nothing inside Spotify's cells (device framebuffer, 0.75.0), so it is Core
// Animation's own backdrop with the gaussian filter the lyrics' blur uses (SGRKaraokeView.m). Nothing is added while
// it is 0, the default, or where the class is missing.
@interface CAFilter : NSObject
+ (instancetype)filterWithType:(NSString *)type;
@end

static void keepBlur(CALayer *layer, CGFloat radius) {
    CGFloat amount = SGRGlassBlurAmount();
    Class backdropClass = NSClassFromString(@"CABackdropLayer");
    Class filterClass = NSClassFromString(@"CAFilter");
    if (amount <= 0 || !backdropClass || !filterClass) return;
    CALayer *backdrop = objc_getAssociatedObject(layer, &kBlurKey);
    if (!backdrop) {
        backdrop = [backdropClass layer];
        CAFilter *blur = [filterClass filterWithType:@"gaussianBlur"];
        [blur setValue:@(amount * 30) forKey:@"inputRadius"];
        [blur setValue:@YES forKey:@"inputNormalizeEdges"];
        backdrop.filters = @[blur];
        [backdrop setValue:@0.5 forKey:@"scale"];
        backdrop.masksToBounds = YES;
        backdrop.actions = @{@"bounds": NSNull.null, @"position": NSNull.null, @"cornerRadius": NSNull.null};
        objc_setAssociatedObject(layer, &kBlurKey, backdrop, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (backdrop.superlayer != layer) [layer insertSublayer:backdrop atIndex:0];
    if (!CGRectEqualToRect(backdrop.frame, layer.bounds)) backdrop.frame = layer.bounds;
    CGFloat half = MIN(layer.bounds.size.width, layer.bounds.size.height) / 2;
    if (half > 0) radius = MIN(radius, half);
    if (backdrop.cornerRadius != radius) backdrop.cornerRadius = radius;
    backdrop.cornerCurve = kCACornerCurveContinuous;
}

static void setColor(CALayer *layer, UIColor *color) {
    CGColorRef cg = color.CGColor;
    if (!layer.backgroundColor || !CGColorEqualToColor(layer.backgroundColor, cg)) layer.backgroundColor = cg;
}

static void setCorners(CALayer *layer, CGFloat radius) {
    // A round shape (the Circle layout, a radius of 999) stops at half the shorter side: a continuous corner past it
    // drew no plate at all (0.76.0, Home's pills).
    CGFloat half = MIN(layer.bounds.size.width, layer.bounds.size.height) / 2;
    if (half > 0) radius = MIN(radius, half);
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
}

static void setEdge(CALayer *layer, BOOL shown) {
    CGFloat width = shown ? 1 : 0;
    if (layer.borderWidth != width) layer.borderWidth = width;
    CGColorRef cg = SGRGlassBorder().CGColor;
    if (shown && (!layer.borderColor || !CGColorEqualToColor(layer.borderColor, cg))) layer.borderColor = cg;
}

void SGRStyleSurface(CALayer *layer, CGFloat radius) {
    if (!layer) return;
    setColor(layer, SGRGlassFill());
    setCorners(layer, radius);
    setEdge(layer, YES);
    keepBlur(layer, radius);
}

void SGRStylePill(CALayer *plate, BOOL selected) {
    if (!plate) return;
    setColor(plate, selected ? SGRMint() : SGRGlassFill());
    setCorners(plate, SGRRadiusPill);
    setEdge(plate, !selected);
}

void SGRStyleGroupedRow(CALayer *layer, BOOL first, BOOL last, CGFloat inset) {
    if (!layer) return;
    setColor(layer, SGRGlassFill());
    setCorners(layer, first || last ? SGRRadiusCard : 0);
    CACornerMask corners = (first ? kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner : 0)
                         | (last ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : 0);
    if (layer.maskedCorners != corners) layer.maskedCorners = corners;
    setEdge(layer, NO);
    CALayer *line = objc_getAssociatedObject(layer, &kSeparatorKey);
    if (!line) {
        line = [CALayer layer];
        line.actions = @{@"bounds": NSNull.null, @"position": NSNull.null, @"hidden": NSNull.null};
        objc_setAssociatedObject(layer, &kSeparatorKey, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (line.superlayer != layer) [layer addSublayer:line];
    line.hidden = last;
    setColor(line, SGRGlassSeparator());
    CGFloat hairline = 1 / UIScreen.mainScreen.scale;
    CGRect frame = CGRectMake(inset, layer.bounds.size.height - hairline, MAX(0, layer.bounds.size.width - inset), hairline);
    if (!CGRectEqualToRect(line.frame, frame)) line.frame = frame;
}

UIView *SGRIconTile(NSString *symbol, CGFloat side) {
    UIView *tile = [[UIView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
    tile.userInteractionEnabled = NO;
    SGRStyleSurface(tile.layer, round(side * 0.25));
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:side * 0.5 weight:UIImageSymbolWeightSemibold];
    UIImageView *glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:config]];
    glyph.tintColor = SGRPrimary();
    glyph.contentMode = UIViewContentModeCenter;
    glyph.frame = tile.bounds;
    glyph.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [tile addSubview:glyph];
    return tile;
}
