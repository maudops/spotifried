// Your Library of the Terminal theme, to docs/concepts/terminal/rebuild.html (390x844): drawn over Spotify's header, sort
// row and cells, which keep the touches and the data. Tree of 2026-12-11 (9.1.90).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRCovers.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTermPage.h"
#import "Library.h"

static const CGFloat kRow = 68, kAddRow = 34, kFoot = 60, kRowsTop = 45;   // the rows' top in the list, under the sort row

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

#pragma mark - the header

@interface SGRTermChip : UIControl
@property (nonatomic, copy) NSString *name;
@property (nonatomic) BOOL on;
@property (nonatomic, weak) UIView *source;
@end
@implementation SGRTermChip
- (void)drawRect:(CGRect)rect {
    CGRect box = CGRectMake(0, 14, self.bounds.size.width, 18);
    if (_on) SGRTermFill(box, SGRTermBright);
    SGRTermWrite(_name, box, 13, NO, _on ? SGRTermOnTop : SGRTermDim, NSTextAlignmentCenter);
}
// Spotify's chip is chosen as a cell of its strip.
- (void)tapped {
    UICollectionView *strip = nil;
    UICollectionViewCell *cell = nil;
    for (UIView *up = self.source; up && !strip; up = up.superview) {
        if ([up isKindOfClass:UICollectionViewCell.class]) cell = (UICollectionViewCell *)up;
        if ([up isKindOfClass:UICollectionView.class]) strip = (UICollectionView *)up;
    }
    NSIndexPath *path = cell ? [strip indexPathForCell:cell] : nil;
    if (path && [strip.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) [strip.delegate collectionView:strip didSelectItemAtIndexPath:path];
    else SGRActivate(self.source);
    // the strip's last move lays nothing out: the chips are read again once it has stopped
    UIView *head = self.superview.superview;
    if ([head respondsToSelector:@selector(refresh)]) [head performSelector:@selector(refresh) withObject:nil afterDelay:0.6];
}
@end

@interface SGRTermLibraryHead : SGRTermCanvas
@property (nonatomic, weak) UIView *header;
@end
@implementation SGRTermLibraryHead {
    SGRTermTop *_top;
    UIControl *_find;
    UIScrollView *_chips;
    BOOL _quiet;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    __weak SGRTermLibraryHead *weakSelf = self;
    _top = [SGRTermTop new];
    _top.left.accessibilityLabel = @"Your profile and settings";
    _top.left.onTap = ^{ SGRActivate(under(weakSelf.header, @"Components.UI.SideDrawerButton")); };
    _top.right.glyph = SGRTermPlus;
    _top.right.accessibilityLabel = @"Create playlist";
    _top.right.onTap = ^{ SGRActivate(under(weakSelf.header, @"YourLibraryHeader.plus")); };
    [_top setTitle:SGRTermPath(@"library") before:nil cursor:YES];
    _find = [UIControl new];
    _find.isAccessibilityElement = YES;
    _find.accessibilityLabel = @"Search your library";
    _find.accessibilityTraits = UIAccessibilityTraitButton;
    [_find addTarget:self action:@selector(find) forControlEvents:UIControlEventTouchUpInside];
    _chips = [UIScrollView new];
    _chips.showsHorizontalScrollIndicator = NO;
    for (UIView *part in @[_find, _chips, _top]) [self addSubview:part];
    return self;
}
- (void)find { SGRActivate(under(self.header, @"YourLibraryHeader.search")); }
- (void)refresh {
    UIView *face = under(self.header, @"Components.UI.SideDrawerButton");
    _top.left.hidden = !face;
    if (face) [_top.left showPictureOf:face];

    NSMutableArray<UIView *> *found = [NSMutableArray array];
    SGForEachView(self.header, ^(UIView *view) {
        NSString *name = NSStringFromClass(view.class);
        if (([name hasSuffix:@"FilterChipView"] || [name hasSuffix:@"ClearChipView"]) && view.bounds.size.width > 1) [found addObject:view];
    });
    [found sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:self.header].x) compare:@([b convertPoint:CGPointZero toView:self.header].x)];
    }];
    // a chip that left stays in the strip as a cell with no place
    for (UIView *chip in found.copy) {
        UIView *cell = chip;
        while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
        UICollectionView *strip = listOf(cell);
        if (cell && (cell.hidden || (strip && ![strip indexPathForCell:(UICollectionViewCell *)cell]))) [found removeObject:chip];
    }
    BOOL filtered = NO;
    for (UIView *chip in found) if ([NSStringFromClass(chip.class) hasSuffix:@"ClearChipView"]) filtered = YES;
    while (_chips.subviews.count > found.count) [_chips.subviews.lastObject removeFromSuperview];
    while (_chips.subviews.count < found.count) {
        SGRTermChip *chip = [SGRTermChip new];
        chip.opaque = NO;
        chip.isAccessibilityElement = YES;
        [chip addTarget:chip action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
        [_chips addSubview:chip];
    }
    CGFloat x = 0;
    for (NSUInteger i = 0; i < found.count; i++) {
        SGRTermChip *chip = _chips.subviews[i];
        BOOL clear = [NSStringFromClass(found[i].class) hasSuffix:@"ClearChipView"];
        chip.source = found[i];
        chip.name = clear ? @"x" : SGRTermTextIn(found[i]) ?: found[i].accessibilityLabel;
        chip.on = !clear && (!filtered || CGColorGetAlpha(found[i].subviews.firstObject.backgroundColor.CGColor) > 0.5);
        chip.accessibilityLabel = clear ? @"Clear filters" : chip.name;
        chip.accessibilityTraits = UIAccessibilityTraitButton | (filtered && chip.on ? UIAccessibilityTraitSelected : 0);
        CGFloat wide = ceil(SGRTermWidth(chip.name, 13, NO)) + 14;
        chip.frame = CGRectMake(x, 0, wide, 44);
        [chip setNeedsDisplay];
        x += wide + 6;
    }
    _chips.contentSize = CGSizeMake(MAX(0, x - 6), 44);
    // the words make way where the chips need the room
    BOOL quiet = filtered || x > self.bounds.size.width - 48 - 160;
    if (quiet != _quiet) {
        _quiet = quiet;
        [self setNeedsDisplay];
    }
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, edge = SGRTermEdge(), high = self.bounds.size.height, room = W - 48 - 2 * edge;
    _top.frame = CGRectMake(0, high - 97, W, 36);
    _find.frame = CGRectMake(12, high - 47, W - 24, 44);
    CGFloat wide = MIN(room, _chips.contentSize.width);
    _chips.frame = CGRectMake(W - 24 - edge - wide, high - 47, wide, 44);
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, y = self.bounds.size.height - 47, edge = SGRTermEdge();
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermPane(CGRectMake(12, y, W - 24, 44), @"/", @"find", nil);
    if (!_quiet) SGRTermWrite(@"search your library", CGRectMake(24 + edge, y, 170, 44), 13, NO, SGRTermDim, NSTextAlignmentLeft);
}
@end

