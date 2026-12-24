// Amp '97's and Terminal's sheets rebuilt as the mod's own (owner, 2026-12-11: "i want it to be actually rebuilt"): a
// song's or a page's ⋯, Library's sort and the create sheet (Library's + and the Create tab). Spotify's sheet is still
// presented, for its rows and to run them, but hidden from its first frame (its presentation's container at alpha 0, as
// the system menu does it, ContextMenu.x); SGRDeckSheet (DeckSheet.h) shows the rows read off it, and a row picked there
// is picked on Spotify's sheet as a tap would be. A pick that leaves Spotify's sheet up (a row pushing a page of its own)
// shows it; one that puts something up over it waits for that to go and then closes it; rows not read within 3 s show it.
//
// Trees (out/phone-tools/amp-m3sort, amp-m4plus, a2-m8pagemenu, out/map/41-player-menu):
//   ⋯: ContextMenu_InternalImpl.ContextMenuViewController, its rows a table of ContextMenuTableViewCell, the item it is for
//      in context-menu-header-view; the mod's own rows (Sort, Mix) in the table's header or footer.
//   sort: SPTSortingFilteringPickerViewController, SPTSortingFilteringRuleTableViewCell rows in
//      SPTSortingFilteringPicker.tableview, the chosen one with a tick image; SPTSortingFilteringPicker.cancel.
//   create: Encore ListRows (Components.UI.CreateMenuItemRow) saying "Name, detail" in a stack view.
#import "Redesigned/Player/Player.h"
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/ContextMenu/ContextMenu.h"
#import "DeckSheet.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Redesigned/Lucid/LucidMenu.h"

@interface SGRRebuilt : NSObject
@property (nonatomic, copy) NSString *what;
@property (nonatomic) BOOL revealed, picked, filled;
@property (nonatomic) NSInteger seen;   // rows on the last look: they are taken when two looks agree
@property (nonatomic, weak) SGRDeckSheet *sheet;
@property (nonatomic) CFTimeInterval at;
@end
@implementation SGRRebuilt
@end

// Fills the sheet from Spotify's; NO while its rows are not all in yet.
typedef BOOL (^SGRSheetReader)(UIViewController *spotify, SGRDeckSheet *sheet, SGRRebuilt *state);

static char kRebuiltKey;

static UIViewController *outerOf(UIViewController *vc) {
    while (vc.parentViewController) vc = vc.parentViewController;
    return vc;
}

static UIView *containerOf(UIViewController *vc) {
    return outerOf(vc).presentationController.containerView;
}

static void hideSpotify(UIViewController *vc) {
    UIView *container = containerOf(vc);
    if (container.alpha != 0) container.alpha = 0;
    container.userInteractionEnabled = NO;
}

static void revealSpotify(UIViewController *vc, SGRRebuilt *state, NSString *why) {
    if (state.revealed) return;
    state.revealed = YES;
    [state.sheet dismiss];
    UIView *container = containerOf(vc);
    container.userInteractionEnabled = YES;
    SGRAnimate(SGRMotionFade, ^{ container.alpha = 1; }, nil);
    SGLog(@"deck menu: %@ shown as Spotify's: %@", state.what, why);
}

static void closeSpotify(UIViewController *vc) {
    UIViewController *outer = outerOf(vc);
    if (outer.presentingViewController && !outer.isBeingDismissed) [outer dismissViewControllerAnimated:NO completion:nil];
}

// After a pick, Spotify's sheet should be going. If it stays: a page pushed in it is shown; something put up over it is
// left to finish, and the sheet goes after it.
static void settle(UIViewController *vc, SGRRebuilt *state, NSString *row, int tries) {
    __weak UIViewController *weakVC = vc;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((tries ? 0.3 : 0.8) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIViewController *spotify = weakVC, *outer = outerOf(spotify);
        if (!spotify || state.revealed || !outer.presentingViewController || outer.isBeingDismissed || !outer.viewIfLoaded.window) return;
        if (outer.presentedViewController) {
            settle(spotify, state, row, tries + 1);   // as long as it is up: a hidden sheet left would keep Spotify from presenting another
            return;
        }
        if (tries) {
            SGLog(@"deck menu: what %@ put up over %@ has gone, so has the sheet", row, state.what);
            closeSpotify(spotify);
            return;
        }
        revealSpotify(spotify, state, [NSString stringWithFormat:@"%@ left it up", row]);
    });
}

