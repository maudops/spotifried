#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Declutter/Declutter.h"
#import "Artist.h"

static char kSettledKey, kKindsKey, kDroppedKey, kCountsKey, kTrackKey, kFooterKey, kFooterRowKey;

typedef NS_ENUM(NSInteger, SGRArtistCell) {
    SGRArtistCellOther,
    SGRArtistCellSpacer,
    SGRArtistCellHeading,
    SGRArtistCellVideos,
    SGRArtistCellClutter,   // the heading of a section Hide clutter leaves out
};

// ponytail: told by their English headings, as the cells under them are all the same cards; in another language these
// sections stay until their words are added here.
static BOOL isClutter(UIView *heading) {
    __block NSString *title = nil;
    SGForEachView(heading, ^(UIView *v) {
        if (!title && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) title = ((UILabel *)v).text;
    });
    if ([title isEqualToString:@"Artist pick"]) return SGDeclutter(SGDeclutterArtistPick);
    if ([title isEqualToString:@"Artist Playlists"] || [title hasPrefix:@"Featuring "]) return SGDeclutter(SGDeclutterArtistLists);
    if ([title isEqualToString:@"About"]) return SGDeclutter(SGDeclutterArtistAbout);
    if ([title isEqualToString:@"Fans Also Like"]) return SGDeclutter(SGDeclutterArtistRelated);
    if ([title isEqualToString:@"Appears On"]) return SGDeclutter(SGDeclutterArtistAppears);
    return NO;
}

static SGRArtistCell kindOf(UIView *content, CGFloat height) {
    __block SGRArtistCell kind = SGRArtistCellOther;
    SGForEachView(content, ^(UIView *v) {
        NSString *identifier = v.accessibilityIdentifier;
        if (kind != SGRArtistCellOther || !identifier.length) return;
        if ([identifier isEqualToString:@"Components.UI.MusicVideoShelfHeader"] ||
            [identifier isEqualToString:@"Music-Videos.Video-Card-Carousel"] ||
            [identifier isEqualToString:@"WatchFeedCarouselEntryPointElement"]) kind = SGRArtistCellVideos;
        else if ([identifier isEqualToString:@"Components.UI.SectionHeadingHome"]) kind = isClutter(v) ? SGRArtistCellClutter : SGRArtistCellHeading;
    });
    if (kind == SGRArtistCellOther && height <= 16.5 && content.subviews.count <= 1) {
        __block BOOL empty = YES;
        SGForEachView(content, ^(UIView *v) { if (v.accessibilityIdentifier.length) empty = NO; });
        if (empty) kind = SGRArtistCellSpacer;
    }
    return kind;
}

static NSMutableDictionary<NSIndexPath *, NSNumber *> *kindsOf(UICollectionView *list) {
    NSMutableDictionary *kinds = objc_getAssociatedObject(list, &kKindsKey);
    if (!kinds) {
        kinds = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(list, &kKindsKey, kinds, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return kinds;
}

static NSMutableSet<NSIndexPath *> *droppedOf(UICollectionView *list) {
    NSMutableSet *dropped = objc_getAssociatedObject(list, &kDroppedKey);
    if (!dropped) {
        dropped = [NSMutableSet set];
        objc_setAssociatedObject(list, &kDroppedKey, dropped, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return dropped;
}

static void refreshListState(UICollectionView *list) {
    NSMutableArray<NSNumber *> *counts = [NSMutableArray arrayWithCapacity:list.numberOfSections];
    for (NSInteger section = 0; section < list.numberOfSections; section++) {
        [counts addObject:@([list numberOfItemsInSection:section])];
    }
    NSArray<NSNumber *> *previous = objc_getAssociatedObject(list, &kCountsKey);
    if (previous && ![previous isEqualToArray:counts]) {
        // Pagination shifts index paths; cached video drops must not land on the newly appended rows.
        [kindsOf(list) removeAllObjects];
        [droppedOf(list) removeAllObjects];
        __weak UICollectionView *weakList = list;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakList.collectionViewLayout invalidateLayout]; });
    }
    objc_setAssociatedObject(list, &kCountsKey, [counts copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UICollectionView *listOf(UIView *cell) {
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class]) return (UICollectionView *)v;
    }
    return nil;
}

static void settle(UICollectionViewCell *cell, CGFloat natural) {
    UIView *content = cell.contentView;
    objc_setAssociatedObject(cell, &kSettledKey, @(natural), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (content.autoresizingMask & UIViewAutoresizingFlexibleHeight) content.autoresizingMask &= ~UIViewAutoresizingFlexibleHeight;
    CGRect frame = CGRectMake(0, 0, cell.bounds.size.width, natural);
    if (!CGRectEqualToRect(content.frame, frame)) content.frame = frame;
    if (!content.hidden) content.hidden = YES;
    if (!cell.clipsToBounds) cell.clipsToBounds = YES;
    cell.accessibilityElementsHidden = YES;
}

static void unsettle(UICollectionViewCell *cell) {
    UIView *content = cell.contentView;
    objc_setAssociatedObject(cell, &kSettledKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    content.autoresizingMask |= UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    content.frame = cell.bounds;
    content.hidden = NO;
    cell.clipsToBounds = NO;
    cell.accessibilityElementsHidden = NO;
}

// The cell `back` items before `path` in the list, across the end of a section if it has to.
static NSIndexPath *before(UICollectionView *list, NSIndexPath *path, NSInteger back) {
    NSInteger section = path.section, item = path.item - back;
    while (item < 0 && section > 0) {
        section--;
        item += [list numberOfItemsInSection:section];
    }
    return item >= 0 ? [NSIndexPath indexPathForItem:item inSection:section] : nil;
}

static void dropHeadingOf(UICollectionView *list, NSIndexPath *path) {
    NSMutableDictionary *kinds = kindsOf(list);
    NSMutableSet *dropped = droppedOf(list);
    BOOL added = NO;
    NSIndexPath *heading = before(list, path, 1);
    if (heading && [kinds[heading] integerValue] == SGRArtistCellHeading && ![dropped containsObject:heading]) {
        [dropped addObject:heading];
        added = YES;
        NSIndexPath *spacer = before(list, path, 2);
        if (spacer && [kinds[spacer] integerValue] == SGRArtistCellSpacer) [dropped addObject:spacer];
    }
    if (!added) return;
    __weak UICollectionView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakList.collectionViewLayout invalidateLayout]; });
}

