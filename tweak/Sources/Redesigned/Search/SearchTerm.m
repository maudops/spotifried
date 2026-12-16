// Search of the Terminal theme, to docs/concepts/terminal/rebuild.html (390x844): drawn over Spotify's toolbar, category
// cards and section headings, which keep the touches and the data. Tree of 2026-12-11 (9.1.90).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRTermPage.h"
#import "Settings/SGPage.h"
#import "Search.h"

static const CGFloat kRow = 40, kHeading = 32, kPaneTop = 5, kFoot = 22;   // the pane's top in the list, under the prompt

static char kHeadKey, kTopKey, kFootKey, kRowKey, kHeadingKey;

static UIView *under(UIView *view, NSString *identifier) {
    if ([view.accessibilityIdentifier isEqualToString:identifier]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = under(sub, identifier);
        if (found) return found;
    }
    return nil;
}

#pragma mark - the bar and the prompt

@interface SGRTermSearchHead : SGRTermCanvas
@property (nonatomic, weak) UIView *toolbar;
@property (nonatomic, readonly) SGRTermTop *top;
@end
@implementation SGRTermSearchHead {
    UIView *_cursor;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    __weak SGRTermSearchHead *weakSelf = self;
    _top = [SGRTermTop new];
    _top.left.accessibilityLabel = @"Your profile and settings";
    _top.left.onTap = ^{ SGRActivate(under(weakSelf.toolbar, @"Components.UI.SideDrawerButton")); };
    _top.right.glyph = SGRTermSettings;
    _top.right.accessibilityLabel = @"Mod settings";
    __weak SGRTermKey *key = _top.right;
    _top.right.onTap = ^{ SGOpenModSettings(key); };
    [_top setTitle:SGRTermPath(@"search") before:nil cursor:NO];
    _cursor = SGRTermCursor();
    [self addSubview:_top];
    [self addSubview:_cursor];
    return self;
}
// All but the two keys is Spotify's: the search field lies under the prompt.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat high = self.bounds.size.height, edge = SGRTermEdge();
    _top.frame = CGRectMake(0, high - 121, self.bounds.size.width, 36);
    _cursor.frame = CGRectMake(12 + edge + 34, high - 71 + 21, 10, 19);
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, y = self.bounds.size.height - 71, left = 12 + SGRTermEdge();
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermPane(CGRectMake(12, y, W - 24, 62), @"1", @"find", @"songs, artists, podcasts");
    SGRTermWrite(@">", CGRectMake(left + 14, y, 16, 62), 17, YES, SGRTermHot, NSTextAlignmentLeft);
    SGRTermWrite(@"what do you want to listen to?", CGRectMake(left + 53, y, W - 2 * left - 60, 62), 15, NO, SGRTermDim, NSTextAlignmentLeft);
}
@end

#pragma mark - the list

// A category: its name, hot and inverse under a finger.
@interface SGRTermSearchRow : SGRTermCanvas
@property (nonatomic, copy) NSString *name;
@property (nonatomic) BOOL on;
@end
@implementation SGRTermSearchRow
- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    CGFloat left = 12 + SGRTermEdge() + 4, right = size.width - left;
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermSides(size, 0, size.height);
    if (_on) {
        SGRTermFill(CGRectMake(left, 0, right - left, size.height), SGRTermBright);
        SGRTermWrite(@"▌", CGRectMake(left + 8, 0, 14, size.height), 13, NO, SGRTermOnTop, NSTextAlignmentLeft);
    }
    SGRTermWrite(_name, CGRectMake(left + 26, 0, right - left - 54, size.height), 15, NO, _on ? SGRTermOnTop : SGRTermBright, NSTextAlignmentLeft);
    SGRTermWrite(@">", CGRectMake(right - 26, 0, 16, size.height), 13, NO, _on ? SGRTermOnTop : SGRTermDim, NSTextAlignmentRight);
}
@end

void SGRTermSearchCell(UICollectionViewCell *cell) {
    SGRTermSearchRow *row = objc_getAssociatedObject(cell, &kRowKey);
    UIView *card = under(cell.contentView, @"Components.UI.CategoryCardBrowse");
    if (!card) {
        [row removeFromSuperview];
        return;
    }
    if (!row) {
        row = [SGRTermSearchRow new];
        objc_setAssociatedObject(cell, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(row, cell);
    NSString *name = SGRTermTextIn(card);
    if (name && ![row.name isEqualToString:name]) {
        row.name = name;
        [row setNeedsDisplay];
    }
}

void SGRTermSearchPressed(UIView *box, BOOL pressed) {
    UIView *cell = box;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    SGRTermSearchRow *row = cell ? objc_getAssociatedObject(cell, &kRowKey) : nil;
    if (!row || row.on == pressed) return;
    row.on = pressed;
    [row setNeedsDisplay];
}

static void heading(NSString *name, CGFloat y, CGFloat width) {
    SGRTermWrite(name, CGRectMake(24 + SGRTermEdge(), y + 8, width - 48, 18), 13, YES, SGRTermHot, NSTextAlignmentLeft);
}

// The pane's top with the first heading, which Spotify has none of. "see all" is the first one Spotify shows in the list.
@interface SGRTermSearchTop : SGRTermCanvas
@property (nonatomic, weak) UIView *list;
@end
@implementation SGRTermSearchTop
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = @"See all genres";
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];
    return self;
}
- (void)tapped:(UITapGestureRecognizer *)tap {
    if ([tap locationInView:self].x > self.bounds.size.width - 110) [self accessibilityActivate];
}
- (BOOL)accessibilityActivate {
    UIView *best = nil;
    for (UIView *sub in self.list.subviews) {
        UIView *button = sub.hidden || sub.alpha < 0.01 ? nil : under(sub, @"Components.UI.NavigationButtonHome");
        if (button && !button.hidden && button.bounds.size.width > 1 && (!best || CGRectGetMinY(sub.frame) < [best convertPoint:CGPointZero toView:self.list].y)) best = button;
    }
    if (best) SGRActivate(best);
    return best != nil;
}
- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    SGRTermFill(self.bounds, SGRTermPaper);
    CGContextSaveGState(UIGraphicsGetCurrentContext());
    UIRectClip(self.bounds);
    SGRTermPane(CGRectMake(12, kPaneTop, size.width - 24, size.height + 40), @"2", @"browse", @"see all");
    CGContextRestoreGState(UIGraphicsGetCurrentContext());
    heading(@"browse all", size.height - kHeading, size.width);
}
@end

