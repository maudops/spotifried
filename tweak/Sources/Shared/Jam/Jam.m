#import <objc/message.h>
#import "Core/SGCore.h"
#import "Headers/SPTPlayer.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Player/SpeedPitch.h"
#import "Jam.h"

NSNotificationName const SGJamDidChangeNotification = @"SGJamDidChange";

// The relay this build talks to (server/jam/README.md). Empty hides Web Jam.
static NSString *const kServer = @"wss://spotifried-jam.piedqr.workers.dev";
static NSString *const kLetters = @"ABCDEFGHJKLMNPQRSTUVWXYZ23456789";   // the relay's, without I, O, 0 and 1
static const NSUInteger kCodeLength = 6, kNext = 10;
static const double kDrift = 0.8;          // seconds a guest may be off before it is moved
static const double kJumped = 0.7;         // seconds the host's position may differ from what was said before it is said again
static const CFTimeInterval kSettle = 5;   // after a song was started or moved, before it is judged again
static const CFTimeInterval kRejoin = 600; // how long a lost connection is tried again

@interface SPTPlayerContext : NSObject
@property (nonatomic, copy) NSURL *URI;
+ (instancetype)contextWithTracks:(NSArray *)tracks;
@end
@interface SPTPlayerOptionOverrides : NSObject
@property (nonatomic, strong) NSNumber *shufflingContext, *repeatingContext, *repeatingTrack;
@end
@interface SPTPlayOptions : NSObject
@property (nonatomic, copy) SPTPlayerOptionOverrides *playerOptionsOverride;
@property (nonatomic, copy) NSNumber *seekTo;
@property (nonatomic) BOOL initiallyPaused;
@end
@interface SPTPlayerTrack (SGJam)
+ (instancetype)trackWithURI:(NSURL *)uri;
@end
@protocol SGJamPlayer <SPTPlayer>
- (id)playContext:(id)context options:(id)options;
- (id)addToQueue:(id)track;
@end

static BOOL sg_acting;

@interface SGJamRoom : NSObject <SGPlayerStateObserver, NSURLSessionWebSocketDelegate>
@end

static SGJamRoom *sg_room;
static NSString *sg_ended;   // why the last one is over

static double nowMs(void) { return NSDate.date.timeIntervalSince1970 * 1000; }

static id<SGJamPlayer> player(void) {
    id player = SGKaraokePlayer();
    return [player respondsToSelector:@selector(playContext:options:)] ? player : nil;
}

static SPTPlayerState *stateNow(void) {
    id<SGJamPlayer> p = player();
    return p ? p.state : SGPlayerState();
}

static double positionOf(SPTPlayerState *state) {
    return MAX(0, state.isPaused ? state.positionAsOfTimestamp : state.position);
}

static BOOL shareable(NSString *uri) {
    return [uri hasPrefix:@"spotify:track:"] || [uri hasPrefix:@"spotify:episode:"];
}

static NSArray<NSString *> *comingOf(SPTPlayerState *state) {
    NSMutableArray *uris = [NSMutableArray array];
    // On Repeat, one song, what comes is the song again; `future` goes on with the next.
    NSString *here = SGURIString(state.track.URI);
    if (state.options.repeatingTrack && shareable(here)) return @[here, here, here];
    for (id track in [state.future isKindOfClass:NSArray.class] ? state.future : @[]) {
        NSString *uri = [track respondsToSelector:@selector(URI)] ? SGURIString([track URI]) : nil;
        if (shareable(uri)) [uris addObject:uri];
        if (uris.count == kNext) break;
    }
    return uris;
}

static NSArray *tracksOf(NSArray<NSString *> *uris) {
    NSMutableArray *tracks = [NSMutableArray array];
    Class cls = NSClassFromString(@"SPTPlayerTrack");
    for (NSString *uri in uris) {
        id track = [cls trackWithURI:[NSURL URLWithString:uri]];
        if (track) [tracks addObject:track];
    }
    return tracks;
}

static void act(dispatch_block_t work) {
    sg_acting = YES;
    @try { work(); }
    @catch (NSException *e) { SGLog(@"jam: the player threw %@", e.reason); }
    sg_acting = NO;
}

