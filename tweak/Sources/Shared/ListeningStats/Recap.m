// Recap.h says what it is. Everything is added up before the first page shows. A page is built as it comes and its parts
// fly in by springs the render server plays; the light behind is one small blurred cover that drifts, so nothing is drawn
// while anything moves. A tap on the right goes on, on the left back, a finger held stops it, a pull down closes it.
//
// Covers come from Spotify's own oEmbed answer for a track, then its picture server. A play without a URI has none, and a
// coloured tile with its first letter stands in.
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGSmooth.h"
#import "Settings/SGPageStyle.h"
#import "SGPlayLog.h"
#import "ListeningStats.h"
#import "Recap.h"

static const NSTimeInterval kPage = 6.5;
static const CGFloat kSide = 28;

#pragma mark - covers

static void fetchCover(NSString *uri, void (^done)(UIImage *image)) {
    static NSCache<NSString *, UIImage *> *kept;
    if (!kept) kept = [NSCache new];
    if (![uri hasPrefix:@"spotify:track:"]) return;
    UIImage *had = [kept objectForKey:uri];
    if (had) {
        done(had);
        return;
    }
    NSURL *ask = [NSURL URLWithString:[@"https://open.spotify.com/oembed?url=" stringByAppendingString:uri]];
    [[NSURLSession.sharedSession dataTaskWithURL:ask completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id answer = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *address = [answer isKindOfClass:NSDictionary.class] ? answer[@"thumbnail_url"] : nil;
        if (![address isKindOfClass:NSString.class] || ![address hasPrefix:@"https://"]) return;
        address = [address stringByReplacingOccurrencesOfString:@"ab67616d00001e02" withString:@"ab67616d0000b273"];   // 640, not 300
        [[NSURLSession.sharedSession dataTaskWithURL:[NSURL URLWithString:address] completionHandler:^(NSData *picture, NSURLResponse *r, NSError *e) {
            UIImage *image = picture ? [UIImage imageWithData:picture] : nil;
            image = image.imageByPreparingForDisplay ?: image;
            if (!image) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                [kept setObject:image forKey:uri];
                done(image);
            });
        }] resume];
    }] resume];
}

// A cover as light: 60 points of blur, stretched over the screen.
static void blurred(UIImage *cover, void (^done)(UIImage *light)) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *small = [cover imageByPreparingThumbnailOfSize:CGSizeMake(60, 60)] ?: cover;
        CIImage *in = [CIImage imageWithCGImage:small.CGImage];
        CGRect all = in.extent;
        CIImage *out = [[in.imageByClampingToExtent imageByApplyingGaussianBlurWithSigma:9]
            imageByApplyingFilter:@"CIColorControls" withInputParameters:@{kCIInputSaturationKey: @1.5, kCIInputBrightnessKey: @(-0.04)}];
        CGImageRef made = [[CIContext contextWithOptions:nil] createCGImage:out fromRect:all];
        UIImage *light = made ? [UIImage imageWithCGImage:made] : nil;
        CGImageRelease(made);
        if (light) dispatch_async(dispatch_get_main_queue(), ^{ done(light); });
    });
}

#pragma mark - the numbers

@interface SGRecapFacts : NSObject
@property (nonatomic) SGStats *stats;
@property (nonatomic) NSUInteger songs, days, streak, bestHour;
@property (nonatomic) int64_t bestDayMs;
@property (nonatomic) NSDate *bestDay;
@property (nonatomic) NSArray<NSNumber *> *hours;   // 24, ms
@property (nonatomic) NSDictionary<NSString *, NSString *> *uris;   // title and artist, or the artist alone, to a track's
@end

