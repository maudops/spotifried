// Pod (Pod.h): Spotify's window is moved into the player's screen, and a window of the mod's over the whole display
// draws the face around it: the bezel, the screen's title bar and playing strip, and the click wheel. The window has a
// hole where the screen is, so touches there go to Spotify's window under it. Spotify's tab bar and now playing bar
// are still laid out, under the face, below the hole: the wheel and the strip stand in for them.
//
// The wheel (concept, docs/concepts/ipod/index.html): MENU goes back (at a tab's first page it opens the main menu),
// the sides skip, the bottom plays and pauses, the ring scrolls the screen's list a step at a time, the centre picks
// and, held, opens the menu of what is shown.
#import "Redesigned/Kit/SGRCoverMotion.h"
#import <objc/message.h>
#import <execinfo.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import "Core/SGCore.h"
#import "Core/SGSelectedTab.h"
#import "Core/SGThemeOptions.h"
#import "Core/SGUIMode.h"
#import "Headers/SPTPlayer.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Settings/SGPage.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Pod.h"
#import "PodRows.h"
#import "Redesigned/Playlist/Playlist.h"
#import "Redesigned/Player/PlayerDeck.h"
#import <MediaPlayer/MediaPlayer.h>
#import <objc/runtime.h>

BOOL SGRPodTheme(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGRedesignedUI() && [SGThemeNow() isEqualToString:@"Pod"]; });
    return on;
}

BOOL SGRPodBlack(void) {
    static BOOL black;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ black = SGThemeChoice(@"look", 0) == 1; });
    return black;
}

// Made from a CGColor: under a light theme the redesign turns every near-white UIColor made from components, and
// hex(0xFFFFFF), into the theme's ink (SGRAccent.x, SGRLightText), which is right for Spotify's words and not for the
// face (traced 2026-12-12: #FBFBFB came out black).
static UIColor *hexa(uint32_t rgb, CGFloat alpha) {
    CGColorRef cg = CGColorCreateSRGB(((rgb >> 16) & 0xFF) / 255.0, ((rgb >> 8) & 0xFF) / 255.0, (rgb & 0xFF) / 255.0, alpha);
    UIColor *colour = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return colour;
}

static UIColor *hex(uint32_t rgb) {
    return hexa(rgb, 1);
}

BOOL SGRPodScreenOnly(void) {
    static BOOL screen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ screen = SGRPodTheme() && SGThemeChoice(@"device", 0) == 1; });
    return screen;
}

UIColor *SGRPodHighlight(BOOL top) {
    return SGRPodBlack() ? hex(top ? 0xFF6B6B : 0xC8102E) : hex(top ? 0x6FB3F2 : 0x1A6FD1);
}

// From the colours' components: a UIColor's CGColor dies with the UIColor, which ARC may free before the gradient is made
// (the first build's gradients came out black from it).
static CGGradientRef blend(UIColor *from, UIColor *to) {
    CGFloat parts[8] = {0};
    [from getRed:&parts[0] green:&parts[1] blue:&parts[2] alpha:&parts[3]];
    [to getRed:&parts[4] green:&parts[5] blue:&parts[6] alpha:&parts[7]];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColorComponents(space, parts, NULL, 2);
    CGColorSpaceRelease(space);
    return g;
}

static void gradient(CGRect rect, UIColor *top, UIColor *bottom) {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    CGContextClipToRect(c, rect);
    CGGradientRef g = blend(top, bottom);
    CGContextDrawLinearGradient(c, g, CGPointMake(0, CGRectGetMinY(rect)), CGPointMake(0, CGRectGetMaxY(rect)), 0);
    CGGradientRelease(g);
    CGContextRestoreGState(c);
}

static UIFont *helvetica(CGFloat size, BOOL bold) {
    return [UIFont fontWithName:bold ? @"HelveticaNeue-Bold" : @"HelveticaNeue" size:size] ?: [UIFont systemFontOfSize:size weight:bold ? UIFontWeightBold : UIFontWeightRegular];
}

static void podWrite(NSString *text, CGRect box, UIFont *font, UIColor *colour, NSTextAlignment align) {
    if (!text.length) return;
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = align;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    [text drawInRect:box withAttributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: colour, NSParagraphStyleAttributeName: style}];
}

// A line's words as sung by `ms`: those begun in `sung`, the rest in `waiting`. Lines timed only by the line sweep their
// estimated words too while Simulate word timing is on (as Lyrics/SGRKaraokeView.m does); otherwise all of it is sung.
static NSAttributedString *sungWords(SGKaraokeLine *line, NSInteger ms, NSDictionary *attributes, UIColor *sung, UIColor *waiting) {
    NSMutableAttributedString *text = [NSMutableAttributedString new];
    BOOL sweep = line.timing == SGKaraokeTimingWords || (line.timing == SGKaraokeTimingLine && SGFlag(SGKeyLyricsSimulateWords, YES));
    if (!sweep || !line.words.count) {
        NSMutableDictionary *a = [attributes mutableCopy];
        a[NSForegroundColorAttributeName] = sung;
        return [[NSAttributedString alloc] initWithString:SGKaraokeLineText(line) attributes:a];
    }
    for (SGKaraokeWord *word in line.words) {
        NSMutableDictionary *a = [attributes mutableCopy];
        a[NSForegroundColorAttributeName] = word.start <= ms ? sung : waiting;
        if (text.length && !word.joined) [text appendAttributedString:[[NSAttributedString alloc] initWithString:@" " attributes:a]];
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:word.text ?: @"" attributes:a]];
    }
    return text;
}

UIColor *SGRPodHex(uint32_t rgb, CGFloat alpha) { return hexa(rgb, alpha); }
void SGRPodGradient(CGRect rect, UIColor *top, UIColor *bottom) { gradient(rect, top, bottom); }
UIFont *SGRPodFont(CGFloat size, BOOL bold) { return helvetica(size, bold); }
void SGRPodWrite(NSString *text, CGRect box, UIFont *font, UIColor *colour, NSTextAlignment align) { podWrite(text, box, font, colour, align); }

// The concept's glyphs, on a 16 pt grid (docs/concepts/ipod/index.html, G).
static UIBezierPath *glyph(NSString *name, CGRect box) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    if ([name isEqualToString:@"play"]) {
        [p moveToPoint:CGPointMake(3, 1)]; [p addLineToPoint:CGPointMake(15, 8)]; [p addLineToPoint:CGPointMake(3, 15)]; [p closePath];
    } else if ([name isEqualToString:@"pause"]) {
        [p appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(2, 1, 4, 14)]];
        [p appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(10, 1, 4, 14)]];
    } else if ([name isEqualToString:@"prev"]) {
        [p appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(1, 2, 2, 12)]];
        [p moveToPoint:CGPointMake(15, 2)]; [p addLineToPoint:CGPointMake(15, 14)]; [p addLineToPoint:CGPointMake(8, 8)]; [p closePath];
        [p moveToPoint:CGPointMake(9, 2)]; [p addLineToPoint:CGPointMake(9, 14)]; [p addLineToPoint:CGPointMake(2, 8)]; [p closePath];
    } else if ([name isEqualToString:@"next"]) {
        [p appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(13, 2, 2, 12)]];
        [p moveToPoint:CGPointMake(1, 2)]; [p addLineToPoint:CGPointMake(8, 8)]; [p addLineToPoint:CGPointMake(1, 14)]; [p closePath];
        [p moveToPoint:CGPointMake(7, 2)]; [p addLineToPoint:CGPointMake(14, 8)]; [p addLineToPoint:CGPointMake(7, 14)]; [p closePath];
    } else if ([name isEqualToString:@"pp"]) {
        [p moveToPoint:CGPointMake(1, 2)]; [p addLineToPoint:CGPointMake(7, 8)]; [p addLineToPoint:CGPointMake(1, 14)]; [p closePath];
        [p appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(9, 2, 2.5, 12)]];
        [p appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(13, 2, 2.5, 12)]];
    }
    CGFloat k = box.size.width / 16;
    [p applyTransform:CGAffineTransformMake(k, 0, 0, k, box.origin.x, box.origin.y)];
    return p;
}

#pragma mark - Screen's colours and glyphs

// screen.html's --bar, --key, --foot and their Black (graphite) counterparts
static UIColor *barTop(void) { return SGRPodBlack() ? SGRPodHex(0x4A4A4E, 1) : SGRPodHex(0xFDFDFD, 1); }
static UIColor *barFoot(void) { return SGRPodBlack() ? SGRPodHex(0x1C1C1E, 1) : SGRPodHex(0xC9CDD2, 1); }
static UIColor *barLine(void) { return SGRPodBlack() ? SGRPodHex(0x000000, 1) : SGRPodHex(0x8E959C, 1); }
static UIColor *barInk(void) { return SGRPodBlack() ? SGRPodHex(0xFFFFFF, 1) : SGRPodHex(0x000000, 1); }
static UIColor *keyInk(void) { return SGRPodBlack() ? SGRPodHex(0xEEEEEE, 1) : SGRPodHex(0x2B2B2B, 1); }

// The concept's 16-point glyphs (screen.html's G), drawn into `box`.
static UIBezierPath *screenGlyph(NSString *name, CGRect box) {
    static NSDictionary<NSString *, NSArray *> *paths;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // each a list of polygons, points as x,y pairs on the 16 grid; curves left out where a polygon reads the same
        paths = @{
            @"back": @[@[@11,@1, @4,@8, @11,@15, @12.5,@13.5, @7,@8, @12.5,@2.5]],
            @"down": @[@[@1,@5, @8,@12, @15,@5, @13.5,@3.5, @8,@9, @2.5,@3.5]],
            @"more": @[@[@1,@6.5, @4,@6.5, @4,@9.5, @1,@9.5], @[@6.5,@6.5, @9.5,@6.5, @9.5,@9.5, @6.5,@9.5], @[@12,@6.5, @15,@6.5, @15,@9.5, @12,@9.5]],
            @"plus": @[@[@7,@1, @9,@1, @9,@7, @15,@7, @15,@9, @9,@9, @9,@15, @7,@15, @7,@9, @1,@9, @1,@7, @7,@7]],
            @"home": @[@[@8,@1, @15,@7, @15,@15, @10,@15, @10,@10, @6,@10, @6,@15, @1,@15, @1,@7]],
            @"lib": @[@[@1,@1, @4,@1, @4,@15, @1,@15], @[@6,@1, @9,@1, @9,@15, @6,@15], @[@10.5,@2, @13.3,@1.2, @16.3,@14.5, @13.5,@15.2]],
            @"lyr": @[@[@1,@2, @15,@2, @15,@4, @1,@4], @[@1,@6, @11,@6, @11,@8, @1,@8], @[@1,@10, @15,@10, @15,@12, @1,@12], @[@1,@14, @9,@14, @9,@15.5, @1,@15.5]],
            @"queue": @[@[@1,@2, @11,@2, @11,@4, @1,@4], @[@1,@7, @11,@7, @11,@9, @1,@9], @[@1,@12, @7,@12, @7,@14, @1,@14], @[@13,@7, @13,@15, @10,@13]],
            @"dev": @[@[@1,@2, @10,@2, @10,@14, @1,@14, @1,@2, @3,@4, @3,@12, @8,@12, @8,@4, @3,@4], @[@11,@5, @15,@5, @15,@14, @11,@14]],
            @"spk0": @[@[@1,@5, @4,@5, @8,@1, @8,@15, @4,@11, @1,@11]],
        };
    });
    UIBezierPath *p = [UIBezierPath bezierPath];
    CGFloat k = box.size.width / 16;
    if ([name isEqualToString:@"find"]) {
        [p appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 11, 11)]];
        [p appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(3, 3, 7, 7)]];
        UIBezierPath *stem = [UIBezierPath bezierPath];
        [stem moveToPoint:CGPointMake(10.2, 9)]; [stem addLineToPoint:CGPointMake(15, 13.6)];
        [stem addLineToPoint:CGPointMake(13.6, 15)]; [stem addLineToPoint:CGPointMake(9, 10.2)]; [stem closePath];
        [p appendPath:stem];
        p.usesEvenOddFillRule = YES;
    } else if ([name isEqualToString:@"spk"]) {
        p = screenGlyph(@"spk0", CGRectMake(0, 0, 16, 16));
        UIBezierPath *wave = [UIBezierPath bezierPathWithArcCenter:CGPointMake(10, 8) radius:3.5 startAngle:-M_PI_4 * 1.4 endAngle:M_PI_4 * 1.4 clockwise:YES];
        [wave addArcWithCenter:CGPointMake(10, 8) radius:1.6 startAngle:M_PI_4 * 1.4 endAngle:-M_PI_4 * 1.4 clockwise:NO];
        [wave closePath];
        [p appendPath:wave];
        [p applyTransform:CGAffineTransformMake(k, 0, 0, k, box.origin.x, box.origin.y)];
        return p;
    } else {
        for (NSArray<NSNumber *> *poly in paths[name]) {
            for (NSUInteger i = 0; i + 1 < poly.count; i += 2) {
                CGPoint pt = CGPointMake(poly[i].doubleValue, poly[i + 1].doubleValue);
                if (i == 0) [p moveToPoint:pt]; else [p addLineToPoint:pt];
            }
            [p closePath];
        }
        p.usesEvenOddFillRule = [name isEqualToString:@"dev"];
    }
    [p applyTransform:CGAffineTransformMake(k, 0, 0, k, box.origin.x, box.origin.y)];
    return p;
}

// A bevelled key (screen.html's .key and .tkey): `lit` is the chosen one, on the gradient bar's colours.
static void screenKey(CGRect r, CGFloat radius, BOOL lit, BOOL pressed) {
    UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, 0.5, 0.5) cornerRadius:radius];
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    [shape addClip];
    UIColor *top = lit ? SGRPodHighlight(YES) : SGRPodBlack() ? SGRPodHex(0x5A5A5F, 1) : SGRPodHex(0xFFFFFF, 1);
    UIColor *foot = lit ? SGRPodHighlight(NO) : SGRPodBlack() ? SGRPodHex(0x2A2A2D, 1) : SGRPodHex(0xD4D8DC, 1);
    SGRPodGradient(r, pressed ? foot : top, pressed ? top : foot);
    [[UIColor colorWithWhite:1 alpha:lit ? 0.35 : 0.6] setFill];
    UIRectFill(CGRectMake(r.origin.x, r.origin.y + 1, r.size.width, 1));
    CGContextRestoreGState(c);
    shape.lineWidth = 1;
    [(lit ? SGRPodHighlight(NO) : SGRPodBlack() ? SGRPodHex(0x000000, 1) : SGRPodHex(0x9AA0A6, 1)) setStroke];
    [shape stroke];
}

#pragma mark - geometry

// The concept's 390 x 844 phone, scaled to the display's width; a taller display gives its extra height to the screen.
typedef struct {
    CGFloat s;
    CGRect bezel, screen, title, hole, strip, tabs;   // tabs: Screen's alone
    CGPoint centre;
    CGFloat ring, button;
} SGRPodGeometry;

static SGRPodGeometry geometryFor(CGRect bounds, CGFloat safeTop, CGFloat safeBottom) {
    SGRPodGeometry g;
    CGFloat W = bounds.size.width, H = bounds.size.height, s = W / 390.0;
    g.s = s;
    if (SGRPodScreenOnly()) {
        // screen.html: the title bar from the display's top (the status bar on its gradient), 44 under it; the strip 56,
        // the tabs 50 and the home bar's room; the hole all that is between, the whole width; no wheel
        CGFloat top = round(safeTop), tabsH = round(50 * s + safeBottom), stripH = round(56 * s);
        g.screen = bounds;
        g.bezel = CGRectZero;
        g.title = CGRectMake(0, 0, W, top + round(44 * s));
        g.tabs = CGRectMake(0, H - tabsH, W, tabsH);
        g.strip = CGRectMake(0, CGRectGetMinY(g.tabs) - stripH, W, stripH);
        g.hole = CGRectMake(0, CGRectGetMaxY(g.title), W, CGRectGetMinY(g.strip) - CGRectGetMaxY(g.title));
        g.ring = 0;
        g.button = 0;
        g.centre = CGPointMake(-10000, -10000);
        return g;
    }
    g.tabs = CGRectZero;
    CGFloat top = round(MAX(54 * s, safeTop - 4)), below = round(40 * s + 300 * s + 54 * s);
    g.bezel = CGRectMake(round(16 * s), top, round(358 * s), H - top - below);
    g.screen = CGRectInset(g.bezel, round(5 * s), round(5 * s));
    CGFloat titleH = round(26 * s), stripH = round(34 * s);
    g.title = CGRectMake(g.screen.origin.x, g.screen.origin.y, g.screen.size.width, titleH);
    g.strip = CGRectMake(g.screen.origin.x, CGRectGetMaxY(g.screen) - stripH, g.screen.size.width, stripH);
    g.hole = CGRectMake(g.screen.origin.x, CGRectGetMaxY(g.title), g.screen.size.width, CGRectGetMinY(g.strip) - CGRectGetMaxY(g.title));
    g.ring = round(150 * s);
    g.button = round(54 * s);
    g.centre = CGPointMake(round(W / 2), CGRectGetMaxY(g.bezel) + round(40 * s) + g.ring);
    return g;
}

static __weak UIWindow *sg_screen;   // Spotify's main window
static SGRPodGeometry sg_geo;
static BOOL sg_placed;
static CGFloat sg_under = 113;   // how much of Spotify's window lies under the face, below the hole: its two bars

// Screen: a sheet is up (not the player, which Pod draws over), so Spotify's window reaches the display's foot and the
// strip and tabs step aside: a sheet's foot (Devices' Continue, the player menu) lay under them out of reach.
static BOOL sg_sheetUp;

static CGRect screenWindowFrame(void) {
    CGRect hole = sg_geo.hole;
    // Screen: to the display's foot; the wheel: the hole alone, so the sheet's foot is on the little screen, not behind
    // the strip and the wheel (Spotify's bars, under the sheet, are not missed)
    if (sg_sheetUp) return SGRPodScreenOnly() ? CGRectMake(hole.origin.x, hole.origin.y, hole.size.width, CGRectGetMaxY(sg_geo.screen) - hole.origin.y) : hole;
    return CGRectMake(hole.origin.x, hole.origin.y, hole.size.width, hole.size.height + sg_under);
}

#pragma mark - Spotify's screen

