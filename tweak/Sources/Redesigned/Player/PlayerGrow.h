// Apple Music's open and close of the player on a tap: the now playing bar grows into the player on a spring of the
// mod's own, and the player goes back into it (PlayerGrow.m). Driven from PlayerMorph.x's hook of CompactOverlayTransition.
#import <UIKit/UIKit.h>

@interface SGRPlayerGrow : NSObject
// Before Spotify's animateTransition:. nil when it is not this transition's to draw: another theme, Reduce Motion, no card.
+ (instancetype)beginWithTransition:(id)transition context:(id<UIViewControllerContextTransitioning>)context;
// After it: Spotify's views are in the container, with its own animations on them.
- (void)joined;
@end
