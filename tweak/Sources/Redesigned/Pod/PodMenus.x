// Pod's sheets that Spotify draws (docs/concepts/ipod/menus.html): each as the song menu's sheet, square and white
// under a band with its name in capitals, rows in Helvetica with a hairline under each and a chevron.
//
// Create (the Create tab, tree of 2026-12-15): sheet-view > CreateMenu_CreateMenuPageImpl.CreateMenuView >
// CreateMenu.ScrollView (r=16, a UIVisualEffectView of dark glass) > ... > CreateMenu.StackView of ListRows
// (Components.UI.CreateMenuItemRow, 64 high, a round icon then the name and a line under it).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGUIMode.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Pod.h"

static UIViewController *controllerOf(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) if ([r isKindOfClass:UIViewController.class]) return (UIViewController *)r;
    return nil;
}

// The band over a sheet: the bars' gradient with the menu's name (screen.html's .band), Black's graphite on Black.
@interface SGRPodSheetBand : UIView
@property (nonatomic, copy) NSString *name;
@end

@implementation SGRPodSheetBand
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.contentMode = UIViewContentModeRedraw;
    self.accessibilityIdentifier = @"SGR.Pod.Band";
    return self;
}
- (void)drawRect:(CGRect)rect {
    BOOL black = SGRPodBlack();
    CGRect r = self.bounds;
    SGRPodGradient(r, black ? SGRPodHex(0x4A4A4E, 1) : SGRPodHex(0xFDFDFD, 1), black ? SGRPodHex(0x1C1C1E, 1) : SGRPodHex(0xC9CDD2, 1));
    [(black ? SGRPodHex(0x000000, 1) : SGRPodHex(0x8E959C, 1)) setFill];
    UIRectFill(CGRectMake(0, 0, r.size.width, 1));
    UIRectFill(CGRectMake(0, r.size.height - 1, r.size.width, 1));
    NSAttributedString *name = [[NSAttributedString alloc] initWithString:self.name ?: @"" attributes:@{NSFontAttributeName: SGRPodFont(13, YES),
        NSForegroundColorAttributeName: black ? SGRPodHex(0xFFFFFF, 1) : SGRPodHex(0x000000, 1), NSKernAttributeName: @1.5}];
    CGSize size = name.size;
    [name drawAtPoint:CGPointMake(round((r.size.width - size.width) / 2), round((r.size.height - size.height) / 2))];
}
@end

static UIView *findIdentified(UIView *root, NSString *identifier) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *child in root.subviews) {
        UIView *found = findIdentified(child, identifier);
        if (found) return found;
    }
    return nil;
}

static void eachView(UIView *root, void (^block)(UIView *)) {
    block(root);
    for (UIView *child in root.subviews) eachView(child, block);
}

// A row of Pod's: its name bold and black, the line under it grey, a hairline at its foot and a chevron at its right.
static void dressRow(UIView *row) {
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    eachView(row, ^(UIView *v) {
        if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length) [labels addObject:(UILabel *)v];
    });
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat ya = [a convertRect:a.bounds toView:row].origin.y, yb = [b convertRect:b.bounds toView:row].origin.y;
        return ya < yb ? NSOrderedAscending : ya > yb ? NSOrderedDescending : NSOrderedSame;
    }];
    [labels enumerateObjectsUsingBlock:^(UILabel *label, NSUInteger i, BOOL *stop) {
        UIFont *font = i == 0 ? SGRPodFont(16, YES) : SGRPodFont(13, NO);
        UIColor *colour = i == 0 ? SGRPodHex(0x000000, 1) : SGRPodHex(0x6B6B6B, 1);
        if (![label.font isEqual:font]) label.font = font;
        if (![label.textColor isEqual:colour]) label.textColor = colour;
    }];
    UIView *line = findIdentified(row, @"SGR.Pod.Line");
    if (!line) {
        line = [UIView new];
        line.accessibilityIdentifier = @"SGR.Pod.Line";
        line.backgroundColor = SGRPodHex(0xD9D9D9, 1);
        line.userInteractionEnabled = NO;
        [row addSubview:line];
    }
    line.frame = CGRectMake(0, row.bounds.size.height + 3.5, row.bounds.size.width, 1);   // midway into the stack's 8 between rows
    if ([row.accessibilityLabel containsString:@"Premium"]) return;   // Jam: Spotify's Premium badge has the right
    UIImageView *chevron = (UIImageView *)findIdentified(row, @"SGR.Pod.Chevron");
    if (!chevron) {
        UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIImageSymbolWeightBold];
        chevron = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right" withConfiguration:config]];
        chevron.accessibilityIdentifier = @"SGR.Pod.Chevron";
        chevron.tintColor = SGRPodHex(0x000000, 1);
        chevron.contentMode = UIViewContentModeCenter;
        chevron.userInteractionEnabled = NO;
        [row addSubview:chevron];
    }
    chevron.frame = CGRectMake(row.bounds.size.width - 34, round((row.bounds.size.height - 20) / 2), 20, 20);
}

