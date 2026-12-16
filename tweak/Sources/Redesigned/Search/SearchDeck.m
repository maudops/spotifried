// Search of the Amp '97 theme, to docs/concepts/amp/search-library.html (390x844, approved 2026-12-11): the deck's tuner.
// A title plate between the profile and a settings key, a "find" window with the field as an LCD, the first categories as
// numbered preset keys in a window, the rest as an LCD list under their headings. Drawn over Spotify's toolbar, cards
// and headings, which keep the touches and the data, as Terminal's is (SearchTerm.m). Tree of 2026-12-11 (9.1.90).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRTermPage.h"
#import "Settings/SGPage.h"
#import "Search.h"

// The list: the presets window's top and caption, its keys, then from its foot to the genres window's caption.
static const CGFloat kRow = 32, kHeading = 30, kKeysTop = 40, kKey = 70, kGap = 6, kAfter = 24, kFoot = 22;
static const NSInteger kMostKeys = 6;

static NSString *const kGear = @"M10 1L14 1L14 4L16 4L16 3L19 3L19 5L21 5L21 8L20 8L20 10L23 10L23 14L20 14L20 16L21 16L21 19L19 19L19 21L16 21L16 20L14 20L14 23L10 23L10 20L8 20L8 21L5 21L5 19L3 19L3 16L4 16L4 14L1 14L1 10L4 10L4 8L3 8L3 5L5 5L5 3L8 3L8 4L10 4ZM9 9L9 15L15 15L15 9Z";

static char kHeadKey, kTopKey, kFootKey, kRowKey, kHeadingKey, kNameKey;

static UIView *under(UIView *view, NSString *identifier) {
    if ([view.accessibilityIdentifier isEqualToString:identifier]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = under(sub, identifier);
        if (found) return found;
    }
    return nil;
}

// The window's two sides through a canvas, and the LCD's inside it: the parts above and below are other canvases.
static void sides(CGSize size, BOOL screen) {
    CGContextSaveGState(UIGraphicsGetCurrentContext());
    UIRectClip(CGRectMake(0, 0, size.width, size.height));
    SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
    SGRDeckWindow(CGRectMake(8, -1000, size.width - 16, size.height + 2000));
    if (screen) SGRDeckLCD(CGRectMake(16, -1000, size.width - 32, size.height + 2000));
    CGContextRestoreGState(UIGraphicsGetCurrentContext());
}

#pragma mark - the plate and the field

@interface SGRDeckSearchHead : SGRTermCanvas
@property (nonatomic, weak) UIView *toolbar;
@property (nonatomic, readonly) SGRDeckPlate *plate;
@end
@implementation SGRDeckSearchHead {
    UIView *_cursor;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    __weak SGRDeckSearchHead *weakSelf = self;
    _plate = (SGRDeckPlate *)SGRDeckPlateMake(@"Search", kGear, @"Mod settings",
        ^{ SGRActivate(under(weakSelf.toolbar, @"Components.UI.SideDrawerButton")); },
        ^{ SGOpenModSettings(weakSelf.plate.right); });
    _cursor = [UIView new];
    _cursor.userInteractionEnabled = NO;
    _cursor.backgroundColor = SGRDeckColor(SGRDeckLime);
    if (!SGRReduceMotion()) {
        CAKeyframeAnimation *blink = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        blink.values = @[@1, @0];
        blink.keyTimes = @[@0, @0.5];
        blink.calculationMode = kCAAnimationDiscrete;
        blink.duration = 1;
        blink.repeatCount = HUGE_VALF;
        blink.removedOnCompletion = NO;
        [_cursor.layer addAnimation:blink forKey:@"blink"];
    }
    [self addSubview:_plate];
    [self addSubview:_cursor];
    return self;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    // an animation does not outlive the window
    if (self.window && ![_cursor.layer animationForKey:@"blink"] && !SGRReduceMotion()) {
        CAKeyframeAnimation *blink = [CAKeyframeAnimation animationWithKeyPath:@"opacity"];
        blink.values = @[@1, @0];
        blink.keyTimes = @[@0, @0.5];
        blink.calculationMode = kCAAnimationDiscrete;
        blink.duration = 1;
        blink.repeatCount = HUGE_VALF;
        [_cursor.layer addAnimation:blink forKey:@"blink"];
    }
}
// All but the plate's keys is Spotify's: the search field lies under the LCD.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self || hit == _plate ? nil : hit;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat high = self.bounds.size.height;
    _plate.frame = CGRectMake(0, high - 112, self.bounds.size.width, 40);
    _cursor.frame = CGRectMake(28, high - 66 + 24 + 21, 8, 10);
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, y = self.bounds.size.height - 66;
    SGRDeckFill(self.bounds, SGRDeckChassis);
    SGRDeckWindow(CGRectMake(8, y, W - 16, 64));
    SGRDeckCaption(CGRectMake(8, y + 3, W - 16, 20), @"Find");
    CGRect field = CGRectMake(16, y + 24, W - 32 - 54, 36);
    SGRDeckLCD(field);
    SGRDeckWrite(@">", CGRectMake(28, y + 26, 12, 18), 11, 1.5, SGRDeckFaint, NSTextAlignmentLeft);
    SGRDeckWrite(@"What do you want to hear?", CGRectMake(44, y + 26, field.size.width - 36, 18), 11, 1.5, SGRDeckWhite, NSTextAlignmentLeft);
    CGRect go = CGRectMake(W - 16 - 48, y + 24, 48, 36);
    SGRDeckKeyFace(go, NO);
    SGRDeckLight(CGPointMake(go.origin.x + 5, go.origin.y + 5), NO);
    SGRDeckWrite(@"Go", CGRectOffset(go, 3, 0), 11, 1.5, SGRDeckWhite, NSTextAlignmentCenter);
}
@end

