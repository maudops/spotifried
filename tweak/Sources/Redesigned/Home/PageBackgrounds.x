// Home's cover background on the other main pages: Search, Your Library (and its folders) and the mod's own settings
// pages each get an SGRAmbientView of the playing song's cover, blurred as much as Home's. Only while Home shows a
// cover (Home → Background: Song's cover or Top pick's cover); with Home's gradient they stay black. Album, playlist
// and artist pages keep their own artwork.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Settings/SGPage.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Home.h"
#import "Redesigned/Kit/SGRWallpaper.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Redesigned/Lucid/LucidPages.h"
#import "Redesigned/Playlist/Playlist.h"
#import "Redesigned/Kit/SGRTermPage.h"

static char kAmbientKey, kListKey;

// The cover (Home's Background is a cover and a song has one), or your photo where its scope reaches (SGRWallpaper.h).
static BOOL wantedOn(SGRWallpaperPlace place) {
    if (SGRLucidTheme() && place == SGRWallpaperPlaceOther) return YES;   // the song's light
    if (!SGRHomeGlassStyle()) return NO;
    NSInteger mode = SGInt(SGRKeyHomeBackground, 0);
    if (mode == SGRBackgroundWallpaper) return SGRWallpaperShowsOn(place);
    return mode != 0 && SGRNowPlayingArtwork(NULL, NULL);
}

static BOOL wanted(void) {
    return wantedOn(SGRWallpaperPlaceHome);
}