// How tall each kind of sheet was last, so the empty one put up at the tap is the size its rows will be.
static NSMutableDictionary<NSString *, NSNumber *> *lastHeights;

static const NSTimeInterval kLook = 1 / 60.0;   // a frame between two looks at Spotify's rows
static const int kLooks = 180;                  // 3 s of them

static void tryShow(UIViewController *vc, SGRRebuilt *state, SGRSheetReader read, int tries);

// The rows were taken as soon as two frames agreed on them: should more come after that, the sheet is read again.
static void lookAgain(UIViewController *vc, SGRRebuilt *state, SGRSheetReader read) {
    __weak UIViewController *weakVC = vc;
    for (NSNumber *wait in @[@0.08, @0.25, @0.6]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *spotify = weakVC;
            if (!spotify || state.revealed || state.picked || !state.filled || !state.sheet.window) return;
            NSInteger had = state.seen;
            if (read(spotify, [SGRDeckSheet new], state) || state.seen == 0 || state.seen == had) {
                state.seen = had;
                return;
            }
            SGLog(@"deck menu: %@ has %ld rows now, not %ld", state.what, (long)state.seen, (long)had);
            state.filled = NO;
            tryShow(spotify, state, read, 0);
        });
    }
}

static void tryShow(UIViewController *vc, SGRRebuilt *state, SGRSheetReader read, int tries) {
    if (!vc || state.revealed || state.filled) return;
    UIViewController *outer = outerOf(vc);
    if (!outer.presentingViewController || outer.isBeingDismissed) return;
    hideSpotify(vc);
    SGRDeckSheet *sheet = state.sheet ?: SGRLucidTheme() ? [SGRLucidMenu new] : [SGRDeckSheet new];
    if (vc.viewIfLoaded.window && read(vc, sheet, state)) {
        state.sheet = sheet;
        state.filled = YES;
        sheet.minHeight = 0;
        __weak UIViewController *weakVC = vc;
        void (^pick)(NSUInteger) = sheet.pick;
        NSArray<NSString *> *names = sheet.names;
        sheet.pick = ^(NSUInteger index) {
            state.picked = YES;
            pick(index);
            UIViewController *spotify = weakVC;
            if (spotify) settle(spotify, state, index < names.count ? names[index] : @"a row", 0);
        };
        if (!sheet.cancel) sheet.cancel = ^{ closeSpotify(weakVC); };
        [sheet showIn:vc.view.window];
        if (!lastHeights) lastHeights = [NSMutableDictionary dictionary];
        lastHeights[state.what] = @(sheet.height);
        SGLog(@"deck menu: %@ rebuilt with %lu rows, %.2f s after Spotify's came", state.what, (unsigned long)sheet.names.count, CACurrentMediaTime() - state.at);
        lookAgain(vc, state, read);
        return;
    }
    if (tries >= kLooks) {
        revealSpotify(vc, state, @"its rows did not come in 3 s");
        return;
    }
    __weak UIViewController *weakVC = vc;
    // the sheet rises at the tap, empty, and its rows are drawn in when Spotify's come: no pause with nothing on screen
    if (!state.sheet && vc.viewIfLoaded.window) {
        state.sheet = sheet;
        sheet.minHeight = lastHeights[state.what].doubleValue;
        sheet.cancel = ^{ closeSpotify(weakVC); };
        [sheet showIn:vc.view.window];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLook * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        tryShow(weakVC, state, read, tries + 1);
    });
}

