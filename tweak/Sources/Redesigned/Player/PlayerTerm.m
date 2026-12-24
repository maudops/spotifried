// The player in the Terminal theme: five live panes over a row of keys, to the concept of 2026-12-11
// (docs/concepts/terminal/rebuild.html, 390x844). What it does is PlayerDeck.x's; this draws it.
#import "Redesigned/Kit/SGRCoverMotion.h"
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Player.h"
#import "PlayerDeck.h"
#import "Redesigned/Lyrics/LyricsTerm.h"

// Blocks 8 pt apart, the one under the finger taller.
@interface SGRTermSeek : SGRDeckSeek
@end

@implementation SGRTermSeek
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    for (UIView *part in self.subviews.copy) [part removeFromSuperview];
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    return self;
}
- (void)layoutSubviews {
    [self setNeedsDisplay];   // a new share asks for a layout
}
- (void)drawRect:(CGRect)rect {
    NSInteger count = (NSInteger)(self.bounds.size.width / 8), at = (NSInteger)lround(self.share * (count - 1));
    CGFloat middle = self.bounds.size.height / 2;
    for (NSInteger i = 0; i < count; i++)
        SGRTermFill(CGRectMake(i * 8, middle - (i == at ? 9 : 5), 6.5, i == at ? 18 : 10), i == at ? SGRTermHot : i < at ? SGRTermBright : SGRTermFaint);
}
@end

@implementation SGRTermDeck {
    SGRTermTop *_top;
    SGRTermCanvas *_panes, *_now, *_lines, *_meter, *_spectrum, *_total, *_wordsPane;
    UIView *_swipes, *_taps;
    SGRTermKey *_shuffle, *_previous, *_play, *_next, *_repeat, *_wordsKey, *_device, *_add, *_queue;
    NSString *_title, *_artist, *_album, *_played, *_left, *_length;
    NSArray<NSString *> *_sung, *_times;
    CGRect _coverPane, _meterPane, _nowPane, _spectrumPane, _linesPane;
    float _levels[20], _sides[2];
    int _litSides[2];
    BOOL _saved;
    SGRTermLyricsView *_less;   // the lyrics, full screen as less shows a file (docs/concepts/terminal/pages.html)
    UIView *_unused;            // where PlayerDeck.x puts its karaoke lines, out of any window
    NSString *_from;
}

- (SGRTermKey *)key:(NSString *)glyph side:(CGFloat)side named:(NSString *)name tap:(void (^)(SGRTermDeck *deck))tap {
    SGRTermKey *key = [SGRTermKey new];
    key.glyph = glyph;
    key.glyphSide = side;
    key.accessibilityLabel = name;
    [self on:key tap:tap];
    [self addSubview:key];
    return key;
}
- (SGRTermKey *)word:(NSString *)letter name:(NSString *)name named:(NSString *)label tap:(void (^)(SGRTermDeck *deck))tap {
    SGRTermKey *key = [self key:nil side:0 named:label tap:tap];
    key.letter = letter;
    key.name = name;
    return key;
}
- (void)on:(SGRTermKey *)key tap:(void (^)(SGRTermDeck *deck))tap {
    __weak SGRTermDeck *weakSelf = self;
    key.onTap = ^{
        SGRTermDeck *deck = weakSelf;
        if (deck) tap(deck);
    };
}
- (SGRTermCanvas *)canvas:(void (^)(SGRTermDeck *deck, CGSize size))draw {
    SGRTermCanvas *canvas = [SGRTermCanvas new];
    __weak SGRTermDeck *weakSelf = self;
    canvas.draw = ^(CGSize size) {
        SGRTermDeck *deck = weakSelf;
        if (deck) draw(deck, size);
    };
    [self addSubview:canvas];
    return canvas;
}

