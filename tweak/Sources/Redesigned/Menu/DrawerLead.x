// The side drawer at once. Spotify builds its whole page as the swipe (or the avatar's tap) begins, and the main thread
// is busy with it for 0.2 to 0.4 s on an M2 (measured 2026-12-19, about 80% Spotify's own work): the drawer stood still
// until then and jumped to the finger. So a stand-in goes first. It is the theme's own drawing (DrawerArt.m; a theme
// without one, Pod, opens Spotify's way); it follows the finger with Home beside it, and Spotify's drawer is asked for
// only once the finger is up, under the stand-in, which leaves when the real one is on screen.
// The slide is already with the render server by then, so Spotify's build does not stop it.
//
// Spotify's side: SideDrawerProvider takes the edge swipe and hands UIKit the animators; SideDrawerAnimationController
// (0.2 s) moves the view identified "rootViewController container" right by 0.9 of the width. The stand-in moves that
// same view the same way, so when Spotify's turn comes it has nothing left to move.
#import <objc/runtime.h>
#import <objc/message.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "DrawerArt.h"

@interface NSObject (SGRDrawerProvider)
- (void)onScreenEdgeGestureWithGesture:(UIScreenEdgePanGestureRecognizer *)gesture;
@end

static const CGFloat kShare = 0.9, kDim = 0.68;
static const NSTimeInterval kSlide = 0.34;

@interface SGRDrawerLead : NSObject
@property (nonatomic, strong) UIView *dim, *panel;
@property (nonatomic, weak) UIView *home, *spotifyDim;
@property (nonatomic) CGFloat width;
@property (nonatomic) BOOL opening;
@property (nonatomic) NSInteger row;   // tapped before the drawer was there, or -1
@property (nonatomic) CFTimeInterval began, settled;   // settled: when the slide is over
@property (nonatomic, strong) UIGestureRecognizer *swipe;   // what Spotify was shown
@end
@implementation SGRDrawerLead
@end

static SGRDrawerLead *sg_lead;

// The recognizer Spotify is shown when the stand-in is in: a swipe just begun, which makes it present the drawer, and
// ended once the drawer is there. Its presentation controller listens to it (onPanGestureWithGesture:) and, never told
// of an end, takes the next dismissal for a swipe's too, which then waits for a finger and never closes.
@interface SGRDrawerSwipe : UIScreenEdgePanGestureRecognizer
@property (nonatomic, weak) UIView *from;
@property (nonatomic) CGFloat width;
- (void)end;
@end
@implementation SGRDrawerSwipe {
    __weak id _listener;
    SEL _action;
    UIGestureRecognizerState _now;
}
- (UIGestureRecognizerState)state { return _now ?: UIGestureRecognizerStateBegan; }
- (UIView *)view { return _from; }
- (CGPoint)translationInView:(UIView *)view { return CGPointMake(_now == UIGestureRecognizerStateEnded ? _width : 0, 0); }
- (CGPoint)velocityInView:(UIView *)view { return CGPointMake(_now == UIGestureRecognizerStateEnded ? 1000 : 0, 0); }
- (void)addTarget:(id)target action:(SEL)action {
    _listener = target;
    _action = action;
}
- (void)end {
    _now = UIGestureRecognizerStateEnded;
    id listener = _listener;
    if (listener) ((void (*)(id, SEL, id))objc_msgSend)(listener, _action, self);
}
@end

static void place(SGRDrawerLead *lead, CGFloat x) {
    lead.home.transform = x > 0 ? CGAffineTransformMakeTranslation(x, 0) : CGAffineTransformIdentity;
    lead.panel.transform = CGAffineTransformMakeTranslation(x - lead.width, 0);
    lead.dim.alpha = x / lead.width;
}

static void leave(SGRDrawerLead *lead) {
    if (sg_lead == lead) sg_lead = nil;
    lead.spotifyDim.hidden = NO;
    [lead.dim removeFromSuperview];
    [lead.panel removeFromSuperview];
}

static SGRDrawerLead *start(UIWindow *window) {
    if (sg_lead || SGRDrawerStyleNow() == SGRDrawerNone || !window || window.bounds.size.width > 500) return nil;
    UIView *home = SGRFindByIdentifier(window, @"rootViewController container", NULL);
    if (!home || !CGAffineTransformIsIdentity(home.transform)) return nil;
    SGRDrawerLead *lead = [SGRDrawerLead new];
    lead.row = -1;
    lead.began = CACurrentMediaTime();
    __weak SGRDrawerLead *weak = lead;
    UIView *panel = SGRDrawerArtStandIn(SGRFindByIdentifier(home, @"Components.UI.SideDrawerButton", NULL), ^(NSInteger row) { weak.row = row; });
    if (!panel) return nil;
    CGSize size = window.bounds.size;
    lead.home = home;
    lead.width = size.width * kShare;
    lead.panel = panel;
    lead.dim = [[UIView alloc] initWithFrame:window.bounds];
    lead.dim.backgroundColor = [UIColor colorWithWhite:0 alpha:kDim];
    [UIView performWithoutAnimation:^{
        panel.frame = CGRectMake(0, 0, lead.width, size.height);
        [window addSubview:lead.dim];
        [window addSubview:panel];
        place(lead, 0);
        [panel layoutIfNeeded];
    }];
    sg_lead = lead;
    return lead;
}