// The band, in the sheet's container just over the sheet: the sheet's own height is Spotify's to keep.
static void placeBand(UIView *sheetView, NSString *name) {
    UIView *card = sheetView;
    while (card && ![card isKindOfClass:NSClassFromString(@"UIDropShadowView")]) card = card.superview;
    UIView *container = card.superview;
    if (!container) return;
    static char kBandKey;
    SGRPodSheetBand *band = objc_getAssociatedObject(card, &kBandKey);
    if (!band) {
        band = [SGRPodSheetBand new];
        band.name = name;
        objc_setAssociatedObject(card, &kBandKey, band, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (band.superview != container) [container addSubview:band];
    CGRect frame = card.frame, sheet = [sheetView convertRect:sheetView.bounds toView:container];
    // over the sheet, where there is room; a tall sheet (Devices, Add to playlist) has its grabber's room at its top for it; a short one with no room above
    // (on the wheel's little screen) goes without, it would lie on the first row
    CGFloat y = CGRectGetMinY(sheet) - 30;
    BOOL tall = sheet.size.height > container.bounds.size.height * 0.75;
    band.hidden = y < 0 && !tall;
    CGRect bandFrame = CGRectMake(CGRectGetMinX(frame), y >= 0 ? y : CGRectGetMinY(sheet), frame.size.width, 30);
    if (!CGRectEqualToRect(band.frame, bandFrame)) band.frame = bandFrame;
    band.alpha = card.alpha;
}

%group PodMenus

%hook SGRPodCreateMenuView
- (void)layoutSubviews {
    %orig;
    UIView *me = (UIView *)self;
    UIView *sheetView = me.superview;
    while (sheetView && ![sheetView.accessibilityIdentifier isEqualToString:@"sheet-view"]) sheetView = sheetView.superview;
    SGRSquareSheet(controllerOf(me), sheetView ?: me);
    UIView *scroll = findIdentified(me, @"CreateMenu.ScrollView");
    scroll.layer.cornerRadius = 0;
    scroll.backgroundColor = SGRPodHex(0xFFFFFF, 1);
    eachView(scroll, ^(UIView *v) {
        if ([v isKindOfClass:UIVisualEffectView.class] && v.alpha > 0) v.alpha = 0;   // its dark glass (alpha: Encore stacks crash on hidden)
        if ([v.accessibilityIdentifier isEqualToString:@"Components.UI.CreateMenuItemRow"]) dressRow(v);
    });
    if (sheetView) placeBand(sheetView, @"CREATE");
}
- (void)didMoveToWindow {
    %orig;
    if (!((UIView *)self).window) return;
    dispatch_async(dispatch_get_main_queue(), ^{ [(UIView *)self setNeedsLayout]; });
}
%end

// Devices (Connect_DevicePickerUIImpl.DevicePickerViewController, tree of 2026-12-15): square; ConnectSheet.x draws Pod's
// version of it over Spotify's SwiftUI rows, as it does for the other themes.
%hook SGRPodDevicePicker
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *me = ((UIViewController *)self).viewIfLoaded;
    UIView *sheetView = me.superview;
    while (sheetView && ![sheetView.accessibilityIdentifier isEqualToString:@"sheet-view"]) sheetView = sheetView.superview;
    if (!sheetView) return;
    SGRSquareSheet((UIViewController *)self, sheetView);   // its band and rows: Connect/ConnectSheet.x draws them
}
%end

// The queue (Queue_ViewImpl.QueueViewController in a sheet, tree of 2026-12-15): square, its band, a hairline under
// each song (Queue_ViewImpl.QueueCell); the songs' words are the theme's (@screen queue).
%hook SGRPodQueue
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *me = ((UIViewController *)self).viewIfLoaded;
    UIView *sheetView = me.superview;
    while (sheetView && ![sheetView.accessibilityIdentifier isEqualToString:@"sheet-view"]) sheetView = sheetView.superview;
    if (!sheetView) return;
    SGRSquareSheet((UIViewController *)self, sheetView);
    placeBand(sheetView, @"QUEUE");
    eachView(me, ^(UIView *v) {
        if (![NSStringFromClass(v.class) isEqualToString:@"Queue_ViewImpl.QueueCell"]) return;
        UIView *line = findIdentified(v, @"SGR.Pod.Line");
        if (!line) {
            line = [UIView new];
            line.accessibilityIdentifier = @"SGR.Pod.Line";
            line.backgroundColor = SGRPodHex(0xD9D9D9, 1);
            line.userInteractionEnabled = NO;
            [v addSubview:line];
        }
        line.frame = CGRectMake(0, v.bounds.size.height - 1, v.bounds.size.width, 1);
    });
}
%end