void SGRTermLibraryHeader(UIView *header) {
    static char kHeadKey;
    SGRTermLibraryHead *head = objc_getAssociatedObject(header, &kHeadKey);
    if (!head) {
        head = [SGRTermLibraryHead new];
        head.header = header;
        objc_setAssociatedObject(header, &kHeadKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(head, header);
    [head refresh];
    // the chips come in, and change, without the header laying out again
    UIView *strip = under(under(header, @"Components.UI.FilterChips"), @"Layout.CollectionView");
    __weak SGRTermLibraryHead *weakHead = head;
    if (strip) SGRObserveLayout(strip, ^(UIView *view) { dispatch_async(dispatch_get_main_queue(), ^{ [weakHead refresh]; }); });
}

#pragma mark - the tree

static char kRowKey, kTopKey, kFootKey, kKindsKey, kHeightsKey, kCountKey;

static BOOL adds(UIView *cell) {
    __block BOOL add = NO;
    SGForEachView(cell, ^(UIView *view) { if (!add && ([view.accessibilityIdentifier hasPrefix:@"Components.UI.Add"] || [view.accessibilityIdentifier hasPrefix:@"Components.UI.Import"])) add = YES; });
    return add;
}

@interface SGRTermTreeRow : SGRTermCanvas
@property (nonatomic, weak) UICollectionViewCell *cell;
@property (nonatomic, strong) NSIndexPath *path;
@property (nonatomic) BOOL last;
@end
@implementation SGRTermTreeRow {
    SGRTermArt *_art;
    NSString *_name, *_detail;
    BOOL _adds, _pinned;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _art = [SGRTermArt new];
    [self addSubview:_art];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _art.frame = CGRectMake(12 + SGRTermEdge() + 42, 6, 56, 56);
}
- (void)refresh {
    UICollectionViewCell *cell = self.cell;
    UICollectionView *list = listOf(cell);
    NSIndexPath *last = nil;
    SGRRegridEnd(list, &last);
    self.path = [list indexPathForCell:cell];
    _last = self.path && [self.path isEqual:last];
    _adds = adds(cell);
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    __block UIView *art = nil, *pin = nil;
    __block NSString *said = nil;
    SGForEachView(cell, ^(UIView *view) {
        if ([view isDescendantOfView:self]) return;
        NSString *identifier = view.accessibilityIdentifier;
        if (!art && ([identifier isEqualToString:@"Components.UI.CardLibrary.Artwork"] || [identifier isEqualToString:@"Artwork.Row.Library"])) art = view;
        if ([identifier isEqualToString:@"Components.UI.PinIcon"]) pin = view;
        if (!said && view.accessibilityLabel.length && [view isKindOfClass:UIControl.class]) said = view.accessibilityLabel;
        if ([view isKindOfClass:UILabel.class] && !view.hidden && view.bounds.size.width > 1 && ((UILabel *)view).text.length && ![NSStringFromClass(view.class) isEqualToString:@"UIButtonLabel"]) [texts addObject:((UILabel *)view).text];
    });
    _name = texts.firstObject;
    _detail = texts.count > 1 ? [texts[1] stringByReplacingOccurrencesOfString:@"•" withString:@"·"] : nil;
    _pinned = pin && !pin.hidden;
    _art.hidden = _adds || !art || SGRCoversModeNow() == SGRCoversNone;
    SGTrace(@"termart", @"row %@ path %@ art %p source %p", _name, self.path, _art, art);
    if (!_art.hidden) [_art showPictureOf:art];
    [self setNeedsDisplay];

    // what each row holds, kept for the foot's count
    NSMutableDictionary *kinds = objc_getAssociatedObject(list, &kKindsKey);
    if (!kinds && list) objc_setAssociatedObject(list, &kKindsKey, kinds = [NSMutableDictionary dictionary], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSArray<NSString *> *parts = [said componentsSeparatedByString:@". "];
    if (self.path) kinds[self.path] = _adds ? @"" : parts.count > 1 ? parts[1].lowercaseString : @"item";
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, left = 12 + SGRTermEdge(), middle = floor(H / 2);
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermSides(self.bounds.size, 0, H);
    SGRTermFill(CGRectMake(left + 16, 0, 1, _last ? middle : H), SGRTermDim);
    SGRTermFill(CGRectMake(left + 16, middle - 1, 20, 1), SGRTermDim);
    if (_adds) {
        CGFloat plus = SGRTermWrite(@"+ ", CGRectMake(left + 42, 0, 24, H), 13, NO, SGRTermHot, NSTextAlignmentLeft);
        SGRTermWrite(_name, CGRectMake(left + 42 + MAX(plus, SGRTermWidth(@"+ ", 13, NO)), 0, W - left - 90, H), 13, NO, SGRTermDim, NSTextAlignmentLeft);
        return;
    }
    CGFloat x = left + (_art.hidden ? 42 : 110), wide = W - left - 12 - x;
    if (_name) SGRTermWrite(SGRTermFolder(_name), CGRectMake(x, 16, wide, 16), 13, YES, SGRTermBright, NSTextAlignmentLeft);
    CGFloat star = 0;
    if (_pinned) SGRTermWrite(@"*", CGRectMake(x, 35, star = SGRTermWidth(@"* ", 12, NO), 16), 12, NO, SGRTermHot, NSTextAlignmentLeft);
    SGRTermWrite(_detail, CGRectMake(x + star, 35, wide - star, 16), 12, NO, SGRTermDim, NSTextAlignmentLeft);
}
@end

void SGRTermLibraryCell(UICollectionViewCell *cell) {
    SGRTermTreeRow *row = objc_getAssociatedObject(cell, &kRowKey);
    if (!row) {
        row = [SGRTermTreeRow new];
        row.cell = cell;
        objc_setAssociatedObject(cell, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(row, cell);
    cell.clipsToBounds = YES;   // a grid's cover is taller than a row: the last one's hung out under the pane
    [row refresh];
    __weak SGRTermTreeRow *weakRow = row;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakRow refresh]; });   // Spotify fills the cell in after this pass
}

// The pane's top over the sort row: "by recents" sorts; the switch between rows and grid has nothing to switch here.
@interface SGRTermTreeTop : SGRTermCanvas
@property (nonatomic, weak) UIView *row;
@property (nonatomic, copy) NSString *hint;
@end
@implementation SGRTermTreeTop
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(sort)]];
    return self;
}
- (void)sort { SGRActivate(under(self.row, @"YourLibraryContent.sort")); }
- (BOOL)accessibilityActivate { [self sort]; return YES; }
- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    CGFloat left = 12 + SGRTermEdge();
    SGRTermFill(self.bounds, SGRTermPaper);
    CGContextSaveGState(UIGraphicsGetCurrentContext());
    UIRectClip(self.bounds);
    SGRTermPane(CGRectMake(12, 11, size.width - 24, size.height + 40), @"1", @"tree", self.hint);
    CGContextRestoreGState(UIGraphicsGetCurrentContext());
    SGRTermWrite(@".", CGRectMake(left + 12, size.height - 20 - SGRTermEdge(), 16, 16), 13, YES, SGRTermHot, NSTextAlignmentLeft);
    SGRTermFill(CGRectMake(left + 16, size.height - 6, 1, 6), SGRTermDim);
}
@end

