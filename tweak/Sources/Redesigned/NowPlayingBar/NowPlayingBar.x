#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRRepaint.h"
#import "Redesigned/Kit/SGRedesign.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRGlyph.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Player/NowPlayingExtras.h"
#import "Shared/Player/PlayerEvents.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Kit/SGRApple.h"
#import "NowPlayingBar.h"
#import <objc/message.h>
#import <objc/runtime.h>

UIView *SGRFindByIdentifier(UIView *root, NSString *identifier, const void *cacheKey);

static const CGFloat kCardRadius = 24;
static char kGlassKey, kProgressViewKey, kProgressAlphaKey, kNowPlayingBarTitleKey, kNowPlayingBarArtistKey;
static __weak UIVisualEffectView *sg_cardGlass;
static __weak UIView *sg_cardArtwork;
static __weak UIView *sg_cardContent;
static __weak UIView *sg_progressLine;
static char kBarTimeKey, kSolidCardKey;
static __weak UIView *sg_miniProgressView;
static __weak UIViewController *sg_container;
static BOOL sg_docked;
static CGRect sg_dockRow;   // window coordinates
static __weak UIView *sg_dockHost;
static NSTimer *sg_progressTimer;

CGRect SGRNowPlayingCardFrameIn(UIView *host, CGFloat *radius) {
    UIVisualEffectView *glass = sg_cardGlass;
    if (!glass.superview || !glass.window || glass.hidden || !host) return CGRectNull;
    if (radius) *radius = MIN(kCardRadius, glass.bounds.size.height / 2);
    return [host convertRect:glass.bounds fromView:glass];
}

CGRect SGRNowPlayingArtworkFrameIn(UIView *host) {
    UIView *artwork = sg_cardArtwork;
    if (!artwork.window || !host) return CGRectNull;
    return [host convertRect:artwork.bounds fromView:artwork];
}

CGFloat SGRNowPlayingArtworkRadius(void) {
    __block CGFloat radius = 0;
    SGForEachView(sg_cardArtwork, ^(UIView *v) { if (v.clipsToBounds) radius = MAX(radius, v.layer.cornerRadius); });
    return radius > 0 ? MIN(radius, sg_cardArtwork.bounds.size.width / 2) : 6;
}

static UIView *sg_tappedPill;
static CGRect sg_tappedFrame, sg_tappedArt;   // window coordinates
static CFTimeInterval sg_tappedAt;

UIView *SGRNowPlayingPillTapped(UIView *host, CGRect *pill, CGRect *artwork) {
    UIView *picture = sg_tappedPill;
    sg_tappedPill = nil;
    if (!picture || CACurrentMediaTime() - sg_tappedAt > 0.8) return nil;
    *pill = [host convertRect:sg_tappedFrame fromView:nil];
    *artwork = [host convertRect:sg_tappedArt fromView:nil];
    return picture;
}

static UIView *detectColoredCard(UIView *bar) {
    __block UIView *best = nil;
    __block CGFloat bestArea = 0;
    SGForEachView(bar, ^(UIView *v) {
        if ([v isKindOfClass:UIVisualEffectView.class] || SGKeepsColor(v) || !SGLooksLikeCard(v, v.layer.backgroundColor)) return;
        CGFloat area = v.bounds.size.width * v.bounds.size.height;
        if (area > bestArea) { bestArea = area; best = v; }
    });
    return best;
}

// Spotify 9.2.2 paints no card under the bar (every launch logged "now playing card (null)"), and the bar's own view
// is the whole screen (390x844), so a box around its labels, images and buttons wandered with every layout: off the
// screen at launch, a 44pt capsule over the title, 616pt wide while the title's scrolling copy was out to the left
// (device log, 0.65.1). The row is the nearest view around the track info (NowPlaying_BarImpl.InformationCollectionView)
// that spans most of the bar's width and is no taller than a bar.
static UIView *barRow(UIView *bar) {
    static Class info;
    if (!info) info = SGClassNamed(@"_TtC18NowPlaying_BarImpl25InformationCollectionView");
    if (!info) return nil;
    __block UIView *track = nil;
    SGForEachView(bar, ^(UIView *v) {
        if (!track && [v isKindOfClass:info] && v.window && !v.hidden) track = v;
    });
    CGFloat wide = bar.bounds.size.width * 0.8;
    for (UIView *v = track.superview; v && v != bar; v = v.superview) {
        CGSize size = v.bounds.size;
        if (size.height > 120) break;
        if (size.width >= wide && size.height >= 40) return v;
    }
    return nil;
}

static void roundView(UIView *view, CGFloat radius) {
    view.layer.cornerRadius = radius;
    view.layer.cornerCurve = kCACornerCurveContinuous;
}

static CGFloat progressThickness(void) {
    if (SGRAppleTheme()) return 0;   // the Music app's bar says nothing of the time
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    return [defaults objectForKey:SGRKeyNowPlayingProgressThickness]
        ? MIN(5, MAX(0, [defaults doubleForKey:SGRKeyNowPlayingProgressThickness])) : 2;
}

// How the song's progress is drawn on the bar, from the theme's MiniPlayer { -sg-progress }: a line along the bottom,
// the whole card filling with the accent colour, or a light running round the card's edge.
typedef NS_ENUM(NSInteger, SGRProgressStyle) { SGRProgressLine, SGRProgressFill, SGRProgressEdge };
static SGRProgressStyle progressStyle(void) {
    static SGRProgressStyle style;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *word = SGStyleLaunchValue(@"MiniPlayer", @"-sg-progress").firstObject;
        style = [word isEqualToString:@"fill"] ? SGRProgressFill : [word isEqualToString:@"edge"] ? SGRProgressEdge : SGRProgressLine;
    });
    return style;
}

@interface SGRMiniProgressView : UIView
- (void)setProgress:(CGFloat)progress thickness:(CGFloat)thickness;
@end

