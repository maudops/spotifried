#import "Redesigned/Kit/SGRDeck.h"
#import <objc/runtime.h>
#import "Shared/Declutter/Declutter.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Player/SpeedPitch.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Player.h"
#import "Redesigned/Kit/SGRCovers.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Pod/Pod.h"
#import "SGRPlayerMenu.h"
#import "Shared/Player/ABLoop.h"
#import "Shared/Jam/Jam.h"
#import "Shared/Player/SleepTimer.h"
#import "Shared/Trash/Trash.h"
#import "Headers/SPTPlayer.h"
#import "Core/SGThemeOptions.h"

// A sheet this soon after the ⋯'s tap is the player's.
static const NSTimeInterval kMenuAfterTap = 3;
static const NSTimeInterval kRowsWait = 4;
// The black behind the card; Spotify's dimming is 0.7, which is a sheet's and not a menu's.
static const CGFloat kDimming = 0.2;
// A sheet hidden as its presentation begins and still without a menu taken over by then is shown again.
static const NSTimeInterval kClaimWait = 1;
// How often the table is looked at while the card waits for Spotify's rows.
static const NSTimeInterval kRowsPoll = 0.05;
// The rows of the last menu, for the next one to open on.
static NSString *const kLastRowsKey = @"spotifyglass.redesign.player.menuRows";
// The rows as the installed theme's sheet left Spotify's labels: Amp '97's ADD TO PLAYLIST came up in capitals for a
// frame in the next theme's menu (Apple Music, Mac, 0.102.57). Each theme keeps its own.
static NSString *lastRowsKey(void) {
    NSString *theme = SGThemeInstalled();
    return theme.length ? [kLastRowsKey stringByAppendingFormat:@".%@", theme] : kLastRowsKey;
}

// Whether the hooks are in, so the ⋯ is watched only when a menu can be taken over.
static BOOL sgr_menuOn;
static __weak UIView *sgr_moreButton;
static NSTimeInterval sgr_moreTappedAt;
static char kTakeoverKey, kWatchedKey, kDimmingKey, kMaskKey, kSavedMaskKey, kClaimKey, kTakenKey, kHiddenDimmingsKey;

#pragma mark - where each of Spotify's rows goes

typedef NS_ENUM(NSInteger, SGRPlayerMenuPlace) {
    SGRPlaceMore,          // under More, the default for a number not known here
    SGRPlaceTile,          // the row of three across the top
    SGRPlaceGo,            // the first group of rows
    SGRPlaceDestructive,   // last, in red
    SGRPlaceLyrics,        // the Lyrics page
    SGRPlaceNone,          // the menu has its own
};

typedef struct {
    const char *identifier;
    SGRPlayerMenuPlace place;
    const char *symbol;
} SGRPlayerMenuKnownRow;

static const SGRPlayerMenuKnownRow kKnown[] = {
    {"19", SGRPlaceTile, "text.badge.plus"},                              // Add to playlist
    {"11", SGRPlaceTile, "text.line.last.and.arrowtriangle.forward"},     // Add to Queue
    {"9", SGRPlaceTile, "square.and.arrow.up"},                           // Share
    {"59", SGRPlaceMore, "hand.thumbsdown"},                          // Exclude track from your taste profile
    {"27", SGRPlaceDestructive, "minus.circle"},                          // Remove from this playlist
    {"28", SGRPlaceLyrics, "quote.bubble"},                               // Lyrics • On/Off, by two numbers: on the Lyrics page
    {"29", SGRPlaceLyrics, "quote.bubble"},
    {"34", SGRPlaceMore, "list.bullet"},                                  // Go to Queue: the footer has the queue glyph
    {"36", SGRPlaceGo, "opticaldisc"},                                    // Go to album
    {"38", SGRPlaceGo, "person"},                                         // Go to artist
    {"10", SGRPlaceMore, "dot.radiowaves.left.and.right"},                // Go to radio
    {"39", SGRPlaceMore, "info.circle"},                                  // View song credits
    {"0", SGRPlaceNone, "shuffle"},                                       // Shuffle and Sleep timer: the quick buttons
    {"51", SGRPlaceNone, "moon"},
};

static const SGRPlayerMenuKnownRow *knownRow(NSString *identifier) {
    for (size_t i = 0; i < sizeof(kKnown) / sizeof(kKnown[0]); i++) {
        if ([identifier isEqualToString:@(kKnown[i].identifier)]) return &kKnown[i];
    }
    return NULL;
}

static UIImage *symbol(NSString *name) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular];
    return name ? [UIImage systemImageNamed:name withConfiguration:config] : nil;
}

#pragma mark - the player's ⋯

@interface SGRPlayerMoreTapWatcher : NSObject <UIGestureRecognizerDelegate>
@end

