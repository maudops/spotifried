// Search once its field is tapped, in Lucid: the word typed is the page's title, on black, and under it covers and names.
// Everything is Spotify's own view given another look where it stands, so nothing is laid out twice and typing costs no more.
//
// Trees (9.1.90, 2026-12-20): SearchBarSearch (a clip view with LiquidGlass.SearchBarView and the TextView, a Placeholder
// text view over both, CancelButton), and an Element_List of rows: Components.UI.RecentItemRowSearch, ArtistRowSearch,
// TrackRowSearch, Components.PlaylistRowSearch..., AutocompleteRowSearch, Components.UI.SectionHeadingSearch.
#import <objc/runtime.h>
#import "SGRLucid.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"

static const CGFloat kIn = 24;   // the page's edge, Search's own

static UIView *pageOf(UIView *view) {
    while (view && ![view.accessibilityIdentifier isEqualToString:@"SearchUIContainerViewController.view"]) view = view.superview;
    return view;
}

#pragma mark - the field

static void wordsOf(UIView *view, UIColor *ink) {
    if (![view isKindOfClass:UITextView.class]) return;
    UITextView *text = (UITextView *)view;
    UIFont *font = SGRLucidTitleFont(24);
    if (![text.font isEqual:font]) text.font = font;
    if (![text.textColor isEqual:ink]) text.textColor = ink;
    if (![text.tintColor isEqual:UIColor.whiteColor]) text.tintColor = UIColor.whiteColor;
    if (text.textContainer.lineFragmentPadding != 0) text.textContainer.lineFragmentPadding = 0;   // from the page's edge
}

// What scrolls goes out under the field, with no line and no box to it.
static void shade(UIView *bar) {
    static char kShadeKey;
    UIView *page = pageOf(bar), *header = bar;
    while (header && header.superview != page) header = header.superview;
    if (!page || !header) return;
    CAGradientLayer *dark = objc_getAssociatedObject(header, &kShadeKey);
    if (!dark) {
        dark = [CAGradientLayer layer];
        dark.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0.55].CGColor, (id)UIColor.clearColor.CGColor];
        objc_setAssociatedObject(header, &kShadeKey, dark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [header.layer insertSublayer:dark atIndex:0];
    }
    CGFloat tall = header.bounds.size.height + 22;
    if (fabs(dark.bounds.size.height - tall) < 0.5) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    dark.frame = CGRectMake(0, 0, header.bounds.size.width, tall);
    dark.locations = @[@0, @((tall - 34) / tall), @((tall - 16) / tall), @1];
    [CATransaction commit];
}

// Spotify's way here fades a white box over the field (a plain UIView of the bar's size, beside the pages): not seen.
static void dropBox(UIView *bar) {
    UIView *page = pageOf(bar);
    for (UIView *up = page; up.superview; up = up.superview) {
        for (UIView *by in up.superview.subviews) {
            if (by == up || by.class != UIView.class || !by.clipsToBounds || by.subviews.count || by.hidden || by.layer.cornerRadius < 4) continue;
            CGFloat white = 0;
            if ([by.backgroundColor getWhite:&white alpha:NULL] && white > 0.9 && by.bounds.size.height < 70 && by.bounds.size.width > 150) by.hidden = YES;
        }
        if ([up.superview isKindOfClass:NSClassFromString(@"UINavigationTransitionView")] || [up.superview isKindOfClass:NSClassFromString(@"UILayoutContainerView")]) return;
    }
}

%hook _TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer
- (void)layoutSubviews {
    %orig;
    static char kTextKey, kHintKey, kCancelKey;
    UIView *bar = (UIView *)self;
    UIView *text = SGRFindByIdentifier(bar, @"SearchBarSearch.TextField", &kTextKey), *hint = SGRFindByIdentifier(bar, @"SearchBarSearch.Placeholder", &kHintKey);
    UIView *cancel = SGRFindByIdentifier(bar, @"SearchBarSearch.CancelButton", &kCancelKey);
    wordsOf(text, UIColor.whiteColor);
    wordsOf(hint, [UIColor colorWithWhite:1 alpha:0.42]);
    if ([hint isKindOfClass:UITextView.class] && ![((UITextView *)hint).text isEqualToString:@"Search"]) ((UITextView *)hint).text = @"Search";
    // The search key of the keyboard is blue whatever the page is; the plain one sends the same line.
    if ([text isKindOfClass:UITextView.class] && ((UITextView *)text).returnKeyType != UIReturnKeyDefault) {
        ((UITextView *)text).returnKeyType = UIReturnKeyDefault;
        ((UITextView *)text).keyboardAppearance = UIKeyboardAppearanceDark;
        if (text.isFirstResponder) [text reloadInputViews];
    }
    for (UIView *sub in cancel.subviews) if ([sub isKindOfClass:UILabel.class]) {
        UILabel *word = (UILabel *)sub;
        UIFont *font = SGRLucidFont(15, UIFontWeightMedium);
        if (![word.font isEqual:font]) word.font = font, [cancel invalidateIntrinsicContentSize];
        word.layer.opacity = 0.6;   // the button sets its colour again and again
    }
    shade(bar);
    dropBox(bar);
    __weak UIView *weakBar = bar;   // it is put there after the page has been laid out
    dispatch_async(dispatch_get_main_queue(), ^{ if (weakBar) dropBox(weakBar); });
}
- (void)didMoveToWindow {
    %orig;
    __weak UIView *weakBar = (UIView *)self;
    if (((UIView *)self).window) dispatch_async(dispatch_get_main_queue(), ^{ if (weakBar) dropBox(weakBar); });
}
%end

