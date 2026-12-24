// What is done on this player by hand while in a Web Jam (Jam.h). SPTEsperantoPlayer's methods and their types were read
// off the running app (9.1.90, driver's `objc`, 2026-12-19); the short forms end in the long ones hooked here. A
// song tapped in a list passes none of them: Jam.m sees it in what plays.
#import "Core/SGCore.h"
#import "Jam.h"

%hook SPTEsperantoPlayer
- (id)pause:(id)options {
    SGJamUserDid(SGJamPause);
    return %orig;
}
- (id)resume:(id)options {
    SGJamUserDid(SGJamResume);
    return %orig;
}
- (id)skipToNextTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    SGJamUserDid(track ? SGJamPlay : SGJamNext);   // a song further down the queue is a song picked
    return %orig;
}
- (id)skipToPreviousTrackWithOptions:(id)options track:(id)track loggingParams:(id)params {
    SGJamUserDid(track ? SGJamPlay : SGJamPrevious);
    return %orig;
}
- (id)seekTo:(double)seconds relative:(long long)from options:(id)options creatorTimestampPositionMs:(double)ms {
    SGJamUserDid(SGJamSeek);
    return %orig;
}
// Still added here too: what it answers is Spotify's to make, and the next song from the host replaces this queue.
- (id)addToQueue:(id)track options:(id)options loggingParams:(id)params {
    SGTrace(@"jam", @"add to queue: %@", track);
    SGJamTakesQueue(track);
    return %orig;
}
%end

%ctor {
    %init;
    SGRequireClasses(@[@"SPTEsperantoPlayer", @"SPTPlayerContext", @"SPTPlayOptions", @"SPTPlayerTrack"]);
}