@implementation SGRPlayerMoreTapWatcher
- (void)tapped:(id)sender {
    UIView *button = [sender isKindOfClass:UIGestureRecognizer.class] ? ((UIGestureRecognizer *)sender).view : sender;
    sgr_moreButton = button;
    sgr_moreTappedAt = CACurrentMediaTime();
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
@end

void SGRPlayerMenuComesFrom(UIView *button) {
    sgr_moreButton = button;
    sgr_moreTappedAt = CACurrentMediaTime();
}

void SGRPlayerMenuWatchMoreButton(UIView *button) {
    if (!sgr_menuOn || !button || objc_getAssociatedObject(button, &kWatchedKey)) return;
    static SGRPlayerMoreTapWatcher *watcher;
    if (!watcher) watcher = [SGRPlayerMoreTapWatcher new];
    objc_setAssociatedObject(button, &kWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([button isKindOfClass:UIControl.class]) {
        [(UIControl *)button addTarget:watcher action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside | UIControlEventPrimaryActionTriggered];
    }
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:watcher action:@selector(tapped:)];
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesEnded = NO;
    tap.delegate = watcher;
    [button addGestureRecognizer:tap];
}

#pragma mark - Spotify's rows, read

@interface SGRPlayerMenuSpotifyRow : NSObject
@property (nonatomic, strong) NSIndexPath *indexPath;
@property (nonatomic, copy) NSString *identifier, *title, *subtitle;
@property (nonatomic, strong) UIImage *image;
@property (nonatomic) BOOL disabled;
@end

@implementation SGRPlayerMenuSpotifyRow
@end

static UITableView *tableIn(UIView *root, int depth) {
    if ([root isKindOfClass:UITableView.class]) return (UITableView *)root;
    if (!root || depth > 6) return nil;
    for (UIView *child in root.subviews) {
        UITableView *table = tableIn(child, depth + 1);
        if (table) return table;
    }
    return nil;
}

static NSInteger rowCount(UITableView *table) {
    NSInteger rows = 0;
    for (NSInteger section = 0; section < table.numberOfSections; section++) rows += [table numberOfRowsInSection:section];
    return rows;
}

// The ListRow of a cell: the control that carries the item's number.
static UIControl *listRowIn(UITableViewCell *cell) {
    __block UIControl *found = nil;
    SGForEachView(cell.contentView, ^(UIView *v) {
        if (!found && [v isKindOfClass:UIControl.class] && v.accessibilityIdentifier.length) found = (UIControl *)v;
    });
    return found;
}

static BOOL shown(UIView *view, UIView *within) {
    for (UIView *v = view; v && v != within; v = v.superview) {
        if (v.hidden || v.alpha < 0.01) return NO;
    }
    return YES;
}

// The rows Hide clutter leaves out, by number; the two without a number of their own by their English words.
static BOOL isClutter(SGRPlayerMenuSpotifyRow *row) {
    static NSDictionary<NSString *, NSString *> *parts;
    if (!parts) parts = @{@"76": SGDeclutterMenuJam, @"51": SGDeclutterMenuSleep, @"39": SGDeclutterMenuCredits,
                          @"58": SGDeclutterMenuTaste, @"59": SGDeclutterMenuTaste};
    NSString *part = parts[row.identifier];
    if (!part && [row.title hasSuffix:@"concerts"]) part = SGDeclutterMenuConcerts;
    if (!part && [row.title hasSuffix:@"Spotify Code"]) part = SGDeclutterMenuCode;
    return part && SGDeclutter(part);
}

static SGRPlayerMenuSpotifyRow *readRow(UITableViewCell *cell, NSIndexPath *indexPath) {
    UIControl *control = listRowIn(cell);
    if (!control) return nil;
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    __block UIImageView *glyph = nil;
    SGForEachView(control, ^(UIView *v) {
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length && shown(v, control)) [labels addObject:(UILabel *)v];
        if (!glyph && [v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image && v.bounds.size.width <= 40 && shown(v, control)) glyph = (UIImageView *)v;
    });
    if (!labels.count) return nil;
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGPoint pa = [a convertPoint:CGPointZero toView:control], pb = [b convertPoint:CGPointZero toView:control];
        if (fabs(pa.y - pb.y) > 1) return pa.y < pb.y ? NSOrderedAscending : NSOrderedDescending;
        return pa.x < pb.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    SGRPlayerMenuSpotifyRow *row = [SGRPlayerMenuSpotifyRow new];
    row.indexPath = indexPath;
    row.identifier = control.accessibilityIdentifier;
    row.title = labels[0].text;
    if (labels.count > 1) row.subtitle = labels[1].text;
    // "Lyrics • Off" is one label of Spotify's: its state goes under the words, the way the Music app puts it.
    NSRange dot = [row.title rangeOfString:@" • "];
    if (!row.subtitle && dot.location != NSNotFound && dot.location > 0) {
        row.subtitle = [row.title substringFromIndex:NSMaxRange(dot)];
        row.title = [row.title substringToIndex:dot.location];
    }
    row.image = glyph.image;
    row.disabled = !control.enabled || !shown(control, cell);
    return row;
}

static void withEveryCell(UITableView *table, void (^block)(void)) {
    CGRect saved = table.bounds;
    [table layoutIfNeeded];
    UIEdgeInsets insets = table.adjustedContentInset;
    BOOL grown = NO;
    for (int round = 0; round < 3; round++) {
        NSInteger sections = table.numberOfSections;
        CGFloat content = table.contentSize.height;
        if (sections) content = MAX(content, CGRectGetMaxY([table rectForSection:sections - 1]));
        CGRect wanted = CGRectMake(saved.origin.x, -insets.top, saved.size.width, MAX(content + insets.top + insets.bottom, saved.size.height));
        if (CGRectEqualToRect(table.bounds, wanted)) break;
        table.bounds = wanted;
        grown = YES;
        [table layoutIfNeeded];
    }
    block();
    if (grown) {
        table.bounds = saved;
        [table layoutIfNeeded];
    }
}

static NSArray<SGRPlayerMenuSpotifyRow *> *readRows(UITableView *table, BOOL *complete) {
    NSInteger count = rowCount(table);
    *complete = NO;
    if (!count) return @[];
    NSMutableArray<SGRPlayerMenuSpotifyRow *> *rows = [NSMutableArray array];
    __block NSInteger cells = 0;
    withEveryCell(table, ^{
        for (NSInteger section = 0; section < table.numberOfSections; section++) {
            for (NSInteger item = 0; item < [table numberOfRowsInSection:section]; item++) {
                NSIndexPath *indexPath = [NSIndexPath indexPathForRow:item inSection:section];
                UITableViewCell *cell = [table cellForRowAtIndexPath:indexPath];
                if (cell) cells++;
                SGRPlayerMenuSpotifyRow *row = cell ? readRow(cell, indexPath) : nil;
                if (row) [rows addObject:row];
            }
        }
    });
    *complete = cells == count;
    if (!*complete) {
        static int logged;
        if (logged++ < 3) SGLog(@"redesign player menu: %ld of the table's %ld rows had a cell to read", (long)cells, (long)count);
    }
    return rows;
}

static NSString *signatureOf(NSArray<SGRPlayerMenuSpotifyRow *> *rows) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (SGRPlayerMenuSpotifyRow *row in rows) [parts addObject:[NSString stringWithFormat:@"%@=%@|%@|%d", row.identifier, row.title, row.subtitle ?: @"", row.disabled]];
    return [parts componentsJoinedByString:@", "];
}

// Every number once, with its words and where it went, so kKnown can grow from the log.
static void logNumbers(NSArray<SGRPlayerMenuSpotifyRow *> *rows) {
    static NSMutableSet<NSString *> *seen;
    if (!seen) seen = [NSMutableSet set];
    NSMutableArray<NSString *> *fresh = [NSMutableArray array];
    for (SGRPlayerMenuSpotifyRow *row in rows) {
        if ([seen containsObject:row.identifier]) continue;
        [seen addObject:row.identifier];
        [fresh addObject:[NSString stringWithFormat:@"%@ \"%@\"%@", row.identifier, row.title, knownRow(row.identifier) ? @"" : @" (under More)"]];
    }
    if (fresh.count) SGLog(@"redesign player menu: Spotify's rows %@", [fresh componentsJoinedByString:@", "]);
}

#pragma mark - the rows of the last menu

static NSArray<SGRPlayerMenuSpotifyRow *> *sgr_lastRows;
static NSString *sgr_lastSignature;

static NSArray<SGRPlayerMenuSpotifyRow *> *lastRows(void) {
    if (sgr_lastRows) return sgr_lastRows;
    NSData *data = [NSUserDefaults.standardUserDefaults dataForKey:lastRowsKey()];
    if (!data) return nil;
    NSSet *classes = [NSSet setWithObjects:NSArray.class, NSDictionary.class, NSString.class, NSNumber.class, UIImage.class, nil];
    id stored = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:data error:nil];
    NSMutableArray<SGRPlayerMenuSpotifyRow *> *rows = [NSMutableArray array];
    for (NSDictionary *entry in [stored isKindOfClass:NSArray.class] ? stored : @[]) {
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"id"] isKindOfClass:NSString.class] || ![entry[@"title"] isKindOfClass:NSString.class]) continue;
        SGRPlayerMenuSpotifyRow *row = [SGRPlayerMenuSpotifyRow new];
        row.identifier = entry[@"id"];
        row.title = entry[@"title"];
        row.subtitle = [entry[@"subtitle"] isKindOfClass:NSString.class] ? entry[@"subtitle"] : nil;
        row.image = [entry[@"image"] isKindOfClass:UIImage.class] ? entry[@"image"] : nil;
        row.disabled = [entry[@"disabled"] boolValue];
        [rows addObject:row];
    }
    sgr_lastRows = rows.count ? rows : nil;
    sgr_lastSignature = sgr_lastRows ? signatureOf(sgr_lastRows) : nil;
    return sgr_lastRows;
}

// Kept only when they differ from what is kept. A row the card draws with a glyph of its own keeps no picture.
static void keepRows(NSArray<SGRPlayerMenuSpotifyRow *> *rows, NSString *signature) {
    if ([signature isEqualToString:sgr_lastSignature]) return;
    sgr_lastRows = rows;
    sgr_lastSignature = signature;
    NSMutableArray *stored = [NSMutableArray array], *bare = [NSMutableArray array];
    for (SGRPlayerMenuSpotifyRow *row in rows) {
        NSMutableDictionary *entry = [@{@"id": row.identifier, @"title": row.title, @"disabled": @(row.disabled)} mutableCopy];
        if (row.subtitle) entry[@"subtitle"] = row.subtitle;
        [bare addObject:[entry copy]];
        if (row.image && !knownRow(row.identifier)) entry[@"image"] = row.image;
        [stored addObject:entry];
    }
    // A picture that does not archive costs the pictures, not the rows.
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:stored requiringSecureCoding:YES error:nil]
        ?: [NSKeyedArchiver archivedDataWithRootObject:bare requiringSecureCoding:YES error:nil];
    if (data) [NSUserDefaults.standardUserDefaults setObject:data forKey:lastRowsKey()];
}

#pragma mark - the takeover of one sheet

