#import <UIKit/UIKit.h>

#define SGRKeyAccent @"spotifyglass.redesign.accent"   // 0xRRGGBB
// The accent follows the song playing: its cover's main colour, made bright enough to read on black. The custom colour
// stays what Spotify's own green is swapped for (that swap is made once, at launch) and what a grey cover falls back to.
#define SGRKeyAccentFollowsSong @"spotifyglass.redesign.accent.followsSong"

// Posted on the main thread whenever SGRAccent() changes: a colour picked, the source switched, or the next song's
// colour read while the accent follows the song. Whatever the mod paints in the accent listens for it.
extern NSNotificationName const SGRAccentDidChangeNotification;

UIColor *SGRAccentColor(void);   // nil while Spotify's own green is kept
NSString *SGRAccentLabel(void);  // "#RRGGBB", or the name of Spotify's own
BOOL SGRAccentFollowsSong(void);
void SGRSetAccentFollowsSong(BOOL follows);
void SGRAccentChanged(void);     // posts SGRAccentDidChangeNotification
void SGRPickAccent(void);        // the system colour picker over the top of the app, stored on the way out

@class SGModRow;
NSArray<SGModRow *> *SGRAppearanceRows(void);   // the accent colour, for the Appearance page
SGModRow *SGRProfilePhotoRow(void);             // Home's avatar, for the Home page
