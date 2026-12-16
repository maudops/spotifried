// Home as the Amp '97 player's windows, for a theme that sets PlayerDeck { background-color } (Kit/SGRDeck.h). Built to
// the concept the owner approved on 2026-12-10 (themes-next/winamp/mockup/home.html, 390x844): a title bar between the profile
// picture and a settings key, a "Quick play" window with an LCD over the shortcuts as a numbered list, a window with a
// steel scroll bar round each shelf of cards, and one round each list of songs.
//
// Spotify's lists stay: each section of the page is a collection view filling its page cell (out/map/01-home.tree:276,
// :576, :944), which gets a window of the mod's behind its cells and is moved down by a transform to make room for the
// window's top; HomeTopPicks.x gives the page cell the height that takes. Rows and cards are drawn over Spotify's and let
// every touch through to them.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Settings/SGPage.h"
#import "Shared/Player/PlayerState.h"
#import "Home.h"
#import "HomeDeck.h"

// The page leaves 24 pt between its cells and the windows stand 10 apart: each reaches 16 pt past its cell's foot and
// begins 2 pt under the next one's top.
static const CGFloat kReach = 16, kTop = 2;
// Terminal's panes stand 12 in and 14 apart, under a title 8 pt over each (HomeTerm.m).
static const CGFloat kTermReach = 20, kTermTitle = 8;
// From a window's top to its rows: the bar (8 to 32) and 6 pt, the list's own 3 pt edge, the LCD of the first window.
static const CGFloat kBar = 38, kEdge = 3;

// The owner's choices on the theme's page, as of launch: the page is measured with them.
static BOOL option(NSString *name) {
    static NSMutableDictionary<NSString *, NSNumber *> *read;
    if (!read) read = [NSMutableDictionary dictionary];
    if (!read[name]) read[name] = @(SGThemeFlag(name, YES));
    return read[name].boolValue;
}

static CGFloat displayRoom(void) {
    return option(@"home.display") ? 78 : 0;
}

static char kWindowKey, kHeightKey, kAskedKey, kRowKey, kWatchedKey;
static NSString *sg_from;   // the shortcut that plays
static __weak UIView *sg_display;
static NSHashTable<UIView *> *sg_rows;

static void still(void (^changes)(void)) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    changes();
    [CATransaction commit];
}

static BOOL playingNow(void) {
    SPTPlayerState *state = SGPlayerState();
    return state.isPlaying && !state.isPaused;
}

#pragma mark - the window

@implementation SGRHomePane
- (instancetype)initWithKind:(SGRHomeDeckKind)kind {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _kind = kind;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.layer.zPosition = -1;
    return self;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self showSong];
}
- (void)showSong {
    if (_kind != SGRHomeDeckQuick) return;
    sg_display = self;
    NSString *artist = nil, *song = SGRDeckSong(&artist);
    [self showSong:song artist:artist from:sg_from playing:playingNow()];
}
- (void)showSong:(NSString *)song artist:(NSString *)artist from:(NSString *)from playing:(BOOL)playing {}
@end

@interface SGRHomeWindow : SGRHomePane
@end