// Spotify's sheet `vc` taken over as it appears, once a showing; again at every layout, hidden.
static void takeOver(UIViewController *vc, NSString *what, SGRSheetReader read) {
    UIViewController *outer = outerOf(vc);
    if (!outer.presentingViewController) return;
    SGRRebuilt *state = objc_getAssociatedObject(outer, &kRebuiltKey);
    if (state) {
        if (!state.revealed) hideSpotify(vc);
        return;
    }
    state = [SGRRebuilt new];
    state.what = what;
    state.at = CACurrentMediaTime();
    objc_setAssociatedObject(outer, &kRebuiltKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    hideSpotify(vc);
    tryShow(vc, state, read, 0);
}

// Spotify's sheet gone by itself (another page, the app in the background): the mod's goes with it.
static void gone(UIViewController *vc) {
    SGRRebuilt *state = objc_getAssociatedObject(outerOf(vc), &kRebuiltKey);
    UIViewController *outer = outerOf(vc);
    if (state.sheet && (!outer.presentingViewController || outer.isBeingDismissed)) [state.sheet dismiss];
}

static NSArray<NSString *> *wordsIn(UIView *view) {
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    SGForEachView(view, ^(UIView *sub) {
        if ([sub isKindOfClass:UILabel.class] && !sub.hidden && ((UILabel *)sub).text.length) [words addObject:((UILabel *)sub).text];
    });
    return words;
}

static void collect(UIView *root, BOOL (^match)(UIView *), NSMutableArray<UIView *> *into) {
    for (UIView *sub in root.subviews) {
        if (match(sub)) [into addObject:sub];
        else collect(sub, match, into);
    }
}

#pragma mark - a song's or a page's ⋯

// The page on screen under the sheet: the controller of what is under the top of the screen (Spotify's tab bar is a
// container of its own, not UIKit's, so the controllers are not walked down). Spotify's sheet is hidden and the mod's not
// up yet, so neither is hit.
static UIViewController *visibleUnder(UIViewController *menu) {
    UIWindow *window = menu.viewIfLoaded.window;
    UIView *hit = [window hitTest:CGPointMake(window.bounds.size.width / 2, 170) withEvent:nil];
    for (UIResponder *up = hit; up; up = up.nextResponder)
        if ([up isKindOfClass:UIViewController.class]) return (UIViewController *)up;
    return nil;
}

// What the menu is for: the page's own kind when it is that page's item (its ⋯), "track" when it is for something on a
// page of that kind (a song's ⋯), "menu" anywhere else (a hold in Library). The theme's ⋯ is its own button, so the Kit's
// record of a pinned ⋯'s touch is not there to say.
static NSString *menuKind(UIViewController *menu, NSString *item) {
    UIViewController *page = visibleUnder(menu);
    NSString *kind = nil;
    for (UIViewController *up = page; up && !kind; up = up.parentViewController) {
        NSString *named = NSStringFromClass(up.class);
        if ([named containsString:@"Playlist"]) kind = @"playlist";
        else if ([named containsString:@"Album"]) kind = @"album";
        else if ([named containsString:@"Artist"] || [named containsString:@"Creator"]) kind = @"artist";
        else if ([named containsString:@"Show"] || [named containsString:@"Episode"]) kind = @"show";
    }
    if (!kind) return @"menu";
    __block BOOL own = item.length && ([page.title isEqualToString:item] || [page.navigationItem.title isEqualToString:item]);
    // else the page's title: a label saying the item in the page's top part
    if (!own && item.length) SGForEachView(page.viewIfLoaded, ^(UIView *view) {
        if (own || ![view isKindOfClass:UILabel.class] || view.hidden || ![((UILabel *)view).text isEqualToString:item]) return;
        if ([view convertRect:view.bounds toView:nil].origin.y < 220 && view.window) own = YES;
    });
    return own ? kind : @"track";
}

static BOOL readContextMenu(UIViewController *vc, SGRDeckSheet *sheet, SGRRebuilt *state) {
    UITableView *table = SGRMenuTableIn(vc.viewIfLoaded);
    if (!table) return NO;
    [table layoutIfNeeded];
    NSInteger count = 0;
    for (NSInteger section = 0; section < table.numberOfSections; section++) count += [table numberOfRowsInSection:section];
    // rows come in more than one go: taken once two looks a frame apart agree, and looked at again after (lookAgain)
    BOOL settled = count > 0 && count == state.seen;
    state.seen = count;
    if (!settled) return NO;
    NSMutableArray<NSString *> *names = [NSMutableArray array], *details = [NSMutableArray array];
    NSMutableArray<dispatch_block_t> *fires = [NSMutableArray array];
    NSMutableIndexSet *off = [NSMutableIndexSet indexSet];
    SGRLucidMenu *card = [sheet isKindOfClass:SGRLucidMenu.class] ? (SGRLucidMenu *)sheet : nil;
    NSMutableArray *icons = [NSMutableArray array];
    void (^modRows)(UIView *) = ^(UIView *slot) {
        for (UIControl *control in SGRMenuModRowsIn(slot)) {
            [names addObject:control.accessibilityLabel];
            [details addObject:@""];
            if (card) [icons addObject:SGRMenuGlyphIn(control, control.accessibilityLabel) ?: NSNull.null];
            __weak UIControl *weakControl = control;
            [fires addObject:^{ SGLog(@"deck menu: fired %@", SGRMenuFireControl(weakControl)); }];
        }
    };
    // a row below the fold has not drawn its icon: the table, unseen, is made as tall as its rows while they are read
    CGRect stood = table.frame;
    if (card && table.contentSize.height > stood.size.height) {
        table.frame = (CGRect){stood.origin, {stood.size.width, table.contentSize.height}};
        [table layoutIfNeeded];
        for (UITableViewCell *cell in table.visibleCells) [cell layoutIfNeeded];
    }
    modRows(table.tableHeaderView);
    __weak UITableView *weakTable = table;
    for (NSInteger section = 0; section < table.numberOfSections; section++) {
        for (NSInteger index = 0; index < [table numberOfRowsInSection:section]; index++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:section];
            UITableViewCell *cell = [table cellForRowAtIndexPath:path];
            if (!cell && [table.dataSource respondsToSelector:@selector(tableView:cellForRowAtIndexPath:)]) cell = [table.dataSource tableView:table cellForRowAtIndexPath:path];
            NSArray<UILabel *> *labels = SGRMenuLabelsIn(cell);
            if (!labels.count) continue;
            if (!SGRMenuRowEnabled(table, path, cell, labels[0])) [off addIndex:names.count];
            [names addObject:labels[0].text];
            [details addObject:labels.count > 1 ? labels[1].text : @""];
            if (card) [icons addObject:SGRMenuGlyphIn(cell, labels[0].text) ?: NSNull.null];
            [fires addObject:^{
                UITableView *still = weakTable;
                if (still) SGRMenuSelectRow(still, path);
            }];
        }
    }
    modRows(table.tableFooterView);
    if (!CGRectEqualToRect(table.frame, stood)) table.frame = stood;
    if (!names.count) return NO;
    UIView *header = SGRFindByIdentifier(vc.viewIfLoaded, @"context-menu-header-view", NULL);
    NSArray<NSString *> *about = header ? wordsIn(header) : @[];
    NSString *item = about.firstObject, *kind = menuKind(vc, item);
    if (card) {
        card.subject = item;
        card.about = about.count > 1 ? about[1] : nil;
        card.icons = icons;
        UIView *art = SGRFindByIdentifier(header, @"Encore.ImageView", NULL);
        for (UIView *sub in art.subviews) if (!card.cover && [sub isKindOfClass:UIImageView.class]) card.cover = (UIImageView *)sub;
    } else if (SGRTermTheme()) {
        sheet.title = kind;
        sheet.hint = item.lowercaseString;
        sheet.prompt = item.length ? [NSString stringWithFormat:@"%@ \"%@\"", kind, item.lowercaseString] : kind;
    } else {
        sheet.title = item.length ? [NSString stringWithFormat:@"%@ - %@", kind.uppercaseString, item] : [kind.uppercaseString stringByAppendingString:@" MENU"];
    }
    sheet.names = names;
    sheet.details = details;
    sheet.off = off;
    sheet.pick = ^(NSUInteger index) { if (index < fires.count) fires[index](); };
    state.what = [kind stringByAppendingString:@" menu"];
    return YES;
}

