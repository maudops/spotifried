// Your Library of the Pod theme, to the concept's S.library (docs/concepts/ipod/index.html): the kinds of thing it holds as
// menu rows with a count and the arrow, a RECENTS heading, then each playlist, album or artist as a row with its cover.
// Spotify's header goes (its chips are chosen through the rows); its cells keep the touches and the data, with Pod's rows
// (Pod/PodRows.m) laid over them. The list's inset is made 0 in Pod/PodPages.x. Tree: out/phone-tools/lib.tree
// (2026-12-12, 9.1.90).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Pod/Pod.h"
#import "Redesigned/Pod/PodRows.h"
#import "Library.h"

static const CGFloat kCategory = 36, kHeading = 20, kRow = 44;
static char kHeadKey, kSkinKey, kKindsKey, kHeaderKey, kAddsKey;

static UIView *under(UIView *view, NSString *identifier) {
    if ([view.accessibilityIdentifier isEqualToString:identifier]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = under(sub, identifier);
        if (found) return found;
    }
    return nil;
}

static UICollectionView *listOf(UIView *cell) {
    UIView *up = cell.superview;
    while (up && ![up isKindOfClass:UICollectionView.class]) up = up.superview;
    return (UICollectionView *)up;
}

static CGFloat unit(UIView *view) {
    CGFloat w = view.window.bounds.size.width ?: view.bounds.size.width;
    return w > 0 ? w / 348 : 1;
}

static NSString *firstText(UIView *root) {
    __block NSString *text = nil;
    SGForEachView(root, ^(UIView *v) {
        if (!text && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length && ![NSStringFromClass(v.class) isEqualToString:@"UIButtonLabel"]) text = ((UILabel *)v).text;
    });
    return text;
}

#pragma mark - the header

void SGRPodLibraryHeader(UIView *header) {
    header.alpha = 0;
    header.userInteractionEnabled = NO;
    // the list reads the chips from it
    UIView *page = header.superview;
    if (page) objc_setAssociatedObject(page, &kHeaderKey, header, OBJC_ASSOCIATION_ASSIGN);
}

// The chips Spotify's header shows now, in its order: a filter's own and the one that clears them.
static NSArray<UIView *> *chipsOf(UIView *header) {
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    SGForEachView(header, ^(UIView *view) {
        NSString *name = NSStringFromClass(view.class);
        if (!([name hasSuffix:@"FilterChipView"] || [name hasSuffix:@"ClearChipView"]) || view.bounds.size.width < 1) return;
        UIView *cell = view;
        while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
        UICollectionView *strip = listOf(cell);
        if (cell && (cell.hidden || (strip && ![strip indexPathForCell:(UICollectionViewCell *)cell]))) return;   // left, kept as a cell with no place
        [found addObject:view];
    });
    [found sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:header].x) compare:@([b convertPoint:CGPointZero toView:header].x)];
    }];
    return found;
}

