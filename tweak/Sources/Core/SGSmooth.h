// The screen kept at its full rate while something moves. UIKit's animations name no frame rate, so on a 120 Hz phone the
// system may play them slower; a display link that asks for 120 holds the whole screen there for as long as it runs. It
// rests the moment nothing moves, so a page standing still costs nothing.
//
// It also counts: with `motion` in trace.txt every movement is logged with its late frames, so a phone's log says what
// stuttered and by how much.
#import <Foundation/Foundation.h>

// Main thread. `what` names the movement in the log.
void SGSmooth(NSTimeInterval seconds, NSString *what);