@implementation SGRecapFacts
+ (instancetype)since:(int64_t)since {
    SGRecapFacts *facts = [self new];
    NSArray<SGPlay *> *plays = SGListeningLog().plays;
    facts.stats = SGStatsSince(plays, since, 5);
    NSCalendar *calendar = NSCalendar.currentCalendar;
    int64_t hours[24] = {0};
    NSMutableDictionary<NSDate *, NSNumber *> *days = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *uris = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *most = [NSMutableDictionary dictionary];   // an artist's picture is their most played song's
    NSCountedSet<NSString *> *songs = [NSCountedSet set];
    for (SGPlay *play in plays) {
        if (play.end < since) continue;
        NSDate *began = [NSDate dateWithTimeIntervalSince1970:play.end - play.ms / 1000];
        hours[[calendar component:NSCalendarUnitHour fromDate:began]] += play.ms;
        NSDate *day = [calendar startOfDayForDate:began];
        days[day] = @(days[day].longLongValue + play.ms);
        NSString *song = [NSString stringWithFormat:@"%@\n%@", play.title, play.artist];
        [songs addObject:song];
        if (!play.uri.length) continue;
        uris[song] = play.uri;
        if ([songs countForObject:song] > most[play.artist].unsignedIntegerValue) {
            most[play.artist] = @([songs countForObject:song]);
            uris[play.artist] = play.uri;
        }
    }
    NSMutableArray<NSNumber *> *boxed = [NSMutableArray array];
    for (NSUInteger h = 0; h < 24; h++) {
        [boxed addObject:@(hours[h])];
        if (hours[h] > hours[facts.bestHour]) facts.bestHour = h;
    }
    facts.hours = boxed;
    facts.uris = uris;
    facts.songs = songs.count;
    facts.days = days.count;
    NSDate *before = nil;
    NSUInteger run = 0;
    for (NSDate *day in [days.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        run = before && [calendar isDate:[calendar dateByAddingUnit:NSCalendarUnitDay value:1 toDate:before options:0] inSameDayAsDate:day] ? run + 1 : 1;
        facts.streak = MAX(facts.streak, run);
        if (days[day].longLongValue > facts.bestDayMs) facts.bestDayMs = days[day].longLongValue, facts.bestDay = day;
        before = day;
    }
    return facts;
}
- (NSString *)uriOf:(SGStatEntry *)entry { return entry.detail ? self.uris[[NSString stringWithFormat:@"%@\n%@", entry.name, entry.detail]] : self.uris[entry.name]; }
@end

#pragma mark - parts

static UILabel *words(NSString *text, CGFloat size, UIFontWeight weight, CGFloat alpha) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = [UIColor colorWithWhite:1 alpha:alpha];
    label.numberOfLines = 3;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.5;
    return label;
}

static UIView *coverView(NSString *name, NSString *uri, CGFloat side) {
    UIImageView *view = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, side, side)];
    view.layer.cornerRadius = MAX(6, side * 0.045);
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.clipsToBounds = YES;
    view.contentMode = UIViewContentModeScaleAspectFill;
    view.backgroundColor = [UIColor colorWithWhite:1 alpha:0.14];
    UILabel *letter = words(name.length ? [name substringWithRange:[name rangeOfComposedCharacterSequenceAtIndex:0]].localizedUppercaseString : @"", side * 0.42, UIFontWeightSemibold, 0.6);
    letter.frame = view.bounds;
    letter.textAlignment = NSTextAlignmentCenter;
    [view addSubview:letter];
    __block BOOL now = YES;
    fetchCover(uri, ^(UIImage *image) {
        letter.hidden = YES;
        view.image = image;
        if (now) return;
        CATransition *fade = [CATransition animation];
        fade.duration = 0.3;
        [view.layer addAnimation:fade forKey:@"cover"];
    });
    now = NO;
    return view;
}