static void layList(UICollectionView *list) {
    CGFloat W = list.bounds.size.width, top = kPaneTop + SGRTermEdge() + 8 + kHeading;
    SGRRegridRows(list, kRow, top, kHeading, kFoot + 12);

    SGRTermSearchTop *head = objc_getAssociatedObject(list, &kTopKey);
    SGRTermCanvas *foot = objc_getAssociatedObject(list, &kFootKey);
    if (!head) {
        head = [SGRTermSearchTop new];
        head.list = list;
        objc_setAssociatedObject(list, &kTopKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        foot = [SGRTermCanvas new];
        foot.draw = ^(CGSize size) {
            SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
            SGRTermSides(size, 0, size.height);
            SGRTermFoot(size);
        };
        objc_setAssociatedObject(list, &kFootKey, foot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat end = SGRRegridEnd(list, NULL);
    head.hidden = foot.hidden = end <= 0;
    if (head.superview != list) [list addSubview:head];
    if (foot.superview != list) [list addSubview:foot];
    CGRect over = CGRectMake(0, 0, W, top), below = CGRectMake(0, end, W, kFoot);
    if (!CGRectEqualToRect(head.frame, over)) head.frame = over;
    if (!CGRectEqualToRect(foot.frame, below)) foot.frame = below;

    for (UIView *sub in list.subviews) {
        // a heading is a cell too, by its class, and the dropped shelves hold one (SearchSections.x)
        if (![NSStringFromClass(sub.class) containsString:@"SupplementaryItemView"]) {
            if ([sub isKindOfClass:UICollectionViewCell.class]) SGRTermSearchCell((UICollectionViewCell *)sub);
            continue;
        }
        SGRTermCanvas *words = objc_getAssociatedObject(sub, &kHeadingKey);
        if (!words) {
            words = [SGRTermCanvas new];
            __weak UIView *weakSub = sub;
            words.draw = ^(CGSize size) {
                SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
                SGRTermSides(size, 0, size.height);
                heading(objc_getAssociatedObject(weakSub, &kHeadKey), 0, size.width);
            };
            objc_setAssociatedObject(sub, &kHeadingKey, words, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        SGRTermOver(words, sub);
        __block NSString *name = nil;
        SGForEachView(sub, ^(UIView *view) {
            if (!name && [view isKindOfClass:UIControl.class] && view.accessibilityLabel.length) name = view.accessibilityLabel;
        });
        if (!name || [objc_getAssociatedObject(sub, &kHeadKey) isEqualToString:name]) continue;
        objc_setAssociatedObject(sub, &kHeadKey, name, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [words setNeedsDisplay];
    }
}

void SGRTermSearch(UIView *row, UICollectionView *list) {
    // the toolbar holds the row with the name and the field under it (124 high, under the clock)
    UIView *toolbar = row;
    while (toolbar.superview && toolbar.bounds.size.height < 100) toolbar = toolbar.superview;
    while (toolbar.superview && toolbar.superview.bounds.size.height < 200) toolbar = toolbar.superview;
    SGRTermSearchHead *head = objc_getAssociatedObject(toolbar, &kHeadKey);
    if (!head) {
        head = [SGRTermSearchHead new];
        head.toolbar = toolbar;
        objc_setAssociatedObject(toolbar, &kHeadKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"redesign search: Terminal's bar on %@ %@", NSStringFromClass(toolbar.class), NSStringFromCGRect(toolbar.frame));
    }
    if (head.superview != toolbar) [toolbar addSubview:head];
    else if (toolbar.subviews.lastObject != head) [toolbar bringSubviewToFront:head];
    CGFloat above = toolbar.frame.origin.y > 0 ? toolbar.frame.origin.y : 0;
    CGRect frame = CGRectMake(0, -above, toolbar.bounds.size.width, toolbar.bounds.size.height + above);
    if (!CGRectEqualToRect(head.frame, frame)) head.frame = frame;
    // the toolbar goes up with the page: its bar is gone before it is under the clock, the prompt stays
    CGFloat at = [head convertPoint:CGPointMake(0, head.bounds.size.height - 121) toView:nil].y;
    head.top.alpha = !head.window || at > head.window.safeAreaInsets.top - 4 ? 1 : 0;
    UIView *face = under(toolbar, @"Components.UI.SideDrawerButton");
    head.top.left.hidden = !face;
    if (face) [head.top.left showPictureOf:face];

    if (!list) return;
    layList(list);
}

// The list is under KVO and cannot be watched for its layout, so its cells and headings say when they have been laid out.
void SGRTermSearchSoon(UIView *part) {
    static BOOL queued;
    UIView *list = part.superview;
    if (queued || ![list.accessibilityIdentifier isEqualToString:SGRSearchListIdentifier]) return;
    queued = YES;
    __weak UICollectionView *weakList = (UICollectionView *)list;
    dispatch_async(dispatch_get_main_queue(), ^{
        queued = NO;
        if (weakList) layList(weakList);
    });
}
