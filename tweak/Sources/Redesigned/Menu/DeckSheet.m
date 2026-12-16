#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "DeckSheet.h"

static BOOL amp(void) { return SGRDeckTheme() && !SGRTermTheme(); }

#pragma mark - glyphs (Amp '97's, 24 a side, drawn in lines)

NSString *SGRMenuGlyph(NSString *name) {
    static NSDictionary<NSString *, NSString *> *glyphs;
    static NSArray<NSArray<NSString *> *> *by;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        glyphs = @{
            @"playlist": @"M9 18L9 5L20 3L20 16O6 18 3O17 16 3",
            @"collab": @"O9 8 3M3 20L3 17L15 17L15 20O17 7 2M17 13L21 13L21 20",
            @"blend": @"O9 12 6O15 12 6",
            @"jam": @"O7 9 3O17 9 3M2 20L2 17L12 17L12 20M12 20L12 17L22 17L22 20",
            @"folder": @"M3 6L10 6L12 8L21 8L21 19L3 19Z",
            @"account": @"O12 8 4M4 21L4 18L20 18L20 21",
            @"parental": @"O9 7 3M4 20L4 16L14 16L14 20O18 11 2M16 20L16 17L21 17L21 20",
            @"content": @"M3 5L21 5L21 16L3 16ZM8 20L16 20",
            @"privacy": @"M6 11L18 11L18 20L6 20ZM9 11L9 7L15 7L15 11",
            @"playback": @"M8 5L19 12L8 19Z",
            @"notifications": @"M6 17L6 10L18 10L18 17L20 19L4 19ZM10 21L14 21",
            @"apps": @"M4 5L14 5L14 19L4 19ZM17 9L20 9L20 19L17 19",
            @"data": @"M12 4L12 16M7 11L12 16L17 11M5 20L19 20",
            @"quality": @"M5 20L5 14M10 20L10 10M15 20L15 6M20 20L20 3",
            @"advert": @"M4 9L4 15L8 15L16 20L16 4L8 9Z",
            @"about": @"O12 12 9M12 11L12 17M12 7L12 8",
            @"storage": @"M4 6L20 6L20 18L4 18ZM4 12L20 12",
            @"local": @"M5 3L14 3L19 8L19 21L5 21Z",
            @"saver": @"M5 20L5 10M10 20L10 4M15 20L15 13M20 20L20 8",
            @"private": @"M3 3L21 21O12 12 4",
            // a song's and a page's menu
            @"add": @"M12 4L12 20M4 12L20 12",
            @"queue": @"M3 6L15 6M3 12L15 12M3 18L11 18M18 14L18 22M14 18L22 18",
            @"share": @"M12 3L12 15M7 8L12 3L17 8M5 12L5 21L19 21L19 12",
            @"radio": @"O12 12 3O12 12 8",
            @"artist": @"O12 8 4M4 21L4 18L20 18L20 21",
            @"album": @"O12 12 9O12 12 2",
            @"like": @"M12 20L4 12L4 8L7 5L10 5L12 7L14 5L17 5L20 8L20 12Z",
            @"hide": @"O12 12 8M6 6L18 18",
            @"remove": @"M5 12L19 12",
            @"download": @"M12 4L12 16M7 11L12 16L17 11M5 20L19 20",
            @"sleep": @"O12 13 8M12 13L12 8M12 13L16 13",
            @"credits": @"M5 4L19 4L19 20L5 20ZM8 9L16 9M8 13L16 13M8 17L13 17",
            @"report": @"M5 21L5 4L17 4L14 8L17 12L5 12",
            @"edit": @"M4 20L4 16L16 4L20 8L8 20Z",
            @"sort": @"M7 4L7 20M3 16L7 20L11 16M17 20L17 4M13 8L17 4L21 8",
            @"lyrics": @"M4 6L20 6M4 11L20 11M4 16L14 16",
            @"speed": @"O12 13 8M12 13L16 9",
        };
        by = @[
            @[@"collab", @"collab"], @[@"blend", @"blend"], @[@"jam", @"jam"], @[@"folder", @"folder"],
            @[@"add to queue", @"queue"], @[@"queue", @"queue"], @[@"add to", @"add"], @[@"share", @"share"],
            @[@"radio", @"radio"], @[@"go to artist", @"artist"], @[@"view artist", @"artist"], @[@"album", @"album"],
            @[@"liked songs", @"like"], @[@"like", @"like"], @[@"hide", @"hide"], @[@"exclude", @"hide"], @[@"remove", @"remove"],
            @[@"download", @"download"], @[@"sleep", @"sleep"], @[@"credits", @"credits"], @[@"report", @"report"],
            @[@"edit", @"edit"], @[@"sort", @"sort"], @[@"lyrics", @"lyrics"], @[@"speed", @"speed"], @[@"playlist", @"playlist"],
            @[@"account", @"account"], @[@"parent", @"parental"], @[@"content", @"content"], @[@"privacy", @"privacy"],
            @[@"playback", @"playback"], @[@"notif", @"notifications"], @[@"apps", @"apps"], @[@"data-saving", @"data"],
            @[@"offline", @"data"], @[@"quality", @"quality"], @[@"advert", @"advert"], @[@"about", @"about"],
            @[@"storage", @"storage"], @[@"local", @"local"], @[@"data saver", @"saver"], @[@"private", @"private"],
            @[@"artist", @"artist"],
        ];
    });
    NSString *low = name.lowercaseString;
    for (NSArray<NSString *> *pair in by) if ([low containsString:pair[0]]) return glyphs[pair[1]];
    return @"O12 12 3";   // the deck's reader takes no space before a letter
}