@implementation SGRMiniProgressView {
    UIView *_track;
    UIView *_fill;
    CAShapeLayer *_edge;
    CGFloat _progress;
    CGFloat _thickness;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = NO;
    self.clipsToBounds = YES;
    _track = [UIView new];
    _track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.15];
    _fill = [UIView new];
    _fill.backgroundColor = SGRAccent();
    [self addSubview:_track];
    [self addSubview:_fill];
    if (progressStyle() == SGRProgressFill) {
        _track.hidden = YES;
        _fill.alpha = 0.28;
    } else if (progressStyle() == SGRProgressEdge) {
        _track.hidden = _fill.hidden = YES;
        _edge = [CAShapeLayer layer];
        _edge.fillColor = nil;
        _edge.lineCap = kCALineCapRound;
        [self.layer addSublayer:_edge];
    }
    return self;
}

- (void)setProgress:(CGFloat)progress thickness:(CGFloat)thickness {
    _progress = MIN(1, MAX(0, progress));
    // The accent can follow the song, so it is read again as the line moves.
    UIColor *accent = SGRAccent();
    if (![_fill.backgroundColor isEqual:accent]) _fill.backgroundColor = accent;
    _thickness = MIN(5, MAX(0, thickness));
    self.hidden = _thickness <= 0;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    // Flush with the card's bottom edge, end to end: the view clips to the card's corners, so the line follows them.
    CGFloat width = self.bounds.size.width;
    CGFloat fillY = self.bounds.size.height - _thickness;
    _track.frame = CGRectMake(0, fillY, width, _thickness);
    _fill.frame = progressStyle() == SGRProgressFill ? CGRectMake(0, 0, width * _progress, self.bounds.size.height)
                                                     : CGRectMake(0, fillY, width * _progress, _thickness);
    if (!_edge) return;
    // round the card from the middle of its top edge, clockwise, half the stroke inside so the clip keeps all of it
    CGRect b = CGRectInset(self.bounds, _thickness / 2, _thickness / 2);
    if (b.size.width < 1 || b.size.height < 1) return;
    CGFloat r = MIN(MAX(0, self.layer.cornerRadius - _thickness / 2), MIN(b.size.width, b.size.height) / 2);
    CGFloat left = CGRectGetMinX(b), right = CGRectGetMaxX(b), top = CGRectGetMinY(b), bottom = CGRectGetMaxY(b);
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(CGRectGetMidX(b), top)];
    [path addArcWithCenter:CGPointMake(right - r, top + r) radius:r startAngle:-M_PI_2 endAngle:0 clockwise:YES];
    [path addArcWithCenter:CGPointMake(right - r, bottom - r) radius:r startAngle:0 endAngle:M_PI_2 clockwise:YES];
    [path addArcWithCenter:CGPointMake(left + r, bottom - r) radius:r startAngle:M_PI_2 endAngle:M_PI clockwise:YES];
    [path addArcWithCenter:CGPointMake(left + r, top + r) radius:r startAngle:M_PI endAngle:M_PI + M_PI_2 clockwise:YES];
    [path addLineToPoint:CGPointMake(CGRectGetMidX(b), top)];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _edge.frame = self.bounds;
    _edge.path = path.CGPath;
    _edge.lineWidth = _thickness;
    _edge.strokeColor = _fill.backgroundColor.CGColor;
    _edge.strokeEnd = _progress;
    [CATransaction commit];
}
@end

// Spotify's own line, a thin view as wide as most of the card along its bottom edge, just inside or just under it.
static BOOL isProgressLine(UIView *view, UIView *card) {
    if (view == card || !view.superview || [view isKindOfClass:SGRMiniProgressView.class]
        || [view.superview isKindOfClass:SGRMiniProgressView.class]) return NO;
    CGSize size = view.bounds.size;
    if (size.height <= 0 || size.height > 10 || size.width < MAX(200, card.bounds.size.width * 0.7)) return NO;
    CGRect frame = [view convertRect:view.bounds toView:card];
    CGFloat bottom = card.bounds.size.height;
    return CGRectGetMaxY(frame) >= bottom - 14 && CGRectGetMinY(frame) <= bottom + 14;
}

static void updateMiniProgress(void) {
    UIView *line = sg_progressLine;
    UIView *custom = sg_miniProgressView;
    if (!custom) return;
    // isDescendantOfView:, not SGIsInside, which says no to anything on glass, where this line is (the phone, 2026-12-10)
    UIView *bar = sg_container.viewIfLoaded ?: sgr_nowPlayingRoot;
    BOOL transitioning = !bar || ![custom isDescendantOfView:bar] || SGPlayerTransitionEnds() > 0;
    if (line) {
        NSNumber *originalAlpha = objc_getAssociatedObject(line, &kProgressAlphaKey);
        BOOL hideOriginal = !transitioning && SGIsInside(line, sgr_nowPlayingRoot);
        if (originalAlpha) line.alpha = hideOriginal ? 0 : originalAlpha.doubleValue;
    }
    custom.hidden = transitioning || progressThickness() <= 0;
    if (transitioning) return;

    SPTPlayerState *state = SGPlayerState();
    double position = state.isPaused ? state.positionAsOfTimestamp : state.position;
    CGFloat progress = state.duration > 0 ? (CGFloat)(position / state.duration) : 0;
    [(SGRMiniProgressView *)custom setProgress:progress thickness:progressThickness()];
}

// Ten ticks a second while the line is on screen and the app in front; off the screen it stops, and the bar's next
// layout or the app coming back starts it again.
static void startProgressTimer(void) {
    if (sg_progressTimer || !sg_miniProgressView.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    sg_progressTimer = [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        if (!sg_miniProgressView.window || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
            [timer invalidate];
            sg_progressTimer = nil;
            return;
        }
        updateMiniProgress();
    }];
    [NSRunLoop.mainRunLoop addTimer:sg_progressTimer forMode:NSRunLoopCommonModes];
}

