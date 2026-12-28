// Lucid's Listening stats, to the concept the owner approved on 2026-12-28 (docs/concepts/lucid/stats.html, 390x844): the
// side menu's seven bars grown to the page's one control. A bar tapped makes the time, the songs, the artists and the hours
// its own; tapped again the whole period is back. A song's hairline is its meter, as the now playing bar's is.
//
// The numbers are Shared/ListeningStats' own. They are added up off the main thread from a copy of the log, once for each
// thing chosen, and kept until the log changes. Main thread only but for that.
#import "Core/SGCore.h"
#import "Core/SGSmooth.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/ListeningStats/Recap.h"
#import "Shared/ListeningStats/SGPlayLog.h"
#import "Shared/Player/PlayerState.h"
#import "SGRLucid.h"

typedef NS_ENUM(NSInteger, SGRSpan) { SGRSpanWeek, SGRSpanMonth, SGRSpanYear, SGRSpanAll };
static const CGFloat kSide = 24, kBars = 154;
static const NSUInteger kFew = 5, kMany = 25;

static UIColor *white(CGFloat alpha) { return [UIColor colorWithWhite:1 alpha:alpha]; }
static UIColor *quiet(void) { return white(0.62); }

static NSString *spoken(int64_t ms) {
    int64_t minutes = ms / 60000;
    if (minutes < 60) return [NSString stringWithFormat:@"%lld min", minutes];
    return [NSString stringWithFormat:@"%@ h %lld min", [NSNumberFormatter localizedStringFromNumber:@(minutes / 60) numberStyle:NSNumberFormatterDecimalStyle], minutes % 60];
}

static NSString *dated(NSDate *date, NSString *template) {
    static NSMutableDictionary<NSString *, NSDateFormatter *> *kept;   // one costs a millisecond or more to make
    if (!kept) kept = [NSMutableDictionary dictionary];
    NSDateFormatter *format = kept[template];
    if (!format) {
        format = kept[template] = [NSDateFormatter new];
        [format setLocalizedDateFormatFromTemplate:template];
    }
    return [format stringFromDate:date];
}

#pragma mark - the numbers

// One period cut into its bars.
@interface SGRStatsSpan : NSObject
@property (nonatomic) SGRSpan kind;
@property (nonatomic) NSArray<NSDate *> *edges;            // one more than there are bars
@property (nonatomic) NSArray<NSString *> *names, *marks;  // a bar's name in full, and what stands under it
@property (nonatomic) NSArray<NSNumber *> *ms;
@property (nonatomic) int64_t total, before, first;        // before: the same length earlier, -1 where the log does not reach
@end
@implementation SGRStatsSpan
- (NSInteger)busiest {
    NSInteger best = 0;
    for (NSInteger i = 1; i < (NSInteger)self.ms.count; i++) if (self.ms[i].longLongValue > self.ms[best].longLongValue) best = i;
    return best;
}
@end

// What stands under the bars, for a bar or for all of them.
@interface SGRStatsPart : NSObject
@property (nonatomic) SGStats *stats;
@property (nonatomic) NSArray<NSNumber *> *hours;
@property (nonatomic) NSDictionary<NSString *, NSString *> *uris;
@end
@implementation SGRStatsPart
@end

static int64_t seconds(NSDate *date) { return (int64_t)date.timeIntervalSince1970; }

static SGRStatsSpan *spanOf(NSArray<SGPlay *> *plays, SGRSpan kind) {
    SGRStatsSpan *span = [SGRStatsSpan new];
    span.kind = kind;
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDate *now = NSDate.date, *today = [calendar startOfDayForDate:now];
    int64_t first = INT64_MAX;
    for (SGPlay *play in plays) first = MIN(first, play.end);
    span.first = plays.count ? first : seconds(now);
    NSDate *began = [NSDate dateWithTimeIntervalSince1970:span.first];
    NSCalendarUnit unit = NSCalendarUnitDay;
    NSInteger count = kind == SGRSpanWeek ? 7 : 30;
    if (kind == SGRSpanYear) unit = NSCalendarUnitMonth, count = 12;
    if (kind == SGRSpanAll) {
        NSInteger years = [calendar component:NSCalendarUnitYear fromDate:now] - [calendar component:NSCalendarUnitYear fromDate:began] + 1;
        // a log that began this year is told in months: one bar says nothing
        if (years > 1) unit = NSCalendarUnitYear, count = MIN(20, years);
        else unit = NSCalendarUnitMonth, count = MAX(1, [calendar component:NSCalendarUnitMonth fromDate:now] - [calendar component:NSCalendarUnitMonth fromDate:began] + 1);
        if (count == 1) unit = NSCalendarUnitDay, count = MAX(7, [calendar component:NSCalendarUnitDay fromDate:now]);
    }
    NSDate *last = today;
    if (unit != NSCalendarUnitDay) [calendar rangeOfUnit:unit startDate:&last interval:NULL forDate:now];
    NSMutableArray *edges = [NSMutableArray array], *names = [NSMutableArray array], *marks = [NSMutableArray array], *ms = [NSMutableArray array];
    for (NSInteger i = 0; i <= count; i++) [edges addObject:[calendar dateByAddingUnit:unit value:i - count + 1 toDate:last options:0]];
    for (NSInteger i = 0; i < count; i++) {
        NSDate *at = edges[i];
        BOOL isToday = unit == NSCalendarUnitDay && i == count - 1;
        NSString *name = nil, *mark = @"";
        if (unit == NSCalendarUnitYear) name = mark = dated(at, @"y");
        else if (unit == NSCalendarUnitMonth) {
            name = dated(at, @"LLLL");
            mark = count > 6 ? dated(at, @"LLLLL") : dated(at, @"LLL");
        } else if (kind == SGRSpanWeek) {
            name = isToday ? @"Today" : dated(at, @"EEEE");
            mark = dated(at, @"EEEEE");
        } else {
            name = isToday ? @"Today" : dated(at, @"MMMMd");
            if (isToday || (i % 7 == 0 && i < count - 3)) mark = isToday ? @"Today" : dated(at, @"MMMd");
        }
        [names addObject:name];
        [marks addObject:mark];
    }
    int64_t *sums = calloc((size_t)count, sizeof(int64_t)), *starts = calloc((size_t)count + 1, sizeof(int64_t)), before = 0;
    for (NSInteger i = 0; i <= count; i++) starts[i] = seconds(edges[i]);
    int64_t earlier = seconds([calendar dateByAddingUnit:unit value:-count toDate:edges[0] options:0]);
    for (SGPlay *play in plays) {
        if (play.end < starts[0]) {
            if (play.end >= earlier) before += play.ms;
            continue;
        }
        for (NSInteger i = count - 1; i >= 0; i--) if (play.end >= starts[i]) {
            if (play.end < starts[i + 1]) sums[i] += play.ms;
            break;
        }
    }
    for (NSInteger i = 0; i < count; i++) {
        [ms addObject:@(sums[i])];
        span.total += sums[i];
    }
    free(sums);
    free(starts);
    // only where the whole of it was written down: a log two days old had no "week before"
    span.before = kind != SGRSpanAll && plays.count && first < earlier + 86400 ? before : -1;
    span.edges = edges;
    span.names = names;
    span.marks = marks;
    span.ms = ms;
    return span;
}