#pragma mark - the lines

@implementation SGRMenuLines
- (instancetype)init {
    if ((self = [super init])) {
        _frames = [NSMutableArray array];
        _names = [NSMutableArray array];
        _details = [NSMutableArray array];
        _on = [NSMutableIndexSet indexSet];
        _premium = [NSMutableIndexSet indexSet];
        _off = [NSMutableIndexSet indexSet];
    }
    return self;
}
- (void)add:(CGRect)frame name:(NSString *)name detail:(NSString *)detail on:(BOOL)on premium:(BOOL)premium {
    if (on) [_on addIndex:_frames.count];
    if (premium) [_premium addIndex:_frames.count];
    [_frames addObject:[NSValue valueWithCGRect:frame]];
    [_names addObject:name ?: @""];
    [_details addObject:detail ?: @""];
}
- (NSString *)sig {
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i = 0; i < _frames.count; i++)
        [s appendFormat:@"%@|%@|%@|%d%d|", NSStringFromCGRect(_frames[i].CGRectValue), _names[i], _details[i], [_on containsIndex:i], [_off containsIndex:i]];
    return s;
}
- (CGRect)span {
    CGRect all = CGRectNull;
    for (NSValue *f in _frames) all = CGRectUnion(all, f.CGRectValue);
    return all;
}
@end

#pragma mark - drawing

