// Your Library of the Amp '97 theme, to docs/concepts/amp/search-library.html (390x844, approved 2026-12-11): the deck's
// playlist editor. A title plate between the profile and a create key, the filters as keys with lights, an LCD window that
// says what plays and what the library holds, then the items as LCD rows in a "playlist editor" window with keys at its
// foot. Drawn over Spotify's header, sort row and cells, which keep the touches and the data, as Terminal's is
// (LibraryTerm.m). Tree of 2026-12-11 (9.1.90).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRCovers.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRTermPage.h"
#import "Shared/Player/PlayerState.h"
#import "Library.h"

// The list's top: the display window (8 to 106), the editor window's top and caption, the LCD's column strip.
static const CGFloat kTop = 174, kRow = 54, kAddRow = 34, kFoot = 72;

static NSString *const kAdd = @"M12 4L12 20M4 12L20 12", *const kSort = @"M7 3L7 21M3 7L7 3L11 7M17 21L17 3M13 17L17 21L21 17",
                  *const kFind = @"O10 10 6M15 15L21 21";

static char kHeadKey, kRowKey, kTopKey, kFootKey, kKindsKey, kHeightsKey, kCountKey, kSortKey;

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

static UIView *pageOf(UIView *view) {
    // the library's root holds both the header and the list
    UIView *up = view;
    while (up && !under(up, @"YourLibraryHeader.plus")) up = up.superview;
    return up;
}

// A key with a glyph over its word, or a word alone with a light (a filter).
@interface SGRDeckWordKey : UIControl
@property (nonatomic, copy) NSString *word, *glyph;
@property (nonatomic) NSInteger light;   // -1 none, 0 off, 1 on
@property (nonatomic, copy) void (^onTap)(void);
@end
@implementation SGRDeckWordKey
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _light = -1;
    [self addTarget:self action:@selector(sgr_tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)sgr_tapped { if (self.onTap) self.onTap(); }
- (BOOL)accessibilityActivate { [self sgr_tapped]; return YES; }
- (void)setHighlighted:(BOOL)highlighted {
    BOOL was = self.highlighted;
    [super setHighlighted:highlighted];
    if (was != highlighted) SGRDeckRedraw(self, !highlighted);
}
- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    SGRDeckKeyFace(self.bounds, self.highlighted || _light == 1);
    if (_light >= 0) SGRDeckLight(CGPointMake(5, 5), _light == 1);
    if (_glyph) {
        SGRDeckDrawGlyph(_glyph, CGRectMake(0, 5, size.width, 22), 16, 2.5, SGRDeckWhite);
        SGRDeckWrite(_word, CGRectMake(2, 27, size.width - 4, 14), 9, 1.5, SGRDeckWhite, NSTextAlignmentCenter);
    } else SGRDeckWrite(_word, CGRectMake(6, 0, size.width - 8, size.height), 9, 1.5, _light == 1 ? SGRDeckAmber : SGRDeckWhite, NSTextAlignmentCenter);
}
@end

#pragma mark - the header