NSString *SGRLibraryCount(UICollectionView *list, NSDictionary<NSIndexPath *, NSString *> *kinds) {
    // ponytail: counts the rows drawn so far; all of them have been by the time the foot is on screen, short of a jump there
    NSCountedSet<NSString *> *count = [NSCountedSet set];
    NSUInteger items = 0;
    for (NSInteger section = 0; section < list.numberOfSections; section++) for (NSInteger item = 0; item < [list numberOfItemsInSection:section]; item++) {
        NSIndexPath *path = [NSIndexPath indexPathForItem:item inSection:section];
        NSString *kind = [path isEqual:SGRRegridSkipped(list)] ? nil : kinds[path];
        if (!kind.length) continue;
        items++;
        [count addObject:kind];
    }
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *kind in @[@"playlist", @"artist", @"podcast", @"album"]) {
        NSUInteger n = [count countForObject:kind];
        if (n || ![kind isEqualToString:@"album"]) [parts addObject:[NSString stringWithFormat:@"%lu %@%@", (unsigned long)n, kind, n == 1 ? @"" : @"s"]];
        items -= n;
    }
    // a filtered list no longer says what each one is
    if (items && ![count countForObject:@"playlist"] && ![count countForObject:@"artist"] && ![count countForObject:@"podcast"] && ![count countForObject:@"album"])
        return [NSString stringWithFormat:@"%lu %@", (unsigned long)items, items == 1 ? @"item" : @"items"];
    if (items) [parts addObject:[NSString stringWithFormat:@"%lu more", (unsigned long)items]];
    return [parts componentsJoinedByString:@", "];
}