void SGRMenuDrawAmp(CGSize size, NSString *title, SGRMenuLines *lines, BOOL numbered, CGRect key, NSString *keyName, CGFloat bottom) {
    CGRect all = CGRectMake(0, 0, size.width, size.height);
    SGRDeckFill(all, SGRDeckChassis);
    SGRDeckWindow(CGRectMake(8, 4, size.width - 16, bottom - 4));
    SGRDeckCaption(CGRectMake(8, 6, size.width - 16, 22), title);
    CGRect span = lines.span;
    if (!CGRectIsNull(span)) SGRDeckLCD(CGRectMake(16, CGRectGetMinY(span) - 4, size.width - 32, span.size.height + 8));
    for (NSUInteger i = 0; i < lines.frames.count; i++) {
        CGRect row = lines.frames[i].CGRectValue;
        row.origin.x = 18;
        row.size.width = size.width - 36;
        BOOL on = [lines.on containsIndex:i], off = [lines.off containsIndex:i];
        SGRDeckTone ink = off ? SGRDeckFaint : on ? SGRDeckLime : SGRDeckWhite;
        if (i + 1 < lines.frames.count) SGRDeckFill(CGRectMake(row.origin.x, CGRectGetMaxY(row) - 1, row.size.width, 1), SGRDeckPanel);
        CGFloat x = row.origin.x + 12;
        if (numbered) {
            SGRDeckLight(CGPointMake(x, round(CGRectGetMidY(row) - 3)), on);
            x += 16;
            x += SGRDeckWrite([NSString stringWithFormat:@"%02lu.", (unsigned long)i + 1], CGRectMake(x, row.origin.y, 40, row.size.height), 11, 2, on ? SGRDeckAmber : SGRDeckGrey, NSTextAlignmentLeft) + 12;
        } else {
            SGRDeckDrawGlyph(SGRMenuGlyph(lines.names[i]), CGRectMake(x, row.origin.y, 22, row.size.height), 20, 2, off ? SGRDeckFaint : SGRDeckAmber);
            x += 34;
        }
        CGFloat end = CGRectGetMaxX(row) - 24;
        NSString *detail = lines.details[i];
        if (detail.length) {
            SGRDeckWrite(lines.names[i], CGRectMake(x, CGRectGetMidY(row) - 16, end - x, 16), 11, 2, ink, NSTextAlignmentLeft);
            SGRDeckWrite(detail, CGRectMake(x, CGRectGetMidY(row) + 2, end - x - ([lines.premium containsIndex:i] ? 76 : 0), 14), 8, 1.5, SGRDeckGrey, NSTextAlignmentLeft);
        } else {
            SGRDeckWrite(lines.names[i], CGRectMake(x, row.origin.y, end - x, row.size.height), 11, 2, ink, NSTextAlignmentLeft);
        }
        if ([lines.premium containsIndex:i]) {
            CGRect tag = CGRectMake(end - 70, CGRectGetMidY(row) + 1, 66, 14);
            [SGRDeckColor(SGRDeckAmber) setStroke];
            UIRectFrame(tag);
            SGRDeckWrite(@"Premium", tag, 8, 1.5, SGRDeckAmber, NSTextAlignmentCenter);
        }
        if (on) SGRDeckWrite(@"<", CGRectMake(end, row.origin.y, 16, row.size.height), 11, 0, SGRDeckLime, NSTextAlignmentCenter);
        else if (!numbered && !off) SGRDeckWrite(@"›", CGRectMake(end, row.origin.y, 16, row.size.height), 12, 0, SGRDeckGrey, NSTextAlignmentCenter);
    }
    if (!CGRectIsEmpty(key)) {
        SGRDeckKeyFace(key, NO);
        SGRDeckWrite(keyName, key, 10, 2, SGRDeckWhite, NSTextAlignmentCenter);
    }
}

