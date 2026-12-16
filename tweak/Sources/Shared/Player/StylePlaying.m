// Tells the style engine the song changed, so `:playing` rules move with the play indicator
// (Core/Style/SGStyle.h, SGStylePlayingChanged). Core cannot import the player (AGENTS.md: imports run
// Core <- Shared), so the call comes from here. Either look; the engine does nothing while no rule names :playing.
#import "PlayerState.h"
#import "Core/Style/SGStyle.h"

@interface SGStylePlayingObserver : NSObject <SGPlayerStateObserver>
@end

@implementation SGStylePlayingObserver {
    NSString *_track;
    BOOL _playing, _sounding;
}

// The bars stop at the touch; the player's word is final once it has had time to follow.
- (void)asked:(NSNotification *)note {
    SPTPlayerState *state = SGPlayerState();
    SGStyleNowPlaying(state.track.trackTitle, state.track.artistName, ![note.object boolValue]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SPTPlayerState *now = SGPlayerState();
        SGStyleNowPlaying(now.track.trackTitle, now.track.artistName, now.isPlaying && !now.isPaused);
    });
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *track = SGURIString(state.track.URI);
    BOOL playing = state.isPlaying, sounding = playing && !state.isPaused;   // isPlaying stays YES through a pause
    BOOL moved = !(track == _track || [track isEqualToString:_track]) || playing != _playing;
    if (!moved && sounding == _sounding) return;
    _track = track;
    _playing = playing;
    _sounding = sounding;
    NSString *title = state.track.trackTitle, *artist = state.track.artistName;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (moved) SGStylePlayingChanged();   // looks at every view on screen, and a pause moves no row
        SGStyleNowPlaying(title, artist, sounding);
    });
}

@end

static double position(double *duration) {
    SPTPlayerState *state = SGPlayerState();
    *duration = state.duration;
    return state.isPaused ? state.positionAsOfTimestamp : state.position;
}

__attribute__((constructor)) static void startStylePlaying(void) {
    static SGStylePlayingObserver *observer;
    observer = [SGStylePlayingObserver new];
    SGAddPlayerStateObserver(observer);
    [NSNotificationCenter.defaultCenter addObserver:observer selector:@selector(asked:) name:SGPlayerAskedNotification object:nil];
    SGComponentsSetClock(position);
}
