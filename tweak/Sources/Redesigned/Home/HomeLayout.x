// Home's shortcut tiles in the layout theme's columns and density (Kit/SGRLayout.h): the grid is a collection view of
// its own (Element_List cells of Home_AnchorsAndShortcutsKit, 175 by 48, 8 apart, in a 358 wide cell of the page;
// tree of 2026-11-27), reflowed by Kit/SGRRegrid.h. The page's cell takes its height from the grid, so it is asked to
// measure again whenever the grid's height changes.
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRLayout.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "HomeDeck.h"
#import "Home.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Redesigned/Lucid/LucidPages.h"

static char kHeightKey, kGridKey, kPosterKey;

// The featured tile as a poster: its cover fills it (Spotify's own layout does that in a tall tile) and its name sits
// over a dark fade at the bottom. Spotify's title in a tile that tall is left empty, so the name is the tile's
// accessibility label. Removed when the cell is reused for a small tile.
@interface SGRPosterOverlay : UIView
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) CAGradientLayer *fade;
@property (nonatomic, strong) UILabel *name;
@end
@implementation SGRPosterOverlay
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        // the cover centred and filling the tile (Spotify's sits left and cropped in a tile this tall)
        _cover = [UIImageView new];
        _cover.contentMode = UIViewContentModeScaleAspectFill;
        _cover.clipsToBounds = YES;
        [self addSubview:_cover];
        _fade = [CAGradientLayer layer];
        _fade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.75].CGColor];
        [self.layer addSublayer:_fade];
        _name = [UILabel new];
        _name.font = [UIFont systemFontOfSize:19 weight:UIFontWeightHeavy];
        _name.textColor = UIColor.whiteColor;
        _name.numberOfLines = 2;
        [self addSubview:_name];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    SGRCoversMode covers = SGRCoversModeNow();
    if (covers == SGRCoversVinyl) {
        // the record centred in the tile's top, the name under the fade as before
        CGFloat side = round(MIN(b.size.width * 0.78, b.size.height * 0.62));
        _cover.frame = CGRectMake(round((b.size.width - side) / 2), round(b.size.height * 0.08), side, side);
        SGRCoversDressVinyl(_cover, YES);
    } else {
        _cover.frame = b;
        if (SGRCoversDrawn()) SGRCoversDressArt(_cover, YES);   // Characters, Blocks
    }
    // None: no picture, the tile a plate in the theme's raised colour with the name on it
    _cover.hidden = covers == SGRCoversNone;
    if (covers == SGRCoversNone) self.backgroundColor = SGRCoversPlateColor();
    _fade.hidden = covers != SGRCoversShown;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = CGRectMake(0, b.size.height * 0.5, b.size.width, b.size.height * 0.5);
    [CATransaction commit];
    CGSize fit = [_name sizeThatFits:CGSizeMake(b.size.width - 24, 60)];
    _name.frame = CGRectMake(12, b.size.height - 12 - fit.height, b.size.width - 24, fit.height);
}
@end

static UIView *tileIn(UIView *view) {
    if ([view.accessibilityIdentifier isEqualToString:@"Shortcut.Card.Home"]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = tileIn(sub);
        if (found) return found;
    }
    return nil;
}

// The tile's cover: the largest image shown in it (an image view's image, or what an Encore image view drew).
static UIImage *coverIn(UIView *view, CGFloat *best) {
    UIImage *found = nil;
    if (![view isKindOfClass:SGRPosterOverlay.class]) {
        UIImage *mine = nil;
        if ([view isKindOfClass:UIImageView.class]) mine = ((UIImageView *)view).image;
        else if ([view.accessibilityIdentifier isEqualToString:@"Encore.ImageView"]) {
            id contents = view.layer.contents;
            if (contents && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID()) mine = [UIImage imageWithCGImage:(__bridge CGImageRef)contents];
        }
        CGFloat area = mine.size.width * mine.size.height;
        if (mine && area > *best) { *best = area; found = mine; }
        for (UIView *sub in view.subviews) {
            UIImage *deeper = coverIn(sub, best);
            if (deeper) found = deeper;
        }
    }
    return found;
}