void SGRMenuDrawTerm(CGSize size, NSString *title, NSString *hint, SGRMenuLines *lines, BOOL header, NSString *prompt, CGRect promptAt, CGFloat bottom) {
    SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
    CGFloat edge = SGRTermEdge();
    SGRTermPane(CGRectMake(12, 12, size.width - 24, bottom - 12), @":", title, hint);
    CGRect span = lines.span;
    if (header && !CGRectIsNull(span)) {
        CGRect bar = CGRectMake(12 + edge + 4, CGRectGetMinY(span) + 2, size.width - 24 - 2 * edge - 8, 22);
        SGRTermFill(bar, SGRTermBright);
        SGRTermWrite(@"#", CGRectMake(bar.origin.x + 10, bar.origin.y, 20, 22), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
        SGRTermWrite(@"kind", CGRectMake(bar.origin.x + 42, bar.origin.y, 100, 22), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
        SGRTermWrite(@"what it makes", CGRectMake(bar.origin.x, bar.origin.y, bar.size.width - 10, 22), 13, YES, SGRTermOnTop, NSTextAlignmentRight);
    }
    NSMutableSet<NSString *> *used = [NSMutableSet set];
    for (NSUInteger i = 0; i < lines.frames.count; i++) {
        CGRect row = lines.frames[i].CGRectValue;
        if (header && i == 0) row = CGRectMake(row.origin.x, row.origin.y + 24, row.size.width, row.size.height - 24);
        row.origin.x = 12 + edge + 4;
        row.size.width = size.width - 24 - 2 * edge - 8;
        CGFloat mid = CGRectGetMidY(row);
        BOOL on = [lines.on containsIndex:i], off = [lines.off containsIndex:i];
        if (on) SGRTermFill(CGRectInset(row, 0, 2), SGRTermRaised);
        // the row's letter: its name's first letter not taken yet
        NSString *name = lines.names[i].lowercaseString, *letter = @"";
        for (NSUInteger c = 0; c < name.length && !off; c++) {
            NSString *one = [name substringWithRange:NSMakeRange(c, 1)];
            if ([one rangeOfCharacterFromSet:NSCharacterSet.lowercaseLetterCharacterSet].location == NSNotFound || [used containsObject:one]) continue;
            letter = one;
            [used addObject:one];
            break;
        }
        SGRTermWrite(letter, CGRectMake(row.origin.x + 12, mid - 9, 20, 18), 13, YES, SGRTermHot, NSTextAlignmentLeft);
        NSString *shown = header ? SGRTermFolder(name) : name;
        CGFloat x = row.origin.x + 44, end = CGRectGetMaxX(row) - 10;
        NSString *detail = lines.details[i].lowercaseString;
        CGFloat said = detail.length ? MIN(SGRTermWidth(detail, 13, NO), (end - x) / 2) : 0;
        SGRTermWrite(shown, CGRectMake(x, mid - 9, end - x - said - 12, 18), 13, YES, off ? SGRTermFaint : on ? SGRTermHot : SGRTermBright, NSTextAlignmentLeft);
        if (detail.length) SGRTermWrite(detail, CGRectMake(end - said, mid - 9, said, 18), 13, NO, SGRTermDim, NSTextAlignmentRight);
        if ([lines.premium containsIndex:i]) {
            CGFloat w = SGRTermWidth(@"premium", 11, NO) + 8;
            CGRect tag = CGRectMake(end - said - 12 - w, mid - 8, w, 16);
            SGRTermFill(tag, SGRTermBright);
            SGRTermWrite(@"premium", tag, 11, NO, SGRTermOnTop, NSTextAlignmentCenter);
        }
        if (on) SGRTermWrite(@"*", CGRectMake(end - 14, mid - 9, 14, 18), 13, YES, SGRTermHot, NSTextAlignmentRight);
        if (header && i + 1 < lines.frames.count) SGRTermDots(row.origin.x, CGRectGetMaxY(row) - 1, row.size.width);
    }
    if (prompt && !CGRectIsEmpty(promptAt)) {
        CGFloat x = 12 + edge + 16;
        x += SGRTermWrite(@"$ ", CGRectMake(x, promptAt.origin.y, 20, promptAt.size.height), 13, NO, SGRTermDim, NSTextAlignmentLeft);
        x += SGRTermWrite(prompt, CGRectMake(x, promptAt.origin.y, size.width - x - 90, promptAt.size.height), 13, NO, SGRTermBright, NSTextAlignmentLeft);
        SGRTermFill(CGRectMake(x + 4, round(CGRectGetMidY(promptAt) - 7), 8, 15), SGRTermHot);
        CGFloat q = SGRTermWidth(@"q quit", 13, NO), r = size.width - 12 - edge - 16;
        SGRTermWrite(@"q", CGRectMake(r - q, promptAt.origin.y, 12, promptAt.size.height), 13, YES, SGRTermHot, NSTextAlignmentLeft);
        SGRTermWrite(@" quit", CGRectMake(r - q + SGRTermWidth(@"q", 13, YES), promptAt.origin.y, q, promptAt.size.height), 13, NO, SGRTermDim, NSTextAlignmentLeft);
    }
}

#pragma mark - the sheet

@interface SGRDeckSheet () <UIGestureRecognizerDelegate>
@end

@implementation SGRDeckSheet {
    UIView *_backdrop, *_panel, *_press;
    UIScrollView *_scroll;
    SGRTermCanvas *_canvas;
    SGRMenuLines *_lines;
    CGRect _key;
    CGFloat _height;
    BOOL _gone;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.accessibilityViewIsModal = YES;
    self.accessibilityIdentifier = @"SGR.DeckSheet";
    _backdrop = [UIView new];
    _backdrop.backgroundColor = [UIColor colorWithWhite:0 alpha:0.5];
    _backdrop.isAccessibilityElement = YES;
    _backdrop.accessibilityLabel = @"Close";
    _backdrop.accessibilityTraits = UIAccessibilityTraitButton;
    [_backdrop addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(cancelTapped)]];
    [self addSubview:_backdrop];
    _panel = [UIView new];
    [self addSubview:_panel];
    _scroll = [UIScrollView new];
    _scroll.showsVerticalScrollIndicator = NO;
    _scroll.alwaysBounceVertical = NO;
    _scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [_panel addSubview:_scroll];
    _canvas = [SGRTermCanvas new];
    _canvas.userInteractionEnabled = NO;
    [_scroll addSubview:_canvas];
    [_scroll addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];
    UIPanGestureRecognizer *pull = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pulled:)];
    pull.delegate = self;
    [_panel addGestureRecognizer:pull];
    return self;
}

