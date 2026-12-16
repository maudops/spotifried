#import <UIKit/UIKit.h>
#import "Headers/SPTPlayer.h"

// A URI Spotify types as id (NSURL or NSString) as a string; nil for anything else.
NSString *SGURIString(id uri);

@protocol SGPlayerStateObserver <NSObject>
// Called when the track, context, Canvas metadata, paused, playing, loading or shuffle changed, not for position.
- (void)playerStateDidChange:(SPTPlayerState *)state;
@end
// Observers are held weakly and need no removal.
// Posted on the main thread the moment a pause or a resume is asked of the player, object @YES for a pause. Spotify's own
// state says so 0.3 to 1.65 s later (barplay trace, 0.71.0), so what should turn at the touch listens to this one.
extern NSString *const SGPlayerAskedNotification;
void SGAddPlayerStateObserver(id<SGPlayerStateObserver> observer);
// The last state reported, nil before the player has reported one.
SPTPlayerState *SGPlayerState(void);