- (void)build {
    _panes = [self canvas:^(SGRTermDeck *deck, CGSize size) { [deck drawPanes]; }];
    _now = [self canvas:^(SGRTermDeck *deck, CGSize size) { [deck drawNow:size]; }];
    _lines = [self canvas:^(SGRTermDeck *deck, CGSize size) { [deck drawLines:size]; }];
    _meter = [self canvas:^(SGRTermDeck *deck, CGSize size) { [deck drawMeter:size]; }];
    _spectrum = [self canvas:^(SGRTermDeck *deck, CGSize size) { [deck drawSpectrum:size]; }];
    _total = [self canvas:^(SGRTermDeck *deck, CGSize size) {
        SGRTermWrite(deck->_played, CGRectMake(0, 0, 60, size.height), 13, NO, SGRTermBright, NSTextAlignmentLeft);
        SGRTermWrite(deck->_length, CGRectMake(size.width - 60, 0, 60, size.height), 13, NO, SGRTermDim, NSTextAlignmentRight);
    }];
    _cover = [SGRTermArt new];
    _cover.accessibilityElementsHidden = NO;
    _cover.isAccessibilityElement = YES;
    _cover.accessibilityLabel = @"Cover art";
    [self addSubview:_cover];
    // the moving artwork over the cover while the background style is Animated (Kit/SGRCoverMotion.h), in the
    // terminal's ink: the clip's light and shade under its colour
    SGRCoverMotionView *motion = [[SGRCoverMotionView alloc] initWithFrame:_cover.bounds];
    motion.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    motion.dress = ^(CALayer *clip) {
        CALayer *ink = clip.superlayer.sublayers.lastObject;
        if (ink == clip || ![ink.name isEqualToString:@"SGR.Term.MotionInk"]) {
            ink = [CALayer layer];
            ink.name = @"SGR.Term.MotionInk";
            ink.compositingFilter = @"colorBlendMode";
            [clip.superlayer addSublayer:ink];
        }
        ink.backgroundColor = SGRTermColor(SGRTermBright).CGColor;
        ink.frame = clip.superlayer.bounds;
    };
    [_cover addSubview:motion];

    _swipes = [UIView new];
    for (NSNumber *direction in @[@(UISwipeGestureRecognizerDirectionLeft), @(UISwipeGestureRecognizerDirectionRight)]) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swiped:)];
        swipe.direction = direction.unsignedIntegerValue;
        [_swipes addGestureRecognizer:swipe];
    }
    [self addSubview:_swipes];
    _taps = [UIView new];
    [_taps addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(linesTapped)]];
    _taps.isAccessibilityElement = YES;
    _taps.accessibilityTraits = UIAccessibilityTraitButton;
    _taps.accessibilityLabel = @"Lyrics";
    [self addSubview:_taps];

    _top = [SGRTermTop new];
    _top.left.glyph = SGRTermDown;
    _top.left.accessibilityLabel = @"Close";
    [self on:_top.left tap:^(SGRTermDeck *deck) { SGRDeckPress(deck.superview, @"now-playing-minimize-button"); }];
    _top.right.glyph = SGRTermMore;
    _top.right.accessibilityLabel = @"More";
    [self on:_top.right tap:^(SGRTermDeck *deck) {
        SGRPlayerMenuComesFrom(deck->_top.right);   // the player's ⋯ menu (PlayerMenu.x), not Spotify's song menu
        SGRDeckPress(deck.superview, @"Context menu");
    }];
    [self addSubview:_top];

    _seek = [SGRTermSeek new];
    [self addSubview:_seek];
    _shuffle = [self key:SGRTermShuffle side:18 named:@"Shuffle" tap:^(SGRTermDeck *deck) { [deck pressState:@"Components.UI.ShuffleButton"]; }];
    _previous = [self key:SGRTermPrevious side:20 named:@"Previous track" tap:^(SGRTermDeck *deck) { [deck skip:NO]; }];
    _play = [self key:SGRTermPlay side:22 named:@"Play" tap:^(SGRTermDeck *deck) { [deck togglePlay]; }];
    _play.filled = YES;
    _next = [self key:SGRTermNext side:20 named:@"Next track" tap:^(SGRTermDeck *deck) { [deck skip:YES]; }];
    _repeat = [self key:SGRTermRepeat side:18 named:@"Repeat" tap:^(SGRTermDeck *deck) { [deck pressState:@"Nowplaying-RepeatButton"]; }];
    _shuffle.light = _repeat.light = 0;
    _wordsKey = [self word:@"l" name:@"lyrics" named:@"Lyrics" tap:^(SGRTermDeck *deck) { SGRPlayerToggleLyrics(); }];
    _device = [self word:@"d" name:@"this phone" named:@"Devices" tap:^(SGRTermDeck *deck) { SGRDeckPress(deck.superview, @"Components.ConnectButtonOutputSwitcher"); }];
    _add = [self word:@"s" name:@"save" named:@"Add to playlist" tap:^(SGRTermDeck *deck) { [deck pressState:@"Components.UI.AddToButton"]; }];
    _queue = [self word:@"q" name:@"queue" named:@"Queue" tap:^(SGRTermDeck *deck) { SGRDeckPress(deck.superview, @"QueueButtonNowPlaying"); }];
}