@implementation SGRHomeWindow {
    SGRDeckBar *_bar;
    UIView *_list, *_display, *_meter, *_groove, *_thumb;
    UILabel *_state, *_name, *_song;
}
- (instancetype)initWithKind:(SGRHomeDeckKind)kind {
    if (!(self = [super initWithKind:kind])) return nil;
    self.accessibilityIdentifier = @"SGR.Deck.Window";
    _bar = [SGRDeckBar new];
    SGForEachView(_bar, ^(UIView *view) { if ([view isKindOfClass:UILabel.class]) view.accessibilityIdentifier = @"SGR.Deck.Name"; });
    [self addSubview:_bar];
    if (kind == SGRHomeDeckCards) {
        _groove = SGRDeckPart(self, @"SGR.Deck.LCD");
        _thumb = SGRDeckPart(self, @"SGR.Deck.Key");
        for (int i = 0; i < 4; i++) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(16 + i * 4, 5, 1, 8)];
            line.backgroundColor = [UIColor colorWithWhite:0.22 alpha:1];
            [_thumb addSubview:line];
        }
        return self;
    }
    _list = SGRDeckPart(self, @"SGR.Deck.LCD");
    if (kind != SGRHomeDeckQuick) return self;
    _bar.name = @"QUICK PLAY";
    if (!option(@"home.display")) return self;
    _display = SGRDeckPart(self, @"SGR.Deck.LCD");
    _state = SGRDeckLabel(_display, @"SGR.Deck.Detail", 11);
    _name = SGRDeckLabel(_display, @"SGR.Deck.Text", 20);
    _song = SGRDeckLabel(_display, @"SGR.Deck.Dim", 11);
    _meter = SGComponentsMeter(SGRDeckInk(@"SGR.Deck.Text"), 14);
    [_display addSubview:_meter];
    return self;
}
- (void)setTitle:(NSString *)title {
    [super setTitle:title];
    _bar.name = title;
}
- (void)setShare:(CGFloat)share {
    [super setShare:share];
    _thumb.frame = CGRectMake(8 + round(share * (_groove.bounds.size.width - 44)), CGRectGetMinY(_groove.frame) - 3, 44, 18);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat inner = self.bounds.size.width - 16, foot = self.bounds.size.height - 8;
    _bar.frame = CGRectMake(8, 8, inner, 24);
    _display.frame = CGRectMake(8, kBar, inner, 72);
    CGFloat text = inner - (SGThemeChoice(@"visualizer", 0) == 2 ? 20 : 166);
    _state.frame = CGRectMake(10, 9, text, 15);
    _name.frame = CGRectMake(10, 24, text, 25);
    _song.frame = CGRectMake(10, 49, text, 15);
    _meter.frame = CGRectMake(inner - 146, 10, 136, 52);
    if (_display) SGRDeckScan(_display);
    CGFloat top = kBar + (self.kind == SGRHomeDeckQuick ? displayRoom() : 0);
    _list.frame = CGRectMake(8, top, inner, MAX(0, foot - top));
    _groove.frame = CGRectMake(8, foot - 12, inner, 12);
    self.share = self.share;
}
- (void)showSong:(NSString *)song artist:(NSString *)artist from:(NSString *)from playing:(BOOL)playing {
    SGRDeckSay(_state, !song.length ? @"Ready" : from ? (playing ? @"Playing from" : @"Paused on") : playing ? @"Now playing" : @"Paused");
    SGRDeckSay(_name, from && song.length ? from : song.length ? song : @"Pick a list");
    SGRDeckSay(_song, from ? song : artist);
}
@end

#pragma mark - a section in its window

static UIView *scrollerIn(UICollectionView *list) {
    for (UIView *sub in list.subviews) if ([NSStringFromClass(sub.class) containsString:@"OrthogonalScrollView"]) return sub;
    return nil;
}

// The section's heading, off the button that opens it; the button stays in its place under the bar, too faint to see.
static NSString *headingOf(UICollectionView *list) {
    __block NSString *name = nil;
    for (UIView *header in list.subviews) {
        if (![NSStringFromClass(header.class) containsString:@"SupplementaryItemView"]) continue;
        SGForEachView(header, ^(UIView *view) {
            if (![view.accessibilityIdentifier isEqualToString:@"Components.UI.SectionHeadingHome"]) return;
            if (view.alpha > 0.03) view.alpha = 0.02;
            SGForEachView(view, ^(UIView *inner) {
                if (!name && inner.accessibilityLabel.length && ![inner isKindOfClass:UILabel.class]) name = inner.accessibilityLabel;
            });
        });
    }
    return name;
}

CGFloat SGRHomeDeckHeight(UIView *list) {
    return [objc_getAssociatedObject(list, &kHeightKey) doubleValue];
}

