#import <CoreImage/CoreImage.h>
#import "Core/SGThemeOptions.h"
#import "Core/SGCore.h"
#import "SGRAmbient.h"
#import "SGRTokens.h"
#import "SGRPalette.h"
#import "SGRFluid.h"
#import "SGRBridges.h"
#import "SGRWallpaper.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Shared/Player/PlayerState.h"

// Blurred covers by image and blur amount, and cover colours by image, while the image lives (main thread only).
static NSMapTable<UIImage *, NSMutableDictionary<NSNumber *, UIImage *> *> *blurs(void) {
    static NSMapTable *table;
    if (!table) table = [NSMapTable weakToStrongObjectsMapTable];
    return table;
}

static NSMapTable<UIImage *, UIColor *> *colours(void) {
    static NSMapTable *table;
    if (!table) table = [NSMapTable weakToStrongObjectsMapTable];
    return table;
}

// A cover blurred by `amount` (0-100), worked on a small copy: the blur hides the detail a full size one would add.
static UIImage *blurredCover(UIImage *image, NSInteger amount) {
    CGFloat scale = 240 / MAX(1, MAX(image.size.width, image.size.height));
    CGSize size = CGSizeMake(round(image.size.width * scale), round(image.size.height * scale));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    UIImage *small = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:(CGRect){CGPointZero, size}];
    }];
    if (amount <= 0) return small;
    CIImage *input = [CIImage imageWithCGImage:small.CGImage];
    CIImage *output = [[input imageByClampingToExtent] imageByApplyingGaussianBlurWithSigma:amount * 0.3];
    output = [[output imageByApplyingFilter:@"CIColorControls" withInputParameters:@{kCIInputSaturationKey: @1.3}] imageByCroppingToRect:input.extent];
    static CIContext *context;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ context = [CIContext contextWithOptions:nil]; });
    CGImageRef cg = [context createCGImage:output fromRect:input.extent];
    if (!cg) return small;
    UIImage *result = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return result;
}

// A cover's colour lifted to read as a wash on the dark base, as Home's gradient lifts it.
static UIColor *lifted(UIColor *color) {
    CGFloat h, saturation, brightness, alpha;
    if (![color getHue:&h saturation:&saturation brightness:&brightness alpha:&alpha]) return color;
    return [UIColor colorWithHue:h saturation:MIN(1, saturation * 1.1) brightness:MIN(0.6, MAX(brightness, 0.1) * 1.9) alpha:1];
}

@implementation SGRAmbientView {
    UIImageView *_cover;
    SGRFluidLayer *_fluid;
    CAGradientLayer *_wash;
    UIView *_dim;
    NSUInteger _request;
    BOOL _pending;
    id _observer, _wallpaperObserver, _activeObserver;
    CGFloat _parallax;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _blur = 60;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    self.backgroundColor = SGRAmbientBase();
    _cover = [[UIImageView alloc] initWithFrame:self.bounds];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    [self addSubview:_cover];
    _wash = [CAGradientLayer layer];
    _wash.hidden = YES;
    [self.layer addSublayer:_wash];
    _dim = [[UIView alloc] initWithFrame:self.bounds];
    _dim.backgroundColor = [SGRAmbientBase() colorWithAlphaComponent:SGRAmbientDim];
    _dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:_dim];
    __weak SGRAmbientView *weakSelf = self;
    _observer = [NSNotificationCenter.defaultCenter addObserverForName:SGRNowPlayingArtworkDidChangeNotification object:nil
                                                                 queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        SGRAmbientView *strong = weakSelf;
        if (strong.followsPlaying && strong.mode != SGRAmbientWallpaper) [strong setNeedsRefresh];
    }];
    if (SGRLucidTheme()) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(setNeedsRefresh) name:SGRLucidLookChanged object:nil];
    _wallpaperObserver = [NSNotificationCenter.defaultCenter addObserverForName:SGRWallpaperDidChangeNotification object:nil
                                                                          queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        SGRAmbientView *strong = weakSelf;
        if (strong.mode == SGRAmbientWallpaper) [strong setNeedsRefresh];
    }];
    // the drift's animations are dropped while the app is in the background: started again as it comes back
    _activeObserver = [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
                                                                       queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        SGRAmbientView *strong = weakSelf;
        if (!strong || strong->_mode != SGRAmbientBlobs) return;
        strong->_fluid.moving = NO;
        strong->_fluid.moving = [strong drifts];
    }];
    return self;
}

// Held still under Reduce Motion and in Low Power Mode.
- (BOOL)drifts {
    return self.window && !_fluid.hidden && !SGRReduceMotion() && !NSProcessInfo.processInfo.lowPowerModeEnabled;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [NSNotificationCenter.defaultCenter removeObserver:_activeObserver];
    [NSNotificationCenter.defaultCenter removeObserver:_observer];
    [NSNotificationCenter.defaultCenter removeObserver:_wallpaperObserver];
}

