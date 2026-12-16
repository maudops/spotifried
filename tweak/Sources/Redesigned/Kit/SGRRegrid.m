#import <objc/runtime.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "SGRRegrid.h"

@interface SGRGridSpec : NSObject
@property (nonatomic) NSInteger columns, featureRows;
@property (nonatomic) CGFloat gap, height, top;
@property (nonatomic, strong) NSIndexPath *skip;
@property (nonatomic, strong) NSDictionary<NSIndexPath *, NSValue *> *frames;   // cells moved
@property (nonatomic, strong) NSArray<NSArray<NSNumber *> *> *shifts;           // [spotify y, added] from there down
@property (nonatomic) CGFloat added, spotifyHeight;
@property (nonatomic) BOOL computing, rows;
@property (nonatomic) CGFloat heading, foot, end;
@property (nonatomic, strong) NSDictionary<NSIndexPath *, NSNumber *> *heights;
@property (nonatomic, strong) NSDictionary<NSIndexPath *, NSValue *> *heads;    // section headings moved
@property (nonatomic, strong) NSIndexPath *last;
@property (nonatomic) NSInteger tiles, tileColumns;   // the cells of the first `tiles` sections as keys in a grid, before the rows
@property (nonatomic) CGFloat tileHeight, tileGap, tileInset, tileAfter;
@end
@implementation SGRGridSpec
@end

static char kSpecKey;

static SGRGridSpec *specOf(id layout) { return objc_getAssociatedObject(layout, &kSpecKey); }

static Class superOf(id self) {
    Class cls = object_getClass(self);
    while (cls && [NSStringFromClass(cls) hasPrefix:@"SGRRegrid_"]) cls = class_getSuperclass(cls);
    return cls;
}

static NSArray *superElements(id self, CGRect rect) {
    struct objc_super s = {self, superOf(self)};
    return ((NSArray *(*)(struct objc_super *, SEL, CGRect))objc_msgSendSuper)(&s, @selector(layoutAttributesForElementsInRect:), rect);
}

static CGSize superContentSize(id self) {
    struct objc_super s = {self, superOf(self)};
    return ((CGSize (*)(struct objc_super *, SEL))objc_msgSendSuper)(&s, @selector(collectionViewContentSize));
}

// SGRRegridRows: everything in one column, in Spotify's order.
static void stack(SGRGridSpec *spec, NSArray<UICollectionViewLayoutAttributes *> *cells, NSArray<UICollectionViewLayoutAttributes *> *all, CGSize content, CGFloat width) {
    NSMutableDictionary *frames = [NSMutableDictionary dictionary], *heads = [NSMutableDictionary dictionary];
    NSMutableSet<NSNumber *> *headed = [NSMutableSet set];
    if (spec.heading > 0) for (UICollectionViewLayoutAttributes *a in all) {
        if (a.representedElementCategory != UICollectionElementCategorySupplementaryView || a.frame.size.width < width * 0.6) continue;
        [headed addObject:@(a.indexPath.section)];
        heads[a.indexPath] = [NSValue valueWithCGRect:CGRectMake(0, 0, width, 0)];   // unseen unless it has rows
    }
    CGFloat y = spec.top;
    NSInteger section = -1, tiled = 0, columns = MAX(1, spec.tileColumns);
    CGFloat tileWidth = floor((width - 2 * spec.tileInset - spec.tileGap * (columns - 1)) / columns);
    NSIndexPath *last = nil;
    for (UICollectionViewLayoutAttributes *a in cells) {
        CGSize size = a.frame.size;
        if (size.height < 1 || (spec.heading > 0 && size.width >= width * 0.6)) continue;
        if ([a.indexPath isEqual:spec.skip]) {
            frames[a.indexPath] = [NSValue valueWithCGRect:CGRectMake(0, y, width, 1)];
            continue;
        }
        if (a.indexPath.section < spec.tiles) {
            NSInteger col = tiled % columns, row = tiled / columns;
            frames[a.indexPath] = [NSValue valueWithCGRect:CGRectMake(spec.tileInset + col * (tileWidth + spec.tileGap), y + row * (spec.tileHeight + spec.tileGap), tileWidth, spec.tileHeight)];
            tiled++;
            continue;
        }
        if (tiled > 0) {
            y += ((tiled - 1) / columns + 1) * (spec.tileHeight + spec.tileGap) - spec.tileGap + spec.tileAfter;
            tiled = 0;
        }
        if (a.indexPath.section != section) {
            section = a.indexPath.section;
            if ([headed containsObject:@(section)]) {
                for (NSIndexPath *path in heads.allKeys) if (path.section == section) heads[path] = [NSValue valueWithCGRect:CGRectMake(0, y, width, spec.heading)];
                y += spec.heading;
            }
        }
        CGFloat height = spec.heights[a.indexPath] ? spec.heights[a.indexPath].doubleValue : spec.height;
        frames[a.indexPath] = [NSValue valueWithCGRect:CGRectMake(0, y, width, height)];
        y += height;
        last = a.indexPath;
    }
    if (tiled > 0) y += ((tiled - 1) / columns + 1) * (spec.tileHeight + spec.tileGap) - spec.tileGap + spec.tileAfter;
    spec.heads = heads;
    spec.last = last;
    spec.end = last ? y : 0;
    spec.added = last ? y + spec.foot - content.height : 0;
    spec.spotifyHeight = content.height;
    spec.shifts = @[];
    spec.frames = frames;
}

