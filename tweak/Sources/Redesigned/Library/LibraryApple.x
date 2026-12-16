// Apple Music's Library (Kit/SGRApple.h): up to five lists at the top, each opening Spotify's own page for it, then what was
// played or added last as a grid of covers under a heading. The lists stand in the list's own content, above Spotify's
// first cell (SGRRegridTop), so they scroll with it. The sort button is the heading: it keeps its touch.
//
// Spotify's filter chips say what the lists say, so they go while nothing is filtered, and the lists come up into
// their room. A list that filters this page in place instead of opening another brings the chips back, which is how the
// filter is taken off again. How a chosen chip looks was not recorded: the chips' names are compared with the ones the
// page starts with, and the "library" trace writes them down.
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Shared/Navigation/Links.h"
#import "Library.h"

static const CGFloat kRow = 50, kAfter = 14, kChips = 40;   // the chips' room, which the lists take
static char kListsKey, kSortKey, kToggleKey, kHeadingKey, kFiltersKey, kChipsWatchedKey, kScrimKey;

static BOOL sg_tapped, sg_filtered;
static NSSet<NSString *> *sg_allChips;

static UIView *childNamed(UIView *host, NSString *marker) {
    for (UIView *sub in host.subviews) if ([NSStringFromClass(sub.class) containsString:marker]) return sub;
    return nil;
}

static BOOL SGRAppleLibraryLists(void) {
    return SGRAppleTheme() && SGThemeFlag(@"libraryLists", YES);
}

#pragma mark - the lists

@interface SGRLibraryLink : UIControl
@property (nonatomic, copy) NSURL *url;
@property (nonatomic, copy) NSString *chip;   // Spotify's filter chip for the same list
@end

@implementation SGRLibraryLink {
    SGRGlyphView *_icon, *_arrow;
    UILabel *_name;
    UIView *_line;
}
- (instancetype)initWithName:(NSString *)name symbol:(NSString *)symbol {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _icon = [[SGRGlyphView alloc] initWithSymbol:symbol pointSize:20 weight:UIImageSymbolWeightRegular];
    _arrow = [[SGRGlyphView alloc] initWithSymbol:@"chevron.right" pointSize:14 weight:UIImageSymbolWeightSemibold];
    _arrow.tintColor = [UIColor colorWithWhite:1 alpha:0.3];
    _name = [UILabel new];
    _name.text = name;
    _name.font = [UIFont systemFontOfSize:20];
    _name.textColor = UIColor.whiteColor;
    _line = [UIView new];
    _line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    for (UIView *part in @[_icon, _arrow, _name, _line]) {
        part.userInteractionEnabled = NO;
        [self addSubview:part];
    }
    _icon.contentMode = _arrow.contentMode = UIViewContentModeCenter;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = name;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)tint {
    _icon.tintColor = SGRAccent();
}
- (void)open {
    sg_tapped = YES;
    BOOL opened = SGOpenSpotifyURI(self.url);
    SGTrace(@"library", @"%@ opened %d", self.url, opened);
    // Still on this page a second later: the list was filtered in place, and the chips are the way back.
    __weak UIView *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIView *list = weakSelf.superview.superview;
        if (!opened || !list.window) return;
        sg_filtered = YES;
        SGTrace(@"library", @"%@ stayed on the page: taken as a filter", ((SGRLibraryLink *)weakSelf).url);
        [list setNeedsLayout];
        [list.superview.superview setNeedsLayout];
    });
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? [UIColor colorWithWhite:1 alpha:0.08] : nil;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    _icon.frame = CGRectMake(SGRSideMargin, 0, 30, size.height);
    _name.frame = CGRectMake(SGRSideMargin + 44, 0, size.width - 110, size.height);
    _arrow.frame = CGRectMake(size.width - SGRSideMargin - 14, 0, 14, size.height);
    _line.frame = CGRectMake(SGRSideMargin + 44, size.height - 0.5, size.width - SGRSideMargin - 44, 0.5);
}
@end