// The lines open as the concept's `less lyrics.txt` over all but the top bar (LyricsTerm.m); PlayerDeck.x's karaoke view
// is given a view in no window, where it stays still.
- (UIView *)wordsHost {
    _less = [SGRTermLyricsView new];
    _less.onQuit = ^{ SGRPlayerToggleLyrics(); };
    [self addSubview:_less];
    _unused = [UIView new];
    return _unused;
}

#pragma mark layout

- (void)layoutSubviews {
    UIEdgeInsets safe = self.window ? self.window.safeAreaInsets : UIEdgeInsetsMake(47, 0, 34, 0);
    CGFloat W = self.bounds.size.width, wide = W - 24, unit = wide / 366, edge = SGRTermEdge();
    CGFloat top = MAX(20, safe.top) + 3, foot = self.bounds.size.height - (safe.bottom > 0 ? safe.bottom + 20 : 12);
    // All but the cover's pane is the concept's: 398 from its foot to the last keys'. It is square, or as high as is left;
    // what a taller phone has over goes between the panes.
    CGFloat room = foot - 398 - (top + 50), tall = MIN(wide - 74, room), gap = MAX(0, floor((room - tall) / 5));
    _top.frame = CGRectMake(0, top, W, 36);
    CGFloat y = top + 50;
    _coverPane = CGRectMake(12, y, wide - 74, tall);
    _meterPane = CGRectMake(W - 78, y, 66, tall);
    y += tall + 14 + gap;
    _nowPane = CGRectMake(12, y, wide, 82);
    y += 96 + gap;
    _spectrumPane = CGRectMake(12, y, wide, 64);
    y += 78 + gap;
    _linesPane = CGRectMake(12, y, wide, 76);
    y += 88 + gap;
    CGRect seek = CGRectMake(52, y, floor((W - 104) / 8) * 8, 18);
    y += 30 + gap;

    _panes.frame = self.bounds;
    CGFloat side = tall - 2 * edge - 18;
    _cover.frame = CGRectMake(round(CGRectGetMidX(_coverPane) - side / 2), CGRectGetMinY(_coverPane) + edge + 9, side, side);
    _meter.frame = CGRectInset(_meterPane, edge, edge);
    _now.frame = CGRectInset(_nowPane, edge, edge);
    _spectrum.frame = CGRectInset(_spectrumPane, edge + 10, edge + 8);
    _lines.frame = CGRectInset(_linesPane, edge, edge);
    _swipes.frame = _coverPane;
    _taps.frame = _linesPane;
    _seek.frame = seek;
    _total.frame = CGRectMake(12, seek.origin.y, wide, 18);

    NSArray<SGRTermKey *> *row = @[_shuffle, _previous, _play, _next, _repeat], *small = @[_wordsKey, _device, _add, _queue];
    const CGFloat at[] = {0, 70, 144, 230, 304, 366}, smallAt[] = {0, 84, 194, 278, 366};
    const CGFloat size[] = {62, 66, 78, 66, 62}, smallSize[] = {76, 102, 76, 88};
    for (NSUInteger i = 0; i < 5; i++) row[i].frame = CGRectMake(12 + round(at[i] * unit), y, round(size[i] * unit), 50);
    for (NSUInteger i = 0; i < 4; i++) small[i].frame = CGRectMake(12 + round(smallAt[i] * unit), y + 58, round(smallSize[i] * unit), 34);

    _wordsPane.frame = CGRectMake(12, CGRectGetMinY(_coverPane) - 8, wide, CGRectGetMinY(seek) - 12 - CGRectGetMinY(_coverPane) + 8);
    _wordsPane.subviews.firstObject.frame = CGRectMake(edge + 2, 8 + edge + 6, _wordsPane.bounds.size.width - 2 * edge - 4, MAX(0, _wordsPane.bounds.size.height - 16 - 2 * edge - 4));
    BOOL open = self.wordsOpen;
    _wordsPane.hidden = !open;
    for (UIView *part in @[_panes, _cover, _meter, _now, _spectrum, _lines, _swipes, _taps, _seek, _total, _shuffle, _previous, _play, _next, _repeat, _wordsKey, _device, _add, _queue]) part.hidden = open;
    CGFloat under = CGRectGetMaxY(_top.frame) + 4;
    _less.frame = CGRectMake(0, under, W, self.bounds.size.height - MAX(safe.bottom, 8) - under);
    _less.hidden = !open;
    if (_less) [self showFrom:_from kind:nil];
    SGTrace(@"term", @"player %@ top %.0f cover pane %@ keys %.0f", NSStringFromCGSize(self.bounds.size), top, NSStringFromCGRect(_coverPane), y);
}

