// Which tab is selected, read from Spotify's tab container rather than from the tab labels' colour
// (docs/style-engine-plan.md §3 and §12: a theme may colour the labels, and Spotify marks the selected tab only by its
// white label). Used by the style engine (TabBarItem:selected) and the redesign's tab bar (Redesigned/Navbar/TabBar.x).
#import <UIKit/UIKit.h>

// The accessibility identifier of the selected tab's item ("TabBar.Item.Home", "TabBar.Item.Search",
// "TabBar.Item.Your Library"), or nil when it cannot be told (callers fall back to what they did before).
// `near` is any view in the window with the tab bar. Main thread.
NSString *SGSelectedTabItemID(UIView *near);
