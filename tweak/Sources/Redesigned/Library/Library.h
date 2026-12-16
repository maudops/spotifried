#import <UIKit/UIKit.h>

// The list of every library page (trees/clean/library/03.txt:25).
extern NSString *const SGRLibraryListIdentifier;

void SGRLibraryClearScrim(UIView *header);

// Apple Music's Library (LibraryApple.x): the lists over the covers, and how far the title comes down into the room
// of the filter chips that went.
void SGRAppleLibrary(UICollectionView *list);

// Terminal's (LibraryTerm.m): the bar, "/ find" and the chips over Spotify's header, and the list as a tree.
void SGRTermLibraryHeader(UIView *header);
void SGRTermLibraryList(UICollectionView *list);
void SGRTermLibraryCell(UICollectionViewCell *cell);
// "5 playlists, 0 artists, 0 podcasts" from what each row was found to hold (index path to "playlist", "artist"..., "" for
// the add rows), the counting Terminal's foot and Amp's display share.
NSString *SGRLibraryCount(UICollectionView *list, NSDictionary<NSIndexPath *, NSString *> *kinds);
// Pod's (LibraryPod.m): the header gone, the kinds as menu rows over RECENTS, each item a row.
void SGRPodLibraryHeader(UIView *header);
void SGRPodLibraryList(UICollectionView *list);
void SGRPodLibraryCell(UICollectionViewCell *cell);
// Amp '97's (LibraryDeck.m), the same parts
void SGRDeckLibraryHeader(UIView *header);
void SGRDeckLibraryList(UICollectionView *list);
void SGRDeckLibraryCell(UICollectionViewCell *cell);
void SGRDeckLibraryPressed(UICollectionViewCell *cell, BOOL pressed);
