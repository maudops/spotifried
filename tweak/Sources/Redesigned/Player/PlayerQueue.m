// Apple Music's queue inside the player, to the owner's screenshots of 2026-12-19 (PlayerQueue.h). The numbers are theirs at
// three pixels a point: pills 63 x 39 and 8 apart, rows of 59 with a 47 pt cover, the title 80 in, the time ending at 341.
//
// The songs are Spotify's queue as its player hands it out (SPTEsperantoPlayer fetchQueue:on:, an SPTPlayerQueue), and what
// is moved or taken out here is that queue given back (setQueue:), as its own queue page does. A tap on a song skips to it.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/PlaybackPrefs.h"
#import "Shared/Player/SleepTimer.h"
#import "PlayerQueue.h"

static const CGFloat kSide = 20, kPillHeight = 39, kPillGap = 8, kHead = 112, kRow = 59.5, kArt = 47.5, kText = 80;
static const NSUInteger kMost = 200;   // rows; nobody scrolls further and each is a cover to load

@interface SPTPlayerTrack (SGRQueue)
- (NSURL *)spt_coverArtURL;
- (NSString *)spt_artistsString;
@end

@protocol SGRPlayerQueue <NSObject, NSCopying>   // SPTPlayerQueue
@property (nonatomic, copy) NSArray<SPTPlayerTrack *> *nextTracks;
@end

@protocol SGRQueuePlayer <SPTPlayer>
- (void)fetchQueue:(void (^)(id<SGRPlayerQueue> queue))done on:(dispatch_queue_t)on;
- (id)setQueue:(id<SGRPlayerQueue>)queue;
@end

static id<SGRQueuePlayer> player(void) {
    id player = SGKaraokePlayer();
    return [player respondsToSelector:@selector(fetchQueue:on:)] && [player respondsToSelector:@selector(setQueue:)] ? player : nil;
}

UIMenu *SGRSleepTimerMenu(void (^changed)(void)) {
    NSMutableArray<UIMenuElement *> *choices = [NSMutableArray array];
    SGSleepTimerMode now = SGSleepTimerCurrentMode();
    void (^add)(NSString *, SGSleepTimerMode, NSTimeInterval) = ^(NSString *title, SGSleepTimerMode mode, NSTimeInterval seconds) {
        UIAction *choice = [UIAction actionWithTitle:title image:nil identifier:nil handler:^(UIAction *picked) {
            SGSetSleepTimer(mode, seconds);
            if (changed) changed();
        }];
        choice.state = mode == now && mode != SGSleepTimerAtTime ? UIMenuElementStateOn : UIMenuElementStateOff;
        [choices addObject:choice];
    };
    add(@"Off", SGSleepTimerOff, 0);
    for (NSNumber *minutes in @[@15, @30, @45, @60]) add([NSString stringWithFormat:@"%@ Minutes", minutes], SGSleepTimerAtTime, minutes.doubleValue * 60);
    add(@"End of Song", SGSleepTimerEndOfTrack, 0);
    add(@"End of Album or Playlist", SGSleepTimerEndOfAlbum, 0);
    NSString *title = @"Sleep Timer";
    NSDate *end = now == SGSleepTimerAtTime ? SGSleepTimerEnd() : nil;
    if (end) title = [NSString stringWithFormat:@"Sleep Timer, %ld min left", (long)ceil(MAX(0, end.timeIntervalSinceNow) / 60)];
    return [UIMenu menuWithTitle:title children:choices];
}

#pragma mark - covers

static void loadCover(NSURL *url, void (^done)(UIImage *image)) {
    static NSCache<NSURL *, UIImage *> *kept;
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        kept = [NSCache new];
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.defaultSessionConfiguration;
        configuration.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad;
        session = [NSURLSession sessionWithConfiguration:configuration];
    });
    UIImage *had = [kept objectForKey:url];
    if (had) {
        done(had);
        return;
    }
    CGFloat side = kArt * UIScreen.mainScreen.scale;
    [[session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        UIImage *image = data ? [UIImage imageWithData:data] : nil;
        image = [image imageByPreparingThumbnailOfSize:CGSizeMake(side, side)] ?: image;   // decoded here, not on a scroll's frame
        if (!image) return;
        [kept setObject:image forKey:url];
        dispatch_async(dispatch_get_main_queue(), ^{ done(image); });
    }] resume];
}

