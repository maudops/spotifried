#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Home.h"

// Below this a card's picture is a glyph or a placeholder, not a cover.
static const CGFloat kCoverMinWidth = 80;

static char kImageKey, kRetryKey;

BOOL SGRHomeGlassStyle(void) {
    static BOOL glass;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ glass = SGRedesignedUI() && SGFlag(SGRKeyHomeGlass, YES); });
    return glass;
}

SGModRow *SGRHomeStyleRow(void) {
    return SGWithSymbol(SGSwitchRow(@"Glass Home", @"Glass cards and pills over the background. Applies after you restart Spotify", SGRKeyHomeGlass), @"house");
}

SGModRow *SGRHomeTitleRow(void) {
    return SGWithSymbol(SGSwitchRow(@"Home title", @"The large Home title and the bar behind it", SGRKeyHomeTitle), @"textformat.size");
}

static void roundCorners(UIView *view, CGFloat radius) {
    CALayer *layer = view.layer;
    CGFloat half = MIN(layer.bounds.size.width, layer.bounds.size.height) / 2;
    if (half > 0) radius = MIN(radius, half);   // the Circle layout's 999: round, not gone
    if (layer.cornerRadius != radius) layer.cornerRadius = radius;
    if (layer.cornerCurve != kCACornerCurveContinuous) layer.cornerCurve = kCACornerCurveContinuous;
}

static char kBackingKey, kOverlayKey, kTitleHidKey;

// Top picks' cards sit on a translucent glass card as a whole (SGRRadiusLargeCard): the cover at its top, Spotify's text below.
static void backing(UIView *card, BOOL large) {
    UIView *back = objc_getAssociatedObject(card, &kBackingKey);
    if (!large) { back.hidden = YES; return; }
    if (!back) {
        back = [UIView new];
        back.userInteractionEnabled = NO;
        back.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(card, &kBackingKey, back, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (back.superview != card) [card insertSubview:back atIndex:0];
    back.hidden = NO;
    if (!CGRectEqualToRect(back.frame, card.bounds)) back.frame = card.bounds;
    SGRStyleSurface(back.layer, SGRRadiusLargeCard);
}

// A large card's text sits a little in from the glass card's edges, rather than on them. The text is drawn inset inside
// Spotify's label (the UILabel hook below), so it wraps and ends in "…" within the card: shifting the whole label
// right by the inset ran its last 10 pt past the card, which clipped it mid-word with no "…" ("plus new si", tree of
// 2026-12-04: a 202 pt label at x+10 in a 202 pt card).
static const CGFloat kTextInset = 10;
static char kInsetKey;

static void centerText(UIView *card, UIView *holder, BOOL large) {
    SGForEachView(card, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || [v isDescendantOfView:holder]) return;
        // Spotify's own text only (Encore.Label-internal): the mod's sideways card lays its labels out itself
        if (![v.accessibilityIdentifier hasSuffix:@"-internal"]) return;
        if ([objc_getAssociatedObject(v, &kInsetKey) boolValue] == large) return;
        objc_setAssociatedObject(v, &kInsetKey, large ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [v setNeedsDisplay];
    });
}

%hook UILabel
- (void)drawTextInRect:(CGRect)rect {
    if (objc_getAssociatedObject(self, &kInsetKey)) rect = UIEdgeInsetsInsetRect(rect, UIEdgeInsetsMake(0, kTextInset, 0, kTextInset));
    %orig(rect);
}
%end

// A large card's title moves onto its cover, bottom left over a soft wave and a shade, the way a poster has it; the
// line under the cover keeps Spotify's subtitle. The title is Spotify's own label's text, so it follows the card.
@interface SGRCoverTitle : UIView
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) CAGradientLayer *shade;
@property (nonatomic, strong) CAShapeLayer *wave;
@end