void SGRTermLibraryList(UICollectionView *list) {
    CGFloat top = kRowsTop + SGRTermEdge();
    SGRRegridRows(list, kRow, top, 0, kFoot + 12);

    NSMutableDictionary<NSIndexPath *, NSNumber *> *heights = [objc_getAssociatedObject(list, &kHeightsKey) mutableCopy] ?: [NSMutableDictionary dictionary];
    for (UICollectionViewCell *cell in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!path) continue;
        heights[path] = adds(cell) ? @(kAddRow) : nil;
        SGRTermTreeRow *row = objc_getAssociatedObject(cell, &kRowKey);
        if (row && ![row.path isEqual:path]) [row refresh];
    }
    objc_setAssociatedObject(list, &kHeightsKey, heights, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRRegridRowHeights(list, heights);
    NSIndexPath *last = nil;
    CGFloat end = SGRRegridEnd(list, &last);
    for (UICollectionViewCell *cell in list.visibleCells) {
        SGRTermTreeRow *row = objc_getAssociatedObject(cell, &kRowKey);
        if (row && last && row.last != [row.path isEqual:last]) [row refresh];
    }

    for (UIView *sub in list.subviews) {
        if (![NSStringFromClass(sub.class) containsString:@"SupplementaryElementContainer"] || !under(sub, @"YourLibraryContent.sort")) continue;
        SGRTermTreeTop *head = objc_getAssociatedObject(sub, &kTopKey);
        if (!head) {
            head = [SGRTermTreeTop new];
            head.row = sub;
            objc_setAssociatedObject(sub, &kTopKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (head.superview != sub) [sub addSubview:head];
        sub.clipsToBounds = NO;
        head.frame = CGRectMake(0, 0, list.bounds.size.width, top);
        NSString *by = SGRTermTextIn(under(sub, @"YourLibraryContent.sort")), *hint = by ? [@"by " stringByAppendingString:by] : nil;
        if (hint && ![head.hint isEqualToString:hint]) {
            head.hint = hint;
            head.accessibilityLabel = [@"Sorted " stringByAppendingString:hint];
            [head setNeedsDisplay];
        }
    }

    SGRTermCanvas *foot = objc_getAssociatedObject(list, &kFootKey);
    if (!foot) {
        foot = [SGRTermCanvas new];
        __weak UICollectionView *weakList = list;
        foot.draw = ^(CGSize size) {
            SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
            SGRTermSides(size, 0, size.height);
            SGRTermFoot(size);
            SGRTermWrite(objc_getAssociatedObject(weakList, &kCountKey), CGRectMake(24 + SGRTermEdge(), 20, size.width - 48, 16), 13, NO, SGRTermDim, NSTextAlignmentLeft);
        };
        objc_setAssociatedObject(list, &kFootKey, foot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    foot.hidden = end <= 0;
    if (foot.hidden) return;
    if (foot.superview != list) [list addSubview:foot];
    CGRect frame = CGRectMake(0, end, list.bounds.size.width, kFoot);
    if (!CGRectEqualToRect(foot.frame, frame)) foot.frame = frame;
    NSString *count = SGRLibraryCount(list, objc_getAssociatedObject(list, &kKindsKey));
    if ([objc_getAssociatedObject(list, &kCountKey) isEqualToString:count]) return;
    objc_setAssociatedObject(list, &kCountKey, count, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [foot setNeedsDisplay];
}