// Spotify's chip chosen as a cell of its strip, as a tap on it is.
static void choose(UIView *chip) {
    UICollectionView *strip = nil;
    UICollectionViewCell *cell = nil;
    for (UIView *up = chip; up && !strip; up = up.superview) {
        if ([up isKindOfClass:UICollectionViewCell.class]) cell = (UICollectionViewCell *)up;
        if ([up isKindOfClass:UICollectionView.class]) strip = (UICollectionView *)up;
    }
    NSIndexPath *path = cell ? [strip indexPathForCell:cell] : nil;
    SGTrace(@"podpages", @"library: chip %@ at %@", firstText(chip) ?: @"clear", path);
    if (path && [strip.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) [strip.delegate collectionView:strip didSelectItemAtIndexPath:path];
    else SGRActivate(chip);
}

// What a chip's rows are called in the rows' spoken words ("Liked Songs. Playlist. <your name>."), for its count.
static NSString *kindOf(NSString *chip) {
    NSString *name = chip.lowercaseString;
    for (NSString *kind in @[@"playlist", @"artist", @"album", @"podcast", @"audiobook"]) if ([name hasPrefix:kind]) return kind;
    return nil;
}

@interface SGRPodLibraryHead : UIView
@property (nonatomic, weak) UICollectionView *list;
@property (nonatomic, copy) NSString *heading;
- (CGFloat)refresh;
@end
@implementation SGRPodLibraryHead
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = YES;
    self.contentMode = UIViewContentModeRedraw;
    self.layer.zPosition = 10;   // over the sort row Spotify keeps at the list's top
    return self;
}
// The rows again from the chips; the height they and the heading take.
- (CGFloat)refresh {
    UICollectionView *list = self.list;
    UIView *header = objc_getAssociatedObject(list.superview, &kHeaderKey) ?: objc_getAssociatedObject(list.superview.superview, &kHeaderKey);
    NSArray<UIView *> *chips = chipsOf(header);
    CGFloat k = unit(list), W = list.bounds.size.width;
    while (self.subviews.count > chips.count) [self.subviews.lastObject removeFromSuperview];
    while (self.subviews.count < chips.count) [self addSubview:[SGRPodRow new]];
    NSDictionary<NSIndexPath *, NSString *> *kinds = objc_getAssociatedObject(list, &kKindsKey);
    BOOL filtered = NO;
    for (UIView *chip in chips) if ([NSStringFromClass(chip.class) hasSuffix:@"ClearChipView"]) filtered = YES;
    for (NSUInteger i = 0; i < chips.count; i++) {
        SGRPodRow *row = self.subviews[i];
        UIView *chip = chips[i];
        BOOL clear = [NSStringFromClass(chip.class) hasSuffix:@"ClearChipView"];
        NSString *name = clear ? @"All" : firstText(chip) ?: chip.accessibilityLabel;
        // a filter on: its row says so where the others give a count
        // Spotify moves the chosen chip next to the one that clears (every chip's plate reads the same alpha: on phone, 0.101.0)
        BOOL on = filtered && !clear && i > 0 && [NSStringFromClass(chips[i - 1].class) hasSuffix:@"ClearChipView"];
        NSString *kind = kindOf(name), *right = nil;
        if (on) right = @"on";
        else if (kind && !filtered) {
            NSUInteger n = 0;
            for (NSString *each in kinds.allValues) if ([each isEqualToString:kind]) n++;
            if (n) right = [NSString stringWithFormat:@"%lu", (unsigned long)n];
        }
        row.chevron = YES;
        row.right = right;
        [row showTitle:name detail:nil art:nil];
        [row setNeedsDisplay];
        __weak UIView *weakChip = chip;
        row.onTap = ^{ if (weakChip) choose(weakChip); };
        row.frame = CGRectMake(0, i * round(kCategory * k), W, round(kCategory * k));
    }
    NSString *heading = firstText(under(list, @"YourLibraryContent.sort")) ?: @"Recents";
    if (![heading isEqualToString:_heading]) {
        _heading = heading;
        [self setNeedsDisplay];
    }
    return chips.count * round(kCategory * k) + round(kHeading * k);
}
- (void)drawRect:(CGRect)rect {
    CGFloat k = unit(self), high = round(kHeading * k);
    [SGRPodHex(0xFFFFFF, 1) setFill];
    UIRectFill(self.bounds);
    SGRPodDrawHeading(CGRectMake(0, self.bounds.size.height - high, self.bounds.size.width, high), _heading);
}
@end