@implementation SGRCoverTitle
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.accessibilityElementsHidden = YES;
        self.clipsToBounds = YES;
        _shade = [CAGradientLayer layer];
        _shade.colors = @[(id)UIColor.clearColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0.45].CGColor];
        [self.layer addSublayer:_shade];
        _wave = [CAShapeLayer layer];
        _wave.fillColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
        [self.layer addSublayer:_wave];
        _label = [UILabel new];
        _label.textColor = UIColor.whiteColor;
        _label.numberOfLines = 2;
        _label.adjustsFontSizeToFitWidth = YES;
        _label.minimumScaleFactor = 0.6;
        _label.layer.shadowColor = UIColor.blackColor.CGColor;
        _label.layer.shadowOpacity = 0.35;
        _label.layer.shadowRadius = 6;
        _label.layer.shadowOffset = CGSizeZero;
        // A shadow with no path is drawn offscreen on every frame the card moves (a Home scroll): kept as a bitmap
        // instead, redrawn only when the label itself changes.
        _label.layer.shouldRasterize = YES;
        _label.layer.rasterizationScale = UIScreen.mainScreen.scale;
        [self addSubview:_label];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _shade.frame = CGRectMake(0, b.size.height * 0.45, b.size.width, b.size.height * 0.55);
    UIBezierPath *path = [UIBezierPath bezierPath];
    CGFloat top = b.size.height * 0.72;
    [path moveToPoint:CGPointMake(0, b.size.height)];
    [path addLineToPoint:CGPointMake(0, top + b.size.height * 0.1)];
    [path addCurveToPoint:CGPointMake(b.size.width, top)
            controlPoint1:CGPointMake(b.size.width * 0.35, top - b.size.height * 0.12)
            controlPoint2:CGPointMake(b.size.width * 0.6, top + b.size.height * 0.16)];
    [path addLineToPoint:CGPointMake(b.size.width, b.size.height)];
    [path closePath];
    _wave.path = path.CGPath;
    [CATransaction commit];
    CGFloat inset = 16;
    _label.font = [UIFont systemFontOfSize:MAX(20, round(b.size.width * 0.12)) weight:UIFontWeightBold];
    CGSize fit = [_label sizeThatFits:CGSizeMake(b.size.width - inset * 2, b.size.height / 2)];
    _label.frame = CGRectMake(inset, b.size.height - inset - fit.height, b.size.width - inset * 2, fit.height);
}
@end

// Spotify's labels on a card outside its cover, top to bottom: the title first, then the subtitle. An empty title is
// kept in its place: Spotify empties it when the cover carries the name itself (Daily Mix, daylist, the mixes).
static NSArray<UILabel *> *cardLabels(UIView *card, UIView *holder) {
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(card, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || [v isDescendantOfView:holder]) return;
        // Hidden ones are not the card's text: the "Limited ads" badge under a hidden ElementView and a button's
        // empty UIButtonLabel (tree "2026-12-09 long context title"); taken, they became the Apple card's line.
        for (UIView *up = v; up && up != card; up = up.superview) if (up.hidden) return;
        [labels addObject:(UILabel *)v];
    });
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        return [@(SGFrameIn(a, card).origin.y) compare:@(SGFrameIn(b, card).origin.y)];
    }];
    return labels;
}