static SGRAmbientView *ambientOf(id owner) {
    SGRAmbientView *ambient = objc_getAssociatedObject(owner, &kAmbientKey);
    if (!ambient) {
        ambient = [SGRAmbientView new];
        ambient.followsPlaying = YES;
        objc_setAssociatedObject(owner, &kAmbientKey, ambient, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    ambient.mode = SGRAmbientModeNow();
    ambient.blur = SGInt(SGRKeyHomeBackgroundBlur, 60);
    return ambient;
}

static void stripBase(UIView *view, NSUInteger depth) {
    if (SGIsBaseSurface(view.layer.backgroundColor)) view.layer.backgroundColor = NULL;
    if (depth) for (UIView *sub in view.subviews) stripBase(sub, depth - 1);
}

// Spotify's black between the page and its lists would cover the cover. The lists are marked so their cells are
// cleared as they scroll in (the hook below), without walking every cell from the page.
static void stripList(UIView *list) {
    for (UIView *sub in list.subviews) stripBase(sub, 3);
}

// Library paints its rows black seconds after the page lays out, and clearing the list three levels deep a few times
// after (0.66.5) still left it black until a scroll (screenshot 2026-11-23): the black is somewhere else on the page.
// So the later passes clear the whole page, every level, and log once what they found, and any large opaque view left.
static void deepClear(UIView *view, UIView *ambient, UIView *page, NSMutableArray<NSString *> *found) {
    if (view == ambient) return;
    // the size first: most of a page's views are small, and placing or naming each of them cost every tab change
    CGColorRef color = view.layer.backgroundColor;
    CGSize size = view.bounds.size;
    CGRect frame = color ? [view convertRect:view.bounds toView:page] : (CGRect){CGPointZero, size};
    BOOL large = frame.size.width >= 200 && frame.size.height >= 60;
    // a header that comes after its page (the profile's): dropShades was too early for it
    if (SGRLucidTheme() && frame.size.width >= 300 && [NSStringFromClass(view.class) hasSuffix:@"GradientView"]) view.hidden = YES;
    if (SGIsBaseSurface(color)) {
        view.layer.backgroundColor = NULL;
        if (large) [found addObject:[NSString stringWithFormat:@"cleared %@ %@", NSStringFromClass(view.class), NSStringFromCGRect(frame)]];
    } else if (large && color && CGColorGetAlpha(color) > 0.9) {
        [found addObject:[NSString stringWithFormat:@"left %@ %@ %@", NSStringFromClass(view.class), NSStringFromCGRect(frame), [UIColor colorWithCGColor:color]]];
    }
    for (UIView *sub in view.subviews) deepClear(sub, ambient, page, found);
}

static void clearSoon(UIView *page, UIView *ambient) {
    static char kPendingKey;
    if (objc_getAssociatedObject(page, &kPendingKey)) return;
    objc_setAssociatedObject(page, &kPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakPage = page, *weakAmbient = ambient;
    // ponytail: fixed delays covering Library's load; a hook on the rows' own colour if a slower load outruns them.
    for (NSNumber *delay in @[@0.3, @1.0, @2.5]) {
        BOOL last = delay.doubleValue == 2.5;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIView *strong = weakPage;
            if (!strong) return;
            NSMutableArray<NSString *> *found = [NSMutableArray array];
            deepClear(strong, weakAmbient, strong, found);
            static NSUInteger logged;
            if (found.count && logged++ < 4)
                SGLog(@"page background: %@ after %.1f s: %@", NSStringFromClass(strong.class), delay.doubleValue, [found componentsJoinedByString:@"; "]);
            if (last) objc_setAssociatedObject(strong, &kPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        });
    }
}

static void clearPage(UIView *view, UIView *ambient, NSUInteger depth) {
    if (view == ambient) return;
    if (SGIsBaseSurface(view.layer.backgroundColor)) view.layer.backgroundColor = NULL;
    if ([view isKindOfClass:UICollectionView.class]) {
        objc_setAssociatedObject(view, &kListKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        stripList(view);
        return;
    }
    if (depth) for (UIView *sub in view.subviews) clearPage(sub, ambient, depth - 1);
}

// The soft top edge (Kit/SGREdgeEffect.x) fades a list into its own black under the bar: over the cover it was a
// black band with a line under it at the top of Settings and the mod's pages, the bar and the page themselves clear
// (device log 2026-11-24, "glass title:"). Home goes without it over its cover for the same reason (HomeTopPicks.x).
static void dropTopEdge(UIScrollView *list, BOOL dropped) {
    if (@available(iOS 26.0, *)) {
        if (list.topEdgeEffect.hidden != dropped) list.topEdgeEffect.hidden = dropped;
    }
}

static void dressPage(UIView *page, SGRWallpaperPlace place) {
    SGRAmbientView *ambient = objc_getAssociatedObject(page, &kAmbientKey);
    if (!wantedOn(place)) { [ambient removeFromSuperview]; return; }
    ambient = ambientOf(page);
    [ambient placeInPage:page];
    clearPage(page, ambient, 8);
    clearSoon(page, ambient);
}

// Each cell of a marked list as it lays out: Library paints its rows black once its data comes in, after the list's
// own pass, so rows stayed black until a scroll laid the list out again (device screenshot 2026-11-22).
// The list's own views besides its cells (Library keeps black filler and background views among them) on every pass:
// clearing only the cells left those over the cover (device screenshot 2026-11-23).
%hook UICollectionView
- (void)layoutSubviews {
    %orig;
    if (!objc_getAssociatedObject(self, &kListKey)) return;
    // A list lays out on every frame of a scroll, and walking all it holds three levels deep each frame cost the
    // scroll: while it scrolls only views not stripped yet are walked. Cells strip themselves as they lay out (below)
    // and black painted later is caught as it is painted (the CALayer hook).
    UIScrollView *list = (UIScrollView *)self;
    BOOL scrolling = list.isTracking || list.isDecelerating;
    static char kStrippedKey;
    for (UIView *sub in list.subviews) {
        if (scrolling && objc_getAssociatedObject(sub, &kStrippedKey)) continue;
        stripBase(sub, 3);
        objc_setAssociatedObject(sub, &kStrippedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
%end

// Spotify's black caught as it is painted, so a page with the cover never shows it: the later clears (clearSoon) took
// it off only a second or two after Library opened (owner's report 2026-11-23). A base-surface colour set on a view
// inside a page that has the cover is set as clear instead. Main thread only (layers are painted from others too), and
// never the cover's own view, whose base is that black.
static BOOL insideDressedPage(CALayer *layer) {
    if (![NSThread isMainThread] || ![layer.delegate isKindOfClass:UIView.class]) return NO;
    for (UIView *v = (UIView *)layer.delegate; v; v = v.superview) {
        if ([v isKindOfClass:SGRAmbientView.class]) return NO;
        SGRAmbientView *ambient = objc_getAssociatedObject(v, &kAmbientKey);
        if (ambient) return ambient.superview == v;
    }
    return NO;
}

%hook CALayer
- (void)setBackgroundColor:(CGColorRef)color {
    %orig(SGIsBaseSurface(color) && !SGStyleOwnsColor(self, color) && insideDressedPage(self) ? NULL : color);
}
%end

%hook UICollectionViewCell
- (void)layoutSubviews {
    %orig;
    UIView *list = ((UIView *)self).superview;
    if (list && objc_getAssociatedObject(list, &kListKey)) stripBase((UIView *)self, 3);
}
%end

%hook _TtC21Browse_BrowsePageImpl24BrowsePageViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (view) dressPage(view, SGRWallpaperPlaceSearch);
}
%end

%hook _TtC28YourLibrary_YourLibraryXImpl15YourLibraryView
- (void)layoutSubviews {
    %orig;
    dressPage((UIView *)self, SGRWallpaperPlaceLibrary);
}
%end

%hook _TtC22YourLibrary_FolderImpl10FolderView
- (void)layoutSubviews {
    %orig;
    dressPage((UIView *)self, SGRWallpaperPlaceLibrary);
}
%end

// Spotify's Settings and its pages, behind their glass rows (Redesigned/Menu/SpotifySettings.x).
%hook _TtC21Settings_PlatformImpl26SettingsListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (!view) return;
    dressPage(view, SGRWallpaperPlaceOther);
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UIScrollView.class]) dropTopEdge((UIScrollView *)sub, wantedOn(SGRWallpaperPlaceOther) && !SGRLucidTheme());
    }
}
%end

// The rest of Spotify's pages, the cover behind them too (owner's request, 2026-11-26: "apply the theme to everything").
// Each one the "screens" trace (0.71.4) saw still drawn black; album, playlist and artist pages keep their own art.
// Search's container holds the typing page (recents, autocomplete, its header) as children, so it covers them all.
static NSSet<Class> *otherPages(void) {
    static NSSet<Class> *pages;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableSet<Class> *found = [NSMutableSet set];
        for (NSString *name in @[
            @"Search_FeatureImpl.SearchUIContainerViewControllerImpl",
            @"Recents_RecentsPageImpl.RecentsViewController",
            @"YourUpdates_CommonImpl.NotificationCenterViewController",
            @"Profile_CommonImpl.ProfileViewController",
            @"Profile_CommonImpl.EditProfileViewController",
            @"Profile_CommonImpl.PrivacySettingsViewController",
            @"Campfire_ChatPageImpl.ChatPageViewController",
            @"Campfire_RecentChatsPageImpl.RecentChatsViewController",
            @"Campfire_SharePageImpl.ChatSharePageViewController",
            @"Share_MenuImpl.NativeShareMenuViewController",
            @"AccountSwitching_AddAccountTypeSelectionPageImpl.AddAccountTypeSelectionViewController",
            @"ContextMenu_InternalImpl.ContextMenuViewController",
            @"SubscriptionManagement_YourPremiumPageImpl.YourPremiumViewController",
            @"SubscriptionManagement_PlanOverviewPageImpl.PlanOverviewViewController",
            @"SubscriptionManagement_AvailablePlansPageImpl.AvailablePlansViewController",
        ]) {
            Class page = NSClassFromString(name);
            if (page) [found addObject:page];
            else SGLog(@"page background: %@ not found, left as Spotify draws it", name);
        }
        if (SGRLucidTheme()) for (NSString *name in @[
            @"HighlightsStats_SummaryPageImpl.SummaryViewController",
            @"Browse_GenrePageImpl.GenrePageViewController",
            @"LiveEvents_LiveEventsPageImpl.LiveEventsPageViewController",
            @"HighlightsStats_StatsDetailsPageImpl.StatsDetailsViewController",
            @"AllBoarding_AllBoardingPlatformImpl.ContentPickerViewController",
        ]) {
            Class page = NSClassFromString(name);
            if (page) [found addObject:page];
            else SGLog(@"page background: %@ not found, left as Spotify draws it", name);
        }
        if (SGRLucidTheme()) [found removeObject:NSClassFromString(@"Search_FeatureImpl.SearchUIContainerViewControllerImpl")];   // black, as Search is (LucidSearch.x)
        pages = found;
    });
    return pages;
}

