// Spotify's Settings and the pages under it, redesigned the way the Music app's settings are: the rows on grouped
// cards of glass inset from the edges, over the page's background (Home/PageBackgrounds.x), the quick access tiles on
// glass, Log out a card of its own, and the title on glass over a clear bar.
//
// Recorded tree ("tree settings list", device log 2026-11-24): SettingsListCollectionView holds one
// Element_List.CollectionViewCell per row, each with one element view in its content view: a hidden heading
// (SimpleUIViewElement), the quick access tiles (QuickAccessSettingsRowElement), the rows (RootNavigationElement),
// Log out (LogoutElement). The mod's own row sits under them (App/ModSettings.x styles it to match). The pages under
// Settings use the same list; their cell kinds are logged once ("settings rows") to place them better.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "MenuDeck.h"

static const CGFloat kInset = 16, kAloneGap = 12;
static char kListKey, kPlateKey, kRootKey;

typedef NS_ENUM(NSInteger, SGRSettingsRow) {
    SGRSettingsRowNone,     // drawn as Spotify draws it
    SGRSettingsRowGrouped,  // on a card with the rows next to it
    SGRSettingsRowAlone,    // on a card of its own, a gap above it
};

static NSString *elementOf(UICollectionViewCell *cell) {
    return NSStringFromClass(cell.contentView.subviews.firstObject.class);
}

static SGRSettingsRow kindOf(UIView *view) {
    if (![view isKindOfClass:UICollectionViewCell.class] || view.hidden || view.bounds.size.height < 1) return SGRSettingsRowNone;
    NSString *element = elementOf((UICollectionViewCell *)view);
    if ([element containsString:@"SimpleUIViewElement"] || [element containsString:@"QuickAccess"]) return SGRSettingsRowNone;
    if ([element containsString:@"Logout"]) return SGRSettingsRowAlone;
    return SGRSettingsRowGrouped;
}

// The kind of the cell touching `cell` above or below it in the list.
static SGRSettingsRow neighbourOf(UIView *cell, BOOL above) {
    CGFloat edge = above ? CGRectGetMinY(cell.frame) : CGRectGetMaxY(cell.frame);
    for (UIView *other in cell.superview.subviews) {
        if (other == cell || other.bounds.size.height < 1) continue;
        CGFloat touching = above ? CGRectGetMaxY(other.frame) : CGRectGetMinY(other.frame);
        if (fabs(touching - edge) < 1) return kindOf(other);
    }
    return SGRSettingsRowNone;
}

// Spotify's grey tiles (about 12-20% white, neutral) as glass, keeping their corners.
// A theme that colours the list itself (Pod's light LCD) gets its raised surface instead: the dark glass, made for
// black, left Pod's black tile labels unreadable (Mac, 0.102.57).
static UIColor *themedTile(void) {
    static UIColor *tile;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (SGRLucidTheme()) {   // the icon and its words alone
            tile = UIColor.clearColor;
            return;
        }
        NSNumber *rgb = SGStyleLaunchColor(@"SettingsList", @"background-color") ? SGStylePalette()[@"surface-raised"] : nil;
        if (rgb) {
            unsigned v = rgb.unsignedIntValue;
            tile = [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
        }
    });
    return tile;
}

static void paintTile(UIView *view, UIColor *raised) {
    if (![view.accessibilityIdentifier isEqualToString:@"QuickSettingsButton"]) return;
    for (CALayer *sub in view.layer.sublayers) {
        if (![sub isKindOfClass:CAShapeLayer.class] || !((CAShapeLayer *)sub).fillColor) continue;
        const CGFloat *c = CGColorGetComponents(((CAShapeLayer *)sub).fillColor);
        if (c && c[0] <= 0.22 && !CGColorEqualToColor(((CAShapeLayer *)sub).fillColor, raised.CGColor)) ((CAShapeLayer *)sub).fillColor = raised.CGColor;
    }
}