@interface SGRPlayerMenuTakeover : NSObject
@property (nonatomic, weak) UIViewController *menu;
@property (nonatomic, weak) UIViewController *sheet;   // the presented container the menu is in
@property (nonatomic, strong) SGRPlayerMenuCard *card;
@property (nonatomic, strong) UIImageView *podPicture;   // Pod: its Now Playing, behind the scrim
@property (nonatomic, strong) UIControl *catcher;      // under the card: the dimming, and a tap outside
@property (nonatomic, weak) UIView *button;
@property (nonatomic, copy) NSString *signature;
@property (nonatomic) BOOL hasRows, complete, revealed, closing, grown;
// Showing the last menu's rows until Spotify's are in; a row tapped meanwhile, fired once they are.
@property (nonatomic) BOOL provisional;
@property (nonatomic, copy) NSString *pendingIdentifier;
@property (nonatomic) NSTimeInterval pendingAt;
// Spotify's rows as last read, by number, for a row of the card made from the last menu's to fire.
@property (nonatomic, copy) NSDictionary<NSString *, SGRPlayerMenuSpotifyRow *> *rowsByIdentifier;
@property (nonatomic) NSTimeInterval tappedAt;
@property (nonatomic, strong) NSTimer *poll;
@property (nonatomic, strong) id speedObserver;
@end

@implementation SGRPlayerMenuTakeover
- (void)dealloc {
    if (_speedObserver) [NSNotificationCenter.defaultCenter removeObserver:_speedObserver];
    [_poll invalidate];
}

- (void)catcherTapped {
    UIViewController *sheet = self.sheet;
    SGLog(@"redesign player menu: a tap outside the card closes it");
    [sheet dismissViewControllerAnimated:YES completion:nil];
}
@end

static void fire(SGRPlayerMenuTakeover *t, SGRPlayerMenuSpotifyRow *row);

static UIViewController *presentedSheet(UIViewController *menu) {
    UIViewController *top = menu;
    while (top.parentViewController) top = top.parentViewController;
    return top.presentingViewController ? top : nil;
}

static UIView *sheetViewOf(UIViewController *sheet) {
    return sheet.presentationController.presentedView ?: sheet.viewIfLoaded;
}

static UIView *dimmingIn(UIView *container) {
    return SGRFindByIdentifier(container, @"Components.UI.SheetPresentation.Dimming", &kDimmingKey);
}

static void hideSystemDimming(UIView *container) {
    static Class dimmingClass;
    if (!dimmingClass) dimmingClass = NSClassFromString(@"UIDimmingView");
    UIWindow *window = container.window;
    if (!dimmingClass || !window) return;
    NSHashTable *hidden = objc_getAssociatedObject(container, &kHiddenDimmingsKey);
    NSMutableArray<UIView *> *level = [window.subviews mutableCopy];
    for (int depth = 0; depth < 3 && level.count; depth++) {
        NSMutableArray<UIView *> *next = [NSMutableArray array];
        for (UIView *view in level) {
            if ([view isKindOfClass:dimmingClass]) {
                if (view.hidden) continue;
                view.hidden = YES;
                if (view.superview != container) {
                    if (!hidden) {
                        hidden = [NSHashTable weakObjectsHashTable];
                        objc_setAssociatedObject(container, &kHiddenDimmingsKey, hidden, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    [hidden addObject:view];
                }
            } else {
                [next addObjectsFromArray:view.subviews];
            }
        }
        level = next;
    }
}

static void showSystemDimming(UIView *container) {
    NSHashTable *hidden = objc_getAssociatedObject(container, &kHiddenDimmingsKey);
    for (UIView *view in hidden) view.hidden = NO;
    objc_setAssociatedObject(container, &kHiddenDimmingsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void hidePresentation(UIView *sheet, UIView *container) {
    CALayer *mask = objc_getAssociatedObject(sheet, &kMaskKey);
    if (sheet && !mask) {
        mask = [CALayer layer];
        mask.frame = CGRectMake(0, 0, 1, 1);
        mask.backgroundColor = UIColor.clearColor.CGColor;
        objc_setAssociatedObject(sheet, &kMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(sheet, &kSavedMaskKey, sheet.layer.mask ?: (id)NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (sheet.layer.mask != mask) sheet.layer.mask = mask;
    if (!sheet.hidden) sheet.hidden = YES;
    if (sheet.userInteractionEnabled) sheet.userInteractionEnabled = NO;
    sheet.accessibilityElementsHidden = YES;
    UIView *dimming = dimmingIn(container);
    if (dimming && !dimming.hidden) dimming.hidden = YES;
    hideSystemDimming(container);
}

static void showPresentation(UIView *sheet, UIView *container) {
    dimmingIn(container).hidden = NO;
    showSystemDimming(container);
    id saved = objc_getAssociatedObject(sheet, &kSavedMaskKey);
    sheet.alpha = 0;
    sheet.hidden = NO;
    sheet.layer.mask = saved == NSNull.null ? nil : saved;
    objc_setAssociatedObject(sheet, &kMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(sheet, &kSavedMaskKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    sheet.userInteractionEnabled = YES;
    sheet.accessibilityElementsHidden = NO;
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ sheet.alpha = 1; } completion:nil];
}

static void hideSheet(SGRPlayerMenuTakeover *t, UIView *container) {
    hidePresentation(sheetViewOf(t.sheet), container);
}

static void placeCard(SGRPlayerMenuTakeover *t, UIView *container) {
    if (!t.revealed) hideSheet(t, container);
    UIView *button = t.button;
    CGRect anchor = button.window && button.window == container.window ? [button convertRect:button.bounds toView:container] : CGRectNull;
    CGFloat width = SGRPlayerMenuWidth, right, top;
    if (!CGRectIsNull(anchor)) {
        right = CGRectGetMaxX(anchor) - 2;
        top = CGRectGetMinY(anchor) + 2;
    } else {
        right = container.bounds.size.width - SGRSideMargin;
        top = container.safeAreaInsets.top + SGRGrid;
    }
    CGFloat x = MAX(SGRSideMargin, right - width);
    CGFloat bottom = container.bounds.size.height - MAX(container.safeAreaInsets.bottom, SGRSideMargin) - SGRGrid;
    BOOL up = !CGRectIsNull(anchor) && CGRectGetMidY(anchor) > container.bounds.size.height / 2;   // Apple Music's, low on the page
    CGFloat highest = container.safeAreaInsets.top + SGRGrid;
    if (SGRPodTheme()) {   // Pod: the song menu's sheet, the display's width, from the foot (docs/concepts/ipod/menus.html)
        up = YES;
        x = 0;
        width = container.bounds.size.width;
        bottom = container.bounds.size.height;
        anchor = CGRectMake(0, 0, 0, bottom);
    } else if (SGRTermTheme()) {
        up = YES;
        x = 12;
        width = container.bounds.size.width - 24;
        bottom = container.bounds.size.height - 48;
        anchor = CGRectMake(0, 0, 0, bottom);
    }
    if (SGRDeckTheme() && !SGRTermTheme()) {   // Amp '97: a window over the player
        up = YES;
        x = 8;
        width = container.bounds.size.width - 16;
        bottom = container.bounds.size.height - 40;
        anchor = CGRectMake(0, 0, 0, bottom);
    }
    if (up) bottom = CGRectGetMaxY(anchor), top = highest;
    t.card.maxHeight = MAX(120, bottom - top);
    if (fabs(t.card.bounds.size.width - width) > 0.5) t.card.bounds = CGRectMake(0, 0, width, t.card.bounds.size.height);
    CGFloat height = MIN(t.card.preferredHeight, t.card.maxHeight);
    if (up) top = MAX(highest, bottom - height);
    // Bounds and centre, not the frame: the card may be mid-growth, under a transform.
    t.card.bounds = CGRectMake(0, 0, width, height);
    t.card.center = CGPointMake(x + width / 2, top + height / 2);
    t.catcher.frame = container.bounds;
}

static CGPoint anchorInCard(SGRPlayerMenuTakeover *t) {
    UIView *button = t.button;
    if (!button.window) return CGPointMake(t.card.bounds.size.width - SGRGlassCircleSize / 2, SGRGlassCircleSize / 2);
    return [button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds)) toView:t.card];
}

static void closeCard(SGRPlayerMenuTakeover *t) {
    if (t.closing) return;
    t.closing = YES;
    SGRPlayerMenuCard *card = t.card;
    UIControl *catcher = t.catcher;
    catcher.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ catcher.alpha = 0; } completion:^(BOOL finished) { [catcher removeFromSuperview]; }];
    UIImageView *picture = t.podPicture;
    [card shrinkAway:^{ [card removeFromSuperview]; [picture removeFromSuperview]; }];
}

// Spotify's sheet as Spotify draws it, and the card gone.
static void reveal(SGRPlayerMenuTakeover *t, NSString *why) {
    if (t.revealed || t.closing) return;
    t.revealed = YES;
    SGLog(@"redesign player menu: Spotify's sheet shown, %@", why);
    objc_setAssociatedObject(t.sheet, &kClaimKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    showPresentation(sheetViewOf(t.sheet), t.sheet.presentationController.containerView);
    closeCard(t);
    t.closing = NO;
}

static void hold(SGRPlayerMenuTakeover *t, SGRPlayerMenuSpotifyRow *row) {
    NSTimeInterval at = CACurrentMediaTime();
    t.pendingIdentifier = row.identifier;
    t.pendingAt = at;
    SGLog(@"redesign player menu: \"%@\" (%@) tapped %.2f s after the ⋯, before Spotify's rows are in, held", row.title, row.identifier, at - t.tappedAt);
    __weak SGRPlayerMenuTakeover *weak = t;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRowsWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRPlayerMenuTakeover *strong = weak;
        if (!strong || !strong.pendingIdentifier || strong.pendingAt != at) return;
        reveal(strong, [NSString stringWithFormat:@"a row was tapped and Spotify's rows are still not in %.0f s later", kRowsWait]);
    });
}

#pragma mark building the card

static SGRPlayerMenuItem *itemFor(SGRPlayerMenuTakeover *t, SGRPlayerMenuSpotifyRow *row, const SGRPlayerMenuKnownRow *known) {
    __weak SGRPlayerMenuTakeover *weak = t;
    UIImage *image = (known ? symbol(@(known->symbol)) : nil) ?: row.image;
    NSString *identifier = row.identifier;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:row.title image:image action:^{
        SGRPlayerMenuTakeover *strong = weak;
        if (!strong) return;
        if (strong.provisional) {
            hold(strong, row);
            return;
        }
        fire(strong, strong.rowsByIdentifier[identifier] ?: row);
    }];
    item.subtitle = row.subtitle;
    item.disabled = row.disabled;
    item.key = row.identifier;
    item.destructive = known && known->place == SGRPlaceDestructive;
    return item;
}

// Both stay on the card when tapped and say what they are now; the player's state comes back later than the tap.
static SGRPlayerMenuItem *shuffleItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    __block BOOL on = SGPlayerState().options.shufflingContext;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Shuffle" image:symbol(@"shuffle") action:^{
        on = !on;
        [(id<SPTPlayer>)SGKaraokePlayer() setShufflingContext:on];
        [weak.card update:@"spotifyglass.shuffle" with:^(SGRPlayerMenuItem *button) { button.on = on; }];
    }];
    item.key = @"spotifyglass.shuffle";
    item.on = on;
    return item;
}