// Asked by -class: a page something observes has a class of KVO's own (NSKVONotifying_..., trace lucid, Mac, 0.102.76), and
// by object_getClass Recents, the stats, the profile and the typing page were never known.
static BOOL isOther(UIViewController *page) {
    return [otherPages() containsObject:page.class];
}

static void dressOther(UIViewController *self) {
    if (!isOther(self)) return;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (!view) return;
    // Search's typing page is Search's.
    SGRWallpaperPlace place = [NSStringFromClass(object_getClass(self)) hasPrefix:@"Search_"] && !SGRLucidTheme() ? SGRWallpaperPlaceSearch : SGRWallpaperPlaceOther;
    dressPage(view, place);
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UIScrollView.class]) dropTopEdge((UIScrollView *)sub, wantedOn(place) && !SGRLucidTheme());   // Lucid's light is near black at the top, as that edge is
    }
}

// The artist and podcast pickers' white search box.
static void dressSearchBar(UISearchBar *bar) {
    static char kDressedKey;
    UITextField *field = bar.searchTextField;
    UIColor *quiet = [UIColor colorWithWhite:1 alpha:0.6];
    // Spotify sets its own words again, dark
    if (![(field.attributedPlaceholder.length ? [field.attributedPlaceholder attributesAtIndex:0 effectiveRange:NULL] : nil)[NSForegroundColorAttributeName] isEqual:quiet] && field.placeholder.length)
        field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:field.placeholder attributes:@{NSForegroundColorAttributeName: quiet}];
    if (objc_getAssociatedObject(bar, &kDressedKey)) return;
    objc_setAssociatedObject(bar, &kDressedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGSize size = CGSizeMake(40, 44);
    UIImage *pane = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithWhite:1 alpha:0.1] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size} cornerRadius:14] fill];
    }];
    [bar setSearchFieldBackgroundImage:[pane resizableImageWithCapInsets:UIEdgeInsetsMake(15, 15, 15, 15)] forState:UIControlStateNormal];
    field.textColor = UIColor.whiteColor;
    field.leftView.tintColor = quiet;
    UIImageView *glass = [field.leftView isKindOfClass:UIImageView.class] ? (UIImageView *)field.leftView : nil;
    glass.image = [glass.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

// What Spotify lays under those pages' tops, black or a colour of its own, over the light. Walked for as the page lays out.
static void dropShades(UIViewController *page) {
    if (!SGRLucidTheme() || !isOther(page)) return;
    SGForEachView(page.viewIfLoaded, ^(UIView *v) {
        if ([v isKindOfClass:UISearchBar.class]) dressSearchBar((UISearchBar *)v);
        NSString *kind = NSStringFromClass(v.class);
        if ([kind hasSuffix:@"SearchBarView"] && [v.superview.accessibilityIdentifier containsString:@"Cancel"]) v.hidden = YES;   // the word alone
        if (![kind hasSuffix:@"GradientView"]) return;
        CGFloat wide = v.bounds.size.width;
        if (wide >= 300 || wide == 0) v.hidden = YES;
    });
}

// What holds a pushed page while it loads is black, and Spotify fades the page in over it: each came in as a black page
// (film recentsopen, Mac, 0.102.76). In Lucid the light is there from the first frame. A tab's own has its own way in.
static UIImage *tappedCover(void);
static UIView *loadingBackdrop(void);
static NSString *sg_opening;   // what the last link opened

// Gone once the page itself is over it; a slow one keeps it until then.
static void dropTapped(UIView *hero, __weak UIViewController *loader, NSInteger tries) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (tries < 25 && loader && !loader.childViewControllers.count) dropTapped(hero, loader, tries + 1);
        else [hero removeFromSuperview];
    });
}