static void poster(UICollectionViewCell *cell, BOOL featured) {
    SGRPosterOverlay *overlay = objc_getAssociatedObject(cell, &kPosterKey);
    UIView *tile = featured ? tileIn(cell.contentView) : nil;
    if (!tile) {
        [overlay removeFromSuperview];
        objc_setAssociatedObject(cell, &kPosterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!overlay) {
        overlay = [SGRPosterOverlay new];
        objc_setAssociatedObject(cell, &kPosterKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (overlay.superview != tile) [tile addSubview:overlay];
    else [tile bringSubviewToFront:overlay];
    overlay.frame = tile.bounds;
    overlay.layer.cornerRadius = tile.layer.cornerRadius;
    overlay.layer.masksToBounds = YES;
    CGFloat best = 0;
    UIImage *cover = coverIn(tile, &best);
    // by the pixels, not the object: an Encore cover comes back as a new UIImage each pass
    if (cover && (cover.CGImage ? cover.CGImage != overlay.cover.image.CGImage : cover != overlay.cover.image)) {
        overlay.cover.image = cover;
        [overlay setNeedsLayout];   // the record's label draws the picture as it lays out
    }
    NSString *name = SGRHomeTileName(tile);
    if (name.length && ![overlay.name.text isEqualToString:name]) {
        overlay.name.text = name;
        [overlay setNeedsLayout];
    }
}

// A stylesheet's ShortcutTile { height: 150pt } (phase 5b: tiles laid out as covers over titles need the room).
static CGFloat themeTileHeight(void) {
    static CGFloat height = -1;
    if (height < 0) {
        NSArray *v = SGStyleLaunchValue(@"ShortcutTile", @"height");
        height = v.count == 1 ? MAX(0, MIN(400, [v[0] doubleValue])) : 0;
    }
    return height;
}

// ShortcutTile { -sg-feature-rows: 3 }: the first tile big on the left, the rest beside and below it (Lucid).
static NSInteger featureRows(void) {
    static NSInteger rows = -1;
    if (rows < 0) {
        NSArray *v = SGStyleLaunchValue(@"ShortcutTile", @"-sg-feature-rows");
        rows = v.count == 1 ? MAX(0, MIN(6, [v[0] integerValue])) : 0;
    }
    return rows;
}

static CGFloat tileHeight(void) {
    if (themeTileHeight() > 0) return themeTileHeight();
    switch (SGRLayoutDensityNow()) {
        case SGRDensityCompact: return 40;
        case SGRDensityRoomy: return 60;
        default: return 0;
    }
}

static void arrange(UICollectionView *grid) {
    if (SGRDeckTheme()) {
        SGRRegrid(grid, 1, 0, SGRTermTheme() ? kTermRow : 32);
        for (UICollectionViewCell *cell in grid.visibleCells) {
            UIView *tile = tileIn(cell.contentView);
            NSIndexPath *path = [grid indexPathForCell:cell];
            if (tile && path) SGRHomeDeckTile(tile, path.item + 1);
        }
        CGFloat rows = 0;
        if (SGRRegridded(grid, &rows, NULL)) SGRHomeDeckDress(grid, SGRHomeDeckQuick, rows);
        return;
    }
    NSInteger columns = SGRLayoutHomeColumns() ?: 2;
    CGFloat height = tileHeight();
    NSInteger rows = featureRows();
    if (SGRLucidTheme()) SGRLucidShortcuts(grid);
    else {
    if (rows > 0 && height <= 0) height = 56;
    SGRRegridFeatured(grid, columns, SGRLayoutGap(8), height, columns >= 2 ? rows : 0);
    for (UICollectionViewCell *tile in grid.visibleCells) {
        NSIndexPath *path = [grid indexPathForCell:tile];
        BOOL featured = rows > 0 && columns >= 2 && path && path.section == 0 && path.item == 0;
        SGStyleSetFeatured(tile, featured);
        poster(tile, featured);
    }
    }
    height = 0;
    if (!SGRRegridded(grid, &height, NULL) || fabs(height - grid.bounds.size.height) < 0.5) return;
    NSNumber *asked = objc_getAssociatedObject(grid, &kHeightKey);
    if (asked && fabs(asked.doubleValue - height) < 0.5) return;
    objc_setAssociatedObject(grid, &kHeightKey, @(height), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIView *cell = grid.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    UIView *outer = cell;
    // The page's cell keeps the grid (its descendant, so it lives as long) to answer its height from it, below.
    if (outer) objc_setAssociatedObject(outer, &kGridKey, grid, OBJC_ASSOCIATION_ASSIGN);
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UIView *v = grid; v && v != outer.superview; v = v.superview) [v invalidateIntrinsicContentSize];
        [((UICollectionView *)outer.superview).collectionViewLayout invalidateLayout];
    });
}

%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UIView *content = cell.contentView.subviews.firstObject;
    if (![NSStringFromClass(object_getClass(content)) containsString:@"Home_AnchorsAndShortcutsKit"]) return;
    UIView *grid = cell.superview;
    if ([grid isKindOfClass:UICollectionView.class]) arrange((UICollectionView *)grid);
}

// The page's cell holding the grid measured as tall as Spotify's grid (358 by 216, nothing around it): it takes the
// grid's new height instead, as Top picks does for its shelf (HomeTopPicks.x).
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    UICollectionView *grid = objc_getAssociatedObject(self, &kGridKey);
    CGFloat height = 0, spotify = 0;
    if (!grid || !SGRRegridded(grid, &height, &spotify)) return result;
    if (fabs(result.size.height - spotify) <= 1 || fabs(result.size.height - height) > 1) {
        CGFloat extra = MAX(0, result.size.height - spotify);
        result.size = CGSizeMake(result.size.width, height + (fabs(result.size.height - spotify) <= 1 ? 0 : extra));
    }
    return result;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGRDeckTheme() && !SGRLucidTheme() && !SGRLayoutHomeColumns() && SGRLayoutDensityNow() == SGRDensityComfortable && themeTileHeight() <= 0 && featureRows() <= 0) return;
    %init;
}