static void glassTiles(UIView *root) {
    UIColor *raised = themedTile();
    // Encore draws a tile with shape layers (trace settingstile, Mac, 0.102.57: Encore.BackgroundLayer filled 12% grey,
    // a CAShapeLayer 10%), not a background colour: in Pod they take the raised surface.
    if (raised) SGForEachView(root, ^(UIView *view) { paintTile(view, raised); });
    SGForEachView(root, ^(UIView *view) {
        CGColorRef color = view.layer.backgroundColor;
        if (!color || CGColorGetAlpha(color) < 0.95 || view.layer.cornerRadius <= 0) return;
        const CGFloat *c = CGColorGetComponents(color);
        size_t n = CGColorGetNumberOfComponents(color);
        BOOL grey = n == 2 ? c[0] <= 0.22 : n >= 3 && c[0] <= 0.22 && fabs(c[0] - c[1]) < 0.02 && fabs(c[1] - c[2]) < 0.02;
        if (!grey) return;
        if (raised) view.layer.backgroundColor = raised.CGColor;
        else SGRStyleSurface(view.layer, view.layer.cornerRadius);
    });
}

// The first page is the list holding the quick tiles. Found as its cells lay out: the controller's
// viewDidLayoutSubviews ran before the list had cells and not again after, so the windows below were never drawn (no
// SGRTermCanvas in Amp's Settings tree, Mac, 0.102.57: Spotify's rows in the theme's colours instead).
static void takeRoot(UICollectionViewCell *cell) {
    UICollectionView *list = (UICollectionView *)cell.superview;
    if (!SGRMenuDeckOn() || ![list isKindOfClass:UICollectionView.class] || objc_getAssociatedObject(list, &kRootKey)) return;
    if (![elementOf(cell) containsString:@"QuickAccess"]) return;
    NSIndexPath *path = [list indexPathForCell:cell];
    objc_setAssociatedObject(list, &kRootKey, @(path ? path.item : 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    list.backgroundColor = SGRTermTheme() ? SGRTermColor(SGRTermPaper) : SGRDeckColor(SGRDeckChassis);
    list.superview.backgroundColor = list.backgroundColor;
    for (UIView *other in list.subviews) {
        if (other != cell) [other setNeedsLayout];
    }
}

// Amp '97 and Terminal draw Settings' first page as a window of their own (Menu/MenuDeck.x); the pages under it keep
// the cards. The first page is the list that holds the quick tiles; the item after theirs is row 01.
static BOOL deckRow(UICollectionViewCell *cell) {
    UICollectionView *list = (UICollectionView *)cell.superview;
    NSNumber *quickAt = [list isKindOfClass:UICollectionView.class] ? objc_getAssociatedObject(list, &kRootKey) : nil;
    if (!quickAt || !SGRMenuDeckOn()) return NO;
    UIView *plate = objc_getAssociatedObject(cell, &kPlateKey);
    plate.hidden = YES;
    if (!CGRectEqualToRect(cell.contentView.frame, cell.bounds)) cell.contentView.frame = cell.bounds;
    SGRSettingsRow kind = kindOf(cell);
    BOOL quick = [elementOf(cell) containsString:@"QuickAccess"];
    if (kind == SGRSettingsRowNone && !quick) {
        SGRMenuDeckSettingsClear(cell);
        return YES;
    }
    NSIndexPath *path = [list indexPathForCell:cell];
    NSInteger number = path && path.section == 0 ? path.item - quickAt.integerValue : 0;
    SGRMenuDeckSettingsCell(cell, quick, kind == SGRSettingsRowAlone, neighbourOf(cell, YES) != SGRSettingsRowGrouped,
                            neighbourOf(cell, NO) != SGRSettingsRowGrouped, number);
    return YES;
}

static void lineUnder(UIView *plate, BOOL shown) {
    CALayer *line = plate.layer.sublayers.firstObject;
    if (!line) {
        line = [CALayer layer];
        line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
        [plate.layer addSublayer:line];
    }
    line.hidden = !shown;
    line.frame = CGRectMake(56, plate.bounds.size.height - 0.5, MAX(0, plate.bounds.size.width - 56), 0.5);
}

static void dressRow(UICollectionViewCell *cell) {
    if (deckRow(cell)) return;
    SGRSettingsRow kind = kindOf(cell);
    UIView *plate = objc_getAssociatedObject(cell, &kPlateKey);
    CGRect bounds = cell.bounds;
    if (kind == SGRSettingsRowNone) {
        plate.hidden = YES;
        if (!CGRectEqualToRect(cell.contentView.frame, bounds)) cell.contentView.frame = bounds;
        if ([elementOf(cell) containsString:@"QuickAccess"]) glassTiles(cell);   // the element view sits on the cell, not in contentView (trace settingstile: nothing painted there)
        return;
    }
    if (!plate) {
        plate = [UIView new];
        plate.userInteractionEnabled = NO;
        objc_setAssociatedObject(cell, &kPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (plate.superview != cell) [cell insertSubview:plate atIndex:0];
    else if (cell.subviews.firstObject != plate) [cell sendSubviewToBack:plate];
    plate.hidden = NO;
    BOOL alone = kind == SGRSettingsRowAlone;
    BOOL first = alone || neighbourOf(cell, YES) != SGRSettingsRowGrouped;
    BOOL last = alone || neighbourOf(cell, NO) != SGRSettingsRowGrouped;
    CGFloat gap = alone ? kAloneGap : 0;
    // The list itself is inset (viewDidLayoutSubviews), so Spotify measures each row at the card's width: narrowing
    // the content here instead wrapped a long subtitle onto a line the row had no height for, and its title was cut
    // off (Playback's Crossfade). The content moves down by half the gap so it stays centred on its card.
    CGRect plateFrame = CGRectMake(0, gap, bounds.size.width, bounds.size.height - gap);
    CGRect content = CGRectMake(0, gap / 2, bounds.size.width, bounds.size.height);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!CGRectEqualToRect(plate.frame, plateFrame)) plate.frame = plateFrame;
    if (SGRLucidTheme()) lineUnder(plate, !last);   // no card: rows in the page's light, a line between them
    else SGRStyleGroupedRow(plate.layer, first, last, 56);
    [CATransaction commit];
    if (!CGRectEqualToRect(cell.contentView.frame, content)) cell.contentView.frame = content;
}

static void logKindsOnce(UIView *list) {
    static NSMutableSet<NSString *> *seen;
    if (!seen) seen = [NSMutableSet set];
    NSMutableArray<NSString *> *kinds = [NSMutableArray array];
    for (UIView *sub in list.subviews) {
        if (![sub isKindOfClass:UICollectionViewCell.class]) continue;
        NSString *element = elementOf((UICollectionViewCell *)sub);
        if (element && ![seen containsObject:element]) {
            [seen addObject:element];
            [kinds addObject:[NSString stringWithFormat:@"%@ %.0fpt -> %ld", element, sub.bounds.size.height, (long)kindOf(sub)]];
        }
    }
    if (kinds.count) SGLog(@"settings rows: %@", [kinds componentsJoinedByString:@"; "]);
}

%hook _TtC21Settings_PlatformImpl26SettingsListViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    SGRGlassTitle((UIViewController *)self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    SGRGlassTitle((UIViewController *)self);
    for (UIView *sub in ((UIViewController *)self).view.subviews) {
        if (![sub isKindOfClass:UICollectionView.class]) continue;
        objc_setAssociatedObject(sub, &kListKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (UIView *cell in sub.subviews) {
            if ([cell isKindOfClass:UICollectionViewCell.class]) takeRoot((UICollectionViewCell *)cell);
        }
        CGRect page = ((UIViewController *)self).view.bounds;
        CGRect inset = CGRectMake(CGRectGetMinX(page) + kInset, sub.frame.origin.y, page.size.width - 2 * kInset, sub.frame.size.height);
        if (!CGRectEqualToRect(sub.frame, inset)) sub.frame = inset;
        for (UIView *cell in sub.subviews) {
            if ([cell isKindOfClass:UICollectionViewCell.class]) dressRow((UICollectionViewCell *)cell);
        }
        logKindsOnce(sub);
    }
}
%end

// Each row as it lays out, its neighbours being the list's other cells.
%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    UIView *list = ((UIView *)self).superview;
    if (!list || !objc_getAssociatedObject(list, &kListKey)) return;
    takeRoot((UICollectionViewCell *)self);
    dressRow((UICollectionViewCell *)self);
}
%end

// The tile itself, after each of its own passes: Encore filled its layers again after the cell's, and Pod's tiles were
// dark once more (Mac sweep, 0.102.58). Only in a theme that colours the list (themedTile).
%group RaisedTiles
%hook _TtCE16Encore_LayoutKitO16EncoreFoundation6Encore3Box
- (void)layoutSubviews {
    %orig;
    UIColor *raised = themedTile();
    if (raised) paintTile((UIView *)self, raised);
}
%end
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    %init(RaisedTiles);
    SGRequireClasses(@[@"_TtC21Settings_PlatformImpl26SettingsListViewController", @"_TtC12Element_List18CollectionViewCell"]);
}