@interface SGRDeckLibraryHead : SGRTermCanvas
@property (nonatomic, weak) UIView *header;
@end
@implementation SGRDeckLibraryHead {
    UIView *_plate;
    UIScrollView *_chips;
    NSMutableArray<UIView *> *_sources;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    __weak SGRDeckLibraryHead *weakSelf = self;
    _plate = SGRDeckPlateMake(@"Library", @"M10 3L14 3L14 10L21 10L21 14L14 14L14 21L10 21L10 14L3 14L3 10L10 10Z", @"Create playlist",
        ^{ SGRActivate(under(weakSelf.header, @"Components.UI.SideDrawerButton")); },
        ^{ SGRActivate(under(weakSelf.header, @"YourLibraryHeader.plus")); });
    _chips = [UIScrollView new];
    _chips.showsHorizontalScrollIndicator = NO;
    _chips.clipsToBounds = NO;
    _sources = [NSMutableArray array];
    [self addSubview:_chips];
    [self addSubview:_plate];
    return self;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self || hit == _plate ? nil : hit;
}
// Spotify's chip is chosen as a cell of its strip, as Terminal's is.
- (void)choose:(SGRDeckWordKey *)key {
    NSUInteger i = [_chips.subviews indexOfObject:key];
    UIView *source = i < _sources.count ? _sources[i] : nil;
    UICollectionView *strip = nil;
    UICollectionViewCell *cell = nil;
    for (UIView *up = source; up && !strip; up = up.superview) {
        if ([up isKindOfClass:UICollectionViewCell.class]) cell = (UICollectionViewCell *)up;
        if ([up isKindOfClass:UICollectionView.class]) strip = (UICollectionView *)up;
    }
    NSIndexPath *path = cell ? [strip indexPathForCell:cell] : nil;
    if (path && [strip.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) [strip.delegate collectionView:strip didSelectItemAtIndexPath:path];
    else if (source) SGRActivate(source);
    [self performSelector:@selector(refresh) withObject:nil afterDelay:0.6];
}
- (void)refresh {
    SGRDeckPlateFace(_plate, under(self.header, @"Components.UI.SideDrawerButton"));
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    SGForEachView(self.header, ^(UIView *view) {
        NSString *name = NSStringFromClass(view.class);
        if (([name hasSuffix:@"FilterChipView"] || [name hasSuffix:@"ClearChipView"]) && view.bounds.size.width > 1) [found addObject:view];
    });
    [found sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:self.header].x) compare:@([b convertPoint:CGPointZero toView:self.header].x)];
    }];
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
        SGRDeckWordKey *key = [SGRDeckWordKey new];
        __weak SGRDeckWordKey *weakKey = key;
        __weak SGRDeckLibraryHead *weakSelf = self;
        key.onTap = ^{ [weakSelf choose:weakKey]; };
        [_chips addSubview:key];
    }
    [_sources setArray:found];
    CGFloat x = 0;
    for (NSUInteger i = 0; i < found.count; i++) {
        SGRDeckWordKey *key = _chips.subviews[i];
        BOOL clear = [NSStringFromClass(found[i].class) hasSuffix:@"ClearChipView"];
        BOOL on = !clear && filtered && CGColorGetAlpha(found[i].subviews.firstObject.backgroundColor.CGColor) > 0.5;
        NSString *word = clear ? @"x" : SGRTermTextIn(found[i]) ?: found[i].accessibilityLabel;
        NSInteger light = clear ? -1 : on;
        BOOL changed = ![key.word ?: @"" isEqualToString:word ?: @""] || key.light != light;
        key.word = word;
        key.light = light;
        key.accessibilityLabel = clear ? @"Clear filters" : key.word;
        key.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
        CGFloat wide = clear ? 36 : MAX(84, ceil(SGRDeckWidth(key.word, 9, 1.5)) + 30);
        key.frame = CGRectMake(x, 0, wide, 34);
        if (changed) SGRDeckRedraw(key, YES);
        x += wide + 4;
    }
    _chips.contentSize = CGSizeMake(MAX(0, x - 4), 34);
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, high = self.bounds.size.height;
    _plate.frame = CGRectMake(0, high - 92, W, 44);
    _chips.frame = CGRectMake(8, high - 42, W - 16, 34);
}
- (void)drawRect:(CGRect)rect {
    SGRDeckFill(self.bounds, SGRDeckChassis);
}
@end