#pragma mark - sort

static BOOL readSort(UIViewController *vc, SGRDeckSheet *sheet, SGRRebuilt *state) {
    UIView *root = vc.viewIfLoaded;
    UITableView *table = (UITableView *)SGRFindByIdentifier(root, @"SPTSortingFilteringPicker.tableview", NULL);
    if (![table isKindOfClass:UITableView.class]) return NO;
    [table layoutIfNeeded];
    NSMutableArray<UIView *> *cells = [NSMutableArray array];
    collect(table, ^BOOL(UIView *v) { return [NSStringFromClass(v.class) isEqualToString:@"SPTSortingFilteringRuleTableViewCell"]; }, cells);
    [cells sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) { return [@(a.frame.origin.y) compare:@(b.frame.origin.y)]; }];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
    NSMutableIndexSet *on = [NSMutableIndexSet indexSet];
    NSString *chosen = nil;
    for (UIView *cell in cells) {
        NSIndexPath *path = [table indexPathForCell:(UITableViewCell *)cell];
        NSString *name = wordsIn(cell).firstObject;
        if (!path || !name.length) continue;
        __block BOOL tick = NO;
        SGForEachView(cell, ^(UIView *v) { if ([v isKindOfClass:UIImageView.class] && ((UIImageView *)v).image && !v.hidden) tick = YES; });
        if (tick) {
            chosen = name;
            [on addIndex:names.count];
        }
        [names addObject:name];
        [paths addObject:path];
    }
    if (!names.count || names.count != (NSUInteger)state.seen) {
        state.seen = names.count;
        return NO;
    }
    NSString *title = nil;
    for (UIView *sub in table.subviews) if (![sub isKindOfClass:UITableViewCell.class] && wordsIn(sub).count == 1 && sub.frame.origin.y < 1) title = wordsIn(sub).firstObject;
    if (!title.length) title = @"Sort by";
    if (SGRTermTheme()) {
        sheet.title = @"sort";
        sheet.hint = chosen ? [@"by " stringByAppendingString:chosen.lowercaseString] : nil;
        sheet.prompt = chosen ? [@"sort --by " stringByAppendingString:chosen.lowercaseString] : @"sort";
    } else {
        sheet.title = title;
        sheet.numbered = YES;
    }
    sheet.names = names;
    sheet.on = on;
    __weak UITableView *weakTable = table;
    sheet.pick = ^(NSUInteger index) {
        UITableView *still = weakTable;
        if (still && index < paths.count) SGRMenuSelectRow(still, paths[index]);
    };
    // Spotify's own Cancel, so it closes the way it does
    __weak UIView *cancel = SGRFindByIdentifier(root, @"SPTSortingFilteringPicker.cancel", NULL);
    __weak UIViewController *weakVC = vc;
    sheet.cancel = ^{
        UIView *key = cancel;
        if ([key isKindOfClass:UIControl.class]) SGLog(@"deck menu: sort closed by %@", SGRMenuFireControl((UIControl *)key));
        else closeSpotify(weakVC);
    };
    return YES;
}