// Spotify's frames for every cell, reflowed into the spec's columns.
static void compute(UICollectionViewLayout *layout, SGRGridSpec *spec) {
    if (spec.frames || spec.computing) return;
    UICollectionView *list = layout.collectionView;
    CGFloat width = list.bounds.size.width;
    if (width < 1) return;
    spec.computing = YES;
    CGSize content = superContentSize(layout);
    NSArray<UICollectionViewLayoutAttributes *> *all = superElements(layout, CGRectMake(-width, -1000, width * 3, content.height + 2000));
    spec.computing = NO;
    NSMutableArray<UICollectionViewLayoutAttributes *> *cells = [NSMutableArray array];
    for (UICollectionViewLayoutAttributes *a in all) if (a.representedElementCategory == UICollectionElementCategoryCell) [cells addObject:a];
    [cells sortUsingComparator:^NSComparisonResult(UICollectionViewLayoutAttributes *a, UICollectionViewLayoutAttributes *b) { return [a.indexPath compare:b.indexPath]; }];

    if (spec.rows) {
        stack(spec, cells, all, content, width);
        return;
    }
    NSMutableDictionary *frames = [NSMutableDictionary dictionary];
    NSMutableArray *shifts = [NSMutableArray array];
    CGFloat added = spec.top;
    if (added) [shifts addObject:@[@(-1e6), @(added)]];
    NSUInteger i = 0;
    while (i < cells.count) {
        if (cells[i].frame.size.width >= width * 0.6) {
            if ([cells[i].indexPath isEqual:spec.skip]) {
                frames[spec.skip] = [NSValue valueWithCGRect:CGRectOffset(cells[i].frame, 0, added)];
                added -= cells[i].frame.size.height;
                [shifts addObject:@[@(CGRectGetMaxY(cells[i].frame) - 0.5), @(added)]];
            }
            i++;
            continue;
        }
        NSUInteger start = i;
        while (i < cells.count && cells[i].frame.size.width < width * 0.6 && cells[i].indexPath.section == cells[start].indexPath.section) i++;
        NSArray<UICollectionViewLayoutAttributes *> *run = [cells subarrayWithRange:NSMakeRange(start, i - start)];
        CGFloat left = CGFLOAT_MAX, right = 0, top = CGFLOAT_MAX, bottom = 0, rowGap = spec.gap;
        for (UICollectionViewLayoutAttributes *a in run) {
            left = MIN(left, CGRectGetMinX(a.frame));
            right = MAX(right, CGRectGetMaxX(a.frame));
            top = MIN(top, CGRectGetMinY(a.frame));
            bottom = MAX(bottom, CGRectGetMaxY(a.frame));
        }
        // The one left out keeps its place, unseen under the cell that takes it (moved()).
        for (UICollectionViewLayoutAttributes *a in run) {
            if (![a.indexPath isEqual:spec.skip]) continue;
            frames[spec.skip] = [NSValue valueWithCGRect:CGRectOffset(a.frame, 0, added)];
            NSMutableArray *rest = [run mutableCopy];
            [rest removeObject:a];
            run = rest;
            break;
        }
        NSInteger columns = spec.columns;
        CGFloat cellWidth = floor((right - left - spec.gap * (columns - 1)) / columns);
        CGFloat y = top + added;
        // featured: the run's first cell takes the first column for featureRows rows, the next cells fill the other
        // columns beside it, then the rest go on in full rows underneath
        NSUInteger rows = spec.featureRows;
        // only the grid's very first cell (section 0, item 0) is featured, the one HomeLayout marks
        if (rows > 0 && columns >= 2 && spec.height > 0 && run.count > 1 && run[0].indexPath.section == 0 && run[0].indexPath.item == 0) {
            CGFloat h = spec.height;
            UICollectionViewLayoutAttributes *first = run[0];
            frames[first.indexPath] = [NSValue valueWithCGRect:CGRectMake(left, y, cellWidth, rows * h + (rows - 1) * rowGap)];
            NSUInteger next = 1;
            for (NSUInteger row = 0; row < rows && next < run.count; row++) {
                for (NSInteger col = 1; col < columns && next < run.count; col++, next++) {
                    frames[run[next].indexPath] = [NSValue valueWithCGRect:CGRectMake(left + col * (cellWidth + spec.gap), y + row * (h + rowGap), cellWidth, h)];
                }
            }
            y += rows * (h + rowGap);
            for (NSUInteger k = 0; next < run.count; k++, next++) {
                NSUInteger col = k % (NSUInteger)columns;
                if (k > 0 && col == 0) y += h + rowGap;
                frames[run[next].indexPath] = [NSValue valueWithCGRect:CGRectMake(left + col * (cellWidth + spec.gap), y, cellWidth, h)];
            }
            if (next > 1 + rows * (columns - 1)) y += h + rowGap;
            CGFloat newBottom = y - rowGap;
            added = newBottom - bottom;
            [shifts addObject:@[@(bottom - 0.5), @(added)]];
            continue;
        }
        for (NSUInteger row = 0; row * columns < run.count; row++) {
            CGFloat rowHeight = 0;
            for (NSUInteger col = 0; col < (NSUInteger)columns && row * columns + col < run.count; col++) {
                UICollectionViewLayoutAttributes *a = run[row * columns + col];
                CGFloat h = spec.height > 0 ? spec.height : MAX(20, a.frame.size.height - a.frame.size.width + cellWidth);
                frames[a.indexPath] = [NSValue valueWithCGRect:CGRectMake(left + col * (cellWidth + spec.gap), y, cellWidth, h)];
                rowHeight = MAX(rowHeight, h);
            }
            y += rowHeight + rowGap;
        }
        CGFloat newBottom = run.count ? y - rowGap : top + added;
        added = newBottom - bottom;
        [shifts addObject:@[@(bottom - 0.5), @(added)]];
    }
    spec.frames = frames;
    spec.shifts = shifts;
    spec.added = added;
    spec.spotifyHeight = content.height;
}

