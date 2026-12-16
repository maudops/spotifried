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
// SGRRegridRows; 0 puts them back.
void SGRRegridRowTiles(UICollectionView *list, NSInteger count, NSInteger columns, CGFloat height, CGFloat gap, CGFloat inset, CGFloat after);
// Where the last row ends, and which it is; 0 until the list has been laid out.
CGFloat SGRRegridEnd(UICollectionView *list, NSIndexPath **last);
NSIndexPath *SGRRegridSkipped(UICollectionView *list);
BOOL SGRRegridded(UICollectionView *list, CGFloat *height, CGFloat *spotifyHeight);
