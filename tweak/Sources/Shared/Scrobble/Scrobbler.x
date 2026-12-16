// Scrobble.h says what scrobbling is. This is when: PlayerState's observer (the one Listening stats records with) tells
// of each new track and each play and pause. A song starts: now playing is sent. It is scrobbled once it has played,
// in wall-clock time while not paused, half its length or four minutes, whichever is first; a song of 30 s or less never
// is. A timer stands for the moment it gets there, so the scrobble goes while it plays rather than when it ends.
#import "Core/SGCore.h"
#import "Shared/Player/PlayerState.h"
#import "Scrobble.h"

static NSString *stringIn(id value) { return [value isKindOfClass:NSString.class] ? value : nil; }

@interface SGScrobbleWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGScrobbleWatcher {
    NSString *_uri;
    SGScrobbleTrack *_track;
    double _listened;
    CFAbsoluteTime _since;
    BOOL _announced, _scrobbled;
    NSTimer *_timer;
}

static BOOL isMusic(NSString *uri) {
    return [uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:local:"];
}

- (double)needed {
    double duration = _track.duration;
    return duration > 0 ? MIN(duration / 2, 240) : 240;
}

- (void)fill:(SPTPlayerState *)state {
    SPTPlayerTrack *track = state.track;
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    if (!_track.title.length) _track.title = stringIn(track.trackTitle) ?: stringIn(metadata[@"title"]);
    if (!_track.artist.length) _track.artist = stringIn(metadata[@"artist_name"]) ?: stringIn(track.artistName);
    if (!_track.album.length) _track.album = stringIn(metadata[@"album_title"]);
    if (_track.duration <= 0 && state.duration > 0) _track.duration = state.duration;
}

- (void)reached {
    _timer = nil;
    if (_since) {
        _listened += CFAbsoluteTimeGetCurrent() - _since;
        _since = CFAbsoluteTimeGetCurrent();
    }
    if (_scrobbled || !_track || _listened + 0.5 < [self needed]) { [self arm]; return; }
    if (_track.duration > 0 && _track.duration <= 30) return;
    _scrobbled = YES;
    SGLog(@"scrobble: %@ by %@ after %.0f s of %.0f", _track.title, _track.artist, _listened, _track.duration);
    SGScrobbleSubmit(_track);
}

- (void)arm {
    [_timer invalidate];
    _timer = nil;
    if (!_since || _scrobbled || !_track) return;
    double left = MAX(0.5, [self needed] - _listened);
    _timer = [NSTimer scheduledTimerWithTimeInterval:left target:self selector:@selector(reached) userInfo:nil repeats:NO];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!SGScrobbleServiceOn(SGScrobbleLastFM) && !SGScrobbleServiceOn(SGScrobbleListenBrainz)) {
        [_timer invalidate];
        _timer = nil;
        _track = nil;
        _uri = nil;
        return;
    }
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (_since) _listened += now - _since;
    _since = 0;
    NSString *uri = SGURIString(state.track.URI);
    if (![uri isEqualToString:_uri]) {
        _uri = uri;
        _track = nil;
        _listened = 0;
        _announced = _scrobbled = NO;
        if (isMusic(uri)) {
            _track = [SGScrobbleTrack new];
            _track.started = (int64_t)time(NULL);
        }
    }
    if (!_track) { [_timer invalidate]; _timer = nil; return; }
    [self fill:state];
    BOOL loading = [state respondsToSelector:@selector(isLoading)] && state.isLoading;
    BOOL playing = state.isPlaying && !state.isPaused && !loading;
    if (playing) _since = now;
    if (playing && !_announced && _track.title.length && _track.artist.length) {
        _announced = YES;
        SGScrobbleNowPlaying(_track);
    }
    [self arm];
}
@end

%ctor {
    static SGScrobbleWatcher *watcher;
    watcher = [SGScrobbleWatcher new];
    SGAddPlayerStateObserver(watcher);
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification *note) { SGScrobbleFlush(); }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ SGScrobbleFlush(); });
}