#pragma mark drawing

- (void)drawPanes {
    SGRTermPane(_coverPane, @"1", @"cover", _album);
    SGRTermPane(_meterPane, @"2", @"vu", nil);
    SGRTermPane(_nowPane, @"3", @"now", _saved ? @"saved ✓" : nil);
    SGRTermPane(_spectrumPane, @"4", @"spectrum", nil);
    SGRTermPane(_linesPane, @"5", @"tail -f lyrics", @"open");
}

- (void)drawNow:(CGSize)size {
    SGRTermDigits(_played, CGPointMake(14, 17), 9);
    CGFloat cells = 0;
    for (NSUInteger i = 0; i < _played.length; i++) cells += [_played characterAtIndex:i] == ':' ? 2 : 4;
    CGFloat x = MAX(142, 14 + cells * 9 + 2), wide = size.width - x - 10;
    SGRTermWrite(_title, CGRectMake(x, 15, wide, 20), 17, YES, SGRTermHot, NSTextAlignmentLeft);
    SGRTermWrite(_artist, CGRectMake(x, 38, wide, 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
    SGRTermWrite(_left, CGRectMake(x, 56, wide, 16), 13, NO, SGRTermDim, NSTextAlignmentLeft);
}

- (void)drawLines:(CGSize)size {
    for (NSUInteger i = 0; i < _sung.count; i++) {
        CGFloat y = 11 + i * 19, x = 12;
        BOOL now = i == 1;
        if (_times[i].length) x += SGRTermWrite(_times[i], CGRectMake(x, y, 60, 16), 13, NO, now ? SGRTermHot : SGRTermFaint, NSTextAlignmentLeft) + 16;
        SGRTermWrite(_sung[i], CGRectMake(x, y, size.width - x - 10, 16), 13, now, now ? SGRTermBright : SGRTermDim, NSTextAlignmentLeft);
    }
}

static const CGFloat kBlock = 10;

// Two ladders of blocks, the louder the higher, with their letters under them.
- (void)drawMeter:(CGSize)size {
    int count = MAX(1, (int)((size.height - 40) / kBlock));
    CGFloat foot = 14 + count * kBlock;
    UIColor *off = [SGRTermColor(SGRTermFaint) colorWithAlphaComponent:0.55];
    for (int side = 0; side < 2; side++) {
        CGFloat x = round(size.width / 2) - 23 + side * 27;
        int lit = (int)lround(MAX(0, MIN(1, _sides[side])) * count);
        _litSides[side] = lit;
        for (int i = 0; i < count; i++) {
            [(i < lit ? SGRTermMeter((i + 0.5) / count) : off) setFill];
            CGContextFillRect(UIGraphicsGetCurrentContext(), CGRectMake(x, foot - (i + 1) * kBlock, 19, 8));
        }
        SGRTermWrite(side ? @"r" : @"l", CGRectMake(x, size.height - 22, 19, 16), 13, NO, SGRTermDim, NSTextAlignmentCenter);
    }
}

- (void)drawSpectrum:(CGSize)size {
    NSInteger bars = (NSInteger)((size.width + 1.5) / 8);
    for (NSInteger i = 0; i < bars; i++) {
        // the twenty levels, one running into the next
        CGFloat at = (CGFloat)i / MAX(1, bars - 1) * 19;
        int low = (int)at;
        CGFloat level = _levels[low] + (at - low) * (_levels[MIN(19, low + 1)] - _levels[low]);
        for (int r = 0; r < 9 && (!r || level * 9.5 > r); r++) {
            [SGRTermMeter((r + 1) / 9.4) setFill];
            CGContextFillRect(UIGraphicsGetCurrentContext(), CGRectMake(i * 8, size.height - 4 - r * 5, 6.5, 3.8));
        }
    }
}

#pragma mark what plays

static BOOL same(NSString *a, NSString *b) {
    return a == b || [a isEqualToString:b];
}

- (void)showTitle:(NSString *)title artist:(NSString *)artist album:(NSString *)album {
    if (same(_title, title) && same(_artist, artist) && same(_album, album)) return;
    _title = [title copy];
    _artist = [artist copy];
    _album = [album copy];
    for (UIView *part in @[_panes, _now]) [part setNeedsDisplay];
    [_wordsPane setNeedsDisplay];
}

- (void)showArt:(UIImage *)art {
    ((SGRTermArt *)_cover).picture = art;
}

- (void)showFrom:(NSString *)from kind:(NSString *)kind {
    _from = [from copy];
    if (self.wordsOpen) [_top setTitle:@"lyrics.txt" before:@"less" cursor:NO];
    else [_top setTitle:from.length ? from : @"spotify" before:@"from" cursor:NO];
}

- (void)showPlaying {
    BOOL playing = [self playing];
    _play.glyph = playing ? SGRTermPause : SGRTermPlay;
    _play.accessibilityLabel = playing ? @"Pause" : @"Play";
}

- (void)showShuffle:(BOOL)shuffling repeat:(BOOL)repeating one:(BOOL)one saved:(NSString *)saved device:(NSString *)device words:(BOOL)words {
    _shuffle.light = shuffling;
    _repeat.light = repeating;
    _repeat.name = one ? @"1" : nil;
    BOOL kept = [saved hasPrefix:@"Added"];
    if (kept != _saved) {
        _saved = kept;
        [_panes setNeedsDisplay];
    }
    _add.name = kept ? @"saved" : @"save";
    if (saved.length) _add.accessibilityLabel = saved;
    _device.name = device;
    _device.accessibilityValue = device;
    _wordsKey.enabled = words;
    _wordsKey.accessibilityValue = self.wordsOpen ? @"On" : @"Off";
}

- (void)showBefore:(NSString *)before now:(NSString *)now after:(NSString *)after line:(NSInteger)at of:(NSArray<SGKaraokeLine *> *)lines {
    NSString *(^time)(NSInteger) = ^NSString *(NSInteger i) {
        return at >= 0 && i >= 0 && i < (NSInteger)lines.count ? SGRDeckClock(lines[(NSUInteger)i].start) : @"";
    };
    _times = @[before.length ? time(at - 1) : @"", time(at), after.length ? time(at + 1) : @""];
    _sung = @[before ?: @"", now ?: @"", after ?: @""];
    _taps.accessibilityValue = now;
    [_lines setNeedsDisplay];
}

- (void)drawMs:(NSInteger)ms of:(double)length {
    NSString *played = SGRDeckClock(ms), *whole = length > 0 ? SGRDeckClock((NSInteger)length) : @"";
    if (same(_played, played) && same(_length, whole)) return;
    _played = played;
    _length = whole;
    _left = length > 0 ? [SGRDeckClock((NSInteger)length - ms / 1000 * 1000) stringByAppendingString:@" left"] : nil;
    [_now setNeedsDisplay];
    [_total setNeedsDisplay];
}

- (void)showLevels:(const float *)level left:(float)left right:(float)right {
    if (self.wordsOpen) return;
    memcpy(_levels, level, sizeof _levels);
    _sides[0] = left;
    _sides[1] = right;
    [_spectrum setNeedsDisplay];
    int count = MAX(1, (int)((_meter.bounds.size.height - 40) / kBlock));
    if (lround(MIN(1, left) * count) != _litSides[0] || lround(MIN(1, right) * count) != _litSides[1]) [_meter setNeedsDisplay];
}
@end
