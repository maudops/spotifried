#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/Player/SpeedPitch.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Player.h"

static char kGlassKey, kCloseKey, kMoreKey, kPillKey, kPillViewKey;

static void glassInside(UIViewController *unit, NSArray<NSString *> *identifiers, const void **findKeys) {
    UIView *host = unit.viewIfLoaded;
    if (!host) return;
    NSUInteger found = 0;
    for (NSUInteger i = 0; i < identifiers.count; i++) {
        UIView *button = SGRFindByIdentifier(host, identifiers[i], findKeys[i]);
        if (!button) {
            static NSMutableSet<NSString *> *missing;
            if (!missing) missing = [NSMutableSet set];
            if (![missing containsObject:identifiers[i]]) {
                [missing addObject:identifiers[i]];
                SGLog(@"redesign player: %@ not found in %@, left as Spotify's", identifiers[i], NSStringFromClass(host.class));
            }
            continue;
        }
        SGRGlassInside(button, &kGlassKey, SGRGlassCircleSize);
        if ([identifiers[i] isEqualToString:@"Context menu"]) {
            SGPlayerMenuWatchMoreButton(button);
            SGRPlayerMenuWatchMoreButton(button);
        }
        found++;
    }

    static NSMutableSet<NSString *> *logged;
    if (!logged) logged = [NSMutableSet set];
    NSString *unitName = NSStringFromClass(unit.class);
    if (![logged containsObject:unitName]) {
        [logged addObject:unitName];
        SGLog(@"redesign player: glass inside %lu of %lu buttons in %@", (unsigned long)found, (unsigned long)identifiers.count, unitName);
    }
}


// The header's context line ("Playing from ...") on a glass pill of its own, so it reads over any cover, the
// sharp artwork of the fill background included. The pill sits at the back of the header, behind Spotify's row: the
// label is inside a marquee that clips and fades its edges, which would cut a pill in there.
static const CGFloat kPillPadX = 16, kPillMinHeight = 34, kPillGap = 6;
static const CGFloat kHeaderButton = 48;   // ▼ still measures 0 when the title is laid out
static NSString *const kTitleIdentifier = @"now-playing-navigation-unit-title-label";
static char kTitleFind;

static UILabel *contextLabelIn(UIView *title) {
    __block UILabel *found = nil;
    SGForEachView(title, ^(UIView *view) {
        if (!found && [view isKindOfClass:UILabel.class] && !view.hidden && ((UILabel *)view).text.length) found = (UILabel *)view;
    });
    return found;
}

// Trace `header`: where the context title, its pill and the two buttons sit, in the header's own coordinates,
// with the views from the label up and whether they clip. For sweep #8 (title drawn under the ▼ button).
static void traceHeader(UIView *host, UILabel *label, UIView *box) {
    if (!SGTraceOn(@"header")) return;
    static char kCloseFind, kMoreFind;
    UIView *close = SGRFindByIdentifier(host, @"now-playing-minimize-button", &kCloseFind);
    UIView *more = SGRFindByIdentifier(host, @"Context menu", &kMoreFind);
    NSMutableString *chain = [NSMutableString string];
    for (UIView *v = label.superview; v && v != host; v = v.superview)
        [chain appendFormat:@" < %@%@ %@", NSStringFromClass(v.class), v.clipsToBounds ? @" clips" : @"",
            NSStringFromCGRect([v convertRect:v.bounds toView:host])];
    NSString *line = [NSString stringWithFormat:@"host %@ \"%@\" label %@ font %.0f, pill %@ hidden %d, close %@, more %@;%@",
        NSStringFromCGRect(host.bounds), label.text ?: @"(none)",
        label ? NSStringFromCGRect([label convertRect:label.bounds toView:host]) : @"-", label.font.pointSize,
        box.superview ? NSStringFromCGRect([box convertRect:box.bounds toView:host]) : @"-", box.hidden,
        close ? NSStringFromCGRect([close convertRect:close.bounds toView:host]) : @"-",
        more ? NSStringFromCGRect([more convertRect:more.bounds toView:host]) : @"-", chain];
    static NSString *last;
    if ([line isEqualToString:last]) return;
    last = line;
    SGTrace(@"header", @"%@", line);
}

