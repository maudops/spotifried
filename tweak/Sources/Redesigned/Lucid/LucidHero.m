#import "../../Core/SGLog.h"
#import "LucidHero.h"
#import "LucidCard.h"
#import "LucidTabs.h"
#import "SGRLucid.h"
#import <objc/runtime.h>
#import <Vision/Vision.h>
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRMusicIcons.h"
#import "Shared/Player/PlayerState.h"

static const CGFloat kThumb = 46, kName = 58, kPlay = 34;

CGFloat SGRLucidHeroHeight(CGFloat width) { return width + 8 + kName + 16 + kThumb + 12; }

static void away(dispatch_block_t work) { dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), work); }

static CGRect filling(CGSize picture, CGRect box) {
    CGFloat s = MAX(box.size.width / MAX(1, picture.width), box.size.height / MAX(1, picture.height));
    CGSize size = CGSizeMake(picture.width * s, picture.height * s);
    return CGRectMake(CGRectGetMidX(box) - size.width / 2, CGRectGetMidY(box) - size.height / 2, size.width, size.height);
}

// What is drawn so far kept as much as the gradient says.
static void keep(CGContextRef context, CGPoint from, CGPoint to, CGFloat a, CGFloat b, CGFloat whole, CGFloat none) {
    CGContextSetBlendMode(context, kCGBlendModeDestinationIn);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat at[2] = {whole, none};
    CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(id)[UIColor colorWithWhite:0 alpha:a].CGColor, (id)[UIColor colorWithWhite:0 alpha:b].CGColor], at);
    CGContextDrawLinearGradient(context, gradient, from, to, kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);
}

// The cover with its foot already faded, so nothing is masked while the page scrolls.
static void faded(UIImage *cover, CGFloat side, void (^done)(UIImage *picture)) {
    static char kFadedKey;
    UIImage *had = objc_getAssociatedObject(cover, &kFadedKey);
    if (had && fabs(had.size.width - side) < 1) { done(had); return; }
    away(^{
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.opaque = NO;
        UIImage *picture = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGContextSetInterpolationQuality(context.CGContext, kCGInterpolationHigh);
            [cover drawInRect:filling(cover.size, CGRectMake(0, 0, side, side))];
            keep(context.CGContext, CGPointZero, CGPointMake(0, side), 1, 0, 0.56, 1);
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            objc_setAssociatedObject(cover, &kFadedKey, picture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            done(picture);
        });
    });
}

static void thumb(UIImage *cover, void (^done)(UIImage *picture)) {
    static char kThumbKey;
    UIImage *had = objc_getAssociatedObject(cover, &kThumbKey);
    if (had) { done(had); return; }
    CGFloat side = kThumb * 3;
    away(^{
        UIImage *small = [cover imageByPreparingThumbnailOfSize:CGSizeMake(side, side)] ?: cover;
        dispatch_async(dispatch_get_main_queue(), ^{
            objc_setAssociatedObject(cover, &kThumbKey, small, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            done(small);
        });
    });
}

// Where to cut a band `tall` of the picture's height, its middle from 0 at the top to 1: on the eyes of the faces in it, else
// where there is least lettering, the nearest to a little over the middle.
static CGFloat bandAt(CGImageRef image, CGFloat tall) {
    VNDetectFaceRectanglesRequest *faces = [VNDetectFaceRectanglesRequest new];
    VNDetectTextRectanglesRequest *words = [VNDetectTextRectanglesRequest new];
    VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:image options:@{}];
    if (![handler performRequests:@[faces, words] error:NULL]) return 0.4;
    CGFloat sum = 0, weight = 0;
    for (VNFaceObservation *face in faces.results) {
        CGRect box = face.boundingBox;
        CGFloat size = box.size.width * box.size.height;
        if (size < 0.006) continue;
        sum += (1 - CGRectGetMaxY(box) + box.size.height * 0.42) * size;
        weight += size;
    }
    if (weight > 0) return sum / weight;
    CGFloat best = 0.4, least = CGFLOAT_MAX;
    for (CGFloat at = tall / 2; at <= 1 - tall / 2 + 0.001; at += 0.02) {
        CGFloat cost = fabs(at - 0.4) * 0.02;
        for (VNTextObservation *word in words.results) {
            CGRect box = word.boundingBox;
            CGFloat top = 1 - CGRectGetMaxY(box), foot = 1 - CGRectGetMinY(box);
            cost += MAX(0, MIN(foot, at + tall / 2) - MAX(top, at - tall / 2)) * box.size.width;
        }
        if (cost < least) least = cost, best = at;
    }
    return best;
}

