// The swipe down that closes the player: the player in the finger's hand, and on a spring into the bar (PlayerPull.x).
#import <UIKit/UIKit.h>

@interface SGRPlayerPull : NSObject
// After Spotify's startInteractiveTransition:. nil when it is not for this to draw: Reduce Motion, no card, a wide screen.
+ (instancetype)beginWithTransition:(id)transition context:(id<UIViewControllerContextTransitioning>)context;
@end