static NSString *songKey(NSString *title, NSString *artist) { return [NSString stringWithFormat:@"%@\n%@", title.lowercaseString, artist.lowercaseString]; }
static NSString *albumKey(NSString *album, NSString *artist) { return [NSString stringWithFormat:@"%@\r%@", album.lowercaseString, artist.lowercaseString]; }

static SGRStatsPart *partOf(NSArray<SGPlay *> *plays, int64_t since, int64_t until) {
    SGRStatsPart *part = [SGRStatsPart new];
    part.stats = SGStatsBetween(plays, since, until, kMany);
    NSCalendar *calendar = NSCalendar.currentCalendar;
    int64_t hours[24] = {0};
    NSMutableDictionary<NSString *, NSString *> *uris = [NSMutableDictionary dictionary];
    for (SGPlay *play in plays) {
        BOOL in = play.end >= since && play.end < until;
        if (in) hours[[calendar component:NSCalendarUnitHour fromDate:[NSDate dateWithTimeIntervalSince1970:play.end - play.ms / 1000]]] += play.ms;
        // a song imported without its address takes it from any play of it that has one
        if (!play.uri.length) continue;
        uris[songKey(play.title, play.artist)] = play.uri;
        if (play.album.length) uris[albumKey(play.album, play.artist)] = play.uri;
        if (in || !uris[play.artist.lowercaseString]) uris[play.artist.lowercaseString] = play.uri;
    }
    // an artist's picture is the cover of their song that was played most
    for (SGStatEntry *track in part.stats.tracks.reverseObjectEnumerator) {
        NSString *uri = uris[songKey(track.name, track.detail)];
        if (uri) uris[track.detail.lowercaseString] = uri;
    }
    NSMutableArray *boxed = [NSMutableArray array];
    for (NSInteger h = 0; h < 24; h++) [boxed addObject:@(hours[h])];
    part.hours = boxed;
    part.uris = uris;
    return part;
}

#pragma mark - parts

static UILabel *label(NSString *text, UIFont *font, UIColor *colour) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = font;
    label.textColor = colour;
    return label;
}

// Something to tap that dims under the finger.
@interface SGRStatsKey : UIControl
@property (nonatomic, copy) void (^onTap)(void);
@end
@implementation SGRStatsKey
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    [self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)tapped { if (self.onTap) self.onTap(); }
- (BOOL)accessibilityActivate { [self tapped]; return YES; }
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event { return [super hitTest:point withEvent:event] ? self : nil; }
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    for (UIView *view in self.subviews) view.alpha = highlighted ? 0.6 : 1;
}
@end

// One bar and what stands under it. The whole column takes the touch.
@interface SGRStatsBar : SGRStatsKey
@property (nonatomic, strong) UIView *bar;
@property (nonatomic, strong) UILabel *mark;
@end
@implementation SGRStatsBar
- (void)setHighlighted:(BOOL)highlighted { }
@end

static UIImageView *symbolView(NSString *name, CGFloat size) {
    UIImageView *view = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightRegular]]];
    view.tintColor = UIColor.whiteColor;
    view.contentMode = UIViewContentModeCenter;
    return view;
}

// A cover, or its first letter until one comes (an imported song may have none).
static UIImageView *coverOf(NSString *name, NSString *uri, CGRect frame, CGFloat corner) {
    UIImageView *view = [[UIImageView alloc] initWithFrame:frame];
    view.contentMode = UIViewContentModeScaleAspectFill;
    view.clipsToBounds = YES;
    view.layer.cornerRadius = corner;
    view.layer.cornerCurve = corner * 2 >= frame.size.width ? kCACornerCurveCircular : kCACornerCurveContinuous;
    view.backgroundColor = white(0.12);
    UILabel *letter = label(name.length ? [name substringWithRange:[name rangeOfComposedCharacterSequenceAtIndex:0]].localizedUppercaseString : @"",
                            SGRLucidFont(frame.size.width * 0.4, UIFontWeightSemibold), white(0.5));
    letter.frame = view.bounds;
    letter.textAlignment = NSTextAlignmentCenter;
    [view addSubview:letter];
    __block BOOL now = YES;
    __weak UIImageView *weakView = view;
    __weak UILabel *weakLetter = letter;
    SGTrackCover(uri, ^(UIImage *image) {
        weakLetter.hidden = YES;
        weakView.image = image;
        if (now) return;
        CATransition *fade = [CATransition animation];
        fade.duration = 0.25;
        [weakView.layer addAnimation:fade forKey:@"cover"];
    });
    now = NO;
    return view;
}

#pragma mark - the sheet

