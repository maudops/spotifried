// The now playing bar and the tab bar of Amp '97's windows (Kit/SGRDeck.h), to the concept of 2026-12-10
// (themes-next/winamp/mockup/home.html): an LCD with a steel play key and a square progress line, over a row of steel keys of
// which the open tab's is pressed in. Both are drawn over Spotify's own bars (TabBar and MiniPlayer { -sg-component:
// spotify }) and take no touch: Spotify's play button, devices button and tabs are under the parts that show them.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGSelectedTab.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRCovers.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Shared/Player/PlayerState.h"

#pragma mark - the now playing bar

@interface SGRDeckMini : UIView <SGPlayerStateObserver>
@end

static char kMiniKey, kCardKey, kTabKey;

@implementation SGRDeckMini {
    UIImageView *_cover, *_device, *_glyph;
    UILabel *_title, *_artist;
    UIView *_key, *_groove, *_fill;
    UIImage *_play, *_pause;
    NSTimer *_timer;
    BOOL _askedPaused;
    CFTimeInterval _askedUntil;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.accessibilityIdentifier = @"SGR.Deck.LCD";
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    [self addSubview:_cover];
    _title = SGRDeckLabel(self, @"SGR.Deck.Text", 12);
    _artist = SGRDeckLabel(self, @"SGR.Deck.Detail", 11);
    _device = [[UIImageView alloc] initWithImage:SGRDeckGlyph(SGRDeckGlyphDevice, 24, 2)];
    _device.tintColor = SGRDeckInk(@"SGR.Deck.Text");
    [self addSubview:_device];
    _play = SGRDeckGlyph(SGRDeckGlyphPlay, 22, 0);
    _pause = SGRDeckGlyph(SGRDeckGlyphPause, 22, 0);
    _key = SGRDeckPart(self, @"SGR.Deck.Key");
    _glyph = [UIImageView new];
    _glyph.contentMode = UIViewContentModeCenter;
    _glyph.tintColor = SGRDeckInk(@"SGR.Deck.Text");
    [_key addSubview:_glyph];
    _groove = SGRDeckPart(self, nil);
    _groove.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
    _fill = SGRDeckPart(_groove, nil);
    _fill.backgroundColor = SGRDeckInk(@"SGR.Deck.Detail");
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(asked:) name:SGPlayerAskedNotification object:nil];
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification, UIApplicationDidBecomeActiveNotification])
        // ("will enter foreground" comes while the app still says it is in the background, so the clock stayed stopped: the
        // bar froze after a trip to the background, owner 2026-12-11; "did become active" restarts it)
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(run) name:name object:nil];
    [center addObserver:self selector:@selector(refresh) name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    return self;
}
- (void)dealloc {
    [_timer invalidate];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    BOOL art = !_cover.hidden;
    _cover.frame = CGRectMake(8, 8, 40, 40);
    if (SGRCoversModeNow() == SGRCoversVinyl) SGRCoversDressVinyl(_cover, YES);
    CGFloat x = art ? 58 : 12, room = MAX(0, W - 102 - x);
    _title.frame = CGRectMake(x, 11, room, 17);
    _artist.frame = CGRectMake(x, 28, room, 17);
    _device.frame = CGRectMake(W - 88, 16, 24, 24);
    _key.frame = CGRectMake(W - 49, 8, 40, 40);
    _glyph.frame = _key.bounds;
    _groove.frame = CGRectMake(4, H - 9, W - 8, 5);
    [self showProgress];
}
- (void)showProgress {
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position, share = state.duration > 0 ? at / state.duration : 0;
    share = isfinite(share) ? MIN(1, MAX(0, share)) : 0;
    _fill.frame = CGRectMake(0, 0, round(share * _groove.bounds.size.width), 5);
}
- (void)asked:(NSNotification *)note {
    _askedPaused = [note.object boolValue];
    _askedUntil = CACurrentMediaTime() + 2.5;
    [self refresh];
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    dispatch_async(dispatch_get_main_queue(), ^{ [self refresh]; });
}
- (void)refresh {
    SPTPlayerState *state = SGPlayerState();
    NSString *artist = nil, *song = SGRDeckSong(&artist);
    self.hidden = !song.length;   // Spotify's own bar until the player has said what plays
    BOOL paused = CACurrentMediaTime() < _askedUntil ? _askedPaused : !state.isPlaying || state.isPaused;
    _glyph.image = paused ? _play : _pause;
    SGRDeckSay(_title, song);
    SGRDeckSay(_artist, artist);
    UIImage *art = SGRCoversModeNow() == SGRCoversNone ? nil : SGRNowPlayingArtwork(NULL, NULL);
    if (_cover.image != art) _cover.image = art;
    _cover.hidden = !art;
    [self setNeedsLayout];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self run];
}
// The clock ticks only on screen with the app in front: in the background (music with the screen locked) it went on
// drawing a bar nobody saw twice a second.
- (void)run {
    [_timer invalidate];
    _timer = nil;
    if (!self.window || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;
    [self refresh];
    __weak SGRDeckMini *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        if (weakSelf) [weakSelf showProgress];
        else [timer invalidate];
    }];
    _timer.tolerance = 0.1;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}
