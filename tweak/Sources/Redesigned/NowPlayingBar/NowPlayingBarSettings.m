#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "NowPlayingBar.h"

// The Now Playing Bar page of Mod Settings' Look group (App/ModSettings.x): the device button, the cover's shape, the
// progress line, and Spotify's own flag for the bar moving in between the tabs as a page scrolls.
UIViewController *SGRNowPlayingBarSettingsPage(void) {
    return [[SGModPage alloc] initWithTitle:@"Now Playing Bar" intro:nil sections:@[
        SGNotedSection(nil, @[
            SGHideRow(@"Hide the device button", nil, SGRHideBarConnect),
        ], @"Applies after you restart Spotify."),
        SGNotedSection(nil, SGRNowPlayingBarRows(),
                       @"The mini player transition moves the bar in between two tabs as you scroll down, as Apple Music does."),
    ] footer:nil];
}

NSArray<SGModRow *> *SGRNowPlayingBarRows(void) {
    SGModRow *roundedArtwork = SGOptionRow(@"Rounded-square album art", @"Use rounded corners instead of a circle",
                                            SGRKeyNowPlayingRoundedArtwork);
    roundedArtwork.changed = ^(BOOL on) { SGRNowPlayingBarRefresh(); };
    SGModRow *progressThickness = SGSliderRow(@"Progress line thickness", nil, 0, 5, 0.25,
        ^double {
            NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
            return [defaults objectForKey:SGRKeyNowPlayingProgressThickness]
                ? [defaults doubleForKey:SGRKeyNowPlayingProgressThickness] : 2;
        },
        ^(double value) {
            [NSUserDefaults.standardUserDefaults setDouble:MIN(5, MAX(0, value)) forKey:SGRKeyNowPlayingProgressThickness];
            SGRNowPlayingBarRefresh();
        },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.2g pt", value]; });
    return @[
        roundedArtwork,
        progressThickness,
        SGFlagRow(@"Mini player transition animations", @"ios-feature-nowplaying.miniplayer_transition_animations"),
    ];
}
