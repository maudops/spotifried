#import <UIKit/UIKit.h>

extern const CGFloat SGRSideMargin;      // 16, the page's side margin
extern const CGFloat SGRGrid;            // 8, every gap is a multiple of it
extern CGFloat SGRRadiusArtwork;    // 12, the player's cover
extern CGFloat SGRRadiusCard;       // 16, a content card
extern CGFloat SGRRadiusCover;      // 8, a release cover in a list
extern CGFloat SGRRadiusThumb;      // 6, a row's thumbnail up to 64pt
extern const CGFloat SGRGlassCircleSize; // 44, a round glass behind a top bar button
extern const CGFloat SGRActionHeight;    // 48, a button of the action row under a hero
extern const CGFloat SGRActionSpacing;   // 12, between the buttons of an action row
extern const CGFloat SGRGlassSpacing;    // 16, how near two glass shapes merge in one container
extern const NSTimeInterval SGRCrossfade;   // 0.35, a new image or field colour fading in

UIColor *SGRPrimary(void);      // white
UIColor *SGRSecondary(void);    // white 65%, 80% with Increase Contrast
UIColor *SGRTertiary(void);     // white 40%, 60% with Increase Contrast
UIColor *SGRAccent(void);       // the accent colour of Appearance, else Spotify's green
NSInteger SGRAccentRGB(void);   // that colour as 0xRRGGBB, for following the cover (PlayerCoverAccent.x)
// The view SGRPlainCheck.x marks the stand-in checkmark with, for the player to tint it too, and its switch (off,
// read at launch).
extern NSString *const SGRPlainCheckIdentifier;
#define SGRKeyPlainCheck @"spotifyglass.redesign.plaincheck"
UIColor *SGRNeutralField(void); // #121212, the field before a colour arrives; SGRAmoled.x turns it black
// Where glass cannot be (Reduce Transparency), the shape it would have had: white 16% over the field.
UIColor *SGRSolidGlassFill(void);
// A content surface on the field (a card), a step lighter than the field it sits on.
UIColor *SGRElevated(UIColor *field);
UIColor *SGRHairline(void);
// The ambient look's materials, over the blurred cover behind a page: Home now, every page later.
extern CGFloat SGRRadiusPill;       // 12, a filter pill
extern const CGFloat SGRPillHeight;      // 42, a filter pill drawn taller than Spotify's own
extern CGFloat SGRRadiusTile;       // 14, a shortcut tile's glass, at most half its height
extern CGFloat SGRRadiusLargeCard;  // 26, a large card of Top picks
extern const CGFloat SGRAmbientDim;      // 0.6, the dark laid over the blurred cover
UIColor *SGRAmbientBase(void);  // #050706, under the cover and where none has come yet
UIColor *SGRGlassFill(void);    // white 5%, a glass surface: a tile, a card, a pill
UIColor *SGRGlassBorder(void);  // white 7%, its edge
UIColor *SGRGlassSeparator(void); // white 7%, between the rows of a grouped section
UIColor *SGRMint(void);         // #B8E8CC, the selected pill
UIColor *SGRMintInk(void);      // #10271B, text on the mint

UIFont *SGRFont(UIFontTextStyle style, UIFontWeight weight, UIContentSizeCategory largest);
// The same font with digits of one width, so a time or a count does not twitch as it changes.
UIFont *SGRMonospacedDigitsFont(UIFont *font);

BOOL SGRReduceMotion(void);
BOOL SGRReduceTransparency(void);
BOOL SGRIncreaseContrast(void);

typedef NS_ENUM(NSInteger, SGRMotion) {
    SGRMotionLayout,   // a spring with no overshoot, for anything moving or resizing
    SGRMotionPress,    // a spring with a little bounce, for press feedback
    SGRMotionFade,     // an ease in and out over SGRCrossfade, kept under Reduce Motion
    SGRMotionRespond,  // a spring with a touch of bounce, for a tap bringing something back
    SGRMotionExit,     // a quick ease out, for something leaving the screen
};
void SGRAnimate(SGRMotion motion, void (^animations)(void), void (^completion)(BOOL finished));
// A layout spring: runs `animations`, then lays `host` out within it. Under Reduce Motion both are instant.
void SGRAnimateLayout(UIView *host, void (^animations)(void), void (^completion)(BOOL finished));

// Appearance > Glass and shape (SGRShapeSettings.m). Read once at launch: the radii above are their defaults times
// the card radius set here over 16; the glass functions above take the opacity, tint and hairline set here.
#define SGRKeyShapeRadius @"spotifyglass.redesign.shape.radius"       // a card's radius, 0-32 pt, 16
#define SGRKeyGlassBlur @"spotifyglass.redesign.glass.blur"           // 0-100, 0: a blur behind each surface
#define SGRKeyGlassOpacity @"spotifyglass.redesign.glass.opacity"     // 0-40 (%), 5
#define SGRKeyGlassTint @"spotifyglass.redesign.glass.tint"           // SGRGlassTint, white
#define SGRKeyGlassHairline @"spotifyglass.redesign.glass.hairline"   // 0-30 (%), 7
typedef NS_ENUM(NSInteger, SGRGlassTint) { SGRGlassTintWhite, SGRGlassTintAccent, SGRGlassTintBlack };
CGFloat SGRGlassBlurAmount(void);   // 0-1 as of launch
NSArray *SGRGlassShapeRows(void);   // the rows of Appearance > Glass and shape (SGModRow)