static void followScroll(UIView *scroller, SGRHomePane *window) {
    UIScrollView *scroll = (UIScrollView *)scroller;
    UIEdgeInsets inset = scroll.adjustedContentInset;
    CGFloat room = scroll.contentSize.width + inset.left + inset.right - scroll.bounds.size.width;
    CGFloat share = room > 1 ? (scroll.contentOffset.x + inset.left) / room : 0;
    window.share = isfinite(share) ? MIN(1, MAX(0, share)) : 0;
}

void SGRHomeDeckDress(UICollectionView *list, SGRHomeDeckKind kind, CGFloat rows) {
    UIView *cell = list;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    if (!cell || list.bounds.size.width < 100) return;
    // The section's own list is moved down inside a cell sized for it, so its rows can reach past its bounds and it
    // scrolls: a swipe on the shortcuts scrolled them instead of the page (owner, 2026-12-11). Shelves scroll sideways in
    // their own orthogonal scroll views, which this leaves alone.
    if (list.scrollEnabled) list.scrollEnabled = NO;
    CGFloat top = 0, foot = rows;
    UIView *scroller = nil;
    if (kind != SGRHomeDeckQuick) {
        scroller = scrollerIn(list);
        if (scroller.bounds.size.height < 40) return;
        top = CGRectGetMinY(scroller.frame);
        foot = CGRectGetMaxY(scroller.frame);
        // the shelf slides inside its window, not over the window's edges
        if (!scroller.clipsToBounds) scroller.clipsToBounds = YES;
    }
    if (foot - top < 20) return;
    BOOL term = SGRTermTheme();
    SGRHomePane *window = objc_getAssociatedObject(list, &kWindowKey);
    if (window && window.kind != kind) {
        [window removeFromSuperview];
        window = nil;
    }
    if (!window) {
        window = [(term ? [SGRHomeTermPane alloc] : [SGRHomeWindow alloc]) initWithKind:kind];
        objc_setAssociatedObject(list, &kWindowKey, window, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (window.superview != list) [list insertSubview:window atIndex:0];
    if (list.clipsToBounds) list.clipsToBounds = NO;
    // moved down, its black would lie over the next window
    if (SGIsBaseSurface(list.layer.backgroundColor)) list.layer.backgroundColor = NULL;
    if (kind != SGRHomeDeckQuick) {
        NSString *name = term ? headingOf(list) : headingOf(list).localizedUppercaseString;
        if (name && ![window.title isEqualToString:name]) window.title = name;
    }

    CGFloat above = kBar + (kind == SGRHomeDeckQuick ? displayRoom() : 0) + (kind == SGRHomeDeckCards ? 0 : kEdge);
    CGFloat under = kind == SGRHomeDeckCards ? 28 : kEdge + 8;
    CGFloat wide = cell.superview.bounds.size.width - 16;
    if (term) {
        above = kTermTitle + SGRTermEdge() + (kind == SGRHomeDeckQuick ? SGRHomeTermRowsTop(option(@"home.display")) : kind == SGRHomeDeckCards ? 12 : 10);
        under = SGRTermEdge() + (kind == SGRHomeDeckCards ? 23 : 5);
        wide -= 8;
    }
    if (wide < 100) return;
    CGRect frame = CGRectMake(round((list.bounds.size.width - wide) / 2), top - above, wide, foot - top + above + under);
    if (!CGRectEqualToRect(window.frame, frame)) still(^{ window.frame = frame; });
    CGFloat at = kind == SGRHomeDeckQuick ? (term ? -5 : 4) : kTop;   // under the header's bar, or under the window before
    CGAffineTransform down = CGAffineTransformMakeTranslation(0, at - CGRectGetMinY(frame));
    if (!CGAffineTransformEqualToTransform(list.transform, down)) list.transform = down;

    if (kind == SGRHomeDeckCards) {
        __weak SGRHomePane *weakWindow = window;
        if (!objc_getAssociatedObject(scroller, &kWatchedKey)) {
            objc_setAssociatedObject(scroller, &kWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            // the last card is drawn 10 pt past its cell (HomeSideways.x)
            UIEdgeInsets inset = ((UIScrollView *)scroller).contentInset;
            inset.right += 10;
            ((UIScrollView *)scroller).contentInset = inset;
            SGRObserveLayout(scroller, ^(UIView *moved) { if (weakWindow) followScroll(moved, weakWindow); });
        }
        followScroll(scroller, window);
    }

    CGFloat height = at + frame.size.height - (term ? kTermReach : kReach);
    objc_setAssociatedObject(list, &kHeightKey, @(height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSNumber *asked = objc_getAssociatedObject(list, &kAskedKey);
    if (fabs(cell.bounds.size.height - height) < 0.5 || (asked && fabs(asked.doubleValue - height) < 0.5)) return;
    objc_setAssociatedObject(list, &kAskedKey, @(height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGTrace(@"deck", @"home \"%@\": rows %.0f to %.0f in %.0fx%.0f, window %@, cell %.0f to be %.0f", window.title, top, foot,
            list.bounds.size.width, list.bounds.size.height, NSStringFromCGRect(frame), cell.bounds.size.height, height);
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView *page = cell.superview;
        for (UIView *view = list; view && view != page; view = view.superview) [view invalidateIntrinsicContentSize];
        if ([page isKindOfClass:UICollectionView.class]) [((UICollectionView *)page).collectionViewLayout invalidateLayout];
    });
}

#pragma mark - a shortcut's row

static char kIndicatorKey;

@implementation SGRHomeRow
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    return self;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self refresh];   // a row's animation does not outlive the window
}
- (void)refresh {
    UIView *tile = self.superview;
    NSString *name = SGRHomeTileName(tile);
    if (!tile || !name.length) return;
    UIView *indicator = SGRFindByIdentifier(tile, @"Shortcut.Card.Home.Content.playback", &kIndicatorKey);
    BOOL on = indicator != nil;
    for (UIView *view = indicator; view && view != tile; view = view.superview) if (view.hidden || view.alpha < 0.01) on = NO;
    [self showName:name on:on moving:on && playingNow()];
    if (on && ![sg_from isEqualToString:name]) {
        sg_from = [name copy];
        [(SGRHomePane *)sg_display showSong];
    }
}
- (void)showName:(NSString *)name on:(BOOL)on moving:(BOOL)moving {}
@end

@interface SGRHomeDeckRow : SGRHomeRow
@end

@implementation SGRHomeDeckRow {
    UIView *_light;
    UILabel *_count, *_name;
    NSMutableArray<CALayer *> *_bars;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _light = SGRDeckPart(self, nil);
    _light.layer.shadowColor = SGRDeckInk(@"SGR.Deck.Text").CGColor;
    _light.layer.shadowOffset = CGSizeZero;
    _light.layer.shadowRadius = 3;
    // no identifiers: the playing row's white is not the stylesheet's ink
    _count = SGRDeckLabel(self, nil, 13);
    _name = SGRDeckLabel(self, nil, 13);
    _bars = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        CALayer *bar = [CALayer layer];
        bar.backgroundColor = SGRDeckInk(@"SGR.Deck.Text").CGColor;
        bar.anchorPoint = CGPointMake(0, 1);
        [self.layer addSublayer:bar];
        [_bars addObject:bar];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, middle = round(H / 2);
    _light.frame = CGRectMake(12, middle - 3, 7, 7);
    _count.frame = CGRectMake(27, 0, 22, H);
    CGFloat from = option(@"home.numbers") ? 55 : 29;
    _count.hidden = from < 55;
    _name.frame = CGRectMake(from, 0, MAX(0, W - from - 38), H);
    still(^{
        for (NSUInteger i = 0; i < self->_bars.count; i++) {
            self->_bars[i].bounds = CGRectMake(0, 0, 3, 12);
            self->_bars[i].position = CGPointMake(W - 25 + i * 5, middle + 6);
        }
    });
}
- (void)showName:(NSString *)name on:(BOOL)on moving:(BOOL)moving {
    moving = moving && !SGRReduceMotion();
    UIColor *lime = SGRDeckInk(@"SGR.Deck.Text");
    // inside the list's 2 pt edge, which the rows cover
    self.backgroundColor = on ? [UIColor colorWithRed:0 green:0 blue:0xA8 / 255.0 alpha:1] : UIColor.blackColor;
    _light.backgroundColor = on ? lime : [lime colorWithAlphaComponent:0.16];
    _light.layer.shadowOpacity = on ? 1 : 0;
    _count.textColor = on ? [UIColor colorWithRed:0xC8 / 255.0 green:0xC8 / 255.0 blue:1 alpha:1] : SGRDeckInk(@"SGR.Deck.Dim");
    _name.textColor = on ? UIColor.whiteColor : lime;
    SGRDeckSay(_count, [NSString stringWithFormat:@"%ld.", (long)self.number]);
    SGRDeckSay(_name, name);
    for (NSUInteger i = 0; i < _bars.count; i++) {
        CALayer *bar = _bars[i];
        still(^{
            bar.hidden = !on;
            bar.transform = CATransform3DMakeScale(1, 0.33, 1);
        });
        if (!moving) [bar removeAnimationForKey:@"beat"];
        else if (![bar animationForKey:@"beat"]) {
            CABasicAnimation *beat = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
            beat.fromValue = @0.33;
            beat.toValue = @1;
            beat.duration = 0.37 + 0.12 * ((i * 2) % 3);
            beat.autoreverses = YES;
            beat.repeatCount = HUGE_VALF;
            beat.removedOnCompletion = NO;
            [bar addAnimation:beat forKey:@"beat"];
        }
    }
}
@end

void SGRHomeDeckTile(UIView *tile, NSInteger number) {
    SGRHomeRow *row = objc_getAssociatedObject(tile, &kRowKey);
    if (!row) {
        row = SGRTermTheme() ? [SGRHomeTermRow new] : [SGRHomeDeckRow new];
        objc_setAssociatedObject(tile, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!sg_rows) sg_rows = [NSHashTable weakObjectsHashTable];
        [sg_rows addObject:row];
    }
    if (row.superview != tile) [tile addSubview:row];
    else if (tile.subviews.lastObject != row) [tile bringSubviewToFront:row];
    // 3 pt in from each side of the list, as its edge
    CGFloat edge = SGRTermTheme() ? SGRTermEdge() : kEdge;
    CGRect frame = CGRectMake(edge, 0, MAX(0, tile.bounds.size.width - 2 * edge), tile.bounds.size.height);
    if (!CGRectEqualToRect(row.frame, frame)) row.frame = frame;
    row.number = number;
    [row refresh];
}

// Another song, list or pause: Spotify moves a tile's playing mark a moment after the player's state.
@interface SGRHomeDeckWatcher : NSObject <SGPlayerStateObserver>
@end
@implementation SGRHomeDeckWatcher
- (void)playerStateDidChange:(SPTPlayerState *)state {
    for (NSNumber *wait in @[@0, @0.4, @1.3]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!((UIView *)sg_display).window) return;
            sg_from = nil;
            for (SGRHomeRow *row in sg_rows.allObjects) if (row.window) [row refresh];
            [(SGRHomePane *)sg_display showSong];
        });
    }
}
@end