static CGFloat shiftAt(SGRGridSpec *spec, CGFloat y) {
    CGFloat shift = 0;
    for (NSArray<NSNumber *> *s in spec.shifts) if (y >= s[0].doubleValue) shift = s[1].doubleValue;
    return shift;
}

static UICollectionViewLayoutAttributes *moved(UICollectionViewLayoutAttributes *a, SGRGridSpec *spec) {
    NSValue *frame = a.representedElementCategory == UICollectionElementCategoryCell ? spec.frames[a.indexPath] : nil;
    if (spec.rows) {
        if (a.representedElementCategory == UICollectionElementCategorySupplementaryView) frame = spec.heads[a.indexPath];
        if (!frame) return a;
        UICollectionViewLayoutAttributes *row = [a copy];
        row.frame = frame.CGRectValue;
        if (frame.CGRectValue.size.height < 2) {
            row.alpha = 0;
            row.zIndex = -1;
        }
        return row;
    }
    CGFloat shift = frame ? 0 : shiftAt(spec, CGRectGetMinY(a.frame));
    // a first heading Spotify holds at the top of the screen is already past the room above
    if (spec.top && a.representedElementCategory == UICollectionElementCategorySupplementaryView && a.indexPath.section == 0) shift = MAX(0, spec.top - CGRectGetMinY(a.frame));
    if (!frame && shift == 0) return a;
    UICollectionViewLayoutAttributes *copy = [a copy];
    copy.frame = frame ? frame.CGRectValue : CGRectOffset(a.frame, 0, shift);
    if (frame && [a.indexPath isEqual:spec.skip]) {
        copy.alpha = 0;
        copy.zIndex = -1;
    }
    return copy;
}

static NSArray *elementsInRect(UICollectionViewLayout *self, SEL _cmd, CGRect rect) {
    SGRGridSpec *spec = specOf(self);
    if (!spec || spec.computing) return superElements(self, rect);
    compute(self, spec);
    if (!spec.frames) return superElements(self, rect);
    // Spotify's elements from a rect wide enough to hold what moved into this one.
    CGFloat reach = fabs(spec.added) + 2000;
    NSArray *theirs = superElements(self, CGRectMake(rect.origin.x - 1000, rect.origin.y - reach, rect.size.width + 2000, rect.size.height + reach * 2));
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:theirs.count];
    for (UICollectionViewLayoutAttributes *a in theirs) {
        UICollectionViewLayoutAttributes *m = moved(a, spec);
        if (CGRectIntersectsRect(m.frame, rect)) [out addObject:m];
    }
    return out;
}

