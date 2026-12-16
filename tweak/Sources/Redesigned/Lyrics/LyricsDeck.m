// Amp '97's lyrics, to the concept of 2026-12-13 (docs/concepts/amp/pages.html, "lyrics"): a karaoke window on the deck's
// LCD, its caption between gold grooves; the lines in lime, the ones sung dim, the one sung now bigger in amber with a glow
// and an amber bar at its left, kept a third of the way down while `follow` is on. Dragging the lines turns follow off; the
// follow key with its light at the window's foot turns it back on. PlayerDeck.x puts it where the deck's words open.
// Main thread only.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "LyricsDeck.h"

static const CGFloat kSmall = 11, kBig = 15, kKern = 1.5, kGap = 14, kCaption = 28, kFoot = 40;

@interface SGRDeckLyricsView () <UIScrollViewDelegate>
@end

@implementation SGRDeckLyricsView {
    SGRTermCanvas *_frame, *_text;
    UIScrollView *_scroll;
    UIControl *_follow;
    NSTimer *_timer;
    NSString *_track;
    NSArray<SGKaraokeLine *> *_lines;
    NSArray<NSString *> *_words;
    NSArray<NSNumber *> *_tops;
    NSInteger _at;
    NSUInteger _sung;   // characters of the line at _at sung so far
    BOOL _following, _timed;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = SGRDeckColor(SGRDeckScreen);
    _at = -1;
    __weak SGRDeckLyricsView *weakSelf = self;
    _frame = [SGRTermCanvas new];
    _frame.draw = ^(CGSize size) { [weakSelf drawFrame:size]; };
    [self addSubview:_frame];
    _scroll = [UIScrollView new];
    _scroll.delegate = self;
    _scroll.showsVerticalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = YES;
    [self addSubview:_scroll];
    _text = [SGRTermCanvas new];
    _text.draw = ^(CGSize size) { [weakSelf drawText:size]; };
    [_scroll addSubview:_text];
    _follow = [UIControl new];
    _follow.isAccessibilityElement = YES;
    _follow.accessibilityLabel = @"Follow the song";
    _follow.accessibilityTraits = UIAccessibilityTraitButton;
    [_follow addTarget:self action:@selector(followTapped) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:_follow];
    _following = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:SGKaraokeLinesDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)followTapped {
    [self setFollowing:!_following];
}

- (void)setFollowing:(BOOL)following {
    _following = following && _timed;
    _follow.accessibilityValue = _following ? @"On" : @"Off";
    [_frame setNeedsDisplay];
    if (_following) [self keepInView:YES];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_timer invalidate];
    _timer = nil;
    if (!self.window) return;
    [self reload];
    __weak SGRDeckLyricsView *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        SGRDeckLyricsView *me = weakSelf;
        if (!me) [timer invalidate];
        else [me tick];
    }];
    _timer.tolerance = 0.05;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    _frame.frame = self.bounds;
    CGRect inside = CGRectMake(4, kCaption, W - 8, MAX(40, H - kCaption - kFoot));
    if (!CGRectEqualToRect(_scroll.frame, inside)) {
        _scroll.frame = inside;
        [self measure];
        [self keepInView:NO];
    }
    _follow.frame = [self followFace];
}

- (CGRect)followFace {
    return CGRectMake(6, self.bounds.size.height - kFoot + 6, 96, kFoot - 10);
}

#pragma mark - the song

- (void)reload {
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (track && !lines && !SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
    if ([track isEqualToString:_track] && lines == _lines) return;
    BOOL other = ![track isEqualToString:_track];
    _track = track;
    _lines = lines;
    _timed = lines.count && SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone;
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) [words addObject:SGKaraokeLineText(line) ?: @""];
    _words = words;
    _at = -1;
    [self setFollowing:other ? YES : _following];
    [self measure];
    [self tick];
}

- (CGFloat)textWidth {
    return _scroll.bounds.size.width - 28;
}

// Every line measured at the big size, so the one sung grows without moving the rest.
- (void)measure {
    CGFloat width = [self textWidth], y = 16;
    if (width < 40) return;
    NSMutableArray<NSNumber *> *tops = [NSMutableArray array];
    for (NSString *words in _words) {
        [tops addObject:@(y)];
        y += MAX(14, SGRDeckWrapHeight(words.length ? words : @"♪", width, kBig, kKern)) + kGap;
    }
    [tops addObject:@(y)];
    _tops = tops;
    _text.frame = CGRectMake(0, 0, _scroll.bounds.size.width, MAX(y + _scroll.bounds.size.height / 2, _scroll.bounds.size.height));
    _scroll.contentSize = _text.frame.size;
    [_text setNeedsDisplay];
}

