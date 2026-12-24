// Pod's playlist and Liked Songs pages, to the concept's S.playlist (docs/concepts/ipod/index.html): a 64 pt band with
// the cover, the name, how many songs and Shuffle and Play keys, then the songs as 44 pt rows, the one that plays with a
// speaker. Spotify's cells keep the touches, the data and the loading; Pod's rows (PodRows.m) are laid over them.
// Spotify's header (id PL.Header, over the list, which it pushes down by its height through the content inset) goes,
// and the band takes its place. Trees: out/phone-tools/p-2liked.tree, p-3bois.tree (2026-12-11, 9.1.90).
// Also the Library's list inset (its rows and categories are Library/LibraryPod.m) and iOS's navigation bar, which a
// click-wheel player has no use for: MENU goes back and the title bar says where you are.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRTermPage.h"
#import "Redesigned/Playlist/Playlist.h"
#import "Redesigned/Home/Home.h"
#import "Pod.h"
#import "PodRows.h"

static const CGFloat kBand = 64, kTrack = 44;
static char kBandKey, kSkinKey;

static UIView *byIdentifier(UIView *root, NSString *identifier) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = byIdentifier(sub, identifier);
        if (found) return found;
    }
    return nil;
}

static UILabel *labelIn(UIView *root, NSString *identifier) {
    UIView *found = byIdentifier(root, identifier);
    return [found isKindOfClass:UILabel.class] ? (UILabel *)found : nil;
}

// The concept's units are the screen's points on a 390 pt phone, where the screen is 348 wide.
static CGFloat unit(UIView *view) {
    CGFloat w = view.window.bounds.size.width ?: view.bounds.size.width;
    return w > 0 ? w / 348 : 1;
}

static BOOL isTrack(UIView *cell) {
    return [cell.accessibilityIdentifier hasPrefix:@"Playlist.ItemCell"];   // ".Active" on the one that plays
}

static UIView *headerOf(UIView *list) {
    for (UIView *sibling in list.superview.subviews) if ([sibling.accessibilityIdentifier isEqualToString:@"PL.Header"]) return sibling;
    for (UIView *sub in list.subviews) if ([sub.accessibilityIdentifier isEqualToString:@"PL.Header"]) return sub;   // in the list itself (out/phone-tools/k2.tree:937)
    return nil;
}

static UICollectionView *listOf(UIView *cell) {
    UIView *up = cell.superview;
    while (up && ![up isKindOfClass:UICollectionView.class]) up = up.superview;
    return (UICollectionView *)up;
}

#pragma mark - the band

// Shuffle and Play: the concept's keys, a white one and a blue one, 28 pt high with 5 pt corners.
@interface SGRPodKey : SGRPodRow
@property (nonatomic) BOOL blue;
@end
@implementation SGRPodKey
- (void)drawIn:(CGRect)b highlighted:(BOOL)hi {
    CGFloat k = unit(self);
    UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(b, 0.5, 0.5) cornerRadius:5 * k];
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    [shape addClip];
    BOOL blue = _blue || hi;
    if (blue) SGRPodGradient(b, SGRPodHighlight(YES), SGRPodHighlight(NO));
    else SGRPodGradient(b, SGRPodHex(0xFFFFFF, 1), SGRPodHex(0xE1E4E7, 1));
    CGContextRestoreGState(c);
    [(hi ? SGRPodHex(0x0B3D91, 1) : blue ? SGRPodHighlight(NO) : SGRPodHex(0xA7ADB3, 1)) setStroke];
    shape.lineWidth = hi ? 2.5 * k : 1;   // the highlight shows on Play, which is blue already
    [shape stroke];
    UIFont *font = SGRPodFont(12 * k, YES);
    SGRPodWrite(self.title, CGRectMake(b.origin.x, b.origin.y + (b.size.height - font.lineHeight) / 2, b.size.width, font.lineHeight), font,
                blue ? SGRPodHex(0xFFFFFF, 1) : SGRPodHex(0x222222, 1), NSTextAlignmentCenter);
}
@end

@interface SGRPodBand : UIView
@property (nonatomic, weak) UICollectionView *list;
@property (nonatomic, copy) NSString *name, *count;
@property (nonatomic, strong) UIImage *art;
@property (nonatomic) BOOL liked;
@property (nonatomic) CFTimeInterval readAt;
- (void)refresh;
@end
@implementation SGRPodBand {
    SGRPodKey *_shuffle, *_play;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = YES;
    self.contentMode = UIViewContentModeRedraw;
    self.layer.zPosition = 20000;   // over the page's pinned ⋯ and back key
    __weak SGRPodBand *weakSelf = self;
    _shuffle = [SGRPodKey new];
    _shuffle.title = @"Shuffle";
    _shuffle.onTap = ^{ [weakSelf press:@"Components.UI.ShuffleButton"]; };
    _play = [SGRPodKey new];
    _play.title = @"Play";
    _play.blue = YES;
    _play.onTap = ^{ [weakSelf press:@"header-play-button"]; };
    [self addSubview:_shuffle];
    [self addSubview:_play];
    return self;
}
// Spotify's own key, unseen in its header (or the page's), does what it does.
- (void)press:(NSString *)identifier {
    UICollectionView *list = self.list;
    UIView *key = byIdentifier(headerOf(list), identifier) ?: byIdentifier(SGRPlaylistPageOf(list), identifier);
    SGTrace(@"podpages", @"band: %@ %@", identifier, key ? NSStringFromClass(key.class) : @"not found");
    if (key) SGRActivate(key);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat k = unit(self), W = self.bounds.size.width, h = 28 * k, y = 16 * k;
    CGFloat play = ceil([@"Play" sizeWithAttributes:@{NSFontAttributeName: SGRPodFont(12 * k, YES)}].width) + 24 * k;
    CGFloat shuffle = ceil([@"Shuffle" sizeWithAttributes:@{NSFontAttributeName: SGRPodFont(12 * k, YES)}].width) + 24 * k;
    _play.frame = CGRectMake(W - 10 * k - play, y, play, h);
    _shuffle.frame = CGRectMake(CGRectGetMinX(_play.frame) - 6 * k - shuffle, y, shuffle, h);
}
// What Spotify's header says, read at most twice a second: the list lays out every frame it scrolls.
- (void)refresh {
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _readAt < 0.5) return;
    _readAt = now;
    UIView *header = headerOf(self.list);
    __block UILabel *name = nil;
    SGForEachView(header, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || !((UILabel *)v).text.length) return;
        if (!name || ((UILabel *)v).font.pointSize > name.font.pointSize) name = (UILabel *)v;
    });
    NSString *count = [labelIn(header, @"Components.Header.UI.Metadata-internal").text stringByReplacingOccurrencesOfString:@"•" withString:@"·"];
    UIImage *art = SGRPodPictureIn(header, 100);
    BOOL liked = !art && [name.text.lowercaseString isEqualToString:@"liked songs"];
    if (!art && !liked && self.window) {
        // the cover comes in after the list's last layout, which until a scroll was the only read (owner 2026-12-12, k)
        __weak SGRPodBand *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf refresh]; });
    }
    if ([name.text ?: @"" isEqualToString:_name ?: @""] && [count ?: @"" isEqualToString:_count ?: @""] && art == _art && liked == _liked) return;
    _name = name.text;
    _count = count;
    _art = art;
    _liked = liked;
    SGTrace(@"podpages", @"band \"%@\", %@, cover %@%@", _name, _count, art ? NSStringFromCGSize(art.size) : @"none", liked ? @", liked" : @"");
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGFloat k = unit(self), W = self.bounds.size.width, H = self.bounds.size.height;
    SGRPodGradient(self.bounds, SGRPodHex(0xF6F6F6, 1), SGRPodHex(0xE6E8EA, 1));
    [SGRPodHex(0xD9D9D9, 1) setFill];
    UIRectFill(CGRectMake(0, H - 1, W, 1));
    SGRPodDrawCover(CGRectMake(8 * k, 6 * k, 52 * k, 52 * k), _art, _liked);
    CGFloat x = 70 * k, wide = MAX(0, CGRectGetMinX(_shuffle.frame) - 8 * k - x);
    SGRPodWrite(_name, CGRectMake(x, 9 * k, wide, 20 * k), SGRPodFont(16 * k, YES), SGRPodHex(0x000000, 1), NSTextAlignmentLeft);
    SGRPodWrite(_count, CGRectMake(x, 30 * k, wide, 15 * k), SGRPodFont(12 * k, NO), SGRPodHex(0x6B6B6B, 1), NSTextAlignmentLeft);
}
@end

