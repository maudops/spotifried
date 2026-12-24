// The moving artwork (the track's Canvas, Apple Music's animated cover or a local file's own video) in a theme's
// own player, the ones that draw their player themselves and so have no Animated background: Pod, Amp '97 and
// Terminal. It plays in their cover box while the player's background (the ⋯ menu's Background Style) is Animated,
// and shows nothing otherwise, so the cover drawn under it stays.
#import <UIKit/UIKit.h>

@interface SGRCoverMotionView : UIView
// Lays the clip's layer out once it plays, for a theme's own look of it (Terminal's green). Optional.
@property (nonatomic, copy) void (^dress)(CALayer *clip);
// A layer of the theme's own to play in instead of this view (Lucid's cover, which turns and moves as a layer): the view
// stays on the theme's view for a window and shows nothing itself. -fitHost lays the clip over the host's bounds.
@property (nonatomic, weak) CALayer *host;
- (void)fitHost;
// Shows nothing while set, its decoder let go: a theme's cover box that shows another song now.
@property (nonatomic) BOOL idle;
// Whether a clip is showing now.
@property (nonatomic, readonly) BOOL showing;
@end
