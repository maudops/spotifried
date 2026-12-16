// Home in the Terminal theme: a process monitor, to the concept of 2026-12-11 (docs/concepts/terminal/rebuild.html). The
// first pane has the levels, the time and the song over the shortcuts as a table of processes, and a pane with a scroll bar
// stands round each shelf. HomeDeck.x puts them in place.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRCovers.h"
#import "Redesigned/Player/SGRSpectrum.h"
#import "Redesigned/Player/SGRSpectrumTap.h"
#import "Shared/Player/PlayerState.h"
#import "HomeDeck.h"

// "L[||||||     ]", "R[...]" and "T[||  0:45/3:15]", drawn ten times a second while a song plays on this page.
@interface SGRHomeTermMeters : SGRTermCanvas
@property (nonatomic) BOOL playing;
@end

static const int kCells = 19;

@implementation SGRHomeTermMeters {
    NSTimer *_timer;
    BOOL _listening;
    float _level[2];
}
- (void)dealloc {
    [_timer invalidate];
    if (_listening) SGRSpectrumListen(NO);
}
- (void)setPlaying:(BOOL)playing {
    _playing = playing;
    [self run];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self run];
}
- (void)run {
    BOOL on = self.window && _playing;
    if (on != _listening) SGRSpectrumListen(_listening = on);
    [self setNeedsDisplay];
    if (!on) {
        [_timer invalidate];
        _timer = nil;
        _level[0] = _level[1] = 0;
        return;
    }
    if (_timer) return;
    __weak SGRHomeTermMeters *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        SGRHomeTermMeters *me = weakSelf;
        if (!me) [timer invalidate];
        else if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) [me step];
    }];
    _timer.tolerance = 0.02;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
}
// Spotify's output is read as one channel, so the two ladders are its lower and its upper half.
- (void)step {
    float bands[SGRSpectrumBands];
    SGRSpectrumRead(bands);
    for (int side = 0; side < 2; side++) {
        float loudest = SGRSpectrumFloor;
        for (int i = side * SGRSpectrumBands / 2; i < (side + 1) * SGRSpectrumBands / 2; i++) loudest = MAX(loudest, bands[i]);
        float to = MAX(0, MIN(1, (loudest + 62 + side * 8) / 50));
        _level[side] = to > _level[side] ? to : MAX(to, _level[side] - 0.08f);
    }
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGFloat cell = [@"|" sizeWithAttributes:@{NSFontAttributeName: SGRTermFont(13, NO)}].width;
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position, length = state.duration;
    long now = isfinite(at) ? MAX(0, (long)at) : 0, whole = isfinite(length) ? MAX(0, (long)length) : 0;
    NSString *time = [NSString stringWithFormat:@"%ld:%02ld/%ld:%02ld", now / 60, now % 60, whole / 60, whole % 60];
    for (int line = 0; line < 3; line++) {
        CGFloat y = line * 18;
        SGRTermWrite(@[@"L", @"R", @"T"][(NSUInteger)line], CGRectMake(0, y, cell + 1, 16), 13, NO, SGRTermDim, NSTextAlignmentLeft);
        SGRTermWrite(@"[", CGRectMake(cell, y, cell + 1, 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
        SGRTermWrite(@"]", CGRectMake((kCells + 2) * cell, y, cell + 1, 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
        int room = line == 2 ? kCells - (int)time.length - 1 : kCells;   // a space before the time, as "T[||  0:45/3:15]"
        int lit = line == 2 ? (int)lround((whole > 0 ? MIN(1, (double)now / whole) : 0) * room) : (int)lround(_level[line] * kCells);
        for (int i = 0; i < lit; i++) {
            [(line == 2 ? SGRTermColor(SGRTermHot) : SGRTermMeter((i + 0.5) / kCells)) setFill];
            UIRectFill(CGRectMake((i + 2) * cell + cell / 2 - 0.75, y + 2, 1.5, 12));   // a "|"
        }
        if (line == 2) SGRTermWrite(time, CGRectMake((3 + room) * cell, y, time.length * cell + 2, 16), 13, YES, SGRTermBright, NSTextAlignmentLeft);
    }
}
@end

CGFloat SGRHomeTermRowsTop(BOOL display) {
    return display ? 97 : 35;
}

static BOOL same(NSString *a, NSString *b) {
    return a == b || [a isEqualToString:b];
}

@implementation SGRHomeTermPane {
    SGRHomeTermMeters *_meters;
    UIView *_thumb;
    NSString *_song, *_artist, *_from;
}
- (instancetype)initWithKind:(SGRHomeDeckKind)kind {
    if (!(self = [super initWithKind:kind])) return nil;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    if (kind == SGRHomeDeckQuick && SGThemeFlag(@"home.display", YES)) [self addSubview:_meters = [SGRHomeTermMeters new]];
    if (kind == SGRHomeDeckCards) {
        _thumb = [UIView new];
        _thumb.backgroundColor = SGRTermColor(SGRTermBright);
        [self addSubview:_thumb];
    }
    return self;
}
- (void)setTitle:(NSString *)title {
    [super setTitle:title];
    [self setNeedsDisplay];
}
- (void)setShare:(CGFloat)share {
    [super setShare:share];
    CGFloat edge = SGRTermEdge(), track = self.bounds.size.width - 2 * edge - 20;
    _thumb.frame = CGRectMake(edge + 10 + round(share * track * 0.76), self.bounds.size.height - edge - 18, track * 0.24, 8);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat edge = SGRTermEdge();
    _meters.frame = CGRectMake(edge + 12, 8 + edge + 14, 184, 54);
    self.share = self.share;
}
- (void)showSong:(NSString *)song artist:(NSString *)artist from:(NSString *)from playing:(BOOL)playing {
    _meters.playing = playing;
    if (same(_song, song) && same(_artist, artist) && same(_from, from)) return;
    _song = [song copy];
    _artist = [artist copy];
    _from = [from copy];
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height, edge = SGRTermEdge();
    CGRect box = CGRectMake(0, 8, W, H - 8);
    if (self.kind != SGRHomeDeckQuick) {
        SGRTermPane(box, nil, self.title, nil);
        if (_thumb) SGRTermFill(CGRectMake(edge + 10, H - edge - 18, W - 2 * edge - 20, 8), SGRTermFaint);
        return;
    }
    BOOL display = _meters != nil;
    CGFloat inside = 8 + edge, rows = SGRHomeTermRowsTop(display);
    NSInteger count = (NSInteger)round((H - inside - rows - edge - 5) / kTermRow);
    SGRTermPane(box, @"1", @"top", [NSString stringWithFormat:@"%ld shortcuts", (long)count]);
    if (display) {
        CGFloat x = edge + 204, wide = W - x - edge - 10;
        SGRTermWrite(_song ?: @"nothing plays", CGRectMake(x, inside + 14, wide, 16), 13, YES, SGRTermHot, NSTextAlignmentLeft);
        SGRTermWrite(_artist, CGRectMake(x, inside + 32, wide, 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
        if (_from) {
            CGFloat word = SGRTermWidth(@"from ", 13, NO);
            SGRTermWrite(@"from ", CGRectMake(x, inside + 50, word + 2, 16), 13, NO, SGRTermDim, NSTextAlignmentLeft);
            SGRTermWrite(_from, CGRectMake(x + word, inside + 50, wide - word, 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
        }
    }
    CGRect head = CGRectMake(edge + 4, inside + rows - 23, W - 2 * edge - 8, 20);
    SGRTermFill(head, SGRTermBright);
    CGFloat name = SGRCoversModeNow() == SGRCoversNone ? 34 : 66;
    SGRTermWrite(@"#", CGRectMake(CGRectGetMinX(head) + 8, head.origin.y, 20, 20), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
    SGRTermWrite(@"name", CGRectMake(CGRectGetMinX(head) + name, head.origin.y, 120, 20), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
    SGRTermWrite(@"state", CGRectMake(CGRectGetMaxX(head) - 88, head.origin.y, 80, 20), 13, YES, SGRTermOnTop, NSTextAlignmentRight);
}
@end

@implementation SGRHomeTermRow {
    SGRTermArt *_art;
    NSString *_name;
    BOOL _on, _moving;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.contentMode = UIViewContentModeRedraw;
    _art = [[SGRTermArt alloc] initWithFrame:CGRectMake(34, 2, 22, 22)];
    [self addSubview:_art];
    return self;
}
- (void)showName:(NSString *)name on:(BOOL)on moving:(BOOL)moving {
    [_art showPictureOf:self.superview];
    _name = [name copy];
    _on = on;
    _moving = moving;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, H = self.bounds.size.height;
    SGRTermFill(self.bounds, SGRTermPaper);
    if (_on) SGRTermFill(CGRectMake(0, 0, W, 26), SGRTermHot);
    SGRTermInk quiet = _on ? SGRTermOnTop : SGRTermDim;
    CGFloat from = SGRCoversModeNow() == SGRCoversNone ? 34 : 66;
    SGRTermWrite([NSString stringWithFormat:@"%ld", (long)self.number], CGRectMake(8, 0, 24, H), 13, NO, quiet, NSTextAlignmentLeft);
    SGRTermWrite(SGRTermFolder(_name), CGRectMake(from, 0, W - from - 82, H), 13, _on, _on ? SGRTermOnTop : SGRTermBright, NSTextAlignmentLeft);
    SGRTermWrite(_moving ? @"running" : _on ? @"paused" : @"sleeping", CGRectMake(W - 78, 0, 70, H), 13, NO, quiet, NSTextAlignmentRight);
}
@end

#pragma mark - a shelf's card

@interface SGRHomeTermCardView : SGRTermCanvas
@property (nonatomic, readonly) SGRTermArt *art;
@property (nonatomic, copy) NSString *title, *subtitle;
@end

@implementation SGRHomeTermCardView
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    [self addSubview:_art = [SGRTermArt new]];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _art.frame = CGRectMake(0, 0, self.bounds.size.width, self.bounds.size.width);
}
- (void)drawRect:(CGRect)rect {
    CGFloat W = self.bounds.size.width, y = SGRCoversModeNow() == SGRCoversNone ? 8 : W + 6;
    SGRTermFill(self.bounds, SGRTermPaper);
    SGRTermWrite(_title, CGRectMake(0, y, W, 15), 12, NO, SGRTermBright, NSTextAlignmentLeft);
    SGRTermWrite(_subtitle, CGRectMake(0, y + 15, W, 15), 12, NO, SGRTermDim, NSTextAlignmentLeft);
}
@end

void SGRHomeTermCard(UIView *card, UIImage *picture, NSString *title, NSString *subtitle) {
    static char kCardKey;
    SGRHomeTermCardView *view = objc_getAssociatedObject(card, &kCardKey);
    if (!view) {
        view = [[SGRHomeTermCardView alloc] initWithFrame:card.bounds];
        view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(card, &kCardKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [card addSubview:view];
    }
    view.art.picture = picture;
    if (same(view.title, title) && same(view.subtitle, subtitle)) return;
    view.title = title;
    view.subtitle = subtitle;
    [view setNeedsDisplay];
}
