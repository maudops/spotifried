// Scrobbling (Mod Settings > Features > Scrobbling), under either look: what plays is sent to Last.fm and ListenBrainz.
//
//     Scrobbler.x       the player watched through PlayerState's observer, the hook Listening stats uses: now playing as
//                       a song starts, a scrobble once it has played half its length or four minutes (Last.fm's rule,
//                       songs over 30 s), counted in wall-clock time while it plays
//     ScrobbleClient.m  the two services' calls, the accounts (secrets in Keychain, never in settings or backups) and the
//                       queue: every scrobble is written to Application Support/spoti.pw/Scrobbles.json first and taken
//                       off only once its service accepted it, so plays made offline go when the network is back
//     ScrobblePage.m    the page
//
// Threading: main thread, the network's answers brought back to it.
#import <UIKit/UIKit.h>

#define SGKeyScrobbleLastFM @"spotifyglass.scrobble.lastfm"            // on once signed in, switchable
#define SGKeyScrobbleLastFMUser @"spotifyglass.scrobble.lastfm.user"
#define SGKeyScrobbleLastFMKey @"spotifyglass.scrobble.lastfm.apiKey"  // the API key; its secret is in Keychain
#define SGKeyScrobbleListenBrainz @"spotifyglass.scrobble.listenbrainz"
#define SGKeyScrobbleListenBrainzUser @"spotifyglass.scrobble.listenbrainz.user"
// Testing only: another base URL for a service (a mock server); unset in normal use.
#define SGKeyScrobbleLastFMBase @"spotifyglass.scrobble.lastfm.base"
#define SGKeyScrobbleListenBrainzBase @"spotifyglass.scrobble.listenbrainz.base"

extern NSNotificationName const SGScrobbleDidChangeNotification;   // accounts, the queue, the last result

typedef NS_ENUM(NSInteger, SGScrobbleService) { SGScrobbleLastFM, SGScrobbleListenBrainz };

@interface SGScrobbleTrack : NSObject
@property (nonatomic, copy) NSString *artist, *title, *album;
@property (nonatomic) NSTimeInterval duration;   // seconds, 0 when not known
@property (nonatomic) int64_t started;           // unix time it began
@end

BOOL SGScrobbleServiceOn(SGScrobbleService service);   // signed in and switched on
void SGScrobbleNowPlaying(SGScrobbleTrack *track);
void SGScrobbleSubmit(SGScrobbleTrack *track);   // queued, then sent
void SGScrobbleFlush(void);                      // sends what is waiting
NSUInteger SGScrobbleWaiting(void);
NSString *SGScrobbleLastResult(SGScrobbleService service);   // "Sent 12:04", "Waiting: offline", ...

// Accounts. Each calls back on the main queue with nil or the reason it failed.
void SGScrobbleLastFMSignIn(NSString *apiKey, NSString *secret, NSString *user, NSString *password, void (^done)(NSString *error));
void SGScrobbleListenBrainzSignIn(NSString *token, void (^done)(NSString *error));
void SGScrobbleSignOut(SGScrobbleService service);

UIViewController *SGScrobblePage(void);