// The line runs along the bottom of the glass the bar is drawn on (`host`, its content view), which has the card's
// frame. Spotify's own line is looked for in the whole bar, measured against the card: it need not sit inside it.
static void ensureMiniProgress(UIView *card, UIView *host, CGFloat radius) {
    __block UIView *line = SGRFindByIdentifier(sgr_nowPlayingRoot ?: card, @"now-playing-bar-duration", &kBarTimeKey);
    SGForEachView(sgr_nowPlayingRoot ?: card, ^(UIView *view) {
        if (!line && isProgressLine(view, card)) line = view;
    });

    if (sg_progressLine && sg_progressLine != line) {
        NSNumber *oldAlpha = objc_getAssociatedObject(sg_progressLine, &kProgressAlphaKey);
        if (oldAlpha) sg_progressLine.alpha = oldAlpha.doubleValue;
    }
    sg_progressLine = line;
    if (line && !objc_getAssociatedObject(line, &kProgressAlphaKey)) {
        objc_setAssociatedObject(line, &kProgressAlphaKey, @(line.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    SGRMiniProgressView *progress = objc_getAssociatedObject(host, &kProgressViewKey);
    if (!progress) {
        progress = [[SGRMiniProgressView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(host, &kProgressViewKey, progress, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (progress.superview != host) [host addSubview:progress];
    if (![host.superview isKindOfClass:UIVisualEffectView.class]) [host sendSubviewToBack:progress];
    else [host bringSubviewToFront:progress];
    progress.frame = host.bounds;
    progress.layer.cornerRadius = radius;
    progress.layer.cornerCurve = kCACornerCurveContinuous;
    sg_miniProgressView = progress;
    updateMiniProgress();
    startProgressTimer();
}

static UIImage *customCardCover(void) {
    SPTPlayerTrack *track = SGPlayerState().track;
    NSString *uri = SGURIString(track.URI);
    if (!uri.length) return nil;
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    NSString *albumURI = [metadata[@"album_uri"] isKindOfClass:NSString.class] ? metadata[@"album_uri"] : nil;
    NSString *path = SGTrackArtworkCoverPath(SGTrackEditFor(uri, albumURI));
    return SGCoverImageAtPath(path);
}

// Whether an image view covers most of `square`: the square is a picture, not a button around a glyph.
static BOOL filledByImage(UIView *square) {
    CGFloat side = square.bounds.size.width * 0.8;
    __block BOOL filled = NO;
    SGForEachView(square, ^(UIView *v) {
        if (!filled && [v isKindOfClass:UIImageView.class] && v.bounds.size.width >= side && v.bounds.size.height >= side) filled = YES;
    });
    return filled;
}

static void restyleCardContent(UIView *card) {
    if (!card || !SGIsInside(card, sgr_nowPlayingRoot)) return;
    sg_cardContent = card;
    UIImage *customCover = customCardCover();
    SPTPlayerTrack *track = SGPlayerState().track;
    if (track) {
        NSDictionary *metadata = [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
        NSString *albumURI = [metadata[@"album_uri"] isKindOfClass:NSString.class] ? metadata[@"album_uri"] : nil;
        NSDictionary *edit = SGTrackEditFor(SGURIString(track.URI), albumURI);
        NSString *titleText = [edit[@"title"] isKindOfClass:NSString.class] && ((NSString *)edit[@"title"]).length ? edit[@"title"] : track.trackTitle;
        NSString *artistText = [edit[@"artist"] isKindOfClass:NSString.class] && ((NSString *)edit[@"artist"]).length ? edit[@"artist"] : track.artistName;
        UILabel *title = (UILabel *)SGRFindByIdentifier(card, @"now-playing-title-label", &kNowPlayingBarTitleKey);
        UILabel *artist = (UILabel *)SGRFindByIdentifier(card, @"now-playing-subtitle-label", &kNowPlayingBarArtistKey);
        if ([title isKindOfClass:UILabel.class] && titleText.length && ![title.text isEqualToString:titleText]) title.text = titleText;
        if ([artist isKindOfClass:UILabel.class] && artistText.length && ![artist.text isEqualToString:artistText]) artist.text = artistText;
        // Some full cards have no identifiers. They still need the title line, never an artist as the title.
        // Spotify's bar is a carousel (InformationCollectionView): the previous and next tracks' cells sit beside the
        // current one, hidden, their titles on the same line. Only labels shown on the card count, and the artist is
        // the first one below the title: taking "the second label" wrote the artist over the current title and the
        // current title over the next track's (album and artist pages, tree of 2026-11-26).
        if (!title || !artist) {
            NSMutableArray<UILabel *> *labels = [NSMutableArray array];
            CGRect visible = card.bounds;
            SGForEachView(card, ^(UIView *v) {
                if (![v isKindOfClass:UILabel.class] || !v.window || !((UILabel *)v).text.length) return;
                for (UIView *up = v; up && up != card; up = up.superview) {
                    if (up.hidden || up.alpha < 0.01) return;
                }
                CGRect frame = [v convertRect:v.bounds toView:card];
                if (!CGRectIntersectsRect(CGRectInset(frame, 1, 1), visible)) return;
                [labels addObject:(UILabel *)v];
            });
            [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
                CGRect af = [a convertRect:a.bounds toView:card];
                CGRect bf = [b convertRect:b.bounds toView:card];
                return af.origin.y < bf.origin.y ? NSOrderedAscending : (af.origin.y > bf.origin.y ? NSOrderedDescending : NSOrderedSame);
            }];
            UILabel *titleLabel = [title isKindOfClass:UILabel.class] ? title : labels.firstObject;
            if (![title isKindOfClass:UILabel.class] && titleText.length && titleLabel) titleLabel.text = titleText;
            if (![artist isKindOfClass:UILabel.class] && artistText.length && titleLabel) {
                CGFloat titleBottom = CGRectGetMinY([titleLabel convertRect:titleLabel.bounds toView:card]) + 4;
                for (UILabel *label in labels) {
                    if (label == titleLabel || CGRectGetMinY([label convertRect:label.bounds toView:card]) < titleBottom) continue;
                    label.text = artistText;
                    break;
                }
            }
        }
    }
    if (customCover) {
        SGForEachView(card, ^(UIView *v) {
            if ([v isKindOfClass:UIImageView.class]) {
                UIImageView *image = (UIImageView *)v;
                if (CGRectGetWidth(image.bounds) >= 36 && CGRectGetWidth(image.bounds) <= 500) {
                    image.image = customCover;
                    image.contentMode = UIViewContentModeScaleAspectFill;
                    image.clipsToBounds = YES;
                }
            }
        });
    }
    // The cover: a square of 36-48pt that an image fills. The device and play buttons are 44pt squares too, rounded,
    // but their glyph is 24pt; taking the last rounded square took the play button (device log: "artwork {{330, 703},
    // {44, 44}}"), so the player's cover flew out of it and the buttons were rounded and clipped as if they were art.
    // With more than one, the leading one.
    __block UIView *cover = nil;
    __block CGFloat coverX = CGFLOAT_MAX;
    SGForEachView(card, ^(UIView *v) {
        CGSize size = v.bounds.size;
        BOOL square = size.width >= 36 && size.width <= 48 && fabs(size.width - size.height) < 1;
        if (!square || v.layer.cornerRadius <= 0 || !filledByImage(v)) return;
        CGFloat x = SGFrameIn(v, card).origin.x;
        if (x < coverX) { cover = v; coverX = x; }
    });
    if (!cover) return;
    CGSize size = cover.bounds.size;
    CGFloat radius = SGFlag(SGRKeyNowPlayingRoundedArtwork, NO) ? MIN(9, size.width * 0.22) : size.width / 2;
    UIView *outer = cover;
    for (UIView *u = cover; u && u != card && CGSizeEqualToSize(u.bounds.size, size); u = u.superview) {
        roundView(u, radius);
        u.clipsToBounds = YES;
        outer = u;
    }
    sg_cardArtwork = outer;
}


#pragma mark - docked beside the tab bar's buttons

// Minimized, the card does not shrink into the row: scaled to fit it, its text and cover came out too small to read
// (about 0.7 of their size). The row gets a pill of the mod's own, as high as the round buttons beside it, with only
// what is needed at that size: the cover, the title on one line and play/pause. It reads the track off the player and
// the cover off the card, and every tap on it is passed on to Spotify's own card or to the player.

static const CGFloat kPillHeight = 48, kPillInset = 4, kPillGap = 10, kToggleWidth = 44;

@interface SGRMiniPlayer : UIVisualEffectView
@property (nonatomic, readonly) UIImageView *cover;
@property (nonatomic, readonly) UILabel *title;
@property (nonatomic, readonly) UIView *titleClip;
@property (nonatomic, readonly) UIButton *toggle;
@property (nonatomic, readonly) UIButton *open;
@property (nonatomic) BOOL paused;
- (void)showTitle:(NSString *)title cover:(UIImage *)cover paused:(BOOL)paused;
// Starts a long title scrolling again (an animation does not outlive the app in the background or the pill being off screen).
- (void)resumeMarquee;
@end

static void openPlayer(void);
static void togglePlayback(void);

@implementation SGRMiniPlayer {
    NSString *_marqueeKey;
}

- (instancetype)init {
    UIVisualEffect *effect = SGGlassEffect();
    if ([effect respondsToSelector:@selector(setInteractive:)]) ((void (*)(id, SEL, BOOL))objc_msgSend)(effect, @selector(setInteractive:), YES);
    if (!(self = [super initWithEffect:effect])) return nil;
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    SGShapeGlass(self, kPillHeight / 2, YES);

    // Behind everything: a touch anywhere on the pill but the button opens the player, and VoiceOver finds one element.
    _open = [UIButton buttonWithType:UIButtonTypeCustom];
    [_open addTarget:self action:@selector(opened) forControlEvents:UIControlEventTouchUpInside];
    _open.accessibilityTraits = UIAccessibilityTraitButton;
    [self.contentView addSubview:_open];

    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.backgroundColor = [UIColor colorWithWhite:1 alpha:0.12];
    _cover.userInteractionEnabled = NO;
    [self.contentView addSubview:_cover];

    // The title sits in a clip: a title that fits stays put, a longer one slides to its end and back so it can be read whole.
    _titleClip = [UIView new];
    _titleClip.clipsToBounds = YES;
    _titleClip.userInteractionEnabled = NO;
    [self.contentView addSubview:_titleClip];
    _title = [UILabel new];
    _title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    _title.textColor = SGRPrimary();
    _title.lineBreakMode = NSLineBreakByTruncatingTail;
    _title.numberOfLines = 1;
    _title.userInteractionEnabled = NO;
    [_titleClip addSubview:_title];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resumeMarquee) name:UIApplicationDidBecomeActiveNotification object:nil];

    _toggle = [UIButton buttonWithType:UIButtonTypeCustom];
    _toggle.tintColor = SGRPrimary();
    [_toggle addTarget:self action:@selector(toggled) forControlEvents:UIControlEventTouchUpInside];
    [self.contentView addSubview:_toggle];
    [self setPaused:YES];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    CGFloat side = bounds.size.height - 2 * kPillInset;
    _open.frame = bounds;
    BOOL rounded = SGFlag(SGRKeyNowPlayingRoundedArtwork, NO);
    CGFloat coverX = kPillInset + (rounded ? 2 : 0);
    _cover.frame = CGRectMake(coverX, kPillInset, side, side);
    _cover.layer.cornerRadius = rounded ? MIN(9, side * 0.22) : side / 2;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    CGFloat toggleWidth = MIN(kToggleWidth, bounds.size.width / 3);
    _toggle.frame = CGRectMake(bounds.size.width - toggleWidth - 6, 0, toggleWidth, bounds.size.height);
    CGFloat left = CGRectGetMaxX(_cover.frame) + kPillGap;
    _titleClip.frame = CGRectMake(left, 0, MAX(0, CGRectGetMinX(_toggle.frame) - kPillGap - left), bounds.size.height);
    [self layoutTitle];
}

static const CGFloat kMarqueeSpeed = 32, kMarqueePause = 1.4, kMarqueeFade = 18;

- (void)layoutTitle {
    CGFloat clip = _titleClip.bounds.size.width, height = _titleClip.bounds.size.height;
    CGFloat text = ceil([_title.text ?: @"" sizeWithAttributes:@{NSFontAttributeName: _title.font}].width);
    BOOL overflows = text > clip + 0.5 && clip > 0;
    BOOL moves = overflows && !UIAccessibilityIsReduceMotionEnabled();
    // Under Reduce Motion a long title is cut with an ellipsis instead, as before.
    CGRect frame = CGRectMake(0, 0, moves ? text : clip, height);
    NSString *key = [NSString stringWithFormat:@"%@|%.1f|%d", _title.text, clip, moves];
    if (!CGRectEqualToRect(_title.frame, frame)) _title.frame = frame;
    BOOL running = [_title.layer animationForKey:@"marquee"] != nil;
    if ([key isEqualToString:_marqueeKey] && running == moves) return;
    _marqueeKey = key;
    [_title.layer removeAnimationForKey:@"marquee"];
    // The right edge fades out while a title runs on past it.
    if (moves) {
        CAGradientLayer *mask = [CAGradientLayer layer];
        mask.frame = _titleClip.bounds;
        mask.startPoint = CGPointMake(0, 0.5);
        mask.endPoint = CGPointMake(1, 0.5);
        mask.colors = @[(id)UIColor.blackColor.CGColor, (id)UIColor.blackColor.CGColor, (id)UIColor.clearColor.CGColor];
        mask.locations = @[@0, @(MAX(0.5, 1 - kMarqueeFade / clip)), @1];
        _titleClip.layer.mask = mask;
    } else {
        _titleClip.layer.mask = nil;
    }
    if (!moves) return;
    CGFloat travel = text - clip + kMarqueeFade / 2;
    CGFloat run = travel / kMarqueeSpeed, total = 2 * kMarqueePause + 2 * run;
    CAKeyframeAnimation *slide = [CAKeyframeAnimation animationWithKeyPath:@"transform.translation.x"];
    slide.values = @[@0, @0, @(-travel), @(-travel), @0];
    slide.keyTimes = @[@0, @(kMarqueePause / total), @((kMarqueePause + run) / total), @((2 * kMarqueePause + run) / total), @1];
    slide.timingFunctions = @[
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut],
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear],
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut],
    ];
    slide.duration = total;
    slide.repeatCount = HUGE_VALF;
    slide.removedOnCompletion = NO;
    [_title.layer addAnimation:slide forKey:@"marquee"];
}

- (void)resumeMarquee {
    _marqueeKey = nil;
    [self setNeedsLayout];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)setPaused:(BOOL)paused {
    _paused = paused;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightSemibold];
    UIImage *glyph = [UIImage systemImageNamed:paused ? @"play.fill" : @"pause.fill" withConfiguration:config];
    if (_toggle.currentImage != glyph) [_toggle setImage:glyph forState:UIControlStateNormal];
    _toggle.accessibilityLabel = paused ? @"Play" : @"Pause";
}

- (void)showTitle:(NSString *)title cover:(UIImage *)cover paused:(BOOL)paused {
    if (title.length && ![_title.text isEqualToString:title]) {
        _title.text = title;
        [self setNeedsLayout];
    }
    _open.accessibilityLabel = _title.text;
    if (_cover.image != cover) _cover.image = cover;
    if (_paused != paused) {
        // The glyph swaps in place, so the button does not jump while the track goes on.
        [UIView transitionWithView:_toggle duration:SGRReduceMotion() ? 0 : 0.15 options:UIViewAnimationOptionTransitionCrossDissolve
                        animations:^{ [self setPaused:paused]; } completion:nil];
    }
}

- (void)opened {
    if (self.window) {
        sg_tappedPill = [self snapshotViewAfterScreenUpdates:NO];
        sg_tappedFrame = [self convertRect:self.bounds toView:nil];
        sg_tappedArt = [_cover convertRect:_cover.bounds toView:nil];
        sg_tappedAt = CACurrentMediaTime();
    }
    openPlayer();
}
- (void)toggled { togglePlayback(); }
@end

static SGRMiniPlayer *sg_mini;
static void refreshMini(void);

static SGRMiniPlayer *miniPlayer(void) {
    if (!sg_mini) {
        sg_mini = [SGRMiniPlayer new];
        sg_mini.alpha = 0;
        sg_mini.userInteractionEnabled = NO;
    }
    return sg_mini;
}

// The cover the card shows, which Spotify loads a moment after a new track: read off the card on each of its layout passes.
static UIImage *cardCover(void) {
    __block UIImage *image = nil;
    SGForEachView(sg_cardArtwork, ^(UIView *v) {
        if (!image && [v isKindOfClass:UIImageView.class]) image = ((UIImageView *)v).image;
    });
    return image;
}

static UIImage *currentCover(void) {
    SPTPlayerState *state = SGPlayerState();
    UIImage *custom = customCardCover();
    if (custom) return custom;
    NSString *artworkTrack = nil;
    UIImage *artwork = SGRNowPlayingArtwork(&artworkTrack, NULL);
    if (artwork && [artworkTrack isEqualToString:SGURIString(state.track.URI)]) return artwork;
    return cardCover();
}

static BOOL hasTrack(void) {
    return SGPlayerState().track.trackTitle.length > 0;
}

void SGRNowPlayingBarRefresh(void) {
    if (sg_cardContent && SGIsInside(sg_cardContent, sgr_nowPlayingRoot)) restyleCardContent(sg_cardContent);
    updateMiniProgress();
    [sg_mini setNeedsLayout];
    [sg_mini layoutIfNeeded];
    refreshMini();
}

BOOL SGRNowPlayingAvailable(void) {
    return hasTrack();
}

static void refreshMini(void) {
    SGRMiniPlayer *mini = sg_mini;
    if (!mini) return;
    SPTPlayerState *state = SGPlayerState();
    [mini showTitle:state.track.trackTitle cover:currentCover() paused:state.isPaused];
}

static void togglePlayback(void) {
    id<SPTPlayer> player = SGKaraokePlayer();
    if (!player) return;
    if (SGPlayerState().isPaused) [player resume:nil];
    else [player pause:nil];
}

// A tap on the pill is the card's own: Spotify's tap recognizer sits on the card or on a view around it, and is fired
// from the card outwards so the play button's own recognizer is never reached.
static void openPlayer(void) {
    UIView *stop = sg_container.viewIfLoaded;
    for (UIView *v = sgr_nowPlayingCard ?: sg_cardArtwork; v; v = v.superview) {
        if (SGRFireTapRecognizers(v)) return;
        if (v == stop) break;
    }
    SGLog(@"now playing pill: no tap recognizer found on the card to open the player with");
}

void SGROpenPlayer(void) { openPlayer(); }

@interface SGRMiniPlayerWatcher : NSObject <SGPlayerStateObserver>
@end

static NSUInteger sg_miniRefreshGeneration, sg_miniTrackGeneration;
static NSString *sg_miniTrackURI;

// Trace "barplay" (owner's report, 2026-11-26: on pause the audio stops at once but the card's own play button, which
// is Spotify's, changes late). Logs when the published state turns, and for two seconds after it every change of the
// Play/Pause word on the card's buttons, so the lag can be told apart: the state late, or the button behind the state.
static NSString *cardPlayWord(void) {
    __block NSString *word = nil;
    UIView *card = sgr_nowPlayingRoot ?: sgr_nowPlayingCard;
    SGForEachView(card, ^(UIView *v) {
        NSString *label = v.accessibilityLabel;
        if (word || ![v isKindOfClass:UIControl.class] || !label.length) return;
        if ([label rangeOfString:@"play" options:NSCaseInsensitiveSearch].location != NSNotFound
            || [label rangeOfString:@"pause" options:NSCaseInsensitiveSearch].location != NSNotFound) word = label;
    });
    return word;
}

static void traceBarPlay(BOOL paused) {
    static int lastPaused = -1;
    if (!SGTraceOn(@"barplay") || lastPaused == paused) return;
    lastPaused = paused;
    CFTimeInterval start = CACurrentMediaTime();
    __block NSString *seen = cardPlayWord();
    SGTrace(@"barplay", @"state paused=%d, card button \"%@\"", paused, seen);
    for (int i = 1; i <= 20; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 0.1 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            NSString *word = cardPlayWord();
            if ([word isEqualToString:seen] || word == seen) return;
            seen = word;
            SGTrace(@"barplay", @"+%.0f ms card button \"%@\"", (CACurrentMediaTime() - start) * 1000, word);
        });
    }
}

