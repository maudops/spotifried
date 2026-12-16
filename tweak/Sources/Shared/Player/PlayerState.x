// PlayerState.h names the hooks and why they are the ones.
#import "Core/SGCore.h"
#import "PlayerState.h"

NSString *SGURIString(id uri) {
    if ([uri isKindOfClass:NSString.class]) return uri;
    if ([uri isKindOfClass:NSURL.class]) return ((NSURL *)uri).absoluteString;
    return nil;
}

NSString *const SGPlayerAskedNotification = @"SGPlayerAsked";

static NSHashTable<id<SGPlayerStateObserver>> *sg_stateObservers;
static SPTPlayerState *sg_playerState;
static NSString *sg_stateKey;
// Set once the now playing platform has reported; the mod's own observer on the player stands down.
static BOOL sg_platformReported = NO;

void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer) {
    if (!observer) return;
    if (!sg_stateObservers) sg_stateObservers = [NSHashTable weakObjectsHashTable];
    [sg_stateObservers addObject:observer];
}

SPTPlayerState *SGPlayerState(void) {
    return sg_playerState;
}

// What an observer is told about; the state object itself is new with every position report.
static NSString *keyOf(SPTPlayerState *state) {
    SPTPlayerOptions *options = [state respondsToSelector:@selector(options)] ? state.options : nil;
    BOOL shuffling = [options respondsToSelector:@selector(shufflingContext)] && options.shufflingContext;
    NSDictionary *metadata = [state.track.metadata isKindOfClass:NSDictionary.class] ? state.track.metadata : nil;
    NSString *canvas = [metadata[@"canvas.url"] isKindOfClass:NSString.class] ? metadata[@"canvas.url"] : @"";
    NSString *kind = [metadata[@"canvas.type"] isKindOfClass:NSString.class] ? metadata[@"canvas.type"] : @"";
    return [NSString stringWithFormat:@"%@|%@|%d%d%d%d|%@|%@", SGURIString(state.track.URI), SGURIString(state.contextURI),
            state.isPaused, state.isPlaying, [state respondsToSelector:@selector(isLoading)] && state.isLoading, shuffling,
            canvas, kind];
}

// Trace "pause": when it was asked, when Spotify's state followed (the sound's end: Redesigned/Player/SGRSpectrumTap.m).
static CFTimeInterval sg_askedAt;
static int sg_asked = -1;

static void asked(BOOL paused, NSString *from) {
    dispatch_block_t tell = ^{
        CFTimeInterval now = CACurrentMediaTime();
        if (sg_asked == paused && now - sg_askedAt < 0.5) return;   // the controls ask the platform, which asks the player
        sg_asked = paused;
        sg_askedAt = now;
        SGTrace(@"pause", @"asked to %@ by %@", paused ? @"pause" : @"play", from);
        [NSNotificationCenter.defaultCenter postNotificationName:SGPlayerAskedNotification object:@(paused)];
    };
    if (NSThread.isMainThread) tell();
    else dispatch_async(dispatch_get_main_queue(), tell);
}

static void publish(SPTPlayerState *state) {
    if (sg_playerState && state.isPaused != sg_playerState.isPaused)
        SGTrace(@"pause", @"state paused=%d, %.0f ms after it was asked", state.isPaused, (CACurrentMediaTime() - sg_askedAt) * 1000);
    sg_playerState = state;
    NSString *key = keyOf(state);
    if ([key isEqualToString:sg_stateKey]) return;
    sg_stateKey = key;
    for (id<SGPlayerStateObserver> observer in sg_stateObservers.allObjects) [observer playerStateDidChange:state];
}

static void report(id state, BOOL platform) {
    if (![state isKindOfClass:objc_getClass("SPTPlayerState")]) return;
    dispatch_block_t apply = ^{
        if (platform) sg_platformReported = YES;
        else if (sg_platformReported) return;
        publish(state);
    };
    if (NSThread.isMainThread) apply();
    else dispatch_async(dispatch_get_main_queue(), apply);
}

@interface SGPlayerObserver : NSObject
@end

@implementation SGPlayerObserver
- (void)player:(id)player stateDidChange:(id)state {
    report(state, NO);
}
@end

static SGPlayerObserver *sg_ownObserver;

%hook _TtC23NowPlaying_PlatformImpl28StatefulPlayerImplementation
- (void)player:(id)player stateDidChange:(id)state {
    %orig;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGLog(@"player state: from %@, a %@, on the main thread %d", [player class], [state class], NSThread.isMainThread);
    });
    report(state, YES);
}
- (void)setIsPaused:(BOOL)paused {
    asked(paused, @"the platform");
    %orig;
}
%end

%hook SPTEsperantoPlayer
- (id)pause:(id)options {
    asked(YES, @"the player");
    return %orig;
}
- (id)resume:(id)options {
    asked(NO, @"the player");
    return %orig;
}
- (void)addPlayerObserver:(id)observer {
    %orig;
    id player = self;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_ownObserver = [SGPlayerObserver new];
            [(id<SPTPlayer>)player addPlayerObserver:sg_ownObserver];
            id state = [player respondsToSelector:@selector(state)] ? [(id<SPTPlayer>)player state] : nil;
            if (state) report(state, NO);
        });
    });
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"_TtC23NowPlaying_PlatformImpl28StatefulPlayerImplementation", @"SPTEsperantoPlayer", @"SPTPlayerState"]);
}
