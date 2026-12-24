#import <MediaPlayer/MediaPlayer.h>
#import "Core/SGCore.h"

// On a Mac (PlayCover) macOS asked "Spotify would like to access Apple Music, your music and video activity and your media
// library" after every build, for the reason MacBluetooth.x gives: each import is a new app to it. The system's log of
// 2026-12-19 has the requests (tccd, kTCCServiceMediaLibrary, com.spotify.client), and only Spotify's binary links
// MPMediaLibrary and MPMediaQuery. They find songs in the phone's Music library, nothing a Mac copy has: there the answer is
// "denied", and the library is never opened. Phones never run this.
%hook MPMediaLibrary
+ (MPMediaLibraryAuthorizationStatus)authorizationStatus {
    return MPMediaLibraryAuthorizationStatusDenied;
}
+ (void)requestAuthorization:(void (^)(MPMediaLibraryAuthorizationStatus))handler {
    SGLog(@"mac: the music library asked for, answered as denied");
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{ handler(MPMediaLibraryAuthorizationStatusDenied); });
}
- (void)beginGeneratingLibraryChangeNotifications {
}
- (void)endGeneratingLibraryChangeNotifications {
}
- (NSDate *)lastModifiedDate {
    return NSDate.distantPast;
}
%end

%hook MPMediaQuery
- (NSArray *)items {
    return @[];
}
- (NSArray *)collections {
    return @[];
}
%end

%ctor {
    if (!NSProcessInfo.processInfo.isiOSAppOnMac) return;
    %init;
}