// The card's play button is Spotify's, and its icon follows the player's state, which after a pause comes back
// 0.3 to 1.3 s late (barplay trace, 0.71.0: "state paused=1, card button "Play"" together, well after the tap;
// a play comes back in about 50 ms). So its icon gives way to a glyph of the mod's that turns at the touch, as the
// player's does (Player/PlayerControls.x), and follows Spotify's button once the tap's hold is over.
static const NSTimeInterval kBarTapTrust = 2.0;   // past the latest pause the trace saw (1.65 s)
static char kBarPlayKey, kBarGlyphKey;
static __weak UIView *sg_barPlay;
static __weak SGRGlyphView *sg_barGlyph;
static CFTimeInterval sg_barTappedUntil;
static BOOL sg_barTappedPaused;

static NSString *barSymbol(BOOL paused) {
    return paused ? @"play.fill" : @"pause.fill";
}

// What Spotify's button offers ("Play" while paused); -1 when its label is neither, and the state decides.
static int barPausedNow(void) {
    NSString *word = cardPlayWord();
    if ([word caseInsensitiveCompare:@"Play"] == NSOrderedSame) return 1;
    if ([word caseInsensitiveCompare:@"Pause"] == NSOrderedSame) return 0;
    SPTPlayerState *state = SGPlayerState();
    return state ? state.isPaused : -1;
}

