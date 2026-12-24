#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Redesigned/Player/Player.h"
#import "SGRApple.h"

BOOL SGRAppleTheme(void) {
    static BOOL apple;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ apple = [SGThemeNow() isEqualToString:@"Apple Music"]; });
    return apple;
}

BOOL SGRApplePausedShrink(void) {
    return !SGRAppleTheme() || SGThemeFlag(@"pausedShrink", YES);
}

NSNumber *SGRAppleSetting(NSString *key) {
    static NSDictionary *settings;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        settings = @{SGRKeyNavbarHideLabels: @NO, SGRKeyNavbarAppleIcons: @(SGThemeChoice(@"icons", 0) == 0), SGRKeyHomeTopPicks: @YES, SGRKeyHomeTitle: @YES,
                     SGRKeyNowPlayingRoundedArtwork: @YES, SGRKeyPlayerVolume: @YES};
    });
    NSNumber *value = settings[key];
    return value && SGRAppleTheme() ? value : nil;
}