static void playSongs(NSArray<NSString *> *uris, double at, BOOL paused) {
    Class contextClass = NSClassFromString(@"SPTPlayerContext"), optionsClass = NSClassFromString(@"SPTPlayOptions");
    NSArray *tracks = tracksOf(uris);
    if (!tracks.count || !contextClass || !optionsClass || !player()) {
        SGLog(@"jam: cannot play %@ (player %@)", uris.firstObject, player());
        return;
    }
    SPTPlayOptions *options = [optionsClass new];
    options.seekTo = @(MAX(0, at));
    options.initiallyPaused = paused;
    // In the order given, whatever this player was set to: a guest's own Shuffle or Repeat would leave the others.
    SPTPlayerOptionOverrides *plain = [NSClassFromString(@"SPTPlayerOptionOverrides") new];
    plain.shufflingContext = plain.repeatingContext = plain.repeatingTrack = @NO;
    options.playerOptionsOverride = plain;
    // Tried 2026-12-19: a context without a URI empties the player. With the first song's own URI it starts where seekTo
    // says, but Spotify's suggestions come after it instead of these songs. With one it does not know the songs come in
    // order and seekTo is ignored, so a guest is moved once the song is there (follow). The same URI twice plays the list it had the first time.
    SPTPlayerContext *context = [contextClass contextWithTracks:tracks];
    context.URI = [NSURL URLWithString:[NSString stringWithFormat:@"spotify:internal:jam:%08x", arc4random()]];
    act(^{ [player() playContext:context options:options]; });
}

@implementation SGJamRoom {
@public
    NSString *_code, *_key, *_me, *_note;
    BOOL _create, _host, _open, _connected, _gone;
    NSArray<NSDictionary *> *_members;
@private
    NSURLSession *_session;
    NSURLSessionWebSocketTask *_socket;
    NSTimer *_timer;
    NSUInteger _ticks, _tries;
    CFTimeInterval _lostAt;
    // The relay's clock: its time less this phone's, from the quickest of the last pings.
    double _offset;
    NSMutableArray<NSArray<NSNumber *> *> *_pings;
    NSDictionary *_state;      // what was last said (host) or heard (guest)
    // guest
    CFTimeInterval _settleUntil;
    double _speed;             // this guest's own, given back at the end
    double _lead;              // how late this phone starts playing after it is told to, learned
    BOOL _measure, _held;      // held: paused by this guest for themselves
    BOOL _loaded;              // the host's songs were loaded here: until then even the same song has this phone's after it
    BOOL _landing;             // a song was started and is still to be moved to where the host is, silent until then
    NSString *_startedURI;
    CFTimeInterval _startedAt;
    NSUInteger _starts;
    NSString *_with;           // the song this player was on when it last was where the host is
    double _withAt, _withLength;   // and its position then, at _withTime, and its length
    CFTimeInterval _withTime;
}

- (instancetype)initWithCode:(NSString *)code create:(BOOL)create {
    if (!(self = [super init])) return nil;
    _code = code;
    _create = create;
    _host = create;
    _open = YES;
    _key = [NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""];
    _pings = [NSMutableArray array];
    _lead = 0.25;
    _speed = SGPlayerSpeed();
    _lostAt = CACurrentMediaTime();
    _session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration delegate:self delegateQueue:NSOperationQueue.mainQueue];
    SGAddPlayerStateObserver(self);
    __weak SGJamRoom *weak = self;
    _timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) { [weak tick]; }];
    _timer.tolerance = 0.1;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    [self connect];
    return self;
}

- (void)changed { [NSNotificationCenter.defaultCenter postNotificationName:SGJamDidChangeNotification object:nil]; }

#pragma mark - the socket

- (void)connect {
    if (_gone) return;
    NSString *server = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyJamServer] ?: kServer;
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/room/%@", server, _code]];
    NSURLSessionWebSocketTask *socket = [_session webSocketTaskWithURL:url];
    socket.maximumMessageSize = 64 * 1024;
    _socket = socket;
    [socket resume];
    [self listenTo:socket];
    NSString *name = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyJamName];
    [self say:@{@"t" : @"hello", @"key" : _key, @"name" : name ?: @"", @"create" : @(_create)}];
}

