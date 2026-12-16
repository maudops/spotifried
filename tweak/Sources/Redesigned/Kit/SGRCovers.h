// Cover art (Appearance > Layout): every cover in the app shown as Spotify draws it, as a vinyl record, or not at all.
//
//     Covers   Spotify's pictures (the card shape still rounds them)
//     Vinyl    each cover a black record with the picture as its centre label; the player's spins (Player.h)
//     None     no pictures: a small cover in a row goes and the words beside it move into its place; a large one
//              (a shelf card, a grid, a header) becomes a plain plate in the theme's colours with the name on it;
//              the player's cover gives way to the same plate
//     Dots     every cover in the theme's one --ink on --paper, its shades made by a pattern of dots, as a screen of few
//              colours shows a picture (Terminal's tmux and Commander looks; "characters" in a stylesheet)
//     Blocks   every cover as large square pixels in its own colours (Terminal's Riced look)
//
// The theme sets the default (`:root { --covers: none | vinyl | covers | characters | blocks }`). Picking a value
// here overrides it for that theme only: a different theme brings its own default back. Read once at launch.
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

#define SGRKeyCovers @"spotifyglass.redesign.covers"            // 0 covers, 1 vinyl, 2 none, 3 dots, 4 blocks
#define SGRKeyCoversTheme @"spotifyglass.redesign.covers.theme" // the theme the choice was made under

typedef NS_ENUM(NSInteger, SGRCoversMode) { SGRCoversShown, SGRCoversVinyl, SGRCoversNone, SGRCoversCharacters, SGRCoversBlocks };

// As of launch.
SGRCoversMode SGRCoversModeNow(void);

// The record drawn over `view` (made round): the picture shows through the label in its middle. Removed with NO.
// Main thread.
void SGRCoversDressVinyl(UIView *view, BOOL on);
// The plate that stands in for a large cover under None: the theme's raised surface, a hairline, the name.
UIColor *SGRCoversPlateColor(void);
UIView *SGRCoversPlateIn(UIView *host, NSString *name);   // made once per host, kept on top, sized to it
void SGRCoversRemovePlate(UIView *host);
// Dots or Blocks: whether covers are drawn over, and the drawing kept on top of `view` (its picture is found
// inside it and drawn again whenever it changes). Removed with NO. Main thread.
BOOL SGRCoversDrawn(void);
void SGRCoversDressArt(UIView *view, BOOL on);
// The same drawing of a picture, for a view of the mod's own `side` points wide; one pixel a dot, so draw it without
// smoothing. Drawn at once and kept.
UIImage *SGRCoversDrawing(UIImage *picture, CGFloat side);

// Appearance > Layout.
SGModRow *SGRCoversRow(void);