#pragma mark - the header

static char kTopKey;

@interface SGRHomeTop : UIView
@property (nonatomic, readonly) UIView *plate, *strip;
@property (nonatomic, readonly) SGRDeckBar *bar;
@property (nonatomic, readonly) UIButton *settings;
@end

@implementation SGRHomeTop
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _plate = SGRDeckPart(self, @"SGR.Deck.Key");   // under the profile picture
    _bar = [SGRDeckBar new];
    _bar.accessibilityElementsHidden = NO;
    SGForEachView(_bar, ^(UIView *view) {
        if (![view isKindOfClass:UILabel.class]) return;
        view.accessibilityIdentifier = @"SGR.PageTitle";
        view.accessibilityTraits = UIAccessibilityTraitHeader;
        ((UILabel *)view).font = SGStyleLaunchFont(@"PageTitle", [UIFont monospacedSystemFontOfSize:20 weight:UIFontWeightMedium]);
        ((UILabel *)view).textColor = SGRDeckInk(@"SGR.Deck.Detail");
    });
    [self addSubview:_bar];
    _plate.userInteractionEnabled = _bar.userInteractionEnabled = NO;
    _settings = [UIButton buttonWithType:UIButtonTypeCustom];
    _settings.accessibilityIdentifier = @"SGR.Deck.Key";
    _settings.accessibilityLabel = @"Mod settings";
    _settings.tintColor = UIColor.whiteColor;
    [_settings setImage:SGRDeckGlyph(@"M10 1L14 1L14 4L16 4L16 3L19 3L19 5L21 5L21 8L20 8L20 10L23 10L23 14L20 14L20 16L21 16L21 19L19 19L19 21L16 21L16 20L14 20L14 23L10 23L10 20L8 20L8 21L5 21L5 19L3 19L3 16L4 16L4 14L1 14L1 10L4 10L4 8L3 8L3 5L5 5L5 3L8 3L8 4L10 4ZM9 9L9 15L15 15L15 9Z", 24, 0)
               forState:UIControlStateNormal];
    [_settings addTarget:self action:@selector(openSettings) forControlEvents:UIControlEventTouchUpInside];
    // Its colour is in a view of its own: the page's own parts lose the base colour on every pass (HomeTopPicks.x).
    _strip = [UIView new];
    UIView *steel = SGRDeckPart(_strip, nil);
    steel.backgroundColor = SGStyleLaunchColor(@"PlayerDeck", @"background-color");
    steel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _strip.userInteractionEnabled = NO;
    return self;
}
- (void)openSettings {
    SGOpenModSettings(_settings);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width;
    _plate.frame = CGRectMake(8, 0, 44, 44);
    _bar.frame = CGRectMake(56, 0, MAX(0, W - 112), 44);
}
@end

