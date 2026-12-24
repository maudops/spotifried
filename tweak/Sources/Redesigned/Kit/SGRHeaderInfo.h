#import <UIKit/UIKit.h>
#import "Shared/Player/PlayerState.h"

extern const CGFloat SGRHeaderInfoBottom;     // 14, under the content
extern const CGFloat SGRHeaderInfoTitleRise;  // 56, of the content over the picture

// The window's title bar: a name between two sets of grooves (HeaderBar). The song menu wears one too (ContextMenu/
// MenuWindow.x), under an identifier and a name of its own.
@interface SGRDeckBar : UIView
@property (nonatomic, copy) NSString *name;
@end

@interface SGRHeaderInfo : UIView <SGPlayerStateObserver>
// YES when anything shown changed. nil or empty hides that line.
- (BOOL)showTitle:(NSString *)title creator:(NSString *)creator length:(NSString *)length about:(NSString *)about;
// A title image such as an artist's logo; nil restores the spoken title.
- (void)showTitleImage:(UIImage *)image;
// A card under the row (the artist page's upcoming concerts), or nil to take it away. It sizes itself with
// sizeThatFits:. The page's picture is laid out without it, so it rises over the picture rather than shortening it.
- (void)showCard:(UIView *)card;
// A theme's PageCover { -sg-artwork: square } turns the block into a player's window (Amp '97): a title bar, the cover in
// a frame, the text on an LCD with the analyser, the buttons as a row of keys. The hero's own picture moves into it, so
// it keeps following the cover, and the hero goes. `room` is from the top of the page to the block's bottom at rest.
// Nothing happens without such a theme.
- (void)deckCover:(UIImageView *)cover over:(UIView *)hero room:(CGFloat)room;
// Room left over above the window, below the page's buttons; negative when the cover had to shrink, 0 with no window.
- (CGFloat)deckSpare;
- (void)showCreatorLink:(UIView *)control;
// Lucid's playlist in words: the cover small at the left, the name beside it. nil for the name over the large one.
- (void)showBeside:(UIImage *)cover;
@property (nonatomic) BOOL heart;   // Liked Songs, which has no cover: Terminal draws one, Lucid keeps its name smaller
@property (nonatomic, copy) NSString *kind;   // "playlist", "album", "artist", after the creator in Terminal's
@property (nonatomic, copy) BOOL (^trailingState)(BOOL *on);
@property (nonatomic, copy) NSString *trailingOffSymbol;
@property (nonatomic, copy) NSString *trailingOnSymbol;
- (void)trailingStateChanged;
- (void)showShuffle:(UIView *)shuffle play:(UIView *)play trailing:(UIView *)trailing
   trailingFallback:(UIImage *)trailingFallback playColor:(UIColor *)playColor;
// Album and playlist action row: shuffle, download and add share a scrollable group beside Play.
- (void)showAlbumShuffle:(UIView *)shuffle play:(UIView *)play download:(UIView *)download
                    add:(UIView *)add playColor:(UIColor *)playColor;
// The height the content wants at `width`, from the top of the title to the bottom of the description.
- (CGFloat)contentHeightForWidth:(CGFloat)width;
@end
