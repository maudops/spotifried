#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Settings/SGModPage.h"
#import "Native/Home/Home.h"
#import "Shared/AdBlock/AdBlock.h"
#import "Shared/Player/PlayerSettings.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Artist/Artist.h"
#import "Shared/AudioEffects/AudioEffectsPage.h"
#import "Shared/LiveActivity/LiveActivity.h"
#import "Shared/HeadGestures/HeadGestures.h"
#import "Shared/Declutter/Declutter.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/LocalFiles/LocalSongs.h"
#import "Shared/Scrobble/Scrobble.h"
#import "Shared/Trash/Trash.h"
#import "Shared/Jam/Jam.h"
#import "App/About/About.h"
#import "Pages.h"
#import "Core/SGThemeOptions.h"
#import "Themes/Themes.h"
#import "Shared/HomeArrange/HomeArrange.h"
#import "SettingsSearch.h"
#import "Shared/Gestures/Gestures.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Kit/SGRTokens.h"

static const CGFloat kRowHeight = 56;
static char kRowKey, kInsetKey;

static SGModRow *pageRow(NSString *title, NSString *subtitle, NSString *symbol, UIViewController *(^page)(void)) {
    SGModRow *row = SGWithSymbol(SGPageRow(title, page), symbol);
    row.subtitle = subtitle;
    return row;
}

static SGModRow *tiled(uint32_t rgb, SGModRow *row) {
    row.tile = SGTColour(rgb, 1);
    return row;
}

static SGModRow *trashRow(void) {
    SGModRow *row = pageRow(@"Trash bin", @"Songs, albums and playlists never to play", @"trash", ^UIViewController *{ return SGTrashPage(); });
    row.value = ^NSString *{ NSUInteger count = SGTrashItems().count; return count ? @(count).stringValue : nil; };
    return row;
}

// What the mod can do beyond the look, for the rows the root has no room for.
static UIViewController *featuresPage(void) {
    SGModRow *blocked = SGWithSymbol(SGBlockedArtistsRow(), @"person.crop.circle.badge.xmark");
    blocked.subtitle = @"Skip artists you never want to hear";
    SGModRow *songs = pageRow(@"Your songs", @"Import your own music into Local Files", @"music.note.list", ^UIViewController *{ return SGLocalSongsPage(); });
    songs.value = ^NSString *{
        NSUInteger count = SGLocalSongFiles().count;
        return count ? [NSString stringWithFormat:@"%lu", (unsigned long)count] : nil;
    };
    SGModRow *scrobbling = pageRow(@"Scrobbling", @"Last.fm and ListenBrainz", @"dot.radiowaves.left.and.right", ^UIViewController *{ return SGScrobblePage(); });
    scrobbling.value = ^NSString *{
        NSInteger on = SGScrobbleServiceOn(SGScrobbleLastFM) + SGScrobbleServiceOn(SGScrobbleListenBrainz);
        return on ? [NSString stringWithFormat:@"%ld on", (long)on] : @"Off";
    };
    SGModRow *jam = pageRow(@"Web Jam", @"The same song at the same moment", @"person.2.wave.2", ^UIViewController *{ return SGJamPage(); });
    jam.visible = ^BOOL { return SGJamHasServer(); };
    jam.value = ^NSString *{ return SGJamCurrentPhase() == SGJamOff ? nil : @"On"; };
    return [[SGModPage alloc] initWithTitle:@"More features" intro:nil sections:@[
        SGSection(@"Skip for me", @[tiled(0xFF3B30, blocked), tiled(0x8E8E93, trashRow())]),
        SGSection(@"With friends", @[tiled(0x34A853, jam)]),   // not in a build without a relay
        SGSection(@"Your music", @[
            tiled(0xFF9500, songs), tiled(0xD51007, scrobbling),
            tiled(0x30B0C7, pageRow(@"Listening stats", @"What you play, counted on this iPhone", @"chart.bar", ^UIViewController *{ return SGListeningStatsPage(); })),
        ]),
        SGSection(@"Touch and move", @[
            tiled(0x636366, pageRow(@"AirPods gestures", @"Nod to control playback", @"airpods.pro", ^UIViewController *{ return SGHeadGesturesSettingsPage(); })),
            tiled(0xFF2D55, pageRow(@"Vibrations", @"Haptics with the music", @"iphone.radiowaves.left.and.right", ^UIViewController *{ return SGVibrationsSettingsPage(); })),
        ]),
    ] footer:nil];
}

