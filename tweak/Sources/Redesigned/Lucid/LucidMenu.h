// Lucid's song menu (docs/concepts/lucid/pocket.html): a card of glass in the middle of the blurred page. The song at its
// top, what is used most as four keys, the rest as lined rows. Menu/DeckMenus.x reads the rows off Spotify's own sheet and
// fires them there; this only shows them.
#import "Redesigned/Menu/DeckSheet.h"

@interface SGRLucidMenu : SGRDeckSheet
@property (nonatomic, copy) NSString *subject, *about;      // the song, and who by
@property (nonatomic, weak) UIImageView *cover;             // Spotify's, followed: its picture may come late
@property (nonatomic, strong) NSArray *icons;               // a UIImage or NSNull a row
@end
