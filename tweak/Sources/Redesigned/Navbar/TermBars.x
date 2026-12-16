// The now playing bar and the tabs of the Terminal theme, to the concept of 2026-12-11 (docs/concepts/terminal/rebuild.html):
// a pane with the song in its border, "[=====>-----] 0:45/3:15" and a key in it, over a status line of tabs, "0:home*". Both
// are drawn over Spotify's own bars (TabBar and MiniPlayer { -sg-component: spotify } in the sheet) on the theme's paper,
// and let every touch through but the key's: a tap on the pane opens Spotify's player, a tap on a name is the tab's under it.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGSelectedTab.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"

static NSString *clockOf(double seconds) {
    long s = isfinite(seconds) ? MAX(0, (long)seconds) : 0;
    return s >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", s / 3600, s / 60 % 60, s % 60] : [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

#pragma mark - the now playing bar

@interface SGRTermMini : UIView <SGPlayerStateObserver>
@end

static char kMiniKey, kTabsKey;

// The strip is this much of the screen over the tabs' line; the pane stands 12 under its top.
static const CGFloat kStrip = 76, kPaneTop = 12, kPaneHeight = 54;

@implementation SGRTermMini {
    SGRTermKey *_key;
    NSString *_song, *_artist, *_shown;
    NSTimer *_timer;
    BOOL _askedPaused;
    CFTimeInterval _askedUntil;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    _key = [SGRTermKey new];
    _key.filled = YES;
    _key.glyphSide = 14;
    __weak SGRTermMini *weakSelf = self;
    _key.onTap = ^{ [weakSelf toggle]; };
    [self addSubview:_key];
    SGAddPlayerStateObserver(self);
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(asked:) name:SGPlayerAskedNotification object:nil];
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification, UIApplicationDidBecomeActiveNotification])
        // ("will enter foreground" comes while the app still says it is in the background, so the clock stayed stopped: the
        // bar froze after a trip to the background, owner 2026-12-11; "did become active" restarts it)
        [center addObserver:self selector:@selector(run) name:name object:nil];
    return self;
}
- (void)dealloc {
    [_timer invalidate];
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return !self.hidden && CGRectContainsPoint(CGRectInset(_key.frame, -5, -6), point) ? _key : nil;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat edge = SGRTermEdge();
    _key.frame = CGRectMake(self.bounds.size.width - 12 - edge - 12 - 38, kPaneTop + edge + 8, 38, 34);
}
- (BOOL)paused {
    SPTPlayerState *state = SGPlayerState();
    return CACurrentMediaTime() < _askedUntil ? _askedPaused : !state.isPlaying || state.isPaused;
}
- (void)toggle {
    id<SPTPlayer> player = (id)SGKaraokePlayer();
    if (![(id)player respondsToSelector:@selector(pause:)]) return;
    BOOL pause = ![self paused];
    _askedPaused = pause;
    _askedUntil = CACurrentMediaTime() + 2.5;
    [self refresh];
    if (pause) [player pause:nil];
    else [player resume:nil];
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
    NSString *artist = nil, *song = SGRDeckSong(&artist);
    self.hidden = !song.length;   // Spotify's own bar until the player has said what plays
    _key.glyph = [self paused] ? SGRTermPlay : SGRTermPause;
    _key.accessibilityLabel = [self paused] ? @"Play" : @"Pause";
    if (![_song isEqualToString:song] || (_artist != artist && ![_artist isEqualToString:artist])) {
        _song = [song copy];
        _artist = [artist copy];
        _shown = nil;
    }
    [self tick];
}
// Drawn again only when what it shows has changed: a cell or a second.
- (void)tick {
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position;
    NSString *now = [NSString stringWithFormat:@"%@%.0f", clockOf(at), state.duration];
    if ([now isEqualToString:_shown]) return;
    _shown = now;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, edge = SGRTermEdge();
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermPane(CGRectMake(12, kPaneTop, W - 24, kPaneHeight), @"♪", _song, _artist);
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position, share = state.duration > 0 ? at / state.duration : 0;
    share = isfinite(share) ? MIN(1, MAX(0, share)) : 0;
    CGFloat y = kPaneTop + edge + 17, left = 12 + edge + 12, right = CGRectGetMinX(_key.frame) - 8;
    NSString *of = state.duration > 0 ? [@"/" stringByAppendingString:clockOf(state.duration)] : @"", *now = clockOf(at);
    CGFloat ofWide = SGRTermWidth(of, 13, NO), nowWide = SGRTermWidth(now, 13, NO);
    SGRTermWrite(of, CGRectMake(right - ofWide, y, ofWide, 18), 13, NO, SGRTermDim, NSTextAlignmentLeft);
    SGRTermWrite(now, CGRectMake(right - ofWide - nowWide, y, nowWide, 18), 13, NO, SGRTermBright, NSTextAlignmentLeft);
    // the cells the owner chose on the theme's page
    NSInteger kind = SGThemeChoice(@"prompt.progress", 0);
    NSString *full = kind == 1 ? @"#" : kind == 2 ? @"█" : @"=", *rest = kind == 2 ? @"░" : @"-", *head = kind == 0 ? @">" : @"";
    CGFloat cell = [@"=" sizeWithAttributes:@{NSFontAttributeName: SGRTermFont(13, NO)}].width;
    NSInteger count = MAX(4, (NSInteger)floor((right - ofWide - nowWide - left - 4) / cell) - 2 - (NSInteger)head.length), done = (NSInteger)lround(share * count);
    NSString *(^cells)(NSString *, NSInteger) = ^(NSString *one, NSInteger n) { return [@"" stringByPaddingToLength:(NSUInteger)MAX(0, n) withString:one startingAtIndex:0]; };
    CGFloat x = left;
    SGRTermWrite(@"[", CGRectMake(x, y, cell + 1, 18), 13, NO, SGRTermBright, NSTextAlignmentLeft);
    x += cell;
    NSString *played = [cells(full, done) stringByAppendingString:head];
    SGRTermWrite(played, CGRectMake(x, y, played.length * cell + 2, 18), 13, YES, SGRTermHot, NSTextAlignmentLeft);
    x += played.length * cell;
    SGRTermWrite(cells(rest, count - done), CGRectMake(x, y, (count - done) * cell + 2, 18), 13, NO, SGRTermFaint, NSTextAlignmentLeft);
    x += (count - done) * cell;
    SGRTermWrite(@"]", CGRectMake(x, y, cell + 1, 18), 13, NO, SGRTermBright, NSTextAlignmentLeft);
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
    __weak SGRTermMini *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        if (weakSelf) [weakSelf tick];
        else [timer invalidate];
    }];
    _timer.tolerance = 0.1;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}