static UICollectionViewLayoutAttributes *itemAtPath(UICollectionViewLayout *self, SEL _cmd, NSIndexPath *path) {
    struct objc_super s = {self, superOf(self)};
    UICollectionViewLayoutAttributes *a = ((id (*)(struct objc_super *, SEL, id))objc_msgSendSuper)(&s, _cmd, path);
    SGRGridSpec *spec = specOf(self);
    if (!a || !spec || spec.computing) return a;
    compute(self, spec);
    return spec.frames ? moved(a, spec) : a;
}

static CGSize contentSize(UICollectionViewLayout *self, SEL _cmd) {
    CGSize size = superContentSize(self);
    SGRGridSpec *spec = specOf(self);
    if (!spec || spec.computing) return size;
    compute(self, spec);
    if (spec.frames) size.height = MAX(0, size.height + spec.added);
    return size;
}

static void prepare(UICollectionViewLayout *self, SEL _cmd) {
    struct objc_super s = {self, superOf(self)};
    ((void (*)(struct objc_super *, SEL))objc_msgSendSuper)(&s, _cmd);
    specOf(self).frames = nil;
}

static void invalidate(UICollectionViewLayout *self, SEL _cmd, UICollectionViewLayoutInvalidationContext *context) {
    struct objc_super s = {self, superOf(self)};
    ((void (*)(struct objc_super *, SEL, id))objc_msgSendSuper)(&s, _cmd, context);
    specOf(self).frames = nil;
}

// A cell measuring itself is not let to undo its new frame.
static BOOL keepsFrames(UICollectionViewLayout *self, SEL _cmd, UICollectionViewLayoutAttributes *preferred, UICollectionViewLayoutAttributes *original) {
    SGRGridSpec *spec = specOf(self);
    // a heading put at no height and asking for its own again would go round for ever (crash of 2026-12-11)
    if (spec.rows && original.representedElementCategory == UICollectionElementCategorySupplementaryView && spec.heads[original.indexPath]) return NO;
    if (spec && spec.frames[original.indexPath]) return NO;
    struct objc_super s = {self, superOf(self)};
    return ((BOOL (*)(struct objc_super *, SEL, id, id))objc_msgSendSuper)(&s, _cmd, preferred, original);
}

static Class shownClass(id self, SEL _cmd) { return superOf(self); }

static Class subclassFor(Class cls) {
    NSString *name = [@"SGRRegrid_" stringByAppendingString:NSStringFromClass(cls)];
    Class sub = NSClassFromString(name);
    if (sub) return sub;
    sub = objc_allocateClassPair(cls, name.UTF8String, 0);
    if (!sub) return nil;
    class_addMethod(sub, @selector(layoutAttributesForElementsInRect:), (IMP)elementsInRect, "@@:{CGRect={CGPoint=dd}{CGSize=dd}}");
    class_addMethod(sub, @selector(layoutAttributesForItemAtIndexPath:), (IMP)itemAtPath, "@@:@");
    class_addMethod(sub, @selector(collectionViewContentSize), (IMP)contentSize, "{CGSize=dd}@:");
    class_addMethod(sub, @selector(prepareLayout), (IMP)prepare, "v@:");
    class_addMethod(sub, @selector(invalidateLayoutWithContext:), (IMP)invalidate, "v@:@");
    class_addMethod(sub, @selector(shouldInvalidateLayoutForPreferredLayoutAttributes:withOriginalAttributes:), (IMP)keepsFrames, "B@:@@");
    class_addMethod(sub, @selector(class), (IMP)shownClass, "#@:");
    objc_registerClassPair(sub);
    return sub;
}