static BOOL shown(UIView *view, UIView *within);

static UIViewController *topPresented(void) {
    UIViewController *top = sg_screen.rootViewController;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    return top;
}

static BOOL presenting(void) {
    UIViewController *top = topPresented();
    return top && top != sg_screen.rootViewController;
}

// The view of Spotify's window in the middle of what the hole shows.
static UIView *viewInHole(void) {
    UIWindow *w = sg_screen;
    if (!w) return nil;
    CGPoint p = CGPointMake(w.bounds.size.width / 2, sg_geo.hole.size.height / 2);
    return [w hitTest:p withEvent:nil];
}

static UIViewController *controllerOf(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) if ([r isKindOfClass:UIViewController.class]) return (UIViewController *)r;
    return nil;
}

// The page shown: the player or a sheet when one is up, or else the top of the open tab's stack.
static UIViewController *frontController(void) {
    if (presenting()) return topPresented();
    UIViewController *c = controllerOf(viewInHole());
    UINavigationController *nav = nil;
    for (UIViewController *up = c; up && !nav; up = up.parentViewController) {
        if ([up isKindOfClass:UINavigationController.class]) nav = (UINavigationController *)up;
        else if (up.navigationController) nav = up.navigationController;
    }
    return nav.topViewController ?: c;
}

static UINavigationController *frontNavigation(void) {
    for (UIViewController *c = controllerOf(viewInHole()); c; c = c.parentViewController) {
        if ([c isKindOfClass:UINavigationController.class]) return (UINavigationController *)c;
        if (c.navigationController) return c.navigationController;
    }
    return nil;
}

static BOOL scrollsDown(UIView *v) {
    if (![v isKindOfClass:UIScrollView.class] || [v isKindOfClass:UITextView.class]) return NO;
    UIScrollView *list = (UIScrollView *)v;
    // Pod's own settings list (App/Themes/ThemePod.m) is the ring's however short it is
    if ([list.accessibilityIdentifier isEqualToString:@"Pod.List"]) return YES;
    return list.scrollEnabled && list.contentSize.height > list.bounds.size.height - list.adjustedContentInset.top - list.adjustedContentInset.bottom + 1;
}

static UIViewController *frontController(void);

// The list the ring turns: the first scroll view up from the middle of the hole that scrolls down, or else (a page whose
// header sits over its list, the playlist's) the page's biggest one in the hole.
static UIScrollView *frontList(void) {
    for (UIView *v = viewInHole(); v; v = v.superview) if (scrollsDown(v)) return (UIScrollView *)v;
    UIView *page = frontController().viewIfLoaded ?: sg_screen;
    __block UIScrollView *best = nil;
    __block CGFloat most = 0;
    CGRect hole = CGRectMake(0, 0, sg_screen.bounds.size.width, sg_geo.hole.size.height);
    SGForEachView(page, ^(UIView *v) {
        if (!scrollsDown(v) || !v.window || v.hidden || v.alpha < 0.05) return;
        CGRect seen = CGRectIntersection([v convertRect:v.bounds toView:nil], hole);
        CGFloat area = CGRectIsNull(seen) ? 0 : seen.size.width * seen.size.height;
        if (area > most) { most = area; best = (UIScrollView *)v; }
    });
    return best;
}

static UIView *findView(UIView *root, BOOL (^test)(UIView *)) {
    __block UIView *found = nil;
    SGForEachView(root, ^(UIView *v) {
        if (!found && test(v)) found = v;
    });
    return found;
}

// A playlist's song: a cell of an FTP list holding an Encore.ListRow.
static BOOL isSongCell(UIView *row) {
    if (![row isKindOfClass:UICollectionViewCell.class]) return NO;
    UIView *up = row.superview;
    while (up && ![up isKindOfClass:UICollectionView.class]) up = up.superview;
    if (![NSStringFromClass([(UICollectionView *)up delegate].class) containsString:@"FTP"]) return NO;
    return findView(row, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"Encore.ListRow"]; }) != nil;
}

// " Target action;" for each target of a recognizer, for traces.
static NSString *recognizerTargets(UIGestureRecognizer *recognizer) {
    NSMutableString *out = [NSMutableString string];
    Ivar targetsIvar = class_getInstanceVariable(UIGestureRecognizer.class, "_targets");
    if (!targetsIvar) return @" (no _targets)";
    for (id pair in object_getIvar(recognizer, targetsIvar)) {
        Ivar targetIvar = class_getInstanceVariable([pair class], "_target"), actionIvar = class_getInstanceVariable([pair class], "_action");
        if (!targetIvar || !actionIvar) continue;
        id target = object_getIvar(pair, targetIvar);
        SEL action = *(SEL *)((char *)(__bridge void *)pair + ivar_getOffset(actionIvar));
        [out appendFormat:@" %@ %@;", [target class], action ? NSStringFromSelector(action) : @"-"];
    }
    return out.length ? out : @" nothing";
}

// A finger's tap, made the way the phone driver makes one (Diagnostics/Driver.m): a UITouch carrying the IOHIDEvent
// UIKit's gesture recognizers read, sent through -[UIApplication sendEvent:]. A playlist's song plays only from a
// finger's road (0.102.12 test: the driver's tap on "Tired Of Counting" played it, through a gesture recognizer in
// Spotify, while the centre's select reached the same delegate and played nothing).
@interface UITouch (SGRPod)
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)setPhase:(UITouchPhase)phase;
- (void)setTimestamp:(NSTimeInterval)timestamp;
- (void)setTapCount:(NSUInteger)count;
- (void)_setLocationInWindow:(CGPoint)location resetPrevious:(BOOL)reset;
- (void)_setIsFirstTouchForView:(BOOL)first;
- (void)_setHidEvent:(void *)event;
- (void)setGestureView:(UIView *)view;
@end
@interface UIEvent (SGRPod)
- (void)_clearTouches;
- (void)_addTouch:(UITouch *)touch forDelayedDelivery:(BOOL)delayed;
- (void)_setHIDEvent:(void *)event;
@end
@interface UIApplication (SGRPod)
- (UIEvent *)_touchesEvent;
@end

// YES while the centre's tap is down: the list reports tracking then, and follow cleared the bar off the song (owner 2026-12-12)
static BOOL sgr_centreTouch;
typedef void *SGRHIDRef;
static SGRHIDRef (*sgr_digitizer)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, Boolean, Boolean, uint32_t);
static SGRHIDRef (*sgr_finger)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, double, double, double, double, double, double, double, double, double, double, Boolean, Boolean, uint32_t);
static void (*sgr_append)(SGRHIDRef, SGRHIDRef, uint32_t);
static void (*sgr_setInt)(SGRHIDRef, uint32_t, long);

static void sendTouch(UITouch *touch) {
    uint64_t now = mach_absolute_time();
    BOOL down = touch.phase != UITouchPhaseEnded;
    CGPoint at = [touch locationInView:touch.window];
    SGRHIDRef hand = sgr_digitizer(kCFAllocatorDefault, now, 3, 0, 0, 1 << 1, 0, 0, 0, 0, 0, 0, 0, 1, 0);
    sgr_setInt(hand, (11 << 16) + 25, 1);
    SGRHIDRef finger = sgr_finger(kCFAllocatorDefault, now, 1, 2, (1 << 0) | (1 << 1), at.x, at.y, 0, 0, 0, 5, 5, 1, 1, 1, down, down, 0);
    sgr_setInt(finger, (11 << 16) + 25, 1);
    sgr_append(hand, finger, 0);
    CFRelease(finger);
    [touch _setHidEvent:hand];
    UIEvent *event = [UIApplication.sharedApplication _touchesEvent];
    [event _clearTouches];
    [event _setHIDEvent:hand];
    [event _addTouch:touch forDelayedDelivery:NO];
    CFRelease(hand);
    [UIApplication.sharedApplication sendEvent:event];
}

// Taps the middle of `view` in its own window; NO when this iOS lacks what it takes.
static BOOL fingerTap(UIView *view) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sgr_digitizer = dlsym(RTLD_DEFAULT, "IOHIDEventCreateDigitizerEvent");
        sgr_finger = dlsym(RTLD_DEFAULT, "IOHIDEventCreateDigitizerFingerEventWithQuality");
        sgr_append = dlsym(RTLD_DEFAULT, "IOHIDEventAppendEvent");
        sgr_setInt = dlsym(RTLD_DEFAULT, "IOHIDEventSetIntegerValue");
    });
    UIWindow *w = view.window;
    if (!w || !sgr_digitizer || !sgr_finger || !sgr_append || !sgr_setInt || ![UIApplication.sharedApplication respondsToSelector:@selector(_touchesEvent)] ||
        ![UITouch instancesRespondToSelector:@selector(_setHidEvent:)]) return NO;
    CGPoint at = [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds)) toView:w];
    UIView *hit = [w hitTest:at withEvent:nil];
    if (!hit) return NO;
    UITouch *touch = [UITouch new];
    [touch setWindow:w];
    [touch _setLocationInWindow:at resetPrevious:YES];
    [touch setView:hit];
    if ([touch respondsToSelector:@selector(setGestureView:)]) [touch setGestureView:hit];
    [touch setPhase:UITouchPhaseBegan];
    [touch _setIsFirstTouchForView:YES];
    [touch setTapCount:1];
    [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
    sgr_centreTouch = YES;
    sendTouch(touch);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.06 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [touch setTimestamp:NSProcessInfo.processInfo.systemUptime];
        [touch setPhase:UITouchPhaseEnded];
        sendTouch(touch);
        sgr_centreTouch = NO;
    });
    SGTrace(@"pod", @"centre: a finger's tap on %@", hit.class);
    return YES;
}

// Trace only: whether a finger's tap on a song reaches the playlist delegate's select, to tell the centre's road from
// the finger's (pod channel).
static IMP sg_ftpSelect;
// The top frames of the stack, as image+offset (Spotify's Swift has no symbols), to compare the finger's road with ours.
static NSString *stackTop(void) {
    void *frames[14];
    int n = backtrace(frames, 14);
    NSMutableString *out = [NSMutableString string];
    for (int i = 2; i < n; i++) {
        Dl_info info;
        if (dladdr(frames[i], &info) && info.dli_fname) {
            const char *slash = strrchr(info.dli_fname, '/');
            [out appendFormat:@" %s+0x%lx", slash ? slash + 1 : info.dli_fname, (unsigned long)((char *)frames[i] - (char *)info.dli_fbase)];
            if (info.dli_sname) [out appendFormat:@"(%s)", info.dli_sname];
        }
    }
    return out;
}

static void tracedFTPSelect(id self, SEL _cmd, UICollectionView *list, NSIndexPath *path) {
    UICollectionViewCell *cell = [list cellForItemAtIndexPath:path];
    // 0.102.9's log: a finger's tap and the centre both reach this select with the same path, and only the finger's
    // plays; what differs around the call
    SGTrace(@"pod", @"playlist delegate: select %@ reached; cell highlighted %d selected %d; list tracking %d dragging %d decelerating %d; selected %@; stack%@",
            path, cell.highlighted, cell.selected, list.tracking, list.dragging, list.decelerating, list.indexPathsForSelectedItems, stackTop());
    ((void (*)(id, SEL, id, id))sg_ftpSelect)(self, _cmd, list, path);
}

static void traceFTPSelect(void) {
    Class delegate = NSClassFromString(@"ListUXPlatform_FreeTierPlaylistImpl.FTPCollectionViewDelegate");
    SEL sel = @selector(collectionView:didSelectItemAtIndexPath:);
    Method m = delegate ? class_getInstanceMethod(delegate, sel) : NULL;
    if (!m) {
        SGTrace(@"pod", @"playlist delegate: %@ has no select to watch", delegate ? @"its class" : @"no class");
        return;
    }
    sg_ftpSelect = method_getImplementation(m);
    if (!class_addMethod(delegate, sel, (IMP)tracedFTPSelect, method_getTypeEncoding(m))) method_setImplementation(m, (IMP)tracedFTPSelect);
    // the song cell's own highlight (ElementCollectionViewCell has setHighlighted: and onHighlight, 9.1.90 binary):
    // whether a finger's tap lights it before the select
    Class cellClass = NSClassFromString(@"ListUXPlatform_FreeTierPlaylistImpl.ElementCollectionViewCell");
    Method h = cellClass ? class_getInstanceMethod(cellClass, @selector(setHighlighted:)) : NULL;
    if (h) {
        __block IMP old = method_getImplementation(h);
        IMP traced = imp_implementationWithBlock(^(UICollectionViewCell *cell, BOOL on) {
            if (cell.highlighted != on) SGTrace(@"pod", @"playlist cell: highlight %d", on);
            ((void (*)(id, SEL, BOOL))old)(cell, @selector(setHighlighted:), on);
        });
        method_setImplementation(h, traced);
    }
}

static void tapView(UIView *view) {
    if (!view) return;
    // a control with targets first: an album song's ⋯ (EncoreButton) also carries the system's selection tap recognizer,
    // which was fired instead and the menu never opened (driver, 2026-12-15: allControlEvents 64, one target)
    if ([view isKindOfClass:UIControl.class] && ((UIControl *)view).allTargets.count) {
        [(UIControl *)view sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }
    if (SGRFireTapRecognizers(view)) return;
    if ([view isKindOfClass:UIControl.class]) {
        [(UIControl *)view sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }
    if (![view accessibilityActivate]) SGTrace(@"pod", @"no way to tap %@", view.class);
}

static NSString *tabName(NSString *identifier) {
    return [identifier hasPrefix:@"TabBar.Item."] ? [identifier substringFromIndex:12] : nil;
}

static void openTab(NSString *name) {
    NSString *identifier = [@"TabBar.Item." stringByAppendingString:name];
    UIView *item = findView(sg_screen, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:identifier]; });
    SGTrace(@"pod", @"tab %@: %@", name, item ? NSStringFromClass(item.class) : @"not found");
    tapView(item);
}

// Spotify's pages draw their names: the biggest words near the top, not a heading in capitals.
static NSString *biggestWords(UIView *root) {
    __block UILabel *biggest = nil;
    SGForEachView(root, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || !((UILabel *)v).text.length || !v.window || !shown(v, nil)) return;
        NSString *text = ((UILabel *)v).text;
        if ([text isEqualToString:text.uppercaseString] && ![text isEqualToString:text.lowercaseString]) return;
        CGRect f = [v convertRect:v.bounds toView:nil];
        if (CGRectGetMinY(f) < -400 || CGRectGetMinY(f) > sg_geo.hole.size.height) return;
        if (!biggest || ((UILabel *)v).font.pointSize > biggest.font.pointSize + 0.5) biggest = (UILabel *)v;
    });
    return biggest.font.pointSize >= 15 ? biggest.text : nil;
}

// What the title bar says: the page's name, the tab's when the page has none.
static NSString *screenTitleNow(void) {
    if (presenting()) {
        NSString *name = NSStringFromClass(topPresented().class);
        if ([name rangeOfString:@"NowPlaying"].location != NSNotFound || [name rangeOfString:@"Player"].location != NSNotFound) return @"Now Playing";
        if (topPresented().title.length) return topPresented().title;
        NSString *named = biggestWords(topPresented().viewIfLoaded);   // a song's menu: the song
        return named ?: @"Music";
    }
    UINavigationController *nav = frontNavigation();
    if (nav.viewControllers.count > 1) {
        UIViewController *top = nav.topViewController;
        NSString *title = top.navigationItem.title.length ? top.navigationItem.title : top.title;
        if (title.length) return title;
        UIView *page = top.viewIfLoaded;
        for (int depth = 0; page && depth < 4; depth++, page = page.subviews.firstObject)
            if ([page.accessibilityIdentifier isEqualToString:@"SearchUIContainerViewController.view"]) return @"Search";   // not its first suggestion
        NSString *band = SGRPodPageTitle(top.viewIfLoaded);   // a playlist: the name in Pod's band, not its first song
        if (band.length) return band;
        NSString *named = biggestWords(top.viewIfLoaded);
        if (named) return named;
    }
    return tabName(SGSelectedTabItemID(sg_screen)) ?: @"Music";
}

// The title, worked out again when the front page changes and otherwise at most every two seconds (a name loads late):
// the walk for the biggest words costs a few milliseconds a page.
static NSString *screenTitle(void) {
    static __weak id key;
    static NSString *title;
    static CFTimeInterval at;
    id now = presenting() ? topPresented() : frontController();
    CFTimeInterval t = CACurrentMediaTime();
    if (now == key && title && t - at < 2) return title;
    key = now;
    at = t;
    CFTimeInterval start = CACurrentMediaTime();
    title = screenTitleNow();
    CFTimeInterval cost = (CACurrentMediaTime() - start) * 1000;
    if (cost > 3) SGTrace(@"pod", @"title \"%@\" took %.1f ms", title, cost);
    return title;
}

// Spotify's player, as a tap on the now playing bar under the face opens it: the redesign's own way first, else the
// biggest view on the bar with a tap recognizer, never a control nor anything inside one (its play button).
static void openPlayer(void) {
    // the card (id SPTNowPlayingBar in the tree of 2026-12-12) and the few views around it
    UIView *bar = findView(sg_screen, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"SPTNowPlayingBar"]; });
    UIView *top = bar;
    for (int i = 0; i < 4 && top.superview; i++) top = top.superview;
    __block UIView *best = nil;
    SGForEachView(top, ^(UIView *v) {
        BOOL tap = NO;
        for (UIGestureRecognizer *g in v.gestureRecognizers) if ([g isKindOfClass:UITapGestureRecognizer.class] && g.enabled) tap = YES;
        if (!tap) return;
        for (UIView *up = v; up && up != top.superview; up = up.superview) if ([up isKindOfClass:UIControl.class]) return;
        NSString *label = v.accessibilityLabel.lowercaseString;
        if ([label containsString:@"play"] || [label containsString:@"pause"]) return;
        if (!best || v.bounds.size.width * v.bounds.size.height > best.bounds.size.width * best.bounds.size.height) best = v;
    });
    SGTrace(@"pod", @"open the player: bar %@, tap on %@", bar ? NSStringFromClass(bar.class) : @"not found", best ? NSStringFromClass(best.class) : @"nothing");
    if (best) SGRFireTapRecognizers(best);
    else SGROpenPlayer();
}

#pragma mark - the face

