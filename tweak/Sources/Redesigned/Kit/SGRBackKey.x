// iOS's back button as one of a theme's plain keys (GlassKey { background-color }, Amp '97). iOS 26 puts its glass around
// the button, a ring over the square key (owner's screenshot, 0.95.12), and the button sits inside that glass view, so
// the glass cannot go without it. It is made all but clear, still taking the touch (UIKit skips a view under 0.01), and
// the key is drawn over it in the bar.
//
// Tree (out/map/06-playlist): NavigationBarPlatterContainer > ... > UIPlatformGlassInteractionView {44x44} > ... >
// _UIButtonBarButton > [BackButtonMaskView hidden, Button > UIImageView 13x17]. Only the back button has the mask view.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "SGRTerm.h"
#import "SGRTokens.h"

static char kKeyKey;

static const CGFloat kBackLead = 16;   // where iOS puts it (the ring in 0.95.14's screenshots)

// Lucid's, the chevron alone. iOS draws the ring whatever the alpha of the view that holds it (Mac, 0.102.76), so that is
// hidden and the chevron presses the button itself.
@interface SGRBareBack : UIControl
@property (nonatomic, weak) UIControl *button;
@end
@implementation SGRBareBack
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"Back";
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(press) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)press { [self.button sendActionsForControlEvents:UIControlEventTouchUpInside]; }
- (BOOL)accessibilityActivate {
    [self press];
    return YES;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.5 : 1;
}
@end

static void dressBack(UIView *button, BOOL again) {
    UIView *key = objc_getAssociatedObject(button, &kKeyKey);
    UIView *glass = nil, *bar = nil;
    BOOL back = NO;
    for (UIView *sub in button.subviews) if ([NSStringFromClass(sub.class) containsString:@"BackButtonMaskView"]) back = YES;
    if (back && button.window) {
        for (UIView *up = button.superview; up && !bar; up = up.superview) {
            // an iPad's bar (the Mac, PlayCover passes for one) holds each button in a round _UINavigationBarPlatterView
            // instead (tree, Mac, 0.102.58): the key was clipped to its circle
            if (!glass && ([NSStringFromClass(up.class) containsString:@"GlassInteractionView"]
                           || [NSStringFromClass(up.class) isEqualToString:@"_UINavigationBarPlatterView"])) glass = up;
            if ([up isKindOfClass:UINavigationBar.class]) bar = up;
        }
    }
    CGSize size = glass.bounds.size;
    if (!glass || !bar || size.width < 30 || size.width > 60) {   // gone, or a glass shared with other buttons
        [key removeFromSuperview];
        return;
    }
    __block UIImage *chevron = nil;
    SGForEachView(button, ^(UIView *view) {
        if (!chevron && [view isKindOfClass:UIImageView.class] && ![NSStringFromClass(view.superview.class) containsString:@"BackButtonMaskView"])
            chevron = ((UIImageView *)view).image;
    });
    if (!chevron) return;
    if (!key) {
        key = SGRTermTheme() ? [SGRTermKey new] : SGRLucidTheme() ? [SGRBareBack new] : [UIView new];
        if (SGRTermTheme()) ((SGRTermKey *)key).glyph = SGRTermBack;
        else if (!SGRLucidTheme()) key.accessibilityIdentifier = @"SGR.Key";   // Lucid: the chevron alone
        BOOL bare = [key isKindOfClass:SGRBareBack.class];
        if (bare) ((SGRBareBack *)key).button = (UIControl *)button;
        key.userInteractionEnabled = bare;
        key.accessibilityElementsHidden = !bare;
        UIImageView *glyph = [UIImageView new];
        glyph.contentMode = UIViewContentModeCenter;
        glyph.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        glyph.tintColor = SGRPrimary();
        if (!SGRTermTheme()) [key addSubview:glyph];
        objc_setAssociatedObject(button, &kKeyKey, key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!SGRTermTheme()) ((UIImageView *)key.subviews.firstObject).image = [chevron imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    CGRect frame = [glass convertRect:glass.bounds toView:bar];
    // The button lays out before SwiftUI has put its glass in place, at the bar's edge, and nothing lays it out after:
    // the key stayed there, 16 pt left of the ring (0.95.14). So it is looked at again, and never put on the edge.
    if (frame.origin.x < 8) frame.origin.x = kBackLead;
    if (SGRTermTheme()) frame = CGRectMake(12, round(CGRectGetMidY(frame)) - 19, 36, 36);   // in line with the page's own top bar
    if (!again) {
        __weak UIView *weakButton = button;
        for (NSNumber *delay in @[@0, @0.15, @0.5]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                if (weakButton) dressBack(weakButton, YES);
            });
        }
    }
    if (!CGRectEqualToRect(key.frame, frame)) key.frame = frame;
    if (key.superview != bar) [bar addSubview:key];
    if (SGRLucidTheme()) glass.hidden = YES;
    else if (glass.alpha > 0.03) glass.alpha = 0.02;
    // Terminal's key is smaller than the ring SwiftUI still draws two views up, for this button alone
    UIView *ring = SGRTermTheme() ? glass.superview.superview : nil;
    if (ring != bar && ring.alpha > 0.03) ring.alpha = 0.02;
}

%hook _UIButtonBarButton
- (void)layoutSubviews {
    %orig;
    dressBack((UIView *)self, NO);
}
- (void)didMoveToWindow {
    %orig;
    dressBack((UIView *)self, NO);
}
%end

// Lucid's bars: every button bare, without iOS 26's ring of glass round it.
%group Bare
%hook UIBarButtonItem
- (BOOL)hidesSharedBackground {
    return YES;
}
%end
%end

%ctor {
    if (!SGRedesignedUI() || !(SGRLucidTheme() || SGStyleLaunchColor(@"GlassKey", @"background-color"))) return;
    if (@available(iOS 26.0, *)) {
        %init;
        if (SGRLucidTheme()) %init(Bare);
        SGRequireClasses(@[@"_UIButtonBarButton"]);
    }
}
