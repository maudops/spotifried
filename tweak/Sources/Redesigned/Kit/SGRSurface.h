// The ambient look's flat translucent glass for content, laid on Spotify's own views or the mod's: rows, cards, pills,
// tiles. Floating controls (the tab bar, the now playing bar, the player's buttons) take the system's Liquid Glass
// instead (SGRGlass.h). Every function only sets what differs, so it is safe on every layout pass; a layer that is
// not a view's own animates what changes unless the caller wraps it in a CATransaction without actions.
#import <UIKit/UIKit.h>

// A surface: SGRGlassFill, a 1pt SGRGlassBorder edge, continuous corners of `radius`.
void SGRStyleSurface(CALayer *layer, CGFloat radius);
// A filter pill's plate, SGRRadiusPill: SGRMint and no edge when selected, else a surface.
void SGRStylePill(CALayer *plate, BOOL selected);
// One row of a grouped section: SGRGlassFill with SGRRadiusCard corners only at the section's ends, and an
// SGRGlassSeparator line along its bottom from `inset` to the trailing edge on every row but the last.
void SGRStyleGroupedRow(CALayer *layer, BOOL first, BOOL last, CGFloat inset);
// A square of `side` on a surface holding an SF Symbol in SGRPrimary, a settings row's icon.
UIView *SGRIconTile(NSString *symbol, CGFloat side);