static char kSongStartKey;
static CGFloat songStart(UICollectionView *list) {
    return [objc_getAssociatedObject(list, &kSongStartKey) doubleValue];
}

static SGRPodBand *bandOf(UICollectionView *list) {
    return objc_getAssociatedObject(list, &kBandKey);
}

// Where a scroll view's frame starts in `to`. Not its point (0, 0), which is its bounds' origin and moves with its offset:
// an inset worked out from that moved the offset, which changed the inset, until the stack ran out (crashes 03:19 and
// 03:26 on 2026-12-12, Liked Songs opened from the Library; the band sat 62 pt low).
static CGFloat frameTop(UIView *view, UIView *to) {
    return [view.superview convertPoint:view.frame.origin toView:to].y;
}

CGFloat SGRPodCoveredTop(UIScrollView *list) {
    SGRPodBand *band = [list isKindOfClass:UICollectionView.class] ? bandOf((UICollectionView *)list) : nil;
    if (!band.superview || band.hidden) return 0;
    return MAX(0, CGRectGetMaxY(band.frame) - frameTop(list, band.superview));
}

NSString *SGRPodPageTitle(UIView *root) {
    __block NSString *name = nil;
    SGForEachView(root, ^(UIView *v) { if (!name && [v isKindOfClass:SGRPodBand.class] && v.window) name = ((SGRPodBand *)v).name; });
    return name;
}

static void podPage(UICollectionView *list) {
    UIView *header = headerOf(list);
    if (!header || !list.window) return;
    header.alpha = 0;
    header.userInteractionEnabled = NO;
    for (UIView *sibling in list.superview.subviews) {
        NSString *name = NSStringFromClass(sibling.class);
        if ([name isEqualToString:@"SGRArtworkField"]) sibling.alpha = 0;
        // the add / edit / sort toolbar of one's own playlists, beside the list (out/phone-tools/k3.tree:1172): Spotify fades
        // it back in as the list is scrolled up, into the band's gap (owner, 2026-12-12). An empty mask keeps it unseen
        // whatever its alpha.
        if ([name containsString:@"CurationActionsToolbarElement"]) {
            if (sibling.alpha != 0) sibling.alpha = 0;
            sibling.userInteractionEnabled = NO;
            if (!sibling.layer.mask) sibling.layer.mask = [CALayer layer];
        }
    }
    list.backgroundColor = SGRPodHex(0xFFFFFF, 1);
    list.superview.backgroundColor = SGRPodHex(0xFFFFFF, 1);

    UIView *page = SGRPlaylistPageOf(list) ?: list.superview;
    SGRPodBand *band = bandOf(list);
    if (!band) {
        band = [SGRPodBand new];
        band.list = list;
        objc_setAssociatedObject(list, &kBandKey, band, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGTrace(@"podpages", @"playlist: band on %@, Spotify's inset was %.0f", page.class, list.contentInset.top);
        // Spotify opens the page 171 below its top, its own header's height (k and Liked Songs, 2026-12-12): the first
        // songs sat under the band. Once it has settled, the page starts at its first song.
        __weak UICollectionView *weakList = list;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UICollectionView *l = weakList;
            if (!l || l.isTracking || l.isDecelerating || l.contentOffset.y > 400) return;
            SGTrace(@"podpages", @"playlist: opened at %.0f, to the top", l.contentOffset.y);
            [l setContentOffset:CGPointMake(l.contentOffset.x, -l.adjustedContentInset.top) animated:NO];
        });
    }
    if (band.superview != page) [page addSubview:band];
    else if (page.subviews.lastObject != band) [page bringSubviewToFront:band];
    CGFloat k = unit(list), high = round(kBand * k), listTop = frameTop(list, page), top = MAX(0, listTop);
    CGRect frame = CGRectMake(0, top, page.bounds.size.width, high);
    high += top - listTop;   // the list starts above the page (by 8 in the tree of 0.101.0): its inset reaches the band's foot
    high -= songStart(list);   // the bar over the songs sits under the band
    if (!CGRectEqualToRect(band.frame, frame)) band.frame = frame;
    [band refresh];

    // the list starts under the band, not under Spotify's taller header
    if (fabs(list.contentInset.top - high) > 0.5) {
        UIEdgeInsets inset = list.contentInset;
        inset.top = high;
        list.contentInset = inset;
    }
    if (list.contentOffset.y < -high - 0.5 && !list.isTracking && !list.isDecelerating) list.contentOffset = CGPointMake(list.contentOffset.x, -high);
}

#pragma mark - the songs

static void skinCell(UICollectionViewCell *cell) {
    SGRPodRow *row = objc_getAssociatedObject(cell, &kSkinKey);
    if (!isTrack(cell)) {
        row.hidden = YES;
        return;
    }
    if (!row) {
        row = [SGRPodRow new];
        row.userInteractionEnabled = NO;   // the cell takes the touch: a tap plays as Spotify's does
        row.hasArt = YES;
        objc_setAssociatedObject(cell, &kSkinKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    row.hidden = NO;
    if (row.superview != cell) [cell addSubview:row];
    else if (cell.subviews.lastObject != row) [cell bringSubviewToFront:row];
    if (!CGRectEqualToRect(row.frame, cell.bounds)) row.frame = cell.bounds;
    cell.clipsToBounds = YES;

    UIView *media = byIdentifier(cell, @"TrackRowElement.Media");
    __block UIImage *art = nil;
    SGForEachView(media, ^(UIView *v) {
        if (!art && [NSStringFromClass(v.class) isEqualToString:@"UIImageView"] && ((UIImageView *)v).image && v.bounds.size.width >= 30) art = ((UIImageView *)v).image;
    });
    BOOL playing = [cell.accessibilityIdentifier hasSuffix:@".Active"];
    if (row.playing != playing) {
        row.playing = playing;
        [row setNeedsDisplay];
    }
    [row showTitle:labelIn(cell, @"Track.Row.Content.Title-internal").text detail:labelIn(cell, @"Track.Row.Content.Subtitle-internal").text art:art];
    if (!art) {
        // the cover comes in after the cell is laid out
        __weak UICollectionViewCell *weakCell = cell;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (weakCell) skinCell(weakCell); });
    }
}