// Apple Music's card: the title alone, then play and next. Next stands where play is and play one place in, over the
// device button, whose place is kept so the title stops where it did.
static char kNextKey, kBarConnectKey;

static void appleTitle(UIView *cell) {
    SGForEachView(cell, ^(UIView *v) {
        if (![v.accessibilityIdentifier isEqualToString:@"Components.UI.PageInformationUnitNowPlayingBar"] || v.subviews.count < 2) return;
        UIView *name = v.subviews[0];
        for (UIView *line in v.subviews) if (line != name && line.alpha != 0) line.alpha = 0;
        CGAffineTransform middle = CGAffineTransformMakeTranslation(0, round(v.bounds.size.height / 2 - name.center.y));
        if (!CGAffineTransformEqualToTransform(name.transform, middle)) name.transform = middle;
    });
}

static void appleCard(UIView *root, UIView *play) {
    if (!SGRAppleTheme() || !root || !play) return;
    appleTitle(root);
    UIView *connect = SGRFindByIdentifier(root, @"Components.ConnectButtonOutputSwitcher", &kBarConnectKey);
    UIView *(^place)(UIView *) = ^UIView *(UIView *view) {
        while (view && ![view.superview isKindOfClass:UIStackView.class]) view = view.superview;
        return view;
    };
    UIView *playPlace = place(play), *connectPlace = connect ? place(connect) : nil;
    UIView *row = playPlace.superview;
    if (!row || connectPlace.superview != row || connectPlace.hidden) return;
    connectPlace.alpha = 0;
    connectPlace.userInteractionEnabled = NO;
    connectPlace.accessibilityElementsHidden = YES;
    CGAffineTransform back = CGAffineTransformMakeTranslation(connectPlace.center.x - playPlace.center.x, 0);
    if (!CGAffineTransformEqualToTransform(playPlace.transform, back)) playPlace.transform = back;
    SGRGlyphButton *next = objc_getAssociatedObject(row, &kNextKey);
    if (!next) {
        next = [SGRGlyphButton buttonWithSymbol:@"forward.fill" pointSize:18 title:@"Next track"];
        next.onTap = ^{ [(id<SPTPlayer>)SGKaraokePlayer() skipToNextTrackWithOptions:nil]; };
        objc_setAssociatedObject(row, &kNextKey, next, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (next.superview != row) [row addSubview:next];
    next.bounds = playPlace.bounds;
    next.center = playPlace.center;
}

static void refreshBarGlyph(void) {
    UIView *root = sgr_nowPlayingRoot;
    UIView *play = root ? SGRFindByIdentifier(root, @"SPTNowPlayingPlayButton", &kBarPlayKey) : nil;
    appleCard(root, play);
    UIButton *button = nil;
    for (UIView *sub in play.subviews) {
        if ([sub isKindOfClass:UIButton.class]) button = (UIButton *)sub;
    }
    int paused = barPausedNow();
    if (!button || paused < 0) return;
    SGRGlyphView *glyph = objc_getAssociatedObject(button, &kBarGlyphKey);
    if (!glyph) {
        glyph = [[SGRGlyphView alloc] initWithSymbol:barSymbol(paused) pointSize:20 weight:UIImageSymbolWeightSemibold];
        glyph.tintColor = UIColor.whiteColor;
        glyph.userInteractionEnabled = NO;
        objc_setAssociatedObject(button, &kBarGlyphKey, glyph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (glyph.superview != button) [button addSubview:glyph];
    [button bringSubviewToFront:glyph];
    glyph.frame = button.bounds;
    glyph.contentMode = UIViewContentModeCenter;
    // Spotify's icon, and any snapshot of it laid in while it turns.
    for (UIView *sub in button.subviews) {
        if (sub != glyph && [sub isKindOfClass:UIImageView.class]) SGRSuppress(sub);
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{ SGLog(@"now playing bar: play glyph over %@ in %@", NSStringFromClass(button.class), NSStringFromClass(play.class)); });
    sg_barPlay = play;
    sg_barGlyph = glyph;
    if (sg_barTappedUntil && CACurrentMediaTime() < sg_barTappedUntil && paused != sg_barTappedPaused) return;
    sg_barTappedUntil = 0;
    [glyph setSymbol:barSymbol(paused) animated:NO];
}

// Each song's words are a cell of their own, made after the card has been dressed.
%hook _TtC18NowPlaying_BarImpl17InformationCellV2
- (void)layoutSubviews {
    %orig;
    if (!SGRAppleTheme()) return;
    UIView *cell = (UIView *)self;
    for (UIView *sub in cell.subviews) [sub layoutIfNeeded];
    appleTitle(cell);
    __weak UIView *weakCell = cell;   // the words can come into the cell after its pass
    dispatch_async(dispatch_get_main_queue(), ^{ if (weakCell) appleTitle(weakCell); });
}
%end

%hook _TtC28EncoreConsumerMobile_BaseKit14PlayButtonView
- (void)uiButtonTapped {
    BOOL mine = (UIView *)self == sg_barPlay && sg_barGlyph;
    int wasPaused = mine ? barPausedNow() : -1;
    %orig;
    if (wasPaused < 0) return;
    sg_barTappedPaused = !wasPaused;
    sg_barTappedUntil = CACurrentMediaTime() + kBarTapTrust;
    [sg_barGlyph setSymbol:barSymbol(sg_barTappedPaused) animated:NO];
    SGTrace(@"barplay", @"tap while paused=%d, glyph turned at once", wasPaused);
    for (NSNumber *delay in @[@0.4, @(kBarTapTrust + 0.05), @3.0]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ refreshBarGlyph(); });
    }
}
%end

@implementation SGRMiniPlayerWatcher
- (void)playerStateDidChange:(SPTPlayerState *)state {
    BOOL tracedPaused = state.isPaused;
    dispatch_async(dispatch_get_main_queue(), ^{
        traceBarPlay(tracedPaused);
        refreshBarGlyph();
    });
    NSUInteger refreshGeneration = ++sg_miniRefreshGeneration;
    NSString *trackURI = SGURIString(state.track.URI);
    BOOL trackChanged = ![trackURI isEqualToString:sg_miniTrackURI];
    if (trackChanged) {
        sg_miniTrackURI = [trackURI copy];
        sg_miniTrackGeneration++;
    }
    NSUInteger generation = sg_miniTrackGeneration;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (refreshGeneration != sg_miniRefreshGeneration) return;
        // The queue ended with the bar minimized: the pill has nothing left to show, so the whole bar comes back.
        if (!hasTrack() && SGRTabBarMinimized()) SGRSetTabBarMinimized(NO, YES);
        refreshMini();
    });
    if (!trackChanged) return;
    // A new track's cover reaches the card a little after the state does.
    for (NSNumber *delay in @[@0.3, @1, @2.5]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (generation == sg_miniTrackGeneration) refreshMini();
        });
    }
}
@end