static void showRepeat(SGRPlayerMenuItem *button, NSUInteger mode) {
    button.on = mode > 0;
    button.badge = mode == 2 ? @"1" : nil;
    button.subtitle = mode == 2 ? @"One song" : mode ? @"On" : @"Off";   // read out, not shown
}

static SGRPlayerMenuItem *repeatItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    SPTPlayerState *state = SGPlayerState();
    __block NSUInteger mode = state.options.repeatingTrack ? 2 : state.options.repeatingContext ? 1 : 0;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Repeat" image:symbol(@"repeat") action:^{
        id<SPTPlayer> player = (id<SPTPlayer>)SGKaraokePlayer();   // off, everything, one song, off
        mode = (mode + 1) % 3;
        [player setRepeatingContext:mode == 1];
        [player setRepeatingTrack:mode == 2];
        [weak.card update:@"spotifyglass.repeat" with:^(SGRPlayerMenuItem *button) { showRepeat(button, mode); }];
    }];
    item.key = @"spotifyglass.repeat";
    showRepeat(item, mode);
    return item;
}

static SGRPlayerMenuItem *lockScreenStyleItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Lock Screen" image:symbol(@"lock") action:nil];
    item.key = @"spotifyglass.lockScreenStyle";
    NSString *current = SGLockScreenCurrentStarView() ?: @"default";
    item.subtitle = SGLockScreenStarViewName(current);
    NSMutableArray<SGRPlayerMenuItem *> *choices = [NSMutableArray array];
    for (NSString *view in SGLockScreenAvailableStarViews()) {
        SGRPlayerMenuItem *choice = [SGRPlayerMenuItem itemWithTitle:SGLockScreenStarViewName(view) image:nil action:^{
            SGLockScreenStarSelectView(view);
            [weak.card setSubtitle:SGLockScreenStarViewName(view) forKey:@"spotifyglass.lockScreenStyle"];
        }];
        choice.key = [@"spotifyglass.lockScreenStyle." stringByAppendingString:view];
        choice.choice = YES;
        choice.on = [view isEqualToString:current];
        [choices addObject:choice];
    }
    item.children = choices;
    return item;
}

static SGRPlayerMenuItem *backgroundStyleItem(SGRPlayerMenuTakeover *takeover) {
    NSArray<NSString *> *names = SGRPlayerBackgroundNames();
    SGRPlayerBackgroundKind current = SGRPlayerBackground();
    __weak SGRPlayerMenuTakeover *weak = takeover;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Background"
                                                         image:symbol(@"circle.lefthalf.filled") action:nil];
    item.key = @"spotifyglass.playerBackground";
    item.subtitle = names[(NSUInteger)current];
    NSMutableArray<SGRPlayerMenuItem *> *choices = [NSMutableArray arrayWithCapacity:names.count];
    for (NSUInteger index = 0; index < names.count; index++) {
        SGRPlayerBackgroundKind kind = (SGRPlayerBackgroundKind)index;
        SGRPlayerMenuItem *choice = [SGRPlayerMenuItem itemWithTitle:names[index] image:nil action:^{
            SGRPlayerMenuSetBackground(kind);
            [weak.card setSubtitle:SGRPlayerBackgroundNames()[(NSUInteger)kind] forKey:@"spotifyglass.playerBackground"];
        }];
        choice.key = [NSString stringWithFormat:@"spotifyglass.playerBackground.%lu", (unsigned long)index];
        choice.choice = YES;
        choice.on = kind == current;
        [choices addObject:choice];
    }
    item.children = choices;
    return item;
}

// Pod, Amp '97 and Terminal draw their own player: of the six backgrounds only "the cover moves" means anything there.
// The same setting as the Moving cover switch on the theme's Customize page (App/Themes/ThemeOptions.m).
static BOOL ownPlayerTheme(void) {
    return SGRPodTheme() || SGRDeckTheme() || SGRTermTheme();
}

static SGRPlayerMenuItem *movingCoverItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    __block BOOL on = SGRPlayerBackground() == SGRPlayerBackgroundAnimated;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Moving Cover" image:symbol(@"play.square.stack") action:^{
        on = !on;
        NSString *theme = SGThemeNow() ?: @"";
        // an older ⋯ choice for this theme would win over the switch: the switch is the one setting now
        NSMutableDictionary *chosen = [[NSUserDefaults.standardUserDefaults dictionaryForKey:SGRKeyPlayerBackgroundChosen] mutableCopy];
        if (chosen[theme]) {
            [chosen removeObjectForKey:theme];
            [NSUserDefaults.standardUserDefaults setObject:chosen forKey:SGRKeyPlayerBackgroundChosen];
        }
        SGSetThemeOptionOf(theme, @"motion", @(on));
        [weak.card setSubtitle:on ? @"On" : @"Off" forKey:@"spotifyglass.movingCover"];
        SGLog(@"redesign player: moving cover %@ from the menu", on ? @"on" : @"off");
    }];
    item.key = @"spotifyglass.movingCover";
    item.subtitle = on ? @"On" : @"Off";
    return item;
}

static SGRPlayerMenuItem *lyricsBlurItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    __block BOOL on = SGRPlayerMotionLyricsBlurEnabled();
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Blur Behind" image:symbol(@"drop.halffull") action:^{
        if (!SGKaraokePlayingTrack().length) {
            SGLog(@"redesign player menu: cannot change lyrics blur without a playing track");
            return;
        }
        on = !on;
        SGRPlayerMotionSetLyricsBlurEnabled(on);
        [weak.card setSubtitle:on ? @"On" : @"Off" forKey:@"spotifyglass.playerLyricsBlur"];
    }];
    item.key = @"spotifyglass.playerLyricsBlur";
    item.subtitle = on ? @"On" : @"Off";
    item.disabled = !SGKaraokePlayingTrack().length;
    return item;
}