- (void)say:(NSDictionary *)message {
    NSData *data = [NSJSONSerialization dataWithJSONObject:message options:0 error:nil];
    if (!data) return;
    NSURLSessionWebSocketMessage *m = [[NSURLSessionWebSocketMessage alloc] initWithString:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]];
    [_socket sendMessage:m completionHandler:^(NSError *error) {}];   // a dead socket is heard of by listenTo:
}

- (void)listenTo:(NSURLSessionWebSocketTask *)socket {
    __weak SGJamRoom *weak = self;
    [socket receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            SGJamRoom *room = weak;
            if (!room || room->_socket != socket || room->_gone) return;
            if (error || !message) {
                [room dropped:error];
                return;
            }
            NSData *data = [message.string dataUsingEncoding:NSUTF8StringEncoding] ?: message.data;
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if ([json isKindOfClass:NSDictionary.class]) [room heard:json];
            if (!room->_gone) [room listenTo:socket];
        });
    }];
}

- (void)dropped:(NSError *)error {
    _socket = nil;
    if (_connected) { _lostAt = CACurrentMediaTime(); _tries = 0; }
    _connected = NO;
    [self land];
    SGLog(@"jam: the connection dropped: %@", error.localizedDescription);
    if (!_me && ++_tries >= 4) { [self endWith:@"Couldn't reach the jam server"]; return; }
    if (CACurrentMediaTime() - _lostAt > kRejoin) { [self endWith:@"The connection was lost"]; return; }
    _note = @"Reconnecting…";
    [self changed];
    __weak SGJamRoom *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MIN(15, 1 << MIN(_tries, 4)) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGJamRoom *room = weak;
        if (room && !room->_socket) { room->_tries++; [room connect]; }
    });
}

- (void)endWith:(NSString *)why {
    if (_gone) return;
    _gone = YES;
    [_timer invalidate];
    [_socket cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    _socket = nil;
    [_session finishTasksAndInvalidate];
    [self land];
    if (!_host && fabs(SGPlayerSpeed() - _speed) > 0.005) SGSetPlayerSpeed(_speed);
    sg_ended = why;
    if (sg_room == self) sg_room = nil;
    SGLog(@"jam: over: %@", why ?: @"left");
    [self changed];
}

- (void)heard:(NSDictionary *)m {
    NSString *t = m[@"t"];
    if ([t isEqual:@"pong"]) {
        double sent = [m[@"c"] doubleValue], now = nowMs(), trip = now - sent;
        if (trip < 0 || trip > 10000) return;
        [_pings addObject:@[@(trip), @([m[@"s"] doubleValue] - (sent + trip / 2))]];
        if (_pings.count > 8) [_pings removeObjectAtIndex:0];
        NSArray<NSNumber *> *best = _pings.firstObject;
        for (NSArray<NSNumber *> *ping in _pings) if (ping[0].doubleValue < best[0].doubleValue) best = ping;
        _offset = best[1].doubleValue;
        if (_pings.count == 1) _host ? [self tell:YES] : [self follow];   // nothing is judged before the clock is known
    } else if ([t isEqual:@"welcome"]) {
        _me = m[@"you"];
        _host = [m[@"host"] boolValue];
        _open = [m[@"open"] boolValue];
        _members = m[@"members"];
        _connected = YES;
        _note = nil;
        _tries = 0;
        [_pings removeAllObjects];
        SGLog(@"jam: in as %@, %lu there", _host ? @"host" : @"guest", (unsigned long)_members.count);
        if (!_host && [m[@"state"] isKindOfClass:NSDictionary.class]) _state = m[@"state"];
        for (int i = 0; i < 4; i++) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, i * 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self ping]; });
        [self changed];
    } else if ([t isEqual:@"members"]) {
        _members = m[@"members"];
        [self changed];
    } else if ([t isEqual:@"open"]) {
        _open = [m[@"on"] boolValue];
        [self changed];
    } else if ([t isEqual:@"state"] && !_host && [m[@"state"] isKindOfClass:NSDictionary.class]) {
        _state = m[@"state"];
        [self follow];
        [self changed];
    } else if ([t isEqual:@"cmd"] && _host) {
        [self carryOut:m];
    } else if ([t isEqual:@"ended"]) {
        [self endWith:_host ? nil : @"The host ended the jam"];
    } else if ([t isEqual:@"error"]) {
        NSString *why = m[@"why"];
        if ([why isEqual:@"host away"]) return;   // seen in the members (status)
        else if ([why isEqual:@"none"]) [self endWith:_me ? @"The jam is over" : @"No jam has that code"];
        else if ([why isEqual:@"full"]) [self endWith:@"That jam is full"];
        else [self endWith:@"The jam server refused this phone"];
    }
}