static NSURL *coverOf(SPTPlayerTrack *track) {
    NSURL *url = [track respondsToSelector:@selector(spt_coverArtURL)] ? track.spt_coverArtURL : nil;
    if (![url isKindOfClass:NSURL.class]) return nil;
    NSString *text = url.absoluteString;
    if ([text hasPrefix:@"spotify:image:"]) return [NSURL URLWithString:[@"https://i.scdn.co/image/" stringByAppendingString:[text substringFromIndex:14]]];
    return [url.scheme hasPrefix:@"http"] || url.isFileURL ? url : nil;
}

static NSString *lengthOf(SPTPlayerTrack *track) {
    NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
    long seconds = lround([metadata[@"duration"] doubleValue] / 1000);
    return seconds > 0 ? [NSString stringWithFormat:@"%ld:%02ld", seconds / 60, seconds % 60] : nil;
}

#pragma mark - a song

@interface SGRQueueRow : UITableViewCell
- (void)show:(SPTPlayerTrack *)track;
@end

@implementation SGRQueueRow {
    UIImageView *_art;
    UILabel *_name, *_artist, *_time;
    UIView *_line;
    NSURL *_url;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.tintColor = SGRAccent();
    UIView *pressed = [UIView new];
    pressed.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    self.selectedBackgroundView = self.multipleSelectionBackgroundView = pressed;
    _art = [UIImageView new];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.layer.cornerRadius = 6;
    _art.layer.cornerCurve = kCACornerCurveContinuous;
    _art.backgroundColor = [UIColor colorWithWhite:1 alpha:0.1];
    UILabel *(^label)(CGFloat, UIFontWeight, CGFloat) = ^(CGFloat size, UIFontWeight weight, CGFloat alpha) {
        UILabel *made = [UILabel new];
        made.font = [UIFont systemFontOfSize:size weight:weight];
        made.textColor = [UIColor colorWithWhite:1 alpha:alpha];
        [self.contentView addSubview:made];
        return made;
    };
    _name = label(16, UIFontWeightSemibold, 1);
    _artist = label(13.5, UIFontWeightMedium, 0.55);
    _time = label(13.5, UIFontWeightMedium, 0.5);
    _time.font = [UIFont monospacedDigitSystemFontOfSize:13.5 weight:UIFontWeightMedium];
    _time.textAlignment = NSTextAlignmentRight;
    _line = [UIView new];
    _line.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    [self.contentView addSubview:_art];
    [self.contentView addSubview:_line];
    return self;
}
- (void)show:(SPTPlayerTrack *)track {
    _name.text = track.trackTitle;
    NSString *artists = [track respondsToSelector:@selector(spt_artistsString)] ? track.spt_artistsString : nil;
    _artist.text = artists.length ? artists : track.artistName;
    _time.text = lengthOf(track);
    NSURL *url = coverOf(track);
    if (!url || ![url isEqual:_url]) _art.image = nil;
    _url = url;
    if (url) {
        __weak SGRQueueRow *weakSelf = self;
        loadCover(url, ^(UIImage *image) {
            SGRQueueRow *row = weakSelf;
            if (row && [row->_url isEqual:url]) row->_art.image = image;
        });
    }
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", _name.text ?: @"", _artist.text ?: @""];
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.contentView.bounds.size;
    // The content starts further in while songs are being picked (the circles), and ends where the grip begins.
    CGFloat middle = size.height / 2, end = size.width - 6, side = self.contentView.frame.origin.x > 1 ? 4 : kSide;
    CGFloat time = _time.text.length ? ceil([_time sizeThatFits:CGSizeMake(80, 20)].width) : 0, text = side + kText - kSide;
    _art.frame = CGRectMake(side, round(middle - kArt / 2), kArt, kArt);
    _time.frame = CGRectMake(end - time, middle - 10, time, 20);
    CGFloat width = end - (time ? time + 12 : 0) - text;
    _name.frame = CGRectMake(text, middle - 19, width, 20);
    _artist.frame = CGRectMake(text, middle + 1, width, 17);
    CGFloat hair = 1 / MAX(1, self.traitCollection.displayScale);
    _line.frame = CGRectMake(text, size.height - hair, self.bounds.size.width - self.contentView.frame.origin.x - text - kSide, hair);
    // The grip as light and thin as the words' second line.
    for (UIView *sub in self.subviews) if ([NSStringFromClass(sub.class) hasSuffix:@"ReorderControl"]) sub.alpha = 0.55;
}
@end

#pragma mark - a switch

@interface SGRQueuePill : UIButton
@property (nonatomic) BOOL lit;
@end

