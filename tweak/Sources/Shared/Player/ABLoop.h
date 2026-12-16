// A–B loop (the player's ⋯ menu), under either look: A and B are taken from the playing position, and while both
// are set the song goes back to A each time it reaches B, until cleared or another song plays. A check ten times a
// second while a loop is set; nothing is stored.
//
// Threading: main thread only.
#import <Foundation/Foundation.h>

extern NSNotificationName const SGABLoopDidChangeNotification;

void SGABLoopSetA(void);     // here, now; a B before it is dropped
void SGABLoopSetB(void);     // here, now; after A, or A at the start when none is set
void SGABLoopClear(void);
// Milliseconds, -1 when not set, and the track they belong to.
NSInteger SGABLoopA(void);
NSInteger SGABLoopB(void);
BOOL SGABLoopActive(void);   // both set
NSString *SGABLoopSummary(void);   // "1:02 – 1:30", "From 1:02", nil
