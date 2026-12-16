// TabBar { -sg-component: spotify; -sg-offset-y: 12pt }: Spotify's own tab bar, which a theme can ask for in the
// redesign (Amp '97), moved down by that much, into the home indicator's room (the owner's ask, 2026-11-29). The
// container's stack (id TabBarContainer.stackView, 390x83 at the screen's foot in the 2026-11-29 tree) is shifted by a
// transform, so its taps move with it and Spotify's layout is left as it is.
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRDeck.h"

static CGFloat sg_drop;
static __weak UIView *sg_barHost;
// The now playing bar's host (NowPlaying_BarPageImpl's TouchPassthroughView, 390x64 with the 56 pt bar at its top
// and 8 pt under it, 2026-11-29 tree) goes down with the tab bar, and 8 pt more, so the bar sits right on it
// instead of leaving the page showing through a 22 pt gap.
static const CGFloat kBarCloser = 8;

static UIView *findBarHost(UIView *root, int depth) {
    if (depth > 9) return nil;
    for (UIView *sub in root.subviews) {
        NSString *name = NSStringFromClass(sub.class);
        if ([name containsString:@"NowPlaying_BarPageImpl"] && [name containsString:@"TouchPassthroughView"]) return sub;
        UIView *found = findBarHost(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

%hook _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *root = ((UIViewController *)self).viewIfLoaded;
    for (UIView *sub in root.subviews) {
        for (UIView *inner in [@[sub] arrayByAddingObjectsFromArray:sub.subviews]) {
            if (![inner.accessibilityIdentifier isEqualToString:@"TabBarContainer.stackView"]) continue;
            CGAffineTransform drop = CGAffineTransformMakeTranslation(0, sg_drop);
            if (!CGAffineTransformEqualToTransform(inner.transform, drop)) inner.transform = drop;
            // The search walks the window, so with nothing playing (no bar to find) it runs at most once a second.
            static CFTimeInterval lastSearch;
            CFTimeInterval now = CACurrentMediaTime();
            static BOOL retryQueued;
            if ((!sg_barHost || !sg_barHost.window) && now - lastSearch > 1) {
                lastSearch = now;
                sg_barHost = findBarHost(root.window ?: root, 0);
            } else if ((!sg_barHost || !sg_barHost.window) && !retryQueued) {
                // A bar that shows up within the second after a search would wait for some later layout: look again then.
                retryQueued = YES;
                __weak UIView *weakRoot = root;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    retryQueued = NO;
                    [weakRoot setNeedsLayout];
                });
            }
            CGAffineTransform follow = CGAffineTransformMakeTranslation(0, sg_drop + (SGRDeckTheme() ? 0 : kBarCloser));
            if (sg_barHost && !CGAffineTransformEqualToTransform(sg_barHost.transform, follow)) sg_barHost.transform = follow;
            return;
        }
    }
}
%end

%ctor {
    if (!SGRedesignedUI() || ![SGStyleComponent(@"TabBar") isEqualToString:@"spotify"]) return;
    NSArray *v = SGStyleLaunchValue(@"TabBar", @"-sg-offset-y");
    sg_drop = v.count == 1 ? MAX(-40, MIN(40, [v[0] doubleValue])) : 0;
    if (sg_drop == 0) return;
    SGLog(@"tab bar: Spotify's own, %.0f pt lower", sg_drop);
    %init;
}