#pragma mark - an album's songs

static char kAlbumRowKey;

CGFloat SGRPodAlbumTrackHeight(UIView *cell) {
    return round(36 * unit(cell));
}

void SGRPodAlbumTrack(UIView *cell, UIView *row) {
    SGRPodRow *skin = objc_getAssociatedObject(cell, &kAlbumRowKey);
    if (!row) {
        skin.hidden = YES;   // the cell is another kind's now
        return;
    }
    if (!skin) {
        skin = [SGRPodRow new];
        skin.userInteractionEnabled = NO;   // the cell keeps the touch: a tap plays as Spotify's does
        objc_setAssociatedObject(cell, &kAlbumRowKey, skin, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    skin.hidden = NO;
    if (skin.superview != cell) [cell addSubview:skin];
    else if (cell.subviews.lastObject != skin) [cell bringSubviewToFront:skin];
    if (!CGRectEqualToRect(skin.frame, cell.bounds)) skin.frame = cell.bounds;
    cell.clipsToBounds = YES;
    for (UIView *up = cell.superview; up; up = up.superview) if ([up isKindOfClass:UICollectionView.class]) {
        if (![up.backgroundColor isEqual:SGRPodHex(0xFFFFFF, 1)]) up.backgroundColor = SGRPodHex(0xFFFFFF, 1);
        break;
    }
    NSString *title, *artist, *rank;
    BOOL on = NO;
    UIView *cover;
    SGRTermRowParts(row, &title, &artist, &rank, &on, &cover);
    if (skin.playing != on || ![skin.number ?: @"" isEqualToString:rank ?: @""]) {
        skin.playing = on;
        skin.number = rank;
        [skin setNeedsDisplay];
    }
    [skin showTitle:title detail:nil art:nil];
}

static BOOL dropped(UICollectionViewCell *cell) {
    // the filter chips over the songs ("new age") and the add-songs row: not on the concept's page
    if (byIdentifier(cell, @"PlaylistCuration.AddButton")) return YES;
    // the find-in-playlist and sort bar (a Liquid Glass proxy, 52 pt: out/phone-tools/p-3bois.tree:21): Spotify's header
    // is gone, so it was a blank gap over the songs, and the wheel's bar landed on it under the band's keys
    __block BOOL bar = NO;
    SGForEachView(cell, ^(UIView *v) { if (!bar && [NSStringFromClass(v.class) containsString:@"ElevatedContentProxyView"]) bar = YES; });
    if (bar) return YES;
    return [NSStringFromClass(object_getClass(cell.contentView.subviews.firstObject ?: cell.subviews.firstObject)) containsString:@"CSNestedChipsElement"];
}

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView
- (void)layoutSubviews {
    %orig;
    podPage((UICollectionView *)self);
}
// Spotify's list hands touches to its header (PL.Header, alpha 0 under Pod, 366 tall over the songs): a finger on a song
// hit EncoreConsumerMobile_BaseKit.HeaderContentLayout and did nothing (driver inspect, 2026-12-12). Under the band the
// touch goes to the cell under it.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    UICollectionView *list = (UICollectionView *)self;
    UIView *header = bandOf(list) ? headerOf(list) : nil;
    if (!header || ![hit isDescendantOfView:header]) return hit;
    for (UICollectionViewCell *cell in list.visibleCells) {
        CGPoint at = [cell convertPoint:point fromView:list];
        if (!cell.hidden && [cell pointInside:at withEvent:event]) return [cell hitTest:at withEvent:event] ?: cell;
    }
    return list;
}
// Spotify asks for its header's height on top; the band is shorter.
- (void)setContentInset:(UIEdgeInsets)inset {
    SGRPodBand *band = bandOf((UICollectionView *)self);
    if (band) {
        inset.top = (band.superview ? CGRectGetMaxY(band.frame) - frameTop((UIView *)self, band.superview) : round(kBand * unit((UIView *)self))) - songStart((UICollectionView *)self);
        // Spotify's 171 left a blank screen under the last song; none hid the last songs behind the wheel, out of the hole's
        // reach (owner 2026-12-12, k's end: the bar sat on "679" under the hole and turning did nothing)
        inset.bottom = SGRPodHiddenBelow((UIScrollView *)self);
        // Spotify sets its 256 again from a key-value observer of the offset its own layout sets, every pass; passing
        // our unchanged inset on each time made UIKit settle the offset again, and the two went round for good: Liked
        // Songs froze Pod on the Mac (0.102.57, lldb: offset 7, Spotify's 256, ours 65, over and over; skipping this
        // setter let the app go). An inset already in place is not set again.
        if (UIEdgeInsetsEqualToEdgeInsets(inset, ((UIScrollView *)self).contentInset)) return;
    }
    %orig(inset);
}
%end

%hook _TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UICollectionView *list = listOf(cell);
    if (!list || !headerOf(list)) return;
    skinCell(cell);
    if (isTrack(cell)) {
        // where the first song starts in Spotify's layout is where the list starts under the band: what is over it (the
        // find-and-sort bar, the add / edit / sort toolbar of one's own playlists) sits under the band. On k the bar's
        // cell never gave its end (a gap of 64 over the songs on 0.102.1, owner's screenshot 2026-12-12).
        NSIndexPath *path = [list indexPathForCell:cell];
        BOOL first = path && path.item == 0;
        for (NSInteger section = 0; first && section < path.section; section++) {
            for (UICollectionViewCell *other in list.visibleCells) {
                NSIndexPath *at = [list indexPathForCell:other];
                if (at.section == section && isTrack(other)) { first = NO; break; }
            }
        }
        CGFloat start = first ? CGRectGetMinY([list.collectionViewLayout layoutAttributesForItemAtIndexPath:path].frame) : 0;
        if (start > 0.5 && start < 300 && fabs(start - songStart(list)) > 0.5) {
            objc_setAssociatedObject(list, &kSongStartKey, @(start), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGTrace(@"podpages", @"playlist: first song at %.0f (section %ld), the list starts there", start, (long)path.section);
            [list setNeedsLayout];
        }
    } else if (dropped(cell)) {
        // Spotify's layout keeps the sticky find-and-sort bar's 64 whatever height is asked: unseen, untouchable, and the
        // list's inset starts where it ends (songStart)
        if (cell.alpha != 0) cell.alpha = 0;
        cell.userInteractionEnabled = NO;
        NSIndexPath *path = [list indexPathForCell:cell];
        CGFloat end = path ? CGRectGetMaxY([list.collectionViewLayout layoutAttributesForItemAtIndexPath:path].frame) : 0;
        if (end > songStart(list) + 0.5 && end < 200) {
            objc_setAssociatedObject(list, &kSongStartKey, @(end), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGTrace(@"podpages", @"playlist: songs start at %.0f", end);
            [list setNeedsLayout];
        }
    }
}
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UICollectionViewLayoutAttributes *result = %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UICollectionView *list = listOf(cell);
    if (!list || !headerOf(list)) return result;
    CGFloat height = isTrack(cell) ? round(kTrack * unit(list)) : dropped(cell) ? 0 : -1;
    if (height < 0) return result;
    if (height == 0) cell.clipsToBounds = YES;
    result.size = CGSizeMake(result.size.width, height);
    return result;
}
%end

#pragma mark - Home

// Home to the concept's S.home: no header (the title bar says Home), a SHORTCUTS heading over the shortcuts as rows the
// width of the screen, and each shelf under its heading as a cover flow, the middle cover facing you and the others
// turned away. HomeTopPicks.x makes every shelf a sideways one with cards of 76 by 102 under Pod; Spotify's cards keep
// the touches (their insides at alpha 0.02) and Pod's covers are laid over them. Tree: out/phone-tools/phome.tree
// (2026-12-12, 9.1.90): the page list and every shelf are Home_CarouselKit.TouchCancellingCollectionView, the header a
// Home_FunkisPageImpl.HomeHeaderElement view beside the page list, the shortcuts Shortcut.Card.Home buttons in cells
// whose content is a ShortcutsCard element.
static const CGFloat kHeading = 20;
static char kHeadingKey, kFlowKey, kShelfBandKey, kWatchedKey;
static __weak UICollectionView *sg_shortcutList;

@interface SGRPodHeading : UIView
@property (nonatomic, copy) NSString *words;
@end
@implementation SGRPodHeading
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = YES;
    self.userInteractionEnabled = NO;
    self.contentMode = UIViewContentModeRedraw;
    return self;
}
- (void)setWords:(NSString *)words {
    if ([words ?: @"" isEqualToString:_words ?: @""]) return;
    _words = [words copy];
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect { SGRPodDrawHeading(self.bounds, _words); }
@end

static BOOL isPageList(UIView *list) {
    return [list.superview.accessibilityIdentifier hasPrefix:@"HomePageView-"];
}

static void podHome(UICollectionView *list) {
    if (!list.window) return;
    CGFloat k = unit(list), heading = round(kHeading * k);
    // the header is a few levels up, beside the view that holds the page (out/phone-tools/qhome.tree:920)
    UIView *up = list.superview;
    for (int depth = 0; up && depth < 6; depth++, up = up.superview) {
        for (UIView *sibling in up.subviews) {
            if (![NSStringFromClass(sibling.class) containsString:@"HomeHeaderElement"]) continue;
            if (sibling.alpha != 0) sibling.alpha = 0;
            sibling.userInteractionEnabled = NO;
            depth = 6;
        }
    }
    // the shortcuts start under the heading at the top of the screen
    CGFloat extra = list.adjustedContentInset.top - list.contentInset.top, want = heading - extra;
    if (fabs(list.contentInset.top - want) > 0.5) {
        BOOL atTop = list.contentOffset.y <= -list.adjustedContentInset.top + 1;
        UIEdgeInsets inset = list.contentInset;
        inset.top = want;
        list.contentInset = inset;
        if (atTop) list.contentOffset = CGPointMake(list.contentOffset.x, -heading);
    }
    SGRPodHeading *head = objc_getAssociatedObject(list, &kHeadingKey);
    if (!head) {
        head = [SGRPodHeading new];
        head.words = @"Shortcuts";
        objc_setAssociatedObject(list, &kHeadingKey, head, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UICollectionView *shortcuts = sg_shortcutList;
    head.hidden = !shortcuts.window || ![shortcuts isDescendantOfView:list];
    if (head.hidden) return;
    if (head.superview != list) [list addSubview:head];
    CGRect frame = CGRectMake(0, [shortcuts convertPoint:CGPointZero toView:list].y - heading, list.bounds.size.width, heading);
    if (!CGRectEqualToRect(head.frame, frame)) head.frame = frame;
}

// A shortcut as a row of the screen's width: the cell sits 16 in, so the row reaches out past it, and as far down as the
// gap to the next one, so the rows touch.
static void podShortcut(UICollectionViewCell *cell) {
    UICollectionView *inner = listOf(cell);
    if (!inner) return;
    sg_shortcutList = inner;
    UIView *card = byIdentifier(cell, @"Shortcut.Card.Home");
    SGRPodRow *row = objc_getAssociatedObject(cell, &kSkinKey);
    if (!row) {
        row = [SGRPodRow new];
        row.userInteractionEnabled = NO;   // the card takes the touch
        row.hasArt = YES;
        row.chevron = YES;
        objc_setAssociatedObject(cell, &kSkinKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (row.superview != cell) [cell addSubview:row];
    else if (cell.subviews.lastObject != row) [cell bringSubviewToFront:row];
    cell.clipsToBounds = NO;
    inner.clipsToBounds = NO;
    UIView *page = inner;
    while (page && !isPageList(page)) page = page.superview;
    CGFloat left = page ? [cell convertPoint:CGPointZero toView:page].x : 0, wide = page ? page.bounds.size.width : cell.bounds.size.width;
    CGFloat gap = 0, bottom = CGRectGetMaxY(cell.frame);
    for (UICollectionViewCell *other in inner.visibleCells) {
        CGFloat top = CGRectGetMinY(other.frame);
        if (other != cell && top >= bottom - 0.5 && (gap == 0 || top - bottom < gap)) gap = top - bottom;
    }
    if (gap <= 0 || gap > 12) gap = 0;
    CGRect frame = CGRectMake(-left, 0, wide, cell.bounds.size.height + gap);
    if (!CGRectEqualToRect(row.frame, frame)) row.frame = frame;
    __block NSString *title = nil;
    UIView *titleView = byIdentifier(card, @"Shortcut.Card.Home.Content.title");
    SGForEachView(titleView, ^(UIView *v) { if (!title && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) title = ((UILabel *)v).text; });
    UIImage *art = SGRPodPictureIn(card, 30);
    BOOL liked = !art && [title.lowercaseString isEqualToString:@"liked songs"];
    if (row.likedArt != liked) { row.likedArt = liked; [row setNeedsDisplay]; }
    [row showTitle:title detail:nil art:art];
    if (!title || !art) {
        __weak UICollectionViewCell *weakCell = cell;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (weakCell.window) podShortcut(weakCell); });
    }
}

BOOL SGRPodIsFlowCard(UIView *cell) {
    return objc_getAssociatedObject(cell, &kFlowKey) != nil && [cell.superview isKindOfClass:UIScrollView.class];
}

// The covers of a shelf, each turned by how far it stands from the middle of what the shelf shows.
static void flow(UIScrollView *strip) {
    if (!strip.window) return;
    CGFloat middle = strip.contentOffset.x + strip.bounds.size.width / 2;
    for (UIView *cell in strip.subviews) {
        if (![cell isKindOfClass:UICollectionViewCell.class]) continue;
        UIImageView *cover = objc_getAssociatedObject(cell, &kFlowKey);
        if (!cover) continue;
        CGFloat side = cell.bounds.size.width, d = side > 0 ? (cell.center.x - middle) / side : 0;
        CGFloat turn = MAX(-1, MIN(1, d * 1.6));
        CATransform3D t = CATransform3DIdentity;
        t.m34 = -1.0 / 300;
        t = CATransform3DTranslate(t, -turn * side * 0.18, 0, 0);
        t = CATransform3DRotate(t, -turn * 52 * M_PI / 180, 0, 1, 0);
        CGFloat scale = 1 + 0.16 * (1 - fabs(turn));   // the middle one 86 of 74
        t = CATransform3DScale(t, scale, scale, 1);
        cover.layer.transform = t;
        cover.layer.zPosition = 10 - fabs(d);
        cover.alpha = fabs(d) > 2.2 ? 0.9 : 1;
    }
}

static void podShelf(UICollectionView *shelf) {
    NSArray<UICollectionViewCell *> *cells = shelf.visibleCells;
    if (!cells.count || !SGRHomeShelfIsSideways(cells.firstObject)) return;
    CGFloat k = unit(shelf);
    shelf.backgroundColor = SGRPodHex(0xFFFFFF, 1);
    UIScrollView *strip = nil;
    for (UICollectionViewCell *cell in cells) {
        if ([cell.superview isKindOfClass:UIScrollView.class] && cell.superview != shelf) strip = (UIScrollView *)cell.superview;
        UIImageView *cover = objc_getAssociatedObject(cell, &kFlowKey);
        if (!cover) {
            cover = [UIImageView new];
            cover.contentMode = UIViewContentModeScaleAspectFill;
            cover.clipsToBounds = YES;
            cover.userInteractionEnabled = NO;
            cover.backgroundColor = SGRPodHex(0xE3E3E3, 1);
            objc_setAssociatedObject(cell, &kFlowKey, cover, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (cell.contentView.alpha > 0.012) cell.contentView.alpha = 0.011;   // Spotify's card keeps the touch (UIKit skips 0.01 and under)
        if (cover.superview != cell) [cell addSubview:cover];
        CGFloat side = round(74 * k);
        CGRect frame = CGRectMake(round((cell.bounds.size.width - side) / 2), round(16 * k), side, side);
        if (!CGRectEqualToRect(cover.bounds, CGRectMake(0, 0, side, side)) || !CGPointEqualToPoint(cover.center, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)))) {
            cover.bounds = CGRectMake(0, 0, side, side);
            cover.center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        }
        UIImage *art = SGRPodPictureIn(cell.contentView, 40);
        if (art && cover.image != art) cover.image = art;
        cell.clipsToBounds = NO;
    }
    if (strip) {
        strip.clipsToBounds = YES;
        strip.backgroundColor = UIColor.clearColor;
        if (!objc_getAssociatedObject(strip, &kWatchedKey)) {
            objc_setAssociatedObject(strip, &kWatchedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            SGRObserveLayout(strip, ^(UIView *view) { flow((UIScrollView *)view); });
        }
        flow(strip);
    }
    // the heading as the concept's band, the screen's width, at the foot of Spotify's
    UIView *heading = byIdentifier(shelf, @"Components.UI.SectionHeadingHome");
    SGRPodHeading *band = objc_getAssociatedObject(shelf, &kShelfBandKey);
    if (!band) {
        band = [SGRPodHeading new];
        objc_setAssociatedObject(shelf, &kShelfBandKey, band, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    band.hidden = !heading;
    if (!heading) return;
    __block NSString *words = nil;
    SGForEachView(heading, ^(UIView *v) { if (!words && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length && v.alpha > 0.01 && !v.hidden) words = ((UILabel *)v).text; });
    band.words = words;
    if (band.superview != shelf) [shelf addSubview:band];
    else if (shelf.subviews.lastObject != band) [shelf bringSubviewToFront:band];
    CGRect inShelf = [heading convertRect:heading.bounds toView:shelf];
    CGFloat high = round(kHeading * k);
    CGRect frame = CGRectMake(-[shelf convertPoint:CGPointZero toView:shelf.superview].x, CGRectGetMaxY(inShelf) - high, shelf.superview.bounds.size.width ?: shelf.bounds.size.width, high);
    shelf.clipsToBounds = NO;
    if (!CGRectEqualToRect(band.frame, frame)) band.frame = frame;
    // and over what is above it in Spotify's heading, white
    band.layer.borderWidth = 0;
    heading.alpha = 0.02;
}

#pragma mark - Search

// Search to the concept's S.search: the field as a white pill 30 pt high under the title bar, the categories as menu rows
// with the arrow. Spotify's header (the title, the profile picture, the field: SearchToolBar.Header and
// SearchHeaderFind.SearchBar in an element view over the list, out/phone-tools/psearch.tree) goes; Pod's field opens
// Spotify's search as a tap on its field does. Category cells (Components.UI.CategoryCardBrowse) keep the touch.
static const CGFloat kField = 46, kCategoryRow = 36;
static char kFieldKey, kRegridKey;

@interface SGRPodField : SGRPodRow
@end
@implementation SGRPodField
- (void)drawIn:(CGRect)b highlighted:(BOOL)hi {
    CGFloat k = unit(self);
    [SGRPodHex(0xFFFFFF, 1) setFill];
    UIRectFill(b);
    CGRect pill = CGRectMake(b.origin.x + 8 * k, b.origin.y + 8 * k, b.size.width - 16 * k, 30 * k);
    UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(pill, 0.5, 0.5) cornerRadius:15 * k];
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    [shape addClip];
    SGRPodGradient(pill, SGRPodHex(0xE9E9E9, 1), SGRPodHex(0xFFFFFF, 1));   // the inset shadow at its top
    [SGRPodHex(0xFFFFFF, 1) setFill];
    UIRectFill(CGRectMake(pill.origin.x, pill.origin.y + 3 * k, pill.size.width, pill.size.height - 3 * k));
    CGContextRestoreGState(c);
    [(hi ? SGRPodHighlight(NO) : SGRPodHex(0x9AA0A6, 1)) setStroke];
    shape.lineWidth = hi ? 2 : 1;
    [shape stroke];
    UIFont *glyph = SGRPodFont(17 * k, NO), *font = SGRPodFont(15 * k, NO);
    SGRPodWrite(@"⌕", CGRectMake(pill.origin.x + 11 * k, pill.origin.y + (pill.size.height - glyph.lineHeight) / 2, 20 * k, glyph.lineHeight), glyph, SGRPodHex(0x888888, 1), NSTextAlignmentLeft);
    SGRPodWrite(self.title, CGRectMake(pill.origin.x + 30 * k, pill.origin.y + (pill.size.height - font.lineHeight) / 2, pill.size.width - 40 * k, font.lineHeight), font, SGRPodHex(0x888888, 1), NSTextAlignmentLeft);
}
@end

static void podSearch(UICollectionView *list) {
    UIView *page = list.superview;
    if (!list.window || ![page.accessibilityIdentifier hasPrefix:@"BrowsePageViewController"]) return;
    CGFloat k = unit(list), high = round(kField * k);
    UIView *toolbar = byIdentifier(page, @"SearchToolBar.Header");
    UIView *header = toolbar;
    while (header && header.superview != page) header = header.superview;
    if (header) {
        if (header.alpha != 0) header.alpha = 0;
        header.userInteractionEnabled = NO;
        // Spotify fades its header back in when a search is cancelled (it flashed over the categories): an empty mask
        // keeps it unseen whatever its alpha
        if (!header.layer.mask) header.layer.mask = [CALayer layer];
    }
    for (UIView *sibling in page.subviews) if ([sibling.subviews.firstObject.accessibilityIdentifier isEqualToString:@"LiquidGlass.GradientView"]) sibling.alpha = 0;
    SGRPodField *field = objc_getAssociatedObject(page, &kFieldKey);
    if (!field) {
        field = [SGRPodField new];
        field.title = @"Search";
        __weak UIView *weakPage = page;
        field.onTap = ^{
            UIView *bar = byIdentifier(weakPage, @"SearchHeaderFind.SearchBar");
            SGTrace(@"podpages", @"search: field %@", bar ? @"pressed" : @"not found");
            if (bar) SGRActivate(bar);
        };
        objc_setAssociatedObject(page, &kFieldKey, field, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGTrace(@"podpages", @"search: field on, header %@, inset %.0f", header ? @"hidden" : @"not found", list.adjustedContentInset.top);
    }
    if (field.superview != page) [page addSubview:field];
    else if (page.subviews.lastObject != field) [page bringSubviewToFront:field];
    CGRect frame = CGRectMake(0, 0, page.bounds.size.width, high);
    if (!CGRectEqualToRect(field.frame, frame)) field.frame = frame;
    CGFloat extra = list.adjustedContentInset.top - list.contentInset.top, want = high - extra;
    if (fabs(list.contentInset.top - want) > 0.5) {
        BOOL atTop = list.contentOffset.y <= -list.adjustedContentInset.top + 1;
        UIEdgeInsets inset = list.contentInset;
        inset.top = want;
        list.contentInset = inset;
        if (atTop) list.contentOffset = CGPointMake(list.contentOffset.x, -high);
    }
    SGRRegridRows(list, round(kCategoryRow * k), 0, 0.01, 0);   // no headings: at 0 they stay where Spotify has them, over the rows
    // what isn't a category (the "Discover something new" carousel, out/phone-tools/qsearch.tree:47) takes no room: the
    // concept's Search is the field over rows
    NSMutableDictionary<NSIndexPath *, NSNumber *> *heights = objc_getAssociatedObject(list, &kFieldKey) ?: [NSMutableDictionary dictionary];
    objc_setAssociatedObject(list, &kFieldKey, heights, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL changed = NO;
    for (UICollectionViewCell *cell in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!path || heights[path]) continue;
        if (byIdentifier(cell, @"Components.UI.CategoryCardBrowse")) continue;
        if (![NSStringFromClass(object_getClass(cell.contentView)) containsString:@"Browse_BrowsePageImpl"]) continue;
        heights[path] = @0;
        changed = YES;
        SGTrace(@"podpages", @"search: row %ld.%ld isn't a category, no room", (long)path.section, (long)path.item);
    }
    if (changed) SGRRegridRowHeights(list, heights);
}

static void podCategory(UICollectionViewCell *cell, UIView *card) {
    UICollectionView *list = listOf(cell);
    if (list && !objc_getAssociatedObject(list, &kRegridKey)) {
        objc_setAssociatedObject(list, &kRegridKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRObserveLayout(list, ^(UIView *view) { podSearch((UICollectionView *)view); });
        podSearch(list);
    }
    SGRPodRow *row = objc_getAssociatedObject(cell, &kSkinKey);
    if (!row) {
        row = [SGRPodRow new];
        row.userInteractionEnabled = NO;
        row.chevron = YES;
        objc_setAssociatedObject(cell, &kSkinKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (row.superview != cell) [cell addSubview:row];
    else if (cell.subviews.lastObject != row) [cell bringSubviewToFront:row];
    cell.clipsToBounds = YES;
    if (!CGRectEqualToRect(row.frame, cell.bounds)) row.frame = cell.bounds;
    [row showTitle:card.accessibilityLabel detail:nil art:nil];
}

%hook _TtC16Home_CarouselKit29TouchCancellingCollectionView
- (void)layoutSubviews {
    %orig;
    UICollectionView *list = (UICollectionView *)self;
    if (isPageList(list)) podHome(list);
    else podShelf(list);
}
%end

%hook _TtC12Element_List18CollectionViewCell
- (void)layoutSubviews {
    %orig;
    UICollectionViewCell *cell = (UICollectionViewCell *)self;
    UIView *content = cell.contentView.subviews.firstObject ?: cell.subviews.firstObject;
    if ([NSStringFromClass(object_getClass(cell.contentView)) containsString:@"ShortcutsCard"] || [NSStringFromClass(object_getClass(content)) containsString:@"ShortcutsCard"]) {
        podShortcut(cell);
        return;
    }
    if (![NSStringFromClass(object_getClass(content)) containsString:@"Browse_BrowsePageImpl"] && ![NSStringFromClass(object_getClass(cell.contentView)) containsString:@"Browse_BrowsePageImpl"]) return;
    UIView *card = byIdentifier(cell, @"Components.UI.CategoryCardBrowse");
    if (card) podCategory(cell, card);
}
%end

#pragma mark - the search page

// What a press on the field opens: Spotify's search page (recent searches, then results), to the concept's S.search: a
// white pill field, a heading band, and the rows as Pod's rows. Tree: out/phone-tools/s2.tree (2026-12-12, 9.1.90): a
// Search_FeatureImpl.TouchCancellingCollectionView of Element_List cells (Components.UI.SectionHeadingSearch, then
// Components.UI.RecentItemRowSearch rows, each with an AddToButton and a ClearButton), the bar SearchBarSearch over it
// on Liquid Glass with its CancelButton.
static char kSearchSkinKey, kSearchHeadingKey, kSearchTriesKey;

static void searchBar(UIView *root) {
    UIView *bar = byIdentifier(root, @"SearchBarSearch");
    if (!bar) return;
    SGForEachView(bar.superview.superview.superview.superview ?: bar, ^(UIView *v) {
        NSString *name = NSStringFromClass(v.class);
        if ([name containsString:@"SearchBarView"] || [name containsString:@"GradientView"]) { if (v.alpha != 0) v.alpha = 0; }
    });
    UIView *field = byIdentifier(bar, @"SearchBarSearch.TextField").superview;
    if (field) {
        field.backgroundColor = SGRPodHex(0xFFFFFF, 1);
        field.layer.cornerRadius = field.bounds.size.height / 2;
        field.layer.borderWidth = 1;
        field.layer.borderColor = SGRPodHex(0x9AA0A6, 1).CGColor;
    }
    for (NSString *name in @[@"SearchBarSearch.TextField", @"SearchBarSearch.Placeholder", @"SearchBarSearch.Suffix"]) {
        UITextView *text = (UITextView *)byIdentifier(bar, name);
        if (![text isKindOfClass:UITextView.class]) {
            __block UITextView *inner = nil;
            SGForEachView(text, ^(UIView *v) { if (!inner && [v isKindOfClass:UITextView.class]) inner = (UITextView *)v; });
            text = inner;
        }
        UIColor *colour = [name hasSuffix:@"Placeholder"] ? SGRPodHex(0x888888, 1) : SGRPodHex(0x000000, 1);
        if (text && ![text.textColor isEqual:colour]) text.textColor = colour;
        text.backgroundColor = UIColor.clearColor;
        text.tintColor = SGRPodHighlight(NO);
        text.keyboardAppearance = UIKeyboardAppearanceLight;   // the iPod is light
    }
    UIButton *cancel = (UIButton *)byIdentifier(bar, @"SearchBarSearch.CancelButton");
    if ([cancel isKindOfClass:UIButton.class]) {
        UIColor *blue = SGRPodHighlight(NO);
        if (![[cancel titleColorForState:UIControlStateNormal] isEqual:blue]) [cancel setTitleColor:blue forState:UIControlStateNormal];
        cancel.titleLabel.textColor = blue;
    }
}

@interface SGRPodSearchHeading : UIView
@property (nonatomic, copy) NSString *words;
@end
@implementation SGRPodSearchHeading
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = YES;
    self.userInteractionEnabled = NO;
    self.contentMode = UIViewContentModeRedraw;
    return self;
}
- (void)drawRect:(CGRect)rect { SGRPodDrawHeading(self.bounds, self.words.uppercaseString); }
@end

static void searchCell(UICollectionViewCell *cell) {
    UIView *heading = byIdentifier(cell, @"Components.UI.SectionHeadingSearch");
    SGRPodSearchHeading *band = objc_getAssociatedObject(cell, &kSearchHeadingKey);
    SGRPodRow *row = objc_getAssociatedObject(cell, &kSearchSkinKey);
    if (heading) {
        row.hidden = YES;
        if (!band) {
            band = [SGRPodSearchHeading new];
            objc_setAssociatedObject(cell, &kSearchHeadingKey, band, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        __block UILabel *words = nil;
        SGForEachView(heading, ^(UIView *v) { if (!words && [v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) words = (UILabel *)v; });
        if (![band.words ?: @"" isEqualToString:words.text ?: @""]) { band.words = words.text; [band setNeedsDisplay]; }
        band.hidden = NO;
        if (band.superview != cell) [cell addSubview:band];
        else if (cell.subviews.lastObject != band) [cell bringSubviewToFront:band];
        band.frame = cell.bounds;
        return;
    }
    band.hidden = YES;
    // a row: a picture and words (a recent search or a result)
    UIImage *art = SGRPodPictureIn(cell, 30);
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(cell, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || !((UILabel *)v).text.length || v.bounds.size.width < 1 || v.hidden) return;
        if ([v.accessibilityIdentifier containsString:@"ExplicitIcon"] || [v.accessibilityIdentifier containsString:@"19andOver"]) return;
        if ([NSStringFromClass(v.class) isEqualToString:@"UIButtonLabel"]) return;
        [labels addObject:(UILabel *)v];
    });
    if (cell.bounds.size.height < 30 || cell.bounds.size.height > 90) { row.hidden = YES; return; }   // suggestions are 39
    if (!labels.count) {
        // a suggestion's words are set after its cell is laid out (0 words at layout, trace 2026-12-12): look again soon
        row.hidden = YES;
        NSInteger tries = [objc_getAssociatedObject(cell, &kSearchTriesKey) integerValue];
        if (tries >= 10) return;
        objc_setAssociatedObject(cell, &kSearchTriesKey, @(tries + 1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UICollectionViewCell *weakCell = cell;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (weakCell) searchCell(weakCell); });
        return;
    }
    objc_setAssociatedObject(cell, &kSearchTriesKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) { return [@(b.font.pointSize) compare:@(a.font.pointSize)]; }];
    if (!row) {
        row = [SGRPodRow new];
        row.userInteractionEnabled = NO;   // the cell takes the touch: a tap does what Spotify's does
        row.hasArt = YES;
        objc_setAssociatedObject(cell, &kSearchSkinKey, row, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    row.hidden = NO;
    if (row.superview != cell) [cell addSubview:row];
    else if (cell.subviews.lastObject != row) [cell bringSubviewToFront:row];
    if (!CGRectEqualToRect(row.frame, cell.bounds)) row.frame = cell.bounds;
    cell.clipsToBounds = YES;
    row.hasArt = art || cell.bounds.size.height >= 48;   // a suggestion has no picture; a result's comes in late
    [row showTitle:labels[0].text detail:labels.count > 1 ? labels[1].text : nil art:art];
    // the add and remove buttons under the row: unseen, so they take no touch either
    for (NSString *name in @[@"Components.UI.AddToButton", @"Components.UI.ClearButton"]) byIdentifier(cell, name).userInteractionEnabled = NO;
    if (!art && row.hasArt) {
        __weak UICollectionViewCell *weakCell = cell;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (weakCell) searchCell(weakCell); });
    }
}

static char kSearchLiftKey;

// Spotify's bar sits 47 below the search page's top, under an empty strip (its header 95 tall, the bar's row at 47: tree of
// 2026-12-12 through the driver), while Pod's field on Search's first page is at its top: pressed, the field went down
// (owner 2026-12-12). The header goes up by that strip and the list's top inset loses it too.
static void liftSearchBar(UIView *root, UICollectionView *list) {
    UIView *row = byIdentifier(root, @"SearchBarSearch");
    while (row && row.superview.superview != root) row = row.superview;
    UIView *header = row.superview;
    if (!row || !header) return;
    CGFloat gap = row.frame.origin.y;
    if (gap < 1 || gap > 80) return;
    CGAffineTransform up = CGAffineTransformMakeTranslation(0, -gap);
    if (!CGAffineTransformEqualToTransform(header.transform, up)) header.transform = up;
    // the inset Pod set, so one Spotify sets after it is taken as its own again
    NSNumber *ours = objc_getAssociatedObject(list, &kSearchLiftKey);
    if (ours && fabs(list.contentInset.top - ours.doubleValue) < 0.5) return;
    UIEdgeInsets inset = list.contentInset;
    BOOL atTop = list.contentOffset.y <= -list.adjustedContentInset.top + 1;
    SGTrace(@"podpages", @"search page: bar lifted %.0f, list inset %.0f (adjusted %.0f)", gap, inset.top, list.adjustedContentInset.top);
    inset.top -= gap;
    objc_setAssociatedObject(list, &kSearchLiftKey, @(inset.top), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    list.contentInset = inset;
    if (atTop) list.contentOffset = CGPointMake(list.contentOffset.x, -list.adjustedContentInset.top);
}

%hook _TtC18Search_FeatureImpl29TouchCancellingCollectionView
- (void)layoutSubviews {
    %orig;
    UICollectionView *list = (UICollectionView *)self;
    if (!list.window) return;
    list.backgroundColor = SGRPodHex(0xFFFFFF, 1);
    for (UICollectionViewCell *cell in list.visibleCells) searchCell(cell);
    UIView *root = list;
    while (root && ![root.accessibilityIdentifier isEqualToString:@"SearchUIContainerViewController.view"]) root = root.superview;
    searchBar(root ?: list.superview.superview);
    if (root) liftSearchBar(root, list);
}
%end

#pragma mark - Search's list

// Spotify sets its own inset (171, its header's height) back on Search's list when it comes back to it, which left a gap
// over the categories until the next layout: the inset is held here, the field's height less what iOS adds.
%hook UICollectionView
- (void)setContentInset:(UIEdgeInsets)inset {
    UIView *list = (UIView *)self;
    if ([list.accessibilityIdentifier isEqualToString:@"BrowsePage.ContentScrollView"] && [list.superview.accessibilityIdentifier hasPrefix:@"BrowsePageViewController"]) {
        UIScrollView *scroll = (UIScrollView *)self;
        inset.top = round(kField * unit(list)) - (scroll.adjustedContentInset.top - scroll.contentInset.top);
    }
    %orig(inset);
}
%end

#pragma mark - the Library's list

// The Library's header goes (Library/LibraryPod.m), and its list no longer starts under it: the categories and RECENTS
// are drawn in the list's own top.
%hook _TtC21YourLibrary_CommonKit25YourLibraryCollectionView
- (void)setContentInset:(UIEdgeInsets)inset {
    static BOOL traced;
    if (!traced && inset.top > 0) {
        traced = YES;
        SGTrace(@"podpages", @"library: Spotify's inset %.0f, made 0", inset.top);
    }
    // Spotify answers the offset an inset change moves by setting its inset again, inside this call: that nested set is
    // dropped (the inset is 0 whatever it asks), so the two can't go round (the playlist's did: see frameTop)
    static BOOL inside;
    if (inside) return;
    inside = YES;
    inset.top = 0;
    %orig(inset);
    inside = NO;
}

// Spotify opens the list scrolled by its own header's height (58: trace "turn 0: ... offset 58"), which hid the categories
// and the first rows; the page opens at its top instead.
- (void)didMoveToWindow {
    %orig;
    UIScrollView *list = (UIScrollView *)self;
    if (!list.window) return;
    // the first time it is shown, Spotify's offset can be more than its header (90 on the first open after a launch, owner's
    // screenshot 2026-12-12: the rows sat under a blank strip); later, more than 64 is a place the owner scrolled to
    static char kShownKey;
    BOOL first = !objc_getAssociatedObject(list, &kShownKey);
    objc_setAssociatedObject(list, &kShownKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIScrollView *weakList = list;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIScrollView *strong = weakList;
        if (!strong.window || strong.isTracking || strong.isDragging) return;
        CGFloat top = -strong.adjustedContentInset.top;
        if (strong.contentOffset.y > top && (first || strong.contentOffset.y <= top + 64)) {
            SGTrace(@"podpages", @"library: opened at %.0f, to the top", strong.contentOffset.y);
            [strong setContentOffset:CGPointMake(strong.contentOffset.x, top) animated:NO];
        }
    });
}
%end

#pragma mark - no navigation bar

// Something puts the bar's alpha back after a layout (SPNavigationBar at 1 in out/phone-tools/pliked.tree), so it is held at 0.
%hook UINavigationBar
- (void)setAlpha:(CGFloat)alpha {
    %orig(0);
}
- (void)layoutSubviews {
    %orig;
    if (self.alpha != 0) [self setAlpha:0];
    self.userInteractionEnabled = NO;
}
- (void)didMoveToWindow {
    %orig;
    [self setAlpha:0];
}
%end

// Spotify's playlist header layout answers hit tests even under PL.Header at alpha 0 with touches off: something above
// asks it directly (a song under it hit EncoreConsumerMobile_BaseKit.HeaderContentLayout; the list's own hitTest:
// never ran, trace 2026-12-12). Under Pod the header is never seen, so it takes no touch.
@interface SGRPodHeaderLayout : UIView
@end
%hook SGRPodHeaderLayout
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    for (UIView *up = (UIView *)self; up; up = up.superview) {
        if (![up.accessibilityIdentifier isEqualToString:@"PL.Header"]) continue;
        if (up.alpha < 0.01 || !up.userInteractionEnabled) return nil;
        break;
    }
    return %orig;
}
%end

// The A to Z strip down the right of a list (Shared/AlphaIndex, SGAlphaIndexBar): not on the concept's pages, and a black
// bar over the songs under Pod (owner, 2026-12-12). Pod's wheel is how a long list is crossed.
@interface SGRPodLetterStrip : UIView
@end
%hook SGRPodLetterStrip
- (void)didMoveToWindow {
    %orig;
    ((UIView *)self).hidden = YES;
    ((UIView *)self).userInteractionEnabled = NO;
}
- (void)setHidden:(BOOL)hidden {
    %orig(YES);
}
%end

#pragma mark - the Bluetooth page at launch

// Spotify's Bluetooth page draws its words in white on its own black view (out/phone-tools/bt.tree: the view bg #000000);
// Pod turns white words into its ink, black on black (owner, 2026-12-13): the page gets Pod's white screen instead.
%group SGRPodBluetooth
%hook SGRPodBluetoothPage
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).view;
    UIColor *white = SGRPodHex(0xFFFFFF, 1);
    if (![view.backgroundColor isEqual:white]) view.backgroundColor = white;
    // its page (the Element view, 359 tall from 32: bt.tree) ran past the screen's foot into the playing strip, Continue
    // under it (owner, 2026-12-13): shrunk to fit between the screen's top and foot, from the top
    UIView *page = nil;
    for (UIView *sub in view.subviews) if (!page || sub.bounds.size.height > page.bounds.size.height) page = sub;
    if (!page || page.bounds.size.height < 1) return;
    CGRect hole = SGRPodHoleIn(view);
    CGFloat top = MAX(CGRectGetMinY(view.bounds), CGRectGetMinY(hole)) + 8, room = CGRectGetMaxY(hole) - 8 - top, high = page.bounds.size.height;
    CGFloat scale = MIN(1, room / high);
    page.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(0, top + scale * high / 2 - page.center.y), scale, scale);
}
%end
%end

%ctor {
    if (!SGRedesignedUI() || !SGRPodTheme()) return;
    %init(SGRPodHeaderLayout = objc_getClass("LegacyUI_ECMCoreKit.HeaderLayout"), SGRPodLetterStrip = objc_getClass("SGAlphaIndexBar"));
    Class bluetooth = objc_getClass("Bluetooth_AppStartBluetoothOnboardingPermissionsPageImpl.AppStartBluetoothOnboardingPermissionsViewController");
    if (bluetooth) %init(SGRPodBluetooth, SGRPodBluetoothPage = bluetooth);
    SGRequireClasses(@[
        @"_TtC35ListUXPlatform_FreeTierPlaylistImpl32FTPTouchCancellingCollectionView",
        @"_TtC35ListUXPlatform_FreeTierPlaylistImpl25ElementCollectionViewCell",
        @"_TtC21YourLibrary_CommonKit25YourLibraryCollectionView",
        @"_TtC16Home_CarouselKit29TouchCancellingCollectionView",
        @"_TtC12Element_List18CollectionViewCell",
    ]);
}