static SGRPlayerMenuItem *lyricsSourceItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    NSArray<SGLyricsProvider *> *providers = SGLyricsAllProviders();
    NSString *track = SGKaraokePlayingTrack();
    NSString *selectedKey = SGLyricsProviderForTrack(track);
    SGLyricsProvider *selectedProvider = SGLyricsProviderFor(selectedKey);
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Source"
                                                         image:symbol(@"text.quote") action:nil];
    item.key = @"spotifyglass.playerLyricsSource";
    item.subtitle = selectedProvider.name ?: @"Automatic";
    item.disabled = !track.length;

    NSMutableArray<SGRPlayerMenuItem *> *choices = [NSMutableArray arrayWithCapacity:providers.count + 1];
    SGRPlayerMenuItem *automatic = [SGRPlayerMenuItem itemWithTitle:@"Automatic" image:nil action:^{
        NSString *currentTrack = SGKaraokePlayingTrack();
        if (!currentTrack.length) {
            SGLog(@"redesign player menu: cannot change lyrics source without a playing track");
            return;
        }
        SGKaraokeSetProviderForTrack(currentTrack, nil);
        SGRPlayerLyricsChanged();
        [weak.card setSubtitle:@"Automatic" forKey:@"spotifyglass.playerLyricsSource"];
    }];
    automatic.key = @"spotifyglass.playerLyricsSource.automatic";
    automatic.choice = YES;
    automatic.on = !selectedProvider;
    [choices addObject:automatic];

    for (SGLyricsProvider *provider in providers) {
        NSString *providerKey = provider.key;
        NSString *providerName = provider.name;
        SGRPlayerMenuItem *choice = [SGRPlayerMenuItem itemWithTitle:providerName image:nil action:^{
            NSString *currentTrack = SGKaraokePlayingTrack();
            if (!currentTrack.length) {
                SGLog(@"redesign player menu: cannot change lyrics source without a playing track");
                return;
            }
            SGKaraokeSetProviderForTrack(currentTrack, providerKey);
            SGRPlayerLyricsChanged();
            [weak.card setSubtitle:providerName forKey:@"spotifyglass.playerLyricsSource"];
        }];
        choice.key = [@"spotifyglass.playerLyricsSource." stringByAppendingString:providerKey];
        choice.choice = YES;
        choice.on = [providerKey isEqualToString:selectedProvider.key];
        [choices addObject:choice];
    }
    item.children = choices;
    return item;
}

static void leaveFor(SGRPlayerMenuTakeover *t, void (^work)(UIViewController *presenter));

static SGRPlayerMenuItem *editInfoItem(SGRPlayerMenuTakeover *takeover) {
    // Capture the track represented by this menu so a later track change cannot redirect the edit.
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uri = SGURIString(track.URI);
    if (![uri hasPrefix:@"spotify:track:"] && !SGLocalFileIs(uri)) return nil;
    NSDictionary *metadata = SGTrackOriginalMetadata(track) ?: track.metadata;
    NSString *albumURI = [metadata[@"album_uri"] isKindOfClass:NSString.class] ? metadata[@"album_uri"] : nil;
    __weak SGRPlayerMenuTakeover *weak = takeover;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Edit Info" image:symbol(@"pencil") action:^{
        SGRPlayerMenuTakeover *strong = weak;
        if (strong) leaveFor(strong, ^(UIViewController *presenter) { SGTrackPresentEditor(presenter, uri, albumURI, metadata); });
    }];
    item.key = @"spotifyglass.editInfo";
    return item;
}

// A–B loop (Shared/Player/ABLoop.h): A and B from where the song is now, and Clear.
static SGRPlayerMenuItem *abLoopItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"A–B Loop" image:symbol(@"repeat") action:nil];
    item.key = @"spotifyglass.abLoop";
    item.subtitle = SGABLoopSummary() ?: @"Off";
    void (^show)(void) = ^{ [weak.card setSubtitle:SGABLoopSummary() ?: @"Off" forKey:@"spotifyglass.abLoop"]; };
    SGRPlayerMenuItem *a = [SGRPlayerMenuItem itemWithTitle:@"Set A Here" image:nil action:^{ SGABLoopSetA(); show(); }];
    a.key = @"spotifyglass.abLoop.a";
    SGRPlayerMenuItem *b = [SGRPlayerMenuItem itemWithTitle:@"Set B Here" image:nil action:^{ SGABLoopSetB(); show(); }];
    b.key = @"spotifyglass.abLoop.b";
    SGRPlayerMenuItem *clear = [SGRPlayerMenuItem itemWithTitle:@"Clear Loop" image:nil action:^{ SGABLoopClear(); show(); }];
    clear.key = @"spotifyglass.abLoop.clear";
    item.children = @[a, b, clear];
    return item;
}

static void showSpeed(SGRPlayerMenuItem *button) {
    button.face = [NSString stringWithFormat:@"%.4g×", round(SGPlayerSpeed() * 100) / 100];
    button.on = SGSpeedPitchSummary().length > 0;
}

// Speed, pitch and reverb's sliders, and the A–B loop. The speed button opens it too.
static SGRPlayerMenuItem *soundItem(SGRPlayerMenuTakeover *takeover) {
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Sound" image:symbol(@"slider.horizontal.3") action:nil];
    item.key = @"spotifyglass.speedPitch";
    item.subtitle = SGSpeedPitchSummary();
    item.makeExpansion = ^UIView *{ return SGSpeedPitchPanelMake(); };
    item.expansionHeight = SGSpeedPitchPanelHeight();
    item.children = @[abLoopItem(takeover)];
    return item;
}

static SGRPlayerMenuItem *speedButton(SGRPlayerMenuItem *sound) {
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Speed" image:nil action:nil];
    item.key = @"spotifyglass.speedButton";
    item.target = sound;
    showSpeed(item);
    return item;
}

// Closes the menu and Spotify's sheet under it, then does `work` from the player.
static void leaveFor(SGRPlayerMenuTakeover *t, void (^work)(UIViewController *presenter)) {
    UIViewController *sheet = t.sheet, *presenter = sheet.presentingViewController;
    if (!sheet || !presenter) {
        SGLog(@"redesign player menu: nothing to open a page of the mod's from");
        return;
    }
    closeCard(t);
    [sheet dismissViewControllerAnimated:NO completion:^{ work(presenter); }];
}

// Web Jam (Shared/Jam/Jam.h): its page, and while in one the code and the way out too, first on the menu.
static SGRPlayerMenuItem *jamItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    void (^page)(void) = ^{
        SGRPlayerMenuTakeover *strong = weak;
        if (strong) leaveFor(strong, ^(UIViewController *presenter) {
            UIViewController *jam = SGJamPage();
            UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:jam];
            __weak UIViewController *shown = navigation;
            jam.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithPrimaryAction:[UIAction actionWithTitle:@"Done" image:nil identifier:nil handler:^(UIAction *a) { [shown dismissViewControllerAnimated:YES completion:nil]; }]];
            SGPresentDark(navigation);
            [presenter presentViewController:navigation animated:YES completion:nil];
        });
    };
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Web Jam" image:symbol(@"person.2.wave.2") action:page];
    item.key = @"spotifyglass.jam";
    if (SGJamCurrentPhase() == SGJamOff) return item;
    item.action = nil;
    item.subtitle = SGJamStatus();
    SGRPlayerMenuItem *share = [SGRPlayerMenuItem itemWithTitle:@"Share Code" image:nil action:^{ SGJamShare(); }];
    share.key = @"spotifyglass.jam.share";
    SGRPlayerMenuItem *people = [SGRPlayerMenuItem itemWithTitle:@"People and Settings" image:nil action:page];
    people.key = @"spotifyglass.jam.page";
    SGRPlayerMenuItem *leave = [SGRPlayerMenuItem itemWithTitle:SGJamHosting() ? @"End Jam" : @"Leave Jam" image:nil action:^{
        SGJamLeave();
        [weak catcherTapped];
    }];
    leave.key = @"spotifyglass.jam.leave";
    leave.destructive = YES;
    item.children = @[share, people, leave];
    return item;
}

