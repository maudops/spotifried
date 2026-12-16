// Trace "screens" (owner's request, 2026-11-26: the redesign's look on every screen, the ones it misses included).
// Which screens it misses is not known from here: each screen that appears logs its controller, the containers it
// sits in and its tree, once per class, so the ones still drawn as Spotify draws them can be restyled from a tree.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "SGRKit.h"

static NSString *chainOf(UIViewController *controller) {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (UIViewController *c = controller; c; c = c.parentViewController ?: c.presentingViewController) {
        [names addObject:NSStringFromClass(c.class)];
        if (names.count > 8) break;
    }
    return [names componentsJoinedByString:@" < "];
}

%hook UIViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (!SGTraceOn(@"screens")) return;
    UIViewController *controller = (UIViewController *)self;
    // Containers show nothing of their own; their children appear in turn.
    if ([controller isKindOfClass:UINavigationController.class] || [controller isKindOfClass:UITabBarController.class]) return;
    static NSMutableSet<NSString *> *seen;
    if (!seen) seen = [NSMutableSet set];
    NSString *name = NSStringFromClass(controller.class);
    if ([seen containsObject:name] || seen.count >= 80) return;
    [seen addObject:name];
    UIView *view = controller.viewIfLoaded;
    SGTrace(@"screens", @"%@ appeared, %@, in %@", name, NSStringFromCGRect(view.frame), chainOf(controller));
    if (view) SGRDumpTreeOnce([@"screen " stringByAppendingString:name], view, 9);
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGTraceOn(@"screens")) return;
    %init;
}
