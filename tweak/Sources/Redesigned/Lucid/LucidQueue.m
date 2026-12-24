// The songs are Spotify's queue as its player hands it out, and what is moved here is that queue given back, as
// Player/PlayerQueue.m does for Apple Music (which has its own look and its own switches).
#import <objc/runtime.h>
#import "LucidQueue.h"
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Player/PlayerQueue.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlaybackPrefs.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SleepTimer.h"

static const CGFloat kPitch = 66, kTall = 60, kKeys = 44, kHead = 106;   // the first strip's top, from the keys'
static const NSUInteger kMost = 200;

@protocol SGRLucidTracks <NSObject, NSCopying>   // SPTPlayerQueue
@property (nonatomic, copy) NSArray<SPTPlayerTrack *> *nextTracks;
@end
@protocol SGRLucidPlayer <SPTPlayer>
- (void)fetchQueue:(void (^)(id<SGRLucidTracks> queue))done on:(dispatch_queue_t)on;
- (id)setQueue:(id<SGRLucidTracks>)queue;
@end

static id<SGRLucidPlayer> player(void) {
    id player = SGKaraokePlayer();
    return [player respondsToSelector:@selector(fetchQueue:on:)] && [player respondsToSelector:@selector(setQueue:)] ? player : nil;
}

@interface SGRLucidStrip : UITableViewCell
- (void)show:(SPTPlayerTrack *)track;
- (void)dress;
@end

