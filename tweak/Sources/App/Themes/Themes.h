// The themes as the owner meets them in settings: the card at the top of the mod's settings, the gallery, and a page for
// each theme drawn in that theme's own look with settings made for it (docs/concepts/theme-settings, approved 2026-12-10).
// What is chosen is kept per theme (Core/SGThemeOptions.h). Everything here is drawn by hand rather than with labels: the
// theme on screen restyles every label in the app, and a page must look like its own theme whichever is on.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, SGTLook) { SGTLookAmp, SGTLookTerminal, SGTLookApple, SGTLookLucid, SGTLookSpotify, SGTLookPod };
typedef NS_ENUM(NSInteger, SGTKind) { SGTSwitch, SGTSegments, SGTSwatches, SGTSlider };

@interface SGTOption : NSObject
@property (nonatomic) SGTKind kind;
@property (nonatomic, copy) NSString *title, *note;
@property (nonatomic, copy) NSString *name;                                 // in SGThemeOptions
@property (nonatomic) NSInteger fallback;                                   // the theme's own: 1 for a switch that is on
@property (nonatomic, copy) NSArray<NSString *> *choices;                   // segments' names, swatches' "#RRGGBB" or "song"
// What each choice also sets (a stylesheet's variables, settings' keys); the fallback takes them away again.
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *sets;
@property (nonatomic, copy) NSDictionary<NSString *, id> *(^setsFor)(NSInteger value);   // a slider's, from 0 to 100
@end

@interface SGTGroup : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSArray<SGTOption *> *options;
@end

@interface SGTTheme : NSObject
@property (nonatomic, copy) NSString *name, *line, *note;   // theme.json's name; a line about it; what the page ends with
@property (nonatomic) SGTLook look;
@property (nonatomic, copy) NSArray<SGTGroup *> *groups;
@end

// App/Themes/ThemeOptions.m
NSArray<SGTTheme *> *SGTThemes(void);
SGTTheme *SGTThemeNamed(NSString *name);   // nil for one that is not the build's
NSString *SGTAccent(SGTTheme *theme);       // the accent chosen on its page: "#RRGGBB" or "song"; nil for a theme without the choice
NSInteger SGTChoice(SGTTheme *theme, NSString *name);   // the value of the option of that name
NSInteger SGTValue(SGTTheme *theme, SGTOption *option);
void SGTSetValue(SGTTheme *theme, SGTOption *option, NSInteger value);
extern NSNotificationName const SGTOptionChanged;   // object: the theme

// App/Themes/ThemeParts.m
typedef struct { uint32_t page, panel, key, ink, accent, dim; } SGTColours;
SGTColours SGTColoursOf(SGTTheme *theme);
UIColor *SGTColour(uint32_t rgb, CGFloat alpha);   // past the redesign's swap of Spotify's palette
uint32_t SGTHex(NSString *hex);
UIColor *SGTOnWhite(void);   // words on a face filled with UIColor.whiteColor
UIFont *SGTFont(SGTLook look, CGFloat size, UIFontWeight weight);
void SGTDraw(NSString *text, CGRect rect, UIFont *font, UIColor *color, NSTextAlignment alignment);   // one line, centred in height
void SGTFill(CGRect rect, UIColor *color);
void SGTRoundFill(CGRect rect, CGFloat radius, UIColor *color);
void SGTBevel(CGRect rect, BOOL sunken);
void SGTDisplay(CGRect rect);   // Amp '97's LCD

// A key, a swatch or a switch of a theme's, or a plain capsule ("Use").
typedef NS_ENUM(NSInteger, SGTFace) { SGTFaceKey, SGTFaceSwatch, SGTFaceToggle, SGTFaceFilled, SGTFacePlain };
@interface SGTKey : UIControl
- (instancetype)initWithFace:(SGTFace)face theme:(SGTTheme *)theme text:(NSString *)text;
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic) BOOL on;
- (CGSize)wanted;
@end

// App/Themes/ThemePictures.m
UIView *SGTPreview(SGTTheme *theme);       // the live preview at the top of a theme's page, as tall as it wants; nil for none
UIView *SGTLucidPage(void);                // the colours behind Lucid's page
UIView *SGTMiniature(SGTTheme *theme);     // 104 x 150

// App/Themes/ThemePages.m
UIViewController *SGTPage(SGTTheme *theme);
UIViewController *SGTGallery(void);
// App/Themes/ThemePod.m: Pod's page, its own Settings menu (docs/concepts/pod-settings, approved 2026-12-13).
UIViewController *SGTPodPage(SGTTheme *theme);
// "Your theme", over `search`, for the top of the mod's settings.
UIView *SGTRootHeader(UIView *search);

// App/Pages.m, which holds the build's packages.
void SGUseTheme(NSString *name);                        // installs it and offers the restart
NSData *SGThemeFile(NSString *theme, NSString *path);   // a file out of a theme's package
