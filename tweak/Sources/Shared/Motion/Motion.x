// Spotify's own pages coming and going, held at the screen's full rate (Core/SGSmooth.h). Both looks; nothing is drawn.
#import <UIKit/UIKit.h>
#import "Core/SGCore.h"
#import "Core/SGSmooth.h"

static const NSTimeInterval kPage = 0.6;   // a push, a pop, a sheet: the system's take about half a second

static NSString *named(NSString *way, UIViewController *page) {
    NSString *name = NSStringFromClass(page.class) ?: @"";
    return [NSString stringWithFormat:@"%@ %@", way, [name componentsSeparatedByString:@"."].lastObject];
}

%hook UINavigationController
- (void)pushViewController:(UIViewController *)page animated:(BOOL)animated {
    if (animated) SGSmooth(kPage, named(@"push", page));
    %orig;
}
- (UIViewController *)popViewControllerAnimated:(BOOL)animated {
    if (animated) SGSmooth(kPage, named(@"pop", self.topViewController));
    return %orig;
}
%end

%hook UIViewController
- (void)presentViewController:(UIViewController *)page animated:(BOOL)animated completion:(void (^)(void))completion {
    if (animated) SGSmooth(kPage, named(@"present", page));
    %orig;
}
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(void (^)(void))completion {
    if (animated) SGSmooth(kPage, named(@"dismiss", self.presentedViewController ?: self));
    %orig;
}
%end

%ctor {
    %init;
}