// What ⋯ opens: one card over the now playing bar, as Create and Devices are (docs/concepts/lucid/sheets.html).
@interface SGRStatsSheet : UIView
- (void)close;
@end
@implementation SGRStatsSheet {
    UIView *_veil, *_card;
}
- (SGRStatsKey *)row:(NSString *)symbol title:(NSString *)title note:(NSString *)note at:(CGFloat)y width:(CGFloat)W {
    SGRStatsKey *row = [[SGRStatsKey alloc] initWithFrame:CGRectMake(0, y, W, 62)];
    UIImageView *icon = symbolView(symbol, 19);
    icon.frame = CGRectMake(kSide, 0, 24, 62);
    UILabel *name = label(title, SGRLucidFont(17, UIFontWeightSemibold), UIColor.whiteColor), *under = label(note, SGRLucidFont(13, UIFontWeightMedium), quiet());
    name.frame = CGRectMake(64, 11, W - 64 - kSide, 21);
    under.frame = CGRectMake(64, 34, W - 64 - kSide, 17);
    for (UIView *view in @[icon, name, under]) [row addSubview:view];
    row.accessibilityLabel = title;
    row.accessibilityHint = note;
    [_card addSubview:row];
    return row;
}
- (instancetype)initWithFrame:(CGRect)frame foot:(CGFloat)foot {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = @"SGR.LucidStatsSheet";
    self.accessibilityViewIsModal = YES;
    _veil = [[UIView alloc] initWithFrame:self.bounds];
    _veil.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
    _veil.alpha = 0;
    [_veil addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];
    [self addSubview:_veil];
    CGFloat W = frame.size.width - 20, tall = 56 + 3 * 62 + 10;
    _card = [[UIView alloc] initWithFrame:CGRectMake(10, frame.size.height - foot - 10 - tall, W, tall)];
    // the playing song's light, darkened, as Lucid's menus stand on it (LucidMenu.m); a plain dark colour goes black with AMOLED
    UIImageView *face = [[UIImageView alloc] initWithFrame:_card.bounds];
    face.contentMode = UIViewContentModeScaleAspectFill;
    face.image = SGRLucidNoArt().light;
    UIView *dark = [[UIView alloc] initWithFrame:_card.bounds];
    dark.backgroundColor = [UIColor colorWithWhite:0.02 alpha:0.45];
    [_card addSubview:face];
    [_card addSubview:dark];
    __weak UIImageView *weakFace = face;
    if (SGPlayerState().track) SGRLucidLoadArt(SGPlayerState().track, ^(SGRLucidArt *art) { weakFace.image = art.light; });
    _card.layer.cornerRadius = 30;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    _card.layer.borderWidth = 0.5;
    _card.layer.borderColor = white(0.19).CGColor;
    _card.clipsToBounds = YES;
    [self addSubview:_card];
    UIView *grab = [[UIView alloc] initWithFrame:CGRectMake((W - 36) / 2, 8, 36, 5)];
    grab.backgroundColor = white(0.33);
    grab.layer.cornerRadius = 2.5;
    [_card addSubview:grab];
    UILabel *head = label(@"Listening stats", SGRLucidTitleFont(22), UIColor.whiteColor);
    head.frame = CGRectMake(kSide, 22, W - 2 * kSide, 28);
    [_card addSubview:head];
    __weak SGRStatsSheet *weakSelf = self;
    SGRStatsKey *record = [self row:@"record.circle" title:@"Record plays" note:@"Kept on this phone only" at:56 width:W];
    // drawn, not the system's: from iOS 26 its knob stays white whatever it is given, and is lost on a white track
    UIView *track = [[UIView alloc] initWithFrame:CGRectMake(W - kSide - 50, 16, 50, 30)], *knob = [[UIView alloc] initWithFrame:CGRectMake(3, 3, 24, 24)];
    track.layer.cornerRadius = 15;
    knob.layer.cornerRadius = 12;
    [track addSubview:knob];
    [record addSubview:track];
    __weak SGRStatsKey *weakRecord = record;
    void (^stand)(BOOL) = ^(BOOL on) {
        track.backgroundColor = white(on ? 1 : 0.2);
        knob.backgroundColor = on ? [UIColor colorWithRed:0.09 green:0.09 blue:0.11 alpha:1] : UIColor.whiteColor;
        knob.frame = CGRectMake(on ? 23 : 3, 3, 24, 24);
        weakRecord.accessibilityValue = on ? @"On" : @"Off";
    };
    stand(SGEnabled(SGKeyListeningStats));
    record.onTap = ^{
        BOOL on = !SGEnabled(SGKeyListeningStats);
        [NSUserDefaults.standardUserDefaults setBool:on forKey:SGKeyListeningStats];
        [UIView animateWithDuration:0.22 animations:^{ stand(on); }];
    };
    [self row:@"square.and.arrow.down" title:@"Import your history" note:@"The files or zip from Spotify's data export" at:118 width:W].onTap = ^{
        [weakSelf close];
        SGStatsPickExport();
    };
    [self row:@"trash" title:@"Erase everything" note:@"Asks first. Spotify's own history stays" at:180 width:W].onTap = ^{
        [weakSelf close];
        SGStatsConfirmErase();
    };
    for (NSInteger i = 1; i < 3; i++) {
        UIView *line = [[UIView alloc] initWithFrame:CGRectMake(64, 56 + 62 * i, W - 64, 0.5)];
        line.backgroundColor = white(0.12);
        [_card addSubview:line];
    }
    [_card addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pulled:)]];
    return self;
}
- (void)open {
    if (UIAccessibilityIsReduceMotionEnabled()) _card.alpha = 0;
    else _card.transform = CGAffineTransformMakeTranslation(0, _card.bounds.size.height + 60);
    SGSmooth(0.45, @"stats sheet");
    [UIView animateWithDuration:0.45 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self->_veil.alpha = 1;
        self->_card.alpha = 1;
        self->_card.transform = CGAffineTransformIdentity;
    } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _card);
}
- (void)close {
    self.userInteractionEnabled = NO;
    CGFloat away = self.bounds.size.height - _card.center.y + _card.bounds.size.height;
    [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self->_veil.alpha = 0;
        if (UIAccessibilityIsReduceMotionEnabled()) self->_card.alpha = 0;
        else self->_card.transform = CGAffineTransformMakeTranslation(0, away);
    } completion:^(BOOL finished) { [self removeFromSuperview]; }];
}
- (BOOL)accessibilityPerformEscape { [self close]; return YES; }
- (void)pulled:(UIPanGestureRecognizer *)pan {
    CGFloat down = [pan translationInView:self].y, speed = [pan velocityInView:self].y;
    if (pan.state == UIGestureRecognizerStateChanged) _card.transform = CGAffineTransformMakeTranslation(0, down > 0 ? down : down * 0.15);
    else if (pan.state == UIGestureRecognizerStateEnded && (down > 80 || speed > 600)) [self close];
    else if (pan.state >= UIGestureRecognizerStateEnded) [UIView animateWithDuration:0.3 animations:^{ self->_card.transform = CGAffineTransformIdentity; }];
}
@end