// Rows laid out from the top of the sheet; returns where they end.
- (CGFloat)layOutRows:(CGFloat)width {
    BOOL isAmp = amp();
    _lines = [SGRMenuLines new];
    CGFloat y = isAmp ? 40 : 12 + SGRTermEdge() + 16;
    for (NSUInteger i = 0; i < self.names.count; i++) {
        NSString *detail = i < self.details.count ? self.details[i] : nil;
        CGFloat h = isAmp ? (detail.length ? 50 : 40) : 40;
        if (!isAmp && self.header && i == 0) h += 24;
        [_lines add:CGRectMake(0, y, width, h) name:self.names[i] detail:detail on:[self.on containsIndex:i] premium:[self.premium containsIndex:i]];
        if ([self.off containsIndex:i]) [_lines.off addIndex:i];
        y += h;
    }
    return y;
}

- (void)build {
    CGFloat W = self.bounds.size.width, safe = self.window.safeAreaInsets.bottom;
    BOOL isAmp = amp();
    CGFloat end = [self layOutRows:W], bottom;
    if (self.minHeight > 0) end = MAX(end, self.minHeight - (isAmp ? 64 : 42) - MAX(8, safe));
    if (isAmp) {
        _key = CGRectMake(16, end + 12, W - 32, 40);
        bottom = CGRectGetMaxY(_key) + 12;
    } else {
        _key = CGRectMake(0, end + 4, W, 30);
        bottom = CGRectGetMaxY(_key) + 8;
    }
    _height = bottom + MAX(8, safe);
    CGFloat shown = MIN(_height, self.bounds.size.height * 0.85);
    _backdrop.frame = self.bounds;
    _panel.frame = CGRectMake(0, self.bounds.size.height - shown, W, shown);
    _scroll.frame = _panel.bounds;
    _scroll.contentSize = CGSizeMake(W, _height);
    _canvas.frame = CGRectMake(0, 0, W, _height);
    SGRMenuLines *lines = _lines;
    CGRect key = _key;
    NSString *title = self.title ?: @"", *hint = self.hint, *prompt = self.prompt ?: @"";
    BOOL numbered = self.numbered, header = self.header;
    _canvas.draw = ^(CGSize size) {
        if (isAmp) SGRMenuDrawAmp(size, title, lines, numbered, key, @"Close", bottom);
        else SGRMenuDrawTerm(size, title, hint, lines, header, prompt, key, bottom);
    };
    [_canvas setNeedsDisplay];
    // one element a row, so VoiceOver reads and picks them; its double tap lands on the row as a tap
    NSMutableArray *elements = [NSMutableArray array];
    for (NSUInteger i = 0; i < lines.frames.count; i++) {
        UIAccessibilityElement *row = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:_scroll];
        row.accessibilityLabel = lines.details[i].length ? [NSString stringWithFormat:@"%@, %@", lines.names[i], lines.details[i]] : lines.names[i];
        row.accessibilityTraits = UIAccessibilityTraitButton | ([lines.on containsIndex:i] ? UIAccessibilityTraitSelected : 0)
                                | ([lines.off containsIndex:i] ? UIAccessibilityTraitNotEnabled : 0);
        row.accessibilityFrameInContainerSpace = lines.frames[i].CGRectValue;
        [elements addObject:row];
    }
    UIAccessibilityElement *close = [[UIAccessibilityElement alloc] initWithAccessibilityContainer:_scroll];
    close.accessibilityLabel = @"Close";
    close.accessibilityTraits = UIAccessibilityTraitButton;
    close.accessibilityFrameInContainerSpace = key;
    [elements addObject:close];
    _scroll.accessibilityElements = elements;
}