static void coverTitle(UIView *card, UIView *holder, BOOL large) {
    SGRCoverTitle *overlay = objc_getAssociatedObject(card, &kOverlayKey);
    NSArray<UILabel *> *labels = cardLabels(card, holder);
    UILabel *title = labels.count > 1 ? labels.firstObject : nil;
    // A name printed on the cover is not printed again over it (device log 2026-11-22: daylist, Melodic Rap Mix).
    // A sideways card (HomeSideways.x) hides the cover and writes the name beside its own.
    if (!large || !title.text.length || SGRHomeShelfIsSideways(card)) {
        overlay.hidden = YES;
        UILabel *hid = objc_getAssociatedObject(card, &kTitleHidKey);
        if (hid) {
            hid.alpha = 1;
            objc_setAssociatedObject(card, &kTitleHidKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!overlay) {
        overlay = [SGRCoverTitle new];
        objc_setAssociatedObject(card, &kOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (overlay.superview != holder) [holder addSubview:overlay];
    else if (holder.subviews.lastObject != overlay) [holder bringSubviewToFront:overlay];
    overlay.hidden = NO;
    if (!CGRectEqualToRect(overlay.frame, holder.bounds)) overlay.frame = holder.bounds;
    // The cover's top corners are rounded and its bottom ones square: the overlay follows it.
    overlay.layer.cornerRadius = SGRRadiusLargeCard;
    overlay.layer.cornerCurve = kCACornerCurveContinuous;
    overlay.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    if (![overlay.label.text isEqualToString:title.text]) {
        overlay.label.text = title.text;
        [overlay setNeedsLayout];
    }
    if (title.alpha != 0) title.alpha = 0;
    objc_setAssociatedObject(card, &kTitleHidKey, title, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void roundCover(UIView *card) {
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kImageKey);
    if (holder.bounds.size.width < kCoverMinWidth) return;
    BOOL glass = SGRHomeGlassStyle();
    BOOL large = glass && SGRHomeShelfIsLarge(card);
    if (SGRAppleTheme()) {
        SGRAppleHomeCard(card, holder, cardLabels(card, holder), large);
        large = NO;   // what is left under it is Spotify's card, its cover at the small radius
    }
    if (glass) backing(card, large);
    if (glass) centerText(card, holder, large);
    if (glass) coverTitle(card, holder, large);
    for (UIView *sub in holder.subviews) {
        if (![sub isKindOfClass:UIImageView.class]) continue;
        roundCorners(sub, large ? SGRRadiusLargeCard : SGRRadiusCover);
        CACornerMask corners = large ? (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner) : (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner);
        if (sub.layer.maskedCorners != corners) sub.layer.maskedCorners = corners;
        if (!sub.layer.masksToBounds) sub.layer.masksToBounds = YES;
    }
}

static void calmDJ(UIView *card) {
    for (UIView *sub in card.subviews) {
        NSString *name = NSStringFromClass(sub.class);
        if (![name containsString:@"TranscriptView"] && ![name containsString:@"BetaBadge"]) continue;
        if (sub.alpha != 0) sub.alpha = 0;
        sub.accessibilityElementsHidden = YES;
        SGForEachView(sub, ^(UIView *v) {
            if ([v isKindOfClass:UILabel.class]) SGRSuppress(v);
        });
    }
}

static void style(UIView *button) {
    NSString *identifier = button.accessibilityIdentifier;
    if ([identifier isEqualToString:@"Shortcut.Card.Home"]) {
        CGFloat pill = SGRHomeGlassStyle() ? MIN(SGRRadiusTile, button.bounds.size.height / 2) : SGRRadiusCover;
        roundCorners(button, pill);
        if (button.superview.layer.cornerRadius > 0) roundCorners(button.superview, pill);
        SGRHomeStyleTile(button);
        // The first pass can come before the tile has its size: lay it out once more a moment later.
        if (SGRHomeGlassStyle() && !objc_getAssociatedObject(button, &kRetryKey)) {
            objc_setAssociatedObject(button, &kRetryKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak UIView *weak = button;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weak setNeedsLayout]; });
        }
        return;
    }
    if ([identifier isEqualToString:@"Components.UI.HomeCard"]) {
        static NSUInteger described;
        if (described < 12 && button.window) {
            described++;
            NSMutableString *out = [NSMutableString stringWithFormat:@"redesign home: card %@ a11y \"%@\" value \"%@\" hint \"%@\" size %@ labels",
                                    NSStringFromClass(button.class), button.accessibilityLabel, button.accessibilityValue, button.accessibilityHint,
                                    NSStringFromCGSize(button.bounds.size)];
            SGForEachView(button, ^(UIView *v) {
                if ([v isKindOfClass:UILabel.class]) [out appendFormat:@" \"%@\"", ((UILabel *)v).text];
            });
            for (UIView *v = button.superview; v; v = v.superview) {
                if ([v isKindOfClass:UICollectionViewCell.class]) {
                    [out appendFormat:@" cell %@", NSStringFromClass(v.class)];
                    break;
                }
            }
            SGLog(@"%@", out);
        }
        roundCover(button);
        return;
    }
    static Class dj;
    if (!dj) dj = SGClassNamed(@"_TtC30Discovery_MediumDensityCardKit9DJMDCView");
    if (dj && [button.superview isKindOfClass:dj]) {
        roundCorners(button, SGRRadiusCard);
        calmDJ(button);
        static dispatch_once_t once;
        dispatch_once(&once, ^{ SGLog(@"redesign home: DJ card at the card radius, transcript gone"); });
    }
}

%hook _TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton
- (void)layoutSubviews {
    %orig;
    CFTimeInterval began = SGRHomeProbeBegin();
    style((UIView *)self);
    SGRHomeProbeEnd(SGRHomeProbeCards, began);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC19LegacyUI_ECMCoreKit31InteractableLayoutBackingButton",
        @"_TtC30Discovery_MediumDensityCardKit9DJMDCView",
    ]);
}