@interface SGRPodFace : UIView
@property (nonatomic) BOOL menuShown;
@property (nonatomic) NSInteger menuRow;
@property (nonatomic, readonly) BOOL playerShown;
- (UIImage *)playerPicture:(CGRect *)frame;
- (void)tick;
- (void)tickSoon;
- (void)drawMenu;
@end

@interface SGRPodWindow : UIWindow
@property (nonatomic, weak) SGRPodFace *face;
@end

@implementation SGRPodWindow
// Never the key window: what looks for the top controller through the key window (SGTopController: Mod Settings, its
// pages and sheets) would find Pod's face and open there, over the hole, where Pod lets every touch through to Spotify's
// window: Settings drawn and not pressable (owner, 2026-12-12). The keyboard stays Spotify's too.
- (BOOL)canBecomeKeyWindow {
    return NO;
}
// The hole is Spotify's, except while the main menu is drawn in it.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.face.menuShown && !self.face.playerShown && CGRectContainsPoint(sg_geo.hole, point)) return nil;
    if (sg_sheetUp && SGRPodScreenOnly() && point.y >= sg_geo.hole.origin.y) return nil;
    return [super hitTest:point withEvent:event];
}
@end

@interface SGRPodRoot : UIViewController
@end

@implementation SGRPodRoot
- (UIStatusBarStyle)preferredStatusBarStyle {
    return SGRPodBlack() ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}
@end

static NSArray<NSString *> *kMenu(void) {
    return @[@"Home", @"Search", @"Your Library", @"Create", @"Settings", @"Now Playing"];
}

#pragma mark - the cursor

// A scroll view that moves: Home's shortcuts are a grid that does not, inside the list that does.
static BOOL scrolls(UIView *v) {
    if (![v isKindOfClass:UIScrollView.class]) return NO;
    UIScrollView *list = (UIScrollView *)v;
    return list.scrollEnabled && (list.contentSize.width > list.bounds.size.width + 1 || list.contentSize.height > list.bounds.size.height + 1);
}

// The rows the ring steps through: the list's own cells (not a shelf's, nor a cell holding a shelf), in reading order.
static NSArray<UIView *> *rowsOf(UIScrollView *list, BOOL trace) {
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    SGForEachView(list, ^(UIView *v) {
        // the Library's rows are YourLibrarySwipeableCollectionViewCellContainer, no cell (out/phone-tools/qlib.tree:122): a view
        // straight in the list with Pod's row laid over it is one
        BOOL skinned = v.superview == list && SGRPodSkinOf(v) != v && ![NSStringFromClass(v.class) hasPrefix:@"SGR"];
        if (![v isKindOfClass:UICollectionViewCell.class] && ![v isKindOfClass:UITableViewCell.class] && !skinned) return;
        // a cover of Pod's cover flow (Home's shelves) is stepped through where it stands, inside its shelf
        if (SGRPodIsFlowCard(v)) {
            if (!v.hidden && v.window) [rows addObject:v];
            return;
        }
        if (v.hidden || v.alpha < 0.05 || v.bounds.size.height < 28 || v.bounds.size.height > 170 || v.bounds.size.width < 100) return;
        // the list itself counts though its content is hardly taller than it (the Library's, under its insets)
        // A scroll view as tall as the page between them is no shelf but a pager (an album's tabs, PCFFTabLayout: trace of
        // 2026-12-15, "turn 1: no rows in UIScrollView ... content 821", every song dropped); a row in a page it has
        // off to the side is not on the screen
        UIView *owner = v.superview;
        while (owner && owner != list && !(scrolls(owner) && owner.bounds.size.height < list.bounds.size.height * 0.8)) owner = owner.superview;
        if (owner != list) return;
        CGRect seen = [v convertRect:v.bounds toView:nil];
        if (CGRectGetMaxX(seen) <= 1 || CGRectGetMinX(seen) >= sg_screen.bounds.size.width - 1) return;
        // a shelf's heading is no row of the list (a click-wheel player steps over its section headings)
        if ([v isKindOfClass:UICollectionViewCell.class]) {
            UIView *content = ((UICollectionViewCell *)v).contentView;
            if ([NSStringFromClass(object_getClass(content)) containsString:@"HeadingProps"]
                || [NSStringFromClass(object_getClass(content.subviews.firstObject)) containsString:@"HeadingProps"]) return;
        }
        // nor a placeholder Spotify shows while songs load (Components.UI.RetrievalRowLoadingElementUI, 64 tall, nothing in
        // it: out/phone-tools/k2.tree:25): the bar stopped on it, an empty blue square, while scrolling k (owner, 2026-12-12)
        __block BOOL shelf = NO, loading = NO;
        SGForEachView(v, ^(UIView *inside) {
            if (!shelf && inside != v && scrolls(inside)) shelf = YES;
            if (!loading && [inside.accessibilityIdentifier containsString:@"RowLoading"]) loading = YES;
        });
        if (shelf || loading) return;
        // nor a cell the list no longer shows (one going out, or kept for reuse with its words cleared): the trace of
        // 0.102.5 had a nameless ElementCollectionViewCell 1 pt from each song of k (the empty blue bar while scrolling)
        // and a nameless cell under each of Home's shortcuts (the first notch stayed on the first shortcut)
        UIView *own = v.superview;
        while (own && ![own isKindOfClass:UICollectionView.class]) own = own.superview;
        if (own && [v isKindOfClass:UICollectionViewCell.class] && ![((UICollectionView *)own).visibleCells containsObject:(UICollectionViewCell *)v]) {
            if (trace) SGTrace(@"pod", @"rows: not shown by its list, %@ at %.0f", v.class, [v convertPoint:CGPointZero toView:list].y);
            return;
        }
        // nor one Pod took out (the find-and-sort bar: PodPages.x sets it to alpha 0 and no touches, and Spotify's sticky
        // layout puts the alpha back; trace of 0.102.6: "centre: song 1-0, in it: ...ElevatedContentProxyView", the empty
        // bar 1 pt over each song of k)
        if (!v.userInteractionEnabled) {
            if (trace) SGTrace(@"pod", @"rows: takes no touches, %@ at %.0f", v.class, [v convertPoint:CGPointZero toView:list].y);
            return;
        }
        if (!shown(v, list)) {
            if (trace) SGTrace(@"pod", @"rows: under a hidden view, %@ at %.0f", v.class, [v convertPoint:CGPointZero toView:list].y);
            return;
        }
        [rows addObject:v];
    });
    // a row inside another is one row: the one Pod drew on (else the inner one)
    NSMutableSet<UIView *> *twins = [NSMutableSet set];
    for (UIView *a in rows) for (UIView *b in rows) {
        if (a == b || ![b isDescendantOfView:a]) continue;
        [twins addObject:SGRPodSkinOf(a) != a && SGRPodSkinOf(b) == b ? b : a];
    }
    if (twins.count) {
        if (trace) for (UIView *t in twins) SGTrace(@"pod", @"rows: a twin, %@ at %.0f", t.class, [t convertPoint:CGPointZero toView:list].y);
        [rows removeObjectsInArray:twins.allObjects];
    }
    // Pod's own rows on the page (the Library's categories, a playlist's Shuffle and Play), in reading order with the cells
    UIView *scope = list.superview.superview ?: list.superview;
    if ([list isKindOfClass:UICollectionView.class]) [rows addObjectsFromArray:SGRPodTapRowsIn(SGRPlaylistPageOf(list) ?: scope)];
    [rows sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGRect fa = [a convertRect:a.bounds toView:list], fb = [b convertRect:b.bounds toView:list];
        if (fabs(fa.origin.y - fb.origin.y) > 4) return fa.origin.y < fb.origin.y ? NSOrderedAscending : NSOrderedDescending;
        return fa.origin.x < fb.origin.x ? NSOrderedAscending : fa.origin.x > fb.origin.x ? NSOrderedDescending : NSOrderedSame;
    }];
    return rows;
}

// A view of Spotify's window in the display's (and the face's) coordinates.
static CGRect onDisplay(UIView *view) {
    CGRect inWindow = [view convertRect:view.bounds toView:nil];
    return CGRectOffset(inWindow, sg_screen.frame.origin.x, sg_screen.frame.origin.y);
}

static BOOL shown(UIView *view, UIView *within) {
    for (UIView *v = view; v && v != within; v = v.superview) if (v.hidden || v.alpha < 0.05) return NO;
    return YES;
}

// The highlight bar over the row the ring is on, with the row's covers and words drawn again on it in white.
@interface SGRPodCursor : UIView
@property (nonatomic, weak) UIView *row;
@end

@implementation SGRPodCursor
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.userInteractionEnabled = NO;
    self.hidden = YES;
    return self;
}
- (void)drawRect:(CGRect)rect {
    UIView *row = self.row;
    if (row && SGRPodDrawRowHighlighted(row, self.bounds)) return;   // Pod's own rows and keys draw their highlight (a key is round, not the bar's square)
    gradient(self.bounds, SGRPodHighlight(YES), SGRPodHighlight(NO));
    if (!row) return;
    UIColor *white = hex(0xFFFFFF);
    CGContextRef c = UIGraphicsGetCurrentContext();
    SGForEachView(row, ^(UIView *v) {
        if (!shown(v, row)) return;
        CGRect f = [v convertRect:v.bounds toView:row];
        if ([v isKindOfClass:UIImageView.class]) {
            UIImage *image = ((UIImageView *)v).image;
            if (!image || f.size.width < 12) return;
            if (image.renderingMode == UIImageRenderingModeAlwaysTemplate || image.isSymbolImage) {
                [[image imageWithTintColor:white renderingMode:UIImageRenderingModeAlwaysOriginal] drawInRect:f];
                return;
            }
            CGContextSaveGState(c);
            [[UIBezierPath bezierPathWithRoundedRect:f cornerRadius:v.layer.cornerRadius] addClip];
            CGFloat scale = MAX(f.size.width / MAX(1, image.size.width), f.size.height / MAX(1, image.size.height));
            CGSize size = CGSizeMake(image.size.width * scale, image.size.height * scale);
            [image drawInRect:CGRectMake(CGRectGetMidX(f) - size.width / 2, CGRectGetMidY(f) - size.height / 2, size.width, size.height)];
            CGContextRestoreGState(c);
        } else if ([v isKindOfClass:UILabel.class]) {
            UILabel *label = (UILabel *)v;
            if (!label.text.length) return;
            NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
            style.alignment = label.textAlignment;
            style.lineBreakMode = label.numberOfLines == 1 ? NSLineBreakByTruncatingTail : NSLineBreakByWordWrapping;
            NSDictionary *words = @{NSFontAttributeName: label.font, NSForegroundColorAttributeName: white, NSParagraphStyleAttributeName: style};
            NSStringDrawingOptions how = NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine;
            CGFloat high = MIN(f.size.height, ceil([label.text boundingRectWithSize:CGSizeMake(f.size.width, f.size.height) options:how attributes:words context:nil].size.height));
            [label.text drawWithRect:CGRectMake(f.origin.x, CGRectGetMidY(f) - high / 2, f.size.width, high) options:how attributes:words context:nil];
        }
    });
}
@end

#pragma mark - Now Playing

static NSString *clockText(double seconds) {
    long secs = isfinite(seconds) ? MAX(0, (long)seconds) : 0;
    return [NSString stringWithFormat:@"%ld:%02ld", secs / 60, secs % 60];
}

static UIBezierPath *shuffleGlyph(CGRect box) {
    // the concept's shuffle (G.shuf), on its 16 pt grid
    UIBezierPath *p = [UIBezierPath bezierPath];
    CGPoint pts[] = {{1,4},{4,4},{10,12},{13,12},{13,10},{16,13},{13,16},{13,14},{9,14},{3,6},{1,6}};
    [p moveToPoint:pts[0]];
    for (int i = 1; i < 11; i++) [p addLineToPoint:pts[i]];
    [p closePath];
    CGPoint up[] = {{10,4},{13,4},{13,2},{16,5},{13,8},{13,6},{11,6},{9.5,8},{8.3,6.4}};
    [p moveToPoint:up[0]];
    for (int i = 1; i < 9; i++) [p addLineToPoint:up[i]];
    [p closePath];
    CGPoint low[] = {{1,12},{3,12},{5,9.4},{6.2,11},{4,14},{1,14}};
    [p moveToPoint:low[0]];
    for (int i = 1; i < 6; i++) [p addLineToPoint:low[i]];
    [p closePath];
    CGFloat k = box.size.width / 16;
    [p applyTransform:CGAffineTransformMake(k, 0, 0, k, box.origin.x, box.origin.y)];
    return p;
}

static UIBezierPath *repeatGlyph(CGRect box) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    CGPoint a[] = {{4,3},{12,3},{12,1},{15,4},{12,7},{12,5},{5,5},{5,8},{3,8},{3,4}};
    [p moveToPoint:a[0]];
    for (int i = 1; i < 10; i++) [p addLineToPoint:a[i]];
    [p closePath];
    CGPoint b[] = {{12,13},{4,13},{4,15},{1,12},{4,9},{4,11},{11,11},{11,8},{13,8},{13,12}};
    [p moveToPoint:b[0]];
    for (int i = 1; i < 10; i++) [p addLineToPoint:b[i]];
    [p closePath];
    CGFloat k = box.size.width / 16;
    [p applyTransform:CGAffineTransformMake(k, 0, 0, k, box.origin.x, box.origin.y)];
    return p;
}

typedef NS_ENUM(NSInteger, SGRPodPlayerMode) { SGRPodPlayerVolume, SGRPodPlayerScrub, SGRPodPlayerLyrics };

// The concept's Now Playing (S.player) and, the centre pressed twice, its Lyrics (S.lyrics): drawn over Spotify's player,
// which stays open under it.
@interface SGRPodNowPlaying : UIView
@property (nonatomic) SGRPodPlayerMode mode;
@property (nonatomic) CFTimeInterval volumeUntil;
@property (nonatomic) CGFloat seeking;   // the share a drag on the bar will seek to; below 0 when none
@property (nonatomic, copy) NSString *pressedKey;   // Screen: the key under a finger
- (CGRect)keyRect:(NSString *)name;
- (NSString *)keyAt:(CGPoint)p;
- (void)setVolumeShare:(CGFloat)share;
- (void)refresh;
- (CGRect)seekBar;
- (void)turnVolume:(NSInteger)steps;
@end

@implementation SGRPodNowPlaying {
    MPVolumeView *_volume;
    NSTimer *_timer;
    SGRCoverMotionView *_motion;   // the moving artwork in the cover, while the background style is Animated
}

// Over the cover just drawn: the clip, square like the cover, when there is one.
- (void)placeMotion:(CGRect)cover {
    if (!_motion) {
        _motion = [SGRCoverMotionView new];
        [self addSubview:_motion];
    }
    if (!CGRectEqualToRect(_motion.frame, cover)) _motion.frame = cover;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = YES;
    self.backgroundColor = hex(0xFFFFFF);
    self.userInteractionEnabled = NO;
    self.hidden = YES;
    // the system's volume, set through its own slider (as PlayerVolume.m does); off screen
    _volume = [[MPVolumeView alloc] initWithFrame:CGRectMake(-2000, -2000, 100, 40)];
    _volume.alpha = 0.01;
    [self addSubview:_volume];
    _seeking = -1;
    return self;
}
- (void)setHidden:(BOOL)hidden {
    BOOL was = self.hidden;
    [super setHidden:hidden];
    if (hidden == was) return;
    [_timer invalidate];
    _timer = nil;
    if (hidden) return;
    _mode = SGRPodPlayerVolume;
    __weak SGRPodNowPlaying *weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) { [weakSelf setNeedsDisplay]; }];
    [self setNeedsDisplay];
}
- (void)refresh {
    [self setNeedsDisplay];
}
- (UISlider *)slider {
    for (UIView *v in _volume.subviews) if ([v isKindOfClass:UISlider.class]) return (UISlider *)v;
    return nil;
}
- (void)turnVolume:(NSInteger)steps {
    UISlider *slider = [self slider];
    if (!slider) return;
    float value = MAX(0, MIN(1, slider.value + steps / 16.0f));
    slider.value = value;
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
    _volumeUntil = CACurrentMediaTime() + 1.5;
    [self setNeedsDisplay];
}

// The progress bar, in this view: in lyrics mode the thin one at the top.
- (CGRect)seekBar {
    CGFloat s = sg_geo.s, W = self.bounds.size.width;
    if (SGRPodScreenOnly() && _mode != SGRPodPlayerLyrics) return CGRectMake(24 * s, 432 * s, W - 48 * s, 12 * s);
    return _mode == SGRPodPlayerLyrics ? CGRectMake(14 * s, 12 * s, W - 28 * s, 7 * s) : CGRectMake(14 * s, 248 * s, W - 28 * s, 11 * s);
}

// Screen's Now Playing keys (screen.html's S.player, its y less the title bar's 98), in this view.
- (CGRect)keyRect:(NSString *)name {
    CGFloat s = sg_geo.s, W = self.bounds.size.width, mid = W / 2;
    if ([name isEqualToString:@"prev"]) return CGRectMake(mid - 145 * s, 548 * s, 72 * s, 52 * s);
    if ([name isEqualToString:@"play"]) return CGRectMake(mid - 48 * s, 548 * s, 96 * s, 52 * s);
    if ([name isEqualToString:@"next"]) return CGRectMake(mid + 73 * s, 548 * s, 72 * s, 52 * s);
    if ([name isEqualToString:@"volume"]) return CGRectMake(48 * s, 619 * s, W - 96 * s, 10 * s);
    if ([name isEqualToString:@"lyricsBand"]) return CGRectMake(0, 476 * s, W, 58 * s);
    NSArray *icons = @[@"shuffle", @"repeat", @"lyrics", @"device", @"queue"];
    NSUInteger i = [icons indexOfObject:name];
    if (i != NSNotFound) {
        CGFloat inner = W - 60 * s, x = 30 * s + inner * (2 * i + 1) / 10.0;
        return CGRectMake(x - 22 * s, 637 * s, 44 * s, 44 * s);
    }
    return CGRectNull;
}
- (NSString *)keyAt:(CGPoint)p {
    if (_mode == SGRPodPlayerLyrics) return @"lyrics";
    for (NSString *name in @[@"prev", @"play", @"next", @"shuffle", @"repeat", @"lyrics", @"device", @"queue", @"lyricsBand"])
        if (CGRectContainsPoint(CGRectInset([self keyRect:name], -6 * sg_geo.s, -6 * sg_geo.s), p)) return [name isEqualToString:@"lyricsBand"] ? @"lyrics" : name;
    return nil;
}
- (void)setVolumeShare:(CGFloat)share {
    UISlider *slider = [self slider];
    slider.value = (float)MAX(0, MIN(1, share));
    [slider sendActionsForControlEvents:UIControlEventValueChanged];
    [self setNeedsDisplay];
}

