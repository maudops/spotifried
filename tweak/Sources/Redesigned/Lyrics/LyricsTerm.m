// The lyrics page in the Terminal theme, to the concept of 2026-12-13 (docs/concepts/terminal/pages.html, "lyrics: less,
// full screen"): the song's lines in a pane, each with its time, the one sung filled in the hot ink and kept a third of the
// way down while `follow` is on; a status bar under the pane, and the follow key. Dragging the lines turns follow off.
// KaraokePage.x puts it in Spotify's lyrics view instead of the karaoke view. Main thread only.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "LyricsTerm.h"

static const CGFloat kGap = 10;   // between two lines

static NSString *lineClock(NSInteger ms) {
    long s = MAX(0, (long)(ms / 1000));
    return [NSString stringWithFormat:@"%ld:%02ld", s / 60, s % 60];
}

static NSDictionary *wordsInk(SGRTermInk ink, BOOL bold) {
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByWordWrapping;
    return @{NSFontAttributeName: SGRTermFont(15, bold), NSForegroundColorAttributeName: SGRTermColor(ink), NSParagraphStyleAttributeName: style};
}

@interface SGRTermLyricsView () <UIScrollViewDelegate>
@property (nonatomic) BOOL following;
@end

@implementation SGRTermLyricsView {
    SGRTermCanvas *_frame, *_text, *_status;
    UIScrollView *_scroll;
    SGRTermKey *_follow, *_quit;
    UIView *_cursor;
    NSTimer *_timer;
    NSString *_track, *_title;
    NSArray<SGKaraokeLine *> *_lines;
    NSArray<NSString *> *_words;
    NSArray<NSNumber *> *_tops;   // each line's top in the text, and its end after the last
    NSInteger _at;
    NSUInteger _sung;   // characters of the line at _at sung so far
    BOOL _following, _timed;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = SGRTermColor(SGRTermPaper);
    _at = -1;
    _following = YES;
    __weak SGRTermLyricsView *weakSelf = self;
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
    _status = [SGRTermCanvas new];
    _status.draw = ^(CGSize size) { [weakSelf drawStatus:size]; };
    [self addSubview:_status];
    _cursor = SGRTermCursor();
    [self addSubview:_cursor];
    _follow = [SGRTermKey new];
    _follow.letter = @"f";
    _follow.onTap = ^{ [weakSelf setFollowing:!weakSelf.following]; };
    [self addSubview:_follow];
    _quit = [SGRTermKey new];
    _quit.letter = @"q";
    _quit.name = @"quit";
    _quit.accessibilityLabel = @"Close the lyrics";
    _quit.onTap = ^{ SGRTermLyricsView *me = weakSelf; if (me.onQuit) me.onQuit(); };
    _quit.hidden = YES;
    [self addSubview:_quit];
    [self setFollowing:YES];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(reload) name:SGKaraokeLinesDidChangeNotification object:nil];
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)setFollowing:(BOOL)following {
    _following = following && _timed;
    _follow.filled = _following;
    _follow.name = _following ? @"follow: on" : @"follow: off";
    _follow.accessibilityLabel = @"Follow the song";
    _follow.accessibilityValue = _following ? @"On" : @"Off";
    if (_following) [self keepInView:YES];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_timer invalidate];
    _timer = nil;
    if (!self.window) return;
    [self reload];
    __weak SGRTermLyricsView *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        SGRTermLyricsView *me = weakSelf;
        if (!me) [timer invalidate];
        else [me tick];
    }];
    _timer.tolerance = 0.05;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, edge = SGRTermEdge();
    CGRect pane = [self pane];
    _frame.frame = self.bounds;
    CGRect inside = CGRectMake(CGRectGetMinX(pane) + edge + 4, CGRectGetMinY(pane) + edge + 14, pane.size.width - 2 * edge - 8, pane.size.height - 2 * edge - 20);
    if (!CGRectEqualToRect(_scroll.frame, inside)) {
        _scroll.frame = inside;
        [self measure];
    }
    _status.frame = CGRectMake(12, CGRectGetMaxY(pane) + 8, W - 24, 22);
    _cursor.frame = CGRectMake(12 + SGRTermWidth(@":", 13, NO) + 2, CGRectGetMaxY(pane) + 38, 8, 16);
    _follow.frame = CGRectMake(12, H - 46, 150, 36);
    _quit.hidden = !self.onQuit;
    _quit.frame = CGRectMake(W - 12 - 110, H - 46, 110, 36);
}

- (CGRect)pane {
    return CGRectMake(12, 10, self.bounds.size.width - 24, MAX(100, self.bounds.size.height - 10 - 112));
}

#pragma mark - the song

