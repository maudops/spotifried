// The tabs the app did not open on are loaded in the background shortly after launch, so the first tap on Your Library
// (or Search) finds its page built and its rows asked for, instead of building it then (owner's request 2026-11-23:
// Library came in seconds after the tap). Either look.
//
// Spotify's tab container (NavigationUI_TabBarImpl.TabBarContainerImpl) is its own Swift class; which of its tabs it
// holds before they are shown is read at run time, from its viewControllers if it answers to them, else its children,
// and logged once ("preload:"), so a Spotify that builds tabs only on a tap shows up in the log rather than as nothing.
#import "Core/SGCore.h"

static const NSTimeInterval kPreloadDelay = 1.5;   // after the first screen is up, so launch is not slowed

static UIViewController *topOf(UIViewController *controller) {
    if ([controller isKindOfClass:UINavigationController.class]) return ((UINavigationController *)controller).topViewController ?: controller;
    return controller;
}

static void preload(UIViewController *container) {
    NSArray *tabs = nil;
    @try {
        if ([container respondsToSelector:@selector(viewControllers)]) tabs = [container valueForKey:@"viewControllers"];
    } @catch (__unused NSException *e) {}
    if (![tabs isKindOfClass:NSArray.class] || !tabs.count) tabs = container.childViewControllers;
    UIViewController *selected = nil;
    @try {
        if ([container respondsToSelector:@selector(selectedViewController)]) selected = [container valueForKey:@"selectedViewController"];
    } @catch (__unused NSException *e) {}

    NSMutableArray<NSString *> *report = [NSMutableArray array];
    for (UIViewController *tab in tabs) {
        if (![tab isKindOfClass:UIViewController.class] || tab == selected) continue;
        UIViewController *page = topOf(tab);
        BOOL was = page.isViewLoaded;
        if (!was) {
            [tab loadViewIfNeeded];
            [page loadViewIfNeeded];
            // Laid out at the container's size, off screen, so the page asks for its content now.
            tab.view.frame = container.view.bounds;
            [tab.view setNeedsLayout];
            [tab.view layoutIfNeeded];
        }
        [report addObject:[NSString stringWithFormat:@"%@%@", NSStringFromClass(page.class), was ? @" (already)" : @" loaded"]];
    }
    SGLog(@"preload: %lu tabs in %@ (%@), selected %@: %@", (unsigned long)tabs.count, NSStringFromClass(container.class),
          tabs == container.childViewControllers ? @"children" : @"viewControllers", NSStringFromClass(topOf(selected).class),
          report.count ? [report componentsJoinedByString:@", "] : @"nothing to load");
}

%hook _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    static dispatch_once_t once;
    __weak UIViewController *weak = (UIViewController *)self;
    dispatch_once(&once, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPreloadDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *container = weak;
            if (container) preload(container);
        });
    });
}
%end

%ctor {
    %init;
}