- (void)ping { if (_connected) [self say:@{@"t" : @"ping", @"c" : @(nowMs())}]; }

- (void)tick {
    if (!_connected) return;
    if (++_ticks % 10 == 0) [self ping];
    _host ? [self tell:NO] : [self follow];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    if (!_connected) return;
    _host ? [self tell:NO] : [self follow];
}

#pragma mark - the host

// What plays, said when it is not what the others would work out from the last time it was.
- (void)tell:(BOOL)anyway {
    if (!_pings.count) return;
    SPTPlayerState *state = stateNow();
    if (state.isLoading && !anyway) return;
    NSString *uri = SGURIString(state.track.URI);
    if (!shareable(uri)) uri = @"";
    double position = positionOf(state), at = nowMs() + _offset, rate = SGPlayerSpeed();
    BOOL paused = !state || state.isPaused;
    NSArray *next = comingOf(state);
    if (!anyway && _state) {
        double expected = [_state[@"pos"] doubleValue] + ([_state[@"paused"] boolValue] ? 0 : (at - [_state[@"at"] doubleValue]) / 1000 * [_state[@"rate"] doubleValue]);
        if (!uri.length && ![_state[@"uri"] length]) return;
        if ([uri isEqual:_state[@"uri"]] && paused == [_state[@"paused"] boolValue] && [next isEqual:_state[@"next"]]
            && fabs(rate - [_state[@"rate"] doubleValue]) < 0.005 && fabs(expected - position) < kJumped) return;
    }
    _state = @{@"uri" : uri, @"title" : state.track.trackTitle ?: @"", @"artist" : state.track.artistName ?: @"", @"dur" : @(state.duration),
               @"pos" : @(position), @"at" : @(at), @"paused" : @(paused), @"rate" : @(rate), @"next" : next};
    SGTrace(@"jam", @"host: %@ at %.2f%@, %lu to come", uri, position, paused ? @" paused" : @"", (unsigned long)next.count);
    [self say:@{@"t" : @"state", @"state" : _state}];
}

- (void)carryOut:(NSDictionary *)m {
    NSString *what = m[@"c"], *uri = shareable(m[@"uri"]) ? m[@"uri"] : nil;
    id<SGJamPlayer> p = player();
    if (!p) return;
    SPTPlayerState *state = stateNow();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self tell:NO]; });
    SGLog(@"jam: a guest asks: %@ %@", what, uri ?: m[@"pos"]);
    if ([what isEqual:@"play"] && uri) {
        // The host's songs go on after it, a track after another as they were.
        NSMutableArray *songs = [NSMutableArray arrayWithObject:uri];
        for (NSString *coming in comingOf(state)) if (![coming isEqual:uri]) [songs addObject:coming];
        playSongs(songs, 0, NO);
        return;
    }
    act(^{
        if ([what isEqual:@"pause"]) [p pause:nil];
        else if ([what isEqual:@"resume"]) [p resume:nil];
        else if ([what isEqual:@"seek"]) [p seekTo:MAX(0, MIN([m[@"pos"] doubleValue], state.duration - 1))];
        else if ([what isEqual:@"next"]) [p skipToNextTrackWithOptions:nil];
        else if ([what isEqual:@"prev"]) [p skipToPreviousTrackWithOptions:nil];
        else if ([what isEqual:@"add"] && uri && [p respondsToSelector:@selector(addToQueue:)]) [p addToQueue:tracksOf(@[uri]).firstObject];
    });
}

