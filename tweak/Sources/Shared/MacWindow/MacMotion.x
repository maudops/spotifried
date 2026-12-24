// On a Mac (PlayCover) Spotify quit by itself now and then: three crash reports of 2026-12-16 and 19 (9.1.90), all the
// same. A tilting card on Home is taken out, its CMMotionManager is deallocated, and while CoreMotion's motion thread winds down a
// timer of its own releases a bad pointer (objc_release under _dispatch_source_cancel_callout). A motion manager is kept
// for good there instead. Nothing of the kind has been seen on a phone, which is left alone.
#import "Core/SGCore.h"

%hook CMMotionManager
- (id)init {
    id manager = %orig;
    if (manager) CFBridgingRetain(manager);
    return manager;
}
%end

%ctor {
    if (NSProcessInfo.processInfo.isiOSAppOnMac) %init;
}