// Without the guests: "Song (feat. Someone)" has no room on these pages.
static NSString *shortName(NSString *name) {
    NSRange guests = [name rangeOfString:@"\\s*[(\\[](feat|ft|with)[. ].*$" options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
    return guests.location != NSNotFound && guests.location > 0 ? [name substringToIndex:guests.location] : name;
}

static NSString *hourText(NSUInteger hour) {
    NSDateFormatter *formatter = [NSDateFormatter new];
    [formatter setLocalizedDateFormatFromTemplate:@"j"];
    return [formatter stringFromDate:[NSCalendar.currentCalendar dateBySettingHour:hour minute:0 second:0 ofDate:NSDate.date options:0]];
}

static NSString *plural(NSUInteger count, NSString *one) { return [NSString stringWithFormat:@"%@ %@%@", [NSNumberFormatter localizedStringFromNumber:@(count) numberStyle:NSNumberFormatterDecimalStyle], one, count == 1 ? @"" : @"s"]; }

#pragma mark - the story

@interface SGRecapPage : UIViewController
@end

@implementation SGRecapPage {
    NSString *_period;
    SGRecapFacts *_facts;
    UIView *_card, *_page;   // everything, pulled down with the finger; the page that shows
    UIImageView *_light;
    NSMutableArray<UIView *> *_bars, *_fills;
    NSInteger _at;
    CFTimeInterval _began, _ran;   // the page's own clock, stopped while held
    BOOL _held;
    NSTimer *_turn;
    CADisplayLink *_count;
    UILabel *_number;
    int64_t _numberTo;
    CFTimeInterval _numberFrom;
    BOOL _still;
}

enum { PageOpening, PageTime, PageArtist, PageSongs, PageHours, PageDay, PageAll, kPages };

- (instancetype)initWithPeriod:(NSString *)period facts:(SGRecapFacts *)facts {
    if (!(self = [super init])) return nil;
    _period = period;
    _facts = facts;
    _still = UIAccessibilityIsReduceMotionEnabled();
    self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    return self;
}

- (BOOL)prefersStatusBarHidden { return YES; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.view.accessibilityViewIsModal = YES;
    _card = [[UIView alloc] initWithFrame:self.view.bounds];
    _card.backgroundColor = [UIColor colorWithRed:0.05 green:0.05 blue:0.06 alpha:1];
    _card.clipsToBounds = YES;
    _card.layer.cornerCurve = kCACornerCurveContinuous;
    [self.view addSubview:_card];
    _light = [UIImageView new];
    _light.contentMode = UIViewContentModeScaleToFill;
    _light.alpha = 0;
    [_card addSubview:_light];
    CAGradientLayer *shade = [CAGradientLayer layer];
    shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.28].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.62].CGColor];
    shade.frame = CGRectMake(0, 0, 3000, 3000);
    shade.name = @"shade";
    [_card.layer addSublayer:shade];
    _bars = [NSMutableArray array];
    _fills = [NSMutableArray array];
    for (int i = 0; i < kPages; i++) {
        UIView *bar = [UIView new], *fill = [UIView new];
        bar.backgroundColor = [UIColor colorWithWhite:1 alpha:0.28];
        fill.backgroundColor = UIColor.whiteColor;
        fill.layer.anchorPoint = CGPointMake(0, 0.5);
        bar.layer.cornerRadius = 1.5;
        bar.clipsToBounds = YES;
        [bar addSubview:fill];
        [_card addSubview:bar];
        [_bars addObject:bar];
        [_fills addObject:fill];
    }
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold]] forState:UIControlStateNormal];
    close.tintColor = [UIColor colorWithWhite:1 alpha:0.85];
    close.accessibilityLabel = @"Close";
    close.tag = 71;
    [close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [_card addSubview:close];

    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(pressed:)];
    press.minimumPressDuration = 0.22;
    [_card addGestureRecognizer:press];
    [_card addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped:)]];
    [_card addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pulled:)]];
    for (NSNotificationName name in @[UIApplicationDidEnterBackgroundNotification, UIApplicationWillEnterForegroundNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(appMoved:) name:name object:nil];
    }
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize size = self.view.bounds.size;
    if (CGSizeEqualToSize(size, _card.bounds.size) && _bars.firstObject.bounds.size.width > 0) return;
    _card.bounds = (CGRect){CGPointZero, size};
    _card.center = CGPointMake(size.width / 2, size.height / 2);
    _light.bounds = CGRectMake(0, 0, size.width * 1.7, size.height * 1.4);
    _light.center = _card.center;
    CGFloat top = self.view.safeAreaInsets.top + 8, wide = (size.width - 24 - (kPages - 1) * 5) / kPages;
    for (NSUInteger i = 0; i < _bars.count; i++) {
        _bars[i].frame = CGRectMake(12 + i * (wide + 5), top, wide, 3);
        _fills[i].bounds = CGRectMake(0, 0, wide, 3);
        _fills[i].center = CGPointMake(0, 1.5);
    }
    [_card viewWithTag:71].frame = CGRectMake(size.width - 52, top + 8, 44, 44);
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_page) return;
    SGStatEntry *best = _facts.stats.artists.firstObject;
    __weak SGRecapPage *weakSelf = self;
    fetchCover([_facts uriOf:best] ?: [_facts uriOf:_facts.stats.tracks.firstObject], ^(UIImage *image) {
        blurred(image, ^(UIImage *light) { [weakSelf lit:light]; });
    });
    [self show:PageOpening];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [_turn invalidate];
    [_count invalidate];
}

