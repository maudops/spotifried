// The side drawer (the avatar's menu), redesigned: the playing song's cover behind it, blurred as on the main pages
// (Home/PageBackgrounds.x), and Spotify's greys on glass: the drawer's page goes, its cards (the profile and the
// accounts), round buttons (add account, invite, new message) and bubbles become glass surfaces keeping their
// corners. Spotify paints the greys again as it lays out, so they are taken on every pass of the drawer and of its
// list. Without the cover the page stays black, never clear, or Home would show through it.
//
// The drawer is SideDrawer_ListPageImpl.ListViewController over a SideDrawerListCollectionView (App/ModSettings.x).
// No recorded tree yet: it is logged once ("tree side drawer") to place more of it.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Declutter/Declutter.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Kit/SGRWallpaper.h"
#import "DrawerArt.h"

static char kListKey;
// One cover for every drawer: Spotify builds the drawer anew each time it opens, and a new cover started black
// and faded its picture in, black for half a second as the drawer opened (owner's report 2026-11-24). Kept, it is
// already showing the song when the next drawer takes it.
static SGRAmbientView *sg_ambient;
static __weak UIView *sg_drawerRoot;

static BOOL wanted(void) {
    if (!SGRHomeGlassStyle()) return NO;
    if (SGInt(SGRKeyHomeBackground, 0) == SGRBackgroundWallpaper) return SGRWallpaperShowsOn(SGRWallpaperPlaceOther);
    return SGInt(SGRKeyHomeBackground, 0) != 0 && SGRNowPlayingArtwork(NULL, NULL);
}

// The neutral greys Spotify paints the drawer with: its page about 12% white, its cards about 16%.
static BOOL isDrawerGrey(CGColorRef color) {
    if (!color || CGColorGetAlpha(color) < 0.95) return NO;
    const CGFloat *c = CGColorGetComponents(color);
    size_t n = CGColorGetNumberOfComponents(color);
    if (n == 2) return c[0] <= 0.22;
    return n >= 3 && c[0] <= 0.22 && fabs(c[0] - c[1]) < 0.02 && fabs(c[1] - c[2]) < 0.02;
}

// A rounded grey narrower than the drawer is a card or a button: glass. Anything else grey is page: gone.
static void dressView(UIView *view, CGFloat width) {
    if ([view isKindOfClass:UIVisualEffectView.class] || !isDrawerGrey(view.layer.backgroundColor)) return;
    CGFloat radius = view.layer.cornerRadius;
    if (radius > 0 && view.bounds.size.width < width - 8) SGRStyleSurface(view.layer, radius);
    else view.layer.backgroundColor = NULL;
}

static void dressTree(UIView *root, CGFloat width, UIView *ambient) {
    SGForEachView(root, ^(UIView *view) {
        if (view == ambient || view.superview == ambient) return;
        dressView(view, width);
        if ([view isKindOfClass:UICollectionView.class])
            objc_setAssociatedObject(view, &kListKey, @(width), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
}

static void dressDrawer(UIView *root) {
    sg_drawerRoot = root;
    SGRAmbientView *ambient = sg_ambient;
    if (wanted()) {
        if (!ambient) {
            ambient = sg_ambient = [SGRAmbientView new];
            ambient.mode = SGRAmbientBlurredCover;
            ambient.followsPlaying = YES;
        }
        ambient.mode = SGRAmbientModeNow();
        ambient.blur = SGInt(SGRKeyHomeBackgroundBlur, 60);
        if (ambient.superview != root) [root insertSubview:ambient atIndex:0];
        else if (root.subviews.firstObject != ambient) [root sendSubviewToBack:ambient];
        // The drawer's own width only: placed over the window's, it would reach over Home beside it.
        if (!CGRectEqualToRect(ambient.frame, root.bounds)) ambient.frame = root.bounds;
    } else {
        if (ambient.superview == root) [ambient removeFromSuperview];
        ambient = nil;
    }
    dressTree(root, root.bounds.size.width, ambient);
    if (!ambient) root.layer.backgroundColor = SGRAmbientBase().CGColor;
    // Once laid out: on the first pass the list is still empty.
    static BOOL dumped;
    if (!dumped) {
        dumped = YES;
        __weak UIView *weakRoot = root;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weakRoot) SGRDumpTreeOnce(@"side drawer", weakRoot, 16);
        });
    }
}

