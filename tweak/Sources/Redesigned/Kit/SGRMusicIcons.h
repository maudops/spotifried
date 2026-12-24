// Apple Music's icons in place of Spotify's, all over the app, for a theme whose page has "Icons" on Apple Music
// (App/Themes/ThemeOptions.m; the owner, 2026-12-19). Read at launch.
#import <UIKit/UIKit.h>

BOOL SGRMusicIcons(void);
NSString *SGRLikedSymbol(BOOL liked);   // a star where the Music app has one, a heart where Spotify does
