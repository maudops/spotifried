#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Search.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Redesigned/Lucid/LucidPages.h"

// Layout passes without the header before that is logged.
static const NSUInteger kMissesLogged = 60;

static char kTitleKey;

static __weak UICollectionView *sg_list;
static __weak UIStackView *sg_row;
static __weak UIView *sg_scrim;

static void vanish(UIView *view) {
    if (!view) return;
    if (view.alpha != 0) view.alpha = 0;
    if (view.userInteractionEnabled) view.userInteractionEnabled = NO;
    view.accessibilityElementsHidden = YES;
}

static UIView *childNamed(UIView *host, NSString *marker) {
    for (UIView *sub in host.subviews) {
        if ([NSStringFromClass(sub.class) containsString:marker]) return sub;
    }
    return nil;
}

// A depth first search that leaves the list out: the header and the scrim sit beside it, and its cells are hundreds of views.
static UIView *findOutsideList(UIView *view, NSString *identifier) {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UICollectionView.class]) continue;
        if ([sub.accessibilityIdentifier isEqualToString:identifier]) return sub;
        UIView *found = findOutsideList(sub, identifier);
        if (found) return found;
    }
    return nil;
}

static BOOL findParts(UIView *view) {
    if (sg_row && sg_list && [sg_row isDescendantOfView:view] && [sg_list isDescendantOfView:view]) return YES;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UICollectionView.class] && [sub.accessibilityIdentifier isEqualToString:SGRSearchListIdentifier]) {
            sg_list = (UICollectionView *)sub;
        }
        UIView *scrim = childNamed(sub, @"GradientView");
        if (scrim) sg_scrim = scrim;
    }
    UIView *row = findOutsideList(view, @"SearchToolBar.Header");
    sg_row = [row isKindOfClass:UIStackView.class] ? (UIStackView *)row : nil;
    if (sg_row && sg_list) return YES;
    static NSUInteger misses;
    if (++misses == kMissesLogged) {
        SGLog(@"redesign search: page parts not found in %lu passes (toolbar row %@, list %@), the header left as Spotify's",
              (unsigned long)misses, sg_row ? @"found" : @"missing", sg_list ? @"found" : @"missing");
    }
    return NO;
}

static NSString *titleText(UIStackView *row) {
    UIView *label = nil;
    for (UIView *part in row.arrangedSubviews) {
        if ([part.accessibilityIdentifier isEqualToString:@"SearchHeaderFind.HeaderLabel"]) label = part;
    }
    for (UIView *sub in label.subviews) {
        if ([sub isKindOfClass:UILabel.class] && ((UILabel *)sub).text.length) return ((UILabel *)sub).text;
    }
    return @"Search";
}