// The look in detail, shared by the themes: a value the theme on screen sets itself is kept for that theme (SGPrefs.m).
static UIViewController *lookPage(void) {
    return [[SGModPage alloc] initWithTitle:@"Look in detail" intro:@"Where your theme sets one of these itself, a change here is kept for that theme only." sections:@[SGSection(nil, @[
        tiled(0xAF52DE, pageRow(@"Colours and font", @"Accent colour, background, glass and shape", @"paintpalette", ^UIViewController *{ return SGAppearanceSettingsPage(); })),
        tiled(0xFF9500, pageRow(@"Home", @"Its style, title and Top Picks", @"house", ^UIViewController *{ return SGHomeLookSettingsPage(); })),
        tiled(0xFA2D48, pageRow(@"Player", @"The full-screen player", @"play.circle", ^UIViewController *{ return SGPlayerSettingsPage(); })),
        tiled(0x5856D6, pageRow(@"Now playing bar", @"The bar above the tabs", @"rectangle.bottomthird.inset.filled", ^UIViewController *{ return SGNowPlayingBarPage(); })),
        tiled(0x0A84FF, pageRow(@"Tab bar", @"Tabs and the bar's look", @"dock.rectangle", ^UIViewController *{ return SGNavbarPage(); })),
        tiled(0x34A853, pageRow(@"Pages", @"Albums, artists, playlists and lists", @"square.stack", ^UIViewController *{ return SGPagesSettingsPage(); })),
    ])] footer:nil];
}

// For the search alone: a theme's own options are not rows, so each is found by its name and opens the theme's page.
static SGModSection *themeOptionsSection(void) {
    SGTTheme *theme = SGTThemeNamed(SGThemeInstalled());
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (SGTGroup *group in theme.groups) for (SGTOption *option in group.options)
        [rows addObject:pageRow(option.title, [NSString stringWithFormat:@"%@, %@", theme.name, group.title], nil, ^UIViewController *{ return SGTPage(theme); })];
    [rows addObject:pageRow(@"Themes", @"Change theme", nil, ^UIViewController *{ return SGTGallery(); })];
    return SGSection(nil, rows);
}

// The root (docs/concepts/theme-settings, approved 2026-12-10): the theme that is on with its own settings, then what works
// with every theme, then the app.
static SGModPage *modSettingsPage(void) {
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    SGModRow *signing = SGSigningWarningRow();
    if (signing) [sections addObject:SGSection(nil, @[signing])];
    // The audio effects work on the sound, so both looks have them, with what they are doing beside the chevron.
    SGModRow *audioEffects = pageRow(@"Audio effects", nil, @"slider.vertical.3", ^UIViewController *{ return SGDSPSettingsPage(); });
    audioEffects.value = ^NSString *{ return SGDSPSummary(); };
    NSMutableArray<SGModRow *> *shared = [NSMutableArray arrayWithArray:@[
        tiled(0xFA2D48, pageRow(@"Lyrics", @"Sources, timing and translation", @"quote.bubble", ^UIViewController *{ return SGLyricsSettingsPage(); })),
        tiled(0xFF9500, pageRow(@"Arrange Home", @"Order and hide sections", @"house", ^UIViewController *{ return SGHomeArrangePage(); })),
        tiled(0x5856D6, pageRow(@"Gestures", nil, @"hand.tap", ^UIViewController *{ return SGGesturesSettingsPage(); })),
        tiled(0x34A853, audioEffects),
        tiled(0x0A84FF, pageRow(@"Lock screen", nil, @"lock.iphone", ^UIViewController *{ return SGLockScreenSettingsPage(); })),
    ]];
    if (@available(iOS 17.0, *)) {
        SGModRow *liveActivity = pageRow(@"Live Activity", nil, @"platter.filled.top.iphone", ^UIViewController *{ return SGLiveActivitySettingsPage(); });
        liveActivity.value = ^NSString *{ return SGLiveActivitySummary(); };
        [shared addObject:tiled(0xAF52DE, liveActivity)];
    }
    if (SGRedesignedUIStored()) [shared addObject:tiled(0x636366, pageRow(@"Hide clutter", nil, @"eye.slash", ^UIViewController *{ return SGDeclutterPage(); }))];
    [shared addObject:tiled(0xC7713A, pageRow(@"Look in detail", nil, @"paintpalette", ^UIViewController *{ return lookPage(); }))];
    [shared addObject:tiled(0x30B0C7, pageRow(@"More features", nil, @"sparkles", ^UIViewController *{ return featuresPage(); }))];
    SGModRow *about = pageRow(@"About", nil, @"info.circle", ^UIViewController *{ return SGAboutPage(); });
    about.value = ^NSString *{ return @(SG_VERSION); };
    // This branch's privacy page also holds the ads and Premium switches.
    SGModRow *privacy = pageRow(@"Ads and privacy", nil, @"shield", ^UIViewController *{ return SGAdsSettingsPage(); });
    [sections addObjectsFromArray:@[
        SGSection(@"Works with every theme", shared),
        SGSection(@"App", @[tiled(0x30B0C7, privacy), tiled(0x8E8E93, about)]),
    ]];
    SGModPage *root = [[SGModPage alloc] initWithTitle:@"Spotifried" intro:nil sections:sections footer:@"Contributor: @Pulse-Ice (EeveeImmersive)\nBug fixes: @darkit"];
    root.header = SGTRootHeader(SGSettingsSearchField(^NSArray<SGModSection *> *{ return [modSettingsPage().sections arrayByAddingObject:themeOptionsSection()]; }));
    return root;
}