static SGRMiniPlayerWatcher *sg_miniWatcher;
static id sg_artworkObserver;

static void applyDock(BOOL animated) {
    UIView *view = sg_container.viewIfLoaded;
    UIView *host = sg_dockHost;
    UIVisualEffectView *glass = sg_cardGlass;
    if (!view || !host || !host.window || glass.superview != view) return;

    // Nothing is playing (or the player has not reported): there is no pill, and the card stays as Spotify has it.
    BOOL docked = sg_docked && hasTrack();
    SGRMiniPlayer *mini = miniPlayer();
    if (mini.superview != host) [host addSubview:mini];
    refreshMini();

    CGRect card = [host convertRect:glass.bounds fromView:glass];
    CGRect row = [host convertRect:sg_dockRow fromView:nil];
    // The pill is as high as the buttons beside it, and keeps their middle.
    CGRect pill = CGRectMake(row.origin.x, CGRectGetMidY(row) - kPillHeight / 2, row.size.width, kPillHeight);
    CGRect target = docked ? pill : card;
    CGFloat pillAlpha = docked ? 1 : 0, cardAlpha = docked ? 0 : 1;

    BOOL settled = CGRectEqualToRect(mini.frame, target) && mini.alpha == pillAlpha && view.alpha == cardAlpha;
    mini.userInteractionEnabled = docked;
    view.userInteractionEnabled = !docked;
    if (settled) return;

    // Out of sight, the pill waits on the card, so it comes out of it on the way down and goes back into it on the way up.
    if (mini.alpha < 0.01 && docked) {
        [mini resumeMarquee];
        [UIView performWithoutAnimation:^{
            mini.frame = card;
            [mini layoutIfNeeded];
        }];
    }
    void (^apply)(void) = ^{
        mini.frame = target;
        [mini layoutIfNeeded];
        mini.alpha = pillAlpha;
        view.alpha = cardAlpha;
    };
    if (!animated) {
        [UIView performWithoutAnimation:apply];
        return;
    }
    // A spring with no bounce: nothing was thrown, and it starts from wherever the pill is now if it is turned around.
    [UIView animateWithDuration:0.5 delay:0 usingSpringWithDamping:1 initialSpringVelocity:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:apply completion:nil];
}