- (void)drawScreen {
    CGFloat s = sg_geo.s, W = self.bounds.size.width;
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position, length = state.duration;
    CGFloat share = length > 0 ? at / length : 0;
    share = isfinite(share) ? MIN(1, MAX(0, share)) : 0;
    if (_seeking >= 0) {
        share = _seeking;
        at = share * length;
    }
    NSString *artist = nil, *song = SGRDeckSong(&artist);
    NSDictionary *metadata = [state.track.metadata isKindOfClass:NSDictionary.class] ? state.track.metadata : nil;
    NSString *album = metadata[@"album_title"], *context = metadata[@"context_description"] ?: metadata[@"context_title"];
    UIImage *art = SGRNowPlayingArtwork(NULL, NULL);
    UIColor *ink = hex(0x000000), *dim = hex(0x6B6B6B);
    CGContextRef c = UIGraphicsGetCurrentContext();
    [hex(0xFFFFFF) setFill];
    UIRectFill(self.bounds);
    podWrite(context, CGRectMake(20 * s, 10 * s, W - 40 * s, 15 * s), helvetica(12 * s, NO), dim, NSTextAlignmentCenter);
    // the cover, its shadow and its reflection
    CGFloat side = 270 * s;
    CGRect cover = CGRectMake(round((W - side) / 2), 30 * s, side, side);
    [self placeMotion:cover];
    if (art) {
        CGContextSaveGState(c);
        CGContextSetShadowWithColor(c, CGSizeMake(0, 2 * s), 8 * s, [hex(0x000000) colorWithAlphaComponent:0.35].CGColor);
        [art drawInRect:cover];
        CGContextRestoreGState(c);
        CGRect mirror = CGRectMake(cover.origin.x, CGRectGetMaxY(cover) + 2 * s, side, 36 * s);
        CGContextSaveGState(c);
        CGContextClipToRect(c, mirror);
        CGContextTranslateCTM(c, 0, 2 * mirror.origin.y);
        CGContextScaleCTM(c, 1, -1);
        [art drawInRect:cover blendMode:kCGBlendModeNormal alpha:0.25];
        CGContextRestoreGState(c);
        gradient(mirror, hexa(0xFFFFFF, 0), hex(0xFFFFFF));
    } else {
        [hex(0xE3E3E3) setFill];
        UIRectFill(cover);
    }
    podWrite(song, CGRectMake(16 * s, 352 * s, W - 32 * s, 24 * s), helvetica(20 * s, YES), ink, NSTextAlignmentCenter);
    podWrite(artist, CGRectMake(16 * s, 379 * s, W - 32 * s, 20 * s), helvetica(16 * s, NO), ink, NSTextAlignmentCenter);
    podWrite(album, CGRectMake(16 * s, 399 * s, W - 32 * s, 19 * s), helvetica(15 * s, NO), dim, NSTextAlignmentCenter);
    // the progress bar and its diamond
    CGRect bar = [self seekBar];
    [hex(0xE3E3E3) setFill];
    UIRectFill(bar);
    gradient(CGRectMake(bar.origin.x, bar.origin.y, bar.size.width * share, bar.size.height), SGRPodBlack() ? hex(0xFF8A8A) : hex(0x8FC3F5), SGRPodHighlight(NO));
    [hex(0x9AA0A6) setStroke];
    UIRectFrame(bar);
    CGFloat dx = bar.origin.x + bar.size.width * share, dy = CGRectGetMidY(bar), d = 7 * s;
    UIBezierPath *diamond = [UIBezierPath bezierPath];
    [diamond moveToPoint:CGPointMake(dx, dy - d)];
    [diamond addLineToPoint:CGPointMake(dx + d, dy)];
    [diamond addLineToPoint:CGPointMake(dx, dy + d)];
    [diamond addLineToPoint:CGPointMake(dx - d, dy)];
    [diamond closePath];
    [(_seeking >= 0 ? SGRPodHighlight(NO) : hex(0xFFFFFF)) setFill];
    [diamond fill];
    [hex(0x777777) setStroke];
    diamond.lineWidth = 1;
    [diamond stroke];
    podWrite(clockText(at), CGRectMake(24 * s, 450 * s, 80 * s, 16 * s), helvetica(13 * s, NO), ink, NSTextAlignmentLeft);
    podWrite([@"-" stringByAppendingString:clockText(MAX(0, length - at))], CGRectMake(W - 104 * s, 450 * s, 80 * s, 16 * s), helvetica(13 * s, NO), ink, NSTextAlignmentRight);
    // the lyrics band: the line sung now and the next
    CGRect band = [self keyRect:@"lyricsBand"];
    [hex(0xEEF1F4) setFill];
    UIRectFill(band);
    [hex(0xD9D9D9) setFill];
    UIRectFill(CGRectMake(0, band.origin.y, W, 1));
    UIRectFill(CGRectMake(0, CGRectGetMaxY(band) - 1, W, 1));
    NSArray<SGKaraokeLine *> *lines = SGKaraokeLinesForTrack(SGKaraokePlayingTrack());
    NSInteger ms = SGKaraokePositionMs() + SGKaraokeDelayMs(), lead = lines.count && ms >= 0 ? SGKaraokeLeadLine(lines, ms) : -1;
    NSString *next = lead + 1 >= 0 && lead + 1 < (NSInteger)lines.count ? SGKaraokeLineText(lines[(NSUInteger)(lead + 1)]) : nil;
    if (lead >= 0 && lead < (NSInteger)lines.count) {
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        NSDictionary *a = @{NSFontAttributeName: helvetica(15 * s, YES), NSParagraphStyleAttributeName: style};
        [sungWords(lines[(NSUInteger)lead], ms, a, ink, dim) drawInRect:CGRectMake(16 * s, band.origin.y + 9 * s, W - 32 * s, 19 * s)];
    } else podWrite(lines.count ? @"♪" : SGKaraokeLooking(SGKaraokePlayingTrack()) ? @"…" : @"No lyrics for this song", CGRectMake(16 * s, band.origin.y + 9 * s, W - 32 * s, 19 * s), helvetica(15 * s, YES), lines.count ? ink : dim, NSTextAlignmentLeft);
    podWrite(next, CGRectMake(16 * s, band.origin.y + 30 * s, W - 32 * s, 18 * s), helvetica(14 * s, NO), dim, NSTextAlignmentLeft);
    // the transport, a finger's keys where the wheel was
    for (NSString *name in @[@"prev", @"play", @"next"]) {
        CGRect r = [self keyRect:name];
        BOOL lit = [name isEqualToString:@"play"];
        screenKey(r, 10 * s, lit, [_pressedKey isEqualToString:name]);
        [(lit ? hex(0xFFFFFF) : keyInk()) setFill];
        CGFloat g = (lit ? 24 : 22) * s;
        NSString *glyphName = lit ? (state.isPaused ? @"play" : @"pause") : name;
        [glyph(glyphName, CGRectMake(CGRectGetMidX(r) - g / 2, CGRectGetMidY(r) - g / 2, g, g)) fill];
    }
    // the volume
    CGRect volume = [self keyRect:@"volume"];
    [dim setFill];
    [screenGlyph(@"spk0", CGRectMake(24 * s, volume.origin.y - 2 * s, 14 * s, 14 * s)) fill];
    [screenGlyph(@"spk", CGRectMake(W - 40 * s, volume.origin.y - 3 * s, 16 * s, 16 * s)) fill];
    [hex(0xE3E3E3) setFill];
    UIRectFill(volume);
    gradient(CGRectMake(volume.origin.x, volume.origin.y, volume.size.width * [self slider].value, volume.size.height), SGRPodBlack() ? hex(0xFF8A8A) : hex(0x8FC3F5), SGRPodHighlight(NO));
    [hex(0x9AA0A6) setStroke];
    UIRectFrame(volume);
    // shuffle, repeat, lyrics, the device and the queue
    BOOL shuffling = state.options.shufflingContext, repeating = state.options.repeatingContext || state.options.repeatingTrack;
    for (NSString *name in @[@"shuffle", @"repeat", @"lyrics", @"device", @"queue"]) {
        CGRect r = [self keyRect:name];
        BOOL on = ([name isEqualToString:@"shuffle"] && shuffling) || ([name isEqualToString:@"repeat"] && repeating);
        [(on ? SGRPodHighlight(NO) : dim) setFill];
        CGRect box = CGRectMake(CGRectGetMidX(r) - 9 * s, CGRectGetMidY(r) - 9 * s, 18 * s, 18 * s);
        if ([name isEqualToString:@"shuffle"]) [shuffleGlyph(box) fill];
        else if ([name isEqualToString:@"repeat"]) [repeatGlyph(box) fill];
        else [screenGlyph([name isEqualToString:@"lyrics"] ? @"lyr" : [name isEqualToString:@"device"] ? @"dev" : @"queue", box) fill];
    }
}

- (void)drawRect:(CGRect)rect {
    CGFloat s = sg_geo.s, W = self.bounds.size.width, H = self.bounds.size.height;
    if (SGRPodScreenOnly() && _mode != SGRPodPlayerLyrics) {
        [self drawScreen];
        return;
    }
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position, length = state.duration;
    CGFloat share = length > 0 ? at / length : 0;
    share = isfinite(share) ? MIN(1, MAX(0, share)) : 0;
    if (_seeking >= 0) {
        share = _seeking;
        at = share * length;
    }
    NSString *artist = nil, *song = SGRDeckSong(&artist);
    NSDictionary *metadata = [state.track.metadata isKindOfClass:NSDictionary.class] ? state.track.metadata : nil;
    NSString *album = metadata[@"album_title"];
    UIImage *art = SGRNowPlayingArtwork(NULL, NULL);
    UIColor *ink = hex(0x000000), *dim = hex(0x6B6B6B);
    CGContextRef c = UIGraphicsGetCurrentContext();
    [hex(0xFFFFFF) setFill];
    UIRectFill(self.bounds);

    // the lyrics: the line sung now and the next
    NSArray<SGKaraokeLine *> *lines = SGKaraokeLinesForTrack(SGKaraokePlayingTrack());
    NSInteger ms = SGKaraokePositionMs() + SGKaraokeDelayMs(), lead = lines.count && ms >= 0 ? SGKaraokeLeadLine(lines, ms) : -1;

    if (_mode == SGRPodPlayerLyrics) {
        CGRect bar = [self seekBar];
        [hex(0xE3E3E3) setFill];
        UIRectFill(bar);
        gradient(CGRectMake(bar.origin.x, bar.origin.y, bar.size.width * share, bar.size.height), SGRPodBlack() ? hex(0xFF8A8A) : hex(0x8FC3F5), SGRPodHighlight(NO));
        [hex(0x9AA0A6) setStroke];
        UIRectFrame(bar);
        if (!lines.count) {
            podWrite(SGKaraokeLooking(SGKaraokePlayingTrack()) ? @"Looking for the lyrics…" : @"No lyrics for this song", CGRectMake(14 * s, H / 2 - 12 * s, W - 28 * s, 24 * s), helvetica(17 * s, YES), dim, NSTextAlignmentCenter);
            return;
        }
        NSInteger now = MAX(0, lead);
        CGFloat y = 40 * s;
        for (NSInteger i = now - 2; i < (NSInteger)lines.count && y < H - 10 * s; i++) {
            if (i < 0) { y += 50 * s; continue; }
            BOOL current = i == now;
            NSString *text = SGKaraokeLineText(lines[(NSUInteger)i]);
            UIFont *font = helvetica((current ? 22 : 19) * s, YES);
            CGFloat alpha = current ? 1 : (i > now + 3 ? 0.2 : 0.35);
            UIColor *colour = current ? SGRPodHighlight(NO) : [ink colorWithAlphaComponent:alpha];
            NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
            style.lineBreakMode = NSLineBreakByWordWrapping;
            NSDictionary *words = @{NSFontAttributeName: font, NSForegroundColorAttributeName: colour, NSParagraphStyleAttributeName: style};
            NSAttributedString *drawn = current ? sungWords(lines[(NSUInteger)i], ms, words, colour, [ink colorWithAlphaComponent:0.35])
                                                : [[NSAttributedString alloc] initWithString:text attributes:words];
            CGRect box = [drawn boundingRectWithSize:CGSizeMake(W - 28 * s, 60 * s) options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine context:nil];
            [drawn drawWithRect:CGRectMake(14 * s, y, W - 28 * s, MIN(60 * s, ceil(box.size.height))) options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine context:nil];
            y += MAX(50 * s, ceil(box.size.height) + 14 * s);
        }
        return;
    }

    // shuffle and repeat, at the top right
    BOOL shuffling = state.options.shufflingContext, repeating = state.options.repeatingContext || state.options.repeatingTrack;
    [(shuffling ? SGRPodHighlight(NO) : hex(0xBBBBBB)) setFill];
    [shuffleGlyph(CGRectMake(W - 43 * s, 8 * s, 13 * s, 13 * s)) fill];
    [(repeating ? SGRPodHighlight(NO) : hex(0xBBBBBB)) setFill];
    [repeatGlyph(CGRectMake(W - 23 * s, 8 * s, 13 * s, 13 * s)) fill];
    NSString *context = metadata[@"context_description"] ?: metadata[@"context_title"];
    podWrite(context, CGRectMake(10 * s, 7 * s, W - 70 * s, 15 * s), helvetica(12 * s, NO), dim, NSTextAlignmentLeft);

    // the cover, its shadow and its reflection
    CGRect cover = CGRectMake(14 * s, 30 * s, 150 * s, 150 * s);
    [self placeMotion:cover];
    if (art) {
        CGContextSaveGState(c);
        CGContextSetShadowWithColor(c, CGSizeMake(0, 2 * s), 6 * s, [hex(0x000000) colorWithAlphaComponent:0.35].CGColor);
        [art drawInRect:cover];
        CGContextRestoreGState(c);
        CGRect mirror = CGRectMake(cover.origin.x, CGRectGetMaxY(cover), cover.size.width, 44 * s);
        CGContextSaveGState(c);
        CGContextClipToRect(c, mirror);
        CGContextTranslateCTM(c, 0, 2 * mirror.origin.y);   // flipped about the cover's foot
        CGContextScaleCTM(c, 1, -1);
        [art drawInRect:cover blendMode:kCGBlendModeNormal alpha:0.28];
        CGContextRestoreGState(c);
        gradient(mirror, hexa(0xFFFFFF, 0), hex(0xFFFFFF));
    } else {
        [hex(0xE3E3E3) setFill];
        UIRectFill(cover);
    }

    // the words beside it
    CGFloat x = 178 * s, wide = W - x - 10 * s;
    podWrite(song, CGRectMake(x, 46 * s, wide, 21 * s), helvetica(17 * s, YES), ink, NSTextAlignmentLeft);
    podWrite(artist, CGRectMake(x, 70 * s, wide, 19 * s), helvetica(15 * s, NO), ink, NSTextAlignmentLeft);
    podWrite(album, CGRectMake(x, 90 * s, wide, 19 * s), helvetica(15 * s, NO), dim, NSTextAlignmentLeft);
    podWrite(state.isPaused ? @"paused" : @"playing", CGRectMake(x, 120 * s, wide, 16 * s), helvetica(13 * s, NO), dim, NSTextAlignmentLeft);

    // the progress bar and its diamond, or for a moment the volume
    CGRect bar = [self seekBar];
    BOOL volume = CACurrentMediaTime() < _volumeUntil;
    CGFloat fill = volume ? [self slider].value : share;
    [hex(0xE3E3E3) setFill];
    UIRectFill(bar);
    gradient(CGRectMake(bar.origin.x, bar.origin.y, bar.size.width * fill, bar.size.height), SGRPodBlack() ? hex(0xFF8A8A) : hex(0x8FC3F5), SGRPodHighlight(NO));
    [hex(0x9AA0A6) setStroke];
    UIRectFrame(bar);
    if (volume) {
        podWrite(@"Volume", CGRectMake(14 * s, 266 * s, W - 28 * s, 16 * s), helvetica(13 * s, YES), ink, NSTextAlignmentCenter);
    } else {
        CGFloat dx = bar.origin.x + bar.size.width * share, dy = CGRectGetMidY(bar), d = 6 * s;
        UIBezierPath *diamond = [UIBezierPath bezierPath];
        [diamond moveToPoint:CGPointMake(dx, dy - d)];
        [diamond addLineToPoint:CGPointMake(dx + d, dy)];
        [diamond addLineToPoint:CGPointMake(dx, dy + d)];
        [diamond addLineToPoint:CGPointMake(dx - d, dy)];
        [diamond closePath];
        [(_mode == SGRPodPlayerScrub ? SGRPodHighlight(NO) : hex(0xFFFFFF)) setFill];
        [diamond fill];
        [hex(0x777777) setStroke];
        diamond.lineWidth = 1;
        [diamond stroke];
        podWrite(clockText(at), CGRectMake(14 * s, 266 * s, 80 * s, 16 * s), helvetica(13 * s, NO), ink, NSTextAlignmentLeft);
        podWrite([@"-" stringByAppendingString:clockText(MAX(0, length - at))], CGRectMake(W - 94 * s, 266 * s, 80 * s, 16 * s), helvetica(13 * s, NO), ink, NSTextAlignmentRight);
    }

    // the lyrics band at the foot
    CGRect band = CGRectMake(0, H - 64 * s, W, 64 * s);
    [hex(0xF2F4F6) setFill];
    UIRectFill(band);
    [hex(0xD9D9D9) setFill];
    UIRectFill(CGRectMake(0, band.origin.y, W, 1));
    NSString *sung = lead >= 0 && lead < (NSInteger)lines.count ? SGKaraokeLineText(lines[(NSUInteger)lead]) : nil;
    NSString *next = lead + 1 >= 0 && lead + 1 < (NSInteger)lines.count ? SGKaraokeLineText(lines[(NSUInteger)(lead + 1)]) : nil;
    if (!lines.count) sung = SGKaraokeLooking(SGKaraokePlayingTrack()) ? @"…" : nil;
    if (lead >= 0 && lead < (NSInteger)lines.count) {
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.lineBreakMode = NSLineBreakByTruncatingTail;
        NSDictionary *a = @{NSFontAttributeName: helvetica(14 * s, YES), NSParagraphStyleAttributeName: style};
        [sungWords(lines[(NSUInteger)lead], ms, a, ink, dim) drawInRect:CGRectMake(14 * s, band.origin.y + 10 * s, W - 28 * s, 18 * s)];
    } else podWrite(sung, CGRectMake(14 * s, band.origin.y + 10 * s, W - 28 * s, 18 * s), helvetica(14 * s, YES), ink, NSTextAlignmentLeft);
    podWrite(next, CGRectMake(14 * s, band.origin.y + 31 * s, W - 28 * s, 18 * s), helvetica(14 * s, NO), dim, NSTextAlignmentLeft);
    NSString *hint = _mode == SGRPodPlayerScrub ? @"ring: scrub · centre: lyrics" : @"ring: volume · centre: scrub · lyrics";
    podWrite(hint, CGRectMake(14 * s, band.origin.y + 49 * s, W - 26 * s, 13 * s), helvetica(10 * s, NO), dim, NSTextAlignmentRight);
}
@end