#pragma mark - row in the settings list

@interface SGModSettingsRow : UIControl
@property (nonatomic) BOOL drawer;
@end

@implementation SGModSettingsRow {
    UIImageView *_icon;
    UILabel *_title;
    UIImageView *_chevron;
    SGModPage *_ready;   // made while the drawer stands open, so the tap has nothing to build
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) _ready = nil;
    if (!self.window || !self.drawer || _ready) return;
    __weak SGModSettingsRow *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{   // once it has come out
        SGModSettingsRow *row = weakSelf;
        if (!row.window || row->_ready) return;
        CFTimeInterval began = CACurrentMediaTime();
        SGModPage *page = modSettingsPage();
        page.view.frame = row.window.bounds;
        [page.view layoutIfNeeded];
        row->_ready = page;
        SGTrace(@"drawer", @"settings made ahead in %.1f ms", (CACurrentMediaTime() - began) * 1000);
    });
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _icon = SGSymbolView(@"slider.horizontal.3", 20, UIImageSymbolWeightRegular, 24);
    _title = [UILabel new];
    _title.text = @"Spotifried settings";
    _title.textColor = UIColor.whiteColor;
    _chevron = SGSymbolView(@"chevron.right", 11, UIImageSymbolWeightSemibold, 12);
    for (UIView *v in @[_icon, _title, _chevron]) [self addSubview:v];
    [self addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _title.font = SGTitleFont();
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height, lead = self.drawer ? 4 : 0;
    _icon.frame = CGRectMake(12 + lead, (height - 24) / 2, 24, 24);
    _title.frame = CGRectMake(48 + lead, 0, width - 96, height);
    _chevron.frame = CGRectMake(width - 24, (height - 12) / 2, 12, 12);
    _chevron.hidden = self.drawer;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.5 : 1;
}

static UINavigationController *navigationIn(UIViewController *page) {
    if ([page isKindOfClass:UINavigationController.class]) return (UINavigationController *)page;
    for (UIViewController *child in page.childViewControllers) {
        UINavigationController *found = navigationIn(child);
        if (found) return found;
    }
    return nil;
}

- (void)open {
    UIViewController *owner = nil;
    for (UIResponder *r = self; r && !owner; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) owner = (UIViewController *)r;
    }
    UIViewController *presenting = self.drawer ? owner.presentingViewController : nil;
    if (presenting) {
        // Under the drawer before it goes: the drawer pushed the page aside, so closing brings the settings in with it, one
        // movement. Shown once it was gone, they came in from the other side half a second later.
        SGModPage *page = _ready ?: modSettingsPage();
        _ready = nil;
        SGShowUnderDrawer(presenting, page);
        return;
    }
    SGShowPage(owner, modSettingsPage());
}

@end