static void pillBehindContext(UIViewController *unit) {
    UIView *host = unit.viewIfLoaded;
    if (!host || SGRAppleTheme()) return;
    UIView *title = SGRFindByIdentifier(host, kTitleIdentifier, &kTitleFind);
    UILabel *label = title ? contextLabelIn(title) : nil;
    UIView *box = objc_getAssociatedObject(host, &kPillViewKey);
    UIView *close = SGRFindByIdentifier(host, @"now-playing-minimize-button", &kCloseKey);
    UIView *more = SGRFindByIdentifier(host, @"Context menu", &kMoreKey);
    CGRect place = title ? [title convertRect:title.bounds toView:host] : CGRectZero;
    CGFloat room = close && more ? CGRectGetMinX([more convertRect:more.bounds toView:host])
                                   - CGRectGetMinX([close convertRect:close.bounds toView:host])
                                   - MAX(close.bounds.size.width, kHeaderButton) - 2 * kPillGap : 0;
    if (!label || place.size.width < 1 || room < kPillMinHeight) {
        box.hidden = YES;
        traceHeader(host, label, box);
        return;
    }
    if (!box) {
        box = [UIView new];
        box.userInteractionEnabled = NO;
        box.accessibilityElementsHidden = YES;
        objc_setAssociatedObject(host, &kPillViewKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (box.superview != host) [host insertSubview:box atIndex:0];
    CGSize text = label.intrinsicContentSize;
    // A theme's font wider than Spotify's (Terminal's monospace) cut "Daily Mix 3" to "Daily M…": Spotify measured the
    // title in its own font (tree sp1, 2026-12-11: the label 65 pt for 86 pt of text) and doesn't measure again, and a
    // wider label sets its marquee scrolling. So the words shrink to the label's width instead, to 70 % at most.
    if (!label.adjustsFontSizeToFitWidth) {
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.7;
    }
    box.bounds = CGRectMake(0, 0, MIN(ceil(label.bounds.size.width > 1 ? MIN(text.width, label.bounds.size.width) : text.width) + 2 * kPillPadX, room), MAX(kPillMinHeight, ceil(text.height) + 14));
    box.center = CGPointMake(CGRectGetMidX(place), CGRectGetMidY(place));
    box.hidden = NO;
    SGRGlassCapsuleInside(box, &kPillKey, box.bounds.size, NO);
    traceHeader(host, label, box);
}

%hook _TtC20NowPlaying_ModesImpl18HeaderElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    if (SGRAppleTheme()) {
        SGRPlayerAppleHeader(((UIViewController *)self).viewIfLoaded);
        return;
    }
    static const void *keys[] = {&kCloseKey, &kMoreKey};
    glassInside((UIViewController *)self, @[@"now-playing-minimize-button", @"Context menu"], keys);
    pillBehindContext((UIViewController *)self);
}
%end

// The title is sized after the unit's own layout, and again whenever what plays comes from somewhere else.
%hook _TtCO19LegacyUI_ECMCoreKit5Views12MarqueeLabel
- (void)layoutSubviews {
    %orig;
    UIView *title = (UIView *)self;
    for (int i = 0; i < 4 && title && ![title.accessibilityIdentifier isEqualToString:kTitleIdentifier]; i++) title = title.superview;
    if (![title.accessibilityIdentifier isEqualToString:kTitleIdentifier]) return;
    static Class unit;
    if (!unit) unit = NSClassFromString(@"_TtC20NowPlaying_ModesImpl18HeaderElementsUnit");
    for (UIResponder *r = title; r && unit; r = r.nextResponder) {
        if (![r isKindOfClass:unit]) continue;
        pillBehindContext((UIViewController *)r);
        return;
    }
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC20NowPlaying_ModesImpl18HeaderElementsUnit", @"_TtCO19LegacyUI_ECMCoreKit5Views12MarqueeLabel"]);
}
