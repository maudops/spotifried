// Lucid's Home, Search and Your Library as the player is (docs/concepts/lucid/tabs.html): each in the light of a cover, from
// edge to edge (the owner's, 2026-12-20: no frame round it); another tab slides in from its side.
#import <UIKit/UIKit.h>

static const CGFloat SGRLucidPageIn = 24;                   // its content's, from the screen's sides

void SGRLucidPageLight(UIView *inside, UIImage *picture);   // the page round `inside` takes the picture's light
NSString *SGRLucidAddress(UIView *tile);                    // what a tile of Spotify's opens: spotify:playlist:…; nil when not found
void SGRLucidPlay(NSString *address);                       // plays it, or pauses what plays from it
BOOL SGRLucidPlays(NSString *address);