#pragma mark - the page

@interface SGRLucidStats : SGPage
@end

@implementation SGRLucidStats {
    UIView *_body, *_bars, *_under;
    NSArray<SGRStatsKey *> *_words;
    UILabel *_big, *_note, *_playName;
    UIFont *_bigFont, *_bigUnit;
    SGRSpan _kind;
    NSInteger _day;               // the bar chosen, -1 for all of them
    BOOL _many;
    NSArray<SGPlay *> *_plays;    // a copy, for the adding up
    NSMutableDictionary<NSNumber *, SGRStatsSpan *> *_spans;
    NSMutableDictionary<NSString *, SGRStatsPart *> *_parts;
    NSInteger _turn;              // an answer that comes late is another choice's
    CADisplayLink *_count;
    int64_t _from, _to, _shown;   // minutes
    CFTimeInterval _began;
    CGFloat _wide, _top;
    __weak SGRStatsSheet *_sheet;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    self.title = @"Listening stats";
    _day = -1;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.showsVerticalScrollIndicator = NO;
    self.tableView.accessibilityIdentifier = @"SGR.LucidStats";
    UIBarButtonItem *more = [[UIBarButtonItem alloc] initWithImage:[[UIImage systemImageNamed:@"ellipsis"] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal] style:UIBarButtonItemStylePlain target:self action:@selector(more)];
    more.accessibilityLabel = @"More";
    self.navigationItem.rightBarButtonItem = more;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(again) name:SGListeningLogChanged object:nil];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (_plays && _plays.count == SGListeningLog().plays.count) return;
    [self again];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_sheet close];
    [_count invalidate];
    _count = nil;
    [self write:_to];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGInsetForBars(self.tableView);
    CGFloat W = self.tableView.bounds.size.width;
    if (W > 0 && _plays && fabs(W - _wide) > 0.5) [self build];
}

// What scrolls up goes out under the title rather than through it. Nothing is masked while the page stands at its top.
- (void)scrollViewDidScroll:(UIScrollView *)scroll {
    if (scroll != self.tableView || !_body) return;
    CGFloat head = scroll.adjustedContentInset.top, past = scroll.contentOffset.y + head;
    if (past < 1) {
        if (_body.layer.mask) _body.layer.mask = nil;
        return;
    }
    CAGradientLayer *mask = (CAGradientLayer *)_body.layer.mask;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!mask) {
        mask = [CAGradientLayer layer];
        mask.colors = @[(id)UIColor.clearColor.CGColor, (id)UIColor.clearColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor];
        _body.layer.mask = mask;
    }
    CGFloat H = MAX(1, scroll.bounds.size.height);
    mask.frame = CGRectMake(0, scroll.contentOffset.y, _wide, H);
    mask.locations = @[@0, @(MAX(0, head - 14) / H), @((head + 10) / H), @1];
    [CATransaction commit];
}

- (void)again { [self showPlays:[SGListeningLog().plays copy]]; }

// Diagnostics/Probe.m shows made-up ones with it.
- (void)showPlays:(NSArray<SGPlay *> *)plays {
    _plays = plays;
    _spans = [NSMutableDictionary dictionary];
    _parts = [NSMutableDictionary dictionary];
    if (self.tableView.bounds.size.width > 0) [self build];
}

- (SGRStatsSpan *)span {
    if (!_spans[@(_kind)]) _spans[@(_kind)] = spanOf(_plays, _kind);
    return _spans[@(_kind)];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return 0; }

- (void)more {
    UIView *host = self.navigationController.view ?: self.view.superview;
    if (_sheet || !host) return;
    UITableView *table = self.tableView;
    SGRStatsSheet *sheet = [[SGRStatsSheet alloc] initWithFrame:host.bounds foot:table.contentInset.bottom + table.safeAreaInsets.bottom - 10];
    [host addSubview:sheet];
    _sheet = sheet;
    [sheet open];
}

#pragma mark building

- (UILabel *)put:(NSString *)text font:(UIFont *)font colour:(UIColor *)colour at:(CGRect)frame in:(UIView *)host {
    UILabel *made = label(text, font, colour);
    made.frame = frame;
    [host addSubview:made];
    return made;
}

- (void)line:(CGFloat)y from:(CGFloat)x width:(CGFloat)width in:(UIView *)host {
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(x, y, width, 0.5)];
    line.backgroundColor = white(0.13);
    [host addSubview:line];
}

- (SGRStatsKey *)strip:(CGFloat)y title:(NSString *)title note:(NSString *)note symbol:(NSString *)symbol leading:(BOOL)leading in:(UIView *)host {
    CGFloat W = _wide - 2 * kSide, x = leading ? 38 : 0;
    SGRStatsKey *key = [[SGRStatsKey alloc] initWithFrame:CGRectMake(kSide, y, W, 64)];
    UILabel *name = [self put:title font:SGRLucidFont(17, UIFontWeightSemibold) colour:UIColor.whiteColor at:CGRectMake(x, 12, W - 44, 21) in:key];
    [self put:note font:SGRLucidFont(13, UIFontWeightMedium) colour:quiet() at:CGRectMake(x, 34, W - 44, 17) in:key];
    UIImageView *icon = symbolView(symbol, leading ? 19 : 25);
    icon.frame = CGRectMake(leading ? 0 : W - 30, 0, leading ? 24 : 30, 64);
    [key addSubview:icon];
    key.accessibilityLabel = title;
    key.accessibilityHint = note;
    [host addSubview:key];
    [self line:y from:kSide width:W in:host];
    [self line:y + 64 from:kSide width:W in:host];
    if (!leading) _playName = name;
    return key;
}