void SGRDeckLibraryHeader(UIView *header) {
    SGRDeckLibraryHead *head = objc_getAssociatedObject(header, &kHeadKey);
    if (!head) {
        head = [SGRDeckLibraryHead new];
        head.header = header;
        objc_setAssociatedObject(header, &kHeadKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(head, header);
    [head refresh];
    UIView *strip = under(under(header, @"Components.UI.FilterChips"), @"Layout.CollectionView");
    __weak SGRDeckLibraryHead *weakHead = head;
    if (strip) SGRObserveLayout(strip, ^(UIView *view) { dispatch_async(dispatch_get_main_queue(), ^{ [weakHead refresh]; }); });
}

#pragma mark - the rows

static BOOL adds(UIView *cell) {
    __block BOOL add = NO;
    SGForEachView(cell, ^(UIView *view) { if (!add && ([view.accessibilityIdentifier hasPrefix:@"Components.UI.Add"] || [view.accessibilityIdentifier hasPrefix:@"Components.UI.Import"])) add = YES; });
    return add;
}

// The window's sides, and the LCD's inside them.
static void sides(CGSize size) {
    CGContextSaveGState(UIGraphicsGetCurrentContext());
    UIRectClip(CGRectMake(0, 0, size.width, size.height));
    SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
    SGRDeckWindow(CGRectMake(8, -1000, size.width - 16, size.height + 2000));
    SGRDeckLCD(CGRectMake(16, -1000, size.width - 32, size.height + 2000));
    CGContextRestoreGState(UIGraphicsGetCurrentContext());
}

@interface SGRDeckLibraryRow : SGRTermCanvas
@property (nonatomic, weak) UICollectionViewCell *cell;
@property (nonatomic, strong) NSIndexPath *path;
@property (nonatomic) BOOL on;
@property (nonatomic, readonly) BOOL adds;
- (void)refresh;
@end
@implementation SGRDeckLibraryRow {
    SGRTermArt *_art;
    NSString *_name, *_detail;
    BOOL _adds, _pinned;
    __weak UIView *_source;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _art = [SGRTermArt new];
    [self addSubview:_art];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _art.frame = CGRectMake(26, 7, 40, 40);
}
- (BOOL)adds { return _adds; }
- (void)refresh {
    UICollectionViewCell *cell = self.cell;
    UICollectionView *list = listOf(cell);
    self.path = [list indexPathForCell:cell];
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
    NSString *name = texts.firstObject, *detail = texts.count > 1 ? [texts[1] stringByReplacingOccurrencesOfString:@"•" withString:@"·"] : nil;
    BOOL pinned = pin && !pin.hidden, bare = _adds || !art || SGRCoversModeNow() == SGRCoversNone;
    // Spotify lays a cell out on every frame of a scroll: the row is drawn again, and its picture looked for, only when
    // something changed (trace deckperf, 2026-12-11: 242 refreshes in six swipes)
    if (![_name ?: @"" isEqualToString:name ?: @""] || ![_detail ?: @"" isEqualToString:detail ?: @""] || _pinned != pinned || _art.hidden != bare) {
        _name = name;
        _detail = detail;
        _pinned = pinned;
        _art.hidden = bare;
        [self setNeedsDisplay];
    }
    if (!bare && (art != _source || !_art.picture)) {
        _source = art;
        [_art showPictureOf:art];
    }

    NSMutableDictionary *kinds = objc_getAssociatedObject(list, &kKindsKey);
    if (!kinds && list) objc_setAssociatedObject(list, &kKindsKey, kinds = [NSMutableDictionary dictionary], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSArray<NSString *> *parts = [said componentsSeparatedByString:@". "];
    NSString *kind = _adds ? @"" : parts.count > 1 ? parts[1].lowercaseString : @"item";
    if (self.path && ![kinds[self.path] isEqualToString:kind]) {
        kinds[self.path] = kind;
        objc_setAssociatedObject(list, &kCountKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);   // counted again
    }
}
- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    CGFloat left = 18, right = size.width - 18, H = size.height;
    sides(size);
    if (_on) SGRDeckFill(CGRectMake(left, 0, right - left, H), SGRDeckBlue);
    SGRDeckFill(CGRectMake(left, H - 2, right - left, 2), SGRDeckChassis);
    if (_adds) {
        SGRDeckWrite([@"+ " stringByAppendingString:_name ?: @""], CGRectMake(left + 8, 0, right - left - 16, H - 2), 11, 1.5, _on ? SGRDeckWhite : SGRDeckFaint, NSTextAlignmentLeft);
        return;
    }
    CGFloat x = _art.hidden ? left + 8 : 76;
    SGRDeckWrite(_name, CGRectMake(x, 8, right - x - 8, 18), 11, 1.5, _on ? SGRDeckWhite : SGRDeckLime, NSTextAlignmentLeft);
    NSString *detail = _pinned && _detail ? [_detail stringByAppendingString:@" · pinned"] : _detail;
    SGRDeckWrite(detail, CGRectMake(x, 28, right - x - 8, 16), 9, 1.5, _on ? SGRDeckWhite : SGRDeckFaint, NSTextAlignmentLeft);
}
@end

void SGRDeckLibraryCell(UICollectionViewCell *cell) {
    SGRDeckLibraryRow *row = objc_getAssociatedObject(cell, &kRowKey);
    if (!row) {
        row = [SGRDeckLibraryRow new];
        row.cell = cell;
        objc_setAssociatedObject(cell, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(row, cell);
    cell.clipsToBounds = YES;
    [row refresh];
    __weak SGRDeckLibraryRow *weakRow = row;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakRow refresh]; });   // Spotify fills the cell in after this pass
}

void SGRDeckLibraryPressed(UICollectionViewCell *cell, BOOL pressed) {
    SGRDeckLibraryRow *row = objc_getAssociatedObject(cell, &kRowKey);
    if (!row || row.on == pressed) return;
    row.on = pressed;
    SGRDeckRedraw(row, !pressed);
}

#pragma mark - the list's top and foot

// The display (what plays, what the library holds) and the editor window's top, over the sort row: "by recents" sorts.
@interface SGRDeckLibraryTop : SGRTermCanvas <SGPlayerStateObserver>
@property (nonatomic, weak) UIView *row;
@property (nonatomic, copy) NSString *by, *count;
@end
@implementation SGRDeckLibraryTop {
    UIView *_meter;
    NSString *_song, *_artist;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _meter = SGComponentsMeter(SGRDeckColor(SGRDeckLime), 14);
    _meter.userInteractionEnabled = NO;
    [self addSubview:_meter];
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];
    SGAddPlayerStateObserver(self);
    return self;
}
- (void)tapped:(UITapGestureRecognizer *)tap {
    CGPoint at = [tap locationInView:self];
    if (at.y > kTop - 28 && at.x > self.bounds.size.width / 2) [self accessibilityActivate];
}
- (BOOL)accessibilityActivate {
    SGRActivate(under(self.row, @"YourLibraryContent.sort"));
    return YES;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self playerStateDidChange:SGPlayerState()];
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *artist = nil, *song = SGRDeckSong(&artist);
    if ([_song ?: @"" isEqualToString:song ?: @""] && [_artist ?: @"" isEqualToString:artist ?: @""]) return;
    _song = song;
    _artist = artist;
    [self setNeedsDisplay];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _meter.frame = CGRectMake(self.bounds.size.width - 16 - 10 - 112, 46, 112, 40);
}
- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    CGFloat W = size.width, text = W - 32 - 20 - 126;
    SGRDeckFill(self.bounds, SGRDeckChassis);
    SGRDeckWindow(CGRectMake(8, 8, W - 16, 98));
    SGRDeckLCD(CGRectMake(16, 16, W - 32, 82));
    SGRDeckWrite(self.count, CGRectMake(26, 22, W - 52, 14), 9, 1.5, SGRDeckAmber, NSTextAlignmentLeft);
    SGRDeckWrite(_song.length ? _song : @"Ready", CGRectMake(26, 44, text, 24), 16, 1, SGRDeckLime, NSTextAlignmentLeft);
    SGRDeckWrite(_artist, CGRectMake(26, 70, text, 16), 9, 1.5, SGRDeckFaint, NSTextAlignmentLeft);

    CGContextSaveGState(UIGraphicsGetCurrentContext());
    UIRectClip(self.bounds);
    SGRDeckWindow(CGRectMake(8, 116, W - 16, 1000));
    SGRDeckLCD(CGRectMake(16, 148, W - 32, 1000));
    CGContextRestoreGState(UIGraphicsGetCurrentContext());
    SGRDeckCaption(CGRectMake(8, 120, W - 16, 24), @"Playlist editor");
    SGRDeckFill(CGRectMake(18, 150, W - 36, 22), SGRDeckChassis);
    SGRDeckWrite(@"Name", CGRectMake(76, 150, 120, 22), 9, 1.5, SGRDeckGrey, NSTextAlignmentLeft);
    SGRDeckWrite(self.by, CGRectMake(W / 2, 150, W / 2 - 28, 22), 9, 1.5, SGRDeckGrey, NSTextAlignmentRight);
}
@end