// The mod's sleep timer (Shared/Player/SleepTimer.h), fading out over its Fade out choice (10 s unless picked).
static NSString *sleepSummary(void) {
    switch (SGSleepTimerCurrentMode()) {
        case SGSleepTimerEndOfTrack: return @"End of song";
        case SGSleepTimerEndOfAlbum: return @"End of album or playlist";
        case SGSleepTimerAtTime: {
            NSTimeInterval left = [SGSleepTimerEnd() timeIntervalSinceNow];
            return left > 0 ? [NSString stringWithFormat:@"%.0f min left", ceil(left / 60)] : @"Off";
        }
        default: return @"Off";
    }
}

static void showSleep(SGRPlayerMenuItem *button) {
    button.on = SGSleepTimerCurrentMode() != SGSleepTimerOff;
    button.subtitle = sleepSummary();
}

static SGRPlayerMenuItem *sleepTimerItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Sleep" image:symbol(@"moon") action:nil];
    item.key = @"spotifyglass.sleepTimer";
    showSleep(item);
    NSMutableArray<SGRPlayerMenuItem *> *choices = [NSMutableArray array];
    void (^add)(NSString *, SGSleepTimerMode, NSTimeInterval) = ^(NSString *title, SGSleepTimerMode mode, NSTimeInterval seconds) {
        SGRPlayerMenuItem *choice = [SGRPlayerMenuItem itemWithTitle:title image:nil action:^{
            SGSetSleepTimer(mode, seconds);
            [weak.card update:@"spotifyglass.sleepTimer" with:^(SGRPlayerMenuItem *button) { showSleep(button); }];
        }];
        choice.key = [@"spotifyglass.sleepTimer." stringByAppendingString:title];
        choice.choice = YES;
        choice.on = mode != SGSleepTimerAtTime && mode == SGSleepTimerCurrentMode();   // a time that runs is said on top instead
        [choices addObject:choice];
    };
    add(@"Off", SGSleepTimerOff, 0);
    add(@"End of Song", SGSleepTimerEndOfTrack, 0);
    add(@"End of Album", SGSleepTimerEndOfAlbum, 0);
    for (NSNumber *minutes in @[@15, @30, @45, @60, @90]) add([NSString stringWithFormat:@"%@ Minutes", minutes], SGSleepTimerAtTime, minutes.doubleValue * 60);
    item.children = choices;
    return item;
}

// Trash bin (Shared/Trash/Trash.h): never play this song, its album or the playlist it plays from.
static SGRPlayerMenuItem *trashItem(SGRPlayerMenuTakeover *takeover) {
    __weak SGRPlayerMenuTakeover *weak = takeover;
    NSDictionary<NSString *, NSString *> *now = SGTrashPlayingNow();
    if (!now[@"track"]) return nil;
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:@"Never Play" image:symbol(@"nosign") action:nil];
    item.key = @"spotifyglass.trash";
    item.subtitle = SGTrashContains(now[@"track"]) ? @"In the bin" : nil;
    NSMutableArray<SGRPlayerMenuItem *> *choices = [NSMutableArray array];
    void (^add)(NSString *, NSString *, SGTrashKind, NSString *, NSString *) = ^(NSString *title, NSString *uri, SGTrashKind kind, NSString *name, NSString *sub) {
        if (!uri) return;
        BOOL inBin = SGTrashContains(uri);
        SGRPlayerMenuItem *choice = [SGRPlayerMenuItem itemWithTitle:inBin ? [@"Take Back " stringByAppendingString:title] : title
                                                               image:nil action:^{
            if (inBin) SGTrashRemove(uri);
            else SGTrashAdd(uri, kind, name, sub);
            [weak.card setSubtitle:inBin ? nil : @"In the bin" forKey:@"spotifyglass.trash"];
            // The song itself goes at once; an album or playlist from its next song.
            if (!inBin && kind == SGTrashTrack) SGTrashSkipNow();
        }];
        choice.destructive = !inBin;
        choice.key = [@"spotifyglass.trash." stringByAppendingString:uri];
        [choices addObject:choice];
    };
    add(@"This Song", now[@"track"], SGTrashTrack, now[@"title"], now[@"artist"]);
    add(@"This Album", now[@"album"], SGTrashAlbum, now[@"albumTitle"] ?: @"Album", now[@"artist"]);
    add(@"This Playlist", now[@"playlist"], SGTrashPlaylist, @"Playlist", now[@"playlist"]);
    item.children = choices;
    return item;
}

// A page of the menu's own.
static SGRPlayerMenuItem *pageOf(NSString *title, NSString *glyph, NSString *key, NSArray<SGRPlayerMenuItem *> *rows) {
    SGRPlayerMenuItem *item = [SGRPlayerMenuItem itemWithTitle:title image:symbol(glyph) action:nil];
    item.key = key;
    item.children = rows;
    return item;
}

// docs/concepts/player-menu: what is used daily on the menu, what is set once or seldom a page in.
static NSArray<SGRPlayerMenuSection *> *sectionsFor(SGRPlayerMenuTakeover *t, NSArray<SGRPlayerMenuSpotifyRow *> *rows) {
    NSMutableArray<SGRPlayerMenuItem *> *tiles = [NSMutableArray array], *go = [NSMutableArray array], *more = [NSMutableArray array], *last = [NSMutableArray array], *words = [NSMutableArray array];
    for (SGRPlayerMenuSpotifyRow *row in rows) {
        if (isClutter(row)) continue;
        const SGRPlayerMenuKnownRow *known = knownRow(row.identifier);
        SGRPlayerMenuItem *item = itemFor(t, row, known);
        switch (known ? known->place : SGRPlaceMore) {
            case SGRPlaceTile:
                // in English the tile says it in a word
                if ([item.title caseInsensitiveCompare:@"Add to playlist"] == NSOrderedSame) item.title = @"Playlist";
                else if ([item.title caseInsensitiveCompare:@"Add to queue"] == NSOrderedSame) item.title = @"Queue";
                [tiles addObject:item];
                break;
            case SGRPlaceGo: [go addObject:item]; break;
            case SGRPlaceDestructive: [last addObject:item]; break;
            case SGRPlaceMore: [more addObject:item]; break;
            case SGRPlaceLyrics:
                if ([item.title caseInsensitiveCompare:@"Lyrics"] == NSOrderedSame) item.title = @"Spotify's Lyrics";
                [words addObject:item];
                break;
            case SGRPlaceNone: break;
        }
    }
    // Both in the Music app's order.
    NSComparator order = ^NSComparisonResult(SGRPlayerMenuItem *a, SGRPlayerMenuItem *b) { return knownRow(a.key) < knownRow(b.key) ? NSOrderedAscending : NSOrderedDescending; };
    [tiles sortUsingComparator:order];
    [go sortUsingComparator:order];
    SGRPlayerMenuItem *sound = soundItem(t), *source = lyricsSourceItem(t);
    SGRPlayerMenuSection *quick = [SGRPlayerMenuSection sectionWithItems:@[shuffleItem(t), repeatItem(t), sleepTimerItem(t), speedButton(sound)] tiles:NO];
    quick.toggles = YES;

    [words insertObject:source atIndex:0];
    if (!SGRTermTheme()) [words insertObject:lyricsBlurItem(t) atIndex:1];   // its lyrics have no blur to choose
    SGRPlayerMenuItem *look = pageOf(@"Look", @"circle.lefthalf.filled", @"spotifyglass.look", @[ownPlayerTheme() ? movingCoverItem(t) : backgroundStyleItem(t), lockScreenStyleItem(t)]);
    SGRPlayerMenuItem *lyrics = pageOf(@"Lyrics", @"quote.bubble", @"spotifyglass.lyrics", words);
    NSMutableArray<SGRPlayerMenuItem *> *mine = [@[sound, lyrics, look] mutableCopy];
    if (SGJamCurrentPhase() != SGJamOff) [go insertObject:jamItem(t) atIndex:0];
    else if (SGJamHasServer()) [more insertObject:jamItem(t) atIndex:0];
    SGRPlayerMenuItem *editInfo = editInfoItem(t), *trash = trashItem(t);
    if (editInfo) [more addObject:editInfo];
    if (trash) [last insertObject:trash atIndex:0];
    if (more.count) [last insertObject:pageOf(@"More", @"ellipsis.circle", @"spotifyglass.more", more) atIndex:0];
    return @[[SGRPlayerMenuSection sectionWithItems:tiles tiles:YES], quick, [SGRPlayerMenuSection sectionWithItems:go tiles:NO],
             [SGRPlayerMenuSection sectionWithItems:mine tiles:NO], [SGRPlayerMenuSection sectionWithItems:last tiles:NO]];
}

