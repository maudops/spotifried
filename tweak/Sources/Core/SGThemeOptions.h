// What the owner chose on a theme's own page (App/ThemePages.m), kept per theme. A name is one of three things: "--x", a
// variable of the theme's stylesheet, replaced as the sheet is compiled (Core/Style/SGStyle.m); a setting's key, which
// then beats the theme and the shared setting (Core/SGPrefs.m); or an option of the theme's own ("visualizer").
#import <Foundation/Foundation.h>

// The name in the installed theme's theme.json; nil without one. Read from the file each time.
NSString *SGThemeInstalled(void);
// The theme Spotify was launched with, which is the one on screen.
NSString *SGThemeNow(void);

id SGThemeOptionOf(NSString *theme, NSString *name);
void SGSetThemeOptionOf(NSString *theme, NSString *name, id value);   // nil goes back to the theme's own
void SGResetThemeOptions(NSString *theme);
NSDictionary<NSString *, id> *SGThemeOptions(NSString *theme);

// The launched theme's own options. Any thread; cheap enough to ask while drawing.
BOOL SGThemeFlag(NSString *name, BOOL fallback);
NSInteger SGThemeChoice(NSString *name, NSInteger fallback);
