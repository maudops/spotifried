// The parts every screen of the Terminal theme is built from, to the concept approved on 2026-12-11
// (docs/concepts/terminal/rebuild.html, 390x844): panes with their title in the border, keys, a top bar, block digits and
// dotted covers, in one of three looks (the theme's page: Look). Each part draws its own text and lines: the style engine
// restyles every UILabel in the app, and the look's strippers take the theme's black out of a view's background.
// Main thread only, but for SGRTermTheme and SGRTermLookNow.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, SGRTermLook) { SGRTermTmux, SGRTermCommander, SGRTermRiced };
typedef NS_ENUM(NSInteger, SGRTermInk) { SGRTermPaper, SGRTermRaised, SGRTermBright, SGRTermDim, SGRTermFaint, SGRTermHot, SGRTermOnTop, SGRTermKeyInk };

BOOL SGRTermTheme(void);              // the theme Spotify was launched with, in the redesign
SGRTermLook SGRTermLookNow(void);
UIColor *SGRTermColor(SGRTermInk ink);
UIColor *SGRTermMeter(CGFloat share);   // a level meter's colour at that height, 0 to 1
UIFont *SGRTermFont(CGFloat size, BOOL bold);
CGFloat SGRTermEdge(void);            // how far a pane's content stands from its frame: 1, or 3 under a double line
CGFloat SGRTermRadius(void);
NSString *SGRTermFolder(NSString *name);   // "name/", and "~/name" for a title, while the owner has them on
NSString *SGRTermPath(NSString *name);

#pragma mark - drawing, in the current context

CGFloat SGRTermWidth(NSString *text, CGFloat size, BOOL bold);
// One line in the middle of `rect`'s height, cut with "…". Returns the width it took.
CGFloat SGRTermWrite(NSString *text, CGRect rect, CGFloat size, BOOL bold, SGRTermInk ink, NSTextAlignment way);
void SGRTermFill(CGRect rect, SGRTermInk ink);
// The box, `rect` its outer edge; its title sits on the top line, 8 pt over it, and needs the room. `mark` stands before
// the title in the hot ink ("1", "♪"), `hint` at the right; any of them nil.
void SGRTermPane(CGRect rect, NSString *mark, NSString *title, NSString *hint);
void SGRTermBox(CGRect rect);
void SGRTermDots(CGFloat x, CGFloat y, CGFloat width);   // a dotted line
// A glyph of the concept's, on a 16x16 grid, in the middle of `rect`.
void SGRTermGlyph(NSString *path, CGRect rect, CGFloat side, SGRTermInk ink);
void SGRTermDigits(NSString *time, CGPoint at, CGFloat cell);   // "0:45" in blocks, 5 cells high
// The largest picture shown in a view of Spotify's.
UIImage *SGRTermPicture(UIView *view);

extern NSString *const SGRTermPlay, *const SGRTermPause, *const SGRTermPrevious, *const SGRTermNext, *const SGRTermShuffle,
    *const SGRTermRepeat, *const SGRTermDown, *const SGRTermBack, *const SGRTermPlus, *const SGRTermFind, *const SGRTermGet,
    *const SGRTermMore, *const SGRTermSettings, *const SGRTermCheck;

#pragma mark - views

// Clear, drawn again when its size changes, and let through by every touch. `draw` is what it shows, in its bounds.
@interface SGRTermCanvas : UIView
@property (nonatomic, copy) void (^draw)(CGSize size);
@end

// A cover in dots. Its picture is drawn off the main thread; one of Spotify's views' is looked for again for a while, since
// Spotify loads it after it has laid the view out.
@interface SGRTermArt : SGRTermCanvas
@property (nonatomic, strong) UIImage *picture;
- (void)showPictureOf:(UIView *)source;
@end

@interface SGRTermKey : UIControl
@property (nonatomic, copy) NSString *glyph;      // one of the paths above
@property (nonatomic) CGFloat glyphSide;          // 16
@property (nonatomic, copy) NSString *letter, *name;   // "l" in the hot ink, then "lyrics"
- (void)showPictureOf:(UIView *)source;           // the profile's, in dots, instead of the glyph
@property (nonatomic) BOOL filled;
@property (nonatomic) NSInteger light;            // -1 none, 0 off, 1 on
@property (nonatomic, copy) void (^onTap)(void);
@end

// The bar at the top of a screen: a key, the title in its box, a key. 36 pt high over the screen's width.
@interface SGRTermTop : UIView
@property (nonatomic, readonly) SGRTermKey *left, *right;
- (void)setTitle:(NSString *)title before:(NSString *)before cursor:(BOOL)cursor;
@end

// The hot block that blinks after a title or a prompt, while the owner has it on.
UIView *SGRTermCursor(void);