- (void)build {
    _wide = self.tableView.bounds.size.width;
    _bigFont = SGRLucidFont(68, UIFontWeightHeavy);
    _bigUnit = SGRLucidFont(30, UIFontWeightBold);
    [_count invalidate];
    _count = nil;
    _body = [UIView new];
    CGFloat W = _wide - 2 * kSide;
    BOOL empty = !_plays.count;
    _big = [self put:nil font:_bigFont colour:UIColor.whiteColor at:CGRectMake(kSide, 60, W, 72) in:_body];
    _big.adjustsFontSizeToFitWidth = YES;
    _big.minimumScaleFactor = 0.5;
    _bars = [[UIView alloc] initWithFrame:CGRectMake(kSide, 174, W, 178)];
    [_body addSubview:_bars];
    if (empty) {
        _words = nil;
        _under = nil;
        _kind = SGRSpanWeek;
        _day = -1;
        _shown = _to = 0;
        [self write:0];
        [self dealBars];
        [self put:@"It starts with your next song" font:SGRLucidTitleFont(20) colour:UIColor.whiteColor at:CGRectMake(kSide, 380, W, 26) in:_body];
        UILabel *says = [self put:SGEnabled(SGKeyListeningStats) ? @"A song counts once it has played for 30 seconds. Everything stays on this phone." : @"Record plays is off. Turn it on under ⋯ and your songs count from then on."
                             font:SGRLucidFont(16, UIFontWeightMedium) colour:quiet() at:CGRectMake(kSide, 414, W, 0) in:_body];
        says.numberOfLines = 0;
        CGFloat tall = ceil([says sizeThatFits:CGSizeMake(W, 400)].height);
        says.frame = CGRectMake(kSide, 414, W, tall);
        [self strip:414 + tall + 22 title:SGStatsImporting() ? @"Importing…" : @"Bring your past with you" note:@"Import the history Spotify sends you" symbol:@"square.and.arrow.down" leading:YES in:_body].onTap = ^{ SGStatsPickExport(); };
        [self tall:414 + tall + 22 + 90];
        return;
    }
    NSMutableArray *words = [NSMutableArray array];
    CGFloat x = kSide;
    NSArray<NSString *> *names = @[@"Week", @"Month", @"Year", @"All time"];
    __weak SGRLucidStats *weakSelf = self;
    for (NSInteger i = 0; i < 4; i++) {
        UILabel *word = label(names[i], SGRLucidFont(16, UIFontWeightSemibold), UIColor.whiteColor);
        CGFloat wide = ceil([word sizeThatFits:CGSizeMake(200, 32)].width);
        SGRStatsKey *key = [[SGRStatsKey alloc] initWithFrame:CGRectMake(x - 11, 8, wide + 22, 44)];
        word.frame = CGRectMake(11, 0, wide, 44);
        [key addSubview:word];
        key.accessibilityLabel = names[i];
        key.onTap = ^{ [weakSelf choose:(SGRSpan)i]; };
        [_body addSubview:key];
        [words addObject:key];
        x += wide + 22;
    }
    _words = words;
    _note = [self put:nil font:SGRLucidFont(15, UIFontWeightMedium) colour:quiet() at:CGRectMake(kSide, 136, W, 20) in:_body];
    [self strip:374 title:@"" note:@"Your minutes, artist, songs and hour as a story" symbol:@"play.fill" leading:NO in:_body].onTap = ^{ [weakSelf recap]; };
    _under = [[UIView alloc] initWithFrame:CGRectMake(0, 438, _wide, 400)];
    [_body addSubview:_under];
    _shown = self.span.total / 60000;
    [self tall:438 + 400];
    [self dealBars];
    [self show];
}

- (void)tall:(CGFloat)tall {
    _body.frame = CGRectMake(0, 0, _wide, tall);
    self.tableView.tableHeaderView = _body;
}

- (void)recap {
    NSArray *names = @[@"Past week", @"Past month", @"Past year", @"All time"];
    SGRecapShow(names[_kind], _kind == SGRSpanAll ? 0 : seconds(self.span.edges[0]));
}

- (void)choose:(SGRSpan)kind {
    if (kind == _kind && _day < 0) return;
    BOOL other = kind != _kind;
    _kind = kind;
    _day = -1;
    if (other) [self dealBars];
    [self show];
}

- (void)pick:(NSInteger)bar {
    _day = _day == bar ? -1 : bar;
    [[UISelectionFeedbackGenerator new] selectionChanged];
    [self show];
}

- (void)dealBars {
    for (UIView *view in _bars.subviews) [view removeFromSuperview];
    SGRStatsSpan *span = self.span;
    NSInteger count = (NSInteger)span.ms.count;
    CGFloat each = _bars.bounds.size.width / count, thick = count <= 6 ? MIN(44, each * 0.52) : count <= 7 ? 26 : count <= 12 ? 16 : count <= 20 ? 10 : 7;
    __weak SGRLucidStats *weakSelf = self;
    for (NSInteger i = 0; i < count; i++) {
        SGRStatsBar *column = [[SGRStatsBar alloc] initWithFrame:CGRectMake(each * i, 0, each, 178)];
        column.bar = [[UIView alloc] initWithFrame:CGRectMake((each - thick) / 2, 155 - thick, thick, thick)];
        column.bar.layer.cornerRadius = thick / 2;
        column.bar.backgroundColor = white(_plays.count ? 0.23 : 0.14);
        column.mark = label(span.marks[i], SGRLucidFont(12, UIFontWeightMedium), quiet());
        [column.mark sizeToFit];
        CGFloat wide = ceil(column.mark.bounds.size.width), x = (each - wide) / 2;
        // a date is wider than its day: the first and the last keep inside the page's edges
        x = MAX(x, -each * i);
        x = MIN(x, _bars.bounds.size.width - each * i - wide);
        column.mark.frame = CGRectMake(x, 164, wide, 14);
        [column addSubview:column.bar];
        [column addSubview:column.mark];
        column.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", span.names[i], spoken(span.ms[i].longLongValue)];
        if (_plays.count) column.onTap = ^{ [weakSelf pick:i]; };
        else column.isAccessibilityElement = NO;
        [_bars addSubview:column];
    }
}

