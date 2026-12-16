// Trace `themelag`: how long after a screen of Spotify's starts to appear the mod's own drawing shows on it. For every
// view controller that appears, the views of the mod's (classes starting SG) that are visible in its view are counted
// as it starts to appear and at 0, 50, 150, 300, 600 and 1200 ms; a count that only rises late is a screen shown first
// as Spotify drew it. Off without the trace.
#import "Core/SGCore.h"

static NSUInteger themedViews(UIView *root) {
    __block NSUInteger count = 0;
    SGForEachView(root, ^(UIView *v) {
        if (v.hidden || v.alpha < 0.05 || !v.window) return;
        if ([NSStringFromClass(v.class) hasPrefix:@"SG"]) count++;
    });
    return count;
}

static void sample(UIViewController *vc, CFTimeInterval from) {
    NSString *name = NSStringFromClass(vc.class);
    if ([name hasPrefix:@"UI"] && ![name isEqualToString:@"UIViewController"]) return;   // the system's containers
    NSMutableArray<NSString *> *counts = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"will %lu", (unsigned long)themedViews(vc.viewIfLoaded)]];
    __weak UIViewController *weak = vc;
    NSArray<NSNumber *> *waits = @[@0, @0.05, @0.15, @0.3, @0.6, @1.2];
    __block NSUInteger left = waits.count;
    for (NSNumber *wait in waits) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            UIViewController *me = weak;
            [counts addObject:[NSString stringWithFormat:@"%.0fms %lu", (CACurrentMediaTime() - from) * 1000, (unsigned long)(me ? themedViews(me.viewIfLoaded) : 0)]];
            if (--left == 0) SGTrace(@"themelag", @"%@: %@", name, [counts componentsJoinedByString:@", "]);
        });
    }
}

%hook UIViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    sample((UIViewController *)self, CACurrentMediaTime());
}
%end

%ctor {
    if (!SGTraceOn(@"themelag")) return;
    %init;
}
