// Spotify's preferences object, kept as it is made (PlaybackPrefs.h). Crossfade has accessors of its own; Autoplay is the
// key player.autoplay (binary, 9.1.90) of the same store, which says nothing about a key never set: Autoplay is then on.
#import "Core/SGCore.h"
#import "PlaybackPrefs.h"

@interface _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation : NSObject
@property (nonatomic) BOOL audioCrossfade;
@property (nonatomic) NSInteger audioCrossfadeTime;
- (BOOL)prefsGetBool:(NSString *)key;
- (BOOL)prefsSetBool:(NSString *)key val:(BOOL)on;
@end

static NSString *const kAutoplay = @"player.autoplay", *const kLength = @"spotifyglass.crossfade.length";
static __weak _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation *sg_prefs;

%hook _TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation
- (id)initWithScheduler:(id)scheduler {
    id made = %orig;
    sg_prefs = made;
    return made;
}
%end

BOOL SGPlaybackPrefsReady(void) {
    return sg_prefs != nil;
}

BOOL SGCrossfadeOn(void) {
    return sg_prefs.audioCrossfadeTime > 0;
}

void SGSetCrossfadeOn(BOOL on) {
    NSInteger now = sg_prefs.audioCrossfadeTime;
    if (!on && now > 0) SGSetInt(kLength, now);
    sg_prefs.audioCrossfadeTime = on ? MAX(1, SGInt(kLength, 6)) : 0;
    sg_prefs.audioCrossfade = on;
}

// Whether the signed-in user's preferences file names the key.
static BOOL autoplayStored(void) {
    NSString *users = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject stringByAppendingPathComponent:@"Users"];
    for (NSString *user in [NSFileManager.defaultManager contentsOfDirectoryAtPath:users error:nil]) {
        NSString *file = [NSString stringWithContentsOfFile:[[users stringByAppendingPathComponent:user] stringByAppendingPathComponent:@"prefs"] encoding:NSUTF8StringEncoding error:nil];
        if ([file containsString:[kAutoplay stringByAppendingString:@"="]]) return YES;
    }
    return NO;
}

BOOL SGAutoplayOn(void) {
    static BOOL stored;
    if (!stored) stored = autoplayStored();
    return !stored || [sg_prefs prefsGetBool:kAutoplay];
}

void SGSetAutoplayOn(BOOL on) {
    [sg_prefs prefsSetBool:kAutoplay val:on];
}

%ctor {
    Class prefs = objc_getClass("_TtC31Preferences_CorePreferencesImpl28SPTPreferencesImplementation");
    if (![prefs instancesRespondToSelector:@selector(prefsGetBool:)] || ![prefs instancesRespondToSelector:@selector(prefsSetBool:val:)]) return;
    %init;
}