- (void)tick {
    if (!self.window) return;
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position;
    NSString *track = SGKaraokePlayingTrack();
    if (![track isEqualToString:_track] || (track && !_lines && SGKaraokeLinesForTrack(track))) {
        [self reload];
        return;
    }
    NSInteger ms = (NSInteger)(at * 1000) + SGKaraokeDelayMs();
    NSInteger line = _timed && isfinite(at) ? SGKaraokeLeadLine(_lines, ms) : -1;
    NSUInteger sung = line >= 0 && line < (NSInteger)_lines.count ? SGKaraokeSungLength(_lines[(NSUInteger)line], ms) : 0;
    if (line == _at && sung == _sung) return;
    BOOL moved = line != _at;
    _at = line;
    _sung = sung;
    [_text setNeedsDisplay];
    if (!moved) return;
    _scroll.accessibilityValue = line >= 0 && line < (NSInteger)_words.count ? _words[(NSUInteger)line] : nil;
    if (_following) [self keepInView:YES];
}

- (void)keepInView:(BOOL)animated {
    if (_at < 0 || _at + 1 >= (NSInteger)_tops.count) return;
    CGFloat most = MAX(0, _scroll.contentSize.height - _scroll.bounds.size.height);
    CGFloat to = MIN(most, MAX(0, _tops[(NSUInteger)_at].doubleValue - _scroll.bounds.size.height / 3));
    if (fabs(_scroll.contentOffset.y - to) > 1) [_scroll setContentOffset:CGPointMake(0, to) animated:animated && !SGRReduceMotion()];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (_following) [self setFollowing:NO];
}

#pragma mark - drawing

- (void)drawFrame:(CGSize)size {
    SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckScreen);
    SGRDeckCaption(CGRectMake(0, 2, size.width, kCaption - 4), @"karaoke");
    NSString *hint = _timed ? @"synced" : _lines.count ? @"not synced" : nil;
    if (hint) SGRDeckWrite(hint, CGRectMake(size.width - 120, size.height - kFoot, 112, kFoot), 9, 1.5, SGRDeckFaint, NSTextAlignmentRight);
    CGRect face = [self followFace];
    SGRDeckKeyFace(face, _following);
    SGRDeckLight(CGPointMake(face.origin.x + 5, face.origin.y + 5), _following);
    SGRDeckWrite(@"follow", CGRectOffset(face, 4, 0), 9, 2, _following ? SGRDeckAmber : SGRDeckWhite, NSTextAlignmentCenter);
}

- (void)drawText:(CGSize)size {
    if (!_lines.count) {
        NSString *say = _track && SGKaraokeLooking(_track) ? @"looking for lyrics…" : @"no lyrics for this song";
        SGRDeckWrite(say, CGRectMake(14, 16, size.width - 28, 18), kSmall, kKern, SGRDeckFaint, NSTextAlignmentLeft);
        return;
    }
    CGFloat width = [self textWidth];
    CGContextRef context = UIGraphicsGetCurrentContext();
    for (NSUInteger i = 0; i < _words.count && i + 1 < _tops.count; i++) {
        CGFloat top = _tops[i].doubleValue, bottom = _tops[i + 1].doubleValue - kGap;
        BOOL now = (NSInteger)i == _at;
        NSString *words = _words[i].length ? _words[i] : @"♪";
        CGRect rect = CGRectMake(18, top, width, bottom - top + 4);
        if (now) {
            SGRDeckFill(CGRectMake(4, top - 3, 4, bottom - top + 6), SGRDeckAmber);
            CGContextSaveGState(context);
            CGContextSetShadowWithColor(context, CGSizeZero, 8, [SGRDeckColor(SGRDeckAmber) colorWithAlphaComponent:0.6].CGColor);
            // the words still to come in the dim ink, those sung written over them in amber (a prefix wraps as the line does)
            NSUInteger sung = MIN(_sung, _words[i].length);
            if (sung < _words[i].length) {
                CGContextSaveGState(context);
                CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
                SGRDeckWrapWrite(words, rect, kBig, kKern, SGRDeckFaint);
                CGContextRestoreGState(context);
            }
            if (sung) SGRDeckWrapWrite([_words[i] substringToIndex:sung], rect, kBig, kKern, SGRDeckAmber);
            CGContextRestoreGState(context);
        } else SGRDeckWrapWrite(words, rect, kSmall, kKern, (NSInteger)i < _at ? SGRDeckFaint : SGRDeckLime);
    }
}

@end
