// SGRCoverMotionView (SGRCoverMotion.h). One follower for every cover box: each view plays the clip it found.
#import <AVFoundation/AVFoundation.h>
#import "Core/SGCore.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Player/Player.h"
#import "SGRTokens.h"
#import "SGRCoverMotion.h"

static NSString *const kClipChanged = @"spotifyglass.redesign.coverMotion.changed";
static SGMotionFollower *sg_follower;
static NSURL *sg_file;   // the playing track's clip, nil for none or not wanted

static BOOL wanted(void) {
    return SGRPlayerBackground() == SGRPlayerBackgroundAnimated && !SGRReduceMotion() && !NSProcessInfo.processInfo.lowPowerModeEnabled;
}

static void setFile(NSURL *file) {
    if ((!file && !sg_file) || [file isEqual:sg_file]) return;
    sg_file = file;
    [NSNotificationCenter.defaultCenter postNotificationName:kClipChanged object:nil];
}

static void follow(void) {
    if (sg_follower) return;
    sg_follower = [[SGMotionFollower alloc] initWithBegin:^BOOL(NSString *uri, SPTPlayerState *state) {
        BOOL want = wanted();
        SGTrace(@"motion", @"cover box begin %@: %d", uri, want);
        setFile(nil);
        return want;
    } found:^(NSString *uri, NSURL *file) {
        SGTrace(@"motion", @"cover box found %@: %@", uri, file.lastPathComponent ?: @"nothing");
        setFile(file);
    }];
    // A theme's player is made when it first opens, with the song already playing: a follower walks on a change of
    // track, so this one would wait for the next song. Walk the one playing now.
    [sg_follower restart];
    // probe clip=PATH (Diagnostics/Probe.m): that clip in every cover box until the song changes, to see it without playing
    [NSNotificationCenter.defaultCenter addObserverForName:@"spotifyglass.probe.coverClip" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        NSString *path = note.object;
        setFile(path.length ? [NSURL fileURLWithPath:path] : nil);
    }];
}

@interface SGRCoverMotionView () <SGPlayerStateObserver>
@end

@implementation SGRCoverMotionView {
    AVQueuePlayer *_player;
    AVPlayerLooper *_looper;
    AVPlayerLayer *_clip;
    NSURL *_playing;
    NSString *_background;   // the background style last seen, to walk again when the ⋯ menu changes it
}

// Shown and how much: the view's, or the clip's own in a host's layer.
- (BOOL)off { return _host ? _clip.hidden : self.hidden; }
- (void)setOff:(BOOL)off {
    if (!_host) { self.hidden = off; return; }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _clip.hidden = off;
    [CATransaction commit];
}
- (CGFloat)level { return _host ? _clip.opacity : self.alpha; }
- (void)setLevel:(CGFloat)level over:(double)seconds done:(void (^)(void))done {
    if (!_host) {
        if (seconds <= 0) { self.alpha = level; if (done) done(); return; }
        [UIView animateWithDuration:seconds delay:0 options:UIViewAnimationOptionBeginFromCurrentState animations:^{ self.alpha = level; } completion:^(BOOL finished) { if (done) done(); }];
        return;
    }
    float from = _clip.presentationLayer ? _clip.presentationLayer.opacity : _clip.opacity;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [CATransaction setCompletionBlock:done];
    _clip.opacity = level;
    if (seconds > 0) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @(from);
        fade.duration = seconds;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [_clip addAnimation:fade forKey:@"sgr.fade"];
    }
    [CATransaction commit];
}

- (void)setHost:(CALayer *)host {
    _host = host;
    self.hidden = YES;
    self.alpha = 0;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (host) {
        _clip.opacity = 0;
        _clip.hidden = YES;
        [host addSublayer:_clip];
    } else [self.layer addSublayer:_clip];
    [CATransaction commit];
    [self fitHost];
}

- (void)setIdle:(BOOL)idle {
    if (_idle == idle) return;
    _idle = idle;
    [self update];
}