// Under a heading left out, up to and with the spacer that ends its section.
static BOOL underClutter(UICollectionView *list, NSIndexPath *path) {
    NSDictionary *kinds = kindsOf(list);
    for (NSInteger back = 1; back <= 6; back++) {
        NSIndexPath *above = before(list, path, back);
        NSNumber *kind = above ? kinds[above] : nil;
        if (!kind || kind.integerValue == SGRArtistCellSpacer || kind.integerValue == SGRArtistCellHeading) return NO;
        if (kind.integerValue == SGRArtistCellClutter) return YES;
    }
    return NO;
}

static void logOnce(NSString *what) {
    static NSMutableSet<NSString *> *logged;
    if (!logged) logged = [NSMutableSet set];
    if ([logged containsObject:what]) return;
    [logged addObject:what];
    SGLog(@"redesign artist: %@", what);
}

// Spotify lays "Show more" over the lower half of the last popular track and fades the track out under it: the button's
// top is pinned 40 pt down a 64 pt row (constraints read on 2026-12-10). The redesign's page has no such fade, so the
// pin goes to the row's end, before the cell is measured; the cell then comes out taller on its own.
static void footerUnderRow(UIView *cell) {
    UIView *footer = SGRFindByIdentifier(cell, @"Components.UI.ListSectionFooter.Button", &kFooterKey);
    UIView *row = footer ? SGRFindByIdentifier(cell, @"Components.UI.RetrievalRowElementUI*", &kFooterRowKey) : nil;
    if (!row) return;
    while (footer.superview && ![row isDescendantOfView:footer.superview]) footer = footer.superview;
    UIView *both = footer.superview;
    while (row.superview && row.superview != both) row = row.superview;
    if (!both || row.superview != both) return;
    CGFloat height = ceil([row systemLayoutSizeFittingSize:CGSizeMake(cell.bounds.size.width, 0)
                             withHorizontalFittingPriority:UILayoutPriorityRequired
                                   verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height);
    for (NSLayoutConstraint *pin in both.constraints) {
        if (pin.firstItem != footer || pin.firstAttribute != NSLayoutAttributeTop || pin.secondItem != both) continue;
        if (height > 0 && height < 200 && pin.constant < height) pin.constant = height;
    }
}

%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UICollectionView *list = listOf(cell);
    // Only the page's own list: a card inside a carousel is a cell of the same class, and its row decides.
    BOOL page = list && ![listOf(list) isKindOfClass:UICollectionView.class] && SGRArtistPageOf(cell) && attributes.indexPath;
    if (!page) {
        if (objc_getAssociatedObject(cell, &kSettledKey)) unsettle(cell);
        return %orig;
    }
    footerUnderRow(cell);
    UICollectionViewLayoutAttributes *result = %orig;
    refreshListState(list);
    NSIndexPath *path = attributes.indexPath;
    UIView *content = cell.contentView.subviews.firstObject ?: cell.contentView;
    SGRArtistCell kind = kindOf(content, result.size.height);
    // A heading that turns out to be clutter after its section was measured: that is measured again.
    if (kind == SGRArtistCellClutter && [kindsOf(list)[path] integerValue] != kind) {
        __weak UICollectionView *weakList = list;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakList.collectionViewLayout invalidateLayout]; });
    }
    kindsOf(list)[path] = @(kind);

    BOOL clutter = kind == SGRArtistCellClutter || (kind != SGRArtistCellHeading && underClutter(list, path));
    BOOL drop = clutter || kind == SGRArtistCellVideos || [droppedOf(list) containsObject:path];
    if (kind == SGRArtistCellVideos) {
        [droppedOf(list) addObject:path];
        dropHeadingOf(list, path);
    }
    if (!drop) {
        if (objc_getAssociatedObject(cell, &kSettledKey)) unsettle(cell);
        return result;
    }
    settle(cell, MAX(1, result.size.height));
    result.size = CGSizeMake(result.size.width, 0);
    logOnce(clutter ? @"clutter dropped from the Music list" : @"the videos dropped from the Music list");
    return result;
}

// The cell's own passes size the content to the cell again.
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    NSNumber *settled = objc_getAssociatedObject(self, &kSettledKey);
    if (settled) settle(cell, settled.doubleValue);
    UICollectionView *list = listOf(cell);
    UIView *page = list && ![listOf(list) isKindOfClass:UICollectionView.class] ? SGRArtistPageOf(cell) : nil;
    if (page) {
        SGRClearCellPaint(cell);
        if (SGRRevealWaitsFor(page, SGRRevealList)) {
            UIView *track = SGRFindByIdentifier(cell, @"Components.UI.RetrievalRowElementUI*", &kTrackKey);
            if (track && SGRRevealShowsText(track)) SGRRevealMark(page, SGRRevealList);
        }
    }
}

- (void)prepareForReuse {
    %orig;
    if (objc_getAssociatedObject(self, &kSettledKey)) unsettle((UICollectionViewCell *)self);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC12Element_List18CollectionViewCell"]);
}