void SGRLucidBandPicture(UIImage *cover, CGSize size, void (^done)(UIImage *picture)) {
    static char kBandKey, kAtKey;
    if (!cover.CGImage || size.width < 10) return;
    UIImage *had = objc_getAssociatedObject(cover, &kBandKey);
    if (had && CGSizeEqualToSize(had.size, size)) { done(had); return; }
    NSNumber *known = objc_getAssociatedObject(cover, &kAtKey);
    away(^{
        CGFloat at = known ? known.doubleValue : bandAt(cover.CGImage, size.height / size.width);
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.opaque = YES;
        UIImage *picture = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
            CGContextRef c = context.CGContext;
            CGContextSetInterpolationQuality(c, kCGInterpolationHigh);
            CGRect box = filling(cover.size, (CGRect){CGPointZero, size});
            box.origin.y = MIN(0, MAX(size.height - box.size.height, size.height * 0.5 - box.size.height * at));
            [cover drawInRect:box];
            CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
            CGFloat stops[3] = {0, 0.40, 0.82};
            CGGradientRef side = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(id)[UIColor colorWithWhite:0 alpha:0.84].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.56].CGColor, (id)[UIColor colorWithWhite:0 alpha:0].CGColor], stops);
            CGContextDrawLinearGradient(c, side, CGPointZero, CGPointMake(size.width, 0), kCGGradientDrawsAfterEndLocation);
            CGGradientRelease(side);
            CGColorSpaceRelease(space);
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            objc_setAssociatedObject(cover, &kAtKey, @(at), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(cover, &kBandKey, picture, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            done(picture);
        });
    });
}

#pragma mark - one of the strip

@interface SGRLucidPick : UIControl
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) UIImage *picture;
@property (nonatomic) BOOL heart;
@property (nonatomic, weak) UIView *tile;
@end
@implementation SGRLucidPick {
    UIImageView *_cover;
    SGRGlyphView *_glyph;
    UIView *_mark;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _cover = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kThumb, kThumb)];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    _cover.layer.cornerRadius = 9;
    _cover.layer.cornerCurve = kCACornerCurveContinuous;
    [self addSubview:_cover];
    _glyph = [[SGRGlyphView alloc] initWithSymbol:SGRLikedSymbol(YES) pointSize:20 weight:UIImageSymbolWeightRegular];
    _glyph.tintColor = UIColor.whiteColor;
    _glyph.center = _cover.center;
    _glyph.hidden = YES;
    [self addSubview:_glyph];
    _mark = [[UIView alloc] initWithFrame:CGRectMake(0, kThumb + 8, kThumb, 2)];
    _mark.backgroundColor = UIColor.whiteColor;
    _mark.layer.cornerRadius = 1;
    _mark.transform = CGAffineTransformMakeScale(0.001, 1);
    [self addSubview:_mark];
    self.alpha = 0.5;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    return self;
}
- (void)setName:(NSString *)name { _name = [name copy]; self.accessibilityLabel = name; }
- (void)setPicture:(UIImage *)picture {
    if (_picture == picture) return;
    _picture = picture;
    _glyph.hidden = !_heart;
    _cover.backgroundColor = _heart ? [UIColor colorWithWhite:1 alpha:0.14] : nil;
    __weak SGRLucidPick *weakSelf = self;
    if (_heart) _cover.image = nil;
    else thumb(picture, ^(UIImage *small) { SGRLucidPick *pick = weakSelf; if (pick && pick->_picture == picture && !pick->_heart) pick->_cover.image = small; });
}
// A heart was seen over another playlist's cover once, after Spotify swapped two shortcuts.
- (void)keepHeart {
    if (_heart && _cover.image) {
        SGTrace(@"lucid", @"top: %@ still had a cover", _name);
        _cover.image = nil;
    }
    if (_glyph.hidden == _heart) _glyph.hidden = !_heart;
}
- (void)stand:(BOOL)on {
    self.selected = on;
    self.alpha = on ? 1 : 0.5;
    self.transform = on ? CGAffineTransformMakeTranslation(0, -3) : CGAffineTransformIdentity;
    _mark.transform = on ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.001, 1);
}
@end

#pragma mark - the top

@interface SGRLucidHero () <SGPlayerStateObserver>
@end