#pragma mark showing

- (void)write:(int64_t)minutes {
    if (!_big) return;
    _shown = minutes;
    NSMutableAttributedString *text = [NSMutableAttributedString new];
    void (^add)(NSString *, NSString *) = ^(NSString *number, NSString *unit) {
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:number attributes:@{NSFontAttributeName : self->_bigFont, NSKernAttributeName : @(-3), NSForegroundColorAttributeName : UIColor.whiteColor}]];
        [text addAttribute:NSKernAttributeName value:@0 range:NSMakeRange(text.length - 1, 1)];   // the last digit keeps its room
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\u200A" stringByAppendingString:unit] attributes:@{NSFontAttributeName : self->_bigUnit, NSKernAttributeName : @(-0.8), NSForegroundColorAttributeName : quiet()}]];
    };
    if (minutes >= 60) add([NSNumberFormatter localizedStringFromNumber:@(minutes / 60) numberStyle:NSNumberFormatterDecimalStyle], @"h ");
    add(@(minutes % 60).stringValue, @"min");
    _big.attributedText = text;
    _big.accessibilityLabel = spoken(_to * 60000);
}

- (void)countTo:(int64_t)minutes {
    [_count invalidate];
    _count = nil;
    _from = _shown;
    _to = minutes;
    if (_from == _to || UIAccessibilityIsReduceMotionEnabled() || !self.view.window) {
        [self write:_to];
        return;
    }
    _began = CACurrentMediaTime();
    _count = [CADisplayLink displayLinkWithTarget:self selector:@selector(counting)];
    [_count addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)counting {
    double p = MIN(1, (CACurrentMediaTime() - _began) / 0.45), eased = 1 - pow(1 - p, 3);
    int64_t now = p >= 1 ? _to : _from + llround((double)(_to - _from) * eased);
    if (now != _shown) [self write:now];
    if (p < 1) return;
    [_count invalidate];
    _count = nil;
}

- (NSAttributedString *)noteFor:(SGRStatsSpan *)span {
    NSString *strong = nil, *before = @"", *after = @"";
    int64_t ms = _day < 0 ? span.total : span.ms[_day].longLongValue;
    if (_day >= 0) {
        strong = span.names[_day];
        NSArray *of = @[@"the week", @"the month", @"the year", @"all of it"];
        if (span.total > 0) after = [NSString stringWithFormat:@" \u00B7 %lld%% of %@", llround(100.0 * ms / span.total), of[_kind]];
    } else if (_kind == SGRSpanAll) {
        before = @"Since ";
        strong = dated([NSDate dateWithTimeIntervalSince1970:span.first], @"MMMMy");
    } else if (span.total < 60000) {
        after = _kind == SGRSpanWeek ? @"Nothing played this week" : _kind == SGRSpanMonth ? @"Nothing played this month" : @"Nothing played this year";
    } else if (span.before >= 0 && llabs(span.total - span.before) >= 60000) {
        strong = [NSString stringWithFormat:@"%@ %@", spoken(llabs(span.total - span.before)), span.total > span.before ? @"more" : @"less"];
        after = _kind == SGRSpanWeek ? @" than the week before" : _kind == SGRSpanMonth ? @" than the month before" : @" than the year before";
    } else {
        before = _kind == SGRSpanYear ? @"Most in " : span.busiest == (NSInteger)span.ms.count - 1 ? @"Most " : @"Most on ";
        strong = span.names[span.busiest];
        if (_kind != SGRSpanYear && span.busiest == (NSInteger)span.ms.count - 1) strong = @"today";
    }
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:before attributes:@{NSForegroundColorAttributeName : quiet()}];
    if (strong) [text appendAttributedString:[[NSAttributedString alloc] initWithString:strong attributes:@{NSForegroundColorAttributeName : UIColor.whiteColor, NSFontAttributeName : SGRLucidFont(15, UIFontWeightSemibold)}]];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:after attributes:@{NSForegroundColorAttributeName : quiet()}]];
    return text;
}

- (void)show {
    SGRStatsSpan *span = self.span;
    NSInteger lit = _day < 0 ? span.busiest : _day;
    int64_t most = MAX(1, span.ms[span.busiest].longLongValue);
    [_words enumerateObjectsUsingBlock:^(SGRStatsKey *key, NSUInteger i, BOOL *stop) {
        BOOL on = (NSInteger)i == self->_kind;
        ((UILabel *)key.subviews.firstObject).textColor = white(on ? 1 : 0.5);
        key.accessibilityTraits = UIAccessibilityTraitButton | (on ? UIAccessibilityTraitSelected : 0);
    }];
    _note.attributedText = [self noteFor:span];
    _playName.text = @[@"Your week, played back", @"Your month, played back", @"Your year, played back", @"All of it, played back"][_kind];
    ((UIView *)_playName.superview).accessibilityLabel = _playName.text;
    [self countTo:(_day < 0 ? span.total : span.ms[_day].longLongValue) / 60000];
    void (^stand)(void) = ^{
        [self->_bars.subviews enumerateObjectsUsingBlock:^(SGRStatsBar *column, NSUInteger i, BOOL *stop) {
            BOOL on = (NSInteger)i == lit && span.total > 0;
            CGRect bar = column.bar.frame;
            CGFloat tall = MAX(bar.size.width, round(kBars * span.ms[i].longLongValue / (double)most));
            column.bar.frame = CGRectMake(bar.origin.x, 155 - tall, bar.size.width, tall);
            column.bar.backgroundColor = on ? UIColor.whiteColor : white(self->_day < 0 ? 0.23 : 0.12);
            column.mark.textColor = on ? UIColor.whiteColor : quiet();
            column.accessibilityTraits = UIAccessibilityTraitButton | ((NSInteger)i == self->_day ? UIAccessibilityTraitSelected : 0);
        }];
    };
    if (UIAccessibilityIsReduceMotionEnabled() || !self.view.window) stand();
    else {
        SGSmooth(0.55, @"stats bars");
        [UIView animateWithDuration:0.55 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:stand completion:nil];
    }
    [self fill];
}

