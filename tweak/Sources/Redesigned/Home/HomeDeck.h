// What Home's windows share between their two looks: Amp '97's (HomeDeck.x) and Terminal's (HomeTerm.m). HomeDeck.x finds
// the sections, places a pane behind each and says what plays; a look draws the pane and the shortcuts' rows.
// Main thread only.
#import <UIKit/UIKit.h>
#import "Redesigned/Kit/SGRTerm.h"
#import "Home.h"

// Behind a section's cells.
@interface SGRHomePane : UIView
- (instancetype)initWithKind:(SGRHomeDeckKind)kind;
@property (nonatomic, readonly) SGRHomeDeckKind kind;
@property (nonatomic, copy) NSString *title;   // the shelf's heading
@property (nonatomic) CGFloat share;           // how far the shelf is scrolled, 0 to 1
- (void)showSong;
// The first pane's, for a look to draw.
- (void)showSong:(NSString *)song artist:(NSString *)artist from:(NSString *)from playing:(BOOL)playing;
@end

// Over a shortcut.
@interface SGRHomeRow : UIView
@property (nonatomic) NSInteger number;
- (void)refresh;
- (void)showName:(NSString *)name on:(BOOL)on moving:(BOOL)moving;   // for a look to draw
@end

@interface SGRHomeTermPane : SGRHomePane
@end
@interface SGRHomeTermRow : SGRHomeRow
@end
static const CGFloat kTermRow = 26.5;          // a row's height
CGFloat SGRHomeTermRowsTop(BOOL display);      // from the first pane's inside to its rows, with the meters over them or not
// A shelf's card: its picture in dots and two lines of words.
void SGRHomeTermCard(UIView *card, UIImage *picture, NSString *title, NSString *subtitle);