// Spotify sets the container's black again on every pass (trace 2026-12-15: whitened, black on the next), so a white
// pane inside it, under its content, covers it and the black view behind.
static void whitenAddToPlaylist(UIViewController *controller) {
    UIView *container = nil;
    for (UIView *v = controller.viewIfLoaded; v && !container; v = v.superview)
        if ([NSStringFromClass(v.class) hasSuffix:@"ATPContainerView"]) container = v;
    if (!container) for (UIView *v in controller.viewIfLoaded.subviews)
        if ([NSStringFromClass(v.class) hasSuffix:@"ATPContainerView"]) container = v;
    if (!container) { SGTrace(@"pod", @"atp: no container under %@", controller.viewIfLoaded.class); return; }
    UIView *pane = findIdentified(container, @"SGR.Pod.White");
    if (!pane) {
        pane = [[UIView alloc] initWithFrame:container.bounds];
        pane.accessibilityIdentifier = @"SGR.Pod.White";
        pane.backgroundColor = SGRPodHex(0xFFFFFF, 1);   // not UIColor.whiteColor: a light theme turns that into its ink (SGRAccent.x)
        pane.userInteractionEnabled = NO;
        pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    if (pane.superview != container || container.subviews.firstObject != pane) [container insertSubview:pane atIndex:0];
    pane.frame = container.bounds;
}

// Add to playlist (PlaylistCuration_AddToPlaylistImpl.ATPContainerViewController in a sheet, tree of 2026-12-15): its
// container and the view behind it lay black at 0.35 over the white sheet, which went grey; white, square, its band, and
// its Done key Pod's blue.
%hook SGRPodAddToPlaylist
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *me = ((UIViewController *)self).viewIfLoaded;
    UIView *sheetView = me.superview;
    while (sheetView && ![sheetView.accessibilityIdentifier isEqualToString:@"sheet-view"]) sheetView = sheetView.superview;
    if (!sheetView) return;
    SGRSquareSheet((UIViewController *)self, sheetView);
    placeBand(sheetView, @"ADD TO PLAYLIST");
    whitenAddToPlaylist((UIViewController *)self);
    eachView(sheetView, ^(UIView *v) {
        // the fade under Done, from clear to Spotify's black: to Pod's white
        if ([NSStringFromClass(v.class) hasSuffix:@"ATPDoneButtonView"]) {
            NSMutableArray<CALayer *> *layers = [NSMutableArray arrayWithObject:v.layer];
            [layers addObjectsFromArray:v.layer.sublayers ?: @[]];
            for (CALayer *layer in layers) {
                if (![layer isKindOfClass:CAGradientLayer.class]) continue;
                CGColorRef clear = CGColorCreateSRGB(1, 1, 1, 0), white = CGColorCreateSRGB(1, 1, 1, 1);
                NSUInteger n = MAX((NSUInteger)2, ((CAGradientLayer *)layer).colors.count);
                NSMutableArray *colours = [NSMutableArray array];
                for (NSUInteger i = 0; i < n; i++) [colours addObject:(__bridge id)(i == 0 ? clear : white)];
                ((CAGradientLayer *)layer).colors = colours;
                CGColorRelease(clear);
                CGColorRelease(white);
            }
        }
        if ([v.accessibilityIdentifier isEqualToString:@"Components.UI.PrimaryButton"]) {
            v.backgroundColor = SGRPodHighlight(NO);
            v.layer.cornerRadius = 8;
            if ([v isKindOfClass:UIButton.class]) [(UIButton *)v setTitleColor:SGRPodHex(0xFFFFFF, 1) forState:UIControlStateNormal];
        }
    });
}
// the container and its parent go black at the end of Spotify's fade in, after the layout above
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    __weak UIViewController *weak = (UIViewController *)self;
    for (NSNumber *after in @[@0, @0.3, @0.8]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(after.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (weak) whitenAddToPlaylist(weak);
        });
    }
}
%end

// The page Spotify shows once before Devices (Connect_PermissionOnboardingKit, "Allow Spotify to access your local
// network"): black, which Pod's black words vanished on; white like the rest of Pod's screen.
%hook SGRPodNetworkPage
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *me = ((UIViewController *)self).viewIfLoaded;
    eachView(me, ^(UIView *v) {
        CGFloat white = 0, alpha = 0;
        if (v.backgroundColor && [v.backgroundColor getWhite:&white alpha:&alpha] && white < 0.05 && alpha > 0.9) v.backgroundColor = SGRPodHex(0xFFFFFF, 1);
    });
    SGRSquareSheet((UIViewController *)self, me);
}
%end

%end

%ctor {
    if (!SGRedesignedUI() || !SGRPodTheme()) return;
    Class create = objc_getClass("CreateMenu_CreateMenuPageImpl.CreateMenuView");
    Class devices = objc_getClass("Connect_DevicePickerUIImpl.DevicePickerViewController");
    Class network = objc_getClass("Connect_PermissionOnboardingKit.PermissionRequestViewController");
    Class queue = objc_getClass("Queue_ViewImpl.QueueViewController");
    Class add = objc_getClass("PlaylistCuration_AddToPlaylistImpl.ATPContainerViewController");
    if (create && devices && network && queue && add) %init(PodMenus, SGRPodCreateMenuView = create, SGRPodDevicePicker = devices, SGRPodNetworkPage = network, SGRPodQueue = queue, SGRPodAddToPlaylist = add);
    else SGLog(@"pod menus: a class is missing (create %d devices %d network %d queue %d add %d)", !!create, !!devices, !!network, !!queue, !!add);
}