#pragma mark - the presets and the list

// A category: a numbered preset key, or a row of the LCD list. Lit while a finger is on it.
@interface SGRDeckSearchRow : SGRTermCanvas
@property (nonatomic, copy) NSString *name;
@property (nonatomic) NSInteger number;
@property (nonatomic) BOOL key, on;
@end
@implementation SGRDeckSearchRow
- (void)drawRect:(CGRect)rect {
    CGSize size = self.bounds.size;
    if (_key) {
        SGRDeckKeyFace(self.bounds, _on);
        SGRDeckLight(CGPointMake(6, 6), _on);
        NSString *number = [NSString stringWithFormat:@"%ld", (long)_number];
        SGRDeckWrite(number, CGRectMake(0, 10, size.width, 26), 22, 0, _on ? SGRDeckAmber : SGRDeckGrey, NSTextAlignmentCenter);
        SGRDeckWrite(_name, CGRectMake(4, 40, size.width - 8, 16), 9, 1, SGRDeckWhite, NSTextAlignmentCenter);
        return;
    }
    sides(size, YES);
    CGFloat left = 18, right = size.width - 18;
    if (_on) SGRDeckFill(CGRectMake(left, 0, right - left, size.height), SGRDeckBlue);
    SGRDeckFill(CGRectMake(left, size.height - 2, right - left, 2), SGRDeckChassis);
    SGRDeckLight(CGPointMake(left + 10, round(size.height / 2) - 4), _on);
    NSString *number = [NSString stringWithFormat:@"%02ld.", (long)_number];
    SGRDeckWrite(number, CGRectMake(left + 26, 0, 36, size.height - 2), 11, 1.5, _on ? SGRDeckWhite : SGRDeckLime, NSTextAlignmentLeft);
    SGRDeckWrite(_name, CGRectMake(left + 64, 0, right - left - 96, size.height - 2), 11, 1.5, _on ? SGRDeckWhite : SGRDeckLime, NSTextAlignmentLeft);
    SGRDeckWrite(@">", CGRectMake(right - 24, 0, 14, size.height - 2), 11, 0, _on ? SGRDeckWhite : SGRDeckFaint, NSTextAlignmentRight);
}
@end

// The leading sections of a few cards each are the presets: Music and Made For You, a shelf of Spotify's that is dropped,
// then More for you (tree of 2026-12-11). How many sections, and how many keys that comes to.
static NSInteger keySections(UICollectionView *list, NSInteger *keys) {
    NSInteger sections = 0, n = 0;
    for (; sections < list.numberOfSections; sections++) {
        NSInteger here = [list numberOfItemsInSection:sections];
        if (here > 3 || n + here > kMostKeys + 1) break;
        n += here;
    }
    if (keys) *keys = n;
    return sections;
}