static UILabel *titleIn(UIStackView *row) {
    UILabel *title = objc_getAssociatedObject(row, &kTitleKey);
    if (!title) {
        title = [UILabel new];
        title.textColor = SGRPrimary();
        title.accessibilityTraits = UIAccessibilityTraitHeader;
        title.adjustsFontSizeToFitWidth = YES;
        title.minimumScaleFactor = 0.6;
        title.userInteractionEnabled = NO;
        objc_setAssociatedObject(row, &kTitleKey, title, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (title.superview != row) [row addSubview:title];
    return title;
}

static void layoutHeader(UIStackView *row) {
    vanish(sg_scrim);

    static Class faceClass;
    if (!faceClass) faceClass = SGClassNamed(@"_TtC29ListeningActivity_ElementsKit21AdaptiveFaceContainer");
    UIView *face = nil;
    NSString *text = titleText(row);
    for (UIView *part in row.arrangedSubviews) {
        // Spotify 9.1.90 gave the avatar another class; its identifier stayed (tree of 2026-12-10).
        BOOL named = SGRAppleTheme() && [part.accessibilityIdentifier isEqualToString:@"Components.UI.SideDrawerButton"];
        if (named || (faceClass && [part isKindOfClass:faceClass])) face = part;
        else vanish(part);
    }
    if (row.semanticContentAttribute != UISemanticContentAttributeForceRightToLeft) {
        row.semanticContentAttribute = UISemanticContentAttributeForceRightToLeft;
        [row setNeedsLayout];
    }
    [row layoutIfNeeded];

    UILabel *title = titleIn(row);
    if (![title.text isEqualToString:SGStyleLaunchTransform(@"PageTitle", text)]) {
        title.text = SGStyleLaunchTransform(@"PageTitle", text);
        title.accessibilityLabel = text;
    }
    UIFont *font = SGStyleLaunchFont(@"PageTitle", SGRFont(UIFontTextStyleLargeTitle, UIFontWeightBold, UIContentSizeCategoryLarge));
    if (SGRLucidTheme()) font = SGRLucidTitleFont(25);
    if (![title.font isEqual:font]) title.font = font;
    if (!title.accessibilityIdentifier) title.accessibilityIdentifier = @"SGR.PageTitle";

    CGFloat trailing = face ? CGRectGetMinX(face.frame) - SGRGrid : row.bounds.size.width;
    CGFloat height = ceil(font.lineHeight);
    CGRect frame = CGRectMake(0, round(CGRectGetMidY(row.bounds) - height / 2), MAX(0, trailing), height);
    if (!CGRectEqualToRect(title.frame, frame)) title.frame = frame;

    static BOOL logged;
    if (!logged && row.window && CGRectGetMinX(row.frame) >= 0 && row.bounds.size.width > 0) {
        logged = YES;
        SGLog(@"redesign search: toolbar row %@, avatar %@, title %@ \"%@\", scrim %@", NSStringFromCGRect(row.frame),
              face ? NSStringFromCGRect(face.frame) : @"not found", NSStringFromCGRect(frame), text, sg_scrim ? @"found" : @"not found");
    }
}

static char kBrowseKey;

// Apple Music's: "Browse Categories" over two columns of tiles of one height (SearchCards.x draws them).
static void appleBrowse(UIView *page, UICollectionView *list) {
    UILabel *heading = objc_getAssociatedObject(list, &kBrowseKey);
    if (!heading) {
        heading = [UILabel new];
        heading.text = @"Browse Categories";
        heading.font = SGRFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryLarge);
        heading.textColor = UIColor.whiteColor;
        heading.accessibilityTraits = UIAccessibilityTraitHeader;
        heading.userInteractionEnabled = NO;
        objc_setAssociatedObject(list, &kBrowseKey, heading, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (heading.superview != list) [list insertSubview:heading atIndex:0];
    heading.frame = CGRectMake(SGRSideMargin, 8, MAX(0, list.bounds.size.width - 2 * SGRSideMargin), 30);
    SGRRegrid(list, 2, 12, 104);
    SGRRegridTop(list, SGRSearchAppleTop);
    UIView *prompt = findOutsideList(page, @"SearchHeaderFind.InputFieldLabel-internal");
    if ([prompt isKindOfClass:UILabel.class] && ![((UILabel *)prompt).text isEqualToString:@"Artists, songs, podcasts"]) ((UILabel *)prompt).text = @"Artists, songs, podcasts";
}

%hook _TtC21Browse_BrowsePageImpl24BrowsePageViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (!view || !findParts(view)) return;
    if (SGRTermTheme()) {
        SGRTermSearch(sg_row, sg_list);
        return;
    }
    if (SGRDeckTheme()) {
        SGRDeckSearch(sg_row, sg_list);
        return;
    }
    layoutHeader(sg_row);
    if (SGRAppleTheme()) appleBrowse(view, sg_list);
    if (SGRLucidTheme()) {
        SGRLucidSearch(sg_list);
        UIView *bar = findOutsideList(view, @"SearchHeaderFind.SearchBar");
        titleIn(sg_row).hidden = YES;   // the field says it
        if (bar) SGRLucidSearchBar(bar, sg_list);
        static char kBarKey;
        if (bar && !objc_getAssociatedObject(bar, &kBarKey)) {
            objc_setAssociatedObject(bar, &kBarKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGRObserveLayout(bar, ^(UIView *laidOut) { SGRLucidSearchBar(laidOut, sg_list); });
        }
    }
    SGRSearchCloseGap(sg_list);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    %orig;
    [((UIViewController *)self).viewIfLoaded setNeedsLayout];
}
%end

// Trace "searchtyping" (owner's report, 2026-11-26: the page a tap on the search field opens, recent searches and
// then results, is left as Spotify draws it). Nothing of it has been recorded, so before anything is restyled the
// trace logs which controllers hold the field and the page's tree, once the page has settled.
%hook UITextField
- (BOOL)becomeFirstResponder {
    BOOL became = %orig;
    if (!became || !SGTraceOn(@"searchtyping")) return became;
    NSMutableArray<NSString *> *owners = [NSMutableArray array];
    UIViewController *page = nil;
    for (UIResponder *r = self.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        [owners addObject:NSStringFromClass(r.class)];
        if (!page) page = (UIViewController *)r;
    }
    SGTrace(@"searchtyping", @"field %@ placeholder \"%@\" in %@", NSStringFromClass(self.class), self.placeholder,
            [owners componentsJoinedByString:@" < "]);
    __weak UIViewController *weakPage = page;
    __weak UITextField *field = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *shown = weakPage;
        // The field's own controller is often only its bar: the page is the one whose view fills the screen.
        UIViewController *full = shown;
        while (full.parentViewController && full.view.bounds.size.height < field.window.bounds.size.height * 0.8) full = full.parentViewController;
        SGTrace(@"searchtyping", @"page %@, view %@", NSStringFromClass(full.class), NSStringFromCGRect(full.viewIfLoaded.frame));
        if (full.viewIfLoaded) SGRDumpTreeOnce(@"search typing", full.view, 11);
    });
    return became;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[
        @"_TtC21Browse_BrowsePageImpl24BrowsePageViewController",
        @"_TtC29ListeningActivity_ElementsKit21AdaptiveFaceContainer",
    ]);
}
