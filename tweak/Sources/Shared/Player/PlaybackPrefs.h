// Two of Spotify's own playback settings, read and set where its Settings page keeps them: Crossfade and Autoplay.
#import <Foundation/Foundation.h>

// NO until Spotify has made its preferences (as it starts), and then nothing here does anything.
BOOL SGPlaybackPrefsReady(void);
BOOL SGCrossfadeOn(void);
// On: the length it last had, 6 s for one never set.
void SGSetCrossfadeOn(BOOL on);
BOOL SGAutoplayOn(void);
void SGSetAutoplayOn(BOOL on);
