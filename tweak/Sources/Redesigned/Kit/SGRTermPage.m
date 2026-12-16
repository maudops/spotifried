#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "SGRCovers.h"
#import "SGRRestyle.h"
#import "SGRTermPage.h"
#import "SGRTokens.h"
#import "SGRDeck.h"
#import "SGRDeckDraw.h"

// Amp '97 draws these pages too, as its playlist editor (docs/concepts/amp/pages.html, album and playlist): the top plate
// with the page's kind in amber between gold grooves, the songs numbered LCD rows in a steel window under the editor's caption.
static BOOL amp(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGRDeckTheme() && !SGRTermTheme(); });
    return on;
}

BOOL SGRPageDrawn(void) {
    return SGRTermTheme() || amp();
}

// The words of a plate: amber, spaced wide, between two gold grooves either side.
static void ampTitle(CGRect rect, NSString *title) {
    CGFloat size = 15, kern = 6, wide = MIN(SGRDeckWidth(title, size, kern), rect.size.width - 60);
    CGFloat x = round(CGRectGetMidX(rect) - wide / 2), middle = round(CGRectGetMidY(rect));
    SGRDeckWrite(title, CGRectMake(x, rect.origin.y, wide + kern, rect.size.height), size, kern, SGRDeckAmber, NSTextAlignmentLeft);
    CGFloat run = MIN(60, x - 12 - (rect.origin.x + 10));
    if (run < 4) return;
    for (int side = 0; side < 2; side++) {
        CGFloat from = side ? x + wide + 12 : x - 12 - run;
        SGRDeckFill(CGRectMake(from, middle - 4, run, 2), SGRDeckGold);
        SGRDeckFill(CGRectMake(from, middle + 2, run, 2), SGRDeckGold);
    }
}

#pragma mark - the bar

@interface SGRTermPageBar : SGRTermCanvas
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) SGRTermKey *find;
@property (nonatomic, weak) UIView *source;
@end

@implementation SGRTermPageBar
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = YES;
    self.accessibilityElementsHidden = NO;
    _find = [SGRTermKey new];
    _find.glyph = SGRTermFind;
    _find.accessibilityLabel = @"Find in this page";
    __weak SGRTermPageBar *weakSelf = self;
    _find.onTap = ^{ SGRActivate(weakSelf.source); };
    [self addSubview:_find];
    return self;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    return !_find.hidden && CGRectContainsPoint(CGRectInset(_find.frame, -6, -6), point) ? _find : nil;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _find.frame = CGRectMake(self.bounds.size.width - 48, self.bounds.size.height - 42, 36, 36);
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    if (amp()) {
        SGRDeckFill(self.bounds, SGRDeckChassis);
        CGRect plate = CGRectMake(58, H - 44, W - 116, 42);
        SGRDeckFill(plate, SGRDeckPanel);
        SGRDeckBevel(plate, YES);
        ampTitle(CGRectInset(plate, 4, 2), _title);
        return;
    }
    SGRTermFill(self.bounds, SGRTermPaper);
    CGRect box = CGRectMake(56, H - 42, W - 112, 36);
    SGRTermBox(box);
    SGRTermWrite(SGRTermPath(_title), CGRectInset(box, 10, 0), 13, YES, SGRTermBright, NSTextAlignmentCenter);
}
@end

static UIView *barButtonOf(UIView *page) {
    UINavigationController *navigation = nil;
    for (UIResponder *r = page; r && !navigation; r = r.nextResponder) if ([r isKindOfClass:UIViewController.class]) navigation = ((UIViewController *)r).navigationController;
    __block UIView *button = nil;
    if (navigation) SGForEachView(navigation.navigationBar, ^(UIView *view) {
        if (!button && [NSStringFromClass(view.class) containsString:@"CircularBarButtonContentView"]) button = view;
    });
    for (UIView *up = button; up && up != navigation.navigationBar; up = up.superview) {
        if ([NSStringFromClass(up.class) containsString:@"GlassInteractionView"]) return up.superview.superview ?: up;   // which draws the round (SGRBackKey.x)
        if ([NSStringFromClass(up.class) isEqualToString:@"_UINavigationBarPlatterView"]) {
            // an iPad's bar (the Mac): its own round. Its glass still draws a dark circle at 0.02 and holds the button,
            // so it stays: Amp's key goes over it, in the bar (below)
            return up;
        }
    }
    return button;
}

