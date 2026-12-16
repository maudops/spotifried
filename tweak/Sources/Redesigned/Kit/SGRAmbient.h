// The ambient background behind a redesigned page: one view laid under the whole page from the top of the screen
// down, held still while the page's lists scroll over it, under SGRAmbientDim of SGRAmbientBase so text stays clear.
//
// What it shows is `mode` of the page's artwork: the playing track's cover when `followsPlaying` (`artwork` while
// nothing plays), else `artwork`. With no artwork at all it falls back to Spotify's green. Home sets it from
// Redesigned/Home/HomeTopPicks.x; the other pages are to follow (player: the track, album, playlist and artist:
// their own art, Library, Search, Queue and Settings: the playing track or green).
//
// Blurred covers and cover colours are kept per image while it lives, so going back to a page costs nothing, and
// every change crossfades over SGRCrossfade.
//
// Threading: main thread only; the blur runs off it.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, SGRAmbientMode) {
    SGRAmbientBlurredCover,   // the cover blurred by `blur` across the page
    SGRAmbientCoverColour,    // the cover's colour, washing down the page
    SGRAmbientGreen,          // Spotify's green (the accent colour) washing down the page
    SGRAmbientBlobs,          // the cover's colours moving slowly (SGRFluid.h)
    SGRAmbientWallpaper,      // your own photo (SGRWallpaper.h), blurred, dimmed and moving as it says
};

@interface SGRAmbientView : UIView
@property (nonatomic) SGRAmbientMode mode;
// 0-100, the blurred cover's; 60 to begin with.
@property (nonatomic) NSInteger blur;
@property (nonatomic) BOOL followsPlaying;
@property (nonatomic, strong) UIImage *artwork;
// Puts the view at the back of `page` over the window's bounds; call on every layout pass of the page.
- (void)placeInPage:(UIView *)page;
// What it shows, worked out now rather than on the next turn: for a view about to go on screen, so it doesn't fade in.
- (void)refresh;
@end
