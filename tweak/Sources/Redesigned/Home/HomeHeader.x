// Home redesign: the header the way the Music app has it. The filter pills (All, Music, Podcasts) go and
// a large title takes their place beside the avatar, which keeps the leading edge the way the Library
// header has it; the scrim Spotify lays behind the header goes too, the soft scroll edge (Kit/SGREdgeEffect.x)
// being what keeps the title clear of the page scrolling under it, as on every other redesigned page.
//
// Tree (9.1.90, recorded 2026-10-26): FunkisViewController's view holds a 402x112 UIView around
// Reprise_LiquidGlassKit LiquidGlass.GradientView (the scrim) and, at {0, 62}, an
// ElementView<HomeHeaderElement> 402x50 holding HomeHeaderView > UIStackView {0, 8} 402x34 of two arranged
// views and the avatar's button: from 9.1.90 the side drawer button (id=Components.UI.SideDrawerButton,
// a11y "Your profile and settings") is a LegacyUI_ECMCoreKit EncoreButton 32x34 that carries the pulse,
// the photo and the badge inside it, all its own; Spotify renamed its class from AdaptiveFaceContainer,
// so the avatar is found by its identifier. The second arranged view is
// LiquidGlass.LeadingFadeMaskView {48, 1} 354x32 around Home_PillUIKit.PillScrollView.
//
// The avatar sits at the leading edge by the stack's layout direction rather than by a frame of ours. Left
// to right, the stack lays its first view out at the leading edge itself on every pass, whatever width the
// button takes when friends listening show inside it; its margin, 16pt, is the one Spotify gives the header
// in a left to right language. The pills stay in the stack with no alpha rather than hidden, the way the
// redesign takes any view out of a stack Spotify arranges (Kit/SGRRestyle.h).
//
// The title is Spotify's own name for the tab, read off its tab bar item (id=TabBar.Item.Home, 10.txt:3100),
// so it follows the app's language.
#import "Redesigned/Lucid/SGRLucid.h"
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/Lucid/LucidTabs.h"
#import "Home.h"

// Tries at finding the tab's name before settling for the English one: a miss walks the window.
static const NSUInteger kTitleTries = 8;

static char kTitleKey, kTabKey, kStackWatchedKey, kLayoutKey;
static __weak UILabel *sg_title;
static __weak UIView *sg_face;
static UIVisualEffectView *sg_bar;
static CAGradientLayer *sg_barMask, *sg_barTint;
static CGFloat sg_scrollProgress;
// How far the page scrolls before the big title and the avatar are gone and the bar is fully in.
static const CGFloat kFadeDistance = 48;
static NSString *sg_tabName;

static void vanish(UIView *view) {
    if (!view) return;
    if (view.alpha != 0) view.alpha = 0;
    view.userInteractionEnabled = NO;
    view.accessibilityElementsHidden = YES;
}

static UIView *childNamed(UIView *host, NSString *marker) {
    for (UIView *sub in host.subviews) {
        if ([NSStringFromClass(sub.class) containsString:marker]) return sub;
    }
    return nil;
}

static NSString *tabName(UIWindow *window) {
    if (sg_tabName || !window) return sg_tabName ?: @"Home";
    static NSUInteger tries;
    if (tries >= kTitleTries) return @"Home";
    tries++;
    UIView *item = SGRFindByIdentifier(window, @"TabBar.Item.Home", &kTabKey);
    __block NSString *name = nil;
    if (item) SGForEachView(item, ^(UIView *v) {
        if (!name && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) name = ((UILabel *)v).text;
    });
    if (!name) {
        if (tries == kTitleTries) SGLog(@"redesign home: the Home tab's name not found, the title stays English");
        return @"Home";
    }
    sg_tabName = [name copy];
    SGLog(@"redesign home: title \"%@\" from the tab bar", sg_tabName);
    return sg_tabName;
}