@end

static void dressMini(UIView *host) {
    UIView *card = SGRFindByIdentifier(host, @"SPTNowPlayingBar", &kCardKey);
    SGRDeckMini *mini = objc_getAssociatedObject(host, &kMiniKey);
    if (!card || card.bounds.size.height < 40) {
        [mini removeFromSuperview];
        return;
    }
    if (!mini) {
        mini = [SGRDeckMini new];
        objc_setAssociatedObject(host, &kMiniKey, mini, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (mini.superview != host) [host addSubview:mini];
    else if (host.subviews.lastObject != mini) [host bringSubviewToFront:mini];
    // 62 pt over Spotify's 56, 2 above it and 4 under, so it stands 4 pt clear of the tabs
    CGRect frame = [card convertRect:card.bounds toView:host];
    frame = CGRectMake(frame.origin.x, frame.origin.y - 2, frame.size.width, frame.size.height + 6);
    if (CGRectEqualToRect(mini.frame, frame)) return;
    mini.frame = frame;
    SGTrace(@"deck", @"now playing bar %@ over the card in %@", NSStringFromCGRect(frame), NSStringFromCGRect(host.bounds));
}

%hook _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (host) dressMini(host);
}
%end

#pragma mark - the tabs

@interface SGRDeckTab : UIView
@end

static NSHashTable<SGRDeckTab *> *sg_tabs;

static NSString *tabPath(NSString *identifier, CGFloat *stroke) {
    *stroke = 2;
    if ([identifier hasSuffix:@"Home"]) { *stroke = 0; return @"M12 2L2 10L2 22L9 22L9 15L15 15L15 22L22 22L22 10Z"; }
    if ([identifier hasSuffix:@"Search"]) return @"O10 10 7M15.5 15.5L21 21";
    if ([identifier hasSuffix:@"Library"]) return @"M4 3L4 21M10 3L10 21M15 4L20 6L20 21L15 21Z";
    if ([identifier hasSuffix:@"Create"]) return @"M12 4L12 20M4 12L20 12";
    return nil;
}

@implementation SGRDeckTab {
    UIView *_up, *_down;
    UIImageView *_glyph;
    UILabel *_name;
}
- (instancetype)initWithPath:(NSString *)path stroke:(CGFloat)stroke {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _up = SGRDeckPart(self, @"SGR.Deck.Key");
    _down = SGRDeckPart(self, @"SGR.Deck.LCD");
    UIView *steel = SGRDeckPart(_down, nil);   // pressed in: the LCD's sunken edge round the window's own grey
    steel.backgroundColor = SGStyleLaunchColor(@"PlayerDeck", @"background-color");
    _glyph = [[UIImageView alloc] initWithImage:SGRDeckGlyph(path, 20, stroke)];
    [self addSubview:_glyph];
    _name = SGRDeckLabel(self, nil, 9);
    _name.textAlignment = NSTextAlignmentCenter;
    _name.adjustsFontSizeToFitWidth = YES;
    _name.minimumScaleFactor = 0.7;
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    _up.frame = _down.frame = self.bounds;
    _down.subviews.firstObject.frame = CGRectInset(self.bounds, 2, 2);
    _glyph.frame = CGRectMake(round(size.width / 2) - 10, 8, 20, 20);
    _name.frame = CGRectMake(3, 29, size.width - 6, 12);
}
- (void)refresh {
    UIView *item = self.superview;
    if (!item.window) return;
    BOOL open = [SGSelectedTabItemID(item) isEqualToString:item.accessibilityIdentifier];
    _up.hidden = open;
    _down.hidden = !open;
    UIColor *ink = open ? SGRDeckInk(@"SGR.Deck.Detail") : [UIColor colorWithRed:0xC8 / 255.0 green:0xC8 / 255.0 blue:0xD8 / 255.0 alpha:1];
    _glyph.tintColor = ink;
    _name.textColor = ink;
    __block NSString *name = nil;
    SGForEachView(item, ^(UIView *view) {
        if (!name.length && [view isKindOfClass:UILabel.class] && ![view isDescendantOfView:self]) name = ((UILabel *)view).text;
    });
    SGRDeckSay(_name, [name componentsSeparatedByString:@" "].lastObject);   // "Your Library" is cut on a key this wide
}
@end

static void placeTab(UIView *item, SGRDeckTab *tab);

static void dressTab(UIView *item) {
    if (item.bounds.size.width < 20) return;
    SGRDeckTab *tab = objc_getAssociatedObject(item, &kTabKey);
    if (!tab) {
        CGFloat stroke = 0;
        NSString *path = tabPath(item.accessibilityIdentifier, &stroke);
        if (!path) return;   // a tab of the owner's own keeps its icon
        tab = [[SGRDeckTab alloc] initWithPath:path stroke:stroke];
        objc_setAssociatedObject(item, &kTabKey, tab, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!sg_tabs) sg_tabs = [NSHashTable weakObjectsHashTable];
        [sg_tabs addObject:tab];
    }
    if (tab.superview != item) [item addSubview:tab];
    else if (item.subviews.lastObject != tab) [item bringSubviewToFront:tab];
    placeTab(item, tab);
    // the slots around the items may move after they have laid out
    dispatch_async(dispatch_get_main_queue(), ^{ placeTab(item, tab); });
}

static void placeTab(UIView *item, SGRDeckTab *tab) {
    if (item.bounds.size.width < 20) return;
    // keys 4 pt apart across the bar, 8 pt from its ends, wherever Spotify's equal slots begin
    UIView *bar = item;
    while (bar && ![bar.accessibilityIdentifier isEqualToString:@"elements-tabs-view-identifier"]) bar = bar.superview;
    CGFloat slot = item.bounds.size.width, W = bar ? bar.bounds.size.width : slot;
    CGFloat count = MAX(1, round(W / slot)), x = bar ? [item convertPoint:CGPointZero toView:bar].x : 0, wide = (W - 16 - 4 * (count - 1)) / count;
    CGRect frame = CGRectMake(8 + round(x / slot) * (wide + 4) - x, 6, wide, 48);
    if (!CGRectEqualToRect(tab.frame, frame)) tab.frame = frame;
    [tab refresh];
}

%hook _TtC23NavigationUI_TabBarImpl21TabBarItemElementView
- (void)layoutSubviews {
    %orig;
    dressTab((UIView *)self);
}
%end

%hook _TtC25CreateMenu_TabBarItemImpl24CreateMenuTabBarItemView
- (void)layoutSubviews {
    %orig;
    dressTab((UIView *)self);
}
%end

// The page is put in the container after it is chosen, and names its tab only once it has its own page in it.
%hook _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl
- (void)viewDidLayoutSubviews {
    %orig;
    for (SGRDeckTab *tab in sg_tabs.allObjects) [tab refresh];
}
- (void)addChildViewController:(UIViewController *)child {
    %orig;
    for (NSNumber *wait in @[@0, @0.3, @1]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (SGRDeckTab *tab in sg_tabs.allObjects) [tab refresh];
    });
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRDeckTheme() || SGRTermTheme()) return;   // Terminal has its own (TermBars.x)
    %init;
    SGRequireClasses(@[
        @"_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController",
        @"_TtC23NavigationUI_TabBarImpl21TabBarItemElementView",
        @"_TtC25CreateMenu_TabBarItemImpl24CreateMenuTabBarItemView",
    ]);
}