- (void)fitHost {
    if (!_host || CGRectEqualToRect(_clip.frame, _host.bounds)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _clip.frame = _host.bounds;
    [CATransaction commit];
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    self.hidden = YES;
    self.alpha = 0;
    _clip = [AVPlayerLayer layer];
    _clip.videoGravity = AVLayerVideoGravityResizeAspectFill;
    [self.layer addSublayer:_clip];
    [_clip addObserver:self forKeyPath:@"readyForDisplay" options:0 context:NULL];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(update) name:kClipChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(defaultsChanged) name:NSUserDefaultsDidChangeNotification object:nil];
    for (NSNotificationName name in @[UIApplicationDidBecomeActiveNotification, UIApplicationWillResignActiveNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(frontChanged) name:name object:nil];
    for (NSNotificationName name in @[NSProcessInfoPowerStateDidChangeNotification, UIAccessibilityReduceMotionStatusDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(powerChanged) name:name object:nil];
    SGAddPlayerStateObserver(self);
    follow();
    _background = [@(SGRPlayerBackground()) stringValue];
    return self;
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    dispatch_async(dispatch_get_main_queue(), ^{ [self reveal]; });
    SGTrace(@"motion", @"cover box %@ ready %d, %@ in %@, item %ld %@", self.superview.class, _clip.readyForDisplay,
            NSStringFromCGRect(_clip.frame), self.window.class, (long)_player.currentItem.status, _player.currentItem.error);
}

- (void)dealloc {
    [_clip removeObserver:self forKeyPath:@"readyForDisplay"];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_player pause];
}

- (BOOL)showing {
    return ![self off];
}

// The ⋯ menu's Background Style changed: walk the playing track again for the new choice.
- (void)defaultsChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *now = [@(SGRPlayerBackground()) stringValue];
        if ([now isEqualToString:self->_background]) return;
        self->_background = now;
        [sg_follower restart];
    });
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!_host) for (CALayer *layer in self.layer.sublayers) layer.frame = self.bounds;   // the clip and any a theme dressed it with
    [CATransaction commit];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self update];
}

// The clip shows once its first frame is there, faded in over the still cover: until then the layer is black.
- (void)reveal {
    if (!_clip.readyForDisplay || !_playing || [self off] || [self level] >= 1) return;
    [self setLevel:1 over:SGRReduceMotion() ? 0 : 0.45 done:nil];
}

// The clip moves with the song, as the player's own does (PlayerMotion.x): paused, or with the app not in front, it stands
// on its frame. It ran on under a paused song, and drawing it was most of what Home cost at rest (Mac, 2026-12-28).
- (void)run {
    BOOL front = UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    BOOL may = _playing && self.window && !_idle && wanted() && front && !SGPlayerState().isPaused;
    if (may == (_player.rate > 0)) return;
    if (may) [_player play];
    else [_player pause];
    SGTrace(@"motion", @"cover box %@ %@", self.superview.class, may ? @"runs" : @"stands");
}
- (void)playerStateDidChange:(SPTPlayerState *)state { [self run]; }
- (void)frontChanged { [self run]; }

// Low Power Mode or Reduce Motion (told off the main thread): the still cover, and the clip looked for again after.
- (void)powerChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self update];
        if (self.window && !self->_idle && !sg_file && wanted()) [sg_follower restart];
    });
}

- (void)update {
    NSURL *file = self.window && !_idle && wanted() ? sg_file : nil;
    if (!file) {
        [_player pause];
        if (self.window && ![self off] && [self level] > 0) {   // fade back to the still cover
            __weak SGRCoverMotionView *weakSelf = self;
            [self setLevel:0 over:0.3 done:^{
                SGRCoverMotionView *view = weakSelf;
                if (view && !(view.window && wanted() && sg_file)) [view setOff:YES];   // unless a clip came back meanwhile
            }];
        } else {
            [self setLevel:0 over:0 done:nil];
            [self setOff:YES];
        }
        if (!self.window || _idle) {   // off screen, or another song's box: let the decoder go
            _looper = nil;
            _player = nil;
            _clip.player = nil;
            _playing = nil;
        }
        return;
    }
    if (![file isEqual:_playing]) {
        _playing = file;
        _player = [AVQueuePlayer new];
        _player.muted = YES;
        _player.preventsDisplaySleepDuringVideoPlayback = NO;
        _looper = [AVPlayerLooper playerLooperWithPlayer:_player templateItem:[AVPlayerItem playerItemWithURL:file]];
        _clip.player = _player;
        if (self.dress) self.dress(_clip);
        [self setLevel:0 over:0 done:nil];   // reveal fades it in at the first frame
    }
    [self setOff:NO];
    [self run];
    [self reveal];
    SGTrace(@"motion", @"cover box %@ plays %@ at %@ in %@", self.superview.class, file.lastPathComponent,
            NSStringFromCGRect(self.frame), self.window.class);
}

@end