@implementation SGRLucidStrip {
    UIImageView *_pane, *_rim, *_art;
    UILabel *_title, *_artist;
    NSString *_uri;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if (!(self = [super initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    _pane = [UIImageView new];
    _rim = [UIImageView new];
    _art = [UIImageView new];
    _art.contentMode = UIViewContentModeScaleAspectFill;
    _art.clipsToBounds = YES;
    _art.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _title = [UILabel new];
    _artist = [UILabel new];
    _title.textColor = UIColor.whiteColor;
    _artist.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    [self insertSubview:_pane atIndex:0];
    for (UIView *part in @[_art, _title, _artist]) [self.contentView addSubview:part];
    [self insertSubview:_rim aboveSubview:_pane];
    [self dress];
    return self;
}
- (void)dress {
    CGFloat corner = SGRLucidNow()->corner * 0.62;
    UIImage *(^stretched)(UIImage *) = ^(UIImage *image) {
        CGFloat cap = floor(image.size.width / 2) - 1;
        return [image resizableImageWithCapInsets:UIEdgeInsetsMake(cap, cap, cap, cap) resizingMode:UIImageResizingModeStretch];
    };
    _pane.image = stretched(SGRLucidPane(corner));
    _rim.image = stretched(SGRLucidRim(corner));
    _art.layer.cornerRadius = corner * 0.5;
    _title.font = SGRLucidFont(15.5, UIFontWeightSemibold);
    _artist.font = SGRLucidFont(13.5, UIFontWeightMedium);
}
- (void)show:(SPTPlayerTrack *)track {
    NSString *uri = SGURIString(track.URI);
    _title.text = SGRLucidTitle(track);
    _artist.text = SGRLucidArtist(track);
    self.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", _title.text ?: @"", _artist.text ?: @""];
    if ([uri isEqualToString:_uri]) return;
    _uri = uri;
    _art.image = nil;
    __weak SGRLucidStrip *weakSelf = self;
    SGRLucidThumb(track, ^(UIImage *image) {
        SGRLucidStrip *strip = weakSelf;
        if (strip && [strip->_uri isEqualToString:uri]) strip->_art.image = image;
    });
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGRect pane = CGRectMake(10, (kPitch - kTall) / 2, w - 20, kTall);
    _pane.frame = _rim.frame = pane;
    self.contentView.frame = self.bounds;
    _art.frame = CGRectMake(18, pane.origin.y + 8, 44, 44);
    _title.frame = CGRectMake(74, pane.origin.y + 11, w - 74 - 62, 20);
    _artist.frame = CGRectMake(74, pane.origin.y + 31, w - 74 - 62, 18);
    for (UIView *sub in self.subviews) if ([NSStringFromClass(sub.class) hasSuffix:@"ReorderControl"]) {
        sub.alpha = 0.5;
        sub.frame = CGRectMake(w - 62, 0, 48, kPitch);
    }
}
@end

@interface SGRLucidQueue () <UITableViewDataSource, UITableViewDelegate, SGPlayerStateObserver>
@end

@implementation SGRLucidQueue {
    UIView *_head;
    NSArray<UIButton *> *_keys;      // shuffle, repeat, crossfade, autoplay, sleep timer
    UILabel *_title, *_from;
    NSMutableArray<SPTPlayerTrack *> *_songs;
    id<SGRLucidTracks> _queue;
    NSUInteger _asked;
    CFTimeInterval _mine;
    BOOL _moving, _shuffles;
    NSInteger _repeats;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _songs = [NSMutableArray array];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.backgroundColor = UIColor.clearColor;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.rowHeight = kPitch;
    _table.showsVerticalScrollIndicator = NO;
    _table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _table.dataSource = self;
    _table.delegate = self;
    _table.clipsToBounds = NO;       // the strips come out from under the playing card, above it
    _table.delaysContentTouches = NO;
    [_table registerClass:SGRLucidStrip.class forCellReuseIdentifier:@"strip"];
    [_table setEditing:YES animated:NO];   // for the grips
    _table.allowsSelectionDuringEditing = YES;
    [self addSubview:_table];
    _head = [UIView new];
    [self addSubview:_head];
    NSArray *names = @[@"Shuffle", @"Repeat", @"Crossfade", @"Autoplay", @"Sleep timer"], *symbols = @[@"shuffle", @"repeat", @"arrow.triangle.merge", @"infinity", @"moon"];
    NSMutableArray *keys = [NSMutableArray array];
    for (NSUInteger i = 0; i < names.count; i++) {
        UIButton *key = [UIButton buttonWithType:UIButtonTypeCustom];
        key.accessibilityLabel = names[i];
        key.tintColor = UIColor.whiteColor;
        key.tag = (NSInteger)i;
        [self mark:key with:symbols[i]];
        if (i < 4) [key addTarget:self action:@selector(keyed:) forControlEvents:UIControlEventTouchUpInside];
        else key.showsMenuAsPrimaryAction = YES;
        [_head addSubview:key];
        [keys addObject:key];
    }
    _keys = keys;
    _title = [UILabel new];
    _title.text = @"Up next";
    _title.textColor = UIColor.whiteColor;
    _from = [UILabel new];
    _from.textColor = [UIColor colorWithWhite:1 alpha:0.62];
    [_head addSubview:_title];
    [_head addSubview:_from];
    [self dress];
    SGAddPlayerStateObserver(self);
    return self;
}

- (void)mark:(UIButton *)key with:(NSString *)symbol {
    [key setImage:[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightRegular]] forState:UIControlStateNormal];
}

- (void)dress {
    _title.font = SGRLucidFont(17, UIFontWeightSemibold);
    _from.font = SGRLucidFont(14, UIFontWeightMedium);
    for (SGRLucidStrip *strip in _table.visibleCells) [strip dress];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    _head.frame = CGRectMake(0, 0, w, kHead);
    for (NSUInteger i = 0; i < _keys.count; i++) _keys[i].frame = CGRectMake(16 + (w - 32) * i / 5, 0, (w - 32) / 5, kKeys);
    _title.frame = CGRectMake(20, kKeys + 12, w - 40, 22);
    _from.frame = CGRectMake(20, kKeys + 34, w - 40, 19);
    CGRect list = CGRectMake(0, kHead, w, h - kHead);
    if (!CGRectEqualToRect(_table.frame, list)) _table.frame = list;
    _table.contentInset = UIEdgeInsetsMake(0, 0, 100, 0);
}

- (void)poseAt:(CGFloat)q top:(CGFloat)top put:(SGRLucidPut)put {
    CGFloat fan = MAX(0, MIN(1, q)), seen = MAX(0, MIN(1, (fan - 0.55) / 0.4));
    put(_head.layer, @"opacity", @(seen));
    NSInteger i = 0;
    for (SGRLucidStrip *strip in [_table.visibleCells sortedArrayUsingComparator:^NSComparisonResult(UIView *a, UIView *b) { return [@(a.center.y) compare:@(b.center.y)]; }]) {
        // from under the playing card's foot, the nearest first out
        CGFloat own = kHead + CGRectGetMidY(strip.frame) - _table.contentOffset.y, back = top - own - MIN(i, 3) * 7, deep = MIN(i, 3) * 0.045 * (1 - fan);
        CATransform3D place = CATransform3DMakeTranslation(0, back * (1 - q), 0);
        put(strip.layer, @"sublayerTransform", @(CATransform3DScale(place, 1 - deep, 1 - deep, 1)));
        put(strip.layer, @"opacity", @(MIN(1, fan * 4) * (i < 4 ? 1 : MIN(1, MAX(0, fan * 2 - 0.6)))));
        i++;
    }
}

#pragma mark the switches

- (void)showKeys {
    SPTPlayerOptions *options = SGPlayerState().options;
    if (CACurrentMediaTime() > _mine) {
        _shuffles = options.shufflingContext;
        _repeats = options.repeatingTrack ? 2 : options.repeatingContext ? 1 : 0;
    }
    [self mark:_keys[1] with:_repeats == 2 ? @"repeat.1" : @"repeat"];
    BOOL lit[5] = {_shuffles, _repeats > 0, SGCrossfadeOn(), SGAutoplayOn(), SGSleepTimerCurrentMode() != SGSleepTimerOff};
    for (NSUInteger i = 0; i < 5; i++) {
        _keys[i].alpha = lit[i] ? 1 : 0.42;
        _keys[i].accessibilityValue = lit[i] ? @"On" : @"Off";
    }
    _keys[2].enabled = _keys[3].enabled = SGPlaybackPrefsReady();
    __weak SGRLucidQueue *weakSelf = self;
    _keys[4].menu = SGRSleepTimerMenu(^{ [weakSelf showKeys]; });
}

- (void)keyed:(UIButton *)key {
    SGPlayFeedback(SGFeedbackToggle);
    id<SGRLucidPlayer> to = player();
    _mine = CACurrentMediaTime() + 1.5;   // Spotify's state says so a moment later
    switch (key.tag) {
        case 0: [to setShufflingContext:_shuffles = !_shuffles]; break;
        case 1:
            _repeats = (_repeats + 1) % 3;
            [to setRepeatingTrack:_repeats == 2];
            [to setRepeatingContext:_repeats == 1];
            break;
        case 2: SGSetCrossfadeOn(!SGCrossfadeOn()); break;
        case 3: SGSetAutoplayOn(!SGAutoplayOn()); break;
    }
    [self showKeys];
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
    BOOL same = songs.count == _songs.count;
    for (NSUInteger i = 0; same && i < songs.count; i++) same = [SGURIString([songs[i] URI]) isEqualToString:SGURIString(_songs[i].URI)];
    _songs = songs;
    if (same) return;
    [_table reloadData];
    [_table layoutIfNeeded];
}

- (void)refresh {
    [self showKeys];
    if (_moving) return;
    if (!_songs.count) [self take:SGPlayerState().future];
    NSUInteger asked = ++_asked;
    __weak SGRLucidQueue *weakSelf = self;
    [player() fetchQueue:^(id<SGRLucidTracks> queue) {
        SGRLucidQueue *view = weakSelf;
        if (!view || asked != view->_asked || view->_moving || ![queue respondsToSelector:@selector(setNextTracks:)]) return;
        view->_queue = queue;
        [view take:queue.nextTracks];
    } on:dispatch_get_main_queue()];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (self.window && !self.hidden) [self refresh];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return (NSInteger)_songs.count; }
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    SGRLucidStrip *strip = [table dequeueReusableCellWithIdentifier:@"strip" forIndexPath:path];
    strip.layer.sublayerTransform = CATransform3DIdentity;
    strip.layer.opacity = 1;
    [strip show:_songs[(NSUInteger)path.row]];
    return strip;
}
- (BOOL)tableView:(UITableView *)table canMoveRowAtIndexPath:(NSIndexPath *)path { return _queue != nil; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)table shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path { return NO; }
- (void)scrollViewWillBeginDragging:(UIScrollView *)list { _moving = YES; }
- (void)scrollViewDidEndDragging:(UIScrollView *)list willDecelerate:(BOOL)on { if (!on) _moving = NO; }
- (void)scrollViewDidEndDecelerating:(UIScrollView *)list { _moving = NO; }
- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    if (from.row == to.row) return;
    SPTPlayerTrack *song = _songs[(NSUInteger)from.row], *there = _songs[(NSUInteger)to.row];
    [_songs removeObjectAtIndex:(NSUInteger)from.row];
    [_songs insertObject:song atIndex:(NSUInteger)to.row];
    id<SGRLucidTracks> queue = [(id)_queue copy];
    NSMutableArray *tracks = [queue.nextTracks mutableCopy];
    NSUInteger was = [tracks indexOfObjectIdenticalTo:song], goes = [tracks indexOfObjectIdenticalTo:there];
    if (!queue || was == NSNotFound || goes == NSNotFound) return;
    [tracks removeObjectAtIndex:was];
    [tracks insertObject:song atIndex:goes];
    queue.nextTracks = tracks;
    _queue = queue;
    _asked++;   // an answer on its way is from before
    [player() setQueue:queue];
    __weak SGRLucidQueue *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf refresh]; });
}
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [table deselectRowAtIndexPath:path animated:NO];
    [player() skipToNextTrackWithOptions:nil track:_songs[(NSUInteger)path.row]];
}
@end
