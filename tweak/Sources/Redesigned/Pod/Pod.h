// Pod: the app as a click-wheel music player of 2004 (themes-next/pod, concept docs/concepts/ipod/index.html).
// Spotify's window is the player's little screen; the face, its title bar, the playing strip and the wheel are a window
// of the mod's over it, with a hole the screen shows through.
#import <UIKit/UIKit.h>

BOOL SGRPodTheme(void);   // the redesign with Pod chosen
BOOL SGRPodBlack(void);   // its Look: Black (a black face, red bar) rather than White
// Its Device: Screen, the player's screen over the whole display, with no face or wheel (docs/concepts/ipod/screen.html):
// a title bar with keys, the playing strip and a strip of tabs, and Now Playing with keys of its own
BOOL SGRPodScreenOnly(void);

// The colours of the screen's lists, shared by the face and the screens drawn for it.
UIColor *SGRPodHighlight(BOOL top);   // the bar on the chosen row, its top and bottom

// Pod.x's drawing, for the screens drawn in its look (PodRows.m, Library/LibraryPod.m, PodPages.x).
UIColor *SGRPodHex(uint32_t rgb, CGFloat alpha);   // built from a CGColor, so light themes' text swap leaves it alone
void SGRPodGradient(CGRect rect, UIColor *top, UIColor *bottom);
UIFont *SGRPodFont(CGFloat size, BOOL bold);       // Helvetica Neue
void SGRPodWrite(NSString *text, CGRect box, UIFont *font, UIColor *colour, NSTextAlignment align);
// How much of `list`'s top a band of Pod's covers (a playlist's), for the cursor to keep its rows out from under it.
CGFloat SGRPodCoveredTop(UIScrollView *list);
// How much of `list`'s foot lies under the hole's foot (behind the wheel), for its last rows to scroll up into the hole.
CGFloat SGRPodHiddenBelow(UIScrollView *list);
// The hole (the part of Spotify's window Pod's screen shows) in `view`'s coordinates.
CGRect SGRPodHoleIn(UIView *view);
CGRect SGRPodHoleOnScreen(void);   // the same in the display's points; empty until Pod has placed it
// The name a band of Pod's under `root` shows (a playlist's), nil when there is none.
NSString *SGRPodPageTitle(UIView *root);
// A card of a shelf Pod draws as a cover flow (PodPages.x): the ring steps through them, the chosen one in the middle.
BOOL SGRPodIsFlowCard(UIView *cell);
// An album's song (Album/AlbumRows.x), to the concept's S.album (ipod/pages.html): its number grey, the title, one line.
void SGRPodAlbumTrack(UIView *cell, UIView *row);
CGFloat SGRPodAlbumTrackHeight(UIView *cell);
// Pod's Now Playing as a picture, in Spotify's window's coordinates (`frame`): what a menu over the player shows behind
// its scrim, since Pod's own player (in its window over Spotify's) steps aside for the sheet. Nil when it is not up.
UIImage *SGRPodPlayerPicture(CGRect *frame);