static void settle(SGRDrawerLead *lead, BOOL open, CGFloat from, CGFloat speed) {
    lead.opening = open;
    CGFloat to = open ? lead.width : 0, left = fabs(to - from);
    CGFloat push = left > 1 ? MIN(MAX((open ? speed : -speed) / left, 0), 12) : 0;
    lead.settled = CACurrentMediaTime() + kSlide;
    [UIView animateWithDuration:kSlide delay:0 usingSpringWithDamping:1 initialSpringVelocity:push
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ place(lead, to); }
                     completion:^(BOOL done) { if (!lead.opening) leave(lead); }];
    if (!open) return;
    // Spotify's drawer never came: the stand-in goes back rather than stay over the app.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (sg_lead != lead) return;
        SGLog(@"drawer: Spotify's never came, the stand-in goes back");
        settle(lead, NO, lead.width, 0);
    });
}

%hook _TtC23SideDrawer_PlatformImpl18SideDrawerProvider
- (void)onScreenEdgeGestureWithGesture:(UIScreenEdgePanGestureRecognizer *)gesture {
    if ([gesture isKindOfClass:SGRDrawerSwipe.class]) {
        %orig;
        return;
    }
    static __weak SGRDrawerLead *mine;   // the one this finger moves
    UIView *view = gesture.view;
    if (gesture.state == UIGestureRecognizerStateBegan) {
        mine = start(view.window);
        if (mine) SGTrace(@"drawer", @"stand-in up in %.1f ms", (CACurrentMediaTime() - mine.began) * 1000);
    }
    SGRDrawerLead *lead = mine;
    if (!lead) {
        %orig;
        return;
    }
    UIWindow *window = view.window;
    CGFloat x = MIN(MAX([gesture translationInView:window].x, 0), lead.width);
    if (gesture.state == UIGestureRecognizerStateBegan || gesture.state == UIGestureRecognizerStateChanged) {
        place(lead, x);
        return;
    }
    mine = nil;
    CGFloat speed = [gesture velocityInView:window].x;
    BOOL open = gesture.state == UIGestureRecognizerStateEnded && x + speed * 0.15 > lead.width / 2;
    settle(lead, open, x, speed);
    SGTrace(@"drawer", @"finger up at %.0f, %.0f pt/s: %@", x, speed, open ? @"opens" : @"goes back");
    if (!open) return;
    [CATransaction flush];
    // A turn later, so the slide is on its way before Spotify takes the main thread.
    __weak UIView *from = view;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.02 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (sg_lead != lead || !from) return;
        SGRDrawerSwipe *swipe = [SGRDrawerSwipe new];
        swipe.from = from;
        swipe.width = lead.width;
        lead.swipe = swipe;
        [(id)self onScreenEdgeGestureWithGesture:swipe];
    });
}

// The avatar's tap comes by here before Spotify builds: the stand-in slides in meanwhile.
- (id)animationControllerForPresentedController:(UIViewController *)presented presentingController:(UIViewController *)presenting sourceController:(UIViewController *)source {
    if (!sg_lead) {
        SGRDrawerLead *lead = start(presenting.viewIfLoaded.window ?: source.viewIfLoaded.window);
        if (lead) {
            settle(lead, YES, 0, 0);
            [CATransaction flush];
            SGTrace(@"drawer", @"stand-in sent in for a tap in %.1f ms", (CACurrentMediaTime() - lead.began) * 1000);
        }
    }
    return %orig;
}

// With the finger already up nothing drives the presentation: it runs by itself.
- (id)interactionControllerForPresentation:(id)animator {
    return sg_lead.opening ? nil : %orig;
}
%end

%hook _TtC23SideDrawer_PlatformImpl32SideDrawerPresentationController
- (void)presentationTransitionWillBegin {
    %orig;
    SGRDrawerLead *lead = sg_lead;
    if (!lead.opening) return;
    UIView *dim = SGRFindByIdentifier(((UIPresentationController *)self).containerView, @"SideDrawerPresentationController.dimmingView", NULL);
    dim.hidden = YES;   // the stand-in's is over it: two would be darker than one
    lead.spotifyDim = dim;
    // UIKit puts the drawer over everything in the window
    UIWindow *window = lead.panel.window;
    [window bringSubviewToFront:lead.dim];
    [window bringSubviewToFront:lead.panel];
}
%end

%hook _TtC23SideDrawer_ListPageImpl18ListViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    SGRDrawerLead *lead = sg_lead;
    if (lead.opening) {
        SGRDrawerArtApply(view);
        [view layoutIfNeeded];
        [(SGRDrawerSwipe *)lead.swipe end];
        // Not before the slide is over, or its last points would be a jump.
        __weak UIView *drawer = view;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(MAX(lead.settled - CACurrentMediaTime(), 0) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (sg_lead != lead) return;
            SGTrace(@"drawer", @"Spotify's drawer took over, %.0f ms after the stand-in began", (CACurrentMediaTime() - lead.began) * 1000);
            leave(lead);
            if (lead.row >= 0 && drawer.window) SGRDrawerArtGo(drawer, lead.row);
        });
    }
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC23SideDrawer_PlatformImpl18SideDrawerProvider", @"_TtC23SideDrawer_PlatformImpl32SideDrawerPresentationController"]);
}
