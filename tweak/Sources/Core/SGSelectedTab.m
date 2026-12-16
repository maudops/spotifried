#import "SGSelectedTab.h"

// NavigationUI_TabBarImpl.TabBarContainerImpl keeps only the selected tab's SPNavigationController as a child, so its
// order says nothing (tabs.probe, 2026-11-28). The tab is named by the page at the root of that navigation stack, a
// generic MusicAppPageHostingViewController whose child controllers carry the feature's prefix (state.json chains:
// Home_*, Browse_*, YourLibrary_*). A pushed page (an album opened from Home) leaves the root where it was.
static NSString *const kContainer = @"NavigationUI_TabBarImpl.TabBarContainerImpl";

static UIViewController *findContainer(UIViewController *c, int depth) {
    if (!c || depth > 12) return nil;
    if ([NSStringFromClass(c.class) isEqualToString:kContainer]) return c;
    for (UIViewController *child in c.childViewControllers) {
        UIViewController *found = findContainer(child, depth + 1);
        if (found) return found;
    }
    return nil;
}

static NSString *itemForControllers(UIViewController *c, int depth) {
    if (!c || depth > 5) return nil;
    NSString *name = NSStringFromClass(c.class);
    if ([name hasPrefix:@"Home_"]) return @"TabBar.Item.Home";
    if ([name hasPrefix:@"Browse_"] || [name hasPrefix:@"Search_"]) return @"TabBar.Item.Search";
    if ([name hasPrefix:@"YourLibrary_"]) return @"TabBar.Item.Your Library";
    for (UIViewController *child in c.childViewControllers) {
        NSString *found = itemForControllers(child, depth + 1);
        if (found) return found;
    }
    return nil;
}

NSString *SGSelectedTabItemID(UIView *near) {
    static __weak UIViewController *sg_container;
    UIViewController *container = sg_container;
    if (!container || !container.viewIfLoaded.window) {
        container = findContainer(near.window.rootViewController, 0);
        sg_container = container;
    }
    if (!container || ![container respondsToSelector:@selector(selectedViewController)]) return nil;
    id selected = [container valueForKey:@"selectedViewController"];
    if (![selected isKindOfClass:UIViewController.class]) return nil;
    UIViewController *root = selected;
    if ([selected isKindOfClass:UINavigationController.class]) root = ((UINavigationController *)selected).viewControllers.firstObject ?: selected;
    return itemForControllers(root, 0);
}
