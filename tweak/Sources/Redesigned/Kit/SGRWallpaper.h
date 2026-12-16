// Your own photo behind the redesign: Appearance > Background > Your photo. The photo is picked with PHPicker and a
// copy kept in the app's container (Application Support/spoti.pw/Wallpaper.jpg), so it stays when the original is
// deleted from Photos. It is shown by SGRAmbientView in SGRAmbientWallpaper mode wherever the cover background would
// be (Home, Search, Library, the side drawer, Settings and the mod's pages, the other pages PageBackgrounds.x
// dresses), blurred, dimmed and moving with the phone by the amounts set here. The content over it is the glass the
// cover background already has, and Spotify's black under it is cleared the way the cover's is.
//
// Threading: main thread, except SGRWallpaperCopyImage's work, which runs off it.
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"
#import "SGRAmbient.h"

#define SGRKeyWallpaperBlur @"spotifyglass.redesign.wallpaper.blur"         // 0-100, 0
#define SGRKeyWallpaperDim @"spotifyglass.redesign.wallpaper.dim"           // 0-90 (%), 35
#define SGRKeyWallpaperParallax @"spotifyglass.redesign.wallpaper.parallax" // 0-40 (pt), 12
#define SGRKeyWallpaperScope @"spotifyglass.redesign.wallpaper.scope"       // SGRWallpaperScope, everywhere

// The values Appearance > Background stores (SGRKeyHomeBackground) for your photo and for the song's colours drifting
// behind every page (SGRFluid.h); 0-2 are Home's own.
#define SGRBackgroundWallpaper 3
#define SGRBackgroundColours 4

// How the app's background is drawn now: your photo, the drifting colours, else the blurred cover.
SGRAmbientMode SGRAmbientModeNow(void);

typedef NS_ENUM(NSInteger, SGRWallpaperScope) {
    SGRWallpaperEverywhere,   // every page the cover background reaches
    SGRWallpaperTabs,         // Home, Search and Your Library
    SGRWallpaperHomeOnly,
};

typedef NS_ENUM(NSInteger, SGRWallpaperPlace) {
    SGRWallpaperPlaceHome,
    SGRWallpaperPlaceSearch,
    SGRWallpaperPlaceLibrary,
    SGRWallpaperPlaceOther,   // the side drawer, Settings, the mod's pages and the rest
};

extern NSNotificationName const SGRWallpaperDidChangeNotification;

// Whether a photo is stored.
BOOL SGRWallpaperStored(void);
// Background is Your photo and a photo is stored.
BOOL SGRWallpaperChosen(void);
// The above, and the scope takes in `place`.
BOOL SGRWallpaperShowsOn(SGRWallpaperPlace place);
NSInteger SGRWallpaperBlur(void);
CGFloat SGRWallpaperDim(void);        // 0-0.9
CGFloat SGRWallpaperParallax(void);   // points

// The stored photo blurred by `blur`, from a cache per amount; nil while it is being made, `done` then gets it.
UIImage *SGRWallpaperImage(NSInteger blur, void (^done)(UIImage *image));

// Opens the photo picker; on a pick the photo is stored, Background set to Your photo and the notification posted.
void SGRWallpaperPick(void);
void SGRWallpaperRemove(void);

// The rows under Appearance > Background while Your photo is chosen.
NSArray<SGModRow *> *SGRWallpaperRows(BOOL (^shown)(void));

// For theme files (SGRTheme.m): the photo as a JPEG no larger than `maxBytes`, and storing one.
NSData *SGRWallpaperJPEG(NSUInteger maxBytes);
BOOL SGRWallpaperStoreJPEG(NSData *data);