#pragma mark - create

static BOOL readCreate(UIViewController *vc, SGRDeckSheet *sheet, SGRRebuilt *state) {
    UIView *view = vc.viewIfLoaded;
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    collect(view, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"Components.UI.CreateMenuItemRow"]; }, rows);
    [rows sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:nil].y) compare:@([b convertPoint:CGPointZero toView:nil].y)];
    }];
    if (!rows.count || rows.count != (NSUInteger)state.seen) {
        state.seen = rows.count;
        return NO;
    }
    NSMutableArray<NSString *> *names = [NSMutableArray array], *details = [NSMutableArray array];
    NSMutableIndexSet *premium = [NSMutableIndexSet indexSet];
    NSMutableArray *weakRows = [NSMutableArray array];
    for (UIView *row in rows) {
        NSString *said = row.accessibilityLabel ?: wordsIn(row).firstObject ?: @"";
        NSRange comma = [said rangeOfString:@", "];
        NSString *name = comma.location == NSNotFound ? said : [said substringToIndex:comma.location];
        NSString *detail = comma.location == NSNotFound ? @"" : [[said substringFromIndex:NSMaxRange(comma)] stringByReplacingOccurrencesOfString:@", " withString:@" · "];
        // the badge's label is there on every row, hidden under a hidden badge; the row's own words end ", Premium"
        if ([detail hasSuffix:@" · Premium"] || [detail isEqualToString:@"Premium"]) {
            [premium addIndex:names.count];
            detail = [detail isEqualToString:@"Premium"] ? @"" : [detail substringToIndex:detail.length - 10];
        }
        if ([detail hasPrefix:@"Create a "] && !SGRLucidTheme()) detail = [detail substringFromIndex:9];
        [names addObject:name];
        [details addObject:detail];
        [weakRows addObject:[NSValue valueWithNonretainedObject:row]];
    }
    if (SGRTermTheme()) {
        sheet.title = @"new";
        sheet.hint = [NSString stringWithFormat:@"%lu kinds", (unsigned long)names.count];
        sheet.prompt = @"new";
        sheet.header = YES;
    } else {
        sheet.title = @"Create";
    }
    sheet.names = names;
    sheet.details = details;
    sheet.premium = premium;
    if ([sheet isKindOfClass:SGRLucidMenu.class]) {
        NSMutableArray *icons = [NSMutableArray array];
        [rows enumerateObjectsUsingBlock:^(UIView *row, NSUInteger i, BOOL *stop) {
            [icons addObject:SGRMenuGlyphIn(row, names[i]) ?: NSNull.null];
        }];
        ((SGRLucidMenu *)sheet).icons = icons;
    }
    __weak UIViewController *weakVC = vc;
    sheet.pick = ^(NSUInteger index) {
        UIViewController *still = weakVC;
        if (!still || index >= weakRows.count) return;
        // looked for again: the row the sheet was read off may have been laid out anew since
        NSMutableArray<UIView *> *now = [NSMutableArray array];
        collect(still.viewIfLoaded, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"Components.UI.CreateMenuItemRow"]; }, now);
        [now sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
            return [@([a convertPoint:CGPointZero toView:nil].y) compare:@([b convertPoint:CGPointZero toView:nil].y)];
        }];
        UIView *row = index < now.count ? now[index] : nil;
        if ([row isKindOfClass:UIControl.class]) SGLog(@"deck menu: create row %lu by %@", (unsigned long)index, SGRMenuFireControl((UIControl *)row));
        else SGLog(@"deck menu: create row %lu (%@) by accessibility activation: %@", (unsigned long)index, NSStringFromClass(row.class), [row accessibilityActivate] ? @"taken" : @"refused");
    };
    return YES;
}

