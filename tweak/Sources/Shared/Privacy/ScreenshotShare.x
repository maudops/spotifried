// Spotify opens its Share sheet on every screenshot: Screenshot_ScreenshotDetectionImpl's ApplicationEventSource listens
// for UIApplicationUserDidTakeScreenshotNotification (the 9.1.90 binary's strings), and so do Share_LyricsImpl's
// LyricsScreenshotHandler and the ads' AdScreenshotDetector. With the switch on, that notification is not posted at all,
// whichever way it is sent. Trace `screenshot` (Diagnostics.x) needs it, so it goes through while that trace is on.
#import "Core/SGCore.h"
#import "Privacy.h"

static BOOL drop(NSString *name) {
    if (![name isEqualToString:UIApplicationUserDidTakeScreenshotNotification]) return NO;
    SGTrace(@"shotshare", @"screenshot notification dropped");
    return YES;
}

%hook NSNotificationCenter
- (void)postNotification:(NSNotification *)notification {
    if (drop(notification.name)) return;
    %orig;
}
- (void)postNotificationName:(NSNotificationName)name object:(id)object {
    if (drop(name)) return;
    %orig;
}
- (void)postNotificationName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)userInfo {
    if (drop(name)) return;
    %orig;
}
%end

%ctor {
    if (!SGEnabled(SGKeyNoScreenshotShare) || SGTraceOn(@"screenshot")) return;
    %init;
}
