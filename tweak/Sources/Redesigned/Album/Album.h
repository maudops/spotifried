#import <UIKit/UIKit.h>

// Apple Music's animated cover at the top of an album (AlbumHeader.x); on until switched off.
#define SGRKeyAnimatedCovers @"spotifyglass.redesign.animatedcovers"
#define SGRKeyHideAlbumArtists @"spotifyglass.redesign.hideAlbumArtists"
#define SGRKeyHideAllAlbumArtists @"spotifyglass.redesign.hideAllAlbumArtists"
#define SGRKeyHideExplicitAlbumTags @"spotifyglass.redesign.hideExplicitAlbumTags"

@class SGModSection;
NSArray<SGModSection *> *SGRAlbumSettingsSections(void);   // for the Pages page

UIView *SGRAlbumPageOf(UIView *view);

UIColor *SGRAlbumFieldColor(UIView *view);
// The cover of the page `view` is on, for its field to take its colour from. The same image again is a no-op.
void SGRAlbumSetArtwork(UIView *view, UIImage *image);