void SGRDeckSearchCell(UICollectionViewCell *cell) {
    SGRDeckSearchRow *row = objc_getAssociatedObject(cell, &kRowKey);
    UIView *card = under(cell.contentView, @"Components.UI.CategoryCardBrowse");
    if (!card) {
        [row removeFromSuperview];
        return;
    }
    if (!row) {
        row = [SGRDeckSearchRow new];
        objc_setAssociatedObject(cell, &kRowKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(row, cell);
    UIView *up = cell.superview;
    while (up && ![up isKindOfClass:UICollectionView.class]) up = up.superview;
    UICollectionView *list = (UICollectionView *)up;
    NSIndexPath *path = [list indexPathForCell:cell];
    NSString *name = SGRTermTextIn(card);
    BOOL key = path && list && path.section < keySections(list, NULL);
    // a key's number by its place, the dropped shelf having none
    CGRect at = cell.frame;
    NSInteger number = key ? lround((at.origin.y - kKeysTop) / (kKey + kGap)) * 3 + lround((at.origin.x - 16) / (at.size.width + kGap)) + 1 : path.item + 1;
    if ((name && ![row.name isEqualToString:name]) || row.key != key || row.number != number) {
        row.name = name ?: row.name;
        row.key = key;
        row.number = number;
        [row setNeedsDisplay];
    }
}

void SGRDeckSearchPressed(UIView *box, BOOL pressed) {
    UIView *cell = box;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    SGRDeckSearchRow *row = cell ? objc_getAssociatedObject(cell, &kRowKey) : nil;
    if (!row || row.on == pressed) return;
    row.on = pressed;
    SGRDeckRedraw(row, !pressed);
}

static void layList(UICollectionView *list) {
    CGFloat W = list.bounds.size.width;
    NSInteger keys = 0, sections = keySections(list, &keys);
    // ponytail: a dropped shelf among the presets is counted as a key here, so the window may be a row too tall
    NSInteger shown = 0;
    for (UICollectionViewCell *cell in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:cell];
        if (path.section < sections && cell.bounds.size.height > 1) shown++;
    }
    if (shown) keys = MIN(keys, MAX(shown, 1));
    NSInteger lines = (keys + 2) / 3;
    CGFloat keysHigh = lines ? lines * (kKey + kGap) - kGap : 0, top = keys ? kKeysTop : 8;
    SGRRegridRows(list, kRow, top, kHeading, kFoot + 12);
    SGRRegridRowTiles(list, sections, 3, kKey, kGap, 16, kAfter);

    SGRTermCanvas *head = objc_getAssociatedObject(list, &kTopKey), *foot = objc_getAssociatedObject(list, &kFootKey);
    if (!head) {
        head = [SGRTermCanvas new];
        head.draw = ^(CGSize size) {
            CGFloat end = size.height - kAfter + 8;   // the presets window's foot
            SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
            if (end > 40) {
                SGRDeckWindow(CGRectMake(8, 8, size.width - 16, end - 8));
                SGRDeckCaption(CGRectMake(8, 12, size.width - 16, 24), @"Presets");
            }
            CGContextSaveGState(UIGraphicsGetCurrentContext());
            UIRectClip(CGRectMake(0, 0, size.width, size.height));
            SGRDeckWindow(CGRectMake(8, size.height - 6, size.width - 16, 1000));
            CGContextRestoreGState(UIGraphicsGetCurrentContext());
        };
        head.layer.zPosition = -1;   // the list puts cells it makes under the views it has
        objc_setAssociatedObject(list, &kTopKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        foot = [SGRTermCanvas new];
        foot.draw = ^(CGSize size) {
            SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
            CGContextSaveGState(UIGraphicsGetCurrentContext());
            UIRectClip(CGRectMake(0, 0, size.width, size.height));
            SGRDeckWindow(CGRectMake(8, -1000, size.width - 16, 1000 + 10));
            SGRDeckLCD(CGRectMake(16, -1000, size.width - 32, 1002));
            CGContextRestoreGState(UIGraphicsGetCurrentContext());
        };
        objc_setAssociatedObject(list, &kFootKey, foot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CGFloat end = SGRRegridEnd(list, NULL);
    head.hidden = foot.hidden = end <= 0;
    if (head.superview != list) [list insertSubview:head atIndex:0];
    if (foot.superview != list) [list addSubview:foot];
    CGRect over = CGRectMake(0, 0, W, top + keysHigh + (keys ? kAfter : 6)), below = CGRectMake(0, end, W, kFoot);
    if (!CGRectEqualToRect(head.frame, over)) {
        head.frame = over;
        [head setNeedsDisplay];
    }
    if (!CGRectEqualToRect(foot.frame, below)) foot.frame = below;

    for (UIView *sub in list.subviews) {
        if (![NSStringFromClass(sub.class) containsString:@"SupplementaryItemView"]) {
            if ([sub isKindOfClass:UICollectionViewCell.class]) SGRDeckSearchCell((UICollectionViewCell *)sub);
            continue;
        }
        SGRTermCanvas *words = objc_getAssociatedObject(sub, &kHeadingKey);
        if (!words) {
            words = [SGRTermCanvas new];
            __weak UIView *weakSub = sub;
            words.draw = ^(CGSize size) {
                sides(size, NO);
                SGRDeckCaption(CGRectMake(8, 0, size.width - 16, size.height - 6), objc_getAssociatedObject(weakSub, &kNameKey));
                CGContextSaveGState(UIGraphicsGetCurrentContext());
                UIRectClip(CGRectMake(0, 0, size.width, size.height));
                SGRDeckLCD(CGRectMake(16, size.height - 4, size.width - 32, 1000));
                CGContextRestoreGState(UIGraphicsGetCurrentContext());
            };
            objc_setAssociatedObject(sub, &kHeadingKey, words, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        SGRTermOver(words, sub);
        __block NSString *name = nil;
        SGForEachView(sub, ^(UIView *view) {
            if (!name && [view isKindOfClass:UIControl.class] && view.accessibilityLabel.length) name = view.accessibilityLabel;
        });
        if (!name || [objc_getAssociatedObject(sub, &kNameKey) isEqualToString:name]) continue;
        objc_setAssociatedObject(sub, &kNameKey, name, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [words setNeedsDisplay];
    }
}

void SGRDeckSearch(UIView *row, UICollectionView *list) {
    UIView *toolbar = row;
    while (toolbar.superview && toolbar.bounds.size.height < 100) toolbar = toolbar.superview;
    while (toolbar.superview && toolbar.superview.bounds.size.height < 200) toolbar = toolbar.superview;
    SGRDeckSearchHead *head = objc_getAssociatedObject(toolbar, &kHeadKey);
    if (!head) {
        head = [SGRDeckSearchHead new];
        head.toolbar = toolbar;
        objc_setAssociatedObject(toolbar, &kHeadKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGLog(@"redesign search: Amp's plate on %@ %@", NSStringFromClass(toolbar.class), NSStringFromCGRect(toolbar.frame));
    }
    if (head.superview != toolbar) [toolbar addSubview:head];
    else if (toolbar.subviews.lastObject != head) [toolbar bringSubviewToFront:head];
    CGFloat above = toolbar.frame.origin.y > 0 ? toolbar.frame.origin.y : 0;
    CGRect frame = CGRectMake(0, -above, toolbar.bounds.size.width, toolbar.bounds.size.height + above);
    if (!CGRectEqualToRect(head.frame, frame)) head.frame = frame;
    // the toolbar goes up with the page: its plate is gone before it is under the clock, the field stays
    CGFloat at = [head convertPoint:CGPointMake(0, head.bounds.size.height - 112) toView:nil].y;
    CGFloat alpha = !head.window || at > head.window.safeAreaInsets.top - 4 ? 1 : 0;
    if (head.plate.alpha != alpha) {
        if (SGRReduceMotion() || !head.window) head.plate.alpha = alpha;
        else [UIView animateWithDuration:0.18 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                              animations:^{ head.plate.alpha = alpha; } completion:nil];
    }
    SGRDeckPlateFace(head.plate, under(toolbar, @"Components.UI.SideDrawerButton"));

    if (list) layList(list);
}

void SGRDeckSearchSoon(UIView *part) {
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
