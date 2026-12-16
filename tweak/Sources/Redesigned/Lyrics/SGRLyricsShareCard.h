// The redesign's lyrics share card (the Classic look has Native/Player/LyricsCard.x): the lines chosen in the player's
// lyrics, on a pane of glass over the song's cover blurred, the cover, title and artist at the top of the pane.
// 1080 by 1350 (4:5, what stories and posts both take). Drawn on the main thread or off it.
#import <UIKit/UIKit.h>

UIImage *SGRLyricsShareCardImage(NSArray<NSString *> *lines, UIImage *cover, NSString *title, NSString *artist);
// Draws the card for `lines` of the playing song and opens the share sheet over `from`.
void SGRShareLyricLines(NSArray<NSString *> *lines, NSString *trackID, UIView *from);
