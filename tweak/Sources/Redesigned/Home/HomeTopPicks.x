// Home redesign: Top picks, the first shelf of cards drawn large the way the Music app draws its top shelf.
//
// A shelf is a Home_CarouselKit.TouchCancellingCollectionView in a cell of the page's list (HomeSections.x), a
// compositional layout of its own with cards 149 by 195 under a 40pt heading (trees: the 393x235 shelf, cards at
// {149, 195}: a square picture over 46pt of text). Its sizes are Spotify's, made by the layout's section provider each
// time the layout is asked for one. So every compositional layout's provider is wrapped, and while the large shelf's
// provider runs, a size kSmallest or more wide is made kScale as wide and taller by as much as it widened: the
// picture grows, the text under it does not. The page's cell is made taller by the same amount.
//
// The shelf drawn large is the one nearest the top of the page: the lowest index any shelf has been measured at.
// Cells are reused across shelves, so each measuring sets or clears the mark on the layout it holds.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Settings/SGPageStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Home.h"
#import "Redesigned/Kit/SGRWallpaper.h"
#import "Redesigned/Kit/SGRLayout.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Pod/Pod.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Redesigned/Lucid/LucidPages.h"

static const CGFloat kScale = 1.4, kSmallest = 120, kSmallestSide = 80, kHeading = 40;
static const NSInteger kGradientDefault = 0, kGradientCustom = 1, kGradientSong = 2;
// Room added under a large card's text, so a long title or an author's name stays inside the glass card.
static const CGFloat kTextRoom = 24;
static NSNotificationName const kGradientSettingsDidChange = @"spotifyglass.redesign.home.gradientSettingsDidChange";
static char kAuraKey, kAuraShownKey, kAuraImageKey, kAuraTriesKey;
static char kLargeKey, kNaturalKey, kWrappedKey, kWidthKey, kAskedKey, kSidewaysKey, kShortKey, kFullKey;
static __weak UICollectionView *sg_homeList;
static UIColor *sg_topPickColor;
static NSString *sg_songAuraIdentity;
static NSUInteger sg_songAuraRequest;
static _Thread_local BOOL sg_enlarging, sg_sidewaying;
// Sideways shelves (HomeView { -sg-sideways-shelves: "Recents" }, Lucid, the owner's ask 2026-11-29): their cards
// kSideWidth by kSideHeight, the cover on the left and the names beside it (HomeSideways.x draws the inside).
static const CGFloat kSideWidth = 232, kSideHeight = 64;
// The narrowest size kSmallest or more wide the running provider made, at Spotify's width: its cards.
static _Thread_local CGFloat sg_cardWidth;
static _Thread_local CGSize sg_lucidCard;
static char kLucidKey;
static NSInteger sg_topIndex = NSIntegerMax;
// Where the shortcuts and the top shelf are in the page, to put the shelf right after the shortcuts.
static NSIndexPath *sg_shortcutsPath, *sg_topPath;
static NSIndexPath *sg_headingPath;
static __weak UICollectionViewLayout *sg_pageLayout;
static _Thread_local BOOL sg_reordering;
static void stripBase(UIView *cell, NSUInteger depth);
// The page's background: Spotify's colour gradient, or a cover blurred behind the whole page (Kit/SGRAmbient.h).
static const NSInteger kBackgroundGradient = 0, kBackgroundSong = 1, kBackgroundTopPick = 2, kBackgroundWallpaper = SGRBackgroundWallpaper, kBackgroundColours = SGRBackgroundColours;
static SGRAmbientView *sg_ambient;
static UIImage *sg_topPickCover;
static NSInteger backgroundMode(void);
static void refreshCover(void);

// The shelves a theme lists by their heading, drawn sideways; nil when none.
NSArray<NSString *> *SGRHomeSidewaysShelves(void) {
    static NSArray *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // the windows draw every shelf's cards themselves (HomeDeck.x)
        if (SGRDeckTheme()) { names = @[@"all"]; return; }
        if (SGRPodTheme()) { names = @[@"all"]; return; }   // every shelf a cover flow (Pod/PodPages.x)
        NSMutableArray *out = [NSMutableArray array];
        for (NSString *t in SGStyleLaunchValue(@"HomeView", @"-sg-sideways-shelves")) {
            NSString *name = t;
            if (name.length >= 2 && ([name hasPrefix:@"\""] || [name hasPrefix:@"'"])) name = [name substringWithRange:NSMakeRange(1, name.length - 2)];
            if (name.length && ![name isEqualToString:@","]) [out addObject:name.lowercaseString];
        }
        names = out.count ? out : nil;
    });
    return names;
}

// Lucid's shelves are all of one size, each under its own heading.
static BOOL topPicks(void) { return SGFlag(SGRKeyHomeTopPicks, NO) && !SGRLucidTheme(); }

// Top picks draws the first shelf large; the Wide card shape (SGRLayout.h) draws every shelf large.
static BOOL largeShelves(void) {
    return topPicks() || (SGRLayoutShapeNow() == SGRShapeWide && !SGRLucidTheme());
}

// The layout a wrapped provider belongs to, set once the layout is made.
@interface SGRLayoutBox : NSObject
@property (nonatomic, weak) UICollectionViewCompositionalLayout *layout;
@end
@implementation SGRLayoutBox
@end

static CGFloat sg_short;   // while a shelf with cut cards makes its section