// The photo overscans the view by the parallax amount on each side and moves with the phone by as much.
- (void)setParallax:(CGFloat)amount {
    if (_parallax == amount && (amount == 0) == (_cover.motionEffects.count == 0)) return;
    _parallax = amount;
    for (UIMotionEffect *effect in _cover.motionEffects.copy) [_cover removeMotionEffect:effect];
    if (amount > 0) {
        UIInterpolatingMotionEffect *x = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"center.x" type:UIInterpolatingMotionEffectTypeTiltAlongHorizontalAxis];
        x.minimumRelativeValue = @(-amount);
        x.maximumRelativeValue = @(amount);
        UIInterpolatingMotionEffect *y = [[UIInterpolatingMotionEffect alloc] initWithKeyPath:@"center.y" type:UIInterpolatingMotionEffectTypeTiltAlongVerticalAxis];
        y.minimumRelativeValue = @(-amount);
        y.maximumRelativeValue = @(amount);
        UIMotionEffectGroup *group = [UIMotionEffectGroup new];
        group.motionEffects = @[x, y];
        [_cover addMotionEffect:group];
    }
    [self setNeedsLayout];
}

- (void)setMode:(SGRAmbientMode)mode { if (_mode != mode) { _mode = mode; [self setNeedsRefresh]; } }
- (void)setBlur:(NSInteger)blur { if (_blur != blur) { _blur = blur; [self setNeedsRefresh]; } }
- (void)setFollowsPlaying:(BOOL)follows { if (_followsPlaying != follows) { _followsPlaying = follows; [self setNeedsRefresh]; } }
- (void)setArtwork:(UIImage *)artwork { if (_artwork != artwork) { _artwork = artwork; [self setNeedsRefresh]; } }

- (void)placeInPage:(UIView *)page {
    if (!page) return;
    if (self.superview != page) [page insertSubview:self atIndex:0];
    else if (page.subviews.firstObject != self) [page sendSubviewToBack:self];
    // From the top of the screen down, so the status bar's strip shows it too, across the page's own width. The
    // page's distance from the top is summed from its views' resting places, not converted through the window:
    // the side drawer slides the whole tab container aside, and a frame read mid-slide left the cover to one side
    // of Home once the drawer had closed (owner's screenshot 2026-11-24).
    CGFloat top = 0;
    for (UIView *v = page; v.superview; v = v.superview)
        top += v.center.y - v.bounds.size.height * v.layer.anchorPoint.y - v.superview.bounds.origin.y;
    CGFloat height = page.window ? page.window.bounds.size.height : page.bounds.size.height;
    CGRect frame = CGRectMake(page.bounds.origin.x, page.bounds.origin.y - top, page.bounds.size.width, height);
    if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wash.frame = self.bounds;
    CGRect cover = CGRectInset(self.bounds, -_parallax, -_parallax);
    if (!CGRectEqualToRect(_cover.frame, cover)) _cover.frame = cover;
    _fluid.frame = self.bounds;
    _fluid.visibleRect = self.bounds;
    [CATransaction commit];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    _fluid.moving = [self drifts];
    if (self.window && !_cover.image && SGRLucidTheme()) [self refresh];   // in the frame it comes in, or that one is black (film openliked1, Mac)
    if (self.window) [self setNeedsRefresh];
}

// Several settings changed in a row are shown once.
- (void)setNeedsRefresh {
    if (_pending) return;
    _pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_pending = NO;
        [self refresh];
    });
}