// Trace drawer: how long after the last tap Spotify builds and shows the drawer (owner, 0.102.52: it opens only once loaded).
static CFTimeInterval sgLastTap;
static void sgDrawerStep(NSString *step) {
    SGTrace(@"drawer", @"%@, %.0f ms after the tap", step, (CACurrentMediaTime() - sgLastTap) * 1000);
}

%group SGDrawerTiming
%hook UIApplication
- (void)sendEvent:(UIEvent *)event {
    if (event.type == UIEventTypeTouches) {
        for (UITouch *touch in event.allTouches) if (touch.phase == UITouchPhaseEnded) sgLastTap = CACurrentMediaTime();
    }
    %orig;
}
%end
%hook _TtC23SideDrawer_ListPageImpl18ListViewController
- (void)viewDidLoad { sgDrawerStep(@"list loaded"); %orig; }
- (void)viewWillAppear:(BOOL)animated { sgDrawerStep(@"list will appear"); %orig; }
- (void)viewDidAppear:(BOOL)animated { %orig; sgDrawerStep(@"list on screen"); }
%end
%end

%hook _TtC23SideDrawer_ListPageImpl18ListViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (!view) return;
    if (SGRDrawerStyleNow() == SGRDrawerNone) {
        dressDrawer(view);
        return;
    }
    // A theme that draws the drawer (DrawerArt.m) covers it whole; the avatar and the rows land after the first pass,
    // so it reads them again a few times.
    SGRDrawerArtApply(view);
    static char kRetriedKey;
    if (objc_getAssociatedObject(view, &kRetriedKey)) return;
    objc_setAssociatedObject(view, &kRetriedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weak = view;
    for (NSNumber *wait in @[@0.016, @0.033, @0.05, @0.1, @0.15, @0.2, @0.3, @0.8, @1.6]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ SGRDrawerArtApply(weak); });
    }
}
%end

// Spotify's greys caught as they are painted, so the drawer never shows them for a frame before its layout pass
// takes them: what Home/PageBackgrounds.x does for Library. Main thread only, inside the drawer showing now.
%hook CALayer
- (void)setBackgroundColor:(CGColorRef)color {
    %orig;
    UIView *root = sg_drawerRoot;
    if (!root || !isDrawerGrey(color) || ![NSThread isMainThread] || ![self.delegate isKindOfClass:UIView.class]) return;
    UIView *view = (UIView *)self.delegate;
    if (view != root && view != sg_ambient && view.superview != sg_ambient && [view isDescendantOfView:root])
        dressView(view, root.bounds.size.width);
}
%end

// The list repaints its cells as they come in and as it scrolls.
%hook UICollectionView
- (void)layoutSubviews {
    %orig;
    NSNumber *width = objc_getAssociatedObject(self, &kListKey);
    if (!width) return;
    // A list lays out on every frame of a scroll: then only cells not dressed yet are walked. A dressed cell that
    // Spotify paints again is caught as it paints (the CALayer hook above).
    UIScrollView *list = (UIScrollView *)self;
    BOOL scrolling = list.isTracking || list.isDecelerating;
    static char kDressedKey;
    for (UIView *cell in list.subviews) {
        if (scrolling && objc_getAssociatedObject(cell, &kDressedKey)) continue;
        dressTree(cell, width.doubleValue, nil);
        objc_setAssociatedObject(cell, &kDressedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
%end

// Add account (Hide clutter): a row of a plain UIStackView under the profile's, in one cell with it (tree of 2026-12-10),
// so hidden before the cell is measured it takes its place with it. The account switching flags do not move it.
%hook _TtC12Element_List18CollectionViewCell
- (UICollectionViewLayoutAttributes *)preferredLayoutAttributesFittingAttributes:(UICollectionViewLayoutAttributes *)attributes {
    UIView *cell = (UIView *)self;
    static Class drawerList;
    if (!drawerList && [NSStringFromClass(cell.superview.class) containsString:@"SideDrawerListCollectionView"]) drawerList = cell.superview.class;
    if (drawerList && cell.superview.class == drawerList && SGDeclutter(SGDeclutterDrawerAccount)) {
        static char kAccountKey;
        UIView *row = SGRFindByIdentifier(cell, @"AccountSwitching.AddAccountRow", &kAccountKey);
        while (row && ![row.superview isKindOfClass:UIStackView.class]) row = row.superview == cell ? nil : row.superview;
        if (row && !row.hidden) row.hidden = YES;
    }
    return %orig;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    if (SGTraceOn(@"drawer")) %init(SGDrawerTiming);
    SGRequireClasses(@[@"_TtC23SideDrawer_ListPageImpl18ListViewController"]);
}