void SGRDockNowPlayingCard(BOOL docked, CGRect row, UIView *host, BOOL animated) {
    sg_docked = docked;
    if (docked) sg_dockRow = row;
    if (host) sg_dockHost = host;
    applyDock(animated && !UIAccessibilityIsReduceMotionEnabled());
}

static void styleNowPlayingBar(UIViewController *container) {
    UIViewController *barVC = container.childViewControllers.firstObject;
    UIView *bar = barVC.viewIfLoaded ?: container.view;
    sgr_nowPlayingRoot = bar;
    sg_container = container;

    UIView *card = sgr_nowPlayingCard;
    if (!card || !SGIsInside(card, bar)) card = sgr_nowPlayingCard = detectColoredCard(bar) ?: barRow(bar);

    container.view.layer.backgroundColor = NULL;
    SGStripBackgrounds(bar);

    // The glass and its line belong to Spotify's card and to nothing else: without one (the bar before its first track,
    // or a layout this code does not know) Spotify's bar is left as it is, rather than a second bar drawn by a guess.
    CGRect frame = card ? SGFrameIn(card, container.view) : CGRectNull;
    if (CGRectIsNull(frame) || frame.size.height < 30 || frame.size.width < 100) {
        ((UIView *)objc_getAssociatedObject(container.view, &kGlassKey)).hidden = YES;
        sg_miniProgressView.hidden = YES;
        NSNumber *alpha = objc_getAssociatedObject(sg_progressLine, &kProgressAlphaKey);
        if (alpha) sg_progressLine.alpha = alpha.doubleValue;
        if (hasTrack()) {
            static dispatch_once_t missing;
            dispatch_once(&missing, ^{ SGLog(@"now playing card: none found with a track playing (bar %@)", NSStringFromCGRect(bar.frame)); });
            SGRDumpTreeOnce(@"now playing bar without a card", bar, 9);
        }
        return;
    }

    CGFloat radius = MIN(kCardRadius, frame.size.height / 2);
    roundView(card, radius);
    restyleCardContent(card);

    UIVisualEffectView *glass = SGGlassFor(container.view, &kGlassKey);
    if (glass.overrideUserInterfaceStyle != UIUserInterfaceStyleDark) glass.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    sg_cardGlass = glass;
    glass.hidden = NO;
    glass.frame = frame;
    SGShapeGlass(glass, radius, NO);
    // Under Reduce Transparency the engine makes the card opaque, over the glass: the line is on the card then.
    UIView *solid = SGRReduceTransparency() ? SGRFindByIdentifier(bar, @"SPTNowPlayingBar", &kSolidCardKey) : nil;
    ensureMiniProgress(card, solid ?: glass.contentView, radius);
    if (SGRAppleTheme()) refreshBarGlyph();
    // A new track can change the card's size and brings its cover; the pill follows them.
    if (sg_docked) applyDock(NO);
    else refreshMini();

    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGLog(@"now playing card %@ at %@ (bar %@, container %@), Spotify's line %@ %@", card.class, NSStringFromCGRect(frame),
              NSStringFromCGRect(bar.frame), NSStringFromCGRect(container.view.bounds), sg_progressLine.class,
              sg_progressLine ? NSStringFromCGRect(SGFrameIn(sg_progressLine, container.view)) : @"not found");
    });
    SGRDumpTreeOnce(@"now playing bar", card, 6);
}

