#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRTermPage.h"
#import "Shared/Declutter/Declutter.h"
#import "Playlist.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Redesigned/Lucid/LucidPages.h"

// Under the text rather than the whole row, as the Music app draws it; the trailing end clears the page margin.
static const CGFloat kHairline = 0.5, kHairlineGap = 12;

static char kRowKey, kArtKey, kSubtitleKey, kLineKey, kToolbarKey;

static UIView *identified(UIView *root, NSString *identifier, const void *cacheKey) {
    return SGRFindByIdentifier(root, identifier, cacheKey);
}

static void clearSurface(UIView *view) {
    UIColor *color = view.backgroundColor;
    if (color && SGIsBaseSurface(color.CGColor)) view.backgroundColor = UIColor.clearColor;
}

static void applyHairline(UIView *row, CGFloat leading) {
    CALayer *line = objc_getAssociatedObject(row, &kLineKey);
    if (!line) {
        line = [CALayer layer];
        line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12].CGColor;
        line.zPosition = 1;
        objc_setAssociatedObject(row, &kLineKey, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (line.superlayer != row.layer) [row.layer addSublayer:line];
    CGRect bounds = row.bounds;
    CGRect frame = CGRectMake(leading, bounds.size.height - kHairline,
                              MAX(0, bounds.size.width - leading - SGRSideMargin), kHairline);
    if (CGRectEqualToRect(line.frame, frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    line.frame = frame;
    [CATransaction commit];
}

// The photo of who added the song, over its cover in a shared playlist (Hide clutter).
static void dropAddedBy(UIView *row) {
    static char kOverlayKey;
    UIView *overlay = identified(row, @"TrackRowElement.MediaOverlay.0", &kOverlayKey);
    if (!overlay) return;
    static Class face;
    if (!face) face = NSClassFromString(@"_TtCE14Encore_FaceKitO16EncoreFoundation6Encore10AvatarView");
    __block BOOL photo = NO;
    SGForEachView(overlay, ^(UIView *v) { if (face && [v isKindOfClass:face]) photo = YES; });
    CGFloat alpha = photo ? 0 : 1;
    if (overlay.alpha != alpha) overlay.alpha = alpha;
}

// The covers at the top of Liked Songs, for its tile in Lucid's library.
static void takeLiked(UIView *cell, UIView *art) {
    UICollectionView *list = (UICollectionView *)cell.superview;
    UIImageView *picture = nil;
    for (UIView *sub in art.subviews) if ([sub isKindOfClass:UIImageView.class]) { picture = (UIImageView *)sub; break; }
    if (!picture || ![list isKindOfClass:UICollectionView.class]) return;
    UIViewController *page = nil;
    for (UIResponder *r = list; r && !page; r = r.nextResponder) if ([r isKindOfClass:UIViewController.class]) page = (UIViewController *)r;
    static char kLikedKey;
    NSNumber *liked = objc_getAssociatedObject(page, &kLikedKey);
    // The page does not say which list it is (no spt_pageURI, 2026-12-20): its large name is the library tile's with the heart.
    if (!liked && page) {
        NSString *name = SGRLucidLikedName();
        if (!name) return;
        __block BOOL same = NO, named = NO;
        SGForEachView(page.viewIfLoaded, ^(UIView *v) {
            if (same || ![v isKindOfClass:UILabel.class] || ((UILabel *)v).font.pointSize < 20 || !((UILabel *)v).text.length) return;
            named = YES;
            same = [((UILabel *)v).text isEqualToString:name];
        });
        if (!named) return;
        liked = @(same);
        objc_setAssociatedObject(page, &kLikedKey, liked, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!liked.boolValue) return;
    __weak UICollectionView *weakList = list;
    __weak UIView *weakCell = cell;
    void (^take)(UIImageView *) = ^(UIImageView *view) {
        NSIndexPath *path = weakCell ? [weakList indexPathForCell:(UICollectionViewCell *)weakCell] : nil;
        if (path && view.image) SGRLucidLikedRow(path.item, view.image);
    };
    if (picture.image) take(picture);
    static char kTakenKey;
    if (objc_getAssociatedObject(picture, &kTakenKey)) return;
    objc_setAssociatedObject(picture, &kTakenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRObserveImage(picture, take);
}

static BOOL isAddRow(UIView *cell);
static BOOL isTrack(UIView *cell);
// The page is there before its songs: a row is unseen until it has its words, then comes in.
static void comeIn(UIView *cell, UIView *row) {
    static char kInKey;
    if (objc_getAssociatedObject(cell, &kInKey)) return;
    if (!SGRRevealShowsText(row)) {
        if (row.alpha != 0) row.alpha = 0;
        return;
    }
    objc_setAssociatedObject(cell, &kInKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (row.alpha > 0.5) return;
    [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction animations:^{ row.alpha = 1; } completion:nil];
}
static void applyRow(UIView *cell) {
    clearSurface(cell);
    // "Add songs" has its plus on a black square, seen where the page is not black
    if (SGRLucidTheme() && !isTrack(cell)) SGForEachView(cell, ^(UIView *v) { clearSurface(v); });   // by no size: it has none yet in the first pass
    UIView *row = identified(cell, @"Encore.ListRow", &kRowKey);
    if (!row) return;
    clearSurface(row);
    if (SGDeclutter(SGDeclutterAddedBy)) dropAddedBy(row);

    UIView *page = SGRPlaylistPageOf(cell);
    if (SGRRevealWaitsFor(page, SGRRevealList) && SGRRevealShowsText(row)) SGRRevealMark(page, SGRRevealList);
    if (!SGRPageDrawn() && isTrack(cell)) comeIn(cell, row);

    CGFloat leading = SGRSideMargin + 48 + kHairlineGap;
    UIView *art = identified(row, @"Encore.ImageView", &kArtKey);
    if (art) {
        if (art.layer.cornerRadius != SGRRadiusThumb) {
            art.layer.cornerRadius = SGRRadiusThumb;
            art.layer.cornerCurve = kCACornerCurveContinuous;
            art.clipsToBounds = YES;
        }
        CGRect frame = [row convertRect:art.bounds fromView:art];
        if (frame.size.width > 0) leading = CGRectGetMaxX(frame) + kHairlineGap;
    }

    UIView *subtitle = identified(row, @"Track.Row.Content.Subtitle", &kSubtitleKey);
    SGForEachView(subtitle, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return;
        UILabel *label = (UILabel *)v;
        if (![label.textColor isEqual:SGRSecondary()]) label.textColor = SGRSecondary();
    });

    if (SGRLucidTheme()) {
        SGRLucidPlaylistRow(cell, row);
        takeLiked(cell, art);
    } else applyHairline(row, leading);
}

// Spotify 9.1.90 dropped the pin_curation_actions flag and always pins the pills: the row sits on the page itself, over
// the tracks, and an empty cell of its height holds its place in the list (trees of 2026-12-10). Past that place the
// row follows the empty cell up and fades, instead of stopping over the tracks.
static const CGFloat kCurationFade = 28;
static char kPinnedKey;

// The outermost view that is the row and nothing else; nil while the row is in a cell of the list.
static UIView *pinnedCuration(UIView *page) {
    UIView *row = SGRFindByIdentifier(page, SGRPlaylistCurationIdentifier, &kPinnedKey);
    while (row.superview && CGSizeEqualToSize(row.superview.bounds.size, row.bounds.size)) row = row.superview;
    for (UIView *v = row; v && v != page; v = v.superview) if ([v isKindOfClass:UICollectionView.class]) return nil;
    return row;
}

void SGRPlaylistScrollCuration(UIView *page, UICollectionView *list) {
    UIView *row = page && list ? pinnedCuration(page) : nil;
    CGFloat height = row.bounds.size.height;
    if (!row || height < 1) return;
    SGRPlaylistDropVideoPill(row);
    if (SGRLucidTheme()) SGRLucidPills(row);
    // The list pins the empty cell under the row along with it (tree of 2026-12-10: y 365 scrolled 258), so the row's
    // own place is read off the first track, which stays put.
    CGFloat first = CGFLOAT_MAX;
    for (UICollectionViewLayoutAttributes *item in [list.collectionViewLayout layoutAttributesForElementsInRect:CGRectMake(0, 0, list.bounds.size.width, 2 * height)]) {
        if (item.representedElementCategory == UICollectionElementCategoryCell && fabs(item.frame.size.height - height) >= 1)
            first = MIN(first, CGRectGetMinY(item.frame));
    }
    if (first == CGFLOAT_MAX) return;
    CGFloat pinned = row.center.y - height / 2;
    CGFloat past = MAX(0, pinned - [list convertPoint:CGPointMake(0, first - height) toView:row.superview].y);
    static CGFloat traced = -100;
    if (fabs(traced - past) > 40) {
        traced = past;
        SGTrace(@"chips", @"row pinned at %.0f, first track at %.0f, offset %.0f: %.0f past", pinned, first, list.contentOffset.y, past);
    }
    CGAffineTransform moved = CGAffineTransformMakeTranslation(0, -past);
    if (!CGAffineTransformEqualToTransform(row.transform, moved)) row.transform = moved;
    CGFloat alpha = MAX(0, 1 - past / kCurationFade);
    if (row.alpha != alpha) row.alpha = alpha;
}

// Terminal's: the songs a table, what adds one the table's head, the pills "--new age" (Kit/SGRTermPage.m).
static char kAddSongsKey;
static const CGFloat kPillsHeight = 34;
// Spotify 9.1.90 put Add in the curation row it pins on the page, and keeps an empty cell of the row's height for it
// (52 in every tree: own-playlist/01.txt:33, two playlists on the Mac). Asked for a height, the cell keeps Spotify's.
static const CGFloat kPillsRow = 52;
// Liked Songs has no pinned row: there the cell holds Spotify's own "Add songs" row (AddMoreSectionElement, Liked Songs
// tree, Mac, 0.102.58) and stays the table's head, as before 0.102.58; giving it the pills' 52 left an empty band.
static BOOL isAddRow(UIView *cell) {
    for (UIView *host in @[cell, ((UICollectionViewCell *)cell).contentView]) {
        for (UIView *sub in host.subviews) {
            if ([NSStringFromClass(sub.class) containsString:@"AddMoreSectionElement"]) return YES;
        }
    }
    return NO;
}

static UICollectionView *listOf(UIView *cell) {
    UIView *view = cell.superview;
    while (view && ![view isKindOfClass:UICollectionView.class]) view = view.superview;
    return (UICollectionView *)view;
}
static BOOL isTrack(UIView *cell) {
    return [cell.accessibilityIdentifier hasPrefix:@"Playlist.ItemCell"];   // ".Active" on the one that plays
}
static BOOL isPills(UICollectionViewCell *cell) {
    return [NSStringFromClass(object_getClass(cell.contentView.subviews.firstObject ?: cell.subviews.firstObject)) containsString:@"CSNestedChipsElement"];
}
static void termCell(UICollectionViewCell *cell) {
    UICollectionView *list = listOf(cell);
    if (!list) return;
    SGRTermTrack(cell, isTrack(cell) ? identified(cell, @"Encore.ListRow", &kRowKey) : nil, list);
    if (isTrack(cell)) return;
    // The cell kept for the pinned row: the table's head used to be drawn in it, under the pills (Amp '97's ADD, EDIT,
    // SORT on its PLAYLIST EDITOR bar, k on the Mac, 0.102.57). It is the pills' place now; the first song heads the table.
    if (identified(cell, @"PlaylistCuration.AddButton", &kAddSongsKey)) {
        if (isAddRow(cell)) SGRTermAddCell(cell, list);
        else SGRTermPillsCell(cell);
    }
    else if (isPills(cell) && SGRTermTheme()) SGForEachView(cell, ^(UIView *view) {
        if ([NSStringFromClass(view.class) hasSuffix:@"8ChipView"]) SGRTermPill(view);
    });
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    if (!SGRPlaylistHeaderOf(cell)) return;
    SGRClearCellPaint(cell);
    SGRPlaylistTakeCuration(cell);
    applyRow(cell);
    if (SGRPageDrawn()) termCell((UICollectionViewCell *)self);
}

- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    if (SGRLucidTheme() && isTrack((UIView *)self)) {
        result.size = CGSizeMake(result.size.width, SGRLucidTrackHeight((UIView *)self));
        return result;
    }
    UICollectionView *list = SGRPageDrawn() ? listOf((UIView *)self) : nil;
    if (list) {
        CGFloat height = isTrack((UIView *)self) ? SGRTermTrackHeightAt(list, attributes.indexPath)
                       : identified((UIView *)self, @"PlaylistCuration.AddButton", &kAddSongsKey) ? (isAddRow((UIView *)self) ? SGRTermTableTop() : kPillsRow)
                       : isPills((UICollectionViewCell *)self) && SGRTermTheme() ? kPillsHeight : 0;
        if (height > 0) {
            result.size = CGSizeMake(result.size.width, height);
            return result;
        }
    }
    if (!SGRFindByIdentifier((UIView *)self, SGRPlaylistCurationIdentifier, &kToolbarKey)) return result;
    result.size = CGSizeMake(result.size.width, 0);
    ((UIView *)self).clipsToBounds = YES;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"redesign playlist: curation pills asked for a height, answered 0"); });
    return result;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell"]);
}