static UILabel *titleIn(UIView *header) {
    UILabel *title = objc_getAssociatedObject(header, &kTitleKey);
    if (!title) {
        title = [UILabel new];
        title.textColor = SGRPrimary();
        title.accessibilityTraits = UIAccessibilityTraitHeader;
        title.adjustsFontSizeToFitWidth = YES;
        title.minimumScaleFactor = 0.6;
        title.userInteractionEnabled = NO;
        objc_setAssociatedObject(header, &kTitleKey, title, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (title.superview != header) [header addSubview:title];
    return title;
}

// The header's views, found once: the page lays out again as it appears, and the walk names classes.
static __weak UIView *sg_header;
static __weak UIStackView *sg_stack;
static __weak UIView *sg_scrim;
// The Home page's view: album, artist and playlist lists are the same class and must not drive Home's header.
static __weak UIView *sg_homePage;

static BOOL findHeader(UIView *view) {
    if (sg_stack && [sg_stack isDescendantOfView:view]) return YES;
    sg_stack = nil;
    sg_scrim = nil;
    for (UIView *wrapper in view.subviews) {
        UIView *scrim = childNamed(wrapper, @"GradientView");
        if (scrim) sg_scrim = scrim;
    }
    UIView *header = childNamed(childNamed(view, @"HomeHeaderElement"), @"HomeHeaderView");
    for (UIView *sub in header.subviews) {
        if ([sub isKindOfClass:UIStackView.class]) sg_stack = (UIStackView *)sub;
    }
    sg_header = header;
    if (sg_stack) return YES;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign home: header stack not found, header left as Spotify's"); });
    return NO;
}

static UIVisualEffectView *barIn(UIView *wrapper) {
    if (!sg_bar) {
        // Reduce Transparency draws the material as an opaque grey, a solid band over the cover with nothing in it
        // (tree and screenshot of 2026-12-05): there the bar is its black fade alone. Read once, like the rest.
        UIBlurEffect *blur = UIAccessibilityIsReduceTransparencyEnabled() ? nil : [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        sg_bar = [[UIVisualEffectView alloc] initWithEffect:blur];
        sg_bar.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        sg_bar.userInteractionEnabled = NO;
        sg_bar.accessibilityElementsHidden = YES;
        sg_bar.alpha = 0;
        sg_barMask = [CAGradientLayer layer];
        sg_barMask.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        sg_barMask.locations = @[@0, @0.45, @1];
        sg_bar.layer.mask = sg_barMask;
        sg_barTint = [CAGradientLayer layer];
        BOOL light = SGRLucidTheme();   // its page is lit to the top: a black band there cut it off
        sg_barTint.colors = @[(id)[UIColor colorWithWhite:0 alpha:light ? 0.5 : 0.92].CGColor, (id)[UIColor colorWithWhite:0 alpha:light ? 0.28 : 0.55].CGColor,
                              (id)[UIColor colorWithWhite:0 alpha:0].CGColor];
        sg_barTint.locations = @[@0, @0.5, @1];
        [sg_bar.contentView.layer addSublayer:sg_barTint];
    }
    return sg_bar;
}

// HomeView { -sg-scroll-edge: none }: no glass bar fading in and no soft scroll edge, the page runs to the top of the
// screen while the title and the avatar still fade out (Amp '97, the owner's ask 2026-11-29).
static BOOL plainTop(void) {
    static int answer = -1;
    if (answer < 0) {
        NSArray *v = SGStyleLaunchValue(@"HomeView", @"-sg-scroll-edge");
        answer = v.count == 1 && [v[0] isEqualToString:@"none"];
    }
    return answer == 1;
}

// Scrolled down: the big title and the avatar fade away and a dark glass gradient takes the top of the screen.
static void applyScroll(UIScrollView *list) {
    CGFloat p = (list.contentOffset.y + list.adjustedContentInset.top) / kFadeDistance;
    p = MAX(0, MIN(1, p));
    sg_scrollProgress = p;
    CGFloat barAlpha = plainTop() ? 0 : p;
    if (sg_bar && sg_bar.alpha != barAlpha) sg_bar.alpha = barAlpha;
    if (plainTop()) {
        if (@available(iOS 26.0, *)) {
            if (!list.topEdgeEffect.hidden) list.topEdgeEffect.hidden = YES;
        }
    }
    if (SGRDeckTheme() && SGFlag(SGRKeyHomeTitle, YES)) {   // the window's bar goes up with the page, whole (HomeDeck.x)
        if (sg_header) SGRHomeDeckHeaderScrolled(sg_header, list.contentOffset.y + list.adjustedContentInset.top);
        return;
    }
    if (sg_title && sg_title.alpha != 1 - p) sg_title.alpha = 1 - p;
    if (sg_face) {
        BOOL visible = SGFlag(SGRKeyNavbarProfilePhoto, YES);
        CGFloat alpha = visible ? 1 - p : 0;
        if (sg_face.alpha != alpha) sg_face.alpha = alpha;
        sg_face.userInteractionEnabled = visible && p < 0.5;
        sg_face.accessibilityElementsHidden = !visible;
    }
}

void SGRHomeProfilePhotoPreferenceChanged(void) {
    if (!sg_face) return;
    BOOL visible = SGFlag(SGRKeyNavbarProfilePhoto, YES);
    sg_face.alpha = visible ? 1 - sg_scrollProgress : 0;
    sg_face.userInteractionEnabled = visible && sg_scrollProgress < 0.5;
    sg_face.accessibilityElementsHidden = !visible;
}

static char kPlateKey;

// The pill row (LiquidGlass.LeadingFadeMaskView around Home_PillUIKit.PillScrollView): the plates stand out above and
// below Spotify's chips, so the row's fade mask grows and its scroll view stops clipping. The chips themselves are
// styled from their own class's layout pass (stylePill, below).
static void glassPills(UIView *pills) {
    if (pills.bounds.size.width < 1) return;
    CGFloat grow = (SGRPillHeight - pills.bounds.size.height) / 2 + 1;
    CGRect tall = CGRectInset(pills.bounds, 0, -MAX(0, grow));
    if (pills.layer.mask && !CGRectEqualToRect(pills.layer.mask.frame, tall)) pills.layer.mask.frame = tall;
    if (pills.maskView && !CGRectEqualToRect(pills.maskView.frame, tall)) pills.maskView.frame = tall;
    SGForEachView(pills, ^(UIView *v) {
        if ([v isKindOfClass:UIScrollView.class] && v.clipsToBounds) v.clipsToBounds = NO;
    });
    SGRDumpTreeOnce(@"home pills", pills, 7);
}

// The selected pill takes the accent (Kit/SGRAccent.h: a colour of the owner's, or the song's, owner's request
// 2026-11-24; it took the cover's alone from 2026-11-23), as a light shade of it like the mint it replaces, so Spotify's
// dark label on it stays legible.
static UIColor *sg_pillTint;
static NSHashTable<UIView *> *sg_pills;
static const CGFloat kPillSaturationMin = 0.22, kPillSaturationMax = 0.50, kPillBrightness = 0.92;

static UIColor *pillShadeOf(UIColor *color) {
    CGFloat h = 0, s = 0, v = 0, a = 1;
    if (![color getHue:&h saturation:&s brightness:&v alpha:&a]) return nil;
    // A grey cover stays a light grey rather than taking a hue it does not have.
    CGFloat saturation = s < 0.08 ? s : MIN(kPillSaturationMax, MAX(kPillSaturationMin, s * 0.6));
    return [UIColor colorWithHue:h saturation:saturation brightness:kPillBrightness alpha:1];
}

static void stylePill(UIView *pill);

static void refreshPillTint(void) {
    UIColor *tint = pillShadeOf(SGRAccent());
    if (!tint) return;
    sg_pillTint = tint;
    for (UIView *pill in sg_pills.allObjects) stylePill(pill);
}

// One Home_PillUIKit.PillView: a 42pt glass plate as wide as it, the cover's shade (mint before one is read) when
// selected, its label 13pt semibold. Selection is read off Spotify's own label colour (dark on its selected chip), which
// this code never sets.
static void stylePill(UIView *pill) {
    __block UILabel *label = nil;
    SGForEachView(pill, ^(UIView *v) {
        if (!label && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) label = (UILabel *)v;
    });
    CGSize size = pill.bounds.size;
    if (!label || size.height < 1) return;
    CGFloat r = 1, g = 1, b = 1;
    [label.textColor getRed:&r green:&g blue:&b alpha:NULL];
    BOOL selected = 0.3 * r + 0.59 * g + 0.11 * b < 0.5;
    if (pill.layer.backgroundColor) pill.layer.backgroundColor = NULL;
    if (pill.clipsToBounds) pill.clipsToBounds = NO;
    // Spotify's own chip, drawn by views that do not hold the label (its glass, the selection animation, the stroke,
    // a black backing), gives way to the plate. Its glass takes no alpha: at alpha 0 it went on drawing, a white
    // shape beside the selected pill and a second edge around the others (screenshot 2026-11-22). So the glass loses
    // its effect, and an empty mask hides each of these views whatever Spotify sets on them afterwards.
    for (UIView *sub in pill.subviews) {
        if ([label isDescendantOfView:sub]) continue;
        if (sub.alpha != 0) sub.alpha = 0;
        SGForEachView(sub, ^(UIView *v) {
            if ([v isKindOfClass:UIVisualEffectView.class] && ((UIVisualEffectView *)v).effect) ((UIVisualEffectView *)v).effect = nil;
        });
        if (!sub.layer.mask) sub.layer.mask = [CALayer layer];
    }
    CALayer *plate = objc_getAssociatedObject(pill, &kPlateKey);
    if (!plate) {
        plate = [CALayer layer];
        objc_setAssociatedObject(pill, &kPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (plate.superlayer != pill.layer) [pill.layer insertSublayer:plate atIndex:0];
    // As wide as Spotify's pill and taller: centred on the text and widened past the pill, plates ran into their
    // neighbours, and the selected one sat off the pill.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    plate.frame = CGRectMake(0, (size.height - SGRPillHeight) / 2, size.width, SGRPillHeight);
    SGRStylePill(plate, selected);
    if (selected && sg_pillTint) plate.backgroundColor = sg_pillTint.CGColor;
    [CATransaction commit];
    if (!sg_pills) sg_pills = [NSHashTable weakObjectsHashTable];
    [sg_pills addObject:pill];
    UIFont *font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    if (![label.font isEqual:font]) label.font = font;
    CGFloat alpha = selected ? 1 : 0.72;
    if (label.alpha != alpha) label.alpha = alpha;
    SGRDumpTreeOnce(@"home pill", pill, 6);
}

static void layoutHeader(UIViewController *page) {
    UIView *view = page.viewIfLoaded;
    if (!view || !findHeader(view)) return;
    if ([objc_getAssociatedObject(page, &kLayoutKey) boolValue]) return;
    objc_setAssociatedObject(page, &kLayoutKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *header = sg_header;
    UIStackView *stack = sg_stack;
    __weak UIViewController *weakPage = page;
    if (!objc_getAssociatedObject(stack, &kStackWatchedKey)) {
        objc_setAssociatedObject(stack, &kStackWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRObserveLayout(stack, ^(UIView *laidOut) {
            UIViewController *owner = weakPage;
            if (owner && [laidOut isDescendantOfView:owner.viewIfLoaded]) layoutHeader(owner);
        });
        // The stack can be moved to its place after its own pass, and the title stood 26 pt too high (the phone, 2026-12-10).
        if ((SGRAppleTheme() || SGRLucidTheme())) SGRObserveLayout(header, ^(UIView *laidOut) {
            UIViewController *owner = weakPage;
            if (owner && [laidOut isDescendantOfView:owner.viewIfLoaded]) layoutHeader(owner);
        });
    }
    // Alpha alone was not enough: Spotify fades the scrim back in from the scroll offset. It sits in a plain wrapper,
    // not a stack, so hidden is safe here, the way the native look hides it (Native/Home/HomeGradient.x).
    vanish(sg_scrim);
    if (sg_scrim && !sg_scrim.hidden) sg_scrim.hidden = YES;
    sg_homePage = view;

    // The avatar by its side drawer button's id: Spotify renamed the button's class from
    // AdaptiveFaceContainer in 9.1.90, and the id (a11y "Your profile and settings") is Spotify's own.
    UIView *face = SGRFindByIdentifier(stack, @"Components.UI.SideDrawerButton", nil);
    // Everything else in the stack goes; a part that holds the avatar stays. With the title off the pills stay, as glass.
    BOOL showTitle = SGFlag(SGRKeyHomeTitle, YES);
    for (UIView *part in stack.arrangedSubviews) {
        if (face && [face isDescendantOfView:part]) continue;
        if (showTitle) vanish(part);
        else glassPills(part);
    }
    SGRNavbarSetProfilePhotoVisible(face);
    // Apple Music has the picture at the far end and the title on the margin.
    UISemanticContentAttribute way = SGRAppleTheme() ? UISemanticContentAttributeForceRightToLeft : UISemanticContentAttributeForceLeftToRight;
    if (stack.semanticContentAttribute != way) {
        stack.semanticContentAttribute = way;
        [stack setNeedsLayout];
    }
    [stack layoutIfNeeded];

    // Off (Appearance > Home title), the header keeps the avatar and the pills: no title and no bar behind it.
    CGRect frame = CGRectZero;
    BOOL deck = showTitle && SGRDeckTheme();
    if (deck) SGRHomeDeckHeader(header, face, SGStyleLaunchTransform(@"PageTitle", tabName(header.window)));
    else if (showTitle) {
        UILabel *title = titleIn(header);
        NSString *text = tabName(header.window);
        if (![title.text isEqualToString:SGStyleLaunchTransform(@"PageTitle", text)]) {
            title.text = SGStyleLaunchTransform(@"PageTitle", text);
            title.accessibilityLabel = text;
        }
        UIFont *font = SGStyleLaunchFont(@"PageTitle", SGRFont(UIFontTextStyleLargeTitle, UIFontWeightBold, UIContentSizeCategoryLarge));
        if (![title.font isEqual:font]) title.font = font;
        if (!title.accessibilityIdentifier) title.accessibilityIdentifier = @"SGR.PageTitle";

        // The avatar keeps the leading edge, as in the Library header; the title starts after it.
        CGFloat leading = face ? CGRectGetMaxX(SGFrameIn(face, header)) + SGRGrid : SGRSideMargin, end = header.bounds.size.width - SGRSideMargin;
        if ((SGRAppleTheme() || SGRLucidTheme())) {
            if (face) end = CGRectGetMinX(SGFrameIn(face, header)) - SGRGrid;
            leading = SGRSideMargin;
        }
        CGFloat height = ceil(font.lineHeight);
        frame = CGRectMake(leading, round(CGRectGetMidY(stack.frame) - height / 2), MAX(0, end - leading), height);
        if (!CGRectEqualToRect(title.frame, frame)) title.frame = frame;

        sg_title = title;
    }
    if (SGRLucidTheme()) {   // at the content's edge over the cover, and no title: the name is the cover's
        sg_title.hidden = YES;
        UIView *shell = face.superview;
        if (shell) {   // by the header, which the side menu moves aside with the page: by the window it ran off the screen
            CGPoint at = [shell convertPoint:face.center toView:header];
            CGAffineTransform move = CGAffineTransformMakeTranslation(SGRLucidPageIn + 16 - at.x, 0);
            if (!CGAffineTransformEqualToTransform(face.transform, move)) face.transform = move;
        }
    }
    sg_face = face;
    UIView *wrapper = header.superview;
    if (showTitle && !deck && wrapper && SGRHomeGlassStyle()) {
        UIVisualEffectView *bar = barIn(wrapper);
        CGFloat bottom = CGRectGetMaxY([header convertRect:header.bounds toView:view]) + 28;
        CGRect barFrame = [view convertRect:CGRectMake(0, 0, view.bounds.size.width, bottom) toView:wrapper];
        if (bar.superview != wrapper) [wrapper insertSubview:bar belowSubview:header];
        if (!CGRectEqualToRect(bar.frame, barFrame)) bar.frame = barFrame;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        sg_barMask.frame = bar.bounds;
        sg_barTint.frame = bar.bounds;
        [CATransaction commit];
    }

    static BOOL logged;
    if (!logged && header.window && (frame.size.width > 0 || !showTitle) && header.bounds.size.height > 0) {
        logged = YES;
        SGLog(@"redesign home: header %@, avatar %@ in the stack %@, title %@, scrim %@", NSStringFromCGRect(header.frame),
              face ? NSStringFromCGRect(face.frame) : @"not found", NSStringFromCGRect(stack.frame), NSStringFromCGRect(frame),
              sg_scrim ? @"found" : @"not found");
    }
    objc_setAssociatedObject(page, &kLayoutKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// The page's own list is the one collection view with no other inside which it sits: the shelves are nested in it.
%hook _TtC16Home_CarouselKit29TouchCancellingCollectionView
- (void)layoutSubviews {
    %orig;
    UIScrollView *list = (UIScrollView *)self;
    // A plain top has no bar (Glass Home off never makes one) but still fades the title and hides the scroll edge.
    if (list.bounds.size.height < 300 || (!sg_bar && !plainTop()) || !sg_homePage || ![list isDescendantOfView:sg_homePage]) return;
    for (UIView *v = list.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) return;
    }
    applyScroll(list);
}
%end

%hook _TtC14Home_PillUIKit8PillView
- (void)layoutSubviews {
    %orig;
    if (!SGFlag(SGRKeyHomeTitle, YES)) stylePill((UIView *)self);
}
%end

%hook _TtC19Home_FunkisPageImpl20FunkisViewController
- (void)viewDidLayoutSubviews {
    %orig;
    CFTimeInterval began = SGRHomeProbeBegin();
    layoutHeader((UIViewController *)self);
    SGRHomeProbeEnd(SGRHomeProbeHeader, began);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    %orig;
    [((UIViewController *)self).viewIfLoaded setNeedsLayout];
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    [NSNotificationCenter.defaultCenter addObserverForName:SGRAccentDidChangeNotification object:nil
                                                      queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        refreshPillTint();
    }];
    dispatch_async(dispatch_get_main_queue(), ^{ refreshPillTint(); });
    %init;
    SGRequireClasses(@[
        @"_TtC19Home_FunkisPageImpl20FunkisViewController",
        @"_TtC16Home_CarouselKit29TouchCancellingCollectionView",
        @"_TtC14Home_PillUIKit8PillView",
    ]);
}
