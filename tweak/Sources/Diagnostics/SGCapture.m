// The full-detail screen capture for the Simulator replica (harness/replica). Where /tree is a text outline
// for reading, /capture is everything a copy of the screen needs, as JSON: each view's class and its UIKit
// base, frame, bounds (so scroll offsets), transform, colours, corners, borders, shadows, text with its
// font, and every image's pixels (deduplicated). A view that draws something UIKit can't recreate from those
// fields (shape layers, custom drawing) is also baked: its own layer is rendered without its subviews.
// FLEX builds only, like the tree server. Main thread.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "Diagnostics.h"

#if SG_DRIVER

static NSArray *rgba(CGColorRef color) {
    if (!color) return nil;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![[UIColor colorWithCGColor:color] getRed:&r green:&g blue:&b alpha:&a]) return nil;
    return @[@(round(r * 1000) / 1000), @(round(g * 1000) / 1000), @(round(b * 1000) / 1000), @(round(a * 1000) / 1000)];
}

static NSArray *rect(CGRect r) {
    return @[@(r.origin.x), @(r.origin.y), @(r.size.width), @(r.size.height)];
}

// The nearest superclass UIKit or QuartzCore defines, which the replica instantiates under the view's own name.
static NSString *baseClass(Class cls) {
    for (Class c = cls; c; c = class_getSuperclass(c)) {
        NSString *name = NSStringFromClass(c);
        NSBundle *bundle = [NSBundle bundleForClass:c];
        if ([bundle.bundlePath hasPrefix:@"/System/"] && ![name hasPrefix:@"_"]) return name;
    }
    return @"UIView";
}

typedef struct {
    NSMutableDictionary<NSString *, NSString *> *images;   // key -> base64 PNG
    NSMapTable *seen;                                      // UIImage -> key
    NSUInteger bytes;
    NSUInteger budget;
} SGCaptureState;

static NSString *imageKey(UIImage *image, SGCaptureState *state) {
    if (!image) return nil;
    NSString *key = [state->seen objectForKey:image];
    if (key) return key;
    if (state->bytes > state->budget) return nil;
    NSData *png = UIImagePNGRepresentation(image);
    if (!png) {
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:image.size];
        png = [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) { [image drawAtPoint:CGPointZero]; }];
    }
    if (!png) return nil;
    key = [NSString stringWithFormat:@"i%lu", (unsigned long)state->images.count];
    state->images[key] = [png base64EncodedStringWithOptions:0];
    state->bytes += png.length;
    [state->seen setObject:key forKey:image];
    return key;
}

// The layer's own drawing, without its subviews' layers: they are hidden for the render and shown again before
// the run loop commits, so nothing flickers on screen.
static UIImage *bakeOwn(UIView *view) {
    CGSize size = view.bounds.size;
    if (size.width < 1 || size.height < 1 || size.width * size.height > 600 * 600) return nil;
    NSMutableArray<CALayer *> *hidden = [NSMutableArray array];
    for (UIView *sub in view.subviews) {
        if (!sub.layer.hidden) {
            sub.layer.hidden = YES;
            [hidden addObject:sub.layer];
        }
    }
    CGColorRef bg = view.layer.backgroundColor;
    if (bg) CGColorRetain(bg);
    view.layer.backgroundColor = nil;   // the replica sets the background itself, so themes can still change it
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.opaque = NO;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextTranslateCTM(ctx.CGContext, -view.bounds.origin.x, -view.bounds.origin.y);
        [view.layer renderInContext:ctx.CGContext];
    }];
    view.layer.backgroundColor = bg;
    if (bg) CGColorRelease(bg);
    for (CALayer *layer in hidden) layer.hidden = NO;
    return image;
}