@implementation SGRQueuePill
+ (instancetype)pill:(NSString *)symbol title:(NSString *)title {
    SGRQueuePill *pill = [self buttonWithType:UIButtonTypeCustom];
    pill.layer.cornerRadius = kPillHeight / 2;
    pill.layer.cornerCurve = kCACornerCurveContinuous;
    pill.tintColor = UIColor.whiteColor;
    pill.accessibilityLabel = title;
    pill.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [pill setSymbol:symbol];
    pill.lit = NO;
    return pill;
}
- (void)setSymbol:(NSString *)symbol {
    UIImageSymbolConfiguration *size = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
    [self setImage:[UIImage systemImageNamed:symbol withConfiguration:size] forState:UIControlStateNormal];
}
- (void)setLit:(BOOL)lit {
    _lit = lit;
    self.backgroundColor = lit ? SGRAccent() : [UIColor colorWithWhite:1 alpha:0.16];
    self.accessibilityTraits = UIAccessibilityTraitButton | (lit ? UIAccessibilityTraitSelected : 0);
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    SGRAnimate(SGRMotionPress, ^{ self.transform = highlighted ? CGAffineTransformMakeScale(0.94, 0.94) : CGAffineTransformIdentity; }, nil);
}
@end

#pragma mark - the queue

@interface SGRPlayerQueueView () <UITableViewDataSource, UITableViewDelegate, SGPlayerStateObserver>
@end

@implementation SGRPlayerQueueView {
    UITableView *_table;
    UILabel *_title, *_from;
    UIButton *_select;
    SGRQueuePill *_shuffle, *_repeat, *_fade, *_autoplay, *_sleep;
    NSMutableArray<SPTPlayerTrack *> *_songs;
    id<SGRPlayerQueue> _queue;   // the one _songs came from
    BOOL _picking, _holding;
    BOOL _shuffles;
    NSUInteger _repeats, _asked;
    CFTimeInterval _mine;        // until then a switch shows what it was tapped to, not what the player still says
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _songs = [NSMutableArray array];
    __weak SGRPlayerQueueView *weakSelf = self;
    SGRQueuePill *(^pill)(NSString *, NSString *, void (^)(SGRPlayerQueueView *)) = ^(NSString *symbol, NSString *title, void (^tapped)(SGRPlayerQueueView *)) {
        SGRQueuePill *made = [SGRQueuePill pill:symbol title:title];
        if (tapped) [made addAction:[UIAction actionWithHandler:^(UIAction *action) {
            SGRPlayerQueueView *queue = weakSelf;
            if (!queue) return;
            tapped(queue);
            [queue showSwitches:YES];
        }] forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:made];
        return made;
    };
    _shuffle = pill(@"shuffle", @"Shuffle", ^(SGRPlayerQueueView *queue) {
        queue->_shuffles = !queue->_shuffles;
        queue->_mine = CACurrentMediaTime() + 1.5;
        [(id<SPTPlayer>)SGKaraokePlayer() setShufflingContext:queue->_shuffles];
    });
    _repeat = pill(@"repeat", @"Repeat", ^(SGRPlayerQueueView *queue) {   // off, everything, one song, off
        queue->_repeats = (queue->_repeats + 1) % 3;
        queue->_mine = CACurrentMediaTime() + 1.5;
        id<SPTPlayer> player = (id<SPTPlayer>)SGKaraokePlayer();
        [player setRepeatingContext:queue->_repeats == 1];
        [player setRepeatingTrack:queue->_repeats == 2];
    });
    _fade = pill(@"arrow.triangle.merge", @"Crossfade", ^(SGRPlayerQueueView *queue) { SGSetCrossfadeOn(!SGCrossfadeOn()); });
    _autoplay = pill(@"infinity", @"Autoplay", ^(SGRPlayerQueueView *queue) { SGSetAutoplayOn(!SGAutoplayOn()); });
    _sleep = pill(@"moon.fill", @"Sleep Timer", nil);
    _sleep.showsMenuAsPrimaryAction = YES;

    _title = [UILabel new];
    _title.text = @"Continue Playing";
    _title.font = [UIFont systemFontOfSize:19 weight:UIFontWeightBold];
    _title.textColor = UIColor.whiteColor;
    _title.accessibilityTraits = UIAccessibilityTraitHeader;
    _from = [UILabel new];
    _from.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    _from.textColor = [UIColor colorWithWhite:1 alpha:0.55];
    _select = [UIButton buttonWithType:UIButtonTypeSystem];
    _select.titleLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
    _select.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
    [_select addAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf selectTapped]; }] forControlEvents:UIControlEventTouchUpInside];
    for (UIView *view in @[_title, _from, _select]) [self addSubview:view];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.backgroundColor = UIColor.clearColor;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.rowHeight = kRow;
    _table.dataSource = self;
    _table.delegate = self;
    _table.allowsSelectionDuringEditing = YES;
    _table.showsVerticalScrollIndicator = NO;
    _table.contentInset = UIEdgeInsetsMake(0, 0, 40, 0);   // past the fade over the progress bar
    _table.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [_table registerClass:SGRQueueRow.class forCellReuseIdentifier:@"song"];
    _table.editing = YES;   // for the grips
    [self addSubview:_table];
    [self nameSelect];
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, pill = (width - 2 * kSide - 4 * kPillGap) / 5, x = kSide;
    for (SGRQueuePill *each in @[_shuffle, _repeat, _fade, _autoplay, _sleep]) {
        each.bounds = CGRectMake(0, 0, pill, kPillHeight);
        each.center = CGPointMake(x + pill / 2, kPillHeight / 2);
        x += pill + kPillGap;
    }
    CGFloat select = 120;
    _title.frame = CGRectMake(kSide, kPillHeight + 24, width - 2 * kSide - select, 24);
    _from.frame = CGRectMake(kSide, CGRectGetMaxY(_title.frame), width - 2 * kSide - select, 18);
    _select.frame = CGRectMake(width - kSide - select, kPillHeight + 28, select, 34);
    CGRect list = CGRectMake(0, kHead, width, MAX(0, self.bounds.size.height - kHead));
    if (!CGRectEqualToRect(_table.frame, list)) _table.frame = list;
}

