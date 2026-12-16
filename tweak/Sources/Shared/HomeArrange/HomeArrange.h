// Arrange Home: the sections of Home's feed (casita/v1/home) reordered and hidden as the feed arrives, before Spotify
// lays anything out, so a hidden section leaves no gap. Either look. The feed is rewritten in Shared/AdBlock/AdNetwork.x.
//
// A section is named by the kind after the "|" of its id (spotify:section:<id>|made-for-x, |jump-back-in,
// |musicfeed-for-fans-of[1]; device log 2026-11-23), which holds across days while titles ("Soundtrack your Monday
// evening") change. A kind that comes more than once takes "#2", "#3" in feed order. A section the saved order does not
// know stays after the one it followed in Spotify's order.
#import <UIKit/UIKit.h>

#define SGKeyHomeOrder @"spotifyglass.home.order"     // [key], the order chosen
#define SGKeyHomeHidden @"spotifyglass.home.hidden"   // [key], the sections switched off
#define SGKeyHomeSeen @"spotifyglass.home.seen"       // [{key, title}], the last feed's sections, for the page

BOOL SGIsHomeFeed(NSString *path);
// The feed with the sections arranged, or nil when nothing changes. Records the sections it saw either way.
NSData *SGArrangeHome(NSData *body);
UIViewController *SGHomeArrangePage(void);
