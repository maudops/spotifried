#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "SGRGlass.h"
#import "SGRTokens.h"
#import "Settings/SGPageStyle.h"

typedef NS_ENUM(NSInteger, SGRGlassMode) {
    SGRGlassModeGlass,
    SGRGlassModeBlur,
    SGRGlassModeSolid,
    SGRGlassModeKey,   // a plain view the theme's GlassKey paints (Amp '97's steel keys)
};

static SGRGlassMode glassMode(void) {
    static BOOL keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ keys = SGStyleLaunchColor(@"GlassKey", @"background-color") != nil; });
    if (keys) return SGRGlassModeKey;
    if (SGRReduceTransparency()) return SGRGlassModeSolid;
    if (@available(iOS 26.0, *)) return SGRGlassModeGlass;
    return SGRGlassModeBlur;
}

static UIView *newShape(SGRGlassMode mode) {
    UIView *shape;
    switch (mode) {
        case SGRGlassModeGlass:
            shape = [[UIVisualEffectView alloc] initWithEffect:SGGlassEffect()];
            break;
        case SGRGlassModeBlur:
            shape = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
            break;
        case SGRGlassModeSolid:
            shape = [UIView new];
            shape.backgroundColor = SGRSolidGlassFill();
            break;
        case SGRGlassModeKey:
            shape = [UIView new];
            shape.accessibilityIdentifier = @"SGR.Key";
            break;
    }
    shape.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    shape.userInteractionEnabled = NO;
    return shape;
}

#pragma mark - inside a control

static char kInsideModeKey, kFilmKey;