- (void)showSwitches:(BOOL)animated {
    SPTPlayerOptions *options = SGPlayerState().options;
    if (CACurrentMediaTime() > _mine) {
        _shuffles = options.shufflingContext;
        _repeats = options.repeatingTrack ? 2 : options.repeatingContext ? 1 : 0;
    }
    __weak SGRPlayerQueueView *weakSelf = self;
    void (^show)(void) = ^{
        self->_shuffle.lit = self->_shuffles;
        [self->_repeat setSymbol:self->_repeats == 2 ? @"repeat.1" : @"repeat"];
        self->_repeat.lit = self->_repeats > 0;
        self->_fade.lit = SGCrossfadeOn();
        self->_autoplay.lit = SGAutoplayOn();
        self->_fade.enabled = self->_autoplay.enabled = SGPlaybackPrefsReady();
        self->_sleep.lit = SGSleepTimerCurrentMode() != SGSleepTimerOff;
    };
    if (animated) SGRAnimate(SGRMotionRespond, show, nil);
    else show();
    _sleep.menu = SGRSleepTimerMenu(^{ [weakSelf showSwitches:YES]; });
}

#pragma mark the songs

static BOOL isSong(SPTPlayerTrack *track) {
    if (![track isKindOfClass:objc_getClass("SPTPlayerTrack")]) return NO;
    return ![SGURIString(track.URI) isEqualToString:@"spotify:delimiter"] && [track.trackTitle length] > 0 && ![track.metadata[@"hidden"] isEqual:@"true"];
}

- (void)take:(NSArray *)tracks {
    NSMutableArray *songs = [NSMutableArray array];
    for (SPTPlayerTrack *track in tracks) {
        if (isSong(track)) [songs addObject:track];
        if (songs.count >= kMost) break;
    }
    NSDictionary *metadata = SGPlayerState().track.metadata;
    NSString *from = [metadata isKindOfClass:NSDictionary.class] ? metadata[@"context_description"] ?: metadata[@"context_title"] ?: metadata[@"album_title"] : nil;
    _from.text = songs.count == 0 ? @"Nothing up next" : from.length ? [@"From " stringByAppendingString:from] : nil;
    _select.hidden = songs.count == 0;
    BOOL same = songs.count == _songs.count;
    for (NSUInteger i = 0; same && i < songs.count; i++) same = [SGURIString([songs[i] URI]) isEqualToString:SGURIString(_songs[i].URI)];
    _songs = songs;
    if (!same) [_table reloadData];
}

- (void)refresh {
    [self showSwitches:NO];
    if (_holding || _picking) return;
    if (!_songs.count) [self take:SGPlayerState().future];   // at once, until the queue itself is here
    NSUInteger asked = ++_asked;
    __weak SGRPlayerQueueView *weakSelf = self;
    [player() fetchQueue:^(id<SGRPlayerQueue> queue) {
        SGRPlayerQueueView *view = weakSelf;
        if (!view || asked != view->_asked || view->_holding || view->_picking || ![queue respondsToSelector:@selector(setNextTracks:)]) return;
        view->_queue = queue;
        [view take:queue.nextTracks];
    } on:dispatch_get_main_queue()];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (self.window) [self refresh];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        [self refresh];
    } else if (_picking) {
        [self pick:NO];
    }
}

