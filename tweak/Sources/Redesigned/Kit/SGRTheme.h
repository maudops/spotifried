// The redesign's theme: the colours Spotify paints its screens with, swapped for the theme's where they are born
// (SGRAccent.x, SGRAmoled.x), plus the accent, fonts and backgrounds, which keep their own keys and are what a theme
// file carries along with the colours. Read once at launch; a new theme restarts Spotify.
//
// Spotify's palette, as the recorded trees paint it (out/map, 2026-11-26): #121212 base (black in the redesign),
// #1F1F1F placeholders and surfaces, #292929 cards, #B3B3B3 secondary text, #E91429 its red, #1ED760 its green.
#import <UIKit/UIKit.h>

#define SGRKeyThemeColors @"spotifyglass.redesign.theme.colors"   // role name -> "#RRGGBB"
#define SGRKeyThemeName @"spotifyglass.redesign.theme.name"

typedef NS_ENUM(NSInteger, SGRThemeRole) {
    SGRThemeBackground,      // #121212 and the near-blacks around it
    SGRThemeSurface,         // #1F1F1F
    SGRThemeSurfaceRaised,   // #292929
    SGRThemeTextSecondary,   // #B3B3B3
    SGRThemeDestructive,     // #E91429
    SGRThemeRoleCount,
};

NSString *SGRThemeRoleKey(SGRThemeRole role);     // "background", the name in a theme file
NSString *SGRThemeRoleTitle(SGRThemeRole role);   // "Background", for the editor
uint32_t SGRThemeRoleDefault(SGRThemeRole role);  // the redesign's own, what an unset role is
uint32_t SGRThemeRGB(SGRThemeRole role);          // the stored one, as of launch for the swap
void SGRThemeSetRGB(SGRThemeRole role, uint32_t rgb);
UIColor *SGRThemeUIColor(SGRThemeRole role);

// The swap at launch: a colour of Spotify's palette becomes the theme's. NO when the colour is none of them.
// Safe from any thread once the %ctor has run.
BOOL SGRThemeSwapRGB(CGFloat *r, CGFloat *g, CGFloat *b);
BOOL SGRThemeSwapsAnything(void);
CGColorRef SGRThemeCopyBackgroundCG(CGFloat alpha);
// The role as of launch while a theme has changed it from the default, else nil (the caller keeps its own colour).
UIColor *SGRThemeLaunchColor(SGRThemeRole role);

// A theme as a file: {"spotifriedTheme": 2, "name", "colors": {role: "#RRGGBB", "accent": ...}, "settings": {key: value},
// "layout": {...}} (SGRLayout.h). Format 1, without "layout", still reads and leaves the layout alone.
// "settings" carries the font and background keys only (SGRThemeCarriedKeys), never anything else of the user's.
// Format 2 also carries "lyrics" ({key: value}, the lyrics' look and every key under SGRThemeLyricsLayoutPrefix) and
// "wallpaper" (your photo as base64 JPEG, at most SGRThemeWallpaperBytes, while it is the background).
#define SGRThemeLyricsLayoutPrefix @"spotifyglass.redesign.lyricsLayout."
#define SGRThemeWallpaperBytes (500 * 1024)
#define SGRKeyThemeGalleryURL @"spotifyglass.redesign.theme.galleryURL"
#define SGRThemeGalleryDefaultURL @"https://raw.githubusercontent.com/maudops/spotifried/spotifried/themes/index.json"
NSArray<NSString *> *SGRThemeCarriedKeys(void);
NSDictionary *SGRThemeCurrent(void);
// Stores a theme file's colours and carried settings. NO with the reason when it is not a theme.
BOOL SGRThemeApply(NSDictionary *theme, NSString **error);

// The built-in presets, in the order the page lists them; the first is the redesign as it ships.
NSArray<NSDictionary *> *SGRThemePresets(void);
NSString *SGRThemeName(void);

// Appearance > Theme (SGRThemePage.m).
UIViewController *SGRThemePage(void);