// The strip under the clock, and the button of the profile picture under the key drawn for it.
static void coverClock(UIView *header, UIView *strip) {
    UIView *page = header.superview, *wrapper = page.superview;
    if (!wrapper) return;
    if (strip.superview != wrapper) [wrapper addSubview:strip];
    else if (wrapper.subviews.lastObject != strip) [wrapper bringSubviewToFront:strip];
    strip.frame = CGRectMake(0, 0, wrapper.bounds.size.width, CGRectGetMinY(page.frame));
}
static void centreFace(UIView *face, UIView *header, CGPoint middle, CGFloat scale) {
    CGPoint at = [face.superview convertPoint:face.center toView:header];
    CGAffineTransform onto = CGAffineTransformScale(CGAffineTransformMakeTranslation(middle.x - at.x, middle.y - at.y), scale, scale);
    if (!CGAffineTransformEqualToTransform(face.transform, onto)) face.transform = onto;
}

static void termHeader(UIView *header, UIView *face, NSString *title) {
    static char kStripKey;
    SGRTermTop *top = objc_getAssociatedObject(header, &kTopKey);
    if (!top) {
        top = [SGRTermTop new];
        top.left.accessibilityElementsHidden = YES;   // Spotify's button under it takes the touch and speaks
        top.left.userInteractionEnabled = NO;
        top.right.glyph = SGRTermSettings;
        top.right.accessibilityLabel = @"Mod settings";
        __weak SGRTermKey *key = top.right;
        top.right.onTap = ^{ SGOpenModSettings(key); };
        objc_setAssociatedObject(header, &kTopKey, top, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *strip = [UIView new], *paper = SGRDeckPart(strip, nil);
        paper.backgroundColor = SGRTermColor(SGRTermPaper);
        paper.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        strip.userInteractionEnabled = NO;
        objc_setAssociatedObject(header, &kStripKey, strip, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (top.superview != header) [header addSubview:top];
    else if (header.subviews.lastObject != top) [header bringSubviewToFront:top];
    top.frame = CGRectMake(0, 3, header.bounds.size.width, 36);
    [top setTitle:title before:nil cursor:YES];
    coverClock(header, objc_getAssociatedObject(header, &kStripKey));
    top.left.hidden = !face || face.hidden || face.alpha < 0.01;
    if (top.left.hidden) return;
    if (face.alpha > 0.03) face.alpha = 0.02;
    [top.left showPictureOf:face];
    centreFace(face, header, CGPointMake(30, 21), 36.0 / 32);
}

void SGRHomeDeckHeader(UIView *header, UIView *face, NSString *title) {
    if (SGRTermTheme()) {
        termHeader(header, face, title);
        return;
    }
    SGRHomeTop *top = objc_getAssociatedObject(header, &kTopKey);
    if (!top) {
        top = [[SGRHomeTop alloc] initWithFrame:header.bounds];
        objc_setAssociatedObject(header, &kTopKey, top, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"redesign home: the header is a window's bar");
    }
    if (top.superview != header) [header insertSubview:top atIndex:0];
    // over the stack of Spotify's that spans the header, or that would take the touch
    if (top.settings.superview != header) [header addSubview:top.settings];
    CGFloat W = header.bounds.size.width;
    top.frame = header.bounds;
    top.settings.frame = CGRectMake(W - 52, 0, 44, 44);
    if (![top.bar.name isEqualToString:title]) top.bar.name = title;
    // What scrolls up under the clock goes behind a strip, as a window's chrome would cover it.
    coverClock(header, top.strip);
    if (!face) return;
    BOOL photo = !face.hidden && face.alpha > 0.01;
    top.plate.hidden = !photo;
    // the button keeps the place Spotify's stack gives it and is drawn over the key, 34 pt square
    centreFace(face, header, CGPointMake(30, 22), 34.0 / 32);
}

// The bar leaves with the page, which runs under it.
void SGRHomeDeckHeaderScrolled(UIView *header, CGFloat offset) {
    CGAffineTransform up = CGAffineTransformMakeTranslation(0, -MIN(offset, 120));
    if (!CGAffineTransformEqualToTransform(header.transform, up)) header.transform = up;
}

#pragma mark - hooks

// The list of songs ("Your recent rotation") is a plain collection view, so it is dressed from its rows.
%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    if (![NSStringFromClass(object_getClass(cell.contentView.subviews.firstObject)) containsString:@"RetrievalRowProps"]) return;
    UIView *view = cell.superview;
    while (view && ![view isKindOfClass:UICollectionView.class]) view = view.superview;
    UICollectionView *list = (UICollectionView *)view;
    BOOL home = NO;
    for (UIView *up = list.superview; up && !home; up = up.superview) home = [NSStringFromClass(object_getClass(up)) containsString:@"Home_EvoPageImpl13HomeStructure"];
    if (!home) return;
    // drawn a little smaller, so a cover stands clear of the list's edge
    CGAffineTransform inside = CGAffineTransformMakeScale(0.95, 0.95);
    if (!CGAffineTransformEqualToTransform(cell.contentView.transform, inside)) cell.contentView.transform = inside;
    SGRHomeDeckDress(list, SGRHomeDeckRows, 0);
}
%end

// The profile picture as a square: the picture is one, and the round is this holder's corners (out/map/01-home.tree:1363).
%hook _TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder
- (void)layoutSubviews {
    %orig;
    UIView *holder = (UIView *)self;
    if (holder.layer.cornerRadius <= 0) return;
    NSUInteger depth = 0;
    for (UIView *view = holder.superview; view && depth < 8; view = view.superview, depth++) {
        if (![view.accessibilityIdentifier isEqualToString:@"Components.UI.SideDrawerButton"]) continue;
        holder.layer.cornerRadius = 0;
        return;
    }
}
%end

static SGRHomeDeckWatcher *sg_watcher;

%ctor {
    if (!SGRedesignedUI() || !SGRDeckTheme()) return;
    %init;
    sg_watcher = [SGRHomeDeckWatcher new];
    SGAddPlayerStateObserver(sg_watcher);
    SGRequireClasses(@[@"_TtC19LegacyUI_ECMCoreKitP33_3DFE6A8953CA91BDEBA7A38450631F5815ImageViewHolder"]);
}