// Whether the view draws more than its fields describe: layer contents (not an image view's), or sublayers no
// subview owns (shape, gradient, text layers).
static BOOL drawsItself(UIView *view, NSMutableArray *extraLayers) {
    if ([view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class] ||
        [view isKindOfClass:UIVisualEffectView.class] || [view isKindOfClass:UIWindow.class]) return NO;
    BOOL draws = view.layer.contents != nil;
    NSMutableSet *owned = [NSMutableSet set];
    for (UIView *sub in view.subviews) [owned addObject:[NSValue valueWithNonretainedObject:sub.layer]];
    for (CALayer *layer in view.layer.sublayers) {
        if ([owned containsObject:[NSValue valueWithNonretainedObject:layer]]) continue;
        NSMutableDictionary *info = [@{@"c": NSStringFromClass(layer.class), @"f": rect(layer.frame)} mutableCopy];
        if ([layer isKindOfClass:CAGradientLayer.class]) {
            CAGradientLayer *g = (CAGradientLayer *)layer;
            NSMutableArray *colors = [NSMutableArray array];
            for (id c in g.colors) [colors addObject:rgba((__bridge CGColorRef)c) ?: @[@0, @0, @0, @0]];
            info[@"colors"] = colors;
            if (g.locations) info[@"locations"] = g.locations;
            info[@"start"] = @[@(g.startPoint.x), @(g.startPoint.y)];
            info[@"end"] = @[@(g.endPoint.x), @(g.endPoint.y)];
        }
        [extraLayers addObject:info];
        if (!layer.hidden && layer.opacity > 0) draws = YES;
    }
    return draws;
}

static NSDictionary *captureView(UIView *view, SGCaptureState *state, NSUInteger depth) {
    NSMutableDictionary *node = [NSMutableDictionary dictionary];
    node[@"c"] = NSStringFromClass(view.class);
    node[@"base"] = baseClass(view.class);
    node[@"f"] = rect(view.frame);
    node[@"b"] = rect(view.bounds);
    if (!CGAffineTransformIsIdentity(view.transform)) {
        CGAffineTransform t = view.transform;
        node[@"t"] = @[@(t.a), @(t.b), @(t.c), @(t.d), @(t.tx), @(t.ty)];
    }
    CALayer *layer = view.layer;
    if (view.alpha < 1) node[@"a"] = @(view.alpha);
    if (view.hidden) node[@"hidden"] = @YES;
    if (view.clipsToBounds) node[@"clips"] = @YES;
    if (!view.userInteractionEnabled) node[@"noTouch"] = @YES;
    NSArray *bg = rgba(layer.backgroundColor);
    if (bg && [bg[3] doubleValue] > 0) node[@"bg"] = bg;
    if (layer.cornerRadius > 0) {
        node[@"r"] = @(layer.cornerRadius);
        if ([layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) node[@"curve"] = @"continuous";
        if (layer.maskedCorners != 15) node[@"corners"] = @(layer.maskedCorners);
    }
    if (layer.borderWidth > 0) {
        node[@"bw"] = @(layer.borderWidth);
        node[@"bc"] = rgba(layer.borderColor) ?: @[@0, @0, @0, @1];
    }
    if (layer.shadowOpacity > 0) {
        node[@"shadow"] = @{@"o": @(layer.shadowOpacity), @"r": @(layer.shadowRadius),
                            @"x": @(layer.shadowOffset.width), @"y": @(layer.shadowOffset.height),
                            @"c": rgba(layer.shadowColor) ?: @[@0, @0, @0, @1]};
    }
    if (layer.mask) node[@"masked"] = @YES;
    if (view.accessibilityIdentifier.length) node[@"id"] = view.accessibilityIdentifier;
    if (view.accessibilityLabel.length) node[@"label"] = view.accessibilityLabel;
    if (view.tintColor && view.tintAdjustmentMode != UIViewTintAdjustmentModeDimmed) node[@"tint"] = rgba(view.tintColor.CGColor);
    node[@"mode"] = @(view.contentMode);

    if ([view isKindOfClass:UIScrollView.class]) {
        UIScrollView *scroll = (UIScrollView *)view;
        node[@"content"] = @[@(scroll.contentSize.width), @(scroll.contentSize.height)];
        UIEdgeInsets i = scroll.adjustedContentInset;
        node[@"inset"] = @[@(i.top), @(i.left), @(i.bottom), @(i.right)];
    }
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        UIFont *font = label.font;
        NSDictionary *traits = [font.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute];
        node[@"text"] = label.text ?: @"";
        node[@"font"] = @{@"name": font.fontName ?: @"", @"family": font.familyName ?: @"", @"size": @(font.pointSize),
                          @"weight": traits[UIFontWeightTrait] ?: @0};
        node[@"color"] = rgba(label.textColor.CGColor) ?: @[@1, @1, @1, @1];
        node[@"align"] = @(label.textAlignment);
        node[@"lines"] = @(label.numberOfLines);
        node[@"break"] = @(label.lineBreakMode);
        if (label.attributedText.length && label.attributedText.length == label.text.length) {
            NSDictionary *attrs = [label.attributedText attributesAtIndex:0 effectiveRange:NULL];
            NSNumber *kern = attrs[NSKernAttributeName];
            NSParagraphStyle *para = attrs[NSParagraphStyleAttributeName];
            if (kern.doubleValue != 0) node[@"kern"] = kern;
            if (para.minimumLineHeight > 0) node[@"lineHeight"] = @(para.minimumLineHeight);
        }
    } else if ([view isKindOfClass:UIImageView.class]) {
        UIImage *image = ((UIImageView *)view).image;
        NSString *key = imageKey(image, state);
        if (key) {
            node[@"img"] = key;
            node[@"imgSize"] = @[@(image.size.width), @(image.size.height)];
            if (image.renderingMode == UIImageRenderingModeAlwaysTemplate) node[@"template"] = @YES;
        }
    } else if ([view isKindOfClass:UIVisualEffectView.class]) {
        node[@"effect"] = [((UIVisualEffectView *)view).effect description] ?: @"";
    }
    NSMutableArray *extra = [NSMutableArray array];
    if (drawsItself(view, extra) && !view.hidden && view.alpha > 0) {
        NSString *key = imageKey(bakeOwn(view), state);
        if (key) node[@"baked"] = key;
    }
    if (extra.count) node[@"layers"] = extra;

    if (depth < 120 && view.subviews.count) {
        NSMutableArray *children = [NSMutableArray arrayWithCapacity:view.subviews.count];
        for (UIView *sub in view.subviews) [children addObject:captureView(sub, state, depth + 1)];
        node[@"sub"] = children;
    }
    return node;
}