- (CGFloat)height {
    return _height;
}

- (void)showIn:(UIWindow *)window {
    if (self.superview) {
        [self build];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _scroll);
        return;
    }
    self.frame = window.bounds;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [window addSubview:self];
    [self build];
    _backdrop.alpha = 0;
    _panel.transform = CGAffineTransformMakeTranslation(0, _panel.bounds.size.height);
    SGRAnimate(SGRMotionFade, ^{ self->_backdrop.alpha = 1; }, nil);
    SGRAnimate(SGRMotionLayout, ^{ self->_panel.transform = CGAffineTransformIdentity; }, nil);
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _scroll);
}

- (void)leaveThen:(dispatch_block_t)then {
    if (_gone) return;
    _gone = YES;
    self.userInteractionEnabled = NO;
    CGFloat down = _panel.bounds.size.height;
    SGRAnimate(SGRMotionExit, ^{
        self->_backdrop.alpha = 0;
        self->_panel.transform = CGAffineTransformMakeTranslation(0, down);
    }, ^(BOOL finished) {
        [self removeFromSuperview];
    });
    // what it runs goes at once, under the sheet leaving: Spotify's next page does not wait for the slide
    if (then) then();
}

- (void)dismiss {
    [self leaveThen:nil];
}

- (void)cancelTapped {
    void (^cancel)(void) = self.cancel;
    [self leaveThen:^{ if (cancel) cancel(); }];
}

- (void)tapped:(UITapGestureRecognizer *)tap {
    CGPoint at = [tap locationInView:_canvas];
    if (CGRectContainsPoint(CGRectInset(_key, 0, -4), at)) {
        [self flash:_key then:^{ [self cancelTapped]; }];
        return;
    }
    for (NSUInteger i = 0; i < _lines.frames.count; i++) {
        CGRect row = _lines.frames[i].CGRectValue;
        if (!CGRectContainsPoint(row, at)) continue;
        if ([_lines.off containsIndex:i]) return;
        void (^pick)(NSUInteger) = self.pick;
        [self flash:CGRectInset(row, amp() ? 18 : 12 + SGRTermEdge() + 4, 1) then:^{
            [self leaveThen:^{ if (pick) pick(i); }];
        }];
        return;
    }
}

// The row pressed, lit for a moment, as a key goes down.
- (void)flash:(CGRect)rect then:(dispatch_block_t)then {
    self.userInteractionEnabled = NO;
    if (!_press) {
        _press = [UIView new];
        _press.userInteractionEnabled = NO;
        [_scroll addSubview:_press];
    }
    _press.backgroundColor = amp() ? [SGRDeckColor(SGRDeckAmber) colorWithAlphaComponent:0.3] : [SGRTermColor(SGRTermHot) colorWithAlphaComponent:0.25];
    _press.frame = rect;
    _press.alpha = 1;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.09 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        self.userInteractionEnabled = YES;
        then();
    });
}

#pragma mark swipe down

- (BOOL)gestureRecognizerShouldBegin:(UIPanGestureRecognizer *)pull {
    CGPoint v = [pull velocityInView:self];
    return v.y > fabs(v.x) && _scroll.contentOffset.y <= 0;
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)one shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}
- (void)pulled:(UIPanGestureRecognizer *)pull {
    CGFloat dy = MAX(0, [pull translationInView:self].y);
    switch (pull.state) {
        case UIGestureRecognizerStateChanged:
            if (_scroll.contentOffset.y > 0) dy = 0;
            _scroll.contentOffset = CGPointZero;
            _panel.transform = CGAffineTransformMakeTranslation(0, dy);
            break;
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
            if (dy > 90 || [pull velocityInView:self].y > 900) [self cancelTapped];
            else SGRAnimate(SGRMotionRespond, ^{ self->_panel.transform = CGAffineTransformIdentity; }, nil);
            break;
        default:
            break;
    }
}

@end