// White for the first frame, before the page's dark reaches it.
%hook _TtCO22Reprise_LiquidGlassKit11LiquidGlass13SearchBarView
- (void)didMoveToWindow {
    %orig;
    UIView *glass = (UIView *)self;
    UIView *up = glass;
    while (up && ![up.accessibilityIdentifier hasPrefix:@"SearchBarSearch"]) up = up.superview;
    if (up) glass.alpha = 0;
}
- (void)setAlpha:(CGFloat)alpha {
    UIView *up = (UIView *)self;
    while (up && ![up.accessibilityIdentifier hasPrefix:@"SearchBarSearch"]) up = up.superview;
    %orig(up ? 0 : alpha);
}
%end

#pragma mark - the rows

static BOOL isCover(UIImageView *picture) { return picture.image && picture.bounds.size.width > 40 && picture.bounds.size.width < 60; }

static void dressRow(UIView *row) {
    for (UIView *view in row.subviews) {
        NSString *name = view.accessibilityIdentifier;
        if ([name isEqualToString:@"Components.UI.ExplicitIcon"] || [name isEqualToString:@"Components.UI.19andOverIcon"]) {
            view.alpha = 0.4;   // quiet, and in its place: without it the line would start with a hole
            continue;
        }
        if ([name isEqualToString:@"Components.UI.AddToButton"]) {   // a song has it in its ⋯, the rest on their own page
            view.alpha = 0;
            view.userInteractionEnabled = NO;
            continue;
        }
        if ([name isEqualToString:@"Components.UI.ClearButton"] || [name isEqualToString:@"Components.UI.ContextMenuButton"]) {
            view.alpha = 0.45;
            continue;
        }
        if (view.layer.borderWidth > 0 && view.bounds.size.height < 40) view.layer.borderWidth = 0;   // "Clear recent searches" in words alone
        if ([view isKindOfClass:UIImageView.class]) {
            if (isCover((UIImageView *)view)) {
                for (UIView *up = view; up && up.bounds.size.width < 60; up = up.superview) {
                    if (up.layer.cornerRadius > 20) break;   // an artist's is round already
                    if (up.clipsToBounds && up.layer.cornerRadius != 9) up.layer.cornerRadius = 9, up.layer.cornerCurve = kCACornerCurveContinuous;
                }
            } else if (view.bounds.size.width > 12 && view.bounds.size.width < 18 && ![name hasPrefix:@"CreatorBadge"]) view.alpha = 0.4;   // a suggestion's two signs
            continue;
        }
        if ([view isKindOfClass:UILabel.class]) {
            UILabel *word = (UILabel *)view;
            if (!word.text.length) continue;
            BOOL small = word.font.pointSize < 14;
            UIFont *font = small ? SGRLucidFont(13, UIFontWeightMedium) : SGRLucidTitleFont(16);
            BOOL marked = small && [word.attributedText containsAttachmentsInRange:NSMakeRange(0, word.attributedText.length)];   // its mark is as tall as its letters
            if (!marked && ![word.font isEqual:font]) word.font = font, [word.superview invalidateIntrinsicContentSize];
            if (small) {
                UIColor *ink = [UIColor colorWithWhite:1 alpha:0.5];
                if (![word.textColor isEqual:ink]) word.textColor = ink;
            }
            continue;
        }
        dressRow(view);
    }
}

static void dressCell(UICollectionViewCell *cell) {
    static char kHeadKey;
    UIView *head = SGRFindByIdentifier(cell, @"Components.UI.SectionHeadingSearch", &kHeadKey);
    if (head) {
        SGForEachView(head, ^(UIView *v) {
            if (![v isKindOfClass:UILabel.class]) return;
            UILabel *word = (UILabel *)v;
            UIFont *font = SGRLucidFont(14, UIFontWeightSemibold);
            UIColor *ink = [UIColor colorWithWhite:1 alpha:0.45];
            if (![word.font isEqual:font]) word.font = font, [word.superview invalidateIntrinsicContentSize];
            if (![word.textColor isEqual:ink]) word.textColor = ink;
        });
    } else dressRow(cell.contentView);
    // the whole row from the page's edge; a transform of its own would be taken back by the cell's layout
    if (cell.contentView.layer.sublayerTransform.m41 != kIn - 16) cell.contentView.layer.sublayerTransform = CATransform3DMakeTranslation(kIn - 16, 0, 0);
}

