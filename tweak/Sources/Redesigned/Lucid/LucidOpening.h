// Lucid's opening (Opening/Opening.x plays it): the card comes up in the light of the last song, says the name, and goes
// down into its pocket, where the bar is, with the app behind it.
#import "SGRLucid.h"

void SGRLucidKeepLight(SGRLucidArt *art, NSString *uri);   // the playing song's, for the next launch

@interface SGRLucidOpeningView : UIView
- (CFTimeInterval)play;   // how long it takes
@end