- (void)lit:(UIImage *)light {
    _light.image = light;
    [UIView animateWithDuration:0.9 animations:^{ self->_light.alpha = 1; }];
    if (_still) return;
    CAKeyframeAnimation *drift = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    NSMutableArray<NSValue *> *way = [NSMutableArray array];
    CGSize size = _card.bounds.size;
    for (int i = 0; i <= 60; i++) {
        double a = i / 60.0 * 2 * M_PI;
        CATransform3D t = CATransform3DMakeTranslation(size.width * 0.24 * sin(a), size.height * 0.12 * sin(2 * a), 0);
        [way addObject:@(CATransform3DRotate(t, 0.14 * sin(a + 1), 0, 0, 1))];
    }
    drift.values = way;
    drift.duration = 26;
    drift.repeatCount = HUGE_VALF;
    drift.removedOnCompletion = NO;
    [_light.layer addAnimation:drift forKey:@"drift"];
}

#pragma mark turning the pages

- (void)show:(NSInteger)page {
    NSInteger was = _at;
    _at = page;
    [_count invalidate];
    _count = nil;
    UIView *old = _page;
    _page = [[UIView alloc] initWithFrame:_card.bounds];
    [_card addSubview:_page];
    if ([_card viewWithTag:71]) [_card bringSubviewToFront:[_card viewWithTag:71]];
    SGSmooth(1.1, [NSString stringWithFormat:@"recap page %ld", (long)page]);
    if (old) {
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
            old.alpha = 0;
            if (!self->_still) old.transform = CGAffineTransformMakeTranslation(page >= was ? -26 : 26, 0);
        } completion:^(BOOL finished) { [old removeFromSuperview]; }];
    }
    [self build:page];
    [self fly:page >= was];
    for (NSInteger i = 0; i < kPages; i++) {
        [_fills[i].layer removeAllAnimations];
        _fills[i].layer.speed = 1, _fills[i].layer.timeOffset = 0, _fills[i].layer.beginTime = 0;
        _fills[i].transform = CGAffineTransformMakeScale(i < page ? 1 : 0.0001, 1);
    }
    _ran = 0;
    [self runFrom:0];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _page.subviews.firstObject);
}

// The page's clock, `ran` seconds in: its bar runs on and the page turns when it is full. The last page stays.
- (void)runFrom:(CFTimeInterval)ran {
    _ran = ran;
    _began = CACurrentMediaTime();
    [_turn invalidate];
    CALayer *fill = _fills[_at].layer;
    CABasicAnimation *go = [CABasicAnimation animationWithKeyPath:@"transform.scale.x"];
    go.fromValue = @(MAX(0.0001, ran / kPage));
    go.toValue = @1;
    go.duration = MAX(0.01, kPage - ran);
    fill.transform = CATransform3DIdentity;
    [fill addAnimation:go forKey:@"go"];
    if (_at == kPages - 1 || UIAccessibilityIsVoiceOverRunning()) return;
    __weak SGRecapPage *weakSelf = self;
    _turn = [NSTimer scheduledTimerWithTimeInterval:MAX(0.01, kPage - ran) repeats:NO block:^(NSTimer *timer) {
        SGRecapPage *page = weakSelf;
        if (page) [page show:page->_at + 1];
    }];
}