NSData *SGScreenCapture(NSDictionary<NSString *, NSString *> *params) {
    SGCaptureState state = {
        .images = [NSMutableDictionary dictionary],
        .seen = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory],
        .bytes = 0,
        .budget = (NSUInteger)([params[@"budget"] integerValue] ?: 40) * 1024 * 1024,
    };
    NSMutableArray *windows = [NSMutableArray array];
    UIWindow *key = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden || [NSStringFromClass(window.class) containsString:@"FLEX"]) continue;
            if (window.isKeyWindow) key = window;
            NSMutableDictionary *w = [captureView(window, &state, 0) mutableCopy];
            w[@"level"] = @(window.windowLevel);
            w[@"key"] = @(window.isKeyWindow);
            [windows addObject:w];
        }
    }
    UIEdgeInsets safe = key.safeAreaInsets;
    NSDictionary *answer = @{
        @"ok": @YES, @"cmd": @"capture", @"format": @1,
        @"screen": @{@"w": @(UIScreen.mainScreen.bounds.size.width), @"h": @(UIScreen.mainScreen.bounds.size.height),
                     @"scale": @(UIScreen.mainScreen.scale), @"safe": @[@(safe.top), @(safe.left), @(safe.bottom), @(safe.right)],
                     @"dark": @(key.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark)},
        @"windows": windows,
        @"images": state.images,
        @"imageBytes": @(state.bytes),
    };
    return [NSJSONSerialization dataWithJSONObject:answer options:0 error:nil];
}

#endif
