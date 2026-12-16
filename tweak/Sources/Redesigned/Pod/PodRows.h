// The rows of Pod's lists, to the concept's row() (docs/concepts/ipod/index.html): a cover, the words in bold, a second
// line dimmed, a count at the right and the arrow; the highlight bar's blue under the chosen one. Main thread only.
#import <UIKit/UIKit.h>

@interface SGRPodRow : UIControl
@property (nonatomic, strong) UIImage *art;
@property (nonatomic) BOOL hasArt;            // the cover's place is kept, a grey square until one loads
@property (nonatomic) BOOL likedArt;          // Liked Songs' heart on its blue-violet, which Spotify draws, not a picture
@property (nonatomic, copy) NSString *title, *detail, *right;
@property (nonatomic, copy) NSString *number;   // an album's track number, grey before the title (ipod/pages.html, S.album)
@property (nonatomic) BOOL chevron, playing;  // playing: the speaker at the right
@property (nonatomic) BOOL tick;              // the chosen one of a list of choices: a check at the right
@property (nonatomic, copy) void (^onTap)(void);
// Draws the row in the current context, over the whole of `bounds`.
- (void)drawIn:(CGRect)bounds highlighted:(BOOL)highlighted;
// Sets the words and pictures, redrawing only when something changed.
- (void)showTitle:(NSString *)title detail:(NSString *)detail art:(UIImage *)art;
@end

// A row of Pod's in `row` (the row itself, or one laid over a cell of Spotify's), drawn highlighted into the current
// context over `bounds`; NO when there is none, for the cursor to draw Spotify's own row in white instead.
BOOL SGRPodDrawRowHighlighted(UIView *row, CGRect bounds);
// What the highlight bar covers for `row`: Pod's row laid over it, which may reach past the cell (Home's shortcuts), or the row.
UIView *SGRPodSkinOf(UIView *row);
// The rows of Pod's a finger or the wheel can choose (category rows, the band's keys) under `root`, shown.
NSArray<UIView *> *SGRPodTapRowsIn(UIView *root);
// The concept's section heading: a pale band, its words in small grey capitals.
void SGRPodDrawHeading(CGRect box, NSString *words);
// The picture a view of Spotify's shows: the image of the biggest UIImageView in it at least `least` wide.
UIImage *SGRPodPictureIn(UIView *root, CGFloat least);
// A cover in `box`: the picture filling it, Liked Songs' tile, or grey while none has loaded.
void SGRPodDrawCover(CGRect box, UIImage *art, BOOL liked);
