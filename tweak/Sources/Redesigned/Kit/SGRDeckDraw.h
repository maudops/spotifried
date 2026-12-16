// Amp '97's windows drawn rather than built of views, for screens drawn over Spotify's own (Search/SearchDeck.m,
// Library/LibraryDeck.m, to docs/concepts/amp/search-library.html, approved 2026-12-11): a raised steel window, a sunken
// LCD, a key with its light, a title bar between gold grooves, pixel words. Colours are the stylesheet's (Kit/SGRDeck.h),
// the bevel the style engine's: white and black over the part's own colour, 2 pt. All in the current context.
// Main thread only.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, SGRDeckTone) {
    SGRDeckChassis, SGRDeckPanel, SGRDeckButton, SGRDeckScreen,   // the parts' fills
    SGRDeckLime, SGRDeckAmber, SGRDeckFaint,                       // words on an LCD
    SGRDeckWhite, SGRDeckGrey, SGRDeckBlue, SGRDeckGold,           // words on steel, the chosen row, the grooves
};

UIColor *SGRDeckColor(SGRDeckTone tone);
void SGRDeckFill(CGRect rect, SGRDeckTone tone);
void SGRDeckBevel(CGRect rect, BOOL sunken);
void SGRDeckWindow(CGRect rect);                    // steel, raised
void SGRDeckLCD(CGRect rect);                       // black, sunken
void SGRDeckKeyFace(CGRect rect, BOOL down);        // a key, raised or pressed in
void SGRDeckLight(CGPoint corner, BOOL lit);        // 6 pt square
// One line in the middle of `rect`'s height in the pixel font and the theme's case, cut with "…"; `kern` spaces the
// letters. Returns the width it took.
CGFloat SGRDeckWrite(NSString *text, CGRect rect, CGFloat size, CGFloat kern, SGRDeckTone tone, NSTextAlignment way);
CGFloat SGRDeckWidth(NSString *text, CGFloat size, CGFloat kern);
// Words that wrap at `rect`'s width, from its top: their height, and the drawing.
CGFloat SGRDeckWrapHeight(NSString *text, CGFloat width, CGFloat size, CGFloat kern);
void SGRDeckWrapWrite(NSString *text, CGRect rect, CGFloat size, CGFloat kern, SGRDeckTone tone);
// A window's title bar: the name in white, gold grooves either side, in the middle of `rect`.
void SGRDeckCaption(CGRect rect, NSString *name);
// One of Kit/SGRDeck.h's glyph paths, in the middle of `rect`.
void SGRDeckDrawGlyph(NSString *path, CGRect rect, CGFloat side, CGFloat stroke, SGRDeckTone tone);

// Drawn again: at once, or fading from what was there (0.2 s) for a light going out or a key let go.
void SGRDeckRedraw(UIView *view, BOOL fade);

// Square corners for a sheet of Spotify's in a theme that draws it as a window: the presentation's own radius, and every
// view's and layer's corner and rounded mask from `from` up to the sheet's container. Trace `sheet` logs what was rounded.
void SGRSquareSheet(UIViewController *controller, UIView *from);
// A view SGRSquareSheet squared keeps no corners: the system sets a sheet's corner configuration (38, on its
// UIDropShadowView and the view under it) again after the walk (the Queue on the Mac, 2026-12-15). SGRSquareHold.x.
void SGRHoldSquare(UIView *view);

#pragma mark - views

@class SGRTermArt;
// A key at the plate's end: the profile's picture or a glyph.
@interface SGRDeckPlateKey : UIControl
@property (nonatomic, copy) NSString *glyph;
@property (nonatomic, readonly) SGRTermArt *art;
@property (nonatomic, copy) void (^onTap)(void);
@end

// The bar at the top of a screen, as Home's: a key, the title in amber between gold grooves on a sunken plate, a key; 44
// high over the screen's width.
@interface SGRDeckPlate : UIView
@property (nonatomic, readonly) SGRDeckPlateKey *left, *right;
@property (nonatomic, copy) NSString *title;
@end

UIView *SGRDeckPlateMake(NSString *title, NSString *rightGlyph, NSString *rightLabel, void (^left)(void), void (^right)(void));
void SGRDeckPlateFace(UIView *plate, UIView *face);   // the profile's picture on the left key; nil hides the key