static UIView *listsIn(UICollectionView *list) {
    UIView *lists = objc_getAssociatedObject(list, &kListsKey);
    if (lists) return lists;
    lists = [UIView new];
    for (NSArray<NSString *> *each in @[@[@"Playlists", @"music.note.list", @"spotify:playlists"], @[@"Artists", @"music.mic", @"spotify:collection:artists"],
                                        @[@"Albums", @"square.stack", @"spotify:collection:albums"], @[@"Podcasts", @"dot.radiowaves.left.and.right", @"spotify:collection:podcasts"],
                                        @[@"Downloaded", @"arrow.down.circle", @"spotify:collection:downloads"]]) {
        NSURL *url = SGRNavbarTabURL(each[2]);
        if (!url || SGSpotifyURIRoute(url, NULL) == SGLinkRouteNone) {   // nothing in this Spotify opens it: no dead row
            SGLog(@"redesign library: nothing opens %@, its row left out", each[2]);
            continue;
        }
        SGRLibraryLink *link = [[SGRLibraryLink alloc] initWithName:each[0] symbol:each[1]];
        link.url = url;
        link.chip = [each[0] lowercaseString];
        [lists addSubview:link];
    }
    objc_setAssociatedObject(list, &kListsKey, lists, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return lists;
}

#pragma mark - the chips

// The chips showing: a cell put by for reuse stays in the list, hidden, with its name on it.
static NSSet<NSString *> *chipNames(UIView *filters) {
    NSMutableSet<NSString *> *names = [NSMutableSet set];
    SGForEachView(filters, ^(UIView *v) {
        if (![NSStringFromClass(v.class) hasSuffix:@"FilterChipView"] || !v.accessibilityIdentifier.length) return;
        for (UIView *up = v; up && up != filters; up = up.superview) if (up.hidden) return;
        [names addObject:v.accessibilityIdentifier];
    });
    return names;
}

static void readChips(UIView *filters) {
    NSSet<NSString *> *names = chipNames(filters);
    if (!names.count) return;
    static NSSet *traced;
    if (![traced isEqualToSet:names]) {
        traced = names;
        SGTrace(@"library", @"chips %@", [names.allObjects componentsJoinedByString:@", "]);
    }
    static BOOL differed;
    if (!sg_allChips || (!sg_tapped && [sg_allChips isSubsetOfSet:names])) sg_allChips = names;   // still coming in
    if (![sg_allChips isEqualToSet:names]) {
        differed = YES;
        sg_filtered = YES;
    } else if (differed) {   // back to all of them
        differed = sg_filtered = sg_tapped = NO;
    }
}

#pragma mark - the page

static void heading(UICollectionView *list) {
    UIView *sort = SGRFindByIdentifier(list, @"YourLibraryContent.sort", &kSortKey);
    UIView *row = sort;
    while (row && row.superview != list) row = row.superview;
    if (!row) return;
    __block UILabel *theirs = nil;
    SGForEachView(sort, ^(UIView *v) { if (!theirs && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) theirs = (UILabel *)v; });
    UILabel *mine = objc_getAssociatedObject(row, &kHeadingKey);
    if (!mine) {
        mine = [UILabel new];
        mine.font = SGRFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryLarge);
        mine.textColor = UIColor.whiteColor;
        mine.userInteractionEnabled = NO;
        mine.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(row, &kHeadingKey, mine, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (theirs && ![mine.text isEqualToString:theirs.text]) mine.text = theirs.text;
    if (mine.superview != row) [row addSubview:mine];
    mine.frame = CGRectMake(SGRSideMargin, 0, MAX(0, row.bounds.size.width - 90), row.bounds.size.height);
    for (UIView *sub in sort.subviews) if (sub.alpha != 0) sub.alpha = 0;
}

// A grid of covers, the first time: after that the toggle is the owner's.
static void gridOnce(UICollectionView *list) {
    static BOOL asked;
    if (asked || !list.window || !list.visibleCells.count || SGThemeFlag(@"libraryGridShown", NO)) return;
    asked = YES;
    __weak UICollectionView *weakList = list;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UICollectionView *shown = weakList;
        UIView *toggle = shown ? SGRFindByIdentifier(shown, @"YourLibraryContent.gridToggle", &kToggleKey) : nil;
        BOOL rows = shown.visibleCells.firstObject.bounds.size.width > shown.bounds.size.width * 0.6;
        if (!toggle) {
            asked = NO;
            return;
        }
        SGSetThemeOptionOf(SGThemeNow(), @"libraryGridShown", @YES);
        if (rows) SGRActivate(toggle);
        SGLog(@"redesign library: %@", rows ? @"switched to the grid" : @"a grid already");
    });
}