void SGShowUnderDrawer(UIViewController *presenting, UIViewController *page) {
    UINavigationController *nav = navigationIn(presenting);
    if (!nav || !SGPagesConform()) {
        [presenting dismissViewControllerAnimated:YES completion:^{ SGShowPage(nav.topViewController ?: presenting, page); }];
        return;
    }
    CFTimeInterval began = CACurrentMediaTime();
    __block CFTimeInterval pushed = began;
    [UIView performWithoutAnimation:^{
        [nav pushViewController:page animated:NO];
        pushed = CACurrentMediaTime();
        [nav.view layoutIfNeeded];
    }];
    SGTrace(@"drawer", @"%@ under the drawer in %.1f ms (the push %.1f)", page.title, (CACurrentMediaTime() - began) * 1000, (pushed - began) * 1000);
    [presenting dismissViewControllerAnimated:YES completion:nil];
}

// The tab bar's controller holds no stack itself; the selected tab's sits among its parent's children.
void SGOpenModSettings(UIView *source) {
    UIViewController *owner = nil;
    for (UIResponder *r = source; r && !owner; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) owner = (UIViewController *)r;
    }
    UINavigationController *nav = nil;
    for (UIViewController *page = owner; page && !nav; page = page.parentViewController) nav = navigationIn(page);
    SGShowPage(nav.topViewController ?: SGTopController(), modSettingsPage());
}

