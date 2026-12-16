#import <UIKit/UIKit.h>

// The page's list (trees/clean/search/01.txt:24).
extern NSString *const SGRSearchListIdentifier;

void SGRSearchCloseGap(UICollectionView *list);

// Apple Music's: the room over the cards for "Browse Categories" (SearchPage.x).
static const CGFloat SGRSearchAppleTop = 46;

// Terminal's (SearchTerm.m): the bar and the prompt over Spotify's toolbar, the categories as a list in a pane, and a
// card pressed or let go.
void SGRTermSearch(UIView *toolbar, UICollectionView *list);
void SGRTermSearchCell(UICollectionViewCell *cell);
void SGRTermSearchSoon(UIView *part);
void SGRTermSearchPressed(UIView *box, BOOL pressed);
// Amp '97's (SearchDeck.m), the same parts
void SGRDeckSearch(UIView *toolbar, UICollectionView *list);
void SGRDeckSearchCell(UICollectionViewCell *cell);
void SGRDeckSearchSoon(UIView *part);
void SGRDeckSearchPressed(UIView *box, BOOL pressed);