// The list's spec, its layout given the subclass that reads it.
static SGRGridSpec *specFor(UICollectionView *list, NSInteger columns) {
    UICollectionViewLayout *layout = list.collectionViewLayout;
    if (![NSStringFromClass(object_getClass(layout)) hasPrefix:@"SGRRegrid_"]) {
        Class sub = subclassFor(object_getClass(layout));
        if (!sub) return nil;
        SGLog(@"regrid: %@ in %@ now %@, %ld columns", NSStringFromClass(object_getClass(layout)), NSStringFromClass(list.class), NSStringFromClass(sub), (long)columns);
        object_setClass(layout, sub);
    }
    SGRGridSpec *spec = specOf(layout);
    if (!spec) {
        spec = [SGRGridSpec new];
        objc_setAssociatedObject(layout, &kSpecKey, spec, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return spec;
}

void SGRRegrid(UICollectionView *list, NSInteger columns, CGFloat gap, CGFloat height) {
    SGRRegridFeatured(list, columns, gap, height, 0);
}

void SGRRegridFeatured(UICollectionView *list, NSInteger columns, CGFloat gap, CGFloat height, NSInteger featureRows) {
    UICollectionViewLayout *layout = list.collectionViewLayout;
    if (!layout) return;
    SGRGridSpec *spec = specOf(layout);
    if (columns <= 0) {
        if (!spec) return;
        objc_setAssociatedObject(layout, &kSpecKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [layout invalidateLayout];
        return;
    }
    if (spec && !spec.rows && spec.columns == columns && spec.gap == gap && spec.height == height && spec.featureRows == featureRows) return;
    spec = specFor(list, columns);
    if (!spec) return;
    spec.rows = NO;
    spec.columns = columns;
    spec.gap = gap;
    spec.height = height;
    spec.featureRows = featureRows;
    spec.frames = nil;
    [layout invalidateLayout];
}
void SGRRegridRows(UICollectionView *list, CGFloat height, CGFloat top, CGFloat heading, CGFloat foot) {
    UICollectionViewLayout *layout = list.collectionViewLayout;
    SGRGridSpec *spec = layout ? specOf(layout) : nil;
    if (!layout || (spec.rows && spec.height == height && spec.top == top && spec.heading == heading && spec.foot == foot)) return;
    if (!(spec = specFor(list, 1))) return;
    spec.rows = YES;
    spec.columns = 1;
    spec.height = height;
    spec.top = top;
    spec.heading = heading;
    spec.foot = foot;
    spec.frames = nil;
    [layout invalidateLayout];
}

void SGRRegridRowTiles(UICollectionView *list, NSInteger count, NSInteger columns, CGFloat height, CGFloat gap, CGFloat inset, CGFloat after) {
    SGRGridSpec *spec = specOf(list.collectionViewLayout);
    if (!spec || (spec.tiles == count && spec.tileColumns == columns && spec.tileHeight == height && spec.tileGap == gap && spec.tileInset == inset && spec.tileAfter == after)) return;
    spec.tiles = count;
    spec.tileColumns = columns;
    spec.tileHeight = height;
    spec.tileGap = gap;
    spec.tileInset = inset;
    spec.tileAfter = after;
    spec.frames = nil;
    [list.collectionViewLayout invalidateLayout];
}

void SGRRegridRowHeights(UICollectionView *list, NSDictionary<NSIndexPath *, NSNumber *> *heights) {
    SGRGridSpec *spec = specOf(list.collectionViewLayout);
    if (!spec || spec.heights == heights || [spec.heights isEqual:heights]) return;
    spec.heights = [heights copy];
    spec.frames = nil;
    [list.collectionViewLayout invalidateLayout];
}

CGFloat SGRRegridEnd(UICollectionView *list, NSIndexPath **last) {
    SGRGridSpec *spec = specOf(list.collectionViewLayout);
    if (last) *last = spec.frames ? spec.last : nil;
    return spec.frames ? spec.end : 0;
}

void SGRRegridSkip(UICollectionView *list, NSIndexPath *skip) {
    SGRGridSpec *spec = specOf(list.collectionViewLayout);
    if (!spec || spec.skip == skip || [spec.skip isEqual:skip]) return;
    spec.skip = skip;
    spec.frames = nil;
    [list.collectionViewLayout invalidateLayout];
}

void SGRRegridTop(UICollectionView *list, CGFloat top) {
    SGRGridSpec *spec = specOf(list.collectionViewLayout);
    if (!spec || spec.top == top) return;
    spec.top = top;
    spec.frames = nil;
    [list.collectionViewLayout invalidateLayout];
}

NSIndexPath *SGRRegridSkipped(UICollectionView *list) {
    return specOf(list.collectionViewLayout).skip;
}

BOOL SGRRegridded(UICollectionView *list, CGFloat *height, CGFloat *spotifyHeight) {
    SGRGridSpec *spec = specOf(list.collectionViewLayout);
    if (!spec.frames) return NO;
    if (height) *height = spec.spotifyHeight + spec.added;
    if (spotifyHeight) *spotifyHeight = spec.spotifyHeight;
    return YES;
}
