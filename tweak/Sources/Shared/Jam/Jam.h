// Web Jam (Mod Settings > More features > Web Jam), under either look: people with Spotifried hear the same song at the
// same moment, over the mod's own relay (server/jam/worker.js), not Spotify's Jam. Each phone plays from its own account;
// the relay carries song URIs with their names, positions and the nicknames people typed.
//
//     Jam.m      the room: the socket, the relay's clock, and the two sides. The host's player is the truth: what it
//                plays, where it is and the songs after it are sent as they change. A guest's player is brought to that.
//     JamHooks.x what a guest does on their own player (pause, skip, seek, another song, Add to queue) sent to the host,
//                who does it for everyone; if the host keeps the controls, a guest's pause is their own
//     JamPage.m  the page
//
// Threading: main thread, the socket's answers brought back to it.
#import <UIKit/UIKit.h>

#define SGKeyJamName @"spotifyglass.jam.name"
#define SGKeyJamServer @"spotifyglass.jam.server"   // another relay, "wss://…"; the build's own when unset

extern NSNotificationName const SGJamDidChangeNotification;

typedef NS_ENUM(NSInteger, SGJamPhase) { SGJamOff, SGJamConnecting, SGJamOn };

SGJamPhase SGJamCurrentPhase(void);
BOOL SGJamHosting(void);
BOOL SGJamOpen(void);                     // guests may control the music
NSString *SGJamCode(void);
NSString *SGJamStatus(void);              // a line for the page and the player's menu
NSArray<NSDictionary *> *SGJamMembers(void);   // {id, name, host}
NSString *SGJamMe(void);                  // this phone's id among them
BOOL SGJamHasServer(void);

void SGJamStart(void);
void SGJamJoin(NSString *code);           // anything a code can be read from: "k7m-2qx", an invite's text
void SGJamLeave(void);                    // the host's leaving ends it for everyone
void SGJamSetOpen(BOOL open);
NSString *SGJamCodeIn(NSString *text);    // nil when there is none
NSString *SGJamInvite(void);              // the text to share

// From the hooks. SGJamActing is YES while the jam itself is working the player.
BOOL SGJamActing(void);
typedef NS_ENUM(NSInteger, SGJamAct) { SGJamPause, SGJamResume, SGJamNext, SGJamPrevious, SGJamSeek, SGJamPlay };
void SGJamUserDid(SGJamAct act);
BOOL SGJamTakesQueue(id tracks);          // YES: a guest's Add to queue went to the host instead

void SGJamShare(void);                    // the share sheet, with the invite
UIViewController *SGJamPage(void);