@end

// In the page's holder of the bar (TouchPassthroughView, {{0, 697}, {390, 64}}, tree of 2026-12-11), which neither clips
// nor lays it out, from 61 pt over the tabs to 15 pt under their top, where their line begins.
static void dressMini(UIView *host) {
    UIView *holder = host;
    while (holder && ![NSStringFromClass(holder.class) containsString:@"TouchPassthroughView"]) holder = holder.superview;
    if (!holder || holder.bounds.size.height < 40) return;
    SGRTermMini *mini = objc_getAssociatedObject(holder, &kMiniKey);
    if (!mini) {
        mini = [SGRTermMini new];
        objc_setAssociatedObject(holder, &kMiniKey, mini, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (mini.superview != holder) [holder addSubview:mini];
    else if (holder.subviews.lastObject != mini) [holder bringSubviewToFront:mini];
    CGRect frame = CGRectMake(0, holder.bounds.size.height + 15 - kStrip, holder.bounds.size.width, kStrip);
    if (CGRectEqualToRect(mini.frame, frame)) return;
    mini.frame = frame;
    SGTrace(@"term", @"now playing bar %@ in %@", NSStringFromCGRect(frame), NSStringFromCGRect(holder.frame));
}

%hook _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (!host) return;
    dressMini(host);
    dispatch_async(dispatch_get_main_queue(), ^{ dressMini(host); });   // the holder takes its height after
}
%end

#pragma mark - the tabs

// One line over Spotify's whole bar: a name for each of its items, left to right.
@interface SGRTermTabs : SGRTermCanvas
@property (nonatomic, readonly) NSHashTable<UIView *> *items;
- (void)refresh;
@end

static NSHashTable<SGRTermTabs *> *sg_tabs;
static const CGFloat kLineTop = 15, kLineHeight = 28;

@implementation SGRTermTabs {
    NSArray<NSString *> *_names;
    NSInteger _open;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _items = [NSHashTable weakObjectsHashTable];
    _open = -1;
    return self;
}
- (void)refresh {
    NSMutableArray<UIView *> *items = [NSMutableArray array];
    for (UIView *item in _items) if (item.window && item.bounds.size.width > 20 && [item isDescendantOfView:self.superview]) [items addObject:item];
    [items sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:self].x) compare:@([b convertPoint:CGPointZero toView:self].x)];
    }];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSInteger open = -1;
    for (UIView *item in items) {
        __block NSString *name = nil;
        SGForEachView(item, ^(UIView *view) {
            if (!name.length && [view isKindOfClass:UILabel.class]) name = ((UILabel *)view).text;
        });
        // "Your Library" is one word here, and what makes a playlist is "new"
        BOOL create = [item.accessibilityIdentifier hasSuffix:@"Create"];
        [names addObject:create ? @"new" : [name componentsSeparatedByString:@" "].lastObject ?: item.accessibilityIdentifier.pathExtension];
        if ([SGSelectedTabItemID(item) isEqualToString:item.accessibilityIdentifier]) open = (NSInteger)names.count - 1;
    }
    if (open == _open && [names isEqualToArray:_names]) return;
    _names = names;
    _open = open;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    BOOL strip = SGRTermLookNow() == SGRTermTmux;
    CGFloat W = self.bounds.size.width;
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermFill(CGRectMake(0, kLineTop, W, kLineHeight), strip ? SGRTermBright : SGRTermRaised);
    CGFloat step = (W - 22) / MAX(1, _names.count);
    for (NSInteger i = 0; i < (NSInteger)_names.count; i++) {
        CGRect box = CGRectMake(round(12 + i * step), kLineTop, round(step - 2), kLineHeight);
        BOOL open = i == _open;
        if (open) {
            [SGRTermColor(strip ? SGRTermPaper : SGRTermHot) setFill];
            [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:SGRTermRadius()] fill];
        }
        SGRTermInk ink = strip ? (open ? SGRTermBright : SGRTermOnTop) : open ? SGRTermOnTop : SGRTermBright;
        SGRTermWrite([NSString stringWithFormat:@"%ld:%@%@", (long)i, _names[(NSUInteger)i], open ? @"*" : @""], box, 13, YES, ink, NSTextAlignmentCenter);
    }
}
@end