typedef NS_ENUM(NSInteger, SGRPodZone) { SGRPodNone, SGRPodCentre, SGRPodRing, SGRPodSeek, SGRPodStrip, SGRPodVolume };

// The main menu, drawn by the face into a view of its own in the hole, so it can slide as an iPod's menus do.
@interface SGRPodMenuView : UIView
@property (nonatomic, weak) SGRPodFace *face;
@end

CGRect SGRPodHoleOnScreen(void) { return sg_screen ? sg_geo.hole : CGRectZero; }

CGRect SGRPodHoleIn(UIView *view) {
    if (!sg_screen || !view.window) return view.bounds;
    return [view convertRect:CGRectOffset(sg_geo.hole, -sg_screen.frame.origin.x, -sg_screen.frame.origin.y) fromView:nil];
}

CGFloat SGRPodHiddenBelow(UIScrollView *list) {
    if (!sg_screen || !list.window) return 0;
    CGRect hole = [list convertRect:CGRectOffset(sg_geo.hole, -sg_screen.frame.origin.x, -sg_screen.frame.origin.y) fromView:nil];
    return MAX(0, CGRectGetMaxY(list.bounds) - CGRectGetMaxY(hole));
}

static CGFloat shareAt(CGPoint p, CGRect bar) {
    return MIN(1, MAX(0, (p.x - bar.origin.x) / MAX(1, bar.size.width)));
}

@implementation SGRPodFace {
    NSString *_title, *_song, *_artist, *_clock;
    UIImage *_art;
    BOOL _paused;
    CGFloat _share;
    SGRPodZone _zone;
    CGFloat _angle, _turned, _step;
    BOOL _scrolled, _held;
    CGPoint _touch;
    BOOL _touching;
    NSTimer *_hold;
    UISelectionFeedbackGenerator *_click;
    UIView *_clip;
    SGRPodCursor *_cursor;
    __weak UIScrollView *_list;
    CADisplayLink *_link;
    SGRPodNowPlaying *_player;
    CGFloat _stripSeek;   // the share a drag on the strip's bar will seek to; below 0 when none
    SGRPodMenuView *_menu;
    UIView *_playerClip;
    NSString *_screenKey;   // Screen: what a finger came down on (left, right, tab0-3, or a Now Playing key)
    BOOL _canGoBack;        // Screen: the title bar's left key goes back (otherwise it plays and pauses)
    __weak UIView *_pageMore;   // Screen: the page's ⋯, for the title bar's right key
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.multipleTouchEnabled = NO;
    if (SGThemeFlag(@"clicks", YES)) _click = [UISelectionFeedbackGenerator new];
    _clip = [UIView new];
    _clip.clipsToBounds = YES;
    _clip.userInteractionEnabled = NO;
    [self addSubview:_clip];
    _cursor = [SGRPodCursor new];
    [_clip addSubview:_cursor];
    _menu = [SGRPodMenuView new];
    _menu.face = self;
    _menu.hidden = YES;
    [_clip addSubview:_menu];
    _playerClip = [UIView new];
    _playerClip.clipsToBounds = YES;
    _playerClip.userInteractionEnabled = NO;
    [self addSubview:_playerClip];
    _player = [SGRPodNowPlaying new];
    [_playerClip addSubview:_player];
    _stripSeek = -1;
    return self;
}

- (BOOL)playerShown {
    return !_player.hidden;
}

// A sheet over the player (the queue, Devices): Pod's Now Playing pictured over Spotify's player under it, which is black.
- (void)coverPlayer:(BOOL)cover {
    static UIImageView *picture;
    [picture removeFromSuperview];
    picture = nil;
    if (!cover) return;
    UIViewController *overlay = nil;
    for (UIViewController *c = sg_screen.rootViewController.presentedViewController; c; c = c.presentedViewController)
        if ([NSStringFromClass(c.class) containsString:@"NowPlayingOverlay"]) overlay = c;
    UIView *host = overlay.viewIfLoaded;
    CGRect frame = CGRectZero;
    UIImage *image = host ? [self playerPicture:&frame] : nil;
    if (!image) return;
    picture = [[UIImageView alloc] initWithImage:image];
    picture.frame = [host convertRect:frame fromView:nil];
    picture.userInteractionEnabled = NO;
    [host addSubview:picture];
}

- (UIImage *)playerPicture:(CGRect *)frame {
    if (_player.bounds.size.width < 1) return nil;
    CGRect onDisplay = [_player convertRect:_player.bounds toView:nil];
    if (frame) *frame = CGRectOffset(onDisplay, -sg_screen.frame.origin.x, -sg_screen.frame.origin.y);
    BOOL hidden = _player.hidden;
    _player.hidden = NO;
    [_player setNeedsDisplay];
    UIImage *picture = [[[UIGraphicsImageRenderer alloc] initWithBounds:_player.bounds] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [self->_player.layer renderInContext:context.CGContext];
    }];
    _player.hidden = hidden;
    return picture;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _clip.frame = sg_geo.hole;
    if (!_menu.layer.animationKeys.count) _menu.frame = _clip.bounds;
    _playerClip.frame = CGRectMake(sg_geo.screen.origin.x, CGRectGetMaxY(sg_geo.title), sg_geo.screen.size.width, CGRectGetMaxY(sg_geo.screen) - CGRectGetMaxY(sg_geo.title));
    if (SGRPodScreenOnly()) _playerClip.frame = CGRectMake(0, CGRectGetMaxY(sg_geo.title), self.bounds.size.width, self.bounds.size.height - CGRectGetMaxY(sg_geo.title));
    _player.frame = _playerClip.bounds;
}

#pragma mark the cursor

- (void)clearCursor {
    if (!_cursor.row && _cursor.hidden) return;
    _cursor.row = nil;
    _cursor.hidden = YES;
    _list = nil;
    [_link invalidate];
    _link = nil;
}

// Every frame while it is shown: the bar stays on its row as the list moves, and goes when a finger takes the list.
- (void)follow {
    UIView *row = _cursor.row;
    UIScrollView *list = _list;
    if (!row.window || !list.window || _menuShown || (list.isTracking && !sgr_centreTouch) || list.isDragging) {
        [self clearCursor];
        return;
    }
    if (SGRPodIsFlowCard(row)) return;
    CGRect frame = CGRectOffset(onDisplay(SGRPodSkinOf(row)), -sg_geo.hole.origin.x, -sg_geo.hole.origin.y);
    if (CGRectEqualToRect(frame, _cursor.frame)) return;
    BOOL resized = !CGSizeEqualToSize(frame.size, _cursor.frame.size);
    _cursor.frame = frame;
    if (resized) [_cursor setNeedsDisplay];
}

// The row of `rows` whose middle is under the bar's middle, NSNotFound when none.
- (NSInteger)rowUnderCursorIn:(NSArray<UIView *> *)rows {
    CGFloat mid = CGRectGetMidY([_cursor convertRect:_cursor.bounds toView:nil]);
    for (NSUInteger i = 0; i < rows.count; i++) {
        CGRect f = onDisplay(SGRPodSkinOf(rows[i]));
        if (mid >= CGRectGetMinY(f) && mid <= CGRectGetMaxY(f)) return (NSInteger)i;
    }
    return NSNotFound;
}

- (void)moveCursor:(NSInteger)steps {
    UIScrollView *list = frontList();
    if (!list) {
        SGTrace(@"pod", @"turn %ld: no list", (long)steps);
        return;
    }
    NSArray<UIView *> *rows = rowsOf(list, YES);
    CGFloat s = sg_geo.s;
    if (!rows.count) {
        SGTrace(@"pod", @"turn %ld: no rows in %@ %@, content %.0f", (long)steps, NSStringFromClass(list.class), NSStringFromCGRect(list.frame), list.contentSize.height);
        CGFloat top = -list.adjustedContentInset.top, bottom = MAX(top, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.size.height);
        [list setContentOffset:CGPointMake(list.contentOffset.x, MAX(top, MIN(bottom, list.contentOffset.y + steps * 44 * s))) animated:NO];
        return;
    }
    NSInteger at = _cursor.row && _list == list ? (NSInteger)[rows indexOfObject:_cursor.row] : NSNotFound;
    if (at == NSNotFound && !_cursor.hidden) {
        // the bar is shown on a row the list has since made again (Home's shortcuts load in after the page: the bar sat
        // on an empty first row and the first notch only put it back there, owner 2026-12-12): go on from the row under it
        at = [self rowUnderCursorIn:rows];
        if (at != NSNotFound) SGTrace(@"pod", @"turn %ld: the bar's row was made again, going on from row %ld", (long)steps, (long)at);
    }
    if (at == NSNotFound) {
        // the first row wholly in the hole; the turn only puts the bar there
        at = 0;
        for (NSUInteger i = 0; i < rows.count; i++) {
            CGRect f = onDisplay(rows[i]);
            if (CGRectGetMinY(f) >= CGRectGetMinY(sg_geo.hole) + SGRPodCoveredTop(list) - 1 && CGRectGetMaxY(f) <= CGRectGetMaxY(sg_geo.hole) + 1) { at = (NSInteger)i; break; }
        }
        steps = 0;
    }
    NSInteger next = MAX(0, MIN((NSInteger)rows.count - 1, at + steps));
    UIView *row = rows[(NSUInteger)next];
    // into view: the part of the list the hole shows, in the list's coordinates, less what Pod's band covers
    CGRect hole = [list convertRect:CGRectOffset(sg_geo.hole, -sg_screen.frame.origin.x, -sg_screen.frame.origin.y) fromView:nil];
    CGFloat covered = SGRPodCoveredTop(list);
    hole.origin.y += covered;
    hole.size.height -= covered;
    CGRect inList = [row convertRect:row.bounds toView:list];
    CGFloat dy = 0;
    if (CGRectGetMaxY(inList) > CGRectGetMaxY(hole)) dy = CGRectGetMaxY(inList) - CGRectGetMaxY(hole);
    else if (CGRectGetMinY(inList) < CGRectGetMinY(hole) + list.adjustedContentInset.top * 0) dy = CGRectGetMinY(inList) - CGRectGetMinY(hole);
    if (at + steps >= (NSInteger)rows.count) dy = MAX(dy, 44 * s);   // past what is loaded: on, so the list loads more
    // but never so far the row goes under the band: at a playlist's end nothing more loads, the last song rose under it,
    // and the bar jumped to the band's keys and back up the list (owner 2026-12-12, k's end)
    if (at + steps >= (NSInteger)rows.count) dy = MAX(0, MIN(dy, CGRectGetMinY(inList) - CGRectGetMinY(hole)));
    if (at + steps < 0) dy = -list.contentOffset.y - list.adjustedContentInset.top;
    SGTrace(@"pod", @"turn %ld: row %ld of %lu -> %ld %@ \"%@\" at %.0f in list, hole %.0f-%.0f, offset %.0f, dy %.0f, list %@ %@", (long)steps, (long)at, (unsigned long)rows.count, (long)next,
            NSStringFromClass(row.class), [row isKindOfClass:SGRPodRow.class] ? ((SGRPodRow *)row).title : SGRPodSkinOf(row).accessibilityLabel,
            inList.origin.y, CGRectGetMinY(hole), CGRectGetMaxY(hole), list.contentOffset.y, dy, NSStringFromClass(list.class), NSStringFromCGRect(list.frame));
    if (dy != 0) {
        CGFloat top = -list.adjustedContentInset.top, bottom = MAX(top, list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.size.height);
        [list setContentOffset:CGPointMake(list.contentOffset.x, MAX(top, MIN(bottom, list.contentOffset.y + dy))) animated:NO];
    }
    BOOL moved = row != _cursor.row;
    _list = list;
    _cursor.row = row;
    _cursor.hidden = NO;
    if (SGRPodIsFlowCard(row)) {
        // the chosen cover comes to the middle and faces you: the bar has nothing to cover
        UIScrollView *strip = [row.superview isKindOfClass:UIScrollView.class] ? (UIScrollView *)row.superview : nil;
        if (strip) {
            CGFloat least = -strip.adjustedContentInset.left, most = MAX(least, strip.contentSize.width + strip.adjustedContentInset.right - strip.bounds.size.width);
            [strip setContentOffset:CGPointMake(MAX(least, MIN(most, row.center.x - strip.bounds.size.width / 2)), strip.contentOffset.y) animated:NO];
        }
        _cursor.hidden = YES;
    }
    if (moved) {
        _cursor.frame = CGRectOffset(onDisplay(SGRPodSkinOf(row)), -sg_geo.hole.origin.x, -sg_geo.hole.origin.y);
        [_cursor setNeedsDisplay];
    }
    if (!_link) {
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(follow)];
        _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}

// The centre on a row: what a tap on it does.
- (void)openRow {
    UIView *row = _cursor.row;
    // a song plays where it is: the bar stays on it (cleared, the next centre started again from the top row, owner
    // 2026-12-12); a row that opens a page takes its window away and follow clears the bar then
    // a row of Pod's settings that changes in place (On to Off, a choice's check) keeps the bar too (App/Themes/ThemePod.m)
    BOOL inPlace = [row.accessibilityIdentifier isEqualToString:@"Pod.InPlace"];
    if (!isSongCell(row) && !inPlace) [self clearCursor];
    if (!row.window) return;
    if ([row isKindOfClass:SGRPodRow.class]) {
        SGTrace(@"pod", @"centre: Pod's row %@", ((SGRPodRow *)row).title);
        [(SGRPodRow *)row sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }
    UIView *up = row.superview;
    while (up && ![up isKindOfClass:UIScrollView.class]) up = up.superview;
    if ([up isKindOfClass:UICollectionView.class] && [row isKindOfClass:UICollectionViewCell.class]) {
        UICollectionView *list = (UICollectionView *)up;
        NSIndexPath *path = [list indexPathForCell:(UICollectionViewCell *)row];
        // a playlist's song: the delegate's select did nothing (trace of 0.102.5: "select 2-2 in FTPCollectionViewDelegate",
        // nothing played) while a finger plays it, so what the finger reaches goes first: the song row (Encore.ListRow,
        // out/phone-tools/am-4playlist.tree) and what holds it, up to the cell
        if ([NSStringFromClass(list.delegate.class) containsString:@"FTP"]) {
            NSMutableString *seen = [NSMutableString string];
            SGForEachView(row, ^(UIView *v) {
                for (UIGestureRecognizer *r in v.gestureRecognizers) [seen appendFormat:@" %@(%d) on %@;", r.class, r.enabled, v.class];
                if ([v isKindOfClass:UIControl.class]) [seen appendFormat:@" control %@;", v.class];
            });
            SGTrace(@"pod", @"centre: song %@, in it:%@", path, seen.length ? seen : @" nothing");
            // the presses on the song (Element's UILongPressGestureRecognizers): how long each waits and whom it calls,
            // so the trace says whether one of them is the tap that plays
            SGForEachView(row, ^(UIView *v) {
                for (UIGestureRecognizer *r in v.gestureRecognizers)
                    if ([r isKindOfClass:UILongPressGestureRecognizer.class])
                        SGTrace(@"pod", @"centre: press (%d) waits %.2f s, calls%@", r.enabled, ((UILongPressGestureRecognizer *)r).minimumPressDuration, recognizerTargets(r));
            });
            // Encore.ListRow listens to nothing (trace of 0.102.7: "events 0x0, no targets"), and the delegate's select
            // alone did nothing (0.102.5): the collection view's own select, the one a finger's tap goes through, which
            // marks the item selected before it tells the delegate
            // Encore.ListRow's accessibilityActivate refused (0.102.9: "took 0")
            // a finger's tap on the song, which plays it (0.102.12 test); the list's own select reached the same delegate
            // and played nothing (0.102.8 to 0.102.11)
            if (fingerTap(row)) return;
            SEL user = NSSelectorFromString(@"_userSelectItemAtIndexPath:");
            if (path && [list respondsToSelector:user]) {
                SGTrace(@"pod", @"centre: no finger's tap here, the list's own select of %@", path);
                ((void (*)(id, SEL, id))objc_msgSend)(list, user, path);
                return;
            }
        }
        // what a finger's tap on the cell does: "selected", then (iOS 16 on) the item's primary action. A playlist's song
        // plays from the second, not the first (the centre did nothing on k's songs, owner 2026-12-12); the Library opened
        // from the first. Both, as a tap sends them.
        BOOL selects = [list.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)];
        BOOL primary = [list.delegate respondsToSelector:@selector(collectionView:performPrimaryActionForItemAtIndexPath:)];
        if (path && (selects || primary)) {
            SGTrace(@"pod", @"centre: %@%@ %@ in %@", selects ? @"select" : @"", primary ? @" + primary action" : @"", path, list.delegate.class);
            if (selects) [list.delegate collectionView:list didSelectItemAtIndexPath:path];
            if (primary) [list.delegate collectionView:list performPrimaryActionForItemAtIndexPath:path];
            return;
        }
    } else if ([up isKindOfClass:UITableView.class] && [row isKindOfClass:UITableViewCell.class]) {
        UITableView *table = (UITableView *)up;
        NSIndexPath *path = [table indexPathForCell:(UITableViewCell *)row];
        if (path && [table.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
            SGTrace(@"pod", @"centre: select %@ in %@", path, table.delegate.class);
            [table.delegate tableView:table didSelectRowAtIndexPath:path];
            if (inPlace) [_cursor setNeedsDisplay];
            return;
        }
    }
    // the button that covers the row (Home's shortcuts: InteractableLayoutBackingButton, whose recognizers do nothing)
    CGFloat area = row.bounds.size.width * row.bounds.size.height;
    UIView *button = findView(row, ^BOOL(UIView *v) {
        return [v isKindOfClass:UIControl.class] && ((UIControl *)v).enabled && shown(v, row) && v.bounds.size.width * v.bounds.size.height >= area * 0.6;
    });
    if (button) {
        SGTrace(@"pod", @"centre: button %@", button.class);
        [(UIControl *)button sendActionsForControlEvents:UIControlEventTouchUpInside];
        return;
    }
    for (UIView *v = row; v; v = v.subviews.firstObject) {
        if (SGRFireTapRecognizers(v)) {
            SGTrace(@"pod", @"centre: tap on %@", v.class);
            return;
        }
        if (v.subviews.count != 1) break;
    }
    SGTrace(@"pod", @"centre: activate %@ (%d)", row.class, [row accessibilityActivate]);
}

#pragma mark drawing

- (void)drawRect:(CGRect)rect {
    SGRPodGeometry g = sg_geo;
    CGFloat s = g.s;
    BOOL black = SGRPodBlack();
    CGContextRef c = UIGraphicsGetCurrentContext();
    if (SGRPodScreenOnly()) {
        CGContextClearRect(c, rect);
        if (CGRectIntersectsRect(rect, g.title)) [self drawScreenTitle];
        if (sg_sheetUp) return;   // the sheet has the foot of the display
        if (CGRectIntersectsRect(rect, g.strip)) [self drawScreenStrip];
        if (CGRectIntersectsRect(rect, g.tabs)) [self drawTabs];
        return;
    }

    // the face
    gradient(self.bounds, black ? hex(0x2A2A2C) : hex(0xFBFBFB), black ? hex(0x09090A) : hex(0xDCDCDC));
    // the bezel and the screen's corners
    [(black ? hex(0x000000) : hex(0x1D1D1D)) setFill];
    [[UIBezierPath bezierPathWithRoundedRect:g.bezel cornerRadius:12 * s] fill];
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithRoundedRect:g.screen cornerRadius:7 * s] addClip];
    UIColor *lcd = hex(0xFFFFFF);
    [lcd setFill];
    UIRectFill(g.screen);
    if (CGRectIntersectsRect(rect, g.title)) [self drawTitle];
    if (CGRectIntersectsRect(rect, g.strip)) [self drawStrip];
    CGContextRestoreGState(c);
    // the hole: Spotify's window, under a little of the screen's sheen
    CGContextClearRect(c, g.hole);
    if (!_menuShown) {
        UIColor *sheen = hexa(0xFFFFFF, 0.10), *none = hexa(0xFFFFFF, 0);
        CGContextSaveGState(c);
        CGContextClipToRect(c, g.hole);
        CGGradientRef shine = blend(sheen, none);
        CGContextDrawLinearGradient(c, shine, g.hole.origin, CGPointMake(CGRectGetMinX(g.hole) + g.hole.size.width * 0.42, CGRectGetMinY(g.hole) + g.hole.size.width * 0.42), 0);
        CGGradientRelease(shine);
        CGContextRestoreGState(c);
    }
    CGFloat R = g.ring + 4;
    if (CGRectIntersectsRect(rect, CGRectMake(g.centre.x - R, g.centre.y - R, 2 * R, 2 * R))) [self drawWheel];
}

