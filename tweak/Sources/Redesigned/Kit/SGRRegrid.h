// A list's grid laid out again in another number of columns: the layout theme's columns and density (SGRLayout.h).
//
// The list keeps Spotify's own layout object; it is given a subclass of its own class at runtime (the way KVO does it)
// whose answers are Spotify's moved: every run of cells narrower than 60% of the list is reflowed into `columns`
// across the run's own width, `gap` apart, each cell's height changed by as much as its width (a picture over text)
// or set to `height` when that is above 0. What comes after a run moves by as much as the run grew or shrank, and the
// content size with it. Cells keep the frames given: their own measuring is not asked to change them.
//
// Main thread only.
#import <UIKit/UIKit.h>

// columns 0 puts the list back as Spotify lays it out.
void SGRRegrid(UICollectionView *list, NSInteger columns, CGFloat gap, CGFloat height);
// Whether the list's layout is being reflowed, and the content height it has now against Spotify's.
// The same with the first cell of each run featured: it fills the first column for featureRows rows (height must be
// above 0), the next cells sit beside it, the rest continue in full rows below.
void SGRRegridFeatured(UICollectionView *list, NSInteger columns, CGFloat gap, CGFloat height, NSInteger featureRows);
// One cell taken out, the rest closing over its place, in a grid or a list of rows; nil puts it back. After SGRRegrid.
// Every cell at one frame, the list `height` tall: the first shows, the others are there unseen.
void SGRRegridStack(UICollectionView *list, CGRect frame, CGFloat height);
// Of SGRRegrid's columns: everything moved in by `side`, rows `rowGap` apart (0: the gap), and the very first cell as a row
// of its own, `lead` tall and `rowGap` over the rest (0: none).
void SGRRegridShape(UICollectionView *list, CGFloat side, CGFloat rowGap, CGFloat lead);
// Of SGRRegrid's columns: no hole at a run's end, its last cell as wide as what is left of its row (`fill`), and the cells
// of every section from `tail` on (0: none) all in the one place, a row `tailHeight` tall under the rest: the first shows, the others are there unseen.
void SGRRegridFill(UICollectionView *list, BOOL fill, NSInteger tail, CGFloat tailHeight);
// Of SGRRegrid's columns: from one edge of the list to the other with nothing between, and the cell at `first` (nil: the list's
// own first) the one the shape's `lead` is for, before the rest. The tail's row keeps Spotify's margins.
void SGRRegridWall(UICollectionView *list, BOOL wall, NSIndexPath *first);
// Of SGRRegridRows: the sections before `from` have no heading over their rows.
void SGRRegridRowHeadings(UICollectionView *list, NSInteger from);
// Whether any cell has been moved: not in a list of full-width rows.
BOOL SGRRegridMoves(UICollectionView *list);
void SGRRegridSkip(UICollectionView *list, NSIndexPath *skip);
// Room above everything, for views of the caller's own in the list's content. A heading that stays at the top as the list
// scrolls still does. After SGRRegrid.
void SGRRegridTop(UICollectionView *list, CGFloat top);
// Every cell as a full-width row instead, one under another from `top`, `height` high or what `heights` says for it, and each
// section's heading `heading` high over its rows (0 leaves headings where Spotify has them). `foot` more is left under the
// last row for a view of the caller's. Cells Spotify has at no height, and full-width ones in a list with headings, stay.
void SGRRegridRows(UICollectionView *list, CGFloat height, CGFloat top, CGFloat heading, CGFloat foot);
void SGRRegridRowHeights(UICollectionView *list, NSDictionary<NSIndexPath *, NSNumber *> *heights);
// The cells of the first `count` sections as keys instead of rows, `columns` across, `inset` in from each side, `gap` apart and
// `height` high, from the rows' top; `after` more is left under them, and their sections' headings are unseen. After
// SGRRegridRows; 0 puts them back. NSIntegerMax: all of them, with the headings SGRRegridRowHeadings leaves.
void SGRRegridRowTiles(UICollectionView *list, NSInteger count, NSInteger columns, CGFloat height, CGFloat gap, CGFloat inset, CGFloat after);
// Where the last row ends, and which it is; 0 until the list has been laid out.
CGFloat SGRRegridEnd(UICollectionView *list, NSIndexPath **last);
NSIndexPath *SGRRegridSkipped(UICollectionView *list);
// Whole sections left out, the rest closed up over them: `judge` says of each 0 for shown, 1 for left out, 2 for not known
// yet, which is laid out unseen, and 3 for shown after all the others. `foot` more is left under the last one, whose end SGRRegridEnd tells. Its cells go on sizing
// themselves. Not with the others; SGRRegridJudge asks again.
// `tall` is a section's height, or less than 0 for the layout's own: the layout forgets what it has measured each time it is
// made anew and takes its guess again, and the page jumped by the difference.
// `measured` is told each height a section's cell asks for, and answers whether that is new.
void SGRRegridLeave(UICollectionView *list, NSInteger (^judge)(NSInteger section), CGFloat (^tall)(NSInteger section), BOOL (^measured)(NSInteger section, CGFloat height), CGFloat foot);
void SGRRegridJudge(UICollectionView *list);
BOOL SGRRegridded(UICollectionView *list, CGFloat *height, CGFloat *spotifyHeight);