%hook _TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController
- (void)viewDidLayoutSubviews {
    %orig;
    styleNowPlayingBar((UIViewController *)self);
}
%end

%hook _TtC18NowPlaying_BarImpl27NowPlayingBarViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *parent = ((UIViewController *)self).parentViewController;
    if ([NSStringFromClass(parent.class) containsString:@"NowPlayingBarContainer"]) styleNowPlayingBar(parent);
}
%end

%ctor {
    // The bar keeps the device and play buttons only: Spotify's own switch takes its add button away.
    SGRedesignForceFlags(@"now playing bar", @{@"ios-feature-nowplayingbar.add_button": @NO});
    if (!SGRedesignedUI()) return;
    // a stylesheet's MiniPlayer { -sg-component: spotify | eq-bars | terminal-prompt } keeps Spotify's own bar, which
    // the engine's components draw on (Core/Style/SGComponents.m); glass-now-playing-bar or none is this bar
    NSString *component = SGStyleComponent(@"MiniPlayer");
    if (component && ![component isEqualToString:@"glass-now-playing-bar"]) return;
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                      queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        startProgressTimer();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:SGPlayerTransitionNotification
                                                       object:nil
                                                       queue:NSOperationQueue.mainQueue
                                                  usingBlock:^(NSNotification *note) {
        updateMiniProgress();
    }];
    sg_miniWatcher = [SGRMiniPlayerWatcher new];
    SGAddPlayerStateObserver(sg_miniWatcher);
    [NSNotificationCenter.defaultCenter addObserverForName:SGLocalFileEditsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        refreshMini();
        dispatch_async(dispatch_get_main_queue(), ^{ refreshMini(); });
    }];
    sg_artworkObserver = [NSNotificationCenter.defaultCenter addObserverForName:SGRNowPlayingArtworkDidChangeNotification
                                                                          object:nil
                                                                           queue:NSOperationQueue.mainQueue
                                                                      usingBlock:^(NSNotification *note) {
        NSString *trackURI = SGURIString(SGPlayerState().track.URI);
        if ([note.userInfo[@"trackURI"] isEqualToString:trackURI]) refreshMini();
    }];
    SGRequireClasses(@[
        @"_TtC18NowPlaying_BarImpl36NowPlayingBarContainerViewController",
        @"_TtC18NowPlaying_BarImpl27NowPlayingBarViewController",
    ]);
}
