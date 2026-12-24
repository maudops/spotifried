#import "LucidPreview.h"
#import "LucidCard.h"
#import "Shared/Player/PlayerState.h"

@interface SGRLucidBackdropView : UIImageView <SGPlayerStateObserver>
@end

@implementation SGRLucidBackdropView {
    NSString *_uri;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.contentMode = UIViewContentModeScaleToFill;
    self.image = SGRLucidNoArt().veil;
    SGAddPlayerStateObserver(self);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(again) name:SGRLucidLookChanged object:nil];
    [self again];
    return self;
}
- (void)again {
    _uri = nil;
    [self playerStateDidChange:SGPlayerState()];
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    SPTPlayerTrack *track = state.track;
    NSString *uri = SGURIString(track.URI);
    if (!uri || [uri isEqualToString:_uri]) return;
    _uri = [uri copy];
    __weak SGRLucidBackdropView *weakSelf = self;
    SGRLucidLoadArt(track, ^(SGRLucidArt *art) {
        SGRLucidBackdropView *view = weakSelf;
        if (view && [view->_uri isEqualToString:uri]) view.image = art.veil;
    });
}
@end

UIView *SGRLucidBackdrop(void) { return [[SGRLucidBackdropView alloc] initWithFrame:CGRectZero]; }

static const CGFloat kWide = 373, kTall = 818, kPlayer = 0.37, kBar = 0.53;

@interface SGRLucidPreviewView : UIView <SGPlayerStateObserver>
@end

@implementation SGRLucidPreviewView {
    SGRLucidCard *_player, *_bar;
    UIView *_playerRoom, *_barRoom;
}
- (SGRLucidCard *)cardIn:(UIView *)room {
    SGRLucidCard *card = [[SGRLucidCard alloc] initWithFrame:CGRectMake(0, 0, kWide, kTall)];
    [room addSubview:card];
    [self addSubview:room];
    return card;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    _playerRoom = [UIView new];
    _barRoom = [UIView new];
    _barRoom.clipsToBounds = YES;
    _player = [self cardIn:_playerRoom];
    _bar = [self cardIn:_barRoom];
    SGAddPlayerStateObserver(self);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dress) name:SGRLucidLookChanged object:nil];
    [self playerStateDidChange:SGPlayerState()];
    return self;
}
- (void)dress {
    for (SGRLucidCard *card in @[_player, _bar]) {
        [card dress];
        [card forgetArt];
    }
    [self pose];
}
- (void)pose {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (SGRLucidCard *card in @[_player, _bar]) {
        card.bounds = CGRectMake(0, 0, kWide, kTall);
        card.layer.position = CGPointMake(kWide / 2, 0);
        [card layoutIfNeeded];
        CGFloat out = card == _player;
        [card poseAt:0 out:out fan:0 flip:0 size:CGSizeMake(kWide + 20, kTall + 34) low:0 high:0 put:^(CALayer *layer, NSString *path, id value) { [layer setValue:value forKeyPath:path]; }];
        [card restOut:out fan:NO flip:NO front:YES];
    }
    [CATransaction commit];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, gap = 16, whole = kWide * (kPlayer + kBar) + gap;
    CGFloat fit = MIN(1, (w - 4) / whole), x = floor((w - whole * fit) / 2);
    _playerRoom.bounds = CGRectMake(0, 0, kWide, kTall);
    _playerRoom.transform = CGAffineTransformMakeScale(kPlayer * fit, kPlayer * fit);
    _playerRoom.center = CGPointMake(x + kWide * kPlayer * fit / 2, h / 2);
    _barRoom.bounds = CGRectMake(0, 0, kWide, 136);
    _barRoom.transform = CGAffineTransformMakeScale(kBar * fit, kBar * fit);
    _barRoom.center = CGPointMake(x + (kWide * kPlayer + gap + kWide * kBar / 2) * fit, h / 2);
    [self pose];
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    BOOL paused = !state.isPlaying || state.isPaused;
    for (SGRLucidCard *card in @[_player, _bar]) {
        [card show:state.track];
        [card showPaused:paused];
        [card showShuffle:NO liked:[state.track.metadata[@"collection.in_collection"] isEqual:@"true"]];
        [card showTime:state.isPaused ? state.positionAsOfTimestamp : state.position of:state.duration speed:paused ? 0 : 1];
    }
}
@end

UIView *SGRLucidPreview(void) {
    return SGRLucidTheme() && SGPlayerState().track ? [[SGRLucidPreviewView alloc] initWithFrame:CGRectMake(0, 0, 340, kTall * kPlayer)] : nil;
}
