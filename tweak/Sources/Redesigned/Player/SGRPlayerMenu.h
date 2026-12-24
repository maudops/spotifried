// The player's ⋯ menu (docs/concepts/player-menu, approved 2026-12-19): three tiles, a line of quick buttons, then rows one
// line high with their value at the right. A row that opens slides its page in over the menu, with the way back on top.
// Four drawings: the glass card, Pod's white sheet, Terminal's pane and Amp '97's window. PlayerMenu.x fills it.
#import <UIKit/UIKit.h>

@class SGRPlayerMenuSection;

@interface SGRPlayerMenuItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
// A template drawn in the row's colour: an SF Symbol at its own size, anything else fitted to the glyph box.
@property (nonatomic, strong) UIImage *image;
@property (nonatomic) BOOL destructive;
@property (nonatomic) BOOL disabled;
// What a tap does, for a plain row.
@property (nonatomic, copy) void (^action)(void);
// What its page holds, all optional, in this order: a view of the caller's, rows, sections. An item with any of them opens.
@property (nonatomic, copy) UIView *(^makeExpansion)(void);
@property (nonatomic, copy) NSArray<SGRPlayerMenuItem *> *children;
@property (nonatomic, copy) NSArray<SGRPlayerMenuSection *> *sections;
// Opens that item's page instead of one of its own.
@property (nonatomic, strong) SGRPlayerMenuItem *target;
// One of several on its page: ticked while `on`, and a tap ticks it in place of the others.
@property (nonatomic) BOOL choice;
// A quick button: lit while `on`, with words on its face in place of the glyph, and a small mark in its corner.
@property (nonatomic) BOOL on;
@property (nonatomic, copy) NSString *face, *badge;
@property (nonatomic) CGFloat expansionHeight;
@property (nonatomic, copy) NSString *key;
+ (instancetype)itemWithTitle:(NSString *)title image:(UIImage *)image action:(void (^)(void))action;
@end

@interface SGRPlayerMenuSection : NSObject
@property (nonatomic, copy) NSArray<SGRPlayerMenuItem *> *items;
// Up to three across, each a glyph over its words, as the Music app's Download, Favorite and Share.
@property (nonatomic) BOOL tiles;
// Quick buttons, side by side.
@property (nonatomic) BOOL toggles;
+ (instancetype)sectionWithItems:(NSArray<SGRPlayerMenuItem *> *)items tiles:(BOOL)tiles;
@end

// The width the card is laid out at.
extern const CGFloat SGRPlayerMenuWidth;

@interface SGRPlayerMenuCard : UIView
// Content taller than this scrolls. 0 is no limit.
@property (nonatomic) CGFloat maxHeight;
@property (nonatomic, copy) void (^sizeChanged)(SGRPlayerMenuCard *card);
// VoiceOver's escape gesture.
@property (nonatomic, copy) void (^onEscape)(void);

// Terminal's: the song over the rows, which are lines with a letter each, in a pane as wide as the screen's.
- (void)showSong:(NSString *)title artist:(NSString *)artist album:(NSString *)album cover:(UIImage *)cover;
- (void)showSections:(NSArray<SGRPlayerMenuSection *> *)sections;
// A spinner in place of the rows, while the caller waits for them.
- (void)showLoading;
// Changes the item by that key wherever it is in the menu, and what is on screen of it.
- (void)update:(NSString *)key with:(void (^)(SGRPlayerMenuItem *item))change;
// A row's value, in place; nil takes it away.
- (void)setSubtitle:(NSString *)subtitle forKey:(NSString *)key;
// A page's view grew or shrank: its expansionHeight, in place, the card following when it is shown.
- (void)setExpansionHeight:(CGFloat)height forKey:(NSString *)key;
// The content's height at SGRPlayerMenuWidth, uncapped.
- (CGFloat)preferredHeight;

- (void)growFrom:(CGPoint)anchor;
- (void)shrinkAway:(void (^)(void))completion;
@end