- (void)hold:(BOOL)held {
    if (held == _held) return;
    _held = held;
    if (!held) {
        [self runFrom:_ran];
        return;
    }
    _ran = MIN(kPage, _ran + CACurrentMediaTime() - _began);
    [_turn invalidate];
    [_fills[_at].layer removeAnimationForKey:@"go"];
    _fills[_at].transform = CGAffineTransformMakeScale(MAX(0.0001, _ran / kPage), 1);
}

- (void)appMoved:(NSNotification *)note { [self hold:[note.name isEqualToString:UIApplicationDidEnterBackgroundNotification]]; }

- (void)pressed:(UILongPressGestureRecognizer *)press {
    if (press.state == UIGestureRecognizerStateBegan) [self hold:YES];
    else if (press.state >= UIGestureRecognizerStateEnded) [self hold:NO];
}

- (void)tapped:(UITapGestureRecognizer *)tap {
    BOOL back = [tap locationInView:_card].x < _card.bounds.size.width * 0.32;
    if (back) [self show:MAX(0, _at - 1)];
    else if (_at < kPages - 1) [self show:_at + 1];
    else [self close];
}

- (void)pulled:(UIPanGestureRecognizer *)pan {
    CGFloat y = MAX(0, [pan translationInView:self.view].y), tall = self.view.bounds.size.height;
    if (pan.state == UIGestureRecognizerStateBegan) {
        [self hold:YES];
        _card.layer.cornerRadius = 44;
    }
    if (pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged) {
        CGFloat share = MIN(1, y / tall), scale = 1 - share * 0.22;
        _card.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(0, y * 0.8), scale, scale);
        return;
    }
    CGFloat speed = [pan velocityInView:self.view].y;
    SGSmooth(0.6, @"recap pull");
    if (pan.state == UIGestureRecognizerStateEnded && y + speed * 0.18 > tall * 0.22) {
        [UIView animateWithDuration:0.42 delay:0 usingSpringWithDamping:1 initialSpringVelocity:MIN(8, MAX(0, speed) / MAX(60, tall - y)) options:0 animations:^{
            self->_card.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(0, tall * 1.1), 0.78, 0.78);
        } completion:^(BOOL finished) { [self dismissViewControllerAnimated:NO completion:nil]; }];
        return;
    }
    [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:0.86 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction animations:^{
        self->_card.transform = CGAffineTransformIdentity;
    } completion:^(BOOL finished) { if (finished) self->_card.layer.cornerRadius = 0; }];
    [self hold:NO];
}

- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

#pragma mark the pages

- (void)add:(UIView *)view at:(CGRect)frame {
    view.frame = frame;
    [_page addSubview:view];
}

// A label as tall as its words, from `y`; returns where it ends.
- (CGFloat)write:(UILabel *)label at:(CGFloat)y {
    CGFloat wide = _page.bounds.size.width - 2 * kSide;
    CGFloat tall = MIN(ceil([label sizeThatFits:CGSizeMake(wide, CGFLOAT_MAX)].height), ceil(label.font.lineHeight) * label.numberOfLines);
    [self add:label at:CGRectMake(kSide, y, wide, tall)];
    return y + tall;
}

// Every part of the page comes up one after the other, as one springing column.
- (void)fly:(BOOL)onward {
    [_page.subviews enumerateObjectsUsingBlock:^(UIView *part, NSUInteger i, BOOL *stop) {
        CGFloat rest = part.alpha;
        part.alpha = 0;
        if (!self->_still) part.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(onward ? 34 : -34, 18), 0.97, 0.97);
        [UIView animateWithDuration:self->_still ? 0.3 : 0.75 delay:0.08 + MIN(i, 12) * 0.055 usingSpringWithDamping:0.84 initialSpringVelocity:0
                            options:UIViewAnimationOptionAllowUserInteraction animations:^{
            part.alpha = rest;
            part.transform = CGAffineTransformIdentity;
        } completion:nil];
    }];
}