// The film that makes a shape prominent, inside the effect's own content view so the corners clip it.
static void keepFilm(UIView *shape, BOOL prominent, SGRGlassMode mode) {
    if (mode == SGRGlassModeKey) return;
    if (mode == SGRGlassModeSolid) {
        shape.backgroundColor = prominent ? [UIColor colorWithRed:0x3A / 255.0 green:0x3A / 255.0 blue:0x3C / 255.0 alpha:1] : SGRSolidGlassFill();
        return;
    }
    UIView *film = objc_getAssociatedObject(shape, &kFilmKey);
    if (!prominent) {
        film.hidden = YES;
        return;
    }
    UIView *content = [shape isKindOfClass:UIVisualEffectView.class] ? ((UIVisualEffectView *)shape).contentView : shape;
    if (!film) {
        film = [UIView new];
        film.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
        film.userInteractionEnabled = NO;
        film.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(shape, &kFilmKey, film, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    film.hidden = NO;
    if (film.superview != content) [content addSubview:film];
    if (!CGRectEqualToRect(film.frame, content.bounds)) {
        film.frame = content.bounds;
        film.layer.cornerRadius = MIN(content.bounds.size.width, content.bounds.size.height) / 2;
        film.layer.cornerCurve = kCACornerCurveContinuous;
    }
}

static UIView *glassInside(UIView *control, const void *key, CGSize size, BOOL capsule, BOOL prominent) {
    if (!control || !key) return nil;
    SGRGlassMode mode = glassMode();
    UIView *shape = objc_getAssociatedObject(control, key);
    if (shape && [objc_getAssociatedObject(shape, &kInsideModeKey) integerValue] != mode) {
        [shape removeFromSuperview];
        shape = nil;
    }
    if (!shape) {
        shape = newShape(mode);
        shape.accessibilityElementsHidden = YES;
        shape.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin
                               | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        objc_setAssociatedObject(shape, &kInsideModeKey, @(mode), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(control, key, shape, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (shape.superview != control) [control addSubview:shape];
    if (control.subviews.firstObject != shape) [control insertSubview:shape atIndex:0];
    shape.hidden = size.width <= 0 || size.height <= 0;
    CGRect bounds = CGRectMake(0, 0, size.width, size.height);
    if (!CGRectEqualToRect(shape.bounds, bounds)) {
        shape.bounds = bounds;
        if (mode != SGRGlassModeKey) SGShapeGlass(shape, MIN(size.width, size.height) / 2, capsule);
    }
    keepFilm(shape, prominent, mode);
    CGPoint middle = CGPointMake(CGRectGetMidX(control.bounds), CGRectGetMidY(control.bounds));
    if (!CGPointEqualToPoint(shape.center, middle)) shape.center = middle;
    return shape;
}

UIView *SGRGlassInside(UIView *control, const void *key, CGFloat side) {
    return glassInside(control, key, CGSizeMake(side, side), YES, NO);
}

UIView *SGRGlassCapsuleInside(UIView *control, const void *key, CGSize size, BOOL prominent) {
    return glassInside(control, key, size, YES, prominent);
}

static UIVisualEffect *shapeEffect(SGRGlassMode mode) {
    switch (mode) {
        case SGRGlassModeGlass: return SGGlassEffect();
        case SGRGlassModeBlur: return [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark];
        case SGRGlassModeSolid:
        case SGRGlassModeKey: return nil;
    }
    return nil;
}

void SGRShowGlass(UIView *shape, BOOL shown) {
    if (!shape) return;
    if (![shape isKindOfClass:UIVisualEffectView.class]) {
        shape.alpha = shown ? 1 : 0;
        return;
    }
    ((UIVisualEffectView *)shape).effect = shown ? shapeEffect(glassMode()) : nil;
}

#pragma mark - a page's title

// The capsule sizes itself to its title for the navigation bar, which lays a title view out by its intrinsic size.
@interface SGRTitlePill : UIView
@property (nonatomic, readonly) UILabel *label;
@end

@implementation SGRTitlePill {
    UIView *_shape;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _shape = newShape(glassMode());
    _label = [UILabel new];
    _label.textColor = SGRPrimary();
    _label.textAlignment = NSTextAlignmentCenter;
    [self addSubview:_shape];
    [self addSubview:_label];
    return self;
}

- (CGSize)intrinsicContentSize {
    return CGSizeMake(ceil([_label sizeThatFits:CGSizeMake(260, 36)].width) + 32, 36);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _shape.frame = self.bounds;
    _shape.hidden = SGRLucidTheme();   // its bars are bare
    if (glassMode() != SGRGlassModeKey) SGShapeGlass(_shape, self.bounds.size.height / 2, YES);
    _label.frame = CGRectInset(self.bounds, 16, 0);
}
@end

void SGRGlassTitle(UIViewController *page) {
    while (page.parentViewController && ![page.parentViewController isKindOfClass:UINavigationController.class]) page = page.parentViewController;
    // Under the bar even where Spotify keeps it opaque, or the clear bar shows the stack's own black. Set after
    // the stack has placed the page (on its first appearance), it only takes on the stack's next layout pass, so
    // that pass is asked for: the page kept its old frame below the bar (owner's screenshot 2026-11-24).
    if (!page.extendedLayoutIncludesOpaqueBars || page.edgesForExtendedLayout != UIRectEdgeAll) {
        page.extendedLayoutIncludesOpaqueBars = YES;
        page.edgesForExtendedLayout = UIRectEdgeAll;
        [page.navigationController.view setNeedsLayout];
    }
    UINavigationItem *item = page.navigationItem;
    static char kClearBarKey;
    if (!objc_getAssociatedObject(item, &kClearBarKey)) {
        objc_setAssociatedObject(item, &kClearBarKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UINavigationBarAppearance *clear = [UINavigationBarAppearance new];
        [clear configureWithTransparentBackground];
        item.standardAppearance = clear;
        item.scrollEdgeAppearance = clear;
        item.compactAppearance = clear;
    }
    NSString *title = item.title.length ? item.title : page.title;
    if (!title.length) return;
    if (item.titleView && ![item.titleView isKindOfClass:SGRTitlePill.class]) return;   // a theme's page has a title of its own
    SGRTitlePill *pill = [item.titleView isKindOfClass:SGRTitlePill.class] ? (SGRTitlePill *)item.titleView : nil;
    if ([pill.label.text isEqualToString:title]) return;
    if (!pill) pill = [SGRTitlePill new];
    // in the theme's font from the start: the pill is as wide as its title (Terminal's was cut to "spotif…")
    pill.label.font = SGRLucidTheme() ? SGRLucidFont(17, UIFontWeightSemibold) : SGStyleLaunchFont(@"Label", [SGTitleFont() fontWithSize:17]);
    pill.label.text = title;
    [pill invalidateIntrinsicContentSize];
    pill.bounds = (CGRect){CGPointZero, pill.intrinsicContentSize};
    item.titleView = pill;
}