void SGRTermPageTop(UIView *page, NSString *title, UIView *more, UIView *find) {
    static char kBarKey;
    if (!page.window) return;
    SGRTermPageBar *bar = objc_getAssociatedObject(page, &kBarKey);
    if (!bar) {
        bar = [SGRTermPageBar new];
        bar.layer.zPosition = 10000;   // under the page's ⋯, at 10001
        objc_setAssociatedObject(page, &kBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // UIKit's own title, which fades in on scrolling, would be drawn over this one
        for (UIResponder *r = page; r; r = r.nextResponder)
            if ([r isKindOfClass:UIViewController.class] && [((UIViewController *)r).parentViewController isKindOfClass:UINavigationController.class]) {
                ((UIViewController *)r).navigationItem.titleView = [UIView new];
                break;
            }
    }
    if (bar.superview != page) [page addSubview:bar];
    CGRect frame = [page convertRect:CGRectMake(0, 0, page.window.bounds.size.width, page.window.safeAreaInsets.top + 45) fromView:nil];
    if (!CGRectEqualToRect(bar.frame, frame)) bar.frame = frame;
    if (title.length && ![bar.title isEqualToString:title]) {
        bar.title = title;
        [bar setNeedsDisplay];
    }
    // Some albums have Spotify's own ⋯ in iOS's bar, over ours: it keeps the touch and its round of glass goes.
    UIView *round = more ? nil : barButtonOf(page);
    if (round && !amp() && round.alpha > 0.03) round.alpha = 0.02;
    bar.source = round ? nil : find;
    bar.find.glyph = round ? SGRTermMore : SGRTermFind;
    bar.find.accessibilityElementsHidden = round != nil;
    bar.find.hidden = more || (!find && !round) || amp();
    // Amp '97 has no drawn ⋯ of its own, so Spotify's, faded, left no ⋯ on an album at all (Mac, 0.102.58): there the
    // round stays and the theme's plain key, as SGRBackKey.x's back key, is laid on top inside it, covering its glass
    // (which on the Mac drew a dark circle even at 0.02) and going with it; it takes no touch, so the button still does
    static char kAmpMoreKey;
    UIView *ampMore = objc_getAssociatedObject(bar, &kAmpMoreKey);
    if (amp() && round && !ampMore) {
        ampMore = [UIView new];
        ampMore.accessibilityIdentifier = @"SGR.Key";
        ampMore.userInteractionEnabled = NO;
        ampMore.accessibilityElementsHidden = YES;
        UIImageView *dots = [[UIImageView alloc] initWithImage:[[UIImage systemImageNamed:@"ellipsis"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold]]
            imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
        dots.contentMode = UIViewContentModeCenter;
        dots.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        dots.tintColor = SGRPrimary();
        [ampMore addSubview:dots];
        objc_setAssociatedObject(bar, &kAmpMoreKey, ampMore, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    ampMore.hidden = !(amp() && round);
    if (!ampMore.hidden) {
        if (round.alpha < 1) round.alpha = 1;
        if (ampMore.superview != round) [round addSubview:ampMore];
        else if (round.subviews.lastObject != ampMore) [round bringSubviewToFront:ampMore];
        CGRect frame = CGRectMake(floor(CGRectGetMidX(round.bounds) - 21.5), floor(CGRectGetMidY(round.bounds) - 21.5), 44, 44);   // as big as the back key
        if (!CGRectEqualToRect(ampMore.frame, frame)) ampMore.frame = frame;
        ((UIView *)ampMore.subviews.firstObject).frame = ampMore.bounds;
    }
}

BOOL SGRTermShrink(UIView *header, NSArray<UIView *> *parts, CGFloat spare) {
    static char kRoundsKey, kFromKey;
    NSInteger rounds = [objc_getAssociatedObject(header, &kRoundsKey) integerValue];
    CGFloat now = header.bounds.size.height;
    // Not before the last round has landed, and at most four: the title and the date come in after the first.
    if (spare < 1 || !header.window || rounds >= 4) return rounds > 0;
    if (rounds && fabs(now - [objc_getAssociatedObject(header, &kFromKey) doubleValue]) < 1) return YES;
    NSMutableArray<NSLayoutConstraint *> *heights = [NSMutableArray array];
    for (UIView *part in parts) for (NSLayoutConstraint *height in part.constraints) {
        if (height.firstAttribute != NSLayoutAttributeHeight || height.firstItem != part || height.secondItem || height.relation != NSLayoutRelationEqual
            || height.constant <= spare + 1 || [NSStringFromClass(height.class) containsString:@"ContentSize"]) continue;
        [heights addObject:height];
    }
    if (!heights.count) {
        static NSUInteger traced;
        if (traced++ < 6) for (UIView *part in parts)
            SGTrace(@"amphead", @"shrink: %.0f spare, no height on %@ %@: %@", spare, NSStringFromClass(part.class), NSStringFromCGRect(part.frame),
                    [[part.constraints valueForKey:@"description"] componentsJoinedByString:@" | "]);
        return rounds > 0;
    }
    objc_setAssociatedObject(header, &kRoundsKey, @(rounds + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(header, &kFromKey, @(now), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Between two passes: set in every pass, against an artist's header that sets its own, it never ended (the phone, 2026-12-11).
    dispatch_async(dispatch_get_main_queue(), ^{
        for (NSLayoutConstraint *height in heights) height.constant -= spare;
        SGLog(@"terminal: %.0f taken off the %.0f of %@, %lu heights", spare, now, NSStringFromClass(header.class), (unsigned long)heights.count);
    });
    return rounds > 0;
}

#pragma mark - the table

static char kFirstKey, kAddKey, kTrackKey, kAddViewKey;

CGFloat SGRTermTableTop(void) {
    if (amp()) return 34;
    return 44 + SGRTermEdge();
}

// The pane's two sides through a cell, and its top with the table's head, or its foot.
// Amp's: the steel window's two sides, 8 in from the edges, and the LCD inside them.
// The last song's cell holds the window's foot under the LCD. 14 and 4 cut the artist's line in a 54 tall song row
// (seen once the album's last song was found, 0.102.56); 9 and 2 leave it whole.
static const CGFloat kAmpFootLCD = 9, kAmpFootWindow = 2;
static void ampSides(CGSize size, CGFloat from, CGFloat to, BOOL last) {
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    UIRectClip(CGRectMake(0, from, size.width, to - from));
    SGRDeckFill(CGRectMake(0, from, size.width, to - from), SGRDeckChassis);
    CGRect window = CGRectMake(8, from - 60, size.width - 16, to - from + 60 + (last ? -kAmpFootWindow : 60));
    SGRDeckFill(window, SGRDeckPanel);
    SGRDeckBevel(window, NO);
    CGRect lcd = CGRectMake(16, from - 60, size.width - 32, to - from + 60 + (last ? -kAmpFootLCD : 60));
    SGRDeckLCD(lcd);
    CGContextRestoreGState(context);
}

void SGRTermSides(CGSize size, CGFloat from, CGFloat to) {
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    UIRectClip(CGRectMake(0, from, size.width, to - from));
    SGRTermBox(CGRectMake(12, from - 40, size.width - 24, to - from + 80));
    CGContextRestoreGState(context);
}
void SGRTermFoot(CGSize size) {
    CGRect foot = CGRectMake(0, size.height - 12, size.width, 12);
    SGRTermFill(foot, SGRTermPaper);
    CGContextSaveGState(UIGraphicsGetCurrentContext());
    UIRectClip(foot);
    SGRTermBox(CGRectMake(12, size.height - 80, size.width - 24, 79));
    CGContextRestoreGState(UIGraphicsGetCurrentContext());
}
static void ampTableTop(CGSize size, NSString *hint) {
    CGFloat H = SGRTermTableTop();
    SGRDeckFill(CGRectMake(0, 0, size.width, H), SGRDeckChassis);
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    UIRectClip(CGRectMake(0, 0, size.width, H));
    CGRect window = CGRectMake(8, 4, size.width - 16, 200);
    SGRDeckFill(window, SGRDeckPanel);
    SGRDeckBevel(window, NO);
    CGContextRestoreGState(context);
    SGRDeckCaption(CGRectMake(8, 6, size.width - 16 - (hint ? 70 : 0), 26), @"playlist editor");
    if (hint) SGRDeckWrite(hint, CGRectMake(size.width - 86, 6, 70, 26), 9, 1.5, SGRDeckAmber, NSTextAlignmentRight);
}

static void tableTop(CGSize size, NSString *hint, BOOL covers, BOOL album) {
    if (amp()) {
        ampTableTop(size, hint);
        return;
    }
    CGContextRef context = UIGraphicsGetCurrentContext();
    CGContextSaveGState(context);
    UIRectClip(CGRectMake(0, 0, size.width, SGRTermTableTop()));
    SGRTermPane(CGRectMake(12, 10, size.width - 24, 200), @"2", album ? @"ls -l" : @"tracks", hint);
    CGContextRestoreGState(context);
    CGFloat edge = SGRTermEdge(), left = 16 + edge;
    CGRect head = CGRectMake(left, 22 + edge, size.width - 2 * left, 20);
    SGRTermFill(head, SGRTermBright);
    SGRTermWrite(@"#", CGRectMake(left + 8, head.origin.y, 20, 20), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
    SGRTermWrite(album ? @"title" : @"title / artist", CGRectMake(left + (covers ? 88 : 38), head.origin.y, 200, 20), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
}

// The list's first song: Spotify puts a row of pills or buttons before it, and asks for the cells from the top.
static NSIndexPath *firstOf(UICollectionView *list, NSIndexPath *path) {
    NSIndexPath *first = objc_getAssociatedObject(list, &kFirstKey);
    if (path && (!first || first.section != path.section || path.item < first.item)) {
        first = path;
        objc_setAssociatedObject(list, &kFirstKey, first, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return first;
}

CGFloat SGRTermTrackHeightAt(UICollectionView *list, NSIndexPath *path) {
    BOOL top = path && [firstOf(list, path) isEqual:path] && !objc_getAssociatedObject(list, &kAddKey);
    return SGRTermTrackHeight + (top ? SGRTermTableTop() : 0);
}

@interface SGRTermTrackView : SGRTermCanvas
@property (nonatomic, weak) UIView *row;
@property (nonatomic) NSInteger number;
@property (nonatomic) BOOL top, last;
- (void)refresh;
@end

static NSHashTable<SGRTermTrackView *> *sg_tracks;

NSString *SGRTermTextIn(UIView *view) {
    if (view.hidden || view.alpha < 0.01) return nil;
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).text.length ? ((UILabel *)view).text : nil;
    for (UIView *sub in view.subviews) {
        NSString *found = SGRTermTextIn(sub);
        if (found) return found;
    }
    return nil;
}
// By identifier or by a part of the class's name: the playlist's rows have the one, the album's and artist's the other.
static UIView *partOf(UIView *view, NSString *identifier, NSString *name) {
    if ([view.accessibilityIdentifier isEqualToString:identifier] || [NSStringFromClass(view.class) containsString:name]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = partOf(sub, identifier, name);
        if (found) return found;
    }
    return nil;
}
static BOOL shown(UIView *view, UIView *root) {
    if (!view || view.bounds.size.width < 1) return NO;
    for (UIView *up = view; up && up != root; up = up.superview) if (up.hidden || up.alpha < 0.01) return NO;
    return YES;
}

void SGRTermRowParts(UIView *row, NSString **title, NSString **artist, NSString **rank, BOOL *on, UIView **cover) {
    *title = SGRTermTextIn(partOf(row, @"TrackRowElement.Title", @"RetrievalRowElementUI9TitleView"));
    *artist = SGRTermTextIn(partOf(row, @"Track.Row.Content.Subtitle", @"RetrievalRowElementUI12SubtitleView"));
    UIView *label = partOf(row, @"RetrievalRowElementUI.Subtitle.Label", @"\n");
    if (label) *artist = SGRTermTextIn(label);
    *cover = partOf(row, @"TrackRowElement.Media", @"MediaKitO16EncoreFoundation6Encore9ImageView");
    *rank = SGRTermTextIn(partOf(row, @"\n", @"RetrievalRowElementUI11LeadingView"));
    *on = shown(partOf(row, @"Components.UI.PlayIndicator", @"\n"), row);
}

@implementation SGRTermTrackView {
    SGRTermArt *_art;
    NSString *_title, *_artist, *_rank;
    BOOL _on, _saved, _pictured;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _art = [SGRTermArt new];
    [self addSubview:_art];
    return self;
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) [self refresh];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (amp()) _art.frame = CGRectMake(22, (_top ? SGRTermTableTop() : 0) + 6, 40, 40);
    else _art.frame = CGRectMake(16 + SGRTermEdge() + 34, (_top ? SGRTermTableTop() : 0) + 5, 43, 43);
}

// Amp's row: the cover, "001." and the title in lime, the artist under it, the playing one on the blue bar with ▶.
- (void)drawAmp {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, y = _top ? SGRTermTableTop() : 0;
    ampSides(self.bounds.size, y, H, _last);
    if (_top) tableTop(self.bounds.size, nil, _pictured, NO);
    CGFloat left = 16, right = W - 16, bottom = H - (_last ? kAmpFootLCD : 0);
    CGRect line = CGRectMake(left, y, right - left, bottom - y);
    if (_on) SGRDeckFill(CGRectInset(line, 2, 1), SGRDeckBlue);
    if (!_last) SGRDeckFill(CGRectMake(left, bottom - 2, right - left, 2), SGRDeckChassis);
    CGFloat x = left + (_pictured ? 54 : 10), end = right - 34;
    NSString *number = [NSString stringWithFormat:@"%@%03ld.", _on ? @"▶ " : @"", (long)(_rank.integerValue > 0 ? _rank.integerValue : self.number)];
    CGFloat taken = SGRDeckWrite(number, CGRectMake(x, y + 8, end - x, 18), 11, 1.5, _on ? SGRDeckWhite : SGRDeckLime, NSTextAlignmentLeft);
    SGRDeckWrite(_title, CGRectMake(x + taken + 8, y + 8, end - x - taken - 8, 18), 11, 1.5, _on ? SGRDeckWhite : SGRDeckLime, NSTextAlignmentLeft);
    SGRDeckWrite(_artist, CGRectMake(x, y + 28, end - x, 16), 9, 1.5, _on ? SGRDeckWhite : SGRDeckFaint, NSTextAlignmentLeft);
    if (_saved) SGRDeckWrite(@"✓", CGRectMake(end - 14, y, 14, bottom - y), 11, 0, _on ? SGRDeckWhite : SGRDeckAmber, NSTextAlignmentLeft);
    SGRDeckWrite(@"···", CGRectMake(right - 30, y, 24, bottom - y), 11, 0, _on ? SGRDeckWhite : SGRDeckGrey, NSTextAlignmentCenter);
}
- (void)refresh {
    UIView *row = self.row;
    if (!row) return;
    NSString *title, *artist, *rank;
    UIView *cover;
    SGRTermRowParts(row, &title, &artist, &rank, &_on, &cover);
    _pictured = cover.bounds.size.width > 30 && SGRCoversModeNow() != SGRCoversNone;
    _art.hidden = !_pictured;
    if (_pictured) [_art showPictureOf:cover];
    _rank = rank;
    _on = _on || [self.superview.accessibilityIdentifier hasSuffix:@".Active"];
    _saved = shown(partOf(row, @"TrackRowElement.Trailing.SecondaryAction", @"\n"), row);
    if (title) {
        _title = title;
        _artist = artist;
    }
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    if (amp()) {
        [self drawAmp];
        return;
    }
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, edge = SGRTermEdge(), y = _top ? SGRTermTableTop() : 0, left = 16 + edge, right = W - left;
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermSides(self.bounds.size, y, H + (_last ? 0 : 60));
    if (_last) {
        SGRTermFoot(self.bounds.size);
    }
    // An album's rows carry Spotify's track number: one line each, "01  intro", as the concept's ls -l.
    BOOL album = _rank.length > 0 && !_pictured;
    if (_top) tableTop(self.bounds.size, nil, _pictured, album);
    SGRTermInk quiet = _on ? SGRTermOnTop : SGRTermDim;
    if (_on) SGRTermFill(CGRectMake(left, y, right - left, 53), SGRTermHot);
    else if (!_last) SGRTermDots(left, y + 53, right - left);
    if (_on) SGRTermGlyph(SGRTermPlay, CGRectMake(left + 8, y, 12, 53), 12, SGRTermOnTop);
    else SGRTermWrite(album ? [NSString stringWithFormat:@"%02ld", (long)_rank.integerValue] : _rank ?: [NSString stringWithFormat:@"%ld", (long)self.number], CGRectMake(left + 8, y, 32, 53), 13, NO, quiet, NSTextAlignmentLeft);
    CGFloat x = left + (_pictured ? 88 : 38), wide = right - 46 - (_saved ? 16 : 0) - x;
    if (album) {
        SGRTermWrite(_title, CGRectMake(x, y, wide, 53), 13, _on, _on ? SGRTermOnTop : SGRTermBright, NSTextAlignmentLeft);
        if (_saved) SGRTermWrite(@"✓", CGRectMake(right - 58, y, 14, 53), 13, NO, _on ? SGRTermOnTop : SGRTermHot, NSTextAlignmentLeft);
        SGRTermGlyph(SGRTermMore, CGRectMake(right - 38, y, 16, 53), 14, quiet);
        return;
    }
    SGRTermWrite(_title, CGRectMake(x, y + 9, wide, 16), 13, YES, _on ? SGRTermOnTop : SGRTermBright, NSTextAlignmentLeft);
    SGRTermWrite(_artist, CGRectMake(x, y + 28, wide, 16), 12, NO, quiet, NSTextAlignmentLeft);
    if (_saved) SGRTermWrite(@"✓", CGRectMake(right - 58, y, 14, 53), 13, NO, _on ? SGRTermOnTop : SGRTermHot, NSTextAlignmentLeft);
    SGRTermGlyph(SGRTermMore, CGRectMake(right - 38, y, 16, 53), 14, quiet);
}
@end

// Another song: Spotify moves a row's playing mark a moment after the player's state, and lays no cell out for it.
@interface SGRTermTrackWatcher : NSObject <SGPlayerStateObserver>
@end
@implementation SGRTermTrackWatcher
- (void)playerStateDidChange:(SPTPlayerState *)state {
    for (NSNumber *wait in @[@0.2, @1.2]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        for (SGRTermTrackView *track in sg_tracks.allObjects) if (track.window) [track refresh];
    });
}
@end

void SGRTermOver(UIView *view, UIView *cell) {
    if (view.superview != cell) [cell addSubview:view];
    else if (cell.subviews.lastObject != view) [cell bringSubviewToFront:view];
    if (!CGRectEqualToRect(view.frame, cell.bounds)) view.frame = cell.bounds;
}

// The a to z strip's plate of glass, made some time after the page.
static void bareStrip(UIView *list) {
    for (UIView *up = list.superview; up; up = up.superview) for (UIView *strip in up.subviews) {
        if (![NSStringFromClass(strip.class) isEqualToString:@"SGAlphaIndexBar"]) continue;
        UIView *plate = strip.subviews.firstObject;
        if ([plate isKindOfClass:UIVisualEffectView.class] && !plate.hidden) plate.hidden = YES;
        return;
    }
}

// The list's last song: no song in the items after it, skipping the empty ones. An album is one section with the
// page's foot (length, copyright) and shelves after the songs, so "the section's last item" never held there and the
// editor went without its foot (trace termfoot, 0.102.56: a single was item 0 of 8). A cell on screen tells by its
// drawing; one not made yet by its height, which is ours for a song (SGRTermTrackHeightAt).
static BOOL lastSong(UICollectionView *list, NSIndexPath *path) {
    NSInteger count = [list numberOfItemsInSection:path.section];
    for (NSInteger i = path.item + 1; i < count; i++) {
        NSIndexPath *next = [NSIndexPath indexPathForItem:i inSection:path.section];
        CGFloat height = [list layoutAttributesForItemAtIndexPath:next].size.height;
        if (height < 1) continue;
        UICollectionViewCell *cell = [list cellForItemAtIndexPath:next];
        if (cell) {
            SGRTermTrackView *track = objc_getAssociatedObject(cell, &kTrackKey);
            return !(track.superview && track.row);
        }
        return fabs(height - SGRTermTrackHeightAt(list, next)) >= 1;
    }
    return YES;
}

void SGRTermTrack(UICollectionViewCell *cell, UIView *row, UICollectionView *list) {
    NSIndexPath *path = [list indexPathForCell:cell];
    SGRTermTrackView *track = objc_getAssociatedObject(cell, &kTrackKey);
    if (!row || !path) {
        [track removeFromSuperview];   // the cell is another kind's now
        return;
    }
    if (!track) {
        static SGRTermTrackWatcher *watcher;
        if (!watcher) {
            watcher = [SGRTermTrackWatcher new];
            SGAddPlayerStateObserver(watcher);
            sg_tracks = [NSHashTable weakObjectsHashTable];
        }
        track = [SGRTermTrackView new];
        objc_setAssociatedObject(cell, &kTrackKey, track, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [sg_tracks addObject:track];
    }
    track.row = row;
    bareStrip(list);
    track.number = path.item - firstOf(list, path).item + 1;
    track.top = SGRTermTrackHeightAt(list, path) > SGRTermTrackHeight;
    track.last = lastSong(list, path);
    SGRTermOver(track, cell);
    [track setNeedsLayout];
    [track refresh];
    // the touch on the ⋯ follows the row down past the pane's top
    CGAffineTransform down = track.top ? CGAffineTransformMakeTranslation(0, SGRTermTableTop() / 2) : CGAffineTransformIdentity;
    if (!CGAffineTransformEqualToTransform(row.transform, down)) row.transform = down;
    // Pushed down, the row hangs out of its cell by as much. The next cell's drawing covers that, but a list of one
    // song has none: a single showed a black bar across the bottom of Amp '97's playlist editor (0.102.55, Mac).
    if (track.top && row.superview && !row.superview.clipsToBounds) row.superview.clipsToBounds = YES;
}

static char kPillsViewKey;

void SGRTermAddCell(UICollectionViewCell *cell, UICollectionView *list) {
    objc_setAssociatedObject(list, &kAddKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    SGRTermCanvas *head = objc_getAssociatedObject(cell, &kAddViewKey);
    if (!head) {
        head = [SGRTermCanvas new];
        head.draw = ^(CGSize size) {
            if (!amp()) SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
            tableTop(size, amp() ? @"+ add" : @"+ add songs", SGRCoversModeNow() != SGRCoversNone, NO);
        };
        objc_setAssociatedObject(cell, &kAddViewKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(head, cell);
    UIView *pills = objc_getAssociatedObject(cell, &kPillsViewKey);   // a cell reused from a playlist with pills
    pills.hidden = YES;
    head.hidden = NO;
}

// The cell Spotify keeps for its pinned curation row (Add, Edit, Sort): the pane goes on behind the pills, Amp's in
// steel, Terminal's in paper, and the table's head comes with the first song under them.
void SGRTermPillsCell(UICollectionViewCell *cell) {
    SGRTermCanvas *back = objc_getAssociatedObject(cell, &kPillsViewKey);
    if (!back) {
        back = [SGRTermCanvas new];
        back.draw = ^(CGSize size) {
            if (!amp()) {
                SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
                return;
            }
            SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
        };
        objc_setAssociatedObject(cell, &kPillsViewKey, back, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(back, cell);
    back.hidden = NO;
    UIView *head = objc_getAssociatedObject(cell, &kAddViewKey);   // a cell reused from Liked Songs
    head.hidden = YES;
}

#pragma mark - the pills

void SGRTermPill(UIView *pill) {
    static char kPillKey;
    SGRTermCanvas *flag = objc_getAssociatedObject(pill, &kPillKey);
    if (!flag) {
        flag = [SGRTermCanvas new];
        flag.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;   // the pill gets its size later
        __weak UIView *weakPill = pill;
        flag.draw = ^(CGSize size) {
            SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
            BOOL on = (weakPill.accessibilityTraits & UIAccessibilityTraitSelected) != 0;
            CGFloat dashes = SGRTermWidth(@"--", 12, NO);
            SGRTermWrite(@"--", CGRectMake(0, 0, dashes + 1, size.height), 12, NO, on ? SGRTermHot : SGRTermFaint, NSTextAlignmentLeft);
            SGRTermWrite(weakPill.accessibilityLabel, CGRectMake(dashes, 0, size.width - dashes, size.height), 12, on, on ? SGRTermHot : SGRTermBright, NSTextAlignmentLeft);
        };
        objc_setAssociatedObject(pill, &kPillKey, flag, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    for (UIView *sub in pill.subviews) if (sub != flag && sub.alpha > 0) sub.alpha = 0;
    if (flag.superview != pill) [pill addSubview:flag];
    else if (pill.subviews.lastObject != flag) [pill bringSubviewToFront:flag];
    CGRect frame = CGRectMake(-4, 0, pill.bounds.size.width + 8, pill.bounds.size.height);   // from the panes' edge, through the gap of 8
    if (!CGRectEqualToRect(flag.frame, frame)) flag.frame = frame;
    [flag setNeedsDisplay];
}
