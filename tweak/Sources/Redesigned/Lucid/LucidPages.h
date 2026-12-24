// Lucid's pages to the same concept as its card (docs/concepts/lucid/pocket.html): panes of the chosen glass drawn over
// Spotify's own tiles, which keep the touch, the menu and the spoken name. Two small stretched pictures and a cover a
// tile, nothing blurred live, so a page scrolls as it did.
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, SGRLucidHome) { SGRLucidHomeHero, SGRLucidHomeCovers, SGRLucidHomeList };

void SGRLucidShortcuts(UICollectionView *grid);             // Home's, in place of HomeLayout.x's own arranging
void SGRLucidSearch(UICollectionView *list);                // the page's columns
void SGRLucidSearchBar(UIView *bar, UIScrollView *list);    // the field as the page's name, where the title was
void SGRLucidLibrary(UICollectionView *list);               // rows, or covers two or three across
void SGRLucidLibraryKeys(UIView *header, CGFloat right, CGFloat middle);   // the sort key, its far edge at `right`
static const CGFloat SGRLucidShelfWidth = 132, SGRLucidShelfHeight = 180;
// Home's shelves (LucidHome.m): covers in a wall, cards as they were, or strips; those named there shown, the rest behind a
// "View more". Cards stand kGap apart, Spotify's, which the wall and the strips draw over.
typedef NS_ENUM(NSInteger, SGRLucidRowsLook) { SGRLucidRowsWall, SGRLucidRowsCards, SGRLucidRowsStrips };
static const CGFloat SGRLucidShelfGap = 16;
SGRLucidRowsLook SGRLucidRows(void);
SGRLucidRowsLook SGRLucidRowsOf(UIView *view);   // as Home is set, for a shelf of Home's; Cards on any other page with such shelves
CGSize SGRLucidShelfCardSize(UIView *shelf, NSString *heading);
void SGRLucidHomePage(UICollectionView *page);
void SGRLucidHomeShelf(UICollectionView *shelf, NSString *heading);       // its heading is known
void SGRLucidHomeSection(UIView *cell, NSInteger section, BOOL shelf, BOOL dropped);   // it has been measured
NSString *SGRHomeShelfHeading(UIView *cell);   // HomeTopPicks.x: of a section's cell, nil until it is there
UIImage *SGRLucidFootShade(void);
void SGRLucidSearchCard(UIView *box);
void SGRLucidLikedRow(NSInteger row, UIImage *cover);       // a row of Liked Songs: the library's tile for it is made of nine
NSString *SGRLucidLikedName(void);                          // what the app's language calls it, once the library has shown it
typedef NS_ENUM(NSInteger, SGRLucidPlaylistLook) { SGRLucidPlaylistCovers, SGRLucidPlaylistStrips, SGRLucidPlaylistWords };
SGRLucidPlaylistLook SGRLucidPlaylist(void);
void SGRLucidPlaylistRow(UIView *cell, UIView *row);        // a song: Spotify's own row, a strip of its cover, or words
CGFloat SGRLucidTrackHeight(UIView *cell);
void SGRLucidPills(UIView *toolbar);                        // Add, Edit, Sort: words with no box
void SGRLucidFade(UIView *picture, CGFloat height);         // its last `height` run out into the page's light
BOOL SGRIsHeart(UIImage *image);                            // Liked Songs' picture, whatever the language calls it
