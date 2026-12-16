#import <Foundation/Foundation.h>

// tweak/Makefile passes -DSG_DRIVER=0 or 1; a build that passes nothing has no phone driver.
#ifndef SG_DRIVER
#define SG_DRIVER 0
#endif

BOOL SGIsDebugBuild(void);
NSString *SGScreenTree(void);
// The full-detail capture for the Simulator replica (SGCapture.m): JSON with every view and image. Main thread.
NSData *SGScreenCapture(NSDictionary<NSString *, NSString *> *params);
void SGDumpScreen(NSString *reason);

// Spotify's player (SPTEsperantoPlayer), once anything has read its state; nil before. FLEX builds only
// (Diagnostics/PlayerState.x).
id SGDiagnosticsPlayer(void);

// The phone driver (Driver.m), in builds made with SG_DRIVER=1 only. A command's answer is JSON:
// ok, cmd, and the command's fields or error.
BOOL SGDriverHandles(NSString *command);
NSData *SGDriverRun(NSString *command, NSDictionary<NSString *, NSString *> *params);

// The tree server's answer to one request (path "tree", "screenshot.png" or a driver command): the body, with
// its HTTP status line and content type. Any thread.
NSData *SGServe(NSString *path, NSDictionary<NSString *, NSString *> *params, NSString **status, NSString **type);

// The remote link (Diagnostics/Remote.m): in FLEX builds made with SG_RELAY_URL, the app fetches tree server
// requests from scripts/relay.py on the computer and posts the answers back, so the computer can test the app
// over the internet, with no cable. Does nothing in other builds.
void SGRemoteStart(void);