#pragma mark - hooks

%group Menus
%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UIViewController *menu = (UIViewController *)self;
    // only the sheet's first page, and not one the system menu is working with
    if (SGRMenuSheetIn(outerOf(menu)) != menu || SGRSystemMenuHas(menu)) return;
    // the player's ⋯: the player menu (Player/PlayerMenu.x) has it, in the theme's look
    if (SGRPlayerMenuWillTake(menu)) return;
    takeOver(menu, @"a ⋯ menu", ^BOOL(UIViewController *spotify, SGRDeckSheet *sheet, SGRRebuilt *state) { return readContextMenu(spotify, sheet, state); });
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGRRebuilt *state = objc_getAssociatedObject(outerOf((UIViewController *)self), &kRebuiltKey);
    if (state && !state.revealed) hideSpotify((UIViewController *)self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    gone((UIViewController *)self);
}
%end

%hook SPTSortingFilteringPickerViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    takeOver((UIViewController *)self, @"sort", ^BOOL(UIViewController *spotify, SGRDeckSheet *sheet, SGRRebuilt *state) { return readSort(spotify, sheet, state); });
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGRRebuilt *state = objc_getAssociatedObject(outerOf((UIViewController *)self), &kRebuiltKey);
    if (state && !state.revealed) hideSpotify((UIViewController *)self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    gone((UIViewController *)self);
}
%end

%end

%group Create
%hook _TtC30PlaylistCreation_SheetPageImpl35BICreatePlaylistSheetViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    takeOver((UIViewController *)self, @"create", ^BOOL(UIViewController *spotify, SGRDeckSheet *sheet, SGRRebuilt *state) { return readCreate(spotify, sheet, state); });
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGRRebuilt *state = objc_getAssociatedObject(outerOf((UIViewController *)self), &kRebuiltKey);
    if (state && !state.revealed) hideSpotify((UIViewController *)self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    gone((UIViewController *)self);
}
%end

%hook _TtC29CreateMenu_CreateMenuPageImpl24CreateMenuViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    takeOver((UIViewController *)self, @"create", ^BOOL(UIViewController *spotify, SGRDeckSheet *sheet, SGRRebuilt *state) { return readCreate(spotify, sheet, state); });
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGRRebuilt *state = objc_getAssociatedObject(outerOf((UIViewController *)self), &kRebuiltKey);
    if (state && !state.revealed) hideSpotify((UIViewController *)self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    gone((UIViewController *)self);
}
%end

%end

%ctor {
    if (!SGRedesignedUI() || !(SGRDeckTheme() || SGRLucidTheme())) return;
    %init(Menus);
    %init(Create);
    SGRequireClasses(@[@"_TtC24ContextMenu_InternalImpl25ContextMenuViewController", @"SPTSortingFilteringPickerViewController",
                       @"_TtC30PlaylistCreation_SheetPageImpl35BICreatePlaylistSheetViewController",
                       @"_TtC29CreateMenu_CreateMenuPageImpl24CreateMenuViewController"]);
}