static void dressTab(UIView *item) {
    UIView *bar = item;
    while (bar && ![bar.accessibilityIdentifier isEqualToString:@"elements-tabs-view-identifier"]) bar = bar.superview;
    if (!bar) return;
    SGRTermTabs *tabs = objc_getAssociatedObject(bar, &kTabsKey);
    if (!tabs) {
        tabs = [SGRTermTabs new];
        objc_setAssociatedObject(bar, &kTabsKey, tabs, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!sg_tabs) sg_tabs = [NSHashTable weakObjectsHashTable];
        [sg_tabs addObject:tabs];
    }
    [tabs.items addObject:item];
    if (tabs.superview != bar) [bar addSubview:tabs];
    else if (bar.subviews.lastObject != tabs) [bar bringSubviewToFront:tabs];
    if (!CGRectEqualToRect(tabs.frame, bar.bounds)) tabs.frame = bar.bounds;
    dispatch_async(dispatch_get_main_queue(), ^{ [tabs refresh]; });   // the slots move after the items have laid out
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
    for (SGRTermTabs *tabs in sg_tabs.allObjects) [tabs refresh];
}
- (void)addChildViewController:(UIViewController *)child {
    %orig;
    for (NSNumber *wait in @[@0, @0.3, @1]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (SGRTermTabs *tabs in sg_tabs.allObjects) [tabs refresh];
    });
}
%end

#pragma mark - the screen

// tmux's scan lines, over everything the app's window shows (the theme's Scan lines).
static void scanLines(UIWindow *window) {
    static char kScanKey;
    if (window.windowLevel != UIWindowLevelNormal || window.bounds.size.height < 400 || objc_getAssociatedObject(window, &kScanKey)) return;
    UIImage *tile = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(4, 3)] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIColor colorWithWhite:0 alpha:0.2] setFill];
        [context fillRect:CGRectMake(0, 2, 4, 1)];
    }];
    UIImageView *scan = [[UIImageView alloc] initWithImage:[tile resizableImageWithCapInsets:UIEdgeInsetsZero resizingMode:UIImageResizingModeTile]];
    scan.frame = window.bounds;
    scan.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    scan.layer.zPosition = 10000;   // over the sheets put in the window after it
    scan.userInteractionEnabled = NO;
    scan.accessibilityElementsHidden = YES;
    objc_setAssociatedObject(window, &kScanKey, scan, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [window addSubview:scan];
}

%ctor {
    if (!SGRTermTheme()) return;
    %init;
    if (SGRTermLookNow() == SGRTermTmux && SGThemeFlag(@"scan", YES)) {
        [NSNotificationCenter.defaultCenter addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) { scanLines(note.object); }];
    }
    SGRequireClasses(@[
        @"_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController",
        @"_TtC23NavigationUI_TabBarImpl21TabBarItemElementView",
        @"_TtC25CreateMenu_TabBarItemImpl24CreateMenuTabBarItemView",
    ]);
}
