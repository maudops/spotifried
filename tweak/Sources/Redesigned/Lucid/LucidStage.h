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

SGRLucidStage *SGRLucidStageNow(void);
// Spotify's own animation of its player coming or going (PlayerMorph.x asks): YES when this theme takes it, the player
// then kept out of sight behind the card, which goes the same way.
BOOL SGRLucidTakesTransition(id transition, id<UIViewControllerContextTransitioning> context);