#pragma mark firing a row

static void fire(SGRPlayerMenuTakeover *t, SGRPlayerMenuSpotifyRow *row) {
    UITableView *table = tableIn(t.menu.viewIfLoaded, 0);
    __block BOOL fired = NO;
    if (table) {
        withEveryCell(table, ^{
            UITableViewCell *cell = row.indexPath ? [table cellForRowAtIndexPath:row.indexPath] : nil;
            UIControl *control = cell ? listRowIn(cell) : nil;
            // The rows may have moved since they were read: the number is what the row is.
            if (![control.accessibilityIdentifier isEqualToString:row.identifier]) {
                control = nil;
                for (UITableViewCell *visible in table.visibleCells) {
                    UIControl *candidate = listRowIn(visible);
                    if ([candidate.accessibilityIdentifier isEqualToString:row.identifier]) control = candidate;
                }
            }
            if (!control) return;
            SGLog(@"redesign player menu: \"%@\" (%@) fired", row.title, row.identifier);
            SGRActivate(control);
            fired = YES;
        });
    }
    if (!fired) {
        SGLog(@"redesign player menu: \"%@\" (%@) is not in the sheet any more", row.title, row.identifier);
        reveal(t, @"a row could not be fired");
    }
}

static void showSong(SGRPlayerMenuCard *card) {
    SPTPlayerTrack *track = SGPlayerState().track;
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    NSDictionary *edit = track ? SGTrackEditFor(SGURIString(track.URI), metadata[@"album_uri"]) : nil;
    NSString *album = metadata[@"album_title"];
    [card showSong:[edit[@"title"] length] ? edit[@"title"] : track.trackTitle artist:[edit[@"artist"] length] ? edit[@"artist"] : track.artistName
             album:[album isKindOfClass:NSString.class] ? album : nil cover:SGRCoversModeNow() == SGRCoversNone ? nil : SGRNowPlayingArtwork(NULL, NULL)];
}

#pragma mark the pass

static void pass(SGRPlayerMenuTakeover *t) {
    if (t.revealed || t.closing) return;
    UIViewController *menu = t.menu;
    if (!t.sheet) t.sheet = presentedSheet(menu);
    UIView *container = t.sheet.presentationController.containerView;
    if (!container) return;
    hideSheet(t, container);

    if (!t.card) {
        t.catcher = [UIControl new];
        t.catcher.backgroundColor = SGRTermTheme() ? [SGRTermColor(SGRTermPaper) colorWithAlphaComponent:0.78] : [UIColor colorWithWhite:0 alpha:kDimming];
        t.catcher.alpha = 0;
        t.catcher.isAccessibilityElement = NO;
        [t.catcher addTarget:t action:@selector(catcherTapped) forControlEvents:UIControlEventTouchDown];
        t.card = [[SGRPlayerMenuCard alloc] initWithFrame:CGRectZero];
        __weak SGRPlayerMenuTakeover *weak = t;
        t.card.sizeChanged = ^(SGRPlayerMenuCard *card) {
            SGRPlayerMenuTakeover *strong = weak;
            UIView *host = card.superview;
            if (strong && host) placeCard(strong, host);
        };
        if (SGRTermTheme()) showSong(t.card);
        t.card.onEscape = ^{ [weak catcherTapped]; };
        NSArray<SGRPlayerMenuSpotifyRow *> *last = lastRows();
        if (last.count) {
            t.provisional = YES;
            t.signature = signatureOf(last);
            [t.card showSections:sectionsFor(t, last)];
        } else {
            [t.card showLoading];
        }
    }
    if (SGRPodTheme() && !t.podPicture) {
        // Pod's Now Playing behind the scrim, where Spotify's own player (black) would show
        CGRect frame = CGRectZero;
        UIImage *picture = SGRPodPlayerPicture(&frame);
        if (picture) {
            t.podPicture = [[UIImageView alloc] initWithImage:picture];
            t.podPicture.frame = [container convertRect:frame fromView:nil];
            t.podPicture.userInteractionEnabled = NO;
            [container insertSubview:t.podPicture atIndex:0];
        }
    }
    if (t.catcher.superview != container) [container addSubview:t.catcher];
    if (t.card.superview != container) [container addSubview:t.card];
    if (container.subviews.lastObject != t.card) {
        [container bringSubviewToFront:t.catcher];
        [container bringSubviewToFront:t.card];
    }

    UITableView *table = tableIn(menu.viewIfLoaded, 0);
    BOOL complete = NO;
    NSArray<SGRPlayerMenuSpotifyRow *> *rows = table ? readRows(table, &complete) : @[];
    BOOL changed = NO;
    if (rows.count) {
        BOOL first = !t.hasRows;
        t.hasRows = YES;
        t.provisional = NO;
        NSMutableDictionary<NSString *, SGRPlayerMenuSpotifyRow *> *byIdentifier = [NSMutableDictionary dictionary];
        for (SGRPlayerMenuSpotifyRow *row in rows) byIdentifier[row.identifier] = row;
        t.rowsByIdentifier = byIdentifier;
        NSString *signature = signatureOf(rows);
        t.complete = complete;
        if (first) {
            SGLog(@"redesign player menu: Spotify's rows in %.2f s after the tap, %@%@", CACurrentMediaTime() - t.tappedAt,
                  [signature isEqualToString:t.signature] ? @"the last menu's" : t.signature ? @"not the last menu's" : @"none shown before",
                  complete ? @"" : @" (not all of them read yet)");
        }
        if (complete) {
            [t.poll invalidate];
            keepRows(rows, signature);
        }
        SGRPlayerMenuSpotifyRow *pending = t.pendingIdentifier ? byIdentifier[t.pendingIdentifier] : nil;
        if (pending || complete) t.pendingIdentifier = nil;
        if (pending) {
            fire(t, pending);
            if (t.closing || t.revealed) return;
        }
        changed = ![signature isEqualToString:t.signature];
        if (changed) {
            t.signature = signature;
            logNumbers(rows);
            [t.card showSections:sectionsFor(t, rows)];
        }
    }

    if (!t.grown) {
        t.grown = YES;
        placeCard(t, container);
        [t.card layoutIfNeeded];
        [UIView animateWithDuration:0.2 delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ t.catcher.alpha = 1; } completion:nil];
        [t.card growFrom:anchorInCard(t)];
    } else if (changed) {
        [t.card layoutIfNeeded];
        SGRAnimate(SGRMotionLayout, ^{
            placeCard(t, container);
            [t.card layoutIfNeeded];
        }, nil);
    } else {
        placeCard(t, container);
    }
}

static BOOL moreTappedRecently(void) {
    return sgr_moreTappedAt && CACurrentMediaTime() - sgr_moreTappedAt < kMenuAfterTap;
}

// Whether `controller` or one of its children is Spotify's context menu.
static BOOL holdsContextMenu(UIViewController *controller, int depth) {
    if ([NSStringFromClass(controller.class) containsString:@"ContextMenu"]) return YES;
    if (depth > 5) return NO;
    for (UIViewController *child in controller.childViewControllers) {
        if (holdsContextMenu(child, depth + 1)) return YES;
    }
    return NO;
}

BOOL SGRPlayerMenuWillTake(UIViewController *menu) {
    id existing = objc_getAssociatedObject(menu, &kTakeoverKey);
    if (existing) return existing != NSNull.null;
    return moreTappedRecently() || [objc_getAssociatedObject(presentedSheet(menu), &kClaimKey) boolValue];
}