static void lightLoader(UIViewController *loader) {
    if (SGRPageDrawn() || loader.navigationController.viewControllers.count < 2) return;
    if (![NSStringFromClass(loader.class) hasPrefix:@"Tome_PageTemplateImpl.LoadableTemplate"] && ![NSStringFromClass(loader.class) hasPrefix:@"Tome_PageLoaderViewImpl.SPTMusicClientPageLoader"]) return;
    UIView *page = loader.viewIfLoaded;
    if (!SGRLucidTheme()) {   // the other themes: a playlist's, in the tapped cover and its colour
        static char kTappedKey;
        if (!page || objc_getAssociatedObject(loader, &kTappedKey) || SGStyleLaunchColor(@"PageField", @"background-color")) return;
        UIImage *cover = [sg_opening containsString:@":playlist:"] ? tappedCover() : nil;
        if (!cover) return;
        objc_setAssociatedObject(loader, &kTappedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *under = loadingBackdrop() ?: [UIView new];
        under.frame = page.bounds;
        under.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [page insertSubview:under atIndex:0];
        SGRPlaylistShowTapped(under, cover);
        dropTapped(under, loader, 0);
        return;
    }
    SGRAmbientView *light = ambientOf(loader);   // held by the controller, so the view is not taken for a dressed page
    if (light.superview == loader.viewIfLoaded) return;
    [light placeInPage:loader.viewIfLoaded];
    [light layoutIfNeeded];
    // A playlist's has the cover that was tapped, where the page will have it: the page slides in with it (film openk2, Mac).
    UIImage *cover = [sg_opening containsString:@":playlist:"] ? tappedCover() : nil;
    SGTrace(@"reveal", @"loading page for %@, %@", sg_opening, cover ? @"the tapped cover on it" : @"no cover");
    if (!cover) return;
    UIView *hero = SGRPlaylistShowTapped(loader.view, cover);
    [loader.view insertSubview:hero aboveSubview:light];
    dropTapped(hero, loader, 0);
}

%hook UIViewController
- (void)viewDidLayoutSubviews {
    %orig;
    dressOther((UIViewController *)self);
    dropShades((UIViewController *)self);
}
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    lightLoader((UIViewController *)self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    dropShades((UIViewController *)self);
}
%end

// The mod's pages: the cover as the table's background view, which holds still while the rows scroll; the rows are
// already translucent glass (Settings/SGPageStyle.m). Spotify's navigation bar painted the top of them black over
// the cover (owner's screenshot 2026-11-24): it goes clear, the title on glass to keep it legible.
%hook SGPage
- (void)viewDidLoad {
    %orig;
    SGRGlassTitle((UIViewController *)self);
}
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UITableView *table = ((UITableViewController *)self).tableView;
    BOOL shown = wantedOn(SGRWallpaperPlaceOther);
    table.backgroundView = shown ? ambientOf(self) : nil;
    dropTopEdge(table, shown);
    SGRGlassTitle((UIViewController *)self);
}
// The top stayed black over the cover after the bar went clear and the page was asked under it (owner's report
// 2026-11-24): what covers it is logged once the page is on screen, the bar and the stack's top views.
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    static BOOL logged;
    UIViewController *page = (UIViewController *)self;
    UINavigationController *nav = page.navigationController;
    if (logged || !nav) return;
    logged = YES;
    UINavigationBar *bar = nav.navigationBar;
    SGLog(@"glass title: bar %@ %@ translucent %d background %@ tint %@ hidden %d; page %@ %@ extended %d, parent %@; stack %@ %@ background %@",
          NSStringFromClass(bar.class), NSStringFromCGRect(bar.frame), bar.translucent, bar.backgroundColor, bar.barTintColor, bar.hidden,
          NSStringFromClass(page.class), NSStringFromCGRect([page.view convertRect:page.view.bounds toView:nil]),
          page.extendedLayoutIncludesOpaqueBars, NSStringFromClass(page.parentViewController.class),
          NSStringFromClass(nav.class), NSStringFromCGRect(nav.view.frame), nav.view.backgroundColor);
    SGRDumpTreeOnce(@"mod page bar", bar, 6);
    SGRDumpTreeOnce(@"mod page stack", nav.view, 4);
}
%end