static void placeRow(UICollectionView *list, SGModSettingsRow *row) {
    SGAdoptFonts(list, row);
    CGFloat bottom = list.contentSize.height;
    row.hidden = !row.drawer && bottom <= 0;
    CGRect frame = CGRectMake(0, row.drawer ? -kRowHeight : bottom, list.bounds.size.width, kRowHeight);
    // The redesign's Settings insets the list itself and lays its rows on glass cards (Redesigned/Menu/SpotifySettings.x),
    // and the mod's row is a card of its own under them, as wide as they are.
    CGFloat gap = !row.drawer && SGRedesignedUI() ? 12 : 0;
    if (gap) {
        frame = CGRectMake(0, bottom + gap, frame.size.width, kRowHeight);
        if (![SGThemeNow() isEqualToString:@"Lucid"]) SGRStyleGroupedRow(row.layer, YES, YES, 0);   // its rows have no cards
    }
    row.frame = frame;

    UIEdgeInsets inset = list.contentInset;
    NSValue *applied = objc_getAssociatedObject(list, &kInsetKey);
    if (applied && UIEdgeInsetsEqualToEdgeInsets(inset, applied.UIEdgeInsetsValue)) return;
    if (row.drawer) inset.top += kRowHeight;
    else inset.bottom += kRowHeight + gap;
    objc_setAssociatedObject(list, &kInsetKey, [NSValue valueWithUIEdgeInsets:inset], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    list.contentInset = inset;
}

static SGModSettingsRow *ensureDrawerRow(UICollectionView *list) {
    SGModSettingsRow *row = objc_getAssociatedObject(list, &kRowKey);
    if (!row) {
        row = [[SGModSettingsRow alloc] initWithFrame:CGRectZero];
        row.drawer = YES;
        objc_setAssociatedObject(list, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (row.superview != list) [list addSubview:row];
    return row;
}

static UIViewController *settingsListIn(UIViewController *page, Class kind) {
    if ([page isKindOfClass:kind]) return page;
    for (UIViewController *child in page.childViewControllers) {
        UIViewController *found = settingsListIn(child, kind);
        if (found) return found;
    }
    return nil;
}

static BOOL isSettingsRoot(UIViewController *list) {
    for (UIViewController *page in list.navigationController.viewControllers) {
        UIViewController *found = settingsListIn(page, list.class);
        if (found) return found == list;
    }
    return YES;
}

%hook _TtC21Settings_PlatformImpl26SettingsListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    BOOL root = isSettingsRoot((UIViewController *)self);
    for (UIView *sub in ((UIViewController *)self).view.subviews) {
        if (![sub isKindOfClass:UICollectionView.class]) continue;
        SGModSettingsRow *row = objc_getAssociatedObject(sub, &kRowKey);
        if (!root) {
            [row removeFromSuperview];
            objc_setAssociatedObject(sub, &kRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            continue;
        }
        if (row) continue;
        row = [[SGModSettingsRow alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(sub, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [sub addSubview:row];
    }
}
%end

#pragma mark - the drawer's plan row

// The owner's call (2026-11-26): no Your plan row in the side menu. Tree ("screen ...ListViewController", 0.71.4): it is
// the Element_List.CollectionViewCell holding SubscriptionManagement_YourPlanSideDrawerPluginImpl.
// YourPlanSideDrawerItemContainerView, 48pt tall under the profile card. The cell is kept but unseen and untouchable, and
// every cell under it is moved up by its height, so the menu closes over the gap. Re-applied on every layout pass, as
// the list resets each cell's transform when it lays it out.
//
// The redesign's Hide clutter (Shared/Declutter) takes Your Updates, the friends' activity and Messages out the same way.
static BOOL isDroppedClass(Class cls) {
    static NSMapTable<Class, NSNumber *> *known;   // a class's name is worked out once, not on every layout pass
    if (!known) known = [NSMapTable strongToStrongObjectsMapTable];
    NSNumber *answer = [known objectForKey:cls];
    if (!answer) {
        NSString *name = NSStringFromClass(cls);
        answer = @([name isEqualToString:@"SubscriptionManagement_YourPlanSideDrawerPluginImpl.YourPlanSideDrawerItemContainerView"]
            || ([name containsString:@"ListeningActivity_ElementsKit"] && SGDeclutter(SGDeclutterDrawerActivity))
            || ([name containsString:@"Campfire_RecentsImpl"] && SGDeclutter(SGDeclutterDrawerMessages)));
        [known setObject:answer forKey:cls];
    }
    return answer.boolValue;
}

static BOOL isDropped(UICollectionViewCell *cell) {
    __block BOOL found = NO;
    SGForEachView(cell, ^(UIView *view) {
        if (found) return;
        if ([view.accessibilityIdentifier isEqualToString:@"SideDrawer.YourUpdates"]) {
            found = SGDeclutter(SGDeclutterDrawerUpdates);
            return;
        }
        found = isDroppedClass(view.class);
    });
    return found;
}

static void dropRows(UICollectionView *list) {
    NSArray<UICollectionViewCell *> *cells = [list.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UICollectionViewCell *a, UICollectionViewCell *b) {
        return [@(a.center.y) compare:@(b.center.y)];
    }];
    CGFloat up = 0;
    for (UICollectionViewCell *cell in cells) {
        BOOL drop = isDropped(cell);
        if (cell.alpha != (drop ? 0 : 1)) cell.alpha = drop ? 0 : 1;
        cell.userInteractionEnabled = !drop;
        CGAffineTransform shift = CGAffineTransformMakeTranslation(0, -up);
        if (!CGAffineTransformEqualToTransform(cell.transform, shift)) cell.transform = shift;
        if (drop) up += cell.bounds.size.height;
    }
    static BOOL logged;
    if (!logged && up) { logged = YES; SGLog(@"drawer: rows dropped, %.0fpt", up); }
}

static BOOL isDrawerList(UIView *view) {
    // asked by every list in the app on every layout: the name is read once a class
    static CFMutableDictionaryRef known;
    Class cls = object_getClass(view);
    const void *said = NULL;
    if (!known) known = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    if (!CFDictionaryGetValueIfPresent(known, (__bridge const void *)cls, &said)) {
        said = [view isKindOfClass:UICollectionView.class] && [NSStringFromClass(cls) containsString:@"SideDrawerListCollectionView"] ? kCFBooleanTrue : kCFBooleanFalse;
        CFDictionarySetValue(known, (__bridge const void *)cls, said);
    }
    return said == kCFBooleanTrue;
}

// Keep the drawer's plan row out and the Spotifried settings row current as Spotify rebuilds its view.
%hook _TtC23SideDrawer_ListPageImpl18ListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    SGForEachView(((UIViewController *)self).view, ^(UIView *view) {
        if (!isDrawerList(view)) return;
        ensureDrawerRow((UICollectionView *)view);
        dropRows((UICollectionView *)view);
    });
}
%end

// The lists lay out after their controllers and again whenever their content changes.
%hook UICollectionView
- (void)layoutSubviews {
    %orig;
    SGModSettingsRow *row = objc_getAssociatedObject(self, &kRowKey);
    BOOL drawerList = isDrawerList(self);
    if (drawerList) dropRows(self);
    if (!row && drawerList)
        row = ensureDrawerRow(self);
    if (row && row.superview != self) [self addSubview:row];
    if (row) placeRow(self, row);
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"_TtC21Settings_PlatformImpl26SettingsListViewController", @"_TtC23SideDrawer_ListPageImpl18ListViewController"]);
    SGRegisterPages();
    SGCheckSigningOnce();
}