static SGRPlayerMenuTakeover *takeoverFor(UIViewController *menu) {
    id existing = objc_getAssociatedObject(menu, &kTakeoverKey);
    if (existing) return existing == NSNull.null ? nil : existing;
    BOOL claimed = [objc_getAssociatedObject(presentedSheet(menu), &kClaimKey) boolValue];
    if (!moreTappedRecently() && !claimed) {
        objc_setAssociatedObject(menu, &kTakeoverKey, NSNull.null, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return nil;
    }
    SGRPlayerMenuTakeover *t = [SGRPlayerMenuTakeover new];
    t.tappedAt = sgr_moreTappedAt ?: CACurrentMediaTime();
    sgr_moreTappedAt = 0;
    t.menu = menu;
    t.button = sgr_moreButton;
    UIViewController *sheet = presentedSheet(menu);
    if (sheet) objc_setAssociatedObject(sheet, &kTakenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(menu, &kTakeoverKey, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    __weak SGRPlayerMenuTakeover *weak = t;
    t.speedObserver = [NSNotificationCenter.defaultCenter addObserverForName:SGSpeedPitchChangedNotification object:nil
                                                                      queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        [weak.card setSubtitle:note.userInfo[@"summary"] forKey:@"spotifyglass.speedPitch"];
        [weak.card update:@"spotifyglass.speedButton" with:^(SGRPlayerMenuItem *button) { showSpeed(button); }];
        // Pitch following speed folds its slider away, and the panel with it.
        [weak.card setExpansionHeight:SGSpeedPitchPanelHeight() forKey:@"spotifyglass.speedPitch"];
    }];
    t.poll = [NSTimer timerWithTimeInterval:kRowsPoll repeats:YES block:^(NSTimer *timer) {
        SGRPlayerMenuTakeover *strong = weak;
        if (!strong || strong.complete || strong.closing || strong.revealed) {
            [timer invalidate];
            return;
        }
        UITableView *table = tableIn(strong.menu.viewIfLoaded, 0);
        if (table && rowCount(table) > 0) pass(strong);
    }];
    [NSRunLoop.mainRunLoop addTimer:t.poll forMode:NSRunLoopCommonModes];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRowsWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRPlayerMenuTakeover *strong = weak;
        if (!strong || strong.hasRows || strong.closing || strong.revealed) return;
        UITableView *table = tableIn(strong.menu.viewIfLoaded, 0);
        if (table && rowCount(table) > 0) {
            reveal(strong, [NSString stringWithFormat:@"the table has %ld rows and none could be read", (long)rowCount(table)]);
            return;
        }
        SGLog(@"redesign player menu: no rows of Spotify's %.0f s after the tap, still waiting with %@", kRowsWait,
              strong.provisional ? @"the last menu's rows" : @"a spinner");
    });
    SGLog(@"redesign player menu: the ⋯'s sheet taken over");
    return t;
}

#pragma mark - what darkens the screen as the menu opens

static NSString *darkness(UIColor *color) {
    CGFloat white = 1, alpha = 0;
    if (!color || ![color getWhite:&white alpha:&alpha]) {
        CGFloat r, g, b;
        if (![color getRed:&r green:&g blue:&b alpha:&alpha]) return nil;
        white = (r + g + b) / 3;
    }
    return alpha >= 0.3 && white < 0.15 ? [NSString stringWithFormat:@"%.2f@%.2f", white, alpha] : nil;
}

static void findDark(UIView *view, UIView *window, CGFloat alpha, int depth, NSMutableArray<NSString *> *out) {
    if (view.hidden || view.alpha < 0.01 || depth > 40 || out.count > 20) return;
    alpha *= view.alpha;
    CGRect frame = [view convertRect:view.bounds toView:window];
    CGRect screen = CGRectIntersection(frame, window.bounds);
    BOOL covers = !CGRectIsNull(screen) && screen.size.width * screen.size.height > 0.6 * window.bounds.size.width * window.bounds.size.height;
    if (!covers) return;
    NSString *dark = darkness(view.backgroundColor) ?: (view.layer.backgroundColor ? darkness([UIColor colorWithCGColor:view.layer.backgroundColor]) : nil);
    if (dark && alpha > 0.05) {
        [out addObject:[NSString stringWithFormat:@"%@%@ bg %@ alpha %.2f", NSStringFromClass(view.class),
                        view.accessibilityIdentifier.length ? [@" id=" stringByAppendingString:view.accessibilityIdentifier] : @"", dark, alpha]];
    }
    for (UIView *child in view.subviews) findDark(child, window, alpha, depth + 1, out);
}

static void logDarkness(UIView *anyView) {
    static int menus;
    if (menus++ >= 2) return;
    for (NSNumber *after in @[@0, @0.02, @0.05, @0.1, @0.2, @0.4]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(after.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIWindowScene *scene = anyView.window.windowScene;
            NSMutableArray<NSString *> *lines = [NSMutableArray array];
            for (UIWindow *window in scene.windows) {
                if (window.hidden) continue;
                NSMutableArray<NSString *> *dark = [NSMutableArray array];
                findDark(window, window, 1, 0, dark);
                [lines addObject:[NSString stringWithFormat:@"%@ level %.0f: %@", NSStringFromClass(window.class), window.windowLevel,
                                  dark.count ? [dark componentsJoinedByString:@"; "] : @"nothing dark over it"]];
            }
            SGLog(@"redesign player menu: %.2f s after the sheet began: %@", after.doubleValue, [lines componentsJoinedByString:@" | "]);
        });
    }
}

%hook _TtC22NavigationUI_SheetImpl27SheetPresentationController

- (void)presentationTransitionWillBegin {
    %orig;
    UIPresentationController *presentation = (UIPresentationController *)self;
    UIViewController *sheet = presentation.presentedViewController;
    if (!moreTappedRecently() || !holdsContextMenu(sheet, 0)) return;
    objc_setAssociatedObject(sheet, &kClaimKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    hidePresentation(presentation.presentedView, presentation.containerView);
    logDarkness(presentation.containerView ?: presentation.presentingViewController.view);
    // A claimed sheet whose menu is never taken over would stay out of sight with nothing in its place.
    __weak UIPresentationController *weak = presentation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kClaimWait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIPresentationController *strong = weak;
        UIViewController *presented = strong.presentedViewController;
        if (!presented || objc_getAssociatedObject(presented, &kTakenKey) || ![objc_getAssociatedObject(presented, &kClaimKey) boolValue]) return;
        SGLog(@"redesign player menu: no menu taken over in the ⋯'s sheet within %.0f s, the sheet shown", kClaimWait);
        objc_setAssociatedObject(presented, &kClaimKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        showPresentation(strong.presentedView, strong.containerView);
    });
}

- (void)containerViewDidLayoutSubviews {
    %orig;
    UIPresentationController *presentation = (UIPresentationController *)self;
    if ([objc_getAssociatedObject(presentation.presentedViewController, &kClaimKey) boolValue]) {
        hidePresentation(presentation.presentedView, presentation.containerView);
    }
}

%end

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    SGRPlayerMenuTakeover *t = takeoverFor((UIViewController *)self);
    if (t) pass(t);
}

- (void)viewDidLayoutSubviews {
    %orig;
    SGRPlayerMenuTakeover *t = takeoverFor((UIViewController *)self);
    if (t) pass(t);
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    SGRPlayerMenuTakeover *t = objc_getAssociatedObject(self, &kTakeoverKey);
    if ([t isKindOfClass:SGRPlayerMenuTakeover.class]) pass(t);
}

// The sheet going away takes the card with it; a page of Spotify's pushed over the menu shows the sheet.
- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    SGRPlayerMenuTakeover *t = objc_getAssociatedObject(self, &kTakeoverKey);
    if (![t isKindOfClass:SGRPlayerMenuTakeover.class]) return;
    UINavigationController *navigation = ((UIViewController *)self).navigationController;
    UIViewController *sheet = t.sheet;
    BOOL leaving = !sheet.presentingViewController || sheet.isBeingDismissed || sheet.presentingViewController.isBeingDismissed;
    if (!leaving && navigation.viewControllers.count > 1) reveal(t, @"Spotify opened a page of its own on it");
    else closeCard(t);
}

%end

%ctor {
    if (!SGRedesignedUI()) return;
    sgr_menuOn = YES;
    %init;
    SGRequireClasses(@[@"_TtC24ContextMenu_InternalImpl25ContextMenuViewController", @"_TtC22NavigationUI_SheetImpl27SheetPresentationController"]);
}
