// The Terminal theme's playlist, album and artist pages, to the concept of 2026-12-11 (docs/concepts/terminal/rebuild.html):
// the bar at the top, the tracks as a table in a pane, and the pills over them as "--new age". Main thread only.
#import <UIKit/UIKit.h>
#import "SGRTerm.h"

// Whether these pages are drawn: Terminal, or Amp '97 as its playlist editor (SGRTermPage.m).
BOOL SGRPageDrawn(void);
// What a song row of Spotify's (an album's, a playlist's) shows: its words, its track number, whether it plays, its cover.
void SGRTermRowParts(UIView *row, NSString **title, NSString **artist, NSString **rank, BOOL *on, UIView **cover);

// The bar over a page: its title between iOS's back key and the page's ⋯, or a key that opens `find` where there is no ⋯.
void SGRTermPageTop(UIView *page, NSString *title, UIView *more, UIView *find);

// The header of an album or artist made as much shorter as its window leaves free: the heights `parts` are held at (header
// trace of 2026-12-11) are told `spare` less. YES once it has been, when its height now is the one to lay out to.
BOOL SGRTermShrink(UIView *header, NSArray<UIView *> *parts, CGFloat spare);

// A song's row (id=Encore.ListRow) drawn over in its cell. The first of the list carries the pane's top, unless the cell
// before it does (`add`, which adds songs); the last its foot.
static const CGFloat SGRTermTrackHeight = 54;
CGFloat SGRTermTableTop(void);
void SGRTermTrack(UICollectionViewCell *cell, UIView *row, UICollectionView *list);
CGFloat SGRTermTrackHeightAt(UICollectionView *list, NSIndexPath *path);
void SGRTermAddCell(UICollectionViewCell *cell, UICollectionView *list);
void SGRTermPillsCell(UICollectionViewCell *cell);   // the cell kept for Spotify's pinned pills

// For a list drawn over as a pane, cell by cell: the pane's two sides between two heights, and its foot at the bottom of
// `size`, both in the current context; the first words shown in a view of Spotify's; a view of ours over the whole of one.
void SGRTermSides(CGSize size, CGFloat from, CGFloat to);
void SGRTermFoot(CGSize size);
NSString *SGRTermTextIn(UIView *view);
void SGRTermOver(UIView *view, UIView *host);

// A pill as "--name".
void SGRTermPill(UIView *pill);
