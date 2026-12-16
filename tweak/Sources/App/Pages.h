#import <UIKit/UIKit.h>


// Redesigned UI, the one switch between the two looks, and what its ⓘ reads out.
void SGSetRedesignedUI(BOOL on);

UIViewController *SGAppearanceSettingsPage(void);   // Appearance for the selected look and the shared sidebar badge
UIViewController *SGPlayerSettingsPage(void);
UIViewController *SGLyricsSettingsPage(void);  // its sources in either look, and the redesign's display
UIViewController *SGNavbarPage(void);       // the Tab Bar page of whichever look is stored
UIViewController *SGHomeLookSettingsPage(void);
UIViewController *SGNowPlayingBarPage(void);
UIViewController *SGPagesSettingsPage(void);   // albums, artists, playlists, Your Library and long lists
@class SGModRow;
SGModRow *SGBlockedArtistsRow(void);