- (void)build:(NSInteger)page {
    CGSize size = _page.bounds.size;
    CGFloat w = size.width, inner = w - 2 * kSide, top = self.view.safeAreaInsets.top + 72, bottom = size.height - self.view.safeAreaInsets.bottom - 34;
    SGStats *stats = _facts.stats;
    switch (page) {
        case PageOpening: {
            CGFloat y = size.height * 0.36;
            y = [self write:words(@"Your recap", 19, UIFontWeightSemibold, 0.7) at:y] + 6;
            y = [self write:words(_period, 54, UIFontWeightHeavy, 1) at:y] + 14;
            [self write:words([NSString stringWithFormat:@"%@ of %@", plural(stats.plays, @"play"), plural(_facts.songs, @"song")], 19, UIFontWeightMedium, 0.8) at:y];
            break;
        }
        case PageTime: {
            CGFloat y = size.height * 0.3;
            y = [self write:words(@"You listened for", 22, UIFontWeightSemibold, 0.8) at:y] + 4;
            _number = words(@"0", 96, UIFontWeightHeavy, 1);
            _number.font = [UIFont monospacedDigitSystemFontOfSize:96 weight:UIFontWeightHeavy];
            _number.numberOfLines = 1;
            _numberTo = stats.ms / 60000;
            [self add:_number at:CGRectMake(kSide, y, inner, 112)];
            y += 112;
            y = [self write:words(_numberTo == 1 ? @"minute" : @"minutes", 34, UIFontWeightBold, 1) at:y] + 22;
            double hours = stats.ms / 3600000.0;
            NSString *more = hours >= 48 ? [NSString stringWithFormat:@"That is %.1f days without a break.", hours / 24]
                           : hours >= 2 ? [NSString stringWithFormat:@"That is %.1f hours, on %@.", hours, plural(_facts.days, @"day")]
                                        : [NSString stringWithFormat:@"On %@.", plural(_facts.days, @"day")];
            [self write:words(more, 19, UIFontWeightMedium, 0.8) at:y];
            [self countUp];
            break;
        }
        case PageArtist: {
            SGStatEntry *artist = stats.artists.firstObject;
            CGFloat side = MIN(inner, (bottom - top) * 0.5), y = top + (bottom - top) * 0.08;
            UIView *cover = coverView(artist.name, [_facts uriOf:artist], side);
            [self add:cover at:CGRectMake(kSide, y, side, side)];
            y += side + 28;
            y = [self write:words(@"Nobody more than", 19, UIFontWeightSemibold, 0.75) at:y] + 2;
            UILabel *name = words(artist.name ?: @"Nobody yet", 46, UIFontWeightHeavy, 1);
            name.numberOfLines = 2;
            y = [self write:name at:y] + 10;
            [self write:words([NSString stringWithFormat:@"%@, %lld minutes", plural(artist.plays, @"play"), artist.ms / 60000], 19, UIFontWeightMedium, 0.8) at:y];
            break;
        }
        case PageSongs: {
            CGFloat y = [self write:words(@"The songs you kept coming back to", 32, UIFontWeightHeavy, 1) at:top] + 26;
            CGFloat row = MIN(92, (bottom - y) / 5), side = row - 18;
            for (NSUInteger i = 0; i < stats.tracks.count; i++) {
                SGStatEntry *song = stats.tracks[i];
                UIView *line = [UIView new];
                UILabel *place = words(@(i + 1).stringValue, 22, UIFontWeightHeavy, 0.6), *name = words(shortName(song.name), 18, UIFontWeightBold, 1), *by = words(nil, 15, UIFontWeightMedium, 0.7);
                by.text = [NSString stringWithFormat:@"%@ \u00b7 %@", song.detail, plural(song.plays, @"play")];
                name.numberOfLines = by.numberOfLines = 1;
                name.minimumScaleFactor = by.minimumScaleFactor = 0.8;
                UIView *cover = coverView(song.name, [_facts uriOf:song], side);
                place.frame = CGRectMake(0, 0, 26, side);
                cover.frame = CGRectMake(30, 0, side, side);
                CGFloat x = 30 + side + 14;
                name.frame = CGRectMake(x, side / 2 - 23, inner - x, 24);
                by.frame = CGRectMake(x, side / 2 + 2, inner - x, 20);
                for (UIView *part in @[place, cover, name, by]) [line addSubview:part];
                [self add:line at:CGRectMake(kSide, y + i * row, inner, side)];
            }
            break;
        }
        case PageHours: {
            CGFloat y = top + (bottom - top) * 0.1;
            y = [self write:words(@"Your hour", 22, UIFontWeightSemibold, 0.8) at:y] + 2;
            y = [self write:words(hourText(_facts.bestHour), 72, UIFontWeightHeavy, 1) at:y] + 8;
            y = [self write:words(@"is when you play the most.", 19, UIFontWeightMedium, 0.8) at:y] + 40;
            CGFloat tall = MIN(260, bottom - y - 40), step = inner / 24;
            UIView *chart = [UIView new];
            double most = MAX(1, _facts.hours[_facts.bestHour].doubleValue);
            for (NSUInteger h = 0; h < 24; h++) {
                CGFloat high = MAX(4, tall * _facts.hours[h].doubleValue / most);
                UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(h * step + 1.5, tall - high, step - 3, high)];
                bar.backgroundColor = [UIColor colorWithWhite:1 alpha:h == _facts.bestHour ? 1 : 0.38];
                bar.layer.cornerRadius = 2;
                [chart addSubview:bar];
                if (!_still) {
                    bar.layer.anchorPoint = CGPointMake(0.5, 1);
                    bar.center = CGPointMake(h * step + step / 2, tall);
                    bar.transform = CGAffineTransformMakeScale(1, 0.01);
                    [UIView animateWithDuration:0.8 delay:0.35 + h * 0.022 usingSpringWithDamping:0.72 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction
                                     animations:^{ bar.transform = CGAffineTransformIdentity; } completion:nil];
                }
                if (h % 6) continue;
                UILabel *hour = words(hourText(h), 13, UIFontWeightMedium, 0.65);
                hour.numberOfLines = 1;
                hour.frame = CGRectMake(h * step, tall + 8, step * 6, 18);
                [chart addSubview:hour];
            }
            [self add:chart at:CGRectMake(kSide, y, inner, tall + 28)];
            break;
        }
        case PageDay: {
            CGFloat y = size.height * 0.3;
            y = [self write:words(@"Your biggest day", 22, UIFontWeightSemibold, 0.8) at:y] + 4;
            NSDateFormatter *formatter = [NSDateFormatter new];
            [formatter setLocalizedDateFormatFromTemplate:@"EEEE d MMMM"];
            UILabel *day = words(_facts.bestDay ? [formatter stringFromDate:_facts.bestDay] : @"Not yet", 52, UIFontWeightHeavy, 1);
            y = [self write:day at:y] + 14;
            y = [self write:words([NSString stringWithFormat:@"%lld minutes in one day", _facts.bestDayMs / 60000], 22, UIFontWeightBold, 1) at:y] + 34;
            if (_facts.streak > 1) [self write:words([NSString stringWithFormat:@"And %@ in a row with music in them.", plural(_facts.streak, @"day")], 19, UIFontWeightMedium, 0.8) at:y];
            break;
        }
        default: {
            CGFloat y = top;
            y = [self write:words(@"Your recap", 17, UIFontWeightSemibold, 0.7) at:y];
            y = [self write:words(_period, 38, UIFontWeightHeavy, 1) at:y] + 20;
            CGFloat side = (inner - 12) / 2, room = bottom - 64 - y;
            side = MIN(side, room * 0.36);
            [self add:coverView(stats.artists.firstObject.name, [_facts uriOf:stats.artists.firstObject], side) at:CGRectMake(kSide, y, side, side)];
            UILabel *minutes = words([NSString stringWithFormat:@"%@\nminutes", [NSNumberFormatter localizedStringFromNumber:@(stats.ms / 60000) numberStyle:NSNumberFormatterDecimalStyle]], 34, UIFontWeightHeavy, 1);
            minutes.numberOfLines = 2;
            [self add:minutes at:CGRectMake(kSide + side + 16, y, inner - side - 16, side)];
            y += side + 24;
            CGFloat half = inner / 2 - 8, row = MIN(30, (bottom - 64 - y - 28) / 5);
            for (NSUInteger c = 0; c < 2; c++) {
                UIView *column = [UIView new];
                UILabel *head = words(c ? @"Songs" : @"Artists", 14, UIFontWeightSemibold, 0.65);
                head.frame = CGRectMake(0, 0, half, 20);
                [column addSubview:head];
                NSArray<SGStatEntry *> *entries = c ? stats.tracks : stats.artists;
                for (NSUInteger i = 0; i < entries.count; i++) {
                    UILabel *name = words([NSString stringWithFormat:@"%lu  %@", (unsigned long)i + 1, shortName(entries[i].name)], 17, UIFontWeightBold, 1);
                    name.numberOfLines = 1;
                    name.adjustsFontSizeToFitWidth = NO;
                    name.frame = CGRectMake(0, 24 + i * row, half, row);
                    [column addSubview:name];
                }
                [self add:column at:CGRectMake(kSide + c * (half + 16), y, half, 24 + 5 * row)];
            }
            UIButtonConfiguration *look = [UIButtonConfiguration filledButtonConfiguration];
            look.title = @"Share";
            look.image = [UIImage systemImageNamed:@"square.and.arrow.up"];
            look.imagePadding = 8;
            look.baseBackgroundColor = UIColor.whiteColor;
            look.baseForegroundColor = UIColor.blackColor;
            look.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
            __weak SGRecapPage *weakSelf = self;
            UIButton *share = [UIButton buttonWithConfiguration:look primaryAction:[UIAction actionWithHandler:^(UIAction *action) { [weakSelf share:(UIView *)action.sender]; }]];
            [self add:share at:CGRectMake(kSide, bottom - 48, inner, 48)];
        }
    }
}