// The strip under the tab bar: Spotify's NavigationUI_TabBarImpl.TabBarGradientView, the bottom 219 pt of the tab
// container, fades the pages to black under its bar, and the glass bar sat on that black (owner's screenshot and
// log, 2026-11-24: the pages themselves run the whole screen). Gone while the pages show the cover; the glass bar's
// own fade (Navbar's bottom gradient) still darkens under it. Held on the view itself: taken off on the container's
// layout passes (0.66.9) it came back black whenever Spotify showed it again between them (owner's report
// 2026-11-24). Whatever alpha Spotify asks for while the cover shows is taken as 0.
%hook _TtC23NavigationUI_TabBarImpl18TabBarGradientView
- (void)setAlpha:(CGFloat)alpha {
    %orig(wanted() ? 0 : alpha);
}
- (void)didMoveToWindow {
    %orig;
    if (wanted()) [(UIView *)self setAlpha:0];
}
- (void)layoutSubviews {
    %orig;
    if (wanted() && ((UIView *)self).alpha != 0) [(UIView *)self setAlpha:0];
}
%end

#pragma mark - what a playlist, album or artist page shows while it loads (Kit/SGRReveal.h)

// The last tap: what was under the finger, and when. A page opened by one takes its colour from the cover tapped.
static __weak UIView *sg_tapped;
static CFTimeInterval sg_tappedAt, sg_touchedAt;   // sg_touchedAt: any finger, moving too
CFTimeInterval SGRSinceTouch(void) { return CACurrentMediaTime() - sg_touchedAt; }
static const CFTimeInterval kTapOpens = 1.5;
static const CGFloat kMinTappedCover = 40;

