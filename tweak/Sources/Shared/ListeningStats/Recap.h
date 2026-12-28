// The recap: a period's plays told as a story of seven pages that turn by themselves. `since` in Unix seconds, 0 for all.
#import <UIKit/UIKit.h>

void SGRecapShow(NSString *period, int64_t since);
// A track's cover by its URI, from Spotify's picture server, kept: at once when it is here already. Never for no URI.
void SGTrackCover(NSString *uri, void (^done)(UIImage *image));