@implementation SGRLucidHero {
    UIImageView *_cover, *_was;
    SGRGlyphView *_heart;
    UIView *_words;
    UILabel *_title, *_line;
    SGRGlyphButton *_play;
    CFTimeInterval _askedUntil;
    BOOL _askedPlays;
    UIScrollView *_strip;
    NSMutableArray<SGRLucidPick *> *_picks;
    UIImage *_shown;
    NSString *_address;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _picks = [NSMutableArray array];
    _was = [UIImageView new];
    _cover = [UIImageView new];
    _heart = [[SGRGlyphView alloc] initWithSymbol:SGRLikedSymbol(YES) pointSize:150 weight:UIImageSymbolWeightRegular];
    _heart.tintColor = [UIColor colorWithWhite:1 alpha:0.94];
    _heart.hidden = YES;
    _words = [UIView new];
    _title = [UILabel new];
    _line = [UILabel new];
    _title.textColor = UIColor.whiteColor;
    _line.textColor = [UIColor colorWithWhite:1 alpha:0.62];
    [_words addSubview:_title];
    [_words addSubview:_line];
    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.clipsToBounds = NO;
    _strip.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _play = [SGRGlyphButton buttonWithSymbol:@"play.fill" pointSize:kPlay - 6 title:@"Play"];
    _play.glyph.tintColor = UIColor.whiteColor;
    __weak SGRLucidHero *weakSelf = self;
    _play.onTap = ^{ [weakSelf play]; };
    for (UIView *part in @[_was, _cover, _heart, _words, _strip, _play]) [self addSubview:part];
    [self dress];
    SGAddPlayerStateObserver(self);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(askedElsewhere:) name:SGPlayerAskedNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dress) name:SGRLucidLookChanged object:nil];
    return self;
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (void)dress {
    _title.font = SGRLucidTitleFont(25);
    _line.font = SGRLucidFont(16, UIFontWeightMedium);
    [self setNeedsLayout];
}

// Only its keys take a touch: the cover's is the tile's over it.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return [hit isDescendantOfView:_strip] || [hit isDescendantOfView:_play] ? hit : nil;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _cover.frame = _was.frame = CGRectMake(0, 0, w, w);
    _heart.center = CGPointMake(w / 2, w * 0.47);
    CGFloat y = w + 8, first = 34, second = 20;
    _words.frame = CGRectMake(24, y, w - 24 - 17 - 44 - 10, kName);
    _title.frame = CGRectMake(0, 0, _words.bounds.size.width, first);
    _line.frame = CGRectMake(0, first, _words.bounds.size.width, second);
    _play.frame = CGRectMake(w - 17 - 44, y + (kName - 44) / 2, 44, 44);
    _strip.frame = CGRectMake(0, y + kName + 16 - 4, w, kThumb + 16);
    CGFloat gap = MAX(8, (w - 48 - 6 * kThumb) / 5), x = 24;
    for (SGRLucidPick *pick in _picks) {
        pick.bounds = CGRectMake(0, 0, kThumb, kThumb + 12);
        pick.center = CGPointMake(x + kThumb / 2, 4 + (kThumb + 12) / 2);
        x += kThumb + gap;
    }
    _strip.contentSize = CGSizeMake(MAX(0, x - gap + 24), _strip.bounds.size.height);
}

- (void)setCount:(NSInteger)count {
    if ((NSInteger)_picks.count == count) return;
    while ((NSInteger)_picks.count > count) { [_picks.lastObject removeFromSuperview]; [_picks removeLastObject]; }
    while ((NSInteger)_picks.count < count) {
        SGRLucidPick *pick = [[SGRLucidPick alloc] initWithFrame:CGRectMake(0, 0, kThumb, kThumb + 12)];
        [pick addTarget:self action:@selector(picked:) forControlEvents:UIControlEventTouchUpInside];
        [pick stand:(NSInteger)_picks.count == _chosen];
        [_picks addObject:pick];
        [_strip addSubview:pick];
    }
    if (_chosen >= count) _chosen = 0;
    [self setNeedsLayout];
}

- (void)item:(NSInteger)item name:(NSString *)name picture:(UIImage *)picture heart:(BOOL)heart tile:(UIView *)tile {
    if (item < 0 || item >= (NSInteger)_picks.count) return;
    SGRLucidPick *pick = _picks[(NSUInteger)item];
    BOOL renamed = name.length && ![pick.name isEqualToString:name];
    if (renamed) pick.name = name;
    pick.tile = tile;
    if (picture && pick.picture != picture) SGTrace(@"lucid", @"top: %ld %@ picture %p %@ heart %d", (long)item, pick.name, picture, NSStringFromCGSize(picture.size), heart);
    if (picture) pick.heart = heart, pick.picture = picture;
    [pick keepHeart];
    if (item == _chosen) [self show:NO];
}

