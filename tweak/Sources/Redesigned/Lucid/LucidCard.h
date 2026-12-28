// The card of one song (LucidCard.m). The stage says what it shows and where everything on it stands (poseAt:), and
// nothing in it lays itself out meanwhile.
#import "SGRLucid.h"

@class SGRLucidCard;

@protocol SGRLucidCardActions <NSObject>
- (void)cardPlay;
- (void)cardSkip:(BOOL)next;
- (void)cardLike;
- (void)cardMore:(UIView *)from;
- (void)cardWords;
- (void)cardShuffle;
- (void)cardDevices;
- (void)cardQueue;
- (void)cardSeek:(double)share;
@end

// Where a value goes: set as it is, or kept as one frame of an animation (LucidStage.x).
@class SGRGlyphView;
// Another symbol, with a short fade where it is seen. Not the system's animated one: on the cards it stood still and showed
// only at the next change, so the play key looked dead (the owner, 2026-12-19).
void SGRLucidSwap(SGRGlyphView *glyph, NSString *symbol, BOOL seen);

typedef void (^SGRLucidPut)(CALayer *layer, NSString *path, id value);

@interface SGRLucidSeek : UIControl   // its own finger's: the stage leaves a touch on it alone
@end

@interface SGRLucidCard : UIView
@property (nonatomic, weak) id<SGRLucidCardActions> actions;
@property (nonatomic) BOOL moves;   // the playing song's card: its cover plays the song's clip, where it has one
@property (nonatomic, strong, readonly) SPTPlayerTrack *track;
@property (nonatomic, readonly) UIView *moreKey;
// The open player fills the screen (the owner, 2026-12-28): the card is as large as the stage, and this much in from its
// sides and foot in the bar and over the queue. `top` is what the status bar takes of it. Both 0: a card with its own
// corners (the theme page's preview). Set before it is laid out.
@property (nonatomic) CGFloat edge, top;
- (void)show:(SPTPlayerTrack *)track;          // nil for an empty one
- (void)showPaused:(BOOL)paused;
- (void)showShuffle:(BOOL)on liked:(BOOL)liked;
// The song at `seconds` of `length`, going on by itself from there at `speed` (0 stands still).
- (void)showTime:(double)seconds of:(double)length speed:(double)speed;
- (void)tickTime;                              // the two times, while the player is out
@property (nonatomic, readonly) UIView *wordsRoom;   // on its back, for the lyrics
// `k` how many cards behind the playing one (below 0 thrown off), `out` 0 the pocket to 1 the player, `fan` the queue,
// `flip` the back. `size` is the stage's, `low` and `high` its top in the pocket and over the queue.
- (void)poseAt:(CGFloat)k out:(CGFloat)out fan:(CGFloat)fan flip:(CGFloat)flip size:(CGSize)size low:(CGFloat)low high:(CGFloat)high put:(SGRLucidPut)put;
// Which of it takes a touch, once the springs are sent there.
- (void)restOut:(BOOL)out fan:(BOOL)fan flip:(BOOL)flip front:(BOOL)first;
- (void)passes:(BOOL)on;                       // covers are on their way past one another, or stand again
- (void)showBack;                              // before it turns
- (void)dress;                                 // the theme's page chose something else
- (void)forgetArt;                             // its pictures are to be baked again
@property (nonatomic, readonly) SGRLucidArt *art;   // nil until it is here
@property (nonatomic, copy) void (^artCame)(SGRLucidCard *card);
@end