// Spotify's queue given back with its songs as `change` leaves them. What is between and after the rows stays where it is.
- (void)edit:(void (^)(NSMutableArray<SPTPlayerTrack *> *tracks))change {
    id<SGRPlayerQueue> queue = [(id)_queue copy];
    if (!queue) return;
    NSMutableArray *tracks = [queue.nextTracks mutableCopy];
    change(tracks);
    queue.nextTracks = tracks;
    _queue = queue;
    _asked++;   // an answer on its way is from before
    [player() setQueue:queue];
    SGLog(@"player queue: given back with %lu tracks", (unsigned long)tracks.count);
    __weak SGRPlayerQueueView *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ if (weakSelf.window) [weakSelf refresh]; });
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _songs.count;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGRQueueRow *row = [table dequeueReusableCellWithIdentifier:@"song" forIndexPath:path];
    [row show:_songs[path.row]];
    return row;
}
- (BOOL)tableView:(UITableView *)table canMoveRowAtIndexPath:(NSIndexPath *)path {
    return _queue != nil;
}
- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path {
    return UITableViewCellEditingStyleNone;
}
- (BOOL)tableView:(UITableView *)table shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path {
    return _picking;
}
- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    if (from.row == to.row) return;
    SPTPlayerTrack *song = _songs[from.row], *there = _songs[to.row];
    [_songs removeObjectAtIndex:from.row];
    [_songs insertObject:song atIndex:to.row];
    [self edit:^(NSMutableArray<SPTPlayerTrack *> *tracks) {
        NSUInteger was = [tracks indexOfObjectIdenticalTo:song], goes = [tracks indexOfObjectIdenticalTo:there];
        if (was == NSNotFound || goes == NSNotFound) return;
        [tracks removeObjectAtIndex:was];
        [tracks insertObject:song atIndex:goes];   // before the one there when moved up, after it when moved down
    }];
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    if (_picking) {
        [self nameSelect];
        return;
    }
    [table deselectRowAtIndexPath:path animated:YES];
    [(id<SPTPlayer>)SGKaraokePlayer() skipToNextTrackWithOptions:nil track:_songs[path.row]];
}
- (void)tableView:(UITableView *)table didDeselectRowAtIndexPath:(NSIndexPath *)path {
    [self nameSelect];
}
- (void)scrollViewWillBeginDragging:(UIScrollView *)list {
    _holding = YES;
}
- (void)scrollViewDidEndDragging:(UIScrollView *)list willDecelerate:(BOOL)on {
    if (!on) _holding = NO;
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)list {
    _holding = NO;
}

#pragma mark picking

- (void)nameSelect {
    NSUInteger chosen = _picking ? _table.indexPathsForSelectedRows.count : 0;
    NSString *title = !_picking ? @"Select" : chosen ? [NSString stringWithFormat:@"Remove %lu", (unsigned long)chosen] : @"Done";
    [UIView performWithoutAnimation:^{
        [self->_select setTitle:title forState:UIControlStateNormal];
        [self->_select setTitleColor:SGRAccent() forState:UIControlStateNormal];
        [self->_select layoutIfNeeded];
    }];
}

- (void)pick:(BOOL)on {
    _picking = on;
    [_table setEditing:NO animated:NO];
    _table.allowsMultipleSelectionDuringEditing = on;
    [_table setEditing:YES animated:self.window != nil];
    [self nameSelect];
}

- (void)selectTapped {
    NSArray<NSIndexPath *> *chosen = _picking ? _table.indexPathsForSelectedRows : nil;
    if (chosen.count) {
        NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
        for (NSIndexPath *path in chosen) [rows addIndex:path.row];
        NSArray<SPTPlayerTrack *> *gone = [_songs objectsAtIndexes:rows];
        [_songs removeObjectsAtIndexes:rows];
        [_table deleteRowsAtIndexPaths:chosen withRowAnimation:UITableViewRowAnimationFade];
        [self edit:^(NSMutableArray<SPTPlayerTrack *> *tracks) {
            for (SPTPlayerTrack *song in gone) [tracks removeObjectIdenticalTo:song];
        }];
    }
    [self pick:!_picking];
}
@end