- (void)drawTitle {
    CGRect r = sg_geo.title;
    CGFloat s = sg_geo.s;
    gradient(r, hex(0xFDFDFD), hex(0xC9CDD2));
    [hex(0x8E959C) setFill];
    UIRectFill(CGRectMake(r.origin.x, CGRectGetMaxY(r) - 1, r.size.width, 1));
    UIFont *font = helvetica(14 * s, YES);
    podWrite(_menuShown ? @"Music" : _title, CGRectMake(r.origin.x + 40 * s, r.origin.y + (r.size.height - font.lineHeight) / 2, r.size.width - 80 * s, font.lineHeight), font, UIColor.blackColor, NSTextAlignmentCenter);
    [hex(0x2B2B2B) setFill];
    [glyph(_paused ? @"pause" : @"play", CGRectMake(r.origin.x + 9 * s, r.origin.y + 6.5 * s, 13 * s, 13 * s)) fill];
    // the battery
    CGRect cell = CGRectMake(CGRectGetMaxX(r) - 32 * s, r.origin.y + 6.5 * s, 20 * s, 12 * s);
    UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:cell cornerRadius:2 * s];
    outline.lineWidth = 1;
    [hex(0x555555) setStroke];
    [outline stroke];
    [hex(0x555555) setFill];
    UIRectFill(CGRectMake(CGRectGetMaxX(cell) + 0.5 * s, cell.origin.y + 3.5 * s, 2 * s, 5 * s));
    float level = UIDevice.currentDevice.batteryLevel;
    if (level < 0) level = 1;
    [(level < 0.2 ? hex(0xD8352A) : hex(0x4CB848)) setFill];
    UIRectFill(CGRectMake(cell.origin.x + 2 * s, cell.origin.y + 2 * s, (cell.size.width - 4 * s) * level, cell.size.height - 4 * s));
}

static CGRect stripTrack(void) {
    CGRect r = sg_geo.strip;
    CGFloat s = sg_geo.s;
    if (SGRPodScreenOnly()) return CGRectMake(r.origin.x + 56 * s, r.origin.y + 31 * s, r.size.width - 142 * s, 9 * s);
    return CGRectMake(r.origin.x + 38 * s, r.origin.y + 19 * s, 236 * s, 9 * s);
}

// Only the part that changed is drawn again: the whole face at 3x is a 1170x2532 picture, too much for every touch.
- (void)redrawWheel {
    CGFloat R = sg_geo.ring + 4;
    [self setNeedsDisplayInRect:CGRectMake(sg_geo.centre.x - R, sg_geo.centre.y - R, 2 * R, 2 * R)];
}
- (void)redrawBars {
    [self setNeedsDisplayInRect:sg_geo.title];
    [self setNeedsDisplayInRect:sg_geo.strip];
    if (SGRPodScreenOnly()) [self setNeedsDisplayInRect:sg_geo.tabs];
}
- (void)redrawHole {
    [_menu setNeedsDisplay];
}

- (void)drawStrip {
    CGRect r = sg_geo.strip;
    CGFloat s = sg_geo.s, x = r.origin.x, y = r.origin.y;
    gradient(r, hex(0xF4F4F4), hex(0xDEDEDE));
    [hex(0xA9AEB3) setFill];
    UIRectFill(CGRectMake(x, y, r.size.width, 1));
    if (!_song.length) {
        podWrite(@"Nothing playing", CGRectMake(x + 12 * s, y + 9 * s, r.size.width - 24 * s, 18 * s), helvetica(13 * s, NO), hex(0x6B6B6B), NSTextAlignmentLeft);
        return;
    }
    if (_art) [_art drawInRect:CGRectMake(x + 4 * s, y + 3.5 * s, 27 * s, 27 * s)];
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:_song attributes:@{NSFontAttributeName: helvetica(13 * s, YES), NSForegroundColorAttributeName: UIColor.blackColor}];
    if (_artist.length) [line appendAttributedString:[[NSAttributedString alloc] initWithString:[@" · " stringByAppendingString:_artist] attributes:@{NSFontAttributeName: helvetica(13 * s, NO), NSForegroundColorAttributeName: hex(0x6B6B6B)}]];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    [line addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0, line.length)];
    [line drawInRect:CGRectMake(x + 38 * s, y + 2 * s, 250 * s, 17 * s)];
    CGRect track = stripTrack();
    CGFloat share = _stripSeek >= 0 ? _stripSeek : _share;
    [hex(0xE3E3E3) setFill];
    UIRectFill(track);
    gradient(CGRectMake(track.origin.x, track.origin.y, track.size.width * share, track.size.height), SGRPodBlack() ? hex(0xFF8A8A) : hex(0x8FC3F5), SGRPodHighlight(NO));
    [hex(0x9AA0A6) setStroke];
    UIRectFrame(track);
    NSString *clock = _clock;
    if (_stripSeek >= 0) {
        double length = SGPlayerState().duration;
        long secs = isfinite(length) ? (long)(_stripSeek * length) : 0;
        clock = [NSString stringWithFormat:@"%ld:%02ld", secs / 60, secs % 60];
    }
    podWrite(clock, CGRectMake(x + 278 * s, y + 17 * s, 36 * s, 14 * s), helvetica(11 * s, NO), UIColor.blackColor, NSTextAlignmentLeft);
    [hex(0x333333) setFill];
    [glyph(_paused ? @"play" : @"pause", CGRectMake(x + 318 * s, y + 9 * s, 14 * s, 14 * s)) fill];
}

- (void)drawMenu {
    SGRPodGeometry g = sg_geo;
    CGFloat s = g.s, half = round(g.hole.size.width / 2), rowH = round(36 * s);
    CGRect left = CGRectMake(g.hole.origin.x, g.hole.origin.y, half, g.hole.size.height);
    [hex(0xFFFFFF) setFill];
    UIRectFill(left);
    NSArray<NSString *> *rows = kMenu();
    for (NSUInteger i = 0; i < rows.count; i++) {
        CGRect row = CGRectMake(left.origin.x, left.origin.y + i * rowH, half, rowH);
        BOOL hi = (NSInteger)i == _menuRow;
        if (hi) gradient(row, SGRPodHighlight(YES), SGRPodHighlight(NO));
        [(hi ? SGRPodHighlight(NO) : hex(0xD9D9D9)) setFill];
        UIRectFill(CGRectMake(row.origin.x, CGRectGetMaxY(row) - 1, row.size.width, 1));
        UIFont *font = helvetica(15 * s, YES);
        podWrite(rows[i], CGRectMake(row.origin.x + 12 * s, row.origin.y + (rowH - font.lineHeight) / 2, half - 20 * s, font.lineHeight), font, hi ? hex(0xFFFFFF) : UIColor.blackColor, NSTextAlignmentLeft);
    }
    // what plays, at the right, over its reflection
    CGRect right = CGRectMake(left.origin.x + half, left.origin.y, g.hole.size.width - half, g.hole.size.height);
    [hex(0x111111) setFill];
    UIRectFill(right);
    CGFloat side = right.size.width;
    if (_art) {
        [_art drawInRect:CGRectMake(right.origin.x, right.origin.y, side, side)];
        CGContextRef c = UIGraphicsGetCurrentContext();
        CGContextSaveGState(c);
        CGContextClipToRect(c, CGRectMake(right.origin.x, right.origin.y + side, side, right.size.height - side));
        CGContextTranslateCTM(c, 0, 2 * (right.origin.y + side));
        CGContextScaleCTM(c, 1, -1);
        [_art drawInRect:CGRectMake(right.origin.x, right.origin.y, side, side) blendMode:kCGBlendModeNormal alpha:0.3];
        CGContextRestoreGState(c);
        gradient(CGRectMake(right.origin.x, right.origin.y + side, side, MAX(0, right.size.height - side)), [hex(0x111111) colorWithAlphaComponent:0.2], hex(0x111111));
    }
    podWrite(_song, CGRectMake(right.origin.x + 10 * s, right.origin.y + MIN(side, right.size.height - 50 * s) + 12 * s, side - 20 * s, 18 * s), helvetica(15 * s, YES), hex(0xFFFFFF), NSTextAlignmentLeft);
    podWrite(_artist, CGRectMake(right.origin.x + 10 * s, right.origin.y + MIN(side, right.size.height - 50 * s) + 31 * s, side - 20 * s, 15 * s), helvetica(12 * s, NO), hex(0xAAAAAA), NSTextAlignmentLeft);
}

- (void)drawWheel {
    SGRPodGeometry g = sg_geo;
    CGFloat s = g.s, R = g.ring;
    BOOL black = SGRPodBlack();
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGRect wheel = CGRectMake(g.centre.x - R, g.centre.y - R, 2 * R, 2 * R);
    // a soft shadow under it, then the ring lit from above
    CGContextSaveGState(c);
    CGContextSetShadowWithColor(c, CGSizeMake(0, 1), 2, [UIColor colorWithWhite:0 alpha:0.25].CGColor);
    [(black ? hex(0x1C1C1E) : hex(0xD6D6D6)) setFill];
    [[UIBezierPath bezierPathWithOvalInRect:wheel] fill];
    CGContextRestoreGState(c);
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithOvalInRect:wheel] addClip];
    UIColor *lit = black ? hex(0x3A3A3D) : hex(0xF2F2F2), *dark = black ? hex(0x1C1C1E) : hex(0xD6D6D6);
    CGGradientRef ring = blend(lit, dark);
    CGPoint light = CGPointMake(g.centre.x, g.centre.y - R * 0.4);
    CGContextDrawRadialGradient(c, ring, light, 0, light, R * 1.45, kCGGradientDrawsAfterEndLocation);
    if (_touching && _zone == SGRPodRing) {
        UIColor *glow = [SGRPodHighlight(NO) colorWithAlphaComponent:0.25], *clear = [SGRPodHighlight(NO) colorWithAlphaComponent:0];
        CGGradientRef touch = blend(glow, clear);
        CGContextDrawRadialGradient(c, touch, _touch, 0, _touch, 40 * s * 0.7, 0);
        CGGradientRelease(touch);
    }
    CGGradientRelease(ring);
    CGContextRestoreGState(c);
    // the words and glyphs around it
    UIColor *ink = black ? hex(0xD0D0D0) : hex(0xA3A3A3);
    UIFont *font = helvetica(15 * s, YES);
    NSAttributedString *menu = [[NSAttributedString alloc] initWithString:@"MENU" attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: ink, NSKernAttributeName: @(1 * s)}];
    CGSize size = menu.size;
    [menu drawAtPoint:CGPointMake(g.centre.x - size.width / 2, wheel.origin.y + 20 * s)];
    [ink setFill];
    CGFloat icon = 18 * s;
    [glyph(@"prev", CGRectMake(wheel.origin.x + 22 * s, g.centre.y - icon / 2, icon, icon)) fill];
    [glyph(@"next", CGRectMake(CGRectGetMaxX(wheel) - 22 * s - icon, g.centre.y - icon / 2, icon, icon)) fill];
    [glyph(@"pp", CGRectMake(g.centre.x - icon / 2, CGRectGetMaxY(wheel) - 20 * s - icon, icon, icon)) fill];
    // the centre button
    CGRect button = CGRectMake(g.centre.x - g.button, g.centre.y - g.button, 2 * g.button, 2 * g.button);
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithOvalInRect:button] addClip];
    BOOL pressed = _touching && _zone == SGRPodCentre;
    gradient(button, pressed ? (black ? hex(0x1A1A1C) : hex(0xE4E4E4)) : (black ? hex(0x2B2B2E) : hex(0xFFFFFF)), black ? hex(0x141416) : hex(0xE4E4E4));
    CGContextRestoreGState(c);
    UIBezierPath *groove = [UIBezierPath bezierPathWithOvalInRect:CGRectInset(button, -0.5, -0.5)];
    groove.lineWidth = 1;
    [(black ? hexa(0xFFFFFF, 0.06) : [UIColor colorWithWhite:0 alpha:0.08]) setStroke];
    [groove stroke];
}

#pragma mark Screen (no face, no wheel)

static CGRect titleKey(BOOL right) {
    CGRect r = sg_geo.title;
    CGFloat s = sg_geo.s, w = 40 * s, h = 30 * s, y = CGRectGetMaxY(r) - 37 * s;
    return right ? CGRectMake(CGRectGetMaxX(r) - 12 * s - w, y, w, h) : CGRectMake(r.origin.x + 12 * s, y, w, h);
}

static NSArray<NSString *> *screenTabs(void) { return @[@"Home", @"Search", @"Your Library", @"Create"]; }

static CGRect tabRect(NSUInteger i) {
    CGRect r = sg_geo.tabs;
    CGFloat s = sg_geo.s, w = (r.size.width - 12 * s) / 4;
    return CGRectMake(r.origin.x + 6 * s + i * w + 3 * s, r.origin.y + 5 * s, w - 6 * s, 45 * s);
}

// The tab lit in the strip: the open tab's, at the top of its stack (a page pushed on it, or a sheet, lights none).
- (NSInteger)litTab {
    if (presenting() || frontNavigation().viewControllers.count > 1) return -1;
    NSString *tab = tabName(SGSelectedTabItemID(sg_screen));
    NSUInteger i = tab ? [screenTabs() indexOfObject:tab] : NSNotFound;
    return i == NSNotFound ? -1 : (NSInteger)i;
}

// The page's ⋯ near the top of what shows (a playlist's, an album's, the player's), for the right key.
static UIView *pageMore(void) {
    UIView *root = presenting() ? topPresented().viewIfLoaded : frontController().viewIfLoaded;
    if (!root) return nil;
    CGFloat hole = sg_geo.hole.size.height;
    return findView(root, ^BOOL(UIView *v) {
        if (![v isKindOfClass:UIControl.class] || !v.window || v.alpha < 0.05 || v.hidden) return NO;
        CGRect frame = [v convertRect:v.bounds toView:nil];
        if (CGRectGetMinY(frame) > hole * 0.6 || CGRectGetMaxY(frame) < 0) return NO;
        NSString *label = v.accessibilityLabel, *identifier = v.accessibilityIdentifier.lowercaseString;
        if ([identifier isEqualToString:@"now-playing-context-menu-button"]) return YES;
        if ([v.accessibilityIdentifier hasPrefix:@"SGR"]) return [label hasPrefix:@"More"];   // the redesign's pinned ⋯
        return [label isEqualToString:@"Context menu"] || [label hasPrefix:@"More options for"] || ([identifier containsString:@"header"] && [identifier containsString:@"contextmenu"]);
    });
}

