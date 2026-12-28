// The base of every page of the mod's, pushable onto Spotify's own navigation stack.
#import <UIKit/UIKit.h>

@interface SGPage : UITableViewController
@end

// Registers SGPage as one of Spotify's pages; called once, from the settings hook's %ctor.
void SGRegisterPages(void);
// Pushes the page if it can go on Spotify's stack, presents it otherwise.
void SGShowPage(UIViewController *owner, UIViewController *page);
// Mod Settings, pushed onto the selected tab's stack; `source` is any view on the tab bar.
void SGOpenModSettings(UIView *source);
// A page of the mod's from the side menu: pushed under it, and the menu closed over it. `presenting` presents the menu.
void SGShowUnderDrawer(UIViewController *presenting, UIViewController *page);
// Spotify's stacks take the mod's pages: without it one pushed there crashes.
BOOL SGPagesConform(void);
