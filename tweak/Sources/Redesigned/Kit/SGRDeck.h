// The parts of the Amp '97 look's windows, for a theme that sets PlayerDeck { background-color }: made in
// Player/PlayerDeck.x, used by the player, Home (Home/HomeDeck.x) and the bars (Navbar/DeckBars.x). A part's look is the
// stylesheet's, by its identifier: SGR.Deck.Window, .LCD, .Frame, .Key, and .Text, .Detail, .Dim, .Name for labels.
// Main thread only.
#import <UIKit/UIKit.h>

// Whether the theme asks for the windows; read once at launch.
BOOL SGRDeckTheme(void);
UIView *SGRDeckPart(UIView *parent, NSString *identifier);
// A label in the window's font and the colour its identifier has.
UILabel *SGRDeckLabel(UIView *parent, NSString *identifier, CGFloat size);
// Sets a label's text in the theme's case.
void SGRDeckSay(UILabel *label, NSString *text);
// SGR.Deck.Text's colour (lime), .Detail's (amber) or .Dim's.
UIColor *SGRDeckInk(NSString *identifier);
// A template image from a path on a 24x24 grid: "Mx y" moves, "Lx y" draws to, "Z" closes, "Ox y r" is a circle. Filled
// (even-odd) when stroke is 0.
UIImage *SGRDeckGlyph(NSString *path, CGFloat side, CGFloat stroke);

extern NSString *const SGRDeckGlyphPlay, *const SGRDeckGlyphPause, *const SGRDeckGlyphDevice;

// Fine dark lines over an LCD's content, if the owner has them on (the theme's "scan" option); from its layout.
void SGRDeckScan(UIView *display);

// The song that plays, with the owner's edits of its name and artist; nil when none.
NSString *SGRDeckSong(NSString **artist);
