// The Apple Music theme (themes-next/liquid-glass, docs/concepts/theme-settings): its parts ask SGRAppleTheme() and draw
// the Music app's way instead of the redesign's own. Its choices are on its page (App/Themes/ThemeOptions.m).
#import <UIKit/UIKit.h>

BOOL SGRApplePausedShrink(void);        // the player's cover shrinks while paused: YES in every other theme
BOOL SGRAppleTheme(void);               // the theme Spotify was launched with
extern const char SGRAppleStarKey;        // on an add button drawn as a star (Player/PlayerApple.x)
NSNumber *SGRAppleSetting(NSString *key);   // what the theme sets over the shared settings; nil for a key it leaves
