// Layout themes: how the redesign's pages are built rather than coloured. Read once at launch; a theme file carries
// them in its "layout" block (SGRTheme.h, format 2).
//
//     shape      the covers', cards' and tiles' corners: Rounded (the Kit's radii), Square, Circle (covers and tiles
//                round, cards twice as round), Wide (every Home shelf drawn large, as Top picks draws its first)
//     columns    Home's shortcut tiles (Spotify's 2) and Your Library's grid (Spotify's 3), reflowed by SGRRegrid.h
//     density    the grids' gaps and the shortcut tiles' height: Compact, Comfortable (Spotify's), Roomy
//     shelves    Home's sections hidden and in order: Arrange Home's own keys (Shared/HomeArrange), not stored here
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

#define SGRKeyLayoutShape @"spotifyglass.redesign.layout.shape"
#define SGRKeyLayoutHomeColumns @"spotifyglass.redesign.layout.homeColumns"        // 0 Spotify's, 1-3
#define SGRKeyLayoutLibraryColumns @"spotifyglass.redesign.layout.libraryColumns"  // 0 Spotify's, 2-5
#define SGRKeyLayoutDensity @"spotifyglass.redesign.layout.density"

typedef NS_ENUM(NSInteger, SGRLayoutShape) { SGRShapeRounded, SGRShapeSquare, SGRShapeCircle, SGRShapeWide };
typedef NS_ENUM(NSInteger, SGRLayoutDensity) { SGRDensityComfortable, SGRDensityCompact, SGRDensityRoomy };

// As of launch.
SGRLayoutShape SGRLayoutShapeNow(void);
NSInteger SGRLayoutHomeColumns(void);
NSInteger SGRLayoutLibraryColumns(void);
SGRLayoutDensity SGRLayoutDensityNow(void);
// A gap of Spotify's `gap` at the density.
CGFloat SGRLayoutGap(CGFloat gap);

// The keys a theme's layout block holds, by its names (shape, homeColumns, libraryColumns, density, homeOrder,
// homeHidden), and storing one. Names, not numbers, in files: {"shape": "circle", "density": "compact", ...}.
NSDictionary *SGRLayoutCurrent(void);
void SGRLayoutApply(NSDictionary *layout);

// Appearance > Layout.
NSArray<SGModRow *> *SGRLayoutRows(void);