static UICollectionViewCompositionalLayoutSectionProvider wrapped(UICollectionViewCompositionalLayoutSectionProvider provider, SGRLayoutBox *box) {
    return ^NSCollectionLayoutSection *(NSInteger section, id<NSCollectionLayoutEnvironment> environment) {
        UICollectionViewCompositionalLayout *layout = box.layout;
        if (layout && objc_getAssociatedObject(layout, &kSidewaysKey)) {
            BOOL was = sg_sidewaying;
            CGFloat wasWidth = sg_cardWidth;
            sg_sidewaying = YES;
            sg_lucidCard = [objc_getAssociatedObject(layout, &kLucidKey) CGSizeValue];
            sg_cardWidth = 0;   // this shelf's cards, not the narrowest of the last one's
            NSCollectionLayoutSection *made = provider(section, environment);
            sg_sidewaying = was;
            sg_cardWidth = wasWidth;
            return made;
        }
        // A shelf whose cards are cut to their content: Spotify gives them a fixed height, so the cut is made here.
        CGFloat wasShort = sg_short;
        sg_short = layout ? [objc_getAssociatedObject(layout, &kShortKey) doubleValue] : 0;
        if (!layout || !objc_getAssociatedObject(layout, &kLargeKey)) {
            NSCollectionLayoutSection *made = provider(section, environment);
            sg_short = wasShort;
            return made;
        }
        BOOL was = sg_enlarging;
        CGFloat wasWidth = sg_cardWidth;
        sg_enlarging = YES;
        sg_cardWidth = 0;
        NSCollectionLayoutSection *made = provider(section, environment);
        if (layout && sg_cardWidth > 0) objc_setAssociatedObject(layout, &kWidthKey, @(sg_cardWidth), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        sg_enlarging = was;
        sg_cardWidth = wasWidth;
        sg_short = wasShort;
        return made;
    };
}

static UICollectionViewCompositionalLayout *boxed(UICollectionViewCompositionalLayout *made, SGRLayoutBox *box) {
    box.layout = made;
    if (made) objc_setAssociatedObject(made, &kWrappedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return made;
}

%hook UICollectionViewCompositionalLayout
- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)provider
                          configuration:(UICollectionViewCompositionalLayoutConfiguration *)configuration {
    if (!provider || (!largeShelves() && !SGRHomeSidewaysShelves() && !SGRHomeGlassStyle())) return %orig;
    SGRLayoutBox *box = [SGRLayoutBox new];
    return boxed(%orig(wrapped(provider, box), configuration), box);
}
- (instancetype)initWithSectionProvider:(UICollectionViewCompositionalLayoutSectionProvider)provider {
    if (!provider || (!largeShelves() && !SGRHomeSidewaysShelves() && !SGRHomeGlassStyle())) return %orig;
    SGRLayoutBox *box = [SGRLayoutBox new];
    return boxed(%orig(wrapped(provider, box)), box);
}
%end

// The cut height for a card or the row of them, never for anything lower (a heading) and never a taller one.
static NSCollectionLayoutDimension *cut(NSCollectionLayoutDimension *height) {
    if (sg_short <= 0 || !(height.isAbsolute || height.isEstimated) || height.dimension <= sg_short || height.dimension > 2 * sg_short) return height;
    return [NSCollectionLayoutDimension absoluteDimension:sg_short];
}

// Apple Music's are 252 by 330 (HomeApple.m): the picture, and kAppleFoot of its colour under it for the words.
static const CGFloat kAppleWidth = 252, kAppleFoot = 78;
static CGFloat scaled(CGFloat width) {
    return round(width * (SGRAppleTheme() ? kAppleWidth / 149 : kScale));
}

// How much a card of Spotify's `width` grows: its picture is as wide as it is, so it grows as much in height.
static CGFloat growth(CGFloat width) {
    return scaled(width) - width + (SGRAppleTheme() ? 32 : kTextRoom);
}

%hook NSCollectionLayoutSize
+ (instancetype)sizeWithWidthDimension:(NSCollectionLayoutDimension *)width heightDimension:(NSCollectionLayoutDimension *)height {
    if (sg_sidewaying && width.isAbsolute && width.dimension >= kSmallestSide && (height.isAbsolute || height.isEstimated)) {
        // the cards first (149 wide, Recents' 94 on 9.1.90), then the row of them all: each as much wider as a card, and all kSideHeight tall
        if (sg_cardWidth <= 0 || width.dimension < sg_cardWidth) sg_cardWidth = width.dimension;
        CGFloat wide = SGRDeckTheme() ? SGRHomeDeckCardWidth : kSideWidth, tall = SGRDeckTheme() ? SGRHomeDeckCardHeight : kSideHeight;
        if (SGRTermTheme()) wide = sg_cardWidth < 120 ? 94 : 138, tall = sg_cardWidth < 120 ? 143 : 185;   // covers of 100 and 142 (HomeSideways.x)
        if (SGRLucidTheme()) {
            wide = sg_lucidCard.width ?: SGRLucidShelfWidth, tall = sg_lucidCard.height ?: SGRLucidShelfHeight;
            // the row of them all: as many cards and the gaps between, which do not grow
            NSInteger count = MAX(1, lround((width.dimension + SGRLucidShelfGap) / (sg_cardWidth + SGRLucidShelfGap)));
            return %orig([NSCollectionLayoutDimension absoluteDimension:count * (wide + SGRLucidShelfGap) - SGRLucidShelfGap], [NSCollectionLayoutDimension absoluteDimension:tall]);
        }
        if (SGRPodTheme()) wide = 76, tall = 102;   // the concept's cover flow: covers of 74 and the middle one of 86 (S.home)
        return %orig([NSCollectionLayoutDimension absoluteDimension:round(width.dimension * wide / sg_cardWidth)], [NSCollectionLayoutDimension absoluteDimension:tall]);
    }
    if (!sg_enlarging || !width.isAbsolute || width.dimension < kSmallest) return %orig(width, width.isAbsolute && width.dimension >= kSmallest ? cut(height) : height);
    // The cards come first, then the row that holds them all (1634 by 195 on the phone): the row is as many cards
    // wide, so it widens by kScale too, but grows in height only as much as a card does.
    sg_cardWidth = sg_cardWidth > 0 ? MIN(sg_cardWidth, width.dimension) : width.dimension;
    if (!sg_enlarging || !(height.isAbsolute || height.isEstimated)) return %orig;
    CGFloat grow = growth(sg_cardWidth);
    NSCollectionLayoutDimension *wider = [NSCollectionLayoutDimension absoluteDimension:scaled(width.dimension)];
    NSCollectionLayoutDimension *taller = height.isAbsolute ? [NSCollectionLayoutDimension absoluteDimension:height.dimension + grow]
                                                            : [NSCollectionLayoutDimension estimatedDimension:height.dimension + grow];
    return %orig(wider, cut(taller));
}
%end


// The page's layout, with the top shelf laid out right after the shortcuts and the heading just above it gone: what
// was between them moves under the shelf, so the page is as tall as it was. Only frames change; the cells are Spotify's.
static NSArray<NSIndexPath *> *pathsBetween(UICollectionView *list, NSIndexPath *from, NSIndexPath *to) {
    NSMutableArray *paths = [NSMutableArray array];
    for (NSInteger sec = from.section; sec <= to.section; sec++) {
        NSInteger count = [list numberOfItemsInSection:sec];
        for (NSInteger item = (sec == from.section ? from.item : 0); item < count; item++) {
            NSIndexPath *path = [NSIndexPath indexPathForItem:item inSection:sec];
            if ([path compare:to] == NSOrderedDescending) return paths;
            [paths addObject:path];
        }
    }
    return paths;
}

static NSDictionary<NSIndexPath *, NSValue *> *swappedFrames(UICollectionViewLayout *layout) {
    if (!SGRHomeGlassStyle() || !topPicks()) return nil;
    UICollectionView *list = layout.collectionView;
    if (!list || !sg_shortcutsPath || !sg_topPath || [sg_shortcutsPath compare:sg_topPath] != NSOrderedAscending) return nil;
    if (sg_pageLayout != layout) return nil;
    NSArray<NSIndexPath *> *paths = pathsBetween(list, sg_shortcutsPath, sg_topPath);
    if (paths.count < 2) return nil;
    sg_reordering = YES;
    NSMutableArray<UICollectionViewLayoutAttributes *> *items = [NSMutableArray array];
    for (NSIndexPath *path in paths) {
        UICollectionViewLayoutAttributes *a = [layout layoutAttributesForItemAtIndexPath:path];
        if (!a) { sg_reordering = NO; return nil; }
        [items addObject:a];
    }
    sg_reordering = NO;
    UICollectionViewLayoutAttributes *shortcuts = items.firstObject, *top = items.lastObject;
    NSMutableArray<UICollectionViewLayoutAttributes *> *order = [NSMutableArray array];
    NSMutableArray<UICollectionViewLayoutAttributes *> *rest = [NSMutableArray array];
    UICollectionViewLayoutAttributes *heading = nil;
    for (NSUInteger i = 1; i + 1 < items.count; i++) {
        // A short cell right before the shelf is its heading.
        if (i + 2 == items.count && items[i].frame.size.height < 80) heading = items[i];
        else [rest addObject:items[i]];
    }
    sg_headingPath = heading.indexPath;
    [order addObject:shortcuts];
    [order addObject:top];
    [order addObjectsFromArray:rest];
    CGFloat gap = MAX(0, CGRectGetMinY(items[1].frame) - CGRectGetMaxY(shortcuts.frame));
    // The top shelf's heading is gone; the room it had goes under the shelf.
    CGFloat spare = heading ? heading.frame.size.height + gap : 0;
    CGFloat y = CGRectGetMinY(shortcuts.frame);
    NSMutableDictionary *frames = [NSMutableDictionary dictionary];
    for (UICollectionViewLayoutAttributes *a in order) {
        CGRect frame = a.frame;
        frame.origin.y = y;
        frames[a.indexPath] = [NSValue valueWithCGRect:frame];
        y += frame.size.height + gap + (a == top ? spare : 0);
    }
    if (heading) {
        CGRect gone = heading.frame;
        gone.size.height = 0;
        gone.origin.y = CGRectGetMinY(shortcuts.frame);
        frames[heading.indexPath] = [NSValue valueWithCGRect:gone];
    }
    return frames;
}

%hook UICollectionViewCompositionalLayout
- (NSArray<UICollectionViewLayoutAttributes *> *)layoutAttributesForElementsInRect:(CGRect)rect {
    if (sg_reordering || !topPicks() || sg_pageLayout != (UICollectionViewLayout *)self) return %orig;
    NSDictionary *frames = swappedFrames((UICollectionViewLayout *)self);
    if (!frames) return %orig;

    sg_reordering = YES;
    NSArray *visible = %orig(rect);
    sg_reordering = NO;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:visible.count + frames.count];
    NSMutableSet<NSIndexPath *> *included = [NSMutableSet setWithCapacity:visible.count];
    for (UICollectionViewLayoutAttributes *item in visible) {
        UICollectionViewLayoutAttributes *a = item;
        NSValue *moved = a.representedElementCategory == UICollectionElementCategoryCell ? frames[a.indexPath] : nil;
        if (moved) {
            [included addObject:a.indexPath];
            a = [item copy];
            a.frame = moved.CGRectValue;
            if ([a.indexPath isEqual:sg_headingPath]) { a.hidden = YES; a.alpha = 0; }
            if (CGRectIntersectsRect(a.frame, rect)) [out addObject:a];
        } else {
            [out addObject:a];
        }
    }

    // Add only moved cells that entered the requested rect; avoid enumerating the entire Home feed.
    for (NSIndexPath *path in frames) {
        NSValue *frameValue = [frames objectForKey:path];
        if ([included containsObject:path] || !CGRectIntersectsRect(frameValue.CGRectValue, rect)) continue;
        sg_reordering = YES;
        UICollectionViewLayoutAttributes *item = [self layoutAttributesForItemAtIndexPath:path];
        sg_reordering = NO;
        if (!item) continue;
        [included addObject:path];
        UICollectionViewLayoutAttributes *a = [item copy];
        a.frame = frameValue.CGRectValue;
        if ([path isEqual:sg_headingPath]) { a.hidden = YES; a.alpha = 0; }
        [out addObject:a];
    }
    return out;
}

- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewLayoutAttributes *a = %orig;
    if (sg_reordering || !topPicks() || sg_pageLayout != (UICollectionViewLayout *)self || !a) return a;
    NSValue *moved = swappedFrames((UICollectionViewLayout *)self)[path];
    if (!moved) return a;
    a = [a copy];
    a.frame = moved.CGRectValue;
    if ([path isEqual:sg_headingPath]) { a.hidden = YES; a.alpha = 0; }
    return a;
}
%end

// A shelf's cards as tall as their content. Spotify's card cell (Home_CarouselKit SimpleCard) is 291 pt for 251 pt of
// cover and text, with Spotify's font too (trees of 2026-12-05): bare in Spotify's Home, a 40 pt empty strip at the
// bottom of the redesign's glass card. Each card reports the tallest content its shelf has shown, plus kCardBottom,
// so a row stays one height; the shelf's page cell then takes the shelf's height, as a sideways shelf's does.
static const CGFloat kCardBottom = 12;

static BOOL isCard(UIView *cell) {
    return [NSStringFromClass(object_getClass(((UICollectionViewCell *)cell).contentView.subviews.firstObject)) containsString:@"Home_CarouselKit10SimpleCard"];
}

static UICollectionView *shelfOf(UIView *cell) {
    static Class shelf;
    if (!shelf) shelf = SGClassNamed(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    for (UIView *v = cell.superview; v && shelf; v = v.superview) if ([v isKindOfClass:shelf]) return (UICollectionView *)v;
    return nil;
}

// The card's cover and text (Encore.Card > PassthroughView > its first stack), in the cell, plus kCardBottom; 0 when
// it has not been laid out yet.
static CGFloat cardFit(UIView *cell) {
    __block UIView *card = nil;
    SGForEachView(cell, ^(UIView *v) {
        if (!card && [v.accessibilityIdentifier isEqualToString:@"Encore.Card"]) card = v;
    });
    UIView *stack = card.subviews.firstObject.subviews.firstObject;
    if (stack.bounds.size.height < 1) return 0;
    return ceil(CGRectGetMaxY([stack convertRect:stack.bounds toView:cell]) + kCardBottom);
}

// The height every card of the shelf reports: the tallest fit seen in it, only ever growing, and never above Spotify's.
static CGFloat shelfFit(UIView *cell, CGFloat spotify) {
    UICollectionView *shelf = shelfOf(cell);
    UICollectionViewLayout *layout = shelf.collectionViewLayout;
    if (!layout || objc_getAssociatedObject(layout, &kSidewaysKey)) return 0;
    // Spotify's own height: the tallest a card has had, as the shelf can be measured before it is drawn large, and
    // after its cards are cut.
    spotify = MAX(spotify, [objc_getAssociatedObject(layout, &kFullKey) doubleValue]);
    objc_setAssociatedObject(layout, &kFullKey, @(spotify), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    CGFloat fit = cardFit(cell), was = [objc_getAssociatedObject(layout, &kShortKey) doubleValue];
    if (SGRAppleTheme() && objc_getAssociatedObject(layout, &kLargeKey)) fit = round(cell.bounds.size.width) + kAppleFoot;
    if (fit <= 0) return was;
    CGFloat tallest = MAX(fit, was);
    if (tallest >= spotify - 1) {
        if (was <= 0) return 0;
        tallest = spotify;   // cut for the cards before this one: back to Spotify's height
    }
    if (tallest != was) {
        objc_setAssociatedObject(layout, &kShortKey, @(tallest), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGTrace(@"cards", @"shelf %p: cards %.0f tall for Spotify's %.0f, were %.0f", shelf, tallest, spotify, was);
        // The section is made again at the new height, whichever of a card's layout or its measuring found it.
        dispatch_async(dispatch_get_main_queue(), ^{ [layout invalidateLayout]; });
    }
    return tallest;
}

%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UICollectionView *page = sg_pageLayout.collectionView;
    if (page && cell.superview == page && (objc_getAssociatedObject(page, &kAuraKey) || sg_ambient.window)) stripBase(cell, 3);
    // A card measures 0 until its content is laid out (trace of 2026-12-09), which comes after the cell itself.
    if (!isCard(cell)) return;
    [cell.contentView layoutIfNeeded];
    shelfFit(cell, cell.bounds.size.height);
}

- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    if (isCard((UIView *)self)) {
        CGFloat spotify = result.size.height, fit = shelfFit((UIView *)self, spotify);
        if (fit > 0 && fit < spotify) result.size = CGSizeMake(result.size.width, fit);
        static NSUInteger traced;
        if (traced++ < 8) SGTrace(@"cards", @"card measured: Spotify's %.1f, ours %.1f, content %.1f", spotify, fit, cardFit((UIView *)self));
        return result;
    }
    static Class shelf;
    if (!shelf) shelf = SGClassNamed(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    UIView *content = ((UICollectionViewCell *)self).contentView.subviews.firstObject;
    // Home's sections only, as HomeSections.x tells them: a shelf on another page is not Home's top.
    if (![NSStringFromClass(object_getClass(content)) containsString:@"Home_EvoPageImpl13HomeStructure"]) return result;
    UIView *root = content.subviews.firstObject;
    CGFloat deck = SGRHomeDeckHeight(root);
    UICollectionView *pageList = nil;
    for (UIView *v = ((UIView *)self).superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) { pageList = (UICollectionView *)v; break; }
    }
    if (pageList && pageList.collectionViewLayout != sg_pageLayout) {
        sg_pageLayout = pageList.collectionViewLayout;
        sg_shortcutsPath = sg_topPath = nil;
        sg_headingPath = nil;
        sg_topIndex = NSIntegerMax;
    }
    if (deck > 0) {
        result.size = CGSizeMake(result.size.width, deck);
        return result;
    }
    UICollectionViewLayout *rootLayout = [root isKindOfClass:UICollectionView.class] ? ((UICollectionView *)root).collectionViewLayout : nil;
    NSInteger index = attributes.indexPath.section * 10000 + attributes.indexPath.item;
    // A shelf whose cards were cut can become the top one: it stayed small when the feed came again above it (2026-12-10).
    BOOL top = topPicks() && index <= sg_topIndex;
    if (shelf && [root isKindOfClass:shelf] && (objc_getAssociatedObject(rootLayout, &kSidewaysKey)
        || (!top && objc_getAssociatedObject(rootLayout, &kShortKey) && !objc_getAssociatedObject(rootLayout, &kLargeKey)))) {
        CGFloat h = ceil(rootLayout.collectionViewContentSize.height);
        if (h > 0) result.size = CGSizeMake(result.size.width, h);
        return result;
    }
    if (!largeShelves()) return result;
    if (root && ![root isKindOfClass:shelf ?: NSObject.class] && [root isKindOfClass:UICollectionView.class]) {
        UIView *first = ((UICollectionView *)root).visibleCells.firstObject;
        if ([NSStringFromClass(object_getClass(first.subviews.firstObject)) containsString:@"Home_AnchorsAndShortcutsKit"]
            && !SGRAppleTheme() && ![attributes.indexPath isEqual:sg_shortcutsPath]) {
            sg_shortcutsPath = attributes.indexPath;
            [sg_pageLayout invalidateLayout];
        }
    }
    if (!shelf || ![root isKindOfClass:shelf] || result.size.height <= kHeading) {
        // The top's place holds something else now (the feed came again): the next shelf measured takes it.
        if (index == sg_topIndex) sg_topIndex = NSIntegerMax;
        return result;
    }
    UICollectionViewLayout *layout = ((UICollectionView *)root).collectionViewLayout;
    if (index < sg_topIndex) sg_topIndex = index;
    if (index == sg_topIndex && ![attributes.indexPath isEqual:sg_topPath]) {
        sg_topPath = attributes.indexPath;
        [sg_pageLayout invalidateLayout];
    }
    BOOL large = (topPicks() && index == sg_topIndex) || SGRLayoutShapeNow() == SGRShapeWide;
    BOOL was = objc_getAssociatedObject(layout, &kLargeKey) != nil;
    // The shelf's height as Spotify sizes it, from a measuring before it was large.
    if (!was) objc_setAssociatedObject(layout, &kNaturalKey, @(result.size.height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (large != was) {
        objc_setAssociatedObject(layout, &kLargeKey, large ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // The cut and the full height were the other size's cards': kept, they cut the large ones to the small height.
        objc_setAssociatedObject(layout, &kShortKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(layout, &kFullKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // The shelf may have been this size before, for another section: its cell is asked to measure again all the same.
        objc_setAssociatedObject(layout, &kAskedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [layout invalidateLayout];
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            SGLog(@"redesign home: top picks at %ld, its layout %@ (%@)", (long)index, NSStringFromClass(layout.class),
                  objc_getAssociatedObject(layout, &kWrappedKey) ? @"sized by a provider" : @"not made by a provider: left as it is");
        });
    }
    NSNumber *natural = objc_getAssociatedObject(layout, &kNaturalKey);
    // Spotify's height for the shelf: its first measuring can be an estimate (244 for 235), so a lower one replaces
    // it. Measured with its cards drawn large it comes out taller, and is not taken: grown again, it would grow on
    // every pass.
    if (large && natural && result.size.height < natural.doubleValue) {
        natural = @(result.size.height);
        objc_setAssociatedObject(layout, &kNaturalKey, natural, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSNumber *card = objc_getAssociatedObject(layout, &kWidthKey);
    // A shelf used again for the top has not made its large cards yet, so the width was not known and the cell kept the
    // small height, its cards over Recents (2026-12-18, scrolled down and back up): the last large shelf's card, then.
    static NSNumber *lastCard;
    if (card) lastCard = card;
    else if (large) card = lastCard;
    // Never shorter than what the shelf lays out: Spotify's height can be taken before its tallest card sized
    // itself (a title on 4 lines), and the shelf then scrolls inside its cell. The shelf's height comes from its
    // cards, not from the cell, so taking it does not feed back.
    // Its cards cut to their content (the Wide shape draws every shelf large): the shelf is as tall as they are.
    if (large && objc_getAssociatedObject(layout, &kShortKey) && layout.collectionViewContentSize.height > 0)
        result.size = CGSizeMake(result.size.width, ceil(layout.collectionViewContentSize.height));
    else if (natural && large && card) result.size = CGSizeMake(result.size.width, MAX(natural.doubleValue + growth(card.doubleValue),
                                                                              ceil(layout.collectionViewContentSize.height)));
    else if (natural && was) result.size = CGSizeMake(result.size.width, natural.doubleValue);
    return result;
}
%end


BOOL SGRHomeShelfIsLarge(UIView *view) {
    static Class shelf;
    if (!shelf) shelf = SGClassNamed(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    for (UIView *v = view.superview; v; v = v.superview) {
        if (shelf && [v isKindOfClass:shelf]) return objc_getAssociatedObject(((UICollectionView *)v).collectionViewLayout, &kLargeKey) != nil;
    }
    return NO;
}

SGModRow *SGRHomeTopPicksRow(void) {
    return SGWithSymbol(SGOptionRow(@"Top picks", @"Draw Home's first shelf as large cards, the title on the cover", SGRKeyHomeTopPicks), @"rectangle.stack");
}

static NSInteger gradientMode(void) {
    NSInteger mode = SGInt(SGRKeyHomeGradientMode, kGradientDefault);
    return mode >= kGradientDefault && mode <= kGradientSong ? mode : kGradientDefault;
}

static UIColor *gradientColorFromRGB(NSInteger rgb) {
    if (rgb < 0 || rgb > 0xFFFFFF) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0 alpha:1];
}

static NSInteger rgbFromColor(UIColor *color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) return -1;
    return ((NSInteger)lround(MIN(1, MAX(0, r)) * 255) << 16)
         | ((NSInteger)lround(MIN(1, MAX(0, g)) * 255) << 8)
         | (NSInteger)lround(MIN(1, MAX(0, b)) * 255);
}

static UIColor *liftAuraColor(UIColor *color) {
    CGFloat h, saturation, brightness, alpha;
    if (![color getHue:&h saturation:&saturation brightness:&brightness alpha:&alpha]) return color;
    return [UIColor colorWithHue:h saturation:MIN(1, saturation * 1.1)
                      brightness:MIN(0.6, MAX(brightness, 0.1) * 1.9) alpha:1];
}

static void paintAura(UICollectionView *list, UIColor *color);

static void refreshSongAura(void) {
    if (gradientMode() != kGradientSong) return;
    NSString *trackURI = nil, *identity = nil;
    UIImage *image = SGRNowPlayingArtwork(&trackURI, &identity);
    if (!image) {
        sg_songAuraIdentity = nil;
        if (sg_homeList && sg_topPickColor) paintAura(sg_homeList, sg_topPickColor);
        return;
    }
    NSString *key = identity.length ? identity : [NSString stringWithFormat:@"%@:%p", trackURI, image];
    if ([key isEqualToString:sg_songAuraIdentity]) return;
    sg_songAuraIdentity = [key copy];
    NSUInteger request = ++sg_songAuraRequest;
    __weak UICollectionView *weakList = sg_homeList;
    [SGRPalette paletteForImage:image request:(SGRPaletteRequest){0} completion:^(SGRPalette *palette) {
        UICollectionView *list = weakList;
        if (!list || request != sg_songAuraRequest || gradientMode() != kGradientSong || !palette) return;
        paintAura(list, liftAuraColor(palette.fieldColor));
    }];
}

void SGRHomeGradientRefresh(void) {
    sg_songAuraIdentity = nil;
    sg_songAuraRequest++;
    NSInteger mode = gradientMode();
    if (!sg_homeList) return;
    if (backgroundMode() != kBackgroundGradient) {
        refreshCover();
        return;
    }
    if (mode == kGradientCustom) {
        UIColor *custom = gradientColorFromRGB(SGInt(SGRKeyHomeGradientColor, -1));
        if (custom) paintAura(sg_homeList, custom);
        else if (sg_topPickColor) paintAura(sg_homeList, sg_topPickColor);
    } else if (mode == kGradientSong) {
        refreshSongAura();
    } else if (sg_topPickColor) {
        paintAura(sg_homeList, sg_topPickColor);
    }
}

@interface SGRHomeGradientPicker : NSObject <UIColorPickerViewControllerDelegate>
@end

@implementation SGRHomeGradientPicker
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    NSInteger rgb = rgbFromColor(picker.selectedColor);
    if (rgb < 0) return;
    SGSetInt(SGRKeyHomeGradientColor, rgb);
    SGSetInt(SGRKeyHomeGradientMode, kGradientCustom);
    SGRHomeGradientRefresh();
    [NSNotificationCenter.defaultCenter postNotificationName:kGradientSettingsDidChange object:nil];
}
@end

static void pickGradientColor(void) {
    static SGRHomeGradientPicker *delegate;
    if (!delegate) delegate = [SGRHomeGradientPicker new];
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.supportsAlpha = NO;
    UIColor *stored = gradientColorFromRGB(SGInt(SGRKeyHomeGradientColor, -1));
    picker.selectedColor = stored ?: SGRAccent();
    picker.delegate = delegate;
    [SGTopController() presentViewController:picker animated:YES completion:nil];
}

// The rows follow the "Home page" switch as it is stored, not as Home read it at launch, so they come and go with it.
static BOOL glassHomeStored(void) {
    return SGFlag(SGRKeyHomeGlass, YES);
}

NSArray<SGModRow *> *SGRHomeGradientRows(void) {
    static NSArray<NSString *> *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @[@"Top pick", @"Custom colour", @"Follow song"];
    });
    SGModRow *mode = SGMenuRow(@"Gradient colour source", names, ^NSString *{
        NSInteger value = gradientMode();
        return names[(NSUInteger)value];
    }, ^(NSInteger index) {
        SGSetInt(SGRKeyHomeGradientMode, index);
        SGRHomeGradientRefresh();
        [NSNotificationCenter.defaultCenter postNotificationName:kGradientSettingsDidChange object:nil];
    });
    mode.visible = ^BOOL { return glassHomeStored() && backgroundMode() == kBackgroundGradient; };
    mode.refreshOn = kGradientSettingsDidChange;
    SGModRow *color = SGStatActionRow(@"Custom colour", nil, ^NSString *{
        UIColor *stored = gradientColorFromRGB(SGInt(SGRKeyHomeGradientColor, -1));
        if (!stored) return @"Choose colour";
        NSInteger rgb = rgbFromColor(stored);
        return [NSString stringWithFormat:@"#%06lX", (long)rgb];
    }, ^{ pickGradientColor(); });
    color.visible = ^BOOL { return glassHomeStored() && backgroundMode() == kBackgroundGradient && gradientMode() == kGradientCustom; };
    color.refreshOn = kGradientSettingsDidChange;

    static NSArray<NSString *> *backgrounds;
    if (!backgrounds) backgrounds = @[@"Gradient", @"Song's cover", @"Top pick's cover", @"Your photo", @"Drifting colours"];
    SGModRow *background = SGMenuRow(@"Background", backgrounds, ^NSString *{
        return backgrounds[(NSUInteger)backgroundMode()];
    }, ^(NSInteger index) {
        // Your photo with none stored yet: the picker, which stores it and the choice together.
        if (index == kBackgroundWallpaper && !SGRWallpaperStored()) { SGRWallpaperPick(); return; }
        SGSetInt(SGRKeyHomeBackground, index);
        SGRHomeGradientRefresh();
        [NSNotificationCenter.defaultCenter postNotificationName:kGradientSettingsDidChange object:nil];
    });
    background.visible = ^BOOL { return glassHomeStored(); };
    background.refreshOn = kGradientSettingsDidChange;
    SGModRow *blur = SGSliderRow(@"Background blur", nil, 0, 100, 5, ^double {
        return SGInt(SGRKeyHomeBackgroundBlur, 60);
    }, ^(double value) {
        SGSetInt(SGRKeyHomeBackgroundBlur, (NSInteger)value);
        refreshCover();
    }, ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f%%", value]; });
    blur.visible = ^BOOL { return glassHomeStored() && backgroundMode() != kBackgroundGradient && backgroundMode() != kBackgroundWallpaper && backgroundMode() != kBackgroundColours; };
    blur.refreshOn = kGradientSettingsDidChange;
    NSMutableArray *rows = [NSMutableArray arrayWithObjects:background, blur, nil];
    [rows addObjectsFromArray:SGRWallpaperRows(^BOOL { return glassHomeStored(); })];
    [rows addObjectsFromArray:@[mode, color]];
    return rows;
}

static NSInteger backgroundMode(void) {
    NSInteger mode = SGInt(SGRKeyHomeBackground, kBackgroundGradient);
    if (mode == kBackgroundWallpaper) return SGRWallpaperStored() ? mode : kBackgroundGradient;
    return mode == kBackgroundColours || (mode >= kBackgroundGradient && mode <= kBackgroundTopPick) ? mode : kBackgroundGradient;
}

// The Home page's own view: the list's ancestor a FunkisViewController owns, so the cover reaches under the header.
static UIView *pageViewOf(UIView *list) {
    for (UIView *v = list; v; v = v.superview) {
        if ([v.nextResponder isKindOfClass:UIViewController.class] && [NSStringFromClass([v.nextResponder class]) containsString:@"FunkisViewController"]) return v;
    }
    return nil;
}

// Spotify's black on the way from the list up to the page, and on the page's other parts (the header's wrapper),
// would cover the cover: cleared on every pass, since Spotify paints them again as it lays out.
static void clearToPage(UIView *list, UIView *page) {
    for (UIView *v = list; v && v != page.superview; v = v.superview) {
        if (SGIsBaseSurface(v.layer.backgroundColor)) v.layer.backgroundColor = NULL;
    }
    for (UIView *sub in page.subviews) {
        if (sub != sg_ambient && SGIsBaseSurface(sub.layer.backgroundColor)) sub.layer.backgroundColor = NULL;
    }
}

static void placeCover(UIView *list) {
    UIView *page = pageViewOf(list);
    if (!page || !sg_ambient) return;
    [sg_ambient placeInPage:page];
    clearToPage(list, page);
    // The soft top edge (Kit/SGREdgeEffect.x) blurs the list under the header into a band of its own: over one
    // canvas it reads as a seam, so the Home list goes without it while the cover is up.
    if (@available(iOS 26.0, *)) {
        UIScrollView *scroll = (UIScrollView *)list;
        if ([scroll isKindOfClass:UIScrollView.class] && !scroll.topEdgeEffect.hidden) scroll.topEdgeEffect.hidden = YES;
    }
}

// The chosen cover, blurred, behind the whole page: the playing song's (the top pick's while nothing plays), or the
// top pick's (the song's until a top pick has come).
static void refreshCover(void) {
    UICollectionView *list = sg_homeList;
    if (!list) return;
    NSInteger mode = backgroundMode();
    if (mode == kBackgroundGradient) {
        [sg_ambient removeFromSuperview];
        if (@available(iOS 26.0, *)) list.topEdgeEffect.hidden = NO;
        ((CAGradientLayer *)objc_getAssociatedObject(list, &kAuraKey)).hidden = NO;
        return;
    }
    if (mode != kBackgroundWallpaper && !SGRNowPlayingArtwork(NULL, NULL) && !sg_topPickCover) return;
    ((CAGradientLayer *)objc_getAssociatedObject(list, &kAuraKey)).hidden = YES;
    if (!sg_ambient) sg_ambient = [SGRAmbientView new];
    sg_ambient.mode = SGRAmbientModeNow();
    sg_ambient.blur = SGInt(SGRKeyHomeBackgroundBlur, 60);
    sg_ambient.artwork = sg_topPickCover;
    sg_ambient.followsPlaying = mode == kBackgroundSong || mode == kBackgroundColours || !sg_topPickCover;
    BOOL first = !sg_ambient.window;
    placeCover(list);
    if (first) for (UIView *cell in list.subviews) stripBase(cell, 3);
}

// The cards style themselves as they lay out, which can be before the shelf is large: ask each once more.
static void pokeCards(UICollectionView *shelf) {
    static char kPokedKey;
    NSHashTable *poked = objc_getAssociatedObject(shelf, &kPokedKey);
    if (!poked) {
        poked = [NSHashTable weakObjectsHashTable];
        objc_setAssociatedObject(shelf, &kPokedKey, poked, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UICollectionViewCell *cell in shelf.visibleCells) {
        if ([poked containsObject:cell]) continue;
        [poked addObject:cell];
        void (^poke)(void) = ^{
            SGForEachView(cell, ^(UIView *v) {
                if ([v.accessibilityIdentifier isEqualToString:@"Components.UI.HomeCard"]) [v setNeedsLayout];
            });
        };
        poke();
        __weak UICollectionViewCell *weak = cell;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (weak) poke(); });
    }
}

// The page's gradient: behind the list, in the colour of the cover at the shelf's leading edge, so it changes as the
// large shelf is scrolled. Cells lose their base-surface backgrounds so it shows through.
static UICollectionView *pageListOf(UIView *shelf) {
    for (UIView *v = shelf.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class] && v != shelf) return (UICollectionView *)v;
    }
    return nil;
}

static BOOL isHomeShelf(UICollectionView *shelf) {
    for (UIView *view = shelf; view; view = view.superview) {
        if ([NSStringFromClass(object_getClass(view)) containsString:@"Home_EvoPageImpl13HomeStructure"]) return YES;
    }
    return NO;
}

static UIImage *coverOf(UIView *card) {
    UIView *holder = SGRFindByIdentifier(card, @"Encore.ImageView", &kAuraImageKey);
    for (UIView *sub in holder.subviews) {
        if ([sub isKindOfClass:UIImageView.class] && ((UIImageView *)sub).image) return ((UIImageView *)sub).image;
    }
    return nil;
}

// Cells made or reused after the gradient came carry Spotify's black again: cleared as they lay out.
static void stripBase(UIView *cell, NSUInteger depth) {
    if (SGIsBaseSurface(cell.layer.backgroundColor)) cell.layer.backgroundColor = NULL;
    if (depth == 0) return;
    for (UIView *sub in cell.subviews) stripBase(sub, depth - 1);
}

static void paintAura(UICollectionView *list, UIColor *color) {
    // A cover in the background takes the page: no colour is drawn over it.
    // Nor behind the windows (HomeDeck.x): the gradient's first pass would take the black out of their displays.
    // Apple Music's pages are black.
    if (backgroundMode() != kBackgroundGradient || SGRDeckTheme() || SGRAppleTheme() || SGRPodTheme()) return;   // Pod: the screen is white
    CAGradientLayer *gradient = objc_getAssociatedObject(list, &kAuraKey);
    if (!gradient) {
        gradient = [CAGradientLayer layer];
        gradient.zPosition = -1;
        gradient.locations = @[@0, @0.35, @1];
        objc_setAssociatedObject(list, &kAuraKey, gradient, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [list.layer insertSublayer:gradient atIndex:0];
        for (UIView *cell in list.subviews) {
            SGForEachView(cell, ^(UIView *v) {
                if (SGIsBaseSurface(v.layer.backgroundColor)) v.layer.backgroundColor = NULL;
            });
        }
    }
    CGFloat over = 600, span = 620;
    CGRect frame = CGRectMake(0, -over - list.adjustedContentInset.top, list.bounds.size.width, over + span);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!CGRectEqualToRect(gradient.frame, frame)) gradient.frame = frame;
    [CATransaction commit];
    // The same colour again (a custom colour asks on every shelf pass) starts no new fade.
    if (!gradient.hidden && gradient.colors.count && CGColorEqualToColor((__bridge CGColorRef)gradient.colors.firstObject, color.CGColor)) return;
    NSArray *to = @[(id)color.CGColor, (id)color.CGColor, (id)[color colorWithAlphaComponent:0].CGColor];
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"colors"];
    fade.fromValue = gradient.presentationLayer.colors ?: gradient.colors;
    fade.toValue = to;
    fade.duration = SGRCrossfade;
    [gradient addAnimation:fade forKey:@"colors"];
    gradient.colors = to;
}

