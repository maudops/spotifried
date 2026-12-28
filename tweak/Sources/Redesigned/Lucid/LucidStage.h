// The stage the cards stand on (LucidStage.x): a layer of the mod's own over the pages and under whatever Spotify
// presents, with the light, the cards, the queue and the pocket on it. The bar and the player are the one card on it.
#import "SGRLucid.h"

@interface SGRLucidStage : UIView
@property (nonatomic, readonly) BOOL out;      // the player, or on its way there
- (void)refreshTabs;
- (void)showMarks;
- (void)spotifyCame;
- (void)sendOut:(BOOL)out animated:(BOOL)animated;
@end

// What is made ready under the opening (Opening/Opening.x says when it covers the screen and asks how far it is): Library and
// Search visited once and Home shown again, then Spotify's player, so the first look at each is as quick as the next.
typedef NS_ENUM(NSInteger, SGRLucidAhead) { SGRLucidAheadNot, SGRLucidAheadBusy, SGRLucidAheadDone };
extern BOOL SGRLucidCovered;
SGRLucidAhead SGRLucidAheadNow(void);
extern NSUInteger SGRLucidReady;   // of the four: Home, Library, Search, the player

SGRLucidStage *SGRLucidStageNow(void);
// Spotify's own animation of its player coming or going (PlayerMorph.x asks): YES when this theme takes it, the player
// then kept out of sight behind the card, which goes the same way.
BOOL SGRLucidTakesTransition(id transition, id<UIViewControllerContextTransitioning> context);
