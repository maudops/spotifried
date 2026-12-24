// The top of Lucid's Home (docs/concepts/lucid/tabs.html): the chosen shortcut's cover running out into the card's light,
// its name and a play key, and all of them small in a strip under it. A tap on the cover is Spotify's own tile's, which
// lies over it unseen.
#import <UIKit/UIKit.h>

CGFloat SGRLucidHeroHeight(CGFloat width);

@interface SGRLucidHero : UIView
@property (nonatomic, readonly) NSInteger chosen;
@property (nonatomic, copy) void (^chose)(NSInteger item);
- (void)setCount:(NSInteger)count;
- (void)item:(NSInteger)item name:(NSString *)name picture:(UIImage *)picture heart:(BOOL)heart tile:(UIView *)tile;
@end

// A category's band for Search: its cover the width of the screen, cut round the faces in it, the dark its name stands on
// running in from the left. One opaque picture, drawn once and off the main thread.
void SGRLucidBandPicture(UIImage *cover, CGSize size, void (^done)(UIImage *picture));