%hook SPTURISchemeDispatcher
- (BOOL)handleURI:(NSURL *)uri context:(id)context {
    sg_opening = [uri isKindOfClass:NSURL.class] ? uri.absoluteString : nil;
    return %orig;
}
%end

%hook UIWindow
- (void)sendEvent:(UIEvent *)event {
    if (event.type == UIEventTypeTouches) {
        sg_touchedAt = CACurrentMediaTime();
        for (UITouch *touch in event.allTouches) {
            if (touch.phase != UITouchPhaseEnded) continue;
            sg_tapped = touch.view;
            sg_tappedAt = CACurrentMediaTime();
        }
    }
    %orig;
}
%end

// The largest picture in the nearest view around the tap that has one, no further out than the list it is in.
static UIImage *tappedCover(void) {
    if (CACurrentMediaTime() - sg_tappedAt > kTapOpens) return nil;
    // Liked Songs has no cover on its page, whatever its tile shows
    NSString *liked = SGRLucidTheme() ? SGRLucidLikedName() : nil;
    for (UIView *v = sg_tapped; liked && v && ![v isKindOfClass:UIScrollView.class]; v = v.superview) if ([v.accessibilityLabel hasPrefix:liked]) return nil;
    for (UIView *v = sg_tapped; v && ![v isKindOfClass:UIScrollView.class] && ![v isKindOfClass:UIWindow.class]; v = v.superview) {
        __block UIImage *cover = nil;
        __block CGFloat widest = kMinTappedCover - 1;
        SGForEachView(v, ^(UIView *sub) {
            if (![sub isKindOfClass:UIImageView.class] || sub.bounds.size.width <= widest || sub.bounds.size.height < kMinTappedCover) return;
            UIImage *image = ((UIImageView *)sub).image;
            if (!image.CGImage) return;
            widest = sub.bounds.size.width;
            cover = image;
        });
        if (cover) return SGRIsHeart(cover) ? nil : cover;
    }
    return nil;
}

// The background chosen for the app where it is a cover or a photo; else the page's own colour, read off the cover
// tapped, so the page is already in it as it opens.
static UIView *loadingBackdrop(void) {
    NSString *since = sg_tappedAt ? [NSString stringWithFormat:@"%.2f s after the tap", CACurrentMediaTime() - sg_tappedAt] : @"no tap";
    if (wantedOn(SGRWallpaperPlaceOther) && !SGRLucidTheme()) {   // Lucid lights a playlist by its own cover
        SGTrace(@"reveal", @"curtain up %@, over the app's background", since);
        SGRAmbientView *ambient = [SGRAmbientView new];
        ambient.followsPlaying = YES;
        ambient.mode = SGRAmbientModeNow();
        ambient.blur = SGInt(SGRKeyHomeBackgroundBlur, 60);
        [ambient refresh];
        return ambient;
    }
    // A theme that fixes the page's colour (PageField, Terminal's paper) is in it from the first frame: the cover's colour
    // flashed for a moment before the page drew in the theme's (owner, 2026-12-11).
    UIColor *fixed = SGStyleLaunchColor(@"PageField", @"background-color");
    if (fixed) {
        SGTrace(@"reveal", @"curtain up %@, in the theme's page colour", since);
        UIView *plain = [UIView new];
        plain.backgroundColor = fixed;
        return plain;
    }
    UIImage *cover = tappedCover();
    SGTrace(@"reveal", @"curtain up %@, %@", since, cover ? @"in the tapped cover's colour" : @"no cover found, the theme's background");
    if (!cover && SGRLucidTheme()) {   // Liked Songs: in the light the page has, not black
        SGRAmbientView *ambient = [SGRAmbientView new];
        ambient.followsPlaying = YES;
        ambient.mode = SGRAmbientModeNow();
        ambient.blur = SGInt(SGRKeyHomeBackgroundBlur, 60);
        [ambient refresh];
        return ambient;
    }
    if (!cover) return nil;
    SGRArtworkField *field = [[SGRArtworkField alloc] initWithFrame:CGRectZero];
    [field setArtwork:cover identity:nil animated:NO];
    return field;
}

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRRevealBackdrop = loadingBackdrop;
    SGRRevealTapped = tappedCover;
    SGRequireClasses(@[@"_TtC23NavigationUI_TabBarImpl18TabBarGradientView"]);
}