#pragma mark - a guest

- (void)ask:(NSString *)what uri:(NSString *)uri position:(double)position {
    NSMutableDictionary *m = [@{@"t" : @"cmd", @"c" : what, @"pos" : @(position)} mutableCopy];
    if (uri) m[@"uri"] = uri;
    [self say:m];
    _settleUntil = CACurrentMediaTime() + 1.5;   // the host's answer is on its way; what plays here already is what was asked
    SGTrace(@"jam", @"guest asks %@ %@", what, uri ?: @"");
}

- (void)land {
    if (_landing) SGPlayerSetGain(1);
    _landing = NO;
}

- (void)settleFor:(CFTimeInterval)seconds { _settleUntil = CACurrentMediaTime() + seconds; }

// Brings this player to where the host's is.
- (void)follow {
    if (!_state || !_pings.count || _held || CACurrentMediaTime() < _settleUntil) return;
    NSString *uri = _state[@"uri"];
    if (![uri isKindOfClass:NSString.class] || !uri.length || !player()) return;
    SPTPlayerState *state = stateNow();
    if (state.isLoading) return;
    BOOL paused = [_state[@"paused"] boolValue];
    double rate = [_state[@"rate"] doubleValue] ?: 1, length = [_state[@"dur"] doubleValue];
    double want = [_state[@"pos"] doubleValue] + (paused ? 0 : (nowMs() + _offset - [_state[@"at"] doubleValue]) / 1000 * rate);
    NSString *here = SGURIString(state.track.URI);
    NSArray *next = [_state[@"next"] isKindOfClass:NSArray.class] ? _state[@"next"] : @[];
    if (!_loaded || ![here isEqual:uri]) {
        if ([_startedURI isEqual:uri] && CACurrentMediaTime() - _startedAt < kSettle) return;   // still on its way
        // It was with the host and went elsewhere by itself, the song not over: another song was picked here. A tap on a
        // song never passes the player's own play command (9.1.90), so this is where it is seen. Who may pick says so to
        // the host, who may not is brought back.
        if ([_with isEqual:uri] && shareable(here)) {
            double was = _withAt + (CACurrentMediaTime() - _withTime) * rate;
            _with = nil;
            if (_open && !_held && (_withLength <= 0 || was < _withLength - 3)) {
                BOOL following = [here isEqual:next.firstObject];
                [self ask:following ? @"next" : @"play" uri:following ? nil : here position:0];
                [self settleFor:4];
                return;
            }
        }
        // One of the two is a moment ahead at the end of a song: the other gets there by itself.
        if (length > 0 && want > length - 2.5 && want < length + 6 && (!next.count || [here isEqual:next.firstObject])) return;
        if ([comingOf(state).firstObject isEqual:uri] && want < 3 && !state.isPaused && state.duration - positionOf(state) < 2.5) return;
        if (length > 0 && want > length + 30) return;   // the host went quiet in the middle of a song
        _starts = [_startedURI isEqual:uri] ? _starts + 1 : 1;
        _startedURI = uri;
        _startedAt = CACurrentMediaTime();
        if (_starts > 3) {
            [self land];
            if (_starts == 4) { _note = @"This song won't play on your account"; [self changed]; }
            [self settleFor:20];
            return;
        }
        SGTrace(@"jam", @"guest: starts %@ at %.2f (had %@)", uri, want, here);
        _with = nil;
        _loaded = YES;
        playSongs([@[uri] arrayByAddingObjectsFromArray:next], want + (paused ? 0 : _lead * rate), paused);
        _landing = want > 1;
        if (_landing && !paused) SGPlayerSetGain(0);
        [self settleFor:_landing ? 0.4 : kSettle];
        return;
    }
    if (_landing) {
        _landing = NO;
        SGTrace(@"jam", @"guest: there, moves to %.2f", want);
        act(^{ [player() seekTo:want + (paused ? 0 : self->_lead * rate)]; });
        _measure = !paused;
        [self settleFor:2.5];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 250 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ SGPlayerSetGain(1); });
        return;
    }
    _with = uri;
    _withAt = positionOf(state);
    _withTime = CACurrentMediaTime();
    _withLength = state.duration;
    _startedURI = nil;
    if (_starts) { _starts = 0; _note = nil; [self changed]; }
    if (fabs(SGPlayerSpeed() - rate) > 0.005 && SGPlayerSpeedAllowed()) SGSetPlayerSpeed(rate);
    if (state.options.shufflingContext || state.options.repeatingTrack) {   // switched on here since
        SGTrace(@"jam", @"guest: shuffle and repeat off");
        act(^{
            if (state.options.shufflingContext) [player() setShufflingContext:NO];
            if (state.options.repeatingTrack) [player() setRepeatingTrack:NO];
        });
    }
    if (state.isPaused != paused) {
        SGTrace(@"jam", @"guest: %@", paused ? @"pauses" : @"resumes");
        act(^{ paused ? [player() pause:nil] : [player() resume:nil]; });
        [self settleFor:1];
        return;
    }
    double off = positionOf(state) - want;
    // Late (off below 0) asks for more lead the next time. More than a little off was Spotify loading the place it was
    // sent to, not the phone's own delay: what it loaded is there now, so the same small lead lands the second time.
    if (_measure && !paused) {
        _measure = NO;
        if (fabs(off) < 0.6) _lead = MAX(0, MIN(0.6, _lead - off / rate * 0.7));
        SGTrace(@"jam", @"guest: %.2f s off after a start or a move, lead now %.2f", off, _lead);
    }
    if (_ticks % 10 == 0) SGTrace(@"jam", @"guest: %.2f s off", off);
    if (fabs(off) < (paused ? 1.5 : kDrift) || want > (state.duration > 0 ? MIN(length, state.duration) : length) - 2) return;
    SGTrace(@"jam", @"guest: %.2f s off, moves to %.2f", off, want);
    act(^{ [player() seekTo:want + (paused ? 0 : self->_lead * rate)]; });
    _measure = !paused;
    [self settleFor:kSettle];
}