- (void)reload {
    NSString *track = SGKaraokePlayingTrack();
    NSArray<SGKaraokeLine *> *lines = track ? SGKaraokeLinesForTrack(track) : nil;
    if (track && !lines && !SGKaraokeLooking(track)) SGKaraokeRequestLyrics(track);
    NSString *artist = nil;
    _title = SGRDeckSong(&artist);
    if ([track isEqualToString:_track] && lines == _lines) return;
    BOOL other = ![track isEqualToString:_track];
    _track = track;
    _lines = lines;
    _timed = lines.count && SGKaraokeLinesTiming(lines) != SGKaraokeTimingNone;
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (SGKaraokeLine *line in lines) [words addObject:SGKaraokeLineText(line).lowercaseString ?: @""];
    _words = words;
    _at = -1;
    if (other) [self setFollowing:YES];
    else [self setFollowing:_following];
    [self measure];
    [_frame setNeedsDisplay];
    [self tick];
}

- (CGFloat)textLeft {
    return _timed ? SGRTermWidth(@"00:00", 12, NO) + 14 : 4;
}

- (void)measure {
    CGFloat width = _scroll.bounds.size.width - [self textLeft] - 8, y = 8;
    if (width < 40) return;
    NSMutableArray<NSNumber *> *tops = [NSMutableArray array];
    for (NSString *words in _words) {
        [tops addObject:@(y)];
        CGFloat tall = words.length ? ceil([words boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin attributes:wordsInk(SGRTermBright, YES) context:nil].size.height) : 12;
        y += tall + kGap;
    }
    [tops addObject:@(y)];
    _tops = tops;
    _text.frame = CGRectMake(0, 0, _scroll.bounds.size.width, MAX(y + 8, _scroll.bounds.size.height));
    _scroll.contentSize = _text.frame.size;
    [_text setNeedsDisplay];
    [_status setNeedsDisplay];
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
    [_status setNeedsDisplay];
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

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    [_status setNeedsDisplay];
}

#pragma mark - drawing

- (void)drawFrame:(CGSize)size {
    SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
    SGRTermPane([self pane], @"1", _title ?: @"lyrics", _timed ? @"synced" : _lines.count ? @"not synced" : nil);
    // the prompt under the status bar: ":" and the cursor after it
    SGRTermWrite(@":", CGRectMake(12, CGRectGetMaxY([self pane]) + 38, 20, 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
}

- (void)drawText:(CGSize)size {
    if (!_lines.count) {
        NSString *say = _track && SGKaraokeLooking(_track) ? @"looking for lyrics…" : @"no lyrics for this song";
        SGRTermWrite(say, CGRectMake(4, 8, size.width - 8, 20), 13, NO, SGRTermDim, NSTextAlignmentLeft);
        return;
    }
    CGFloat left = [self textLeft], width = size.width - left - 8;
    for (NSUInteger i = 0; i < _words.count && i + 1 < _tops.count; i++) {
        CGFloat top = _tops[i].doubleValue, bottom = _tops[i + 1].doubleValue - kGap;
        BOOL now = (NSInteger)i == _at;
        if (now) SGRTermFill(CGRectMake(0, top - kGap / 2, size.width, bottom - top + kGap), SGRTermHot);
        SGRTermInk ink = now ? SGRTermOnTop : (NSInteger)i < _at ? SGRTermDim : SGRTermBright;
        if (_timed) SGRTermWrite(lineClock(_lines[i].start), CGRectMake(4, top, left - 8, 18), 12, NO, now ? SGRTermOnTop : SGRTermFaint, NSTextAlignmentLeft);
        NSString *words = _words[i].length ? _words[i] : @"♪";
        NSMutableAttributedString *drawn = [[NSMutableAttributedString alloc] initWithString:words attributes:wordsInk(ink, now)];
        // the words still to come, on the sung line, in the same ink faded
        NSUInteger sung = MIN(_sung, _words[i].length);
        if (now && _words[i].length && sung < drawn.length)
            [drawn addAttribute:NSForegroundColorAttributeName value:[SGRTermColor(ink) colorWithAlphaComponent:0.45] range:NSMakeRange(sung, drawn.length - sung)];
        [drawn drawWithRect:CGRectMake(left, top, width, bottom - top + 2) options:NSStringDrawingUsesLineFragmentOrigin context:nil];
    }
}

- (void)drawStatus:(CGSize)size {
    SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermBright);
    NSString *say;
    if (!_lines.count) say = @"lyrics.txt (empty)";
    else {
        // the lines shown, as less counts them
        CGFloat from = _scroll.contentOffset.y, to = from + _scroll.bounds.size.height;
        NSInteger first = 0, last = 0;
        for (NSUInteger i = 0; i + 1 < _tops.count; i++) {
            if (_tops[i + 1].doubleValue <= from) first = (NSInteger)i + 1;
            if (_tops[i].doubleValue < to) last = (NSInteger)i;
        }
        CGFloat most = MAX(1, _scroll.contentSize.height - _scroll.bounds.size.height);
        long share = lround(100 * MIN(1, MAX(0, from / most)));
        say = [NSString stringWithFormat:@"lyrics.txt lines %ld-%ld/%lu %ld%%", (long)first + 1, (long)last + 1, (unsigned long)_lines.count, share];
    }
    if (self.onQuit) say = [say stringByAppendingString:@"  (q quit)"];
    SGRTermWrite(say, CGRectMake(8, 0, size.width - 16, size.height), 12, YES, SGRTermOnTop, NSTextAlignmentLeft);
}

@end