// The foot: the LCD's bottom and the editor's keys.
@interface SGRDeckLibraryFoot : SGRTermCanvas
@property (nonatomic, weak) UIView *page;
@end
@implementation SGRDeckLibraryFoot {
    NSArray<SGRDeckWordKey *> *_keys;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    NSMutableArray *keys = [NSMutableArray array];
    __weak SGRDeckLibraryFoot *weakSelf = self;
    NSArray *made = @[@[@"Add", kAdd, @"Create playlist", @"YourLibraryHeader.plus"], @[@"Sort", kSort, @"Sort", @"YourLibraryContent.sort"],
                      @[@"Find", kFind, @"Search your library", @"YourLibraryHeader.search"]];
    for (NSArray *k in made) {
        SGRDeckWordKey *key = [SGRDeckWordKey new];
        key.word = k[0];
        key.glyph = k[1];
        key.accessibilityLabel = k[2];
        NSString *identifier = k[3];
        key.onTap = ^{ SGRActivate(under(weakSelf.page, identifier)); };
        [self addSubview:key];
        [keys addObject:key];
    }
    _keys = keys;
    return self;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, wide = floor((W - 32 - 8) / _keys.count);
    for (NSUInteger i = 0; i < _keys.count; i++) _keys[i].frame = CGRectMake(16 + i * (wide + 4), 10, wide, 44);
}
- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    SGRDeckFill(self.bounds, SGRDeckChassis);
    CGContextSaveGState(UIGraphicsGetCurrentContext());
    UIRectClip(self.bounds);
    SGRDeckWindow(CGRectMake(8, -1000, size.width - 16, 1000 + 62));
    SGRDeckLCD(CGRectMake(16, -1000, size.width - 32, 1002));
    CGContextRestoreGState(UIGraphicsGetCurrentContext());
}
@end