- (void)userDid:(SGJamAct)what {
    if (!_connected) return;
    if (_host) {   // said soon rather than at the next tick; the player needs a moment to have done it
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 350 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self tell:NO]; });
        return;
    }
    if (what == SGJamPlay) return;   // seen in what plays (follow)
    if (!_open) {
        // The music is the host's. A pause is this guest's own, and playing again catches up with the others.
        if (what == SGJamPause) _held = YES;
        if (what == SGJamResume) _held = NO;
        [self settleFor:0.7];
        [self changed];
        return;
    }
    _held = NO;
    if (what == SGJamPause) [self ask:@"pause" uri:nil position:0];
    else if (what == SGJamResume) [self ask:@"resume" uri:nil position:0];
    else if (what == SGJamNext) { _with = nil; [self ask:@"next" uri:nil position:0]; }
    else if (what == SGJamPrevious) { _with = nil; [self ask:@"prev" uri:nil position:0]; }
    else {
        [self settleFor:2];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [self ask:@"seek" uri:nil position:positionOf(stateNow())]; });
    }
}

- (NSString *)status {
    if (!_connected) return _note ?: @"Connecting…";
    if (_held) return @"Paused for you only";
    if (_note) return _note;
    if (_host) return _members.count > 1 ? [NSString stringWithFormat:@"%lu listening", (unsigned long)_members.count] : @"Waiting for people";
    BOOL host = NO;
    for (NSDictionary *m in _members) host |= [m[@"host"] boolValue];
    if (!host) return @"The host is away";
    NSString *title = _state[@"title"], *artist = _state[@"artist"];
    if (_state && ![_state[@"uri"] length]) return @"The host is playing something that can't be shared";
    return title.length ? artist.length ? [NSString stringWithFormat:@"%@ · %@", title, artist] : title : @"Waiting for the host to play";
}
@end

#pragma mark - outside

