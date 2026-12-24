#import <UIKit/UIKit.h>

@interface SGRPlayCapsule : UIControl
// Spotify's play button, the one the capsule reads and fires. Set by -feedFrom:.
@property (nonatomic, weak, readonly) UIView *source;
@property (nonatomic, copy) UIColor *fillColor;
// The glyph's and the word's colour; nil is the accent.
@property (nonatomic, copy) UIColor *contentColor;
- (void)feedFrom:(UIView *)source;
- (CGFloat)sgr_width;
@property (nonatomic) BOOL round;   // Lucid's: a ring with the glyph alone
@property (nonatomic) BOOL bare;    // of a round one: the sign alone, larger
@end

@interface SGRMirrorButton : UIControl
@property (nonatomic, weak, readonly) UIView *source;
// Drawn, in white, when Spotify's button has no image view to copy (a glyph it draws itself).
@property (nonatomic, strong) UIImage *fallbackGlyph;
@property (nonatomic, copy) UIColor *glyphColor;
@property (nonatomic, copy) UIColor *onGlyphColor;
@property (nonatomic, copy) BOOL (^readState)(BOOL *on);
@property (nonatomic, copy) NSString *stateOffSymbol;
@property (nonatomic, copy) NSString *stateOnSymbol;
// Terminal's glyph for it (Kit/SGRTerm.h), where its state does not say one; its key fills the button, or `termKey`.
@property (nonatomic, copy) NSString *termGlyph;
@property (nonatomic) CGRect termKey;
- (void)feedFrom:(UIView *)source;
@property (nonatomic) BOOL plain;   // the glyph with no glass behind it
@end

SGRMirrorButton *SGRPinnedMore(UIView *page, const void *key, UIView *source);
// For a page under iOS's own navigation bar (the artist page): the ⋯ becomes the page's right bar button, so the bar,
// solid once the page scrolls, no longer covers it. NO when the page has no navigation controller above it.
BOOL SGRPinnedMoreInBar(SGRMirrorButton *button, UIView *page);

// A sheet opening within this long of a tap on a pinned ⋯ is that page's context menu.
static const NSTimeInterval SGRPinnedMoreWindow = 3;
UIView *SGRPinnedMoreRecentPage(void);
