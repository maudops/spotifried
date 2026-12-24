// The side drawer (the avatar's menu) drawn whole in a theme's manner, over Spotify's, to docs/concepts/drawer/index.html
// (approved 2026-12-13): Apple Music, Terminal, Amp '97 and Lucid. Spotify's rows stay underneath and do the work: a tap
// on a drawn row taps the row of Spotify's it stands for. Main thread only.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, SGRDrawerStyle) { SGRDrawerNone, SGRDrawerApple, SGRDrawerTerm, SGRDrawerAmp, SGRDrawerLucid };

SGRDrawerStyle SGRDrawerStyleNow(void);   // the theme Spotify was launched with; None leaves the drawer as it was
// Lays the drawing over `root` (the drawer's view) and keeps it up to date with Spotify's rows under it.
void SGRDrawerArtApply(UIView *root);

// The same drawing from what the last drawer showed, before there is a drawer (DrawerLead.x); nil when none has been
// seen. `face` is a view with the avatar in it, for the first one after a launch. Its taps go to `onRow`.
UIView *SGRDrawerArtStandIn(UIView *face, void (^onRow)(NSInteger row));
void SGRDrawerArtGo(UIView *root, NSInteger row);   // a tap kept from the stand-in