void SGRPodLibraryList(UICollectionView *list) {
    SGRPodLibraryHead *head = objc_getAssociatedObject(list, &kHeadKey);
    if (!head) {
        head = [SGRPodLibraryHead new];
        head.list = list;
        objc_setAssociatedObject(list, &kHeadKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat top = [head refresh], k = unit(list);
    SGRRegridRows(list, round(kRow * k), top, 0, 0);
    // the add rows ("Add artists") are one line: the concept's 36
    static char kHeightsKey;   // kept: a row scrolled away keeps its height
    NSMutableDictionary<NSIndexPath *, NSNumber *> *heights = [objc_getAssociatedObject(list, &kHeightsKey) mutableCopy] ?: [NSMutableDictionary dictionary];
    for (UICollectionViewCell *cell in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:cell];
        if (path && [objc_getAssociatedObject(cell, &kAddsKey) boolValue]) heights[path] = @(round(kCategory * k));
    }
    objc_setAssociatedObject(list, &kHeightsKey, heights, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRRegridRowHeights(list, heights);
    if (head.superview != list) [list addSubview:head];
    else if (list.subviews.lastObject != head) [list bringSubviewToFront:head];
    CGRect frame = CGRectMake(0, 0, list.bounds.size.width, top);
    if (!CGRectEqualToRect(head.frame, frame)) {
        head.frame = frame;
        [head setNeedsDisplay];
    }
    list.backgroundColor = SGRPodHex(0xFFFFFF, 1);
}

#pragma mark - the rows

void SGRPodLibraryCell(UICollectionViewCell *cell) {
    SGRPodRow *row = objc_getAssociatedObject(cell, &kSkinKey);
    if (!row) {
        row = [SGRPodRow new];
        row.userInteractionEnabled = NO;   // the cell takes the touch, and opens what it holds
        row.chevron = YES;
        objc_setAssociatedObject(cell, &kSkinKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (row.superview != cell) [cell addSubview:row];
    else if (cell.subviews.lastObject != row) [cell bringSubviewToFront:row];
    if (!CGRectEqualToRect(row.frame, cell.bounds)) row.frame = cell.bounds;
    cell.clipsToBounds = YES;   // a grid's cover is taller than a row

    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    __block UIView *art = nil;
    __block NSString *said = nil;
    __block BOOL adds = NO;
    SGForEachView(cell, ^(UIView *view) {
        if ([view isDescendantOfView:row]) return;
        NSString *identifier = view.accessibilityIdentifier;
        if (!art && ([identifier isEqualToString:@"Components.UI.CardLibrary.Artwork"] || [identifier isEqualToString:@"Artwork.Row.Library"])) art = view;
        if ([identifier hasPrefix:@"Components.UI.Add"] || [identifier hasPrefix:@"Components.UI.Import"]) adds = YES;
        if (!said && view.accessibilityLabel.length && [view isKindOfClass:UIControl.class]) said = view.accessibilityLabel;
        if ([view isKindOfClass:UILabel.class] && !view.hidden && view.bounds.size.width > 1 && ((UILabel *)view).text.length && ![NSStringFromClass(view.class) isEqualToString:@"UIButtonLabel"]) [texts addObject:((UILabel *)view).text];
    });
    row.hasArt = !adds;
    NSString *detail = texts.count > 1 ? [texts[1] stringByReplacingOccurrencesOfString:@"•" withString:@"·"] : nil;
    UIImage *picture = art ? SGRPodPictureIn(art, 10) : nil;
    [row showTitle:texts.firstObject detail:detail art:picture];

    // what each row holds, for the categories' counts
    UICollectionView *list = listOf(cell);
    NSIndexPath *path = [list indexPathForCell:cell];
    NSArray<NSString *> *parts = [said componentsSeparatedByString:@". "];
    if (list && path && !adds && parts.count > 1) {
        NSMutableDictionary *kinds = objc_getAssociatedObject(list, &kKindsKey);
        if (!kinds) objc_setAssociatedObject(list, &kKindsKey, kinds = [NSMutableDictionary dictionary], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        kinds[path] = parts[1].lowercaseString;
    }
    objc_setAssociatedObject(cell, &kAddsKey, @(adds), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Spotify fills the cell in after it lays out: the add rows' words come late too (out/phone-tools/plib.tree)
    if ((!picture && !adds) || !texts.count) {
        __weak UICollectionViewCell *weakCell = cell;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (weakCell) SGRPodLibraryCell(weakCell); });
    }
}