// The rows come up one after another the first time the page is seen.
static void arrive(UICollectionView *list) {
    if (SGRReduceMotion()) return;
    NSArray<UICollectionViewCell *> *cells = [list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) { return [@(a.frame.origin.y) compare:@(b.frame.origin.y)]; }];
    CFTimeInterval now = CACurrentMediaTime();
    NSInteger n = 0;
    for (UICollectionViewCell *cell in cells) {
        CALayer *layer = cell.layer;
        CFTimeInterval begin = [layer convertTime:now fromLayer:nil] + 0.022 * MIN(n++, 10);
        CASpringAnimation *up = [CASpringAnimation animationWithKeyPath:@"transform.translation.y"];
        up.fromValue = @26;
        up.toValue = @0;
        up.stiffness = 260;
        up.damping = 28;
        up.duration = up.settlingDuration;
        CABasicAnimation *in = [CABasicAnimation animationWithKeyPath:@"opacity"];
        in.fromValue = @0;
        in.duration = 0.22;
        for (CAAnimation *one in @[up, in]) {
            one.beginTime = begin;
            one.fillMode = kCAFillModeBackwards;
            one.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
        }
        [layer addAnimation:up forKey:@"sgr.up"];
        [layer addAnimation:in forKey:@"sgr.in"];
    }
}

static BOOL inSearch(UIView *cell) {
    static Class list;
    if (!list) list = NSClassFromString(@"_TtC18Search_FeatureImpl29TouchCancellingCollectionView");
    return list && [cell.superview isKindOfClass:list] && pageOf(cell.superview);
}

%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (!inSearch(cell)) return;
    dressCell(cell);
    __weak UICollectionViewCell *weakCell = cell;   // a result's words and keys come after the cell is laid out
    dispatch_async(dispatch_get_main_queue(), ^{ if (weakCell && inSearch(weakCell)) dressCell(weakCell); });
}
%end

%hook _TtC18Search_FeatureImpl29TouchCancellingCollectionView
- (void)layoutSubviews {
    %orig;
    static char kSeenKey;
    UICollectionView *list = (UICollectionView *)self;
    if (!pageOf(list)) return;
    if (@available(iOS 26.0, *)) if (!list.topEdgeEffect.hidden) list.topEdgeEffect.hidden = YES;
    for (UICollectionViewCell *cell in list.visibleCells) dressCell(cell);
    if (!list.window || !list.visibleCells.count || [objc_getAssociatedObject(list, &kSeenKey) boolValue]) return;
    objc_setAssociatedObject(list, &kSeenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    arrive(list);
}
%end

#pragma mark - cancelled

// Spotify's way back to the categories (SearchToBrowseBarPopAnimator) first draws the page into a picture on the main
// thread: 130 to 140 ms with nothing moving after the finger is up, then 0.5 s of its own (sampled on the Mac, 2026-12-27).
// Here the page just fades off the one under it, and starts at once.
@interface SGRLucidSearchLeaves : NSObject <UIViewControllerAnimatedTransitioning>
@end
@implementation SGRLucidSearchLeaves
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context { return 0.2; }
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    UIView *from = [context viewForKey:UITransitionContextFromViewKey], *to = [context viewForKey:UITransitionContextToViewKey];
    UIViewController *next = [context viewControllerForKey:UITransitionContextToViewControllerKey];
    if (to) {
        to.frame = [context finalFrameForViewController:next];
        if (from.superview == context.containerView) [context.containerView insertSubview:to belowSubview:from];
        else [context.containerView addSubview:to];
    }
    [UIView animateWithDuration:[self transitionDuration:context] delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        from.alpha = 0;
    } completion:^(BOOL finished) {
        from.alpha = 1;
        [context completeTransition:!context.transitionWasCancelled];
    }];
}
@end

%hook SPNavigationController
- (id)navigationController:(UINavigationController *)nav animationControllerForOperation:(UINavigationControllerOperation)operation fromViewController:(UIViewController *)from toViewController:(UIViewController *)to {
    id animator = %orig;
    static Class slow;
    if (!slow) slow = NSClassFromString(@"_TtC18Search_FeatureImplP33_559EC12468D116245D704246CB34AE0728SearchToBrowseBarPopAnimator");
    return slow && operation == UINavigationControllerOperationPop && [animator isKindOfClass:slow] ? [SGRLucidSearchLeaves new] : animator;
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRLucidTheme()) return;
    %init;
    SGRequireClasses(@[@"_TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer",
                       @"_TtCO22Reprise_LiquidGlassKit11LiquidGlass13SearchBarView", @"_TtC18Search_FeatureImpl29TouchCancellingCollectionView",
                       @"SPNavigationController", @"_TtC18Search_FeatureImplP33_559EC12468D116245D704246CB34AE0728SearchToBrowseBarPopAnimator"]);
}
