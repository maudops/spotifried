// Trash bin (the player's ⋯ menu, and Mod Settings > Player > Trash bin), under either look: songs, albums and
// playlists never to play. A song is skipped as it starts when it, its album, or the playlist or album it is played
// from is in the bin, the way blocked artists are (Shared/ArtistBlock); PlayerState's observer tells of each new song.
//
// Threading: main thread only.
#import <UIKit/UIKit.h>

#define SGKeyTrash @"spotifyglass.trash"   // [{uri, kind, title, subtitle, added}]
extern NSNotificationName const SGTrashDidChangeNotification;

typedef NS_ENUM(NSInteger, SGTrashKind) { SGTrashTrack, SGTrashAlbum, SGTrashPlaylist };

NSArray<NSDictionary *> *SGTrashItems(void);
BOOL SGTrashContains(NSString *uri);
void SGTrashAdd(NSString *uri, SGTrashKind kind, NSString *title, NSString *subtitle);
void SGTrashRemove(NSString *uri);

// What the menu offers for the playing song: keys track, album, playlist (URIs), title, artist, albumTitle; absent
// where there is none.
NSDictionary<NSString *, NSString *> *SGTrashPlayingNow(void);

// Skips to the next song the way the Live Activity does (skipToNextTrackWithOptions:), else skipToNextTrack.
BOOL SGTrashSkipNow(void);

UIViewController *SGTrashPage(void);