SGJamPhase SGJamCurrentPhase(void) { return !sg_room ? SGJamOff : sg_room->_me ? SGJamOn : SGJamConnecting; }
BOOL SGJamHosting(void) { return sg_room && sg_room->_host; }
BOOL SGJamOpen(void) { return sg_room && sg_room->_open; }
NSString *SGJamCode(void) { return sg_room->_code; }
NSString *SGJamMe(void) { return sg_room->_me; }
NSArray<NSDictionary *> *SGJamMembers(void) { return sg_room ? sg_room->_members ?: @[] : @[]; }
NSString *SGJamStatus(void) { return sg_room ? sg_room.status : sg_ended; }
BOOL SGJamActing(void) { return sg_acting; }
BOOL SGJamHasServer(void) { return kServer.length || [NSUserDefaults.standardUserDefaults stringForKey:SGKeyJamServer].length; }

static void enter(NSString *code, BOOL create) {
    SGJamLeave();
    sg_ended = nil;
    sg_room = [[SGJamRoom alloc] initWithCode:code create:create];
    [sg_room changed];
}

void SGJamStart(void) {
    NSMutableString *code = [NSMutableString string];
    while (code.length < kCodeLength) [code appendFormat:@"%C", [kLetters characterAtIndex:arc4random_uniform((uint32_t)kLetters.length)]];
    enter(code, YES);
}

void SGJamJoin(NSString *text) {
    NSString *code = SGJamCodeIn(text);
    if (code) enter(code, NO);
}

void SGJamLeave(void) {
    SGJamRoom *room = sg_room;
    if (!room) return;
    if (room->_connected) [room say:@{@"t" : room->_host ? @"end" : @"leave"}];
    room->_connected = NO;   // and what comes in or plays from now on is not the jam's
    // the goodbye is on its way before the socket shuts
    sg_room = nil;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [room endWith:nil]; });
    [room changed];
}

void SGJamSetOpen(BOOL open) {
    if (!SGJamHosting()) return;
    sg_room->_open = open;
    [sg_room say:@{@"t" : @"open", @"on" : @(open)}];
}

// "K7M-2QX" as it is shared, six letters alone, or either in lower case.
NSString *SGJamCodeIn(NSString *text) {
    NSString *set = [NSString stringWithFormat:@"[%@]", kLetters];
    NSString *upper = text.uppercaseString ?: @"";
    for (NSString *pattern in @[[NSString stringWithFormat:@"(?<![A-Z0-9])%@{3}-%@{3}(?![A-Z0-9])", set, set], [NSString stringWithFormat:@"^\\s*%@{3}[\\s-]?%@{3}\\s*$", set, set]]) {
        NSRange found = [upper rangeOfString:pattern options:NSRegularExpressionSearch];
        if (found.location == NSNotFound) continue;
        NSString *code = [[upper substringWithRange:found] stringByReplacingOccurrencesOfString:@"-" withString:@""];
        return [[code componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@""];
    }
    return nil;
}

NSString *SGJamInvite(void) {
    NSString *code = SGJamCode();
    return code ? [NSString stringWithFormat:@"Listen with me on Spotifried. Settings → More features → Web Jam, code %@-%@", [code substringToIndex:3], [code substringFromIndex:3]] : nil;
}

void SGJamUserDid(SGJamAct what) {
    if (sg_acting || !sg_room) return;
    SGJamRoom *room = sg_room;
    if (NSThread.isMainThread) [room userDid:what];
    else dispatch_async(dispatch_get_main_queue(), ^{ [room userDid:what]; });
}

BOOL SGJamTakesQueue(id tracks) {
    SGJamRoom *room = sg_room;
    if (sg_acting || !room || !room->_connected || room->_host || !room->_open) return NO;
    NSArray *list = [tracks isKindOfClass:NSArray.class] ? tracks : tracks ? @[tracks] : @[];
    BOOL sent = NO;
    for (id track in list) {
        NSString *uri = [track respondsToSelector:@selector(URI)] ? SGURIString([track URI]) : nil;
        if (!shareable(uri)) continue;
        sent = YES;
        dispatch_async(dispatch_get_main_queue(), ^{ [room say:@{@"t" : @"cmd", @"c" : @"add", @"uri" : uri}]; });
    }
    return sent;
}
