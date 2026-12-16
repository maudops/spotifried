// Amp '97's and Terminal's sheets: how they are drawn (to the concept of 2026-12-11, docs/concepts/menus), and
// SGRDeckSheet, a sheet of the mod's own that shows them in place of Spotify's (owner, 2026-12-11: "i want it to be
// actually rebuilt"). Spotify's sheet is still made, unseen, for its rows and to run them (Menu/DeckMenus.x).
#import <UIKit/UIKit.h>

@interface SGRMenuLines : NSObject
@property (nonatomic, strong) NSMutableArray<NSValue *> *frames;
@property (nonatomic, strong) NSMutableArray<NSString *> *names, *details;
@property (nonatomic, strong) NSMutableIndexSet *on, *premium, *off;
- (void)add:(CGRect)frame name:(NSString *)name detail:(NSString *)detail on:(BOOL)on premium:(BOOL)premium;
- (NSString *)sig;
- (CGRect)span;
@end

// Amp '97's glyph for a row named `name` (24 a side, the deck's path language).
NSString *SGRMenuGlyph(NSString *name);
// Amp '97: the sheet as a window, its title in the bar, the rows on an LCD; `key` a key named `keyName`.
void SGRMenuDrawAmp(CGSize size, NSString *title, SGRMenuLines *lines, BOOL numbered, CGRect key, NSString *keyName, CGFloat bottom);
// Terminal: the sheet as a pane, a letter a row, the command at its foot in `promptAt`.
void SGRMenuDrawTerm(CGSize size, NSString *title, NSString *hint, SGRMenuLines *lines, BOOL header, NSString *prompt, CGRect promptAt, CGFloat bottom);

// A sheet of the mod's own over the whole window: a dimmed backdrop and the theme's sheet at the foot, rising in. A row
// tapped calls `pick` with its index after the sheet has gone; the backdrop, the key or a swipe down calls `cancel`.
@interface SGRDeckSheet : UIView
@property (nonatomic, copy) NSString *title, *hint, *prompt;
@property (nonatomic) BOOL numbered, header;   // Amp's 01. 02. (sort); Terminal's "# kind" bar (create)
@property (nonatomic, strong) NSArray<NSString *> *names, *details;
@property (nonatomic, strong) NSIndexSet *on, *premium, *off;
@property (nonatomic, copy) void (^pick)(NSUInteger index);
@property (nonatomic, copy) void (^cancel)(void);
// At least this tall: an empty sheet put up while Spotify's rows load is as tall as the last one, so it does not jump.
@property (nonatomic) CGFloat minHeight;
@property (nonatomic, readonly) CGFloat height;
// Rises in; called again while up (its rows came), it is drawn again where it is.
- (void)showIn:(UIWindow *)window;
// Away without calling anything, as when Spotify's sheet went by itself.
- (void)dismiss;
@end