- (void)drawScreenTitle {
    CGRect r = sg_geo.title;
    CGFloat s = sg_geo.s;
    SGRPodGradient(r, barTop(), barFoot());
    [barLine() setFill];
    UIRectFill(CGRectMake(r.origin.x, CGRectGetMaxY(r) - 1, r.size.width, 1));
    UIFont *font = helvetica(17 * s, YES);
    CGFloat band = 44 * s, y = CGRectGetMaxY(r) - band;
    podWrite(_title, CGRectMake(r.origin.x + 64 * s, y + (band - font.lineHeight) / 2, r.size.width - 128 * s, font.lineHeight), font, barInk(), NSTextAlignmentCenter);
    // the left key: back where there is somewhere to go back to, else play and pause
    CGRect left = titleKey(NO);
    screenKey(left, 6 * s, NO, [_screenKey isEqualToString:@"left"]);
    [keyInk() setFill];
    BOOL player = !_player.hidden;
    if (_canGoBack || player) [screenGlyph(player ? @"down" : @"back", CGRectMake(CGRectGetMidX(left) - 7.5 * s, CGRectGetMidY(left) - 7.5 * s, 15 * s, 15 * s)) fill];
    else [glyph(_paused ? @"play" : @"pause", CGRectMake(CGRectGetMidX(left) - 7 * s, CGRectGetMidY(left) - 7 * s, 14 * s, 14 * s)) fill];
    // the right key: the page's ⋯, when it has one; on a tab's top page, Settings (the wheel's main menu had it, and
    // Screen has no main menu)
    BOOL settings = !_pageMore && !player && [self litTab] >= 0;
    if (_pageMore || player || settings) {
        CGRect right = titleKey(YES);
        screenKey(right, 6 * s, NO, [_screenKey isEqualToString:@"right"]);
        [keyInk() setFill];
        if (settings) {
            UIImage *gear = [[UIImage systemImageNamed:@"gearshape.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 * s weight:UIImageSymbolWeightSemibold]]
                             imageWithTintColor:keyInk() renderingMode:UIImageRenderingModeAlwaysOriginal];
            [gear drawInRect:CGRectMake(CGRectGetMidX(right) - gear.size.width / 2, CGRectGetMidY(right) - gear.size.height / 2, gear.size.width, gear.size.height)];
        } else [screenGlyph(@"more", CGRectMake(CGRectGetMidX(right) - 8 * s, CGRectGetMidY(right) - 8 * s, 16 * s, 16 * s)) fill];
    }
}

- (void)drawScreenStrip {
    CGRect r = sg_geo.strip;
    CGFloat s = sg_geo.s, x = r.origin.x, y = r.origin.y;
    BOOL black = SGRPodBlack();
    SGRPodGradient(r, black ? hex(0x3A3A3D) : hex(0xF4F4F4), black ? hex(0x1C1C1E) : hex(0xDEDEDE));
    [hex(0xA9AEB3) setFill];
    UIRectFill(CGRectMake(x, y, r.size.width, 1));
    UIColor *ink = black ? hex(0xEEEEEE) : hex(0x000000), *dim = black ? hex(0xA8A8AD) : hex(0x6B6B6B);
    if (!_song.length) {
        podWrite(@"Nothing playing", CGRectMake(x + 16 * s, y + 18 * s, r.size.width - 32 * s, 18 * s), helvetica(14 * s, NO), dim, NSTextAlignmentLeft);
        return;
    }
    if (_art) [_art drawInRect:CGRectMake(x + 8 * s, y + 8 * s, 40 * s, 40 * s)];
    NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:_song attributes:@{NSFontAttributeName: helvetica(14 * s, YES), NSForegroundColorAttributeName: ink}];
    if (_artist.length) [line appendAttributedString:[[NSAttributedString alloc] initWithString:[@" · " stringByAppendingString:_artist] attributes:@{NSFontAttributeName: helvetica(14 * s, NO), NSForegroundColorAttributeName: dim}]];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    [line addAttribute:NSParagraphStyleAttributeName value:style range:NSMakeRange(0, line.length)];
    [line drawInRect:CGRectMake(x + 56 * s, y + 8 * s, r.size.width - 100 * s, 18 * s)];
    CGRect track = stripTrack();
    CGFloat share = _stripSeek >= 0 ? _stripSeek : _share;
    [hex(0xE3E3E3) setFill];
    UIRectFill(track);
    SGRPodGradient(CGRectMake(track.origin.x, track.origin.y, track.size.width * share, track.size.height), black ? hex(0xFF8A8A) : hex(0x8FC3F5), SGRPodHighlight(NO));
    [hex(0x9AA0A6) setStroke];
    UIRectFrame(track);
    NSString *clock = _clock;
    if (_stripSeek >= 0) {
        double length = SGPlayerState().duration;
        long secs = isfinite(length) ? (long)(_stripSeek * length) : 0;
        clock = [NSString stringWithFormat:@"%ld:%02ld", secs / 60, secs % 60];
    }
    podWrite(clock, CGRectMake(CGRectGetMaxX(track) + 8 * s, y + 28 * s, 40 * s, 15 * s), helvetica(12 * s, NO), ink, NSTextAlignmentLeft);
    [ink setFill];
    [glyph(_paused ? @"play" : @"pause", CGRectMake(CGRectGetMaxX(r) - 38 * s, y + 19 * s, 18 * s, 18 * s)) fill];
}

- (void)drawTabs {
    CGRect r = sg_geo.tabs;
    CGFloat s = sg_geo.s;
    SGRPodGradient(r, barTop(), barFoot());
    [barLine() setFill];
    UIRectFill(CGRectMake(r.origin.x, r.origin.y, r.size.width, 1));
    NSInteger lit = [self litTab];
    NSArray<NSString *> *labels = @[@"Home", @"Search", @"Library", @"Create"], *glyphs = @[@"home", @"find", @"lib", @"plus"];
    for (NSUInteger i = 0; i < 4; i++) {
        CGRect t = tabRect(i);
        BOOL on = (NSInteger)i == lit, pressed = [_screenKey isEqualToString:[NSString stringWithFormat:@"tab%lu", (unsigned long)i]];
        if (on || pressed) {
            UIBezierPath *pill = [UIBezierPath bezierPathWithRoundedRect:t cornerRadius:8 * s];
            CGContextRef c = UIGraphicsGetCurrentContext();
            CGContextSaveGState(c);
            [pill addClip];
            SGRPodGradient(t, on ? SGRPodHighlight(YES) : [barFoot() colorWithAlphaComponent:0.6], on ? SGRPodHighlight(NO) : [barFoot() colorWithAlphaComponent:0.9]);
            CGContextRestoreGState(c);
        }
        UIColor *ink = on ? hex(0xFFFFFF) : barInk();
        [ink setFill];
        [screenGlyph(glyphs[i], CGRectMake(CGRectGetMidX(t) - 10 * s, t.origin.y + 6 * s, 20 * s, 20 * s)) fill];
        podWrite(labels[i], CGRectMake(t.origin.x, t.origin.y + 29 * s, t.size.width, 14 * s), helvetica(11 * s, YES), ink, NSTextAlignmentCenter);
    }
}

// A finger on Screen's own parts: the bars' keys, the strip, the tabs, and Now Playing's keys and bars.
- (void)screenTouchBegan:(CGPoint)p {
    CGFloat s = sg_geo.s;
    _screenKey = nil;
    _zone = SGRPodNone;
    if (!_player.hidden) {
        CGPoint pp = [self convertPoint:p toView:_player];
        if (_player.mode != SGRPodPlayerLyrics && CGRectContainsPoint(CGRectInset([self playerBar], -10 * s, -18 * s), p)) {
            _zone = SGRPodSeek;
            _player.seeking = shareAt(p, [self playerBar]);
            [_player setNeedsDisplay];
            return;
        }
        CGRect volume = [_player convertRect:[_player keyRect:@"volume"] toView:self];
        if (_player.mode != SGRPodPlayerLyrics && CGRectContainsPoint(CGRectInset(volume, -10 * s, -16 * s), p)) {
            _zone = SGRPodVolume;
            [_player setVolumeShare:shareAt(p, volume)];
            return;
        }
        if (pp.y >= 0) {
            _screenKey = [_player keyAt:pp];
            _player.pressedKey = _screenKey;
            [_player setNeedsDisplay];
            if (_screenKey) _screenKey = [@"p:" stringByAppendingString:_screenKey];
            return;
        }
    }
    if (CGRectContainsPoint(CGRectInset(titleKey(NO), -12 * s, -10 * s), p)) _screenKey = @"left";
    else if (CGRectContainsPoint(CGRectInset(titleKey(YES), -12 * s, -10 * s), p)) _screenKey = @"right";
    else if (CGRectContainsPoint(sg_geo.strip, p) && _player.hidden) {
        _zone = SGRPodStrip;
        _touch = p;
        return;
    } else if (CGRectContainsPoint(sg_geo.tabs, p)) {
        CGFloat w = sg_geo.tabs.size.width / 4;
        _screenKey = [NSString stringWithFormat:@"tab%d", (int)MIN(3, MAX(0, floor((p.x - sg_geo.tabs.origin.x) / w)))];
    }
    if (_screenKey) [self redrawBars];
}

- (void)screenTouchMoved:(CGPoint)p {
    if (_zone == SGRPodVolume) [_player setVolumeShare:shareAt(p, [_player convertRect:[_player keyRect:@"volume"] toView:self])];
}

- (void)screenTouchEnded:(CGPoint)p {
    NSString *key = _screenKey;
    _screenKey = nil;
    _player.pressedKey = nil;
    [_player setNeedsDisplay];
    [self redrawBars];
    if (!key) return;
    [_click selectionChanged];
    SGTrace(@"pod", @"screen key %@", key);
    id<SPTPlayer> player = (id<SPTPlayer>)SGKaraokePlayer();
    if ([key isEqualToString:@"left"]) {
        if (!_player.hidden || _canGoBack) [self back];
        else [self press:@"play"];
    } else if ([key isEqualToString:@"right"] && !_player.hidden) {
        [self hold];
    } else if ([key isEqualToString:@"right"]) {
        UIView *more = pageMore();
        SGTrace(@"pod", @"page's ⋯: %@", more ? NSStringFromClass(more.class) : @"none");
        if (more) tapView(more);
        else if ([self litTab] >= 0) {
            UIViewController *front = frontNavigation().topViewController ?: frontController();
            SGOpenModSettings(front.viewIfLoaded ?: sg_screen);
        }
    } else if ([key hasPrefix:@"tab"]) {
        NSUInteger i = (NSUInteger)[key substringFromIndex:3].integerValue;
        if (presenting()) [topPresented() dismissViewControllerAnimated:NO completion:nil];
        openTab(screenTabs()[i]);
    } else if ([key isEqualToString:@"p:prev"]) [player skipToPreviousTrackWithOptions:nil];
    else if ([key isEqualToString:@"p:next"]) [player skipToNextTrackWithOptions:nil];
    else if ([key isEqualToString:@"p:play"]) [self press:@"play"];
    else if ([key isEqualToString:@"p:shuffle"]) [player setShufflingContext:!SGPlayerState().options.shufflingContext];
    else if ([key isEqualToString:@"p:repeat"]) {
        // off, then the playlist or album, then the song, then off, the way Spotify's button goes
        SPTPlayerState *state = SGPlayerState();
        if (state.options.repeatingTrack) { [player setRepeatingTrack:NO]; [player setRepeatingContext:NO]; }
        else if (state.options.repeatingContext) [player setRepeatingTrack:YES];
        else [player setRepeatingContext:YES];
    } else if ([key isEqualToString:@"p:lyrics"]) {
        _player.mode = _player.mode == SGRPodPlayerLyrics ? SGRPodPlayerVolume : SGRPodPlayerLyrics;
    } else if ([key isEqualToString:@"p:device"]) SGRDeckPress(topPresented().viewIfLoaded, @"Components.ConnectButtonOutputSwitcher");
    else if ([key isEqualToString:@"p:queue"]) SGRDeckPress(topPresented().viewIfLoaded, @"QueueButtonNowPlaying");
    [self tickSoon];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self->_player refresh]; });
}

#pragma mark state

- (void)tick {
    CFTimeInterval started = CACurrentMediaTime();
    // the bar draws its row's words and cover, which come in late (a shortcut's cover and name): drawn again with them;
    // a row the list has made again is swapped for the one now under the bar
    if (!_cursor.hidden && _cursor.row) {
        UIView *row = _cursor.row;
        if (!row.window || row.hidden || row.alpha < 0.05) {
            UIScrollView *list = frontList();
            NSArray<UIView *> *rows = list ? rowsOf(list, NO) : @[];
            NSInteger at = [self rowUnderCursorIn:rows];
            if (at != NSNotFound) _cursor.row = rows[(NSUInteger)at];
        }
        [_cursor setNeedsDisplay];
    }
    SPTPlayerState *state = SGPlayerState();
    NSString *artist = nil, *song = SGRDeckSong(&artist);
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position;
    CGFloat share = state.duration > 0 ? at / state.duration : 0;
    share = isfinite(share) ? MIN(1, MAX(0, share)) : 0;
    long secs = isfinite(at) ? MAX(0, (long)at) : 0;
    NSString *clock = [NSString stringWithFormat:@"%ld:%02ld", secs / 60, secs % 60];
    NSString *title = screenTitle();
    UIImage *art = SGRNowPlayingArtwork(NULL, NULL);
    __block BOOL changed = ![title isEqualToString:_title] || ![song ?: @"" isEqualToString:_song ?: @""] || ![clock isEqualToString:_clock]
        || state.isPaused != _paused || art != _art || fabs(share - _share) > 0.002;
    if (SGRPodScreenOnly()) {
        BOOL back = presenting() || frontNavigation().viewControllers.count > 1;
        UIView *more = !_player.hidden ? nil : pageMore();
        NSInteger lit = [self litTab];
        static NSInteger lastLit = -2;
        if (back != _canGoBack || more != _pageMore || lit != lastLit) changed = YES;
        _canGoBack = back;
        _pageMore = more;
        lastLit = lit;
    }
    {
        BOOL sheet = presenting() && ![NSStringFromClass(topPresented().class) containsString:@"NowPlayingOverlay"];
        if (sheet != sg_sheetUp) {
            SGTrace(@"pod", @"sheet %@: %@", sheet ? @"up" : @"gone", topPresented().class);
            sg_sheetUp = sheet;
            sg_screen.frame = screenWindowFrame();
            // Spotify's own tab bar, under the sheet now the window reaches the foot (alpha: Encore stacks crash on hidden)
            UIView *bar = findView(sg_screen, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"TabBarContainer.stackView"]; });
            bar.alpha = sheet ? 0 : 1;
            [self coverPlayer:sheet];
            [self setNeedsDisplay];
        }
    }
    _title = title;
    _song = song;
    _artist = artist;
    _clock = clock;
    _paused = state.isPaused;
    _share = share;
    _art = art;
    if (changed) {
        [self redrawBars];
        if (_menuShown) [self redrawHole];
    }
    BOOL player = presenting() && [title isEqualToString:@"Now Playing"] && !_menuShown;
    if (player == _player.hidden) {
        SGTrace(@"pod", @"now playing %@ (%@)", player ? @"shown" : @"gone", topPresented().class);
        _player.hidden = !player;
        [self redrawBars];
        if (player) {
            [self clearCursor];
            _player.transform = CGAffineTransformMakeTranslation(_playerClip.bounds.size.width, 0);
            [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ self->_player.transform = CGAffineTransformIdentity; } completion:nil];
        }
    }
    if (_cursor.row) {
        if (frontList() != _list) [self clearCursor];
        else [_cursor setNeedsDisplay];   // a cover that has loaded since
    }
    CFTimeInterval cost = (CACurrentMediaTime() - started) * 1000;
    if (cost > 4) SGTrace(@"pod", @"tick took %.1f ms", cost);
}

- (void)showMenu:(BOOL)shown {
    if (shown == _menuShown) return;
    _menuShown = shown;
    SGTrace(@"pod", @"main menu %@", shown ? @"shown" : @"hidden");
    [self setNeedsDisplay];
    CGRect home = _clip.bounds, left = CGRectOffset(home, -home.size.width, 0);
    [_menu.layer removeAllAnimations];
    if (shown) {
        [self clearCursor];
        _menu.frame = left;
        _menu.hidden = NO;
        [_menu setNeedsDisplay];
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ self->_menu.frame = home; } completion:nil];
    } else {
        [UIView animateWithDuration:0.22 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{ self->_menu.frame = left; }
                         completion:^(BOOL done) { if (!self->_menuShown) { self->_menu.hidden = YES; self->_menu.frame = home; } }];
    }
}

- (void)pickMenuRow:(NSInteger)row {
    if (row < 0 || row >= (NSInteger)kMenu().count) return;
    NSString *name = kMenu()[(NSUInteger)row];
    [self showMenu:NO];
    if (row <= 3) openTab(name);
    else if (row == 4) {
        // from Spotify's front page, so Settings goes onto Spotify's navigation in the hole (Pod's window is no page's)
        UIViewController *front = frontNavigation().topViewController ?: frontController();
        SGTrace(@"pod", @"menu: Settings from %@ (Pod's window key: %d, Spotify's: %d)", front.class, self.window.isKeyWindow, sg_screen.isKeyWindow);
        SGOpenModSettings(front.viewIfLoaded ?: sg_screen);
    }
    else {
        openPlayer();
        [self tickSoon];
    }
}

#pragma mark the wheel

- (void)back {
    if (_menuShown) {
        [self showMenu:NO];
        return;
    }
    if (!_player.hidden && _player.mode != SGRPodPlayerVolume) {
        _player.mode = SGRPodPlayerVolume;
        [_player refresh];
        return;
    }
    if (presenting()) {
        SGTrace(@"pod", @"MENU: dismiss %@", topPresented().class);
        [topPresented() dismissViewControllerAnimated:YES completion:nil];
        return;
    }
    UINavigationController *nav = frontNavigation();
    if (nav.viewControllers.count > 1) {
        SGTrace(@"pod", @"MENU: back from %@", nav.topViewController.class);
        [nav popViewControllerAnimated:YES];
        return;
    }
    if (SGRPodScreenOnly()) return;   // Screen has the tabs where the wheel had its main menu
    _menuRow = 0;
    NSString *tab = tabName(SGSelectedTabItemID(sg_screen));
    if (tab) _menuRow = (NSInteger)MAX(0, (NSInteger)[kMenu() indexOfObject:tab]);
    if (_menuRow == (NSInteger)NSNotFound) _menuRow = 0;
    [self showMenu:YES];
}