// Whether `shelf` sits in the lowest index path of the page list seen so far; a new list starts the count again.
static BOOL isTopShelf(UICollectionView *shelf, UICollectionView *list) {
    static __weak UICollectionView *seenList;
    static NSIndexPath *top;
    if (seenList != list) {
        seenList = list;
        top = nil;
    }
    UIView *cell = shelf.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    NSIndexPath *path = cell.superview == list ? [list indexPathForCell:(UICollectionViewCell *)cell] : nil;
    if (!path) return NO;
    if (top && [path compare:top] == NSOrderedDescending) return NO;
    top = path;
    return YES;
}

static void followAlbum(UICollectionView *shelf) {
    if (!isHomeShelf(shelf)) return;
    if (largeShelves()) pokeCards(shelf);
    if (!SGRHomeGlassStyle()) return;
    UICollectionView *list = pageListOf(shelf);
    if (!list) return;
    sg_homeList = list;
    // One-off: what draws the fade over the top of Home while it is scrolled (owner's report on 0.65.0), from the
    // navigation container down to the list's rows.
    if (list.contentOffset.y > 300) {
        UIView *page = pageViewOf(list);
        UIViewController *owner = [page.nextResponder isKindOfClass:UIViewController.class] ? (UIViewController *)page.nextResponder : nil;
        SGRDumpTreeOnce(@"home scrolled", owner.navigationController.view ?: page, 5);
    }
    if (sg_ambient.window) placeCover(list);
    // Not placed yet: the cover came only with a new song or the top picks' shelf, so a theme whose Home has no top
    // picks (Lucid) with a paused song kept Home black while Search and Library had the cover (sweep, 2026-12-04).
    else if (backgroundMode() != kBackgroundGradient) refreshCover();
    // The header's wrapper and the page carry Spotify's black above the list in the gradient look too: cleared so the
    // gradient runs up behind the header instead of stopping under a black band (device screenshot 2026-11-22).
    else if (pageViewOf(list)) clearToPage(list, pageViewOf(list));
    if (gradientMode() == kGradientCustom && backgroundMode() == kBackgroundGradient) {
        SGRHomeGradientRefresh();
        return;
    }
    // Only the shelf nearest the top gives the page its cover and colour: every shelf lays out, and the last one to
    // do it used to win.
    if (!isTopShelf(shelf, list)) return;
    UIView *lead = nil;
    CGFloat best = CGFLOAT_MAX, edge = shelf.contentOffset.x + SGRSideMargin;
    for (UICollectionViewCell *cell in shelf.visibleCells) {
        CGFloat d = fabs(CGRectGetMinX(cell.frame) - edge);
        if (d < best) { best = d; lead = cell; }
    }
    UIImage *image = lead ? coverOf(lead) : nil;
    if (!image) {
        // The covers arrive after the first layout: look again until one has.
        NSNumber *tries = objc_getAssociatedObject(shelf, &kAuraTriesKey);
        if (tries.integerValue < 20) {
            objc_setAssociatedObject(shelf, &kAuraTriesKey, @(tries.integerValue + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak UICollectionView *again = shelf;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [again setNeedsLayout];
            });
        }
        return;
    }
    if (objc_getAssociatedObject(shelf, &kAuraShownKey) == image) return;
    objc_setAssociatedObject(shelf, &kAuraShownKey, image, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    sg_topPickCover = image;
    if (backgroundMode() != kBackgroundGradient) {
        refreshCover();
        return;
    }
    __weak UICollectionView *weakShelf = shelf;
    SGRPaletteRequest request = {0};
    [SGRPalette paletteForImage:image request:request completion:^(SGRPalette *palette) {
        UICollectionView *s = weakShelf;
        if (!s || !palette || objc_getAssociatedObject(s, &kAuraShownKey) != image) return;
        UICollectionView *page = pageListOf(s);
        sg_topPickColor = liftAuraColor(palette.fieldColor);
        NSInteger mode = gradientMode();
        if (page && mode == kGradientDefault) paintAura(page, sg_topPickColor);
        else if (mode == kGradientSong) refreshSongAura();
    }];
}

// A shelf's heading text (its own boundary header, id Components.UI.SectionHeadingHome, the button's a11y label).
static NSString *headingOf(UIView *shelf) {
    __block NSString *found = nil;
    // only the shelf's header views (Element_List.SupplementaryItemView, its direct subviews): it lays out every frame
    for (UIView *header in shelf.subviews) {
        if (found || ![NSStringFromClass(header.class) containsString:@"SupplementaryItemView"]) continue;
        SGForEachView(header, ^(UIView *v) {
        if (found || ![v.accessibilityIdentifier isEqualToString:@"Components.UI.SectionHeadingHome"]) return;
        SGForEachView(v, ^(UIView *w) {
            if (!found && w.accessibilityLabel.length && ![w isKindOfClass:UILabel.class]) found = w.accessibilityLabel;
        });
        });
    }
    return found;
}

NSString *SGRHomeShelfHeading(UIView *cell) {
    __block UIView *shelf = nil;
    SGForEachView(cell, ^(UIView *v) { if (!shelf && [v isKindOfClass:UICollectionView.class]) shelf = v; });
    return shelf ? headingOf(shelf) : nil;
}

static void markSideways(UICollectionView *shelf) {
    NSArray *names = SGRHomeSidewaysShelves();
    if (!names) return;
    UICollectionViewLayout *layout = shelf.collectionViewLayout;
    if (!objc_getAssociatedObject(layout, &kWrappedKey)) return;
    // Read on every layout: Home reuses a shelf for another one as it scrolls, and its header view may stay the
    // same object with new words. A header is about ten views, so this costs little.
    NSString *heading = headingOf(shelf);
    if (!heading) return;
    BOOL want = [names containsObject:heading.lowercaseString] || [names containsObject:@"all"];
    BOOL was = objc_getAssociatedObject(layout, &kSidewaysKey) != nil, sized = NO;
    if (SGRLucidTheme()) {
        CGSize size = SGRLucidShelfCardSize(shelf, heading), had = [objc_getAssociatedObject(layout, &kLucidKey) CGSizeValue];
        sized = !CGSizeEqualToSize(size, had);
        if (sized) objc_setAssociatedObject(layout, &kLucidKey, [NSValue valueWithCGSize:size], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRLucidHomeShelf(shelf, heading);
    }
    if (want == was && !sized) return;
    objc_setAssociatedObject(layout, &kSidewaysKey, want ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGLog(@"redesign home: the \"%@\" shelf %@", heading, want ? @"drawn sideways" : @"back as Spotify's");
    [layout invalidateLayout];
    UIView *cell = shelf.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    dispatch_async(dispatch_get_main_queue(), ^{
        [cell invalidateIntrinsicContentSize];
        [sg_pageLayout invalidateLayout];
    });
}

BOOL SGRHomeShelfIsSideways(UIView *view) {
    static Class shelf;
    if (!shelf) shelf = SGClassNamed(@"_TtC16Home_CarouselKit29TouchCancellingCollectionView");
    for (UIView *v = view.superview; v; v = v.superview) {
        if (shelf && [v isKindOfClass:shelf]) return objc_getAssociatedObject(((UICollectionView *)v).collectionViewLayout, &kSidewaysKey) != nil;
    }
    return NO;
}

// The large shelf's cards sized themselves after its cell was measured and no longer fit: measure the cell again.
%hook _TtC16Home_CarouselKit29TouchCancellingCollectionView
- (void)layoutSubviews {
    %orig;
    if (SGRHomeSidewaysShelves()) markSideways((UICollectionView *)self);
    if (SGRLucidTheme()) SGRLucidHomePage((UICollectionView *)self);
    if (SGRHomeGlassStyle() || objc_getAssociatedObject(((UICollectionView *)self).collectionViewLayout, &kLargeKey))
        followAlbum((UICollectionView *)self);
}

- (void)setContentSize:(CGSize)size {
    %orig;
    UICollectionView *shelf = (UICollectionView *)self;
    UICollectionViewLayout *layout = shelf.collectionViewLayout;
    BOOL sideways = objc_getAssociatedObject(layout, &kSidewaysKey) != nil || objc_getAssociatedObject(layout, &kShortKey) != nil;
    if (sideways && fabs(size.height - shelf.bounds.size.height) > 0.5) {
        NSNumber *asked = objc_getAssociatedObject(layout, &kAskedKey);
        if (asked && asked.doubleValue == size.height) return;
        objc_setAssociatedObject(layout, &kAskedKey, @(size.height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *cell = shelf.superview;
        while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
        dispatch_async(dispatch_get_main_queue(), ^{ [cell invalidateIntrinsicContentSize]; [sg_pageLayout invalidateLayout]; });
        return;
    }
    if (!objc_getAssociatedObject(layout, &kLargeKey) || size.height <= shelf.bounds.size.height + 0.5) return;
    NSNumber *asked = objc_getAssociatedObject(layout, &kAskedKey);
    if (asked && asked.doubleValue == size.height) return;
    objc_setAssociatedObject(layout, &kAskedKey, @(size.height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *cell = shelf.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    dispatch_async(dispatch_get_main_queue(), ^{ [cell invalidateIntrinsicContentSize]; });
}
%end

%ctor {
    if (!SGRedesignedUI() || (!SGRHomeGlassStyle() && !largeShelves() && !SGRHomeSidewaysShelves())) return;
    [NSNotificationCenter.defaultCenter addObserverForName:SGRNowPlayingArtworkDidChangeNotification object:nil
                                                      queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (backgroundMode() != kBackgroundGradient) refreshCover();
        else if (gradientMode() == kGradientSong) refreshSongAura();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGRWallpaperDidChangeNotification object:nil
                                                      queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        SGRHomeGradientRefresh();
    }];
    %init;
}
