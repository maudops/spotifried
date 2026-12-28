// Lucid's opening (Opening/Opening.x plays it), to docs/concepts/lucid/opening.html: the open player before its controls. The
// last song's cover is there to the edges and not clear yet; each page made ready behind it (LucidStage.x) clears it a step
// and the line under the name runs with them; then it closes into the bar as the player does. The theme's page has two ways
// of being unclear ("lucid.opening"): Into focus, soft and then sharp, and Ribbed glass, which goes flat from the left.
#import "SGRLucid.h"

void SGRLucidKeepLight(SGRLucidArt *art, NSString *uri);   // the playing song's pictures, for the next launch

@interface SGRLucidOpeningView : UIView
- (CFTimeInterval)play;                      // how long it stands at least
- (CFTimeInterval)clear:(NSUInteger)ready;   // so many of the four pages are there; how long until it shows that
- (CFTimeInterval)leave;                     // into the bar, and how long until that can be uncovered
@end
