#import <UIKit/UIKit.h>

// The page's list (trees/clean/playlist/02.txt:23).
extern NSString *const SGRPlaylistListIdentifier;
// PlaylistMenu.x. The row of curation pills over the first track (own-playlist/01.txt:33).
extern NSString *const SGRPlaylistCurationIdentifier;
void SGRPlaylistTakeCuration(UIView *cell);
// The pill that opens the playlist as videos, hidden and its place closed (Hide clutter).
void SGRPlaylistDropVideoPill(UIView *row);
void SGRPlaylistTakeSort(UIView *page, UIView *button);
// PlaylistRows.x. Lets the pinned row of curation pills scroll away with the list.
void SGRPlaylistScrollCuration(UIView *page, UICollectionView *list);

UIViewController *SGRPlaylistHeaderOf(UIView *view);
UIView *SGRPlaylistPageOf(UIView *view);

UIColor *SGRPlaylistFieldColor(UIView *view);
// The cover of the page `view` is on, for its field to take its colour from. The same image again is a no-op.
void SGRPlaylistSetArtwork(UIView *view, UIImage *image);

UIView *SGRPlaylistShowTapped(UIView *curtain, UIImage *cover);   // the tapped cover where the page's will be, while it loads
