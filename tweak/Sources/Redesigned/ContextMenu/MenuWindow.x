// A song's menu (a track row's, Spotify's own sheet) as a theme's window: what a stylesheet cannot reach by itself.
// The colours and fonts are the sheet's (registry: SongMenu...). Here: square corners, which UIKit masks on the sheet
// from outside; a title bar over the grabber, when SongMenuBar has a background-color; the artist's line named, since
// both of the header's lines are the same Encore label; and the rows' pictures as templates so SongMenuIcon colours them.
//
// Trees (out/map/41-player-menu): UIDropShadowView > ... > sheet-view > [context-menu-view, NavigationUI_SheetImpl.
// GrabberView {390x24}]. The player's ⋯ is the theme's own; a page's ⋯ is this sheet too in the themes that dress it
// (Amp '97 and Terminal), the system's elsewhere: ContextMenu.x.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRHeaderInfo.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRActionRow.h"
#import "Redesigned/Kit/SGRDeckDraw.h"

static const CGFloat kEdge = 3;   // the window's bevel shows around the title bar

static BOOL themed(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGStyleLaunchColor(@"SongMenuBar", @"background-color") != nil; });
    return on;
}

// "PLAYLIST MENU" for a page's ⋯, "TRACK MENU" for a row's: decided once, when the sheet first lays out.
static NSString *menuName(UIViewController *menu) {
    static char kNameKey;
    NSString *name = objc_getAssociatedObject(menu, &kNameKey);
    if (name) return name;
    name = @"TRACK MENU";
    UIView *more = SGRPinnedMoreRecentPage();
    if (more) {
        NSString *kind = @"PAGE";
        for (UIResponder *up = more; up; up = up.nextResponder) {
            if (![up isKindOfClass:UIViewController.class]) continue;
            NSString *named = NSStringFromClass(up.class);
            if ([named containsString:@"Playlist"]) kind = @"PLAYLIST";
            else if ([named containsString:@"Album"]) kind = @"ALBUM";
            else if ([named containsString:@"Artist"] || [named containsString:@"Creator"]) kind = @"ARTIST";
            else if ([named containsString:@"Show"] || [named containsString:@"Episode"]) kind = @"SHOW";
            else continue;
            break;
        }
        name = [kind stringByAppendingString:@" MENU"];
    }
    objc_setAssociatedObject(menu, &kNameKey, name, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return name;
}

static void dressWindow(UIViewController *menu) {
    UIView *holder = menu.viewIfLoaded;
    while (holder && ![holder.accessibilityIdentifier isEqualToString:@"sheet-view"]) holder = holder.superview;
    // square, as a window is (owner, 2026-12-11: the track menu was still rounded)
    SGRSquareSheet(menu, holder ?: menu.viewIfLoaded);
    for (UIView *grabber in holder.subviews) {
        if (![NSStringFromClass(grabber.class) containsString:@"GrabberView"]) continue;
        static char kBarKey;
        SGRDeckBar *bar = objc_getAssociatedObject(grabber, &kBarKey);
        if (!bar) {
            bar = [SGRDeckBar new];
            bar.accessibilityIdentifier = @"SGR.Menu.Bar";
            bar.name = menuName(menu);
            bar.userInteractionEnabled = NO;   // the grabber under it still closes the menu
            objc_setAssociatedObject(grabber, &kBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (bar.superview != grabber) [grabber addSubview:bar];
        CGRect frame = CGRectInset(grabber.bounds, kEdge, kEdge);
        if (!CGRectEqualToRect(bar.frame, frame)) bar.frame = frame;
    }
    static char kHeaderKey;
    UIView *header = SGRFindByIdentifier(menu.viewIfLoaded, @"context-menu-header-view", &kHeaderKey);
    NSMutableArray<UILabel *> *lines = [NSMutableArray array];
    if (header) SGForEachView(header, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class] && ((UILabel *)view).text.length) [lines addObject:(UILabel *)view];
    });
    if (lines.count > 1 && ![lines.lastObject.accessibilityIdentifier isEqualToString:@"SGR.Menu.Detail"])
        lines.lastObject.accessibilityIdentifier = @"SGR.Menu.Detail";
}

%hook _TtC24ContextMenu_InternalImpl25ContextMenuViewController
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    dressWindow((UIViewController *)self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    dressWindow((UIViewController *)self);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    dressWindow((UIViewController *)self);
}
%end

%hook _TtC24ContextMenu_InternalImpl24ContextMenuTableViewCell
- (void)layoutSubviews {
    %orig;
    __block BOOL off = NO;
    SGForEachView((UIView *)self, ^(UIView *view) {
        if ([view isKindOfClass:UILabel.class]) {
            // a greyed row's grey is under the sheet's colour: the whole row dims instead
            CGFloat alpha = 1;
            if ([SGStyleLabelOwnColor((UILabel *)view) getRed:NULL green:NULL blue:NULL alpha:&alpha] && alpha < 0.6) off = YES;
        } else if ([view isKindOfClass:UIImageView.class] && ![view.superview.accessibilityIdentifier isEqualToString:@"Encore.ImageView"]) {
            UIImageView *icon = (UIImageView *)view;
            if (icon.image && icon.image.renderingMode != UIImageRenderingModeAlwaysTemplate)
                icon.image = [icon.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        }
    });
    ((UITableViewCell *)self).contentView.alpha = off ? 0.4 : 1;
}
%end

%ctor {
    if (!SGRedesignedUI() || !themed()) return;
    %init;
}
