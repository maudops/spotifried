// Walking and reading Spotify's view trees.
#import <UIKit/UIKit.h>

void SGForEachView(UIView *view, void (^fn)(UIView *));
CGRect SGFrameIn(UIView *view, UIView *target);
// Whether `view` sits under `root`, stopping at a visual effect view on the way up.
BOOL SGIsInside(UIView *view, UIView *root);
UIStackView *SGRowIn(UIView *host);
// Whether any view under `root` has `marker` in its class name.
BOOL SGHasClass(UIView *root, NSString *marker);

// Artwork, glyphs, text and thin lines (progress bar) keep their colour, everything else goes clear.
BOOL SGKeepsColor(UIView *view);
void SGStripBackgrounds(UIView *view);
BOOL SGIsVisibleColor(CGColorRef color);
BOOL SGIsLightColor(CGColorRef color);
BOOL SGIsBaseSurface(CGColorRef color);
// A page background of another colour that counts as the base surface too: the redesign's theme background, which
// stands in for Spotify's black (Redesigned/Kit/SGRTheme.m sets it at launch). Components 0-1, sRGB.
void SGSetThemeBaseSurface(CGFloat r, CGFloat g, CGFloat b);
// A painted, card-sized view: the now playing bar's card, for one.
BOOL SGLooksLikeCard(UIView *view, CGColorRef color);
// A class by name for hooks that run per view or per layout. NSClassFromString on a Swift name that is not loaded
// (yet, or in this Spotify build) runs the Swift demangler each call: a third of launch's main thread in the
// Simulator profile (2026-11-30). A class found is kept; a miss is asked again at most once a second. Any thread.
Class SGClassNamed(NSString *name);