- (void)press:(NSString *)button {
    id<SPTPlayer> player = (id<SPTPlayer>)SGKaraokePlayer();
    SGTrace(@"pod", @"wheel %@", button);
    if ([button isEqualToString:@"menu"]) [self back];
    else if ([button isEqualToString:@"prev"]) [player skipToPreviousTrackWithOptions:nil];
    else if ([button isEqualToString:@"next"]) [player skipToNextTrackWithOptions:nil];
    else if ([button isEqualToString:@"play"]) {
        if (SGPlayerState().isPaused) [player resume:nil];
        else [player pause:nil];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self tick]; });
}

- (void)select {
    if (_menuShown) {
        [self pickMenuRow:_menuRow];
        return;
    }
    if (!_player.hidden) {
        _player.mode = (_player.mode + 1) % 3;
        SGTrace(@"pod", @"now playing mode %ld", (long)_player.mode);
        [_player refresh];
        return;
    }
    if (_cursor.row.window) [self openRow];
    else [self moveCursor:0];
}

// The menu of what is shown: the player's ⋯, or the page's.
- (void)hold {
    _held = YES;
    // Pod's Now Playing: the player's own ⋯ (a Tertiary with the identifier "Context menu", labelled "Open the Context
    // Menu", which the search below missed: tree of 2026-12-15), pressed the way the redesign's deck does
    if (!_player.hidden) {
        SGTrace(@"pod", @"centre held on Now Playing: the player's menu");
        [_click selectionChanged];
        SGRDeckPress(topPresented().viewIfLoaded, @"Context menu");
        return;
    }
    UIView *root = _cursor.row.window ? _cursor.row : presenting() ? topPresented().viewIfLoaded : sg_screen;
    UIView *more = findView(root, ^BOOL(UIView *v) {
        if (!v.window || v.alpha < 0.05 || v.hidden) return NO;
        NSString *label = v.accessibilityLabel, *identifier = v.accessibilityIdentifier;
        CGRect frame = [v convertRect:v.bounds toView:nil];
        if (CGRectGetMinY(frame) > sg_geo.hole.size.height) return NO;   // under the face
        // a label alone only on a control: an album's song row (a RetrievalRow element) is labelled "More options" too,
        // and the hold found it and had no way to tap it (trace of 2026-12-15)
        BOOL control = [v isKindOfClass:UIControl.class];
        return (control && ([label isEqualToString:@"Context menu"] || [label hasPrefix:@"More options"])) || [identifier isEqualToString:@"now-playing-context-menu-button"]
            || [identifier.lowercaseString containsString:@"contextmenu"] || [identifier.lowercaseString containsString:@"context-menu"];
    });
    SGTrace(@"pod", @"centre held: %@", more ? NSStringFromClass(more.class) : @"no menu shown");
    if (more) {
        [_click selectionChanged];
        tapView(more);
    }
}

- (void)turn:(NSInteger)steps {
    [_click selectionChanged];
    if (_menuShown) {
        _menuRow = MAX(0, MIN((NSInteger)kMenu().count - 1, _menuRow + steps));
        [self redrawHole];
        return;
    }
    if (!_player.hidden && _player.mode == SGRPodPlayerVolume) {
        [_player turnVolume:steps];
        return;
    }
    if (!_player.hidden) {
        // the player: the ring scrubs, five seconds a step
        SPTPlayerState *state = SGPlayerState();
        double at = state.isPaused ? state.positionAsOfTimestamp : state.position;
        if (state.duration > 0) [(id<SPTPlayer>)SGKaraokePlayer() seekTo:MAX(0, MIN(state.duration - 1, at + steps * 5))];
        dispatch_async(dispatch_get_main_queue(), ^{ [self->_player refresh]; });
        return;
    }
    [self moveCursor:steps];
}

static CGFloat angleOf(CGPoint p) {
    return atan2(p.y - sg_geo.centre.y, p.x - sg_geo.centre.x);
}

// Where a finger on a bar would seek to, 0 to 1.

- (CGRect)playerBar {
    return [_player convertRect:[_player seekBar] toView:self];
}

static void seekTo(CGFloat share) {
    SPTPlayerState *state = SGPlayerState();
    if (state.duration <= 0 || !isfinite(state.duration)) return;
    SGTrace(@"pod", @"seek to %.0f of %.0f s", share * state.duration, state.duration);
    [(id<SPTPlayer>)SGKaraokePlayer() seekTo:MIN(state.duration - 1, share * state.duration)];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [touches.anyObject locationInView:self];
    if (SGRPodScreenOnly()) {
        _touching = YES;
        [_click prepare];
        [self screenTouchBegan:p];
        if (_zone != SGRPodStrip) return;
        _stripSeek = -1;
        return;
    }
    CGFloat d = hypot(p.x - sg_geo.centre.x, p.y - sg_geo.centre.y), s = sg_geo.s;
    _touch = p;
    _touching = YES;
    _scrolled = _held = NO;
    _turned = 0;
    _zone = d <= sg_geo.button ? SGRPodCentre : d <= sg_geo.ring ? SGRPodRing : SGRPodNone;
    // the bars take a drag: Now Playing's anywhere a finger's width around it, the strip's anywhere on the strip
    if (_zone == SGRPodNone && !_player.hidden && CGRectContainsPoint(CGRectInset([self playerBar], -10 * s, -18 * s), p)) {
        _zone = SGRPodSeek;
        _player.seeking = shareAt(p, [self playerBar]);
        [_player setNeedsDisplay];
        return;
    }
    if (_zone == SGRPodNone && !_menuShown && _player.hidden && CGRectContainsPoint(sg_geo.strip, p)) {
        _zone = SGRPodStrip;
        _touch = p;
        return;
    }
    _angle = angleOf(p);
    [_click prepare];
    if (_zone == SGRPodCentre) {
        __weak SGRPodFace *weakSelf = self;
        _hold = [NSTimer scheduledTimerWithTimeInterval:0.55 repeats:NO block:^(NSTimer *timer) { [weakSelf hold]; }];
    }
    if (_zone != SGRPodNone) [self redrawWheel];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [touches.anyObject locationInView:self];
    if (SGRPodScreenOnly() && _zone != SGRPodSeek && _zone != SGRPodStrip) {
        [self screenTouchMoved:p];
        return;
    }
    if (_zone == SGRPodSeek) {
        _player.seeking = shareAt(p, [self playerBar]);
        [_player setNeedsDisplay];
        return;
    }
    if (_zone == SGRPodStrip) {
        // a sideways drag seeks; a tap opens the player
        if (_stripSeek < 0 && (fabs(p.x - _touch.x) < 6 * sg_geo.s || [self onStripKey:_touch])) return;
        _stripSeek = shareAt(p, stripTrack());
        [self setNeedsDisplayInRect:sg_geo.strip];
        return;
    }
    _touch = p;
    if (_zone != SGRPodRing) return;
    CGFloat a = angleOf(p), delta = a - _angle;
    if (delta > M_PI) delta -= 2 * M_PI;
    if (delta < -M_PI) delta += 2 * M_PI;
    _angle = a;
    _turned += delta;
    [self redrawWheel];
    if (!_scrolled && fabs(_turned) < 0.15) return;
    if (!_scrolled) { _scrolled = YES; _step = 0; }
    _step += delta;
    CGFloat notch = M_PI / 12;   // 15 degrees a step, 24 to the turn
    NSInteger steps = 0;
    while (_step >= notch) { steps++; _step -= notch; }
    while (_step <= -notch) { steps--; _step += notch; }
    if (steps) [self turn:steps];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    CGPoint p = [touches.anyObject locationInView:self];
    [_hold invalidate];
    _hold = nil;
    _touching = NO;
    SGRPodZone zone = _zone;
    _zone = SGRPodNone;
    if (SGRPodScreenOnly() && zone != SGRPodSeek && zone != SGRPodStrip) {
        if (zone != SGRPodVolume) [self screenTouchEnded:p];
        return;
    }
    if (zone == SGRPodSeek) {
        seekTo(shareAt(p, [self playerBar]));
        // the bar holds where it was let go until the player has moved there
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            self->_player.seeking = -1;
            [self->_player setNeedsDisplay];
        });
        return;
    }
    if (zone == SGRPodStrip) {
        if (_stripSeek >= 0) {
            seekTo(shareAt(p, stripTrack()));
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                self->_stripSeek = -1;
                [self setNeedsDisplayInRect:sg_geo.strip];
            });
        } else if ([self onStripKey:_touch]) {
            [self press:@"play"];
            [self tickSoon];
        } else {
            openPlayer();
            [self tickSoon];
        }
        return;
    }
    [self redrawWheel];
    if (zone == SGRPodCentre && !_held) [self select];
    else if (zone == SGRPodRing && !_scrolled) {
        CGFloat dx = p.x - sg_geo.centre.x, dy = p.y - sg_geo.centre.y;
        if (fabs(dy) >= fabs(dx)) [self press:dy < 0 ? @"menu" : @"play"];
        else [self press:dx < 0 ? @"prev" : @"next"];
    } else if (zone == SGRPodNone) {
        if (CGRectContainsPoint(sg_geo.strip, p) && [self onStripKey:p]) {
            [self press:@"play"];
            [self tickSoon];
        } else if (CGRectContainsPoint(sg_geo.strip, p)) {
            if (_menuShown) [self showMenu:NO];
            openPlayer();
            [self tickSoon];
        } else if (CGRectContainsPoint(sg_geo.title, p)) [self back];
        else if (_menuShown && CGRectContainsPoint(sg_geo.hole, p)) {
            CGFloat half = round(sg_geo.hole.size.width / 2);
            if (p.x < sg_geo.hole.origin.x + half) [self pickMenuRow:(NSInteger)floor((p.y - sg_geo.hole.origin.y) / round(36 * sg_geo.s))];
            else { [self showMenu:NO]; openPlayer(); [self tickSoon]; }
        }
    }
}

// The strip's play/pause glyph (drawn at x 318, 14 wide), with a finger's width around it: it plays or pauses there, as
// the owner asked (2026-12-12); the rest of the strip opens Now Playing.
- (BOOL)onStripKey:(CGPoint)p {
    CGRect r = sg_geo.strip;
    if (SGRPodScreenOnly()) return CGRectContainsPoint(r, p) && p.x >= CGRectGetMaxX(r) - 56 * sg_geo.s;
    return CGRectContainsPoint(r, p) && p.x >= r.origin.x + 300 * sg_geo.s;
}

- (void)tickSoon {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self tick]; });
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [_hold invalidate];
    _hold = nil;
    _touching = NO;
    _zone = SGRPodNone;
    _player.seeking = -1;
    _stripSeek = -1;
    [self setNeedsDisplay];
}
@end

@implementation SGRPodMenuView
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = YES;
    self.userInteractionEnabled = NO;
    self.contentMode = UIViewContentModeRedraw;
    return self;
}
- (void)drawRect:(CGRect)rect {
    CGContextTranslateCTM(UIGraphicsGetCurrentContext(), -sg_geo.hole.origin.x, -sg_geo.hole.origin.y);
    [self.face drawMenu];
}
@end

#pragma mark - putting it together

static SGRPodWindow *sg_face;

// Spotify's two bars, under the face: how much of its window they take below the page, measured off the window.
static void measureBars(void) {
    UIWindow *w = sg_screen;
    if (!w) return;
    CGFloat H = w.bounds.size.height;
    UIView *tabs = findView(w, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"TabBarContainer.stackView"]; });
    UIView *holder = findView(w, ^BOOL(UIView *v) {
        NSString *name = NSStringFromClass(v.class);
        return [name containsString:@"NowPlaying_BarPage"] && [name containsString:@"TouchPassthroughView"] && v.bounds.size.height >= 40 && v.bounds.size.height < 120;
    });
    CGFloat top = H;
    if (holder) top = MIN(top, [holder convertRect:holder.bounds toView:w].origin.y);
    else if (tabs) top = MIN(top, [tabs convertRect:tabs.bounds toView:w].origin.y - 64);
    CGFloat under = round(H - top);
    if (!holder && !tabs) return;
    if (under < 40 || under > 220 || fabs(under - sg_under) < 1) return;
    SGTrace(@"pod", @"bars take %.0f under the page (was %.0f; tabs %@, holder %@)", under, sg_under,
            tabs ? NSStringFromCGRect([tabs convertRect:tabs.bounds toView:w]) : @"-", holder ? NSStringFromCGRect([holder convertRect:holder.bounds toView:w]) : @"-");
    sg_under = under;
    w.frame = screenWindowFrame();
}

static void place(UIWindow *main) {
    UIWindowScene *scene = main.windowScene;
    if (!scene) return;
    CGRect display = scene.coordinateSpace.bounds;
    CGFloat safeTop = 0, safeBottom = 0;
    for (UIWindow *w in scene.windows) {
        safeTop = MAX(safeTop, w.safeAreaInsets.top);
        safeBottom = MAX(safeBottom, w.safeAreaInsets.bottom);
    }
    sg_geo = geometryFor(display, safeTop, safeBottom);
    sg_screen = main;
    sg_placed = YES;
    main.frame = screenWindowFrame();
    main.clipsToBounds = YES;
    if (!sg_face || sg_face.windowScene != scene) {
        sg_face = [[SGRPodWindow alloc] initWithWindowScene:scene];
        sg_face.windowLevel = UIWindowLevelNormal + 0.5;
        sg_face.backgroundColor = UIColor.clearColor;
        sg_face.overrideUserInterfaceStyle = SGRPodBlack() ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        SGRPodRoot *root = [SGRPodRoot new];
        SGRPodFace *face = [[SGRPodFace alloc] initWithFrame:display];
        face.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        root.view = face;
        sg_face.rootViewController = root;
        sg_face.face = face;
        sg_face.hidden = NO;
        [face tick];
        [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) { [sg_face.face tick]; }];
        UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    }
    sg_face.frame = display;
    SGRSetTabBarGradientVisible(NO);
    SGTrace(@"pod", @"screen %@ in %@, safe top %.0f", NSStringFromCGRect(main.frame), NSStringFromCGRect(display), safeTop);
    for (NSNumber *wait in @[@0.5, @1.5, @3, @6]) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ measureBars(); });
}

static BOOL isSpotifyMain(UIWindow *w) {
    return [w.accessibilityIdentifier isEqualToString:@"spotify-main-window"] || [NSStringFromClass(w.class) containsString:@"RootUIInternalImpl"];
}

%hook UIWindow
- (void)setFrame:(CGRect)frame {
    if (sg_placed && self == sg_screen) frame = screenWindowFrame();
    %orig(frame);
}
- (void)becomeKeyWindow {
    %orig;
    if (isSpotifyMain(self) && (!sg_placed || sg_screen != self)) place(self);
}
%end

// Only what a click-wheel player animates moves: pages still slide sideways in and out (Spotify's navigation), the main
// menu and Now Playing slide (the face's own); a sheet or a player has no slide up on an iPod, so it is simply there.
%hook UIViewController
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    %orig(controller, NO, completion);
}
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(void (^)(void))completion {
    %orig(NO, completion);
}
%end

// The page's bottom gradient over the bars would fade the foot of the hole.
%hook _TtC23NavigationUI_TabBarImpl18TabBarGradientView
- (void)setAlpha:(CGFloat)alpha {
    %orig(0);
}
- (void)didMoveToWindow {
    %orig;
    ((UIView *)self).alpha = 0;
}
%end

// Library's filter chips draw on dark glass, which on Pod's white screen reads as a black pill with black words:
// a light grey pill instead (tree of 2026-12-12: FilterChipView > r=16 clip > ChipGlassView, then the label).
%hook _TtC28EncoreConsumerMobile_BaseKit14FilterChipView
- (void)layoutSubviews {
    %orig;
    SGForEachView((UIView *)self, ^(UIView *v) {
        if ([NSStringFromClass(v.class) hasSuffix:@"ChipGlassView"]) {
            v.alpha = 0;
            v.superview.backgroundColor = hex(0xE6E9EC);
            v.superview.layer.borderWidth = 0.5;
            v.superview.layer.borderColor = hex(0xA7ADB3).CGColor;
        }
    });
}
%end

static BOOL onBrowsePage(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) if ([v.accessibilityIdentifier hasPrefix:@"BrowsePageViewController"]) return YES;
    return NO;
}

// Search's field is a button under a blur that draws dark glass on Pod's white screen (tree of 2026-12-12:
// Tertiary id SearchHeaderFind.SearchBar > UIVisualEffectView): the blur goes, the theme's white field stays.
%hook _TtCCE16Encore_ButtonKitO16EncoreFoundation6Encore6Button8Tertiary
- (void)layoutSubviews {
    %orig;
    UIView *me = (UIView *)self;
    if (![me.accessibilityIdentifier isEqualToString:@"SearchHeaderFind.SearchBar"]) return;
    for (UIView *v in me.subviews) if ([v isKindOfClass:UIVisualEffectView.class]) v.alpha = 0;
    if (onBrowsePage(me) && me.alpha != 0) me.alpha = 0;
}
// On Search's first page Pod draws its own field and hides Spotify's header, which holds this one; but Spotify fades its
// header back in on Cancel and it was seen there, mid-screen, until the list laid out again (owner's screenshot,
// 2026-12-12). The field itself stays unseen on that page; Pod's field still presses it (SGRActivate needs no alpha).
- (void)setAlpha:(CGFloat)alpha {
    UIView *me = (UIView *)self;
    if (alpha != 0 && [me.accessibilityIdentifier isEqualToString:@"SearchHeaderFind.SearchBar"] && onBrowsePage(me)) alpha = 0;
    %orig(alpha);
}
- (void)didMoveToWindow {
    %orig;
    UIView *me = (UIView *)self;
    if (me.window && [me.accessibilityIdentifier isEqualToString:@"SearchHeaderFind.SearchBar"] && onBrowsePage(me)) me.alpha = 0;
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGRPodTheme()) return;
    %init;
    SGRequireClasses(@[@"_TtC23NavigationUI_TabBarImpl18TabBarGradientView"]);
    if (SGTraceOn(@"pod")) traceFTPSelect();
}

UIImage *SGRPodPlayerPicture(CGRect *frame) {
    return sg_screen && sg_face.face ? [sg_face.face playerPicture:frame] : nil;
}