- (void)picked:(SGRLucidPick *)pick {
    NSInteger item = (NSInteger)[_picks indexOfObject:pick];
    if (item == _chosen || item == NSNotFound) return;
    SGRLucidPick *old = _picks[(NSUInteger)_chosen];
    _chosen = item;
    void (^stand)(void) = ^{ [old stand:NO]; [pick stand:YES]; };
    if (UIAccessibilityIsReduceMotionEnabled()) stand();
    else [UIView animateWithDuration:0.4 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0 options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState animations:stand completion:nil];
    [_strip scrollRectToVisible:CGRectInset(pick.frame, -60, 0) animated:YES];
    [self show:YES];
    if (_chose) _chose(item);
}

// The chosen one's cover, name and light, over 0.45 s when it was picked.
- (void)show:(BOOL)moves {
    if (_chosen >= (NSInteger)_picks.count) return;
    SGRLucidPick *pick = _picks[(NSUInteger)_chosen];
    if (pick.name.length && ![_title.text isEqualToString:pick.name]) {
        _address = SGRLucidAddress(pick.tile);
        if (moves) {
            CATransition *fade = [CATransition animation];
            fade.duration = 0.3;
            [_words.layer addAnimation:fade forKey:@"words"];
        }
        _title.text = pick.name;
        NSString *kind = [_address componentsSeparatedByString:@":"].count > 1 ? [_address componentsSeparatedByString:@":"][1] : nil;
        _line.text = [_address hasSuffix:@":collection"] ? @"Playlist" : @{@"playlist": @"Playlist", @"album": @"Album", @"artist": @"Artist", @"show": @"Podcast", @"station": @"Radio"}[kind ?: @""];
        _play.hidden = !_address.length;
        _askedUntil = 0;
        [self showKey];
    }
    UIImage *picture = pick.picture;
    if (!picture || picture == _shown) return;
    BOOL first = !_shown;
    _shown = picture;
    if (pick.heart) {
        [self turnTo:nil heart:YES moves:moves || !first];
        UIImage *playing = SGRNowPlayingArtwork(NULL, NULL);
        if (playing) SGRLucidPageLight(self, playing);
        return;
    }
    SGRLucidPageLight(self, picture);
    __weak SGRLucidHero *weakSelf = self;
    faded(picture, self.bounds.size.width, ^(UIImage *ready) {
        SGRLucidHero *hero = weakSelf;
        if (hero && hero->_shown == picture) [hero turnTo:ready heart:NO moves:YES];
    });
}

- (void)turnTo:(UIImage *)picture heart:(BOOL)heart moves:(BOOL)moves {
    UIImageView *old = _cover;
    _cover = _was;
    _was = old;
    [_cover.layer removeAllAnimations];
    _cover.image = picture;
    _heart.hidden = NO;
    _cover.alpha = 0;
    [self insertSubview:_cover aboveSubview:_was];
    void (^turn)(void) = ^{
        self->_cover.alpha = 1;
        self->_was.alpha = 0;
        self->_heart.alpha = heart ? 1 : 0;
    };
    if (moves) [UIView animateWithDuration:0.45 delay:0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionAllowUserInteraction animations:turn completion:nil];
    else turn();
}

- (void)play {
    NSString *address = _address ?: SGRLucidAddress(_picks[(NSUInteger)_chosen].tile);
    if (!address.length) return;
    BOOL plays = [self plays];
    SGRLucidPlay(address);
    [self asked:!plays];
}

- (BOOL)plays { return CACurrentMediaTime() < _askedUntil ? _askedPlays : SGRLucidPlays(_address); }

// The key turns at the touch; Spotify's own word is 25 to 300 ms behind (the owner's presses, 2026-12-20), and is taken
// again once it has had the time.
- (void)asked:(BOOL)plays {
    _askedPlays = plays;
    _askedUntil = CACurrentMediaTime() + 2.5;
    [self showKey];
    __weak SGRLucidHero *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.55 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [weakSelf showKey]; });
}

// Paused or resumed from the bar or the player.
- (void)askedElsewhere:(NSNotification *)note {
    BOOL paused = [note.object boolValue];
    NSString *from = SGURIString(SGPlayerState().contextURI);
    if (_address.length && [[from componentsSeparatedByString:@":"].lastObject isEqualToString:[_address componentsSeparatedByString:@":"].lastObject]) [self asked:!paused];
}

- (void)showKey {
    BOOL plays = [self plays];
    NSString *symbol = plays ? @"pause.fill" : @"play.fill";
    if (![_play.glyph.symbol isEqualToString:symbol]) SGTrace(@"lucid", @"top key: %@ of %@", symbol, _address);
    SGRLucidSwap(_play.glyph, symbol, self.window != nil);   // the system's animated change stands still here as on the cards
    _play.accessibilityLabel = [plays ? @"Pause " : @"Play " stringByAppendingString:_title.text ?: @""];
}

- (void)playerStateDidChange:(SPTPlayerState *)state { [self showKey]; }
@end