// The songs, artists, hours and albums of what is chosen, once they are added up.
- (void)fill {
    NSString *key = [NSString stringWithFormat:@"%ld/%ld", (long)_kind, (long)_day];
    NSInteger turn = ++_turn;
    if (_parts[key]) {
        [self lay:_parts[key]];
        return;
    }
    SGRStatsSpan *span = self.span;
    int64_t since = _kind == SGRSpanAll && _day < 0 ? 0 : seconds(span.edges[_day < 0 ? 0 : _day]), until = seconds(_day < 0 ? span.edges.lastObject : span.edges[_day + 1]);
    NSArray<SGPlay *> *plays = _plays;
    __weak SGRLucidStats *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CFTimeInterval from = CACurrentMediaTime();
        SGRStatsPart *part = partOf(plays, since, until);
        SGLog(@"lucid stats: %@, %lu of %lu plays added up in %.1f ms", key, (unsigned long)part.stats.plays, (unsigned long)plays.count, (CACurrentMediaTime() - from) * 1000);
        dispatch_async(dispatch_get_main_queue(), ^{
            SGRLucidStats *page = weakSelf;
            if (!page || page->_plays != plays) return;
            page->_parts[key] = part;
            if (page->_turn == turn) [page lay:part];
        });
    });
}

- (CGFloat)head:(NSString *)title at:(CGFloat)y {
    UILabel *head = [self put:title font:SGRLucidTitleFont(20) colour:UIColor.whiteColor at:CGRectMake(kSide, y, _wide - 2 * kSide, 26) in:_under];
    head.accessibilityTraits = UIAccessibilityTraitHeader;
    return y + 26;
}