- (void)refresh {
    if (_mode == SGRAmbientWallpaper) {
        NSUInteger request = ++_request;
        _fluid.hidden = YES;
        _fluid.moving = NO;
        [self showWash:nil];
        _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:SGRWallpaperDim()];
        [self setParallax:SGRWallpaperParallax()];
        __weak SGRAmbientView *weakSelf = self;
        UIImage *known = SGRWallpaperImage(SGRWallpaperBlur(), ^(UIImage *image) {
            SGRAmbientView *strong = weakSelf;
            if (strong && request == strong->_request) [strong showCover:image];
        });
        if (known) [self showCover:known];
        return;
    }
    if (SGRLucidTheme()) {   // the card's own light, a little darker, so the card stands out from its page
        NSUInteger request = ++_request;
        _fluid.hidden = YES;
        _fluid.moving = NO;
        [self showWash:nil];
        [self setParallax:0];
        _dim.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28];
        SPTPlayerTrack *track = _followsPlaying || !_artwork ? SGPlayerState().track : nil;
        if (!track && !_artwork && !_cover.image) [self showCover:SGRLucidNoArt().light];
        __weak SGRAmbientView *weakSelf = self;
        if (!track && _artwork) SGRLucidLight(_artwork, ^(UIImage *light) {   // the page's own picture's
            SGRAmbientView *strong = weakSelf;
            if (strong && request == strong->_request) [strong showCover:light];
        });
        if (track) SGRLucidLoadArt(track, ^(SGRLucidArt *art) {
            SGRAmbientView *strong = weakSelf;
            if (strong && request == strong->_request) [strong showCover:art.light];
        });
        return;
    }
    // the drifting colours are held under a ceiling of their own already (SGRFluid.m): half the covers' dark over them
    // Lucid's page (App/Themes/ThemeOptions.m): how strong the colours are, 70 being as they came, and whether they are
    // the song's or its one main colour
    CGFloat under = MAX(0, MIN(0.95, SGRAmbientDim / 2 + (70 - SGThemeChoice(@"strength", 70)) / 100.0));
    _dim.backgroundColor = [SGRAmbientBase() colorWithAlphaComponent:_mode == SGRAmbientBlobs ? under : SGRAmbientDim];
    [self setParallax:0];
    UIImage *playing = _followsPlaying ? SGRNowPlayingArtwork(NULL, NULL) : nil;
    UIImage *image = playing ?: _artwork;
    SGRAmbientMode mode = image ? _mode : SGRAmbientGreen;
    if (mode == SGRAmbientBlobs && SGThemeChoice(@"oneColour", 0)) mode = SGRAmbientCoverColour;
    NSUInteger request = ++_request;

    if (mode == SGRAmbientBlobs && !_fluid) {
        _fluid = [SGRFluidLayer layer];
        _fluid.frame = self.bounds;
        _fluid.visibleRect = self.bounds;
        [self.layer insertSublayer:_fluid above:_cover.layer];
    }
    _fluid.hidden = mode != SGRAmbientBlobs;
    if (mode == SGRAmbientBlobs) [_fluid setArtwork:image animated:self.window != nil];
    _fluid.moving = [self drifts];

    if (mode == SGRAmbientBlurredCover) {
        NSInteger amount = _blur;
        NSMutableDictionary *byAmount = [blurs() objectForKey:image];
        UIImage *known = byAmount[@(amount)];
        if (known) {
            [self showCover:known];
        } else {
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                UIImage *blurred = blurredCover(image, amount);
                dispatch_async(dispatch_get_main_queue(), ^{
                    NSMutableDictionary *cached = [blurs() objectForKey:image];
                    if (!cached) [blurs() setObject:(cached = [NSMutableDictionary dictionary]) forKey:image];
                    cached[@(amount)] = blurred;
                    if (request == self->_request) [self showCover:blurred];
                });
            });
        }
    } else {
        [self showCover:nil];
    }

    if (mode == SGRAmbientGreen) {
        [self showWash:SGRAccent()];
    } else if (mode == SGRAmbientCoverColour) {
        UIColor *known = [colours() objectForKey:image];
        if (known) {
            [self showWash:known];
        } else {
            [SGRPalette paletteForImage:image request:(SGRPaletteRequest){0} completion:^(SGRPalette *palette) {
                UIColor *colour = palette ? lifted(palette.fieldColor) : SGRAccent();
                [colours() setObject:colour forKey:image];
                if (request == self->_request) [self showWash:colour];
            }];
        }
    } else {
        [self showWash:nil];
    }
}

- (void)showCover:(UIImage *)image {
    if (_cover.image == image) return;
    if (!self.window || (!_cover.image && SGRLucidTheme())) {   // Lucid's pages come in lit, not from black
        _cover.image = image;
        return;
    }
    [UIView transitionWithView:_cover duration:SGRCrossfade options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ self->_cover.image = image; } completion:nil];
}

// A colour from the top of the page fading into the base by its bottom.
- (void)showWash:(UIColor *)colour {
    NSArray *to = colour ? @[(id)colour.CGColor, (id)[colour colorWithAlphaComponent:0].CGColor]
                         : @[(id)UIColor.clearColor.CGColor, (id)UIColor.clearColor.CGColor];
    if (_wash.colors && [_wash.colors isEqualToArray:to]) return;
    if (colour) _wash.hidden = NO;
    if (self.window && _wash.colors) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"colors"];
        fade.fromValue = _wash.presentationLayer.colors ?: _wash.colors;
        fade.toValue = to;
        fade.duration = SGRCrossfade;
        [_wash addAnimation:fade forKey:@"colors"];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _wash.colors = to;
    [CATransaction commit];
}
@end