// The last page as a picture, without its buttons and bars.
- (void)share:(UIView *)button {
    UIView *cross = [_card viewWithTag:71];
    NSArray<UIView *> *away = [_bars arrayByAddingObjectsFromArray:@[button, cross]];
    for (UIView *view in away) view.hidden = YES;
    UIImage *picture = [[[UIGraphicsImageRenderer alloc] initWithSize:_card.bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [self->_card drawViewHierarchyInRect:self->_card.bounds afterScreenUpdates:YES];
    }];
    for (UIView *view in away) view.hidden = NO;
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[picture] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = button;
    [self presentViewController:sheet animated:YES completion:nil];
}

// The minutes run up fast and land softly.
- (void)countUp {
    if (_still) {
        _number.text = [NSNumberFormatter localizedStringFromNumber:@(_numberTo) numberStyle:NSNumberFormatterDecimalStyle];
        return;
    }
    _numberFrom = CACurrentMediaTime() + 0.25;
    _count = [CADisplayLink displayLinkWithTarget:self selector:@selector(counts:)];
    [_count addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)counts:(CADisplayLink *)link {
    double t = MAX(0, MIN(1, (link.targetTimestamp - _numberFrom) / 1.7)), gone = 1 - pow(1 - t, 4);
    NSString *text = [NSNumberFormatter localizedStringFromNumber:@(llround(_numberTo * gone)) numberStyle:NSNumberFormatterDecimalStyle];
    if (![text isEqualToString:_number.text]) _number.text = text;
    if (t < 1) return;
    [_count invalidate];
    _count = nil;
}

@end

void SGRecapShow(NSString *period, int64_t since) {
    SGRecapFacts *facts = [SGRecapFacts since:since];
    UIViewController *top = SGTopController();
    if (!facts.stats.plays) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Nothing to recap yet" message:@"Listen with Record plays on, or import Spotify's data export." preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
        [top presentViewController:alert animated:YES completion:nil];
        return;
    }
    [top presentViewController:[[SGRecapPage alloc] initWithPeriod:period facts:facts] animated:YES completion:nil];
}