- (void)lay:(SGRStatsPart *)part {
    for (UIView *view in _under.subviews) [view removeFromSuperview];
    CGFloat W = _wide - 2 * kSide, y = 28;
    NSArray<SGStatEntry *> *tracks = part.stats.tracks;
    if (!tracks.count) {
        y = [self head:@"Nothing here" at:y] + 8;
        [self put:@"No songs were counted then." font:SGRLucidFont(16, UIFontWeightMedium) colour:quiet() at:CGRectMake(kSide, y, W, 22) in:_under];
        [self closeAt:y + 60];
        return;
    }
    y = [self head:@"On repeat" at:y] + 8;
    NSUInteger shown = MIN(tracks.count, _many ? kMany : kFew);
    for (NSUInteger i = 0; i < shown; i++) {
        SGStatEntry *song = tracks[i];
        UIView *row = [[UIView alloc] initWithFrame:CGRectMake(kSide, y, W, 66)];
        [row addSubview:coverOf(song.name, part.uris[songKey(song.name, song.detail)], CGRectMake(0, 10, 46, 46), 8)];
        NSMutableAttributedString *plays = [[NSMutableAttributedString alloc] initWithString:[NSNumberFormatter localizedStringFromNumber:@(song.plays) numberStyle:NSNumberFormatterDecimalStyle]
                                                                                  attributes:@{NSFontAttributeName : SGRLucidFont(17, UIFontWeightSemibold), NSForegroundColorAttributeName : UIColor.whiteColor}];
        [plays appendAttributedString:[[NSAttributedString alloc] initWithString:song.plays == 1 ? @" play" : @" plays" attributes:@{NSFontAttributeName : SGRLucidFont(13.5, UIFontWeightMedium), NSForegroundColorAttributeName : quiet()}]];
        UILabel *times = [UILabel new];
        times.attributedText = plays;
        CGFloat wide = ceil([times sizeThatFits:CGSizeMake(200, 24)].width);
        times.frame = CGRectMake(W - wide, 21, wide, 24);
        [row addSubview:times];
        [self put:song.name font:SGRLucidFont(16, UIFontWeightSemibold) colour:UIColor.whiteColor at:CGRectMake(60, 13, W - 60 - wide - 12, 20) in:row];
        [self put:song.detail font:SGRLucidFont(13.5, UIFontWeightMedium) colour:quiet() at:CGRectMake(60, 34, W - 60 - wide - 12, 18) in:row];
        for (NSInteger meter = 0; meter < 2; meter++) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(60, 64.5, (W - 60) * (meter ? song.plays / (double)MAX(1, tracks[0].plays) : 1), 1.5)];
            line.backgroundColor = white(meter ? 0.85 : 0.12);
            line.layer.cornerRadius = 0.75;
            [row addSubview:line];
        }
        row.isAccessibilityElement = YES;
        row.accessibilityLabel = [NSString stringWithFormat:@"%lu, %@, %@, %@", (unsigned long)i + 1, song.name, song.detail, plays.string];
        [_under addSubview:row];
        y += 66;
    }
    if (tracks.count > kFew) {
        SGRStatsKey *more = [[SGRStatsKey alloc] initWithFrame:CGRectMake(kSide, y, 160, 48)];
        [self put:_many ? @"Fewer songs" : @"More songs" font:SGRLucidFont(15, UIFontWeightSemibold) colour:quiet() at:CGRectMake(0, 0, 160, 48) in:more];
        more.accessibilityLabel = _many ? @"Fewer songs" : @"More songs";
        __weak SGRLucidStats *weakSelf = self;
        more.onTap = ^{
            SGRLucidStats *page = weakSelf;
            if (!page) return;
            page->_many = !page->_many;
            [page lay:part];
        };
        [_under addSubview:more];
        y += 48 + 14;
    } else y += 28;

    y = [self head:@"Your artists" at:y] + 8;
    NSUInteger people = MIN(3, part.stats.artists.count);
    static const CGFloat sizes[] = {136, 100, 74};
    CGFloat gap = people > 1 ? (W - 310) / 2 : 0, x = kSide;
    for (NSUInteger i = 0; i < people; i++) {
        SGStatEntry *artist = part.stats.artists[i];
        UIView *one = [[UIView alloc] initWithFrame:CGRectMake(x, y, sizes[i], 182)];
        [one addSubview:coverOf(artist.name, part.uris[artist.name.lowercaseString], CGRectMake(0, 136 - sizes[i], sizes[i], sizes[i]), sizes[i] / 2)];
        // a name may run a little past its circle, into the gaps
        CGFloat over = i == 1 ? gap - 2 : 0;
        UILabel *name = [self put:artist.name font:SGRLucidFont(15, UIFontWeightSemibold) colour:UIColor.whiteColor at:CGRectMake(-over, 145, sizes[i] + 2 * over, 20) in:one];
        UILabel *time = [self put:spoken(artist.ms) font:SGRLucidFont(13, UIFontWeightMedium) colour:quiet() at:CGRectMake(-over, 165, sizes[i] + 2 * over, 17) in:one];
        for (UILabel *text in @[name, time]) {
            text.textAlignment = NSTextAlignmentCenter;
            text.adjustsFontSizeToFitWidth = YES;
            text.minimumScaleFactor = 0.65;
        }
        one.isAccessibilityElement = YES;
        one.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", artist.name, spoken(artist.ms)];
        [_under addSubview:one];
        x += sizes[i] + gap;
    }
    y += 182 + 28;

    y = [self head:@"When you listen" at:y] + 8;
    int64_t most = 1;
    NSInteger hour = 0;
    for (NSInteger h = 0; h < 24; h++) if (part.hours[h].longLongValue > most) most = part.hours[h].longLongValue, hour = h;
    NSCalendar *calendar = NSCalendar.currentCalendar;
    NSDate *(^at)(NSInteger) = ^NSDate *(NSInteger h) { return [calendar dateBySettingHour:h minute:0 second:0 ofDate:NSDate.date options:0]; };
    NSMutableAttributedString *mostly = [[NSMutableAttributedString alloc] initWithString:@"Mostly around " attributes:@{NSFontAttributeName : SGRLucidFont(15, UIFontWeightMedium), NSForegroundColorAttributeName : quiet()}];
    [mostly appendAttributedString:[[NSAttributedString alloc] initWithString:dated(at(hour), @"j") attributes:@{NSFontAttributeName : SGRLucidFont(15, UIFontWeightSemibold), NSForegroundColorAttributeName : UIColor.whiteColor}]];
    [self put:nil font:SGRLucidFont(15, UIFontWeightMedium) colour:quiet() at:CGRectMake(kSide, y, W, 20) in:_under].attributedText = mostly;
    y += 32;
    for (NSInteger h = 0; h < 24; h++) {
        UIView *light = [[UIView alloc] initWithFrame:CGRectMake(kSide + (W - 9) * h / 23, y, 9, 40)];
        light.backgroundColor = white(0.1 + 0.9 * part.hours[h].longLongValue / (double)most);
        light.layer.cornerRadius = 4.5;
        [_under addSubview:light];
    }
    y += 48;
    NSInteger told[] = {0, 6, 12, 18, 23};
    for (NSInteger i = 0; i < 5; i++) {
        UILabel *text = [self put:dated(at(told[i]), @"j") font:SGRLucidFont(12, UIFontWeightMedium) colour:quiet() at:CGRectZero in:_under];
        [text sizeToFit];
        CGFloat wide = ceil(text.bounds.size.width), middle = kSide + (W - 9) * told[i] / 23 + 4.5;
        text.frame = CGRectMake(MAX(kSide, MIN(kSide + W - wide, middle - wide / 2)), y, wide, 14);
        text.isAccessibilityElement = NO;
    }
    y += 14 + 28;

    if (part.stats.albums.count) {
        y = [self head:@"Albums" at:y] + 12;
        NSUInteger count = MIN(10, part.stats.albums.count);
        UIScrollView *shelf = [[UIScrollView alloc] initWithFrame:CGRectMake(0, y, _wide, 177)];
        shelf.showsHorizontalScrollIndicator = NO;
        shelf.contentInset = UIEdgeInsetsMake(0, kSide, 0, kSide);
        shelf.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        shelf.contentSize = CGSizeMake(count * 146 - 14, 177);
        shelf.contentOffset = CGPointMake(-kSide, 0);
        for (NSUInteger i = 0; i < count; i++) {
            SGStatEntry *album = part.stats.albums[i];
            UIView *one = [[UIView alloc] initWithFrame:CGRectMake(i * 146, 0, 132, 177)];
            [one addSubview:coverOf(album.name, part.uris[albumKey(album.name, album.detail)], CGRectMake(0, 0, 132, 132), 13)];
            [self put:album.name font:SGRLucidFont(15, UIFontWeightSemibold) colour:UIColor.whiteColor at:CGRectMake(0, 140, 132, 20) in:one];
            [self put:album.detail font:SGRLucidFont(13, UIFontWeightMedium) colour:quiet() at:CGRectMake(0, 160, 132, 17) in:one];
            one.isAccessibilityElement = YES;
            one.accessibilityLabel = [NSString stringWithFormat:@"%@, %@, %lu plays", album.name, album.detail, (unsigned long)album.plays];
            [shelf addSubview:one];
        }
        [_under addSubview:shelf];
        y += 177;
    }
    [self closeAt:y + 28];
}

- (void)closeAt:(CGFloat)tall {
    _under.frame = CGRectMake(0, 438, _wide, tall);
    CGPoint offset = self.tableView.contentOffset;
    [self tall:438 + tall];
    CGFloat last = MAX(-self.tableView.adjustedContentInset.top, 438 + tall + self.tableView.adjustedContentInset.bottom - self.tableView.bounds.size.height);
    self.tableView.contentOffset = CGPointMake(0, MIN(offset.y, last));
}

@end

static UIViewController *lucidStats(void) { return [SGRLucidStats new]; }

%ctor {
    if (!SGRedesignedUI() || !SGRLucidTheme()) return;
    SGListeningStatsLook = lucidStats;
}