void SGRDeckLibraryList(UICollectionView *list) {
    SGRRegridRows(list, kRow, kTop, 0, kFoot + 12);

    NSMutableDictionary<NSIndexPath *, NSNumber *> *heights = [objc_getAssociatedObject(list, &kHeightsKey) mutableCopy] ?: [NSMutableDictionary dictionary];
    for (UICollectionViewCell *cell in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!path) continue;
        SGRDeckLibraryRow *row = objc_getAssociatedObject(cell, &kRowKey);
        if (row && ![row.path isEqual:path]) [row refresh];
        heights[path] = (row ? row.adds : adds(cell)) ? @(kAddRow) : nil;
    }
    objc_setAssociatedObject(list, &kHeightsKey, heights, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRRegridRowHeights(list, heights);
    CGFloat end = SGRRegridEnd(list, NULL);
    NSString *count = objc_getAssociatedObject(list, &kCountKey);
    if (!count) {
        count = SGRLibraryCount(list, objc_getAssociatedObject(list, &kKindsKey));
        objc_setAssociatedObject(list, &kCountKey, count, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    // the sort row, looked for again only once it has left the list
    UIView *sort = objc_getAssociatedObject(list, &kSortKey);
    if (sort.superview != list) {
        sort = nil;
        for (UIView *sub in list.subviews) if ([NSStringFromClass(sub.class) containsString:@"SupplementaryElementContainer"] && under(sub, @"YourLibraryContent.sort")) sort = sub;
        objc_setAssociatedObject(list, &kSortKey, sort, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *sub in sort ? @[sort] : @[]) {
        SGRDeckLibraryTop *head = objc_getAssociatedObject(sub, &kTopKey);
        if (!head) {
            head = [SGRDeckLibraryTop new];
            head.row = sub;
            objc_setAssociatedObject(sub, &kTopKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        // on the list, not in the sort row: the row is shorter than the display, and a touch outside a view's bounds
        // never reaches what hangs out of it (the strip's "by recents" did nothing, seen 2026-12-11)
        if (head.superview != list) [list addSubview:head];
        head.layer.zPosition = 1;
        CGRect frame = CGRectMake(0, sub.frame.origin.y, list.bounds.size.width, kTop);
        if (!CGRectEqualToRect(head.frame, frame)) head.frame = frame;
        NSString *by = SGRTermTextIn(under(sub, @"YourLibraryContent.sort")), *hint = by ? [@"by " stringByAppendingString:by] : nil;
        if ((hint && ![head.by isEqualToString:hint]) || ![head.count ?: @"" isEqualToString:count ?: @""]) {
            head.by = hint ?: head.by;
            head.count = count;
            head.accessibilityLabel = head.by ? [@"Sorted " stringByAppendingString:head.by] : @"Sort";
            [head setNeedsDisplay];
        }
    }

    SGRDeckLibraryFoot *foot = objc_getAssociatedObject(list, &kFootKey);
    if (!foot) {
        foot = [SGRDeckLibraryFoot new];
        objc_setAssociatedObject(list, &kFootKey, foot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!foot.page) foot.page = pageOf(list);
    foot.hidden = end <= 0;
    if (foot.hidden) return;
    if (foot.superview != list) [list addSubview:foot];
    CGRect frame = CGRectMake(0, end, list.bounds.size.width, kFoot);
    if (!CGRectEqualToRect(foot.frame, frame)) foot.frame = frame;
}