// Black behind the title once the list is under it, running out at the foot.
static void scrim(UIView *header, UIScrollView *list) {
    CAGradientLayer *shade = objc_getAssociatedObject(header, &kScrimKey);
    if (!shade) {
        shade = [CAGradientLayer layer];
        shade.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)[UIColor colorWithWhite:0 alpha:0].CGColor];
        shade.locations = @[@0, @0.85, @1];
        objc_setAssociatedObject(header, &kScrimKey, shade, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (shade.superlayer != header.layer) [header.layer insertSublayer:shade atIndex:0];
    shade.frame = CGRectMake(0, 0, header.bounds.size.width, header.bounds.size.height - (sg_filtered ? 0 : kChips));
    shade.opacity = (float)MAX(0, MIN(1, (list.contentOffset.y + list.adjustedContentInset.top) / 24));
    [CATransaction commit];
}

void SGRAppleLibrary(UICollectionView *list) {
    if (!SGRAppleTheme()) return;
    UIView *page = list.superview.superview, *header = childNamed(page, @"YourLibraryHeaderView");   // the list is in a content view beside it
    if (!header) return;   // a folder's list
    heading(list);
    gridOnce(list);
    if (!SGRAppleLibraryLists()) return;
    UIView *filters = SGRFindByIdentifier(header, @"Components.UI.FilterChips", &kFiltersKey);
    if (filters) readChips(filters);
    // The chips change after the list has been laid out, and their old cells leave in an animation: read again after it.
    __block UICollectionView *chips = nil;
    SGForEachView(filters, ^(UIView *v) { if (!chips && [v isKindOfClass:UICollectionView.class]) chips = (UICollectionView *)v; });
    if (chips && !objc_getAssociatedObject(chips, &kChipsWatchedKey)) {
        objc_setAssociatedObject(chips, &kChipsWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UICollectionView *weakList = list;
        SGRObserveLayout(chips, ^(UIView *laidOut) {
            static BOOL waiting;
            if (waiting) return;
            waiting = YES;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                waiting = NO;
                [weakList setNeedsLayout];
            });
        });
    }
    scrim(header, list);
    if (filters.alpha != (sg_filtered ? 1 : 0)) {
        filters.alpha = sg_filtered ? 1 : 0;
        [page setNeedsLayout];
    }
    UIView *lists = listsIn(list);
    // Only what the library has, which Spotify's chips say: a list with nothing in it showed the playlists (the phone).
    NSInteger rows = 0;
    for (SGRLibraryLink *link in lists.subviews) {
        link.hidden = ![sg_allChips containsObject:link.chip];
        link.frame = CGRectMake(0, rows * kRow, list.bounds.size.width, kRow);
        [link tint];
        if (!link.hidden) rows++;
    }
    CGFloat height = rows * kRow;
    lists.hidden = sg_filtered;
    if (lists.superview != list) [list insertSubview:lists atIndex:0];
    lists.frame = CGRectMake(0, -kChips, list.bounds.size.width, height);
    SGRRegridTop(list, sg_filtered || !height ? 0 : height + kAfter - kChips);
}

// The chips' room is the lists' while the chips are gone, for the finger too.
%hook _TtC28YourLibrary_YourLibraryXImpl21YourLibraryHeaderView
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (SGRAppleLibraryLists() && !sg_filtered && point.y > ((UIView *)self).bounds.size.height - kChips) return NO;
    return %orig;
}
%end

// The tab opened again with nothing seen to change among the chips: the lists come back.
%hook _TtC28YourLibrary_YourLibraryXImpl15YourLibraryView
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window) return;
    if (sg_filtered && sg_allChips) {
        UIView *filters = SGRFindByIdentifier((UIView *)self, @"Components.UI.FilterChips", &kFiltersKey);
        readChips(filters);
        if ([chipNames(filters) isEqualToSet:sg_allChips]) sg_filtered = sg_tapped = NO;
    }
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRAppleTheme()) return;
    %init;
}
