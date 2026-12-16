// The Home redesign: Spotify's Home page kept, with its controllers, lists and cards, decluttered to a
// music app on black and restyled from the Kit.
//
//     HomeSections.x   known video and episode sections collapse; the shortcuts grid, DJ and shelves of
//                      cards stay, and unknown feed sections remain visible. The DJ loses its heading, and
//                      the flags the redesign forces on Home
//     HomeHeader.x     a large title where the filter pills were, the avatar at the trailing edge, no scrim
//     HomeHeadings.x   the shelves' headings in the Music app's size, drawn over Spotify's
//     HomeCards.x      the Encore button every card is: shortcut tiles (HomeTiles.m), continuous corners on the
//                      shelf covers, the DJ card at the card radius without its talking transcript
//     HomeTiles.m      a shortcut tile's picture run across the tile, blurred behind its title
//     HomeTopPicks.x   the first shelf drawn large, and the page gradient's top-pick, custom-colour or song modes
//     HomePerf.x       FLEX builds: the frames of each scroll of Home and the time the hooks above took
//
// Every hook installs only while Redesigned UI is on (SGRedesignedUI).
// Threading: main thread only.
#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

// Whether HomeSections.x has collapsed the section in this cell.
BOOL SGRHomeSectionCollapsed(UIView *cell);

// Styles a shortcut tile (id=Shortcut.Card.Home) and keeps its picture in step with its cover (HomeTiles.m).
void SGRHomeStyleTile(UIView *tile);
NSString *SGRHomeTileName(UIView *tile);   // the tile's title; its spoken label also says "Currently playing"

// FLEX builds only (HomePerf.x): a hook takes the time as it starts and hands it back as it ends; outside
// a FLEX build Begin returns 0 and End does nothing.
typedef NS_ENUM(NSUInteger, SGRHomeProbe) {
    SGRHomeProbeSections,
    SGRHomeProbeHeader,
    SGRHomeProbeHeadings,
    SGRHomeProbeCards,
    SGRHomeProbeTiles,
    SGRHomeProbeCount,
};
CFTimeInterval SGRHomeProbeBegin(void);
void SGRHomeProbeEnd(SGRHomeProbe probe, CFTimeInterval began);

// The "Home page" switch of Appearance: on, the glass Home (mixes first, glass pills, gradient, scrolling header);
// off, the Home as it was. Read once at launch (HomeCards.x).
#define SGRKeyHomeGlass @"spotifyglass.redesign.home.glass"
#define SGRKeyHomeTitle @"spotifyglass.redesign.home.title"
#define SGRKeyHomeTopPicks @"spotifyglass.redesign.home.toppicks"
#define SGRKeyHomeGradientMode @"spotifyglass.redesign.home.gradient.mode"
#define SGRKeyHomeGradientColor @"spotifyglass.redesign.home.gradient.color"
// The page's background: the gradient above, or a cover blurred behind the whole page, and how blurred (0-100).
#define SGRKeyHomeBackground @"spotifyglass.redesign.home.background"
#define SGRKeyHomeBackgroundBlur @"spotifyglass.redesign.home.background.blur"
BOOL SGRHomeGlassStyle(void);
SGModRow *SGRHomeStyleRow(void);
SGModRow *SGRHomeTopPicksRow(void);
SGModRow *SGRHomeTitleRow(void);
NSArray<SGModRow *> *SGRHomeGradientRows(void);
void SGRHomeGradientRefresh(void);
void SGRHomeProfilePhotoPreferenceChanged(void);

// Apple Music's large card over Spotify's (HomeApple.m); `labels`: the card's own, top to bottom.
void SGRAppleHomeCard(UIView *card, UIView *holder, NSArray<UILabel *> *labels, BOOL large);

// Whether the view sits in the shelf HomeTopPicks.x draws large (a card of it, or its cell).
BOOL SGRHomeShelfIsLarge(UIView *view);

// Sideways shelves (HomeView { -sg-sideways-shelves: "Recents" }): the headings a theme lists (lowercased), nil when
// none; whether a view sits in one (HomeTopPicks.x sizes them, HomeSideways.x draws their cards).
NSArray<NSString *> *SGRHomeSidewaysShelves(void);
BOOL SGRHomeShelfIsSideways(UIView *view);

// Home as Amp '97's windows (HomeDeck.x), for a theme with Kit/SGRDeck.h's parts. Dress puts the window behind a section's
// own list (`rows`: the height of its rows, where the caller knows it, else 0), Height is the page cell's height for it,
// 0 until it is dressed, and Tile draws a shortcut as a numbered row.
static const CGFloat SGRHomeDeckCardWidth = 146, SGRHomeDeckCardHeight = 226;
typedef NS_ENUM(NSInteger, SGRHomeDeckKind) { SGRHomeDeckQuick, SGRHomeDeckCards, SGRHomeDeckRows };
void SGRHomeDeckDress(UICollectionView *list, SGRHomeDeckKind kind, CGFloat rows);
CGFloat SGRHomeDeckHeight(UIView *list);
void SGRHomeDeckTile(UIView *tile, NSInteger number);
// The header's window bar, over Spotify's header view; nil page takes it away (HomeHeader.x).
void SGRHomeDeckHeader(UIView *header, UIView *face, NSString *title);
void SGRHomeDeckHeaderScrolled(UIView *header, CGFloat offset);
