// Spotify's Connect sheet (the device picker) in the theme's look, to the concept approved on 2026-12-11
// (docs/concepts/connect/index.html): Amp '97's output window, Terminal's :connect pane in its three looks, Lucid's glass and
// Apple Music's grouped rows. The Spotify theme keeps Spotify's sheet.
//
// The sheet is SwiftUI (tree 2026-12-11: sheet-view > ... > _UIHostingView<DevicePickerElement> holding a
// CellTrackingCollectionView of UIHostingConfiguration cells, and a floating toolbar with Start a Jam and Bluetooth and
// AirPlay), so nothing in it can be restyled and its text is in no label. SwiftUI builds accessibility elements for it once
// the app's accessibility is on: with it on, the driver's ax read the sheet's nodes with their text and frames ("Connect",
// "This iPhone", "Normal", "9 – Drake", "Collapse message", "On other networks", "Tap to select device echo", "Open context
// menu for echo", "Start a Jam, Premium", "Bluetooth and Airplay"). So while the sheet is up, accessibility is on (put back as
// it was after), a canvas over the whole sheet draws the theme's version of what those nodes say where they are, and lets
// every touch through to Spotify's own rows underneath: choosing a device, the ⋯ menus, Jam and AirPlay stay Spotify's.
// If no node comes within 2 s the canvas goes and Spotify's sheet shows.
#import <objc/runtime.h>
#import <dlfcn.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Pod/Pod.h"

typedef NS_ENUM(NSInteger, SGRConnectLook) { SGRConnectNone, SGRConnectAmp, SGRConnectTerm, SGRConnectLucid, SGRConnectApple, SGRConnectPod };

static SGRConnectLook sgr_connectLook;

#pragma mark - what the sheet says

@interface SGRConnectNode : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) CGRect frame;   // in the canvas
@end
@implementation SGRConnectNode
@end

// One device row, a heading, the message ("Play on your devices") or a key; frames in the canvas.
@interface SGRConnectModel : NSObject
@property (nonatomic, strong) SGRConnectNode *title, *name, *badge, *detail, *jam, *bluetooth;
@property (nonatomic) BOOL jamPremium;
@property (nonatomic) CGRect list;   // the collection view, rows outside it are not drawn
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *rows;   // kind: device/heading/message, text, row, more (NSValue rects)
@end
@implementation SGRConnectModel
@end

static void sgrAxWalk(id element, NSInteger depth, NSMutableArray *out) {
    if (out.count > 200 || depth > 40) return;
    if ([element isAccessibilityElement] && [element accessibilityLabel].length) [out addObject:element];
    NSInteger n = [element accessibilityElementCount];
    if (n != NSNotFound && n > 0) {
        for (NSInteger i = 0; i < n; i++) sgrAxWalk([element accessibilityElementAtIndex:i], depth + 1, out);
    } else if ([element isKindOfClass:UIView.class]) {
        for (UIView *sub in ((UIView *)element).subviews) {
            if ([sub isKindOfClass:SGRTermCanvas.class]) continue;
            sgrAxWalk(sub, depth + 1, out);
        }
    }
}

static UICollectionView *sgrList(UIView *view) {
    if ([view isKindOfClass:UICollectionView.class]) return (UICollectionView *)view;
    for (UIView *sub in view.subviews) {
        UICollectionView *found = sgrList(sub);
        if (found) return found;
    }
    return nil;
}

static NSString *sgrAfter(NSString *text, NSString *prefix) {
    return [text hasPrefix:prefix] ? [text substringFromIndex:prefix.length] : nil;
}

static SGRConnectModel *sgrRead(UIView *sheet, UIView *canvas) {
    NSMutableArray *elements = [NSMutableArray array];
    sgrAxWalk(sheet, 0, elements);
    if (!elements.count) return nil;
    SGRConnectModel *m = [SGRConnectModel new];
    m.rows = [NSMutableArray array];
    UICollectionView *list = sgrList(sheet);
    m.list = list ? [canvas convertRect:list.bounds fromView:list] : CGRectZero;
    id<UICoordinateSpace> screen = UIScreen.mainScreen.coordinateSpace;
    NSMutableDictionary<NSString *, NSValue *> *mores = [NSMutableDictionary dictionary];
    NSMutableArray<SGRConnectNode *> *above = [NSMutableArray array];
    for (id e in elements) {
        SGRConnectNode *node = [SGRConnectNode new];
        node.text = [e accessibilityLabel];
        node.frame = [canvas convertRect:[e accessibilityFrame] fromCoordinateSpace:screen];
        NSString *text = node.text, *name;
        BOOL inList = list && CGRectGetMidY(node.frame) > CGRectGetMinY(m.list) - 1 && CGRectGetMidY(node.frame) < CGRectGetMaxY(m.list) + 1;
        if ((name = sgrAfter(text, @"Open context menu for "))) { mores[name] = [NSValue valueWithCGRect:node.frame]; continue; }
        if ((name = sgrAfter(text, @"Tap to select device "))) {
            [m.rows addObject:@{@"kind" : @"device", @"text" : name, @"node" : [NSValue valueWithCGRect:node.frame]}];
            continue;
        }
        if ([text hasPrefix:@"Start a Jam"]) { m.jam = node; m.jamPremium = [text containsString:@"Premium"]; continue; }
        if ([text hasPrefix:@"Bluetooth"]) { m.bluetooth = node; continue; }
        if (inList) {
            // the message card is one button, its own label hidden behind "Collapse message" / "Expand message"
            BOOL message = [text hasSuffix:@" message"];
            [m.rows addObject:@{@"kind" : message ? @"message" : @"heading", @"text" : message ? @"Play on your devices" : text,
                                @"node" : [NSValue valueWithCGRect:node.frame]}];
            continue;
        }
        if (list && CGRectGetMinY(node.frame) < CGRectGetMinY(m.list)) [above addObject:node];
    }
    // above the list: the title, then the device that plays, its badge (short) and what it plays
    for (SGRConnectNode *node in above) {
        if (!m.title) m.title = node;
        else if (!m.name) m.name = node;
        else if (node.frame.size.height <= 16 && !m.badge) m.badge = node;
        else if (!m.detail) m.detail = node;
    }
    // a row is its cell's whole height
    NSArray<UICollectionViewCell *> *cells = list.visibleCells;
    for (NSUInteger i = 0; i < m.rows.count; i++) {
        NSMutableDictionary *row = [m.rows[i] mutableCopy];
        CGRect node = [row[@"node"] CGRectValue];
        CGRect bounds = CGRectMake(0, CGRectGetMinY(node) - 8, canvas.bounds.size.width, node.size.height + 16);
        for (UICollectionViewCell *cell in cells) {
            CGRect f = [canvas convertRect:cell.bounds fromView:cell];
            if (CGRectContainsPoint(f, CGPointMake(CGRectGetMidX(f), CGRectGetMidY(node)))) { bounds = f; break; }
        }
        row[@"row"] = [NSValue valueWithCGRect:bounds];
        if (mores[row[@"text"]]) row[@"more"] = mores[row[@"text"]];
        m.rows[i] = row;
    }
    return m;
}

static NSString *sgrSignature(SGRConnectModel *m) {
    NSMutableString *s = [NSMutableString string];
    for (SGRConnectNode *n in @[m.title ?: NSNull.null, m.name ?: NSNull.null, m.badge ?: NSNull.null, m.detail ?: NSNull.null, m.jam ?: NSNull.null, m.bluetooth ?: NSNull.null]) {
        if ([n isKindOfClass:SGRConnectNode.class]) [s appendFormat:@"%@%.0f,%.0f|", n.text, n.frame.origin.x, n.frame.origin.y];
    }
    for (NSDictionary *row in m.rows) [s appendFormat:@"%@%@%.0f|", row[@"kind"], row[@"text"], [row[@"row"] CGRectValue].origin.y];
    return s;
}

#pragma mark - drawing

static void sgrText(NSString *text, CGRect rect, UIFont *font, UIColor *color, NSTextAlignment way, CGFloat kern) {
    if (!text.length) return;
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = way;
    p.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *a = @{NSFontAttributeName : font, NSForegroundColorAttributeName : color, NSParagraphStyleAttributeName : p, NSKernAttributeName : @(kern)};
    CGFloat h = ceil(font.lineHeight);
    [text drawWithRect:CGRectMake(rect.origin.x, round(CGRectGetMidY(rect) - h / 2), rect.size.width, h)
               options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine attributes:a context:nil];
}

static CGFloat sgrWidth(NSString *text, UIFont *font, CGFloat kern) {
    return ceil([text sizeWithAttributes:@{NSFontAttributeName : font, NSKernAttributeName : @(kern)}].width);
}

// blended: UIRectFill copies, and a see-through colour would let Spotify's sheet show under the canvas
static void sgrFill(CGRect rect, UIColor *color) { [color setFill]; UIRectFillUsingBlendMode(rect, kCGBlendModeNormal); }
static void sgrRound(CGRect rect, CGFloat radius, UIColor *fill, UIColor *rim) {
    UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius];
    if (fill) { [fill setFill]; [p fill]; }
    if (rim) {
        UIBezierPath *r = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(rect, 0.5, 0.5) cornerRadius:radius];
        r.lineWidth = 1;
        [rim setStroke];
        [r stroke];
    }
}

static void sgrSymbol(NSString *name, CGRect rect, CGFloat side, UIColor *color) {
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:side weight:UIImageSymbolWeightSemibold]];
    if (!image) return;
    image = [image imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGSize s = image.size;
    [image drawInRect:CGRectMake(round(CGRectGetMidX(rect) - s.width / 2), round(CGRectGetMidY(rect) - s.height / 2), s.width, s.height)];
}

static UIColor *sgrHex(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

static void sgrCover(CGRect rect, CGFloat radius, UIColor *fallback) {
    UIImage *art = SGRNowPlayingArtwork(NULL, NULL);
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    [[UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:radius] addClip];
    if (art) [art drawInRect:rect];
    else { sgrFill(rect, fallback); sgrSymbol(@"music.note", rect, rect.size.width * 0.4, UIColor.whiteColor); }
    CGContextRestoreGState(c);
}

// the bottom 58 pt of a key's node: Start a Jam's node also holds the Premium badge over it
static CGRect sgrKey(SGRConnectNode *n) {
    CGRect r = n.frame;
    return CGRectMake(r.origin.x, CGRectGetMaxY(r) - MIN(58, r.size.height), r.size.width, MIN(58, r.size.height));
}

static NSString *sgrDeviceSymbol(NSString *name) {
    return [name.lowercaseString containsString:@"everywhere"] || [name.lowercaseString containsString:@"group"] ? @"hifispeaker.2.fill" : @"hifispeaker.fill";
}

#pragma mark Amp '97: an output window

static UIColor *ampChassis, *ampButton, *ampLight, *ampDark, *ampLines, *ampLedOff;

static UIFont *ampFont(CGFloat size) { return SGStyleLaunchFont(@"PlayerDeckText", [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium]); }
static NSString *ampSay(NSString *text) { return SGStyleLaunchTransform(@"PlayerDeckText", text ?: @""); }

static void ampBevel(CGRect r, BOOL sunken) {
    UIColor *tl = sunken ? ampDark : ampLight, *br = sunken ? ampLight : ampDark;
    sgrFill(CGRectMake(r.origin.x, r.origin.y, r.size.width, 2), tl);
    sgrFill(CGRectMake(r.origin.x, r.origin.y, 2, r.size.height), tl);
    sgrFill(CGRectMake(r.origin.x, CGRectGetMaxY(r) - 2, r.size.width, 2), br);
    sgrFill(CGRectMake(CGRectGetMaxX(r) - 2, r.origin.y, 2, r.size.height), br);
}

static void ampLinesIn(CGRect r) {   // three grooves, the title bars' ridges
    for (int i = 0; i < 3; i++) sgrFill(CGRectMake(r.origin.x, round(CGRectGetMidY(r)) - 4 + i * 3, r.size.width, 1.5), ampLines);
}

static void ampTitled(NSString *text, CGFloat midY, CGFloat width, CGFloat size, UIColor *ink) {
    UIFont *font = ampFont(size);
    NSString *say = ampSay(text);
    CGFloat w = sgrWidth(say, font, 3);
    CGRect band = CGRectMake(14, midY - 6, width - 28, 12);
    ampLinesIn(CGRectMake(band.origin.x, band.origin.y, (band.size.width - w) / 2 - 10, 12));
    ampLinesIn(CGRectMake(CGRectGetMaxX(band) - ((band.size.width - w) / 2 - 10), band.origin.y, (band.size.width - w) / 2 - 10, 12));
    sgrText(say, band, font, ink, NSTextAlignmentCenter, 3);
}

static void ampRow(CGRect row, NSInteger number, NSString *text, NSString *right, BOOL lit, BOOL chevron, NSValue *more) {
    CGRect r = CGRectInset(row, 14, 4);
    sgrFill(r, UIColor.blackColor);
    ampBevel(r, YES);
    UIColor *lime = SGRDeckInk(@"SGR.Deck.Text");
    sgrFill(CGRectMake(r.origin.x + 12, round(CGRectGetMidY(r)) - 4, 8, 8), lit ? lime : ampLedOff);
    sgrText(ampSay([NSString stringWithFormat:@"%ld.  %@", (long)number, text]), CGRectMake(r.origin.x + 30, r.origin.y, r.size.width - (right ? 160 : 66), r.size.height), ampFont(12), lime, NSTextAlignmentLeft, 2);
    if (right) sgrText(ampSay(right), CGRectMake(CGRectGetMaxX(r) - 130, r.origin.y, 80, r.size.height), ampFont(9), SGRDeckInk(@"SGR.Deck.Dim"), NSTextAlignmentRight, 1.5);
    if (chevron) sgrSymbol(@"chevron.down", CGRectMake(CGRectGetMaxX(r) - 34, r.origin.y, 24, r.size.height), 12, lime);
    if (more) sgrSymbol(@"ellipsis", CGRectMake(CGRectGetMaxX(r) - 36, r.origin.y, 28, r.size.height), 14, lime);
}

static void ampKey(CGRect r, NSString *symbol, NSString *text, BOOL premium) {
    sgrFill(r, ampButton);
    ampBevel(r, NO);
    UIColor *ink = sgrHex(0xE4E4EE);
    sgrSymbol(symbol, CGRectMake(r.origin.x, r.origin.y + 6, r.size.width, 24), 16, ink);
    sgrText(ampSay(text), CGRectMake(r.origin.x + 4, r.origin.y + 32, r.size.width - 8, 18), ampFont(10), ink, NSTextAlignmentCenter, 1.5);
    if (premium) {
        UIFont *f = ampFont(8);
        NSString *s = ampSay(@"Premium");
        CGFloat w = sgrWidth(s, f, 1.5) + 10;
        CGRect tag = CGRectMake(CGRectGetMaxX(r) - w - 2, r.origin.y - 8, w, 14);
        sgrFill(tag, SGRDeckInk(@"SGR.Deck.Detail"));
        sgrText(s, tag, f, ampChassis, NSTextAlignmentCenter, 1.5);
    }
}

static void drawAmp(CGSize size, SGRConnectModel *m) {
    sgrFill(CGRectMake(0, 0, size.width, size.height), ampChassis);
    sgrFill(CGRectMake(0, 0, size.width, 2), ampLight);
    UIColor *lime = SGRDeckInk(@"SGR.Deck.Text"), *amber = SGRDeckInk(@"SGR.Deck.Detail"), *dim = SGRDeckInk(@"SGR.Deck.Dim");
    if (m.title) ampTitled(@"C o n n e c t", CGRectGetMidY(m.title.frame), size.width, 13, dim);
    if (m.name) {
        CGFloat top = CGRectGetMinY(m.name.frame) - 22, bottom = CGRectGetMaxY((m.detail ?: m.name).frame) + 10;
        CGRect lcd = CGRectMake(14, top, size.width - 28, bottom - top);
        sgrFill(lcd, UIColor.blackColor);
        ampBevel(lcd, YES);
        sgrText(ampSay(@"Playing on"), CGRectMake(26, top + 6, 160, 12), ampFont(9), amber, NSTextAlignmentLeft, 2);
        sgrText(ampSay(m.name.text), CGRectMake(26, m.name.frame.origin.y, size.width - 120, m.name.frame.size.height), ampFont(20), lime, NSTextAlignmentLeft, 3);
        if (m.detail) sgrText(ampSay(m.detail.text), CGRectMake(26, m.detail.frame.origin.y, 150, m.detail.frame.size.height), ampFont(10), dim, NSTextAlignmentLeft, 2);
        if (m.badge) {
            UIFont *f = ampFont(8);
            NSString *s = ampSay(m.badge.text);
            CGFloat w = sgrWidth(s, f, 1.5) + 12;
            CGRect b = CGRectMake(CGRectGetMaxX(lcd) - w - 12, top + 6, w, 14);
            UIBezierPath *p = [UIBezierPath bezierPathWithRect:CGRectInset(b, 0.5, 0.5)];
            [amber setStroke];
            [p stroke];
            sgrText(s, b, f, amber, NSTextAlignmentCenter, 1.5);
        }
        sgrSymbol(@"iphone", CGRectMake(CGRectGetMaxX(lcd) - 56, top + 24, 40, bottom - top - 28), 26, lime);
        // a still level meter, the deck's bars
        if (m.detail) for (int i = 0; i < 14; i++) {
            CGFloat h = 4 + (i * 7) % 11;
            sgrFill(CGRectMake(190 + i * 10, CGRectGetMaxY(m.detail.frame) - h, 8, h), i < 9 ? lime : ampLedOff);
        }
    }
    NSInteger number = 1;
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    if (!CGRectIsEmpty(m.list)) CGContextClipToRect(c, m.list);
    for (NSDictionary *row in m.rows) {
        CGRect r = [row[@"row"] CGRectValue];
        NSString *kind = row[@"kind"];
        if ([kind isEqualToString:@"heading"]) ampTitled(row[@"text"], CGRectGetMidY(r), size.width, 11, dim);
        else if ([kind isEqualToString:@"message"]) ampRow(r, number++, row[@"text"], nil, YES, YES, nil);
        else ampRow(r, number++, row[@"text"], nil, NO, NO, row[@"more"]);
    }
    CGContextRestoreGState(c);
    if (m.jam) ampKey(sgrKey(m.jam), @"person.2.fill", @"Start a jam", m.jamPremium);
    if (m.bluetooth) ampKey(sgrKey(m.bluetooth), @"airplayaudio", @"BT & AirPlay", NO);
}

#pragma mark Terminal: the :connect pane

static void drawTerm(CGSize size, SGRConnectModel *m) {
    SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
    NSUInteger devices = 0;
    for (NSDictionary *row in m.rows) if ([row[@"kind"] isEqualToString:@"device"]) devices++;
    CGFloat top = m.title ? CGRectGetMidY(m.title.frame) : 30;
    BOOL riced = SGRTermLookNow() == SGRTermRiced;
    CGRect pane = CGRectMake(12, top, size.width - 24, size.height - top + (riced ? -12 : 20));
    SGRTermPane(pane, @":", @"connect", [NSString stringWithFormat:@"%lu device%@", (unsigned long)devices + 1, devices ? @"s" : @""]);
    CGFloat left = 26, right = size.width - 26;
    if (m.name) {
        CGFloat w = SGRTermWrite(m.name.text.lowercaseString, CGRectMake(left, m.name.frame.origin.y, right - left - 60, m.name.frame.size.height), 17, YES, SGRTermHot, NSTextAlignmentLeft);
        if (m.badge) {
            NSString *b = m.badge.text.lowercaseString;
            CGFloat bw = SGRTermWidth(b, 12, NO) + 10;
            CGRect box = CGRectMake(left + w + 8, CGRectGetMidY(m.name.frame) - 8, bw, 16);
            SGRTermFill(box, SGRTermBright);
            SGRTermWrite(b, box, 12, NO, SGRTermOnTop, NSTextAlignmentCenter);
        }
        sgrSymbol(@"iphone", CGRectMake(right - 46, m.name.frame.origin.y, 46, 46), 30, SGRTermColor(SGRTermHot));
    }
    if (m.detail) {
        CGRect d = CGRectMake(left, m.detail.frame.origin.y, right - left - 60, m.detail.frame.size.height);
        CGFloat w = SGRTermWrite(@"♪ ", d, 13, NO, SGRTermDim, NSTextAlignmentLeft);
        d.origin.x += w;
        SGRTermWrite(m.detail.text.lowercaseString, d, 13, NO, SGRTermBright, NSTextAlignmentLeft);
    }
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    if (!CGRectIsEmpty(m.list)) CGContextClipToRect(c, m.list);
    BOOL header = NO;
    NSInteger number = 2;
    for (NSDictionary *row in m.rows) {
        CGRect r = CGRectInset([row[@"row"] CGRectValue], 16, 0);
        NSString *kind = row[@"kind"], *text = [row[@"text"] lowercaseString];
        if ([kind isEqualToString:@"message"]) {
            if (!header) {   // the table's head over its first row
                header = YES;
                CGRect h = CGRectMake(r.origin.x, r.origin.y + 2, r.size.width, 20);
                SGRTermFill(h, SGRTermBright);
                SGRTermWrite(@"#", CGRectOffset(CGRectInset(h, 8, 0), 0, 0), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
                SGRTermWrite(@"device", CGRectMake(h.origin.x + 34, h.origin.y, 140, 20), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
                SGRTermWrite(@"state", CGRectInset(h, 8, 0), 13, YES, SGRTermOnTop, NSTextAlignmentRight);
                r = CGRectMake(r.origin.x, r.origin.y + 22, r.size.width, r.size.height - 22);
            }
            SGRTermWrite(@"+", CGRectMake(r.origin.x + 8, r.origin.y, 20, r.size.height), 13, YES, SGRTermHot, NSTextAlignmentLeft);
            SGRTermWrite([text stringByAppendingString:@"/"], CGRectMake(r.origin.x + 34, r.origin.y, r.size.width - 80, r.size.height), 13, NO, SGRTermBright, NSTextAlignmentLeft);
            SGRTermDots(r.origin.x, CGRectGetMaxY(r) - 1, r.size.width);
        } else if ([kind isEqualToString:@"heading"]) {
            SGRTermWrite(text, CGRectMake(r.origin.x + 8, r.origin.y, r.size.width, r.size.height), 12, NO, SGRTermDim, NSTextAlignmentLeft);
        } else {
            SGRTermWrite([NSString stringWithFormat:@"%ld", (long)number++], CGRectMake(r.origin.x + 8, r.origin.y, 20, r.size.height), 13, NO, SGRTermDim, NSTextAlignmentLeft);
            sgrSymbol(sgrDeviceSymbol(text), CGRectMake(r.origin.x + 30, r.origin.y, 18, r.size.height), 12, SGRTermColor(SGRTermBright));
            SGRTermWrite(text, CGRectMake(r.origin.x + 56, r.origin.y, r.size.width - 150, r.size.height), 13, YES, SGRTermBright, NSTextAlignmentLeft);
            SGRTermWrite(@"idle", CGRectMake(r.origin.x, r.origin.y, r.size.width - 40, r.size.height), 13, NO, SGRTermDim, NSTextAlignmentRight);
            if (row[@"more"]) SGRTermGlyph(SGRTermMore, CGRectMake(CGRectGetMaxX(r) - 30, r.origin.y, 24, r.size.height), 14, SGRTermBright);
            SGRTermDots(r.origin.x, CGRectGetMaxY(r) - 1, r.size.width);
        }
    }
    CGContextRestoreGState(c);
    CGFloat promptTop = 0;
    for (NSArray *k in @[@[m.jam ?: NSNull.null, @"j", @"start a jam"], @[m.bluetooth ?: NSNull.null, @"b", @"bluetooth"]]) {
        if (![k[0] isKindOfClass:SGRConnectNode.class]) continue;
        CGRect r = CGRectInset(sgrKey(k[0]), 4, 6);
        promptTop = MAX(promptTop, CGRectGetMaxY(r));
        SGRTermFill(r, SGRTermPaper);
        SGRTermBox(r);
        CGFloat lw = SGRTermWidth([k[1] stringByAppendingString:@" "], 14, YES), tw = SGRTermWidth(k[2], 14, YES);
        CGFloat x = round(CGRectGetMidX(r) - (lw + tw) / 2);
        SGRTermWrite([k[1] stringByAppendingString:@" "], CGRectMake(x, r.origin.y, lw + 2, r.size.height), 14, YES, SGRTermHot, NSTextAlignmentLeft);
        SGRTermWrite(k[2], CGRectMake(x + lw, r.origin.y, tw + 4, r.size.height), 14, YES, SGRTermBright, NSTextAlignmentLeft);
        if (k[0] == m.jam && m.jamPremium) {
            CGFloat pw = SGRTermWidth(@"premium", 11, NO) + 8;
            CGRect tag = CGRectMake(CGRectGetMaxX(r) - pw - 6, r.origin.y - 7, pw, 14);
            SGRTermFill(tag, SGRTermPaper);
            SGRTermWrite(@"premium", tag, 11, NO, SGRTermHot, NSTextAlignmentCenter);
        }
    }
    if (promptTop > 0 && promptTop + 30 < size.height) {
        CGRect p = CGRectMake(left, promptTop + 8, 200, 22);
        CGFloat w = SGRTermWrite(@"$ ", p, 14, NO, SGRTermDim, NSTextAlignmentLeft);
        w += SGRTermWrite(@"connect", CGRectMake(left + w, p.origin.y, 120, 22), 14, YES, SGRTermBright, NSTextAlignmentLeft);
        SGRTermFill(CGRectMake(left + w + 6, p.origin.y + 3, 8, 16), SGRTermHot);
    }
}

#pragma mark Lucid: glass, the song's colour

static UIFont *roundFont(CGFloat size, UIFontWeight weight) {
    UIFont *f = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *d = [f.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    return SGStyleLaunchFont(@"Label", d ? [UIFont fontWithDescriptor:d size:size] : f);
}

static void drawLucid(CGSize size, SGRConnectModel *m) {
    UIColor *accent = SGRAccentColor() ?: sgrHex(0x7EBFE5);
    UIColor *clear = [UIColor colorWithWhite:1 alpha:0.07], *rim = [UIColor colorWithWhite:1 alpha:0.18], *sec = sgrHex(0xC9C9D1);
    // the sheet: a dark glass with the song's colour in it
    sgrFill(CGRectMake(0, 0, size.width, size.height), sgrHex(0x10161E));
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    NSArray *colours = @[(id)[accent colorWithAlphaComponent:0.22].CGColor, (id)[accent colorWithAlphaComponent:0].CGColor];
    CGGradientRef g = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colours, NULL);
    CGContextDrawRadialGradient(c, g, CGPointMake(size.width * 0.2, 60), 0, CGPointMake(size.width * 0.2, 60), size.width, 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(space);
    sgrRound(CGRectMake(size.width / 2 - 18, 6, 36, 5), 2.5, [UIColor colorWithWhite:1 alpha:0.35], nil);
    if (m.title) sgrText(m.title.text, CGRectMake(24, m.title.frame.origin.y - 6, size.width - 48, m.title.frame.size.height + 12), roundFont(32, UIFontWeightSemibold), UIColor.whiteColor, NSTextAlignmentLeft, -0.5);
    if (m.name) {
        CGFloat top = CGRectGetMinY(m.name.frame) - 14, bottom = CGRectGetMaxY((m.detail ?: m.name).frame) + 14;
        CGRect card = CGRectMake(12, top, size.width - 24, bottom - top);
        sgrRound(card, 26, [accent colorWithAlphaComponent:0.16], rim);
        CGContextSaveGState(c);
        [[UIBezierPath bezierPathWithRoundedRect:card cornerRadius:26] addClip];
        sgrFill(CGRectMake(card.origin.x, card.origin.y, card.size.width * 0.58, card.size.height), [accent colorWithAlphaComponent:0.28]);
        CGContextRestoreGState(c);
        CGFloat side = MIN(68, card.size.height - 20);
        sgrCover(CGRectMake(card.origin.x + 12, CGRectGetMidY(card) - side / 2, side, side), 16, accent);
        CGFloat x = card.origin.x + 24 + side;
        sgrText(m.name.text, CGRectMake(x, m.name.frame.origin.y - 2, size.width - x - 70, m.name.frame.size.height + 4), roundFont(22, UIFontWeightSemibold), UIColor.whiteColor, NSTextAlignmentLeft, 0);
        if (m.detail) sgrText(m.detail.text, CGRectMake(x, m.detail.frame.origin.y, size.width - x - 70, m.detail.frame.size.height), roundFont(15, UIFontWeightMedium), sec, NSTextAlignmentLeft, 0);
        if (m.badge) {
            UIFont *f = roundFont(11, UIFontWeightSemibold);
            CGFloat w = sgrWidth(m.badge.text, f, 0) + 16;
            CGFloat bx = x + MIN(sgrWidth(m.name.text, roundFont(22, UIFontWeightSemibold), 0), size.width - x - 140) + 10;
            CGRect b = CGRectMake(bx, CGRectGetMidY(m.name.frame) - 9, w, 18);
            sgrRound(b, 9, [UIColor colorWithWhite:1 alpha:0.16], nil);
            sgrText(m.badge.text, b, f, UIColor.whiteColor, NSTextAlignmentCenter, 0);
        }
        sgrSymbol(@"iphone", CGRectMake(CGRectGetMaxX(card) - 54, card.origin.y, 40, card.size.height), 26, accent);
    }
    CGContextSaveGState(c);
    if (!CGRectIsEmpty(m.list)) CGContextClipToRect(c, m.list);
    for (NSDictionary *row in m.rows) {
        CGRect r = [row[@"row"] CGRectValue];
        NSString *kind = row[@"kind"];
        if ([kind isEqualToString:@"heading"]) {
            sgrText(row[@"text"], CGRectMake(28, r.origin.y, size.width - 56, r.size.height), roundFont(13, UIFontWeightMedium), sec, NSTextAlignmentLeft, 0);
            continue;
        }
        CGRect pill = CGRectMake(12, CGRectGetMidY(r) - 26, size.width - 24, 52);
        sgrRound(pill, 26, clear, rim);
        BOOL message = [kind isEqualToString:@"message"];
        sgrSymbol(message ? @"hifispeaker.2.fill" : sgrDeviceSymbol(row[@"text"]), CGRectMake(pill.origin.x + 12, pill.origin.y, 32, 52), 15, UIColor.whiteColor);
        sgrText(row[@"text"], CGRectMake(pill.origin.x + 50, pill.origin.y, pill.size.width - 100, 52), roundFont(17, UIFontWeightMedium), UIColor.whiteColor, NSTextAlignmentLeft, 0);
        if (message) sgrSymbol(@"chevron.down", CGRectMake(CGRectGetMaxX(pill) - 44, pill.origin.y, 30, 52), 13, UIColor.whiteColor);
        else if (row[@"more"]) sgrSymbol(@"ellipsis", CGRectMake(CGRectGetMaxX(pill) - 46, pill.origin.y, 30, 52), 15, UIColor.whiteColor);
    }
    CGContextRestoreGState(c);
    for (NSArray *k in @[@[m.jam ?: NSNull.null, @"person.2.fill"], @[m.bluetooth ?: NSNull.null, @"airplayaudio"]]) {
        if (![k[0] isKindOfClass:SGRConnectNode.class]) continue;
        SGRConnectNode *n = k[0];
        CGRect r = CGRectInset(sgrKey(n), 0, 0);
        sgrRound(r, r.size.height / 2, clear, rim);
        NSString *label = n == m.jam ? @"Start a Jam" : @"Bluetooth & AirPlay";
        UIFont *f = roundFont(15, UIFontWeightMedium);
        CGFloat w = sgrWidth(label, f, 0) + 26;
        CGFloat x = round(CGRectGetMidX(r) - MIN(w, r.size.width - 16) / 2);
        sgrSymbol(k[1], CGRectMake(x, r.origin.y, 20, r.size.height), 14, UIColor.whiteColor);
        sgrText(label, CGRectMake(x + 26, r.origin.y, r.size.width - (x - r.origin.x) - 30, r.size.height), f, UIColor.whiteColor, NSTextAlignmentLeft, 0);
        if (n == m.jam && m.jamPremium) {
            UIFont *pf = roundFont(11, UIFontWeightSemibold);
            CGFloat pw = sgrWidth(@"Premium", pf, 0) + 18;
            CGRect p = CGRectMake(r.origin.x + 10, r.origin.y - 26, pw, 20);
            sgrRound(p, 10, accent, nil);
            sgrText(@"Premium", p, pf, UIColor.blackColor, NSTextAlignmentCenter, 0);
        }
    }
}

#pragma mark Apple Music: grouped rows

static void drawApple(CGSize size, SGRConnectModel *m) {
    UIColor *red = SGRAccentColor() ?: sgrHex(0xFA2D48), *group = sgrHex(0x2C2C2E), *sec = sgrHex(0x98989F), *sep = sgrHex(0x48484A);
    sgrFill(CGRectMake(0, 0, size.width, size.height), sgrHex(0x1C1C1E));
    sgrRound(CGRectMake(size.width / 2 - 18, 6, 36, 5), 2.5, sgrHex(0x5A5A5E), nil);
    UIFont *body = SGStyleLaunchFont(@"Label", [UIFont systemFontOfSize:17]);
    if (m.title) sgrText(m.title.text, CGRectMake(20, m.title.frame.origin.y - 6, size.width - 40, m.title.frame.size.height + 12), SGStyleLaunchFont(@"PageTitle", [UIFont systemFontOfSize:28 weight:UIFontWeightBold]), UIColor.whiteColor, NSTextAlignmentLeft, 0);
    if (m.name) {
        CGFloat top = CGRectGetMinY(m.name.frame) - 12, bottom = CGRectGetMaxY((m.detail ?: m.name).frame) + 12;
        CGRect card = CGRectMake(16, top, size.width - 32, bottom - top);
        sgrRound(card, 14, group, nil);
        CGFloat side = MIN(56, card.size.height - 18);
        sgrCover(CGRectMake(card.origin.x + 14, CGRectGetMidY(card) - side / 2, side, side), 8, red);
        CGFloat x = card.origin.x + 28 + side;
        UIFont *nf = SGStyleLaunchFont(@"Label", [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]);
        sgrText(m.name.text, CGRectMake(x, m.name.frame.origin.y, size.width - x - 120, m.name.frame.size.height), nf, UIColor.whiteColor, NSTextAlignmentLeft, 0);
        if (m.detail) sgrText(m.detail.text, CGRectMake(x, m.detail.frame.origin.y, size.width - x - 70, m.detail.frame.size.height), SGStyleLaunchFont(@"Label", [UIFont systemFontOfSize:15]), sec, NSTextAlignmentLeft, 0);
        if (m.badge) {
            UIFont *f = SGStyleLaunchFont(@"Label", [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]);
            NSString *b = m.badge.text.uppercaseString;
            CGFloat w = sgrWidth(b, f, 0) + 10;
            CGFloat bx = x + MIN(sgrWidth(m.name.text, nf, 0), size.width - x - 150) + 10;
            CGRect r = CGRectMake(bx, CGRectGetMidY(m.name.frame) - 8, w, 16);
            sgrRound(r, 5, nil, red);
            sgrText(b, r, f, red, NSTextAlignmentCenter, 0);
        }
        CGRect check = CGRectMake(CGRectGetMaxX(card) - 42, CGRectGetMidY(card) - 14, 28, 28);
        sgrRound(check, 14, red, nil);
        sgrSymbol(@"checkmark", check, 12, UIColor.whiteColor);
    }
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    if (!CGRectIsEmpty(m.list)) CGContextClipToRect(c, m.list);
    // devices in a row share one group, with a line between them
    for (NSUInteger i = 0; i < m.rows.count; i++) {
        NSDictionary *row = m.rows[i];
        CGRect r = [row[@"row"] CGRectValue];
        NSString *kind = row[@"kind"];
        if ([kind isEqualToString:@"heading"]) {
            sgrText([row[@"text"] uppercaseString], CGRectMake(36, r.origin.y + 4, size.width - 72, r.size.height), SGStyleLaunchFont(@"Label", [UIFont systemFontOfSize:12]), sec, NSTextAlignmentLeft, 0.3);
            continue;
        }
        BOOL device = [kind isEqualToString:@"device"];
        BOOL first = !device || i == 0 || ![m.rows[i - 1][@"kind"] isEqualToString:@"device"];
        BOOL last = !device || i + 1 == m.rows.count || ![m.rows[i + 1][@"kind"] isEqualToString:@"device"];
        CGRect cell = CGRectMake(16, r.origin.y + (first ? 3 : 0), size.width - 32, r.size.height - (first ? 3 : 0) - (last ? 3 : 0));
        UIRectCorner corners = (first ? UIRectCornerTopLeft | UIRectCornerTopRight : 0) | (last ? UIRectCornerBottomLeft | UIRectCornerBottomRight : 0);
        [group setFill];
        [[UIBezierPath bezierPathWithRoundedRect:cell byRoundingCorners:corners cornerRadii:CGSizeMake(14, 14)] fill];
        if (!first) sgrFill(CGRectMake(60, cell.origin.y, size.width - 76, 0.5), sep);
        BOOL message = [kind isEqualToString:@"message"];
        sgrSymbol(message ? @"hifispeaker.2.fill" : sgrDeviceSymbol(row[@"text"]), CGRectMake(cell.origin.x + 8, cell.origin.y, 32, cell.size.height), 15, red);
        sgrText(row[@"text"], CGRectMake(60, cell.origin.y, cell.size.width - 100, cell.size.height), body, UIColor.whiteColor, NSTextAlignmentLeft, 0);
        if (message) sgrSymbol(@"chevron.down", CGRectMake(CGRectGetMaxX(cell) - 38, cell.origin.y, 26, cell.size.height), 12, sgrHex(0x5A5A5E));
        else if (row[@"more"]) sgrSymbol(@"ellipsis", CGRectMake(CGRectGetMaxX(cell) - 40, cell.origin.y, 28, cell.size.height), 15, red);
    }
    CGContextRestoreGState(c);
    for (NSArray *k in @[@[m.jam ?: NSNull.null, @"person.2.fill", @"Start a Jam"], @[m.bluetooth ?: NSNull.null, @"airplayaudio", @"Bluetooth & AirPlay"]]) {
        if (![k[0] isKindOfClass:SGRConnectNode.class]) continue;
        CGRect r = CGRectInset(sgrKey(k[0]), 0, 3);
        sgrRound(r, 14, group, nil);
        UIFont *f = SGStyleLaunchFont(@"Label", [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold]);
        CGFloat w = MIN(sgrWidth(k[2], f, 0) + 24, r.size.width - 8);
        CGFloat x = round(CGRectGetMidX(r) - w / 2);
        sgrSymbol(k[1], CGRectMake(x, r.origin.y, 18, r.size.height), 13, red);
        sgrText(k[2], CGRectMake(x + 24, r.origin.y, w - 22, r.size.height), f, red, NSTextAlignmentLeft, 0);
        if (k[0] == m.jam && m.jamPremium) {
            CGRect note = CGRectMake(r.origin.x, r.origin.y - 26, r.size.width, 18);
            sgrSymbol(@"lock.fill", CGRectMake(note.origin.x, note.origin.y, 14, 18), 10, sec);
            sgrText(@"Jam needs Premium", CGRectMake(note.origin.x + 18, note.origin.y, note.size.width - 18, 18), SGStyleLaunchFont(@"Label", [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]), sec, NSTextAlignmentLeft, 0);
        }
    }
}

#pragma mark Pod: the song menu's sheet (docs/concepts/ipod/menus.html, CONNECT)

static void podStrip(CGRect r, NSString *text) {
    sgrFill(r, SGRPodHex(0xEEF1F4, 1));
    sgrFill(CGRectMake(r.origin.x, CGRectGetMaxY(r) - 1, r.size.width, 1), SGRPodHex(0xD9D9D9, 1));
    sgrText(text.uppercaseString, CGRectMake(r.origin.x + 14, r.origin.y, r.size.width - 28, r.size.height), SGRPodFont(12, YES), SGRPodHex(0x5A6470, 1), NSTextAlignmentLeft, 0.3);
}

static void podKey(CGRect r, BOOL lit) {
    UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, 0.5, 0.5) cornerRadius:8];
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    [shape addClip];
    SGRPodGradient(r, lit ? SGRPodHighlight(YES) : SGRPodHex(0xFFFFFF, 1), lit ? SGRPodHighlight(NO) : SGRPodHex(0xD4D8DC, 1));
    CGContextRestoreGState(c);
    shape.lineWidth = 1;
    [(lit ? SGRPodHighlight(NO) : SGRPodHex(0x9AA0A6, 1)) setStroke];
    [shape stroke];
}

static void drawPod(CGSize size, SGRConnectModel *m) {
    BOOL black = SGRPodBlack();
    UIColor *ink = SGRPodHex(0x000000, 1), *dim = SGRPodHex(0x6B6B6B, 1), *white = SGRPodHex(0xFFFFFF, 1), *keyInk = SGRPodHex(0x2B2B2B, 1);
    sgrFill(CGRectMake(0, 0, size.width, size.height), white);
    // the band, where Spotify's title and grabber are
    CGRect band = CGRectMake(0, 0, size.width, 30);
    SGRPodGradient(band, black ? SGRPodHex(0x4A4A4E, 1) : SGRPodHex(0xFDFDFD, 1), black ? SGRPodHex(0x1C1C1E, 1) : SGRPodHex(0xC9CDD2, 1));
    sgrFill(CGRectMake(0, 29, size.width, 1), black ? SGRPodHex(0x000000, 1) : SGRPodHex(0x8E959C, 1));
    sgrText(@"CONNECT", band, SGRPodFont(13, YES), black ? white : ink, NSTextAlignmentCenter, 1.5);
    // what plays, on the bar under LISTENING ON
    if (m.name) {
        CGFloat top = MAX(54, CGRectGetMinY(m.name.frame) - 10), bottom = CGRectGetMaxY((m.detail ?: m.name).frame) + 10;
        podStrip(CGRectMake(0, top - 24, size.width, 24), @"Listening on");
        CGRect bar = CGRectMake(0, top, size.width, bottom - top);
        SGRPodGradient(bar, SGRPodHighlight(YES), SGRPodHighlight(NO));
        sgrSymbol(sgrDeviceSymbol(m.name.text), CGRectMake(10, top, 32, bar.size.height), 18, white);
        UIFont *nf = SGRPodFont(17, YES);
        CGFloat x = 52, nameW = MIN(sgrWidth(m.name.text, nf, 0), size.width - x - 100);
        sgrText(m.name.text, CGRectMake(x, m.name.frame.origin.y, nameW + 2, m.name.frame.size.height), nf, white, NSTextAlignmentLeft, 0);
        if (m.badge) {
            UIFont *f = SGRPodFont(10, YES);
            CGRect b = CGRectMake(x + nameW + 8, CGRectGetMidY(m.name.frame) - 8, sgrWidth(m.badge.text.uppercaseString, f, 0.5) + 10, 16);
            sgrRound(b, 3, nil, white);
            sgrText(m.badge.text.uppercaseString, b, f, white, NSTextAlignmentCenter, 0.5);
        }
        if (m.detail) sgrText(m.detail.text, CGRectMake(x, m.detail.frame.origin.y, size.width - x - 16, m.detail.frame.size.height), SGRPodFont(13, NO), white, NSTextAlignmentLeft, 0);
    }
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    if (!CGRectIsEmpty(m.list)) CGContextClipToRect(c, m.list);
    for (NSDictionary *row in m.rows) {
        CGRect r = [row[@"row"] CGRectValue];
        NSString *kind = row[@"kind"];
        if ([kind isEqualToString:@"heading"] && [row[@"text"] hasSuffix:@"."]) {   // a sentence ("No devices found on this network.")
            sgrText(row[@"text"], CGRectMake(14, r.origin.y, size.width - 28, r.size.height), SGRPodFont(14, NO), dim, NSTextAlignmentLeft, 0);
            continue;
        }
        if ([kind isEqualToString:@"heading"]) { podStrip(CGRectMake(0, CGRectGetMidY(r) - 12, size.width, 24), row[@"text"]); continue; }
        BOOL message = [kind isEqualToString:@"message"];
        if (message) {
            podStrip(CGRectMake(0, CGRectGetMidY(r) - 12, size.width, 24), row[@"text"]);
            sgrSymbol(@"chevron.down", CGRectMake(size.width - 36, CGRectGetMidY(r) - 12, 24, 24), 11, SGRPodHex(0x5A6470, 1));
            continue;
        }
        sgrFill(CGRectMake(0, r.origin.y, size.width, r.size.height), white);
        sgrFill(CGRectMake(0, CGRectGetMaxY(r) - 1, size.width, 1), SGRPodHex(0xD9D9D9, 1));
        sgrSymbol(sgrDeviceSymbol(row[@"text"]), CGRectMake(10, r.origin.y, 32, r.size.height), 17, keyInk);
        sgrText(row[@"text"], CGRectMake(52, r.origin.y, size.width - 100, r.size.height), SGRPodFont(16, YES), ink, NSTextAlignmentLeft, 0);
        if (row[@"more"]) sgrSymbol(@"ellipsis", CGRectMake(size.width - 44, r.origin.y, 30, r.size.height), 15, dim);
        else sgrSymbol(@"chevron.right", CGRectMake(size.width - 34, r.origin.y, 20, r.size.height), 13, ink);
    }
    CGContextRestoreGState(c);
    // Jam and AirPlay: the player's bevelled keys
    for (NSArray *k in @[@[m.jam ?: NSNull.null, @"person.2.fill", @"Start a Jam"], @[m.bluetooth ?: NSNull.null, @"airplayaudio", @"Bluetooth & AirPlay"]]) {
        if (![k[0] isKindOfClass:SGRConnectNode.class]) continue;
        CGRect r = CGRectInset(sgrKey(k[0]), 2, 2);
        podKey(r, NO);
        UIFont *f = SGRPodFont(13, YES);
        CGFloat w = MIN(sgrWidth(k[2], f, 0) + 24, r.size.width - 8), x = round(CGRectGetMidX(r) - w / 2);
        sgrSymbol(k[1], CGRectMake(x, r.origin.y, 18, r.size.height), 13, keyInk);
        sgrText(k[2], CGRectMake(x + 24, r.origin.y, w - 22, r.size.height), f, keyInk, NSTextAlignmentLeft, 0);
        if (k[0] == m.jam && m.jamPremium) {
            UIFont *pf = SGRPodFont(10, YES);
            CGRect p = CGRectMake(r.origin.x + 4, r.origin.y - 22, sgrWidth(@"PREMIUM", pf, 0.5) + 14, 16);
            SGRPodGradient(p, SGRPodHighlight(YES), SGRPodHighlight(NO));
            sgrText(@"PREMIUM", p, pf, white, NSTextAlignmentCenter, 0.5);
        }
    }
}

#pragma mark - the overlay

// The app's accessibility, on while the sheet is up: SwiftUI builds the elements read above only with it on.
static Boolean (*axEnabled)(void);
static void (*axSetEnabled)(Boolean);
static NSInteger sgr_axHolders;
static BOOL sgr_axWasOn;

static void sgrAccessibility(BOOL on) {
    if (!axSetEnabled) return;
    if (on) {
        if (sgr_axHolders++ == 0) {
            sgr_axWasOn = axEnabled ? axEnabled() : NO;
            if (!sgr_axWasOn) axSetEnabled(true);
            SGTrace(@"connect", @"accessibility was %@, on", sgr_axWasOn ? @"on" : @"off");
        }
    } else if (sgr_axHolders > 0 && --sgr_axHolders == 0) {
        if (!sgr_axWasOn) axSetEnabled(false);
        SGTrace(@"connect", @"accessibility back %@", sgr_axWasOn ? @"on" : @"off");
    }
}

@interface SGRConnectOverlay : NSObject
@property (nonatomic, weak) UIView *sheet;
@property (nonatomic, strong) SGRTermCanvas *canvas;
@property (nonatomic, strong) SGRConnectModel *model;
@property (nonatomic, copy) NSString *signature;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic) CFTimeInterval began;
@property (nonatomic) BOOL holdsAccessibility;
@end

@implementation SGRConnectOverlay
- (void)start {
    if (!self.holdsAccessibility) { self.holdsAccessibility = YES; sgrAccessibility(YES); }
    UIView *sheet = self.sheet;
    if (!self.canvas) {
        self.canvas = [[SGRTermCanvas alloc] initWithFrame:sheet.bounds];
        self.canvas.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        __weak SGRConnectOverlay *weak = self;
        self.canvas.draw = ^(CGSize size) {
            SGRConnectModel *m = weak.model ?: [SGRConnectModel new];
            switch (sgr_connectLook) {
                case SGRConnectAmp: drawAmp(size, m); break;
                case SGRConnectTerm: drawTerm(size, m); break;
                case SGRConnectLucid: drawLucid(size, m); break;
                case SGRConnectApple: drawApple(size, m); break;
                case SGRConnectPod: drawPod(size, m); break;
                default: break;
            }
        };
    }
    if (self.canvas.superview != sheet || sheet.subviews.lastObject != self.canvas) [sheet addSubview:self.canvas];
    self.canvas.frame = sheet.bounds;
    self.canvas.alpha = 1;
    self.began = CACurrentMediaTime();
    [self.timer invalidate];
    // ponytail: a 0.2 s look at the sheet's nodes; a scroll of the list redraws at that pace. Hook the list's layout if it shows.
    __weak SGRConnectOverlay *weak = self;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:0.2 repeats:YES block:^(NSTimer *t) { [weak refresh]; }];
    [self refresh];
}

- (void)refresh {
    UIView *sheet = self.sheet;
    if (!sheet || !self.canvas.superview) { [self stop]; return; }
    if (sheet.subviews.lastObject != self.canvas) [sheet bringSubviewToFront:self.canvas];
    SGRConnectModel *m = sgrRead(sheet, self.canvas);
    if (!m.title && !m.rows.count) {
        if (CACurrentMediaTime() - self.began > 2 && self.canvas.alpha > 0) {
            self.canvas.alpha = 0;
            SGLog(@"connect sheet: no accessibility nodes in 2 s, Spotify's sheet shown");
        }
        return;
    }
    self.canvas.alpha = 1;
    NSString *signature = sgrSignature(m);
    if ([signature isEqualToString:self.signature ?: @""]) return;
    SGTrace(@"connect", @"nodes %@", signature);
    self.signature = signature;
    self.model = m;
    [self.canvas setNeedsDisplay];
}

- (void)hide {
    [self.timer invalidate];
    self.timer = nil;
    self.canvas.alpha = 0;
}

- (void)stop {
    [self hide];
    [self.canvas removeFromSuperview];
    if (self.holdsAccessibility) { self.holdsAccessibility = NO; sgrAccessibility(NO); }
}
@end

static char kOverlayKey;

static UIView *sgrSheetOf(UIViewController *picker) {
    UIView *v = picker.viewIfLoaded;
    while (v && ![v.accessibilityIdentifier isEqualToString:@"sheet-view"]) v = v.superview;
    return v;
}

static UIViewController *sgrPresented(UIViewController *c) {
    while (c.parentViewController) c = c.parentViewController;
    return c;
}

%hook _TtC26Connect_DevicePickerUIImpl26DevicePickerViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    UIView *sheet = sgrSheetOf((UIViewController *)self);
    if (!sheet) return;
    SGRConnectOverlay *o = objc_getAssociatedObject(self, &kOverlayKey);
    if (!o) {
        o = [SGRConnectOverlay new];
        objc_setAssociatedObject(self, &kOverlayKey, o, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    o.sheet = sheet;
    [o start];
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    SGRConnectOverlay *o = objc_getAssociatedObject(self, &kOverlayKey);
    UIView *sheet = sgrSheetOf((UIViewController *)self);
    if (!sheet) return;
    if (!o) {
        o = [SGRConnectOverlay new];
        objc_setAssociatedObject(self, &kOverlayKey, o, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    o.sheet = sheet;
    if (!o.timer) [o start];
}

// A page of Spotify's pushed in the sheet shows; the sheet going away keeps the look on its way down.
- (void)viewWillDisappear:(BOOL)animated {
    %orig;
    SGRConnectOverlay *o = objc_getAssociatedObject(self, &kOverlayKey);
    UIViewController *sheet = sgrPresented((UIViewController *)self);
    BOOL leaving = !sheet.presentingViewController || sheet.isBeingDismissed || sheet.presentingViewController.isBeingDismissed;
    if (!leaving) [o hide];
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    SGRConnectOverlay *o = objc_getAssociatedObject(self, &kOverlayKey);
    [o stop];
}

%end

%ctor {
    if (!SGRedesignedUI()) return;
    NSString *theme = SGThemeNow();
    if (SGRTermTheme()) sgr_connectLook = SGRConnectTerm;   // first: Terminal has the deck's parts too
    else if (SGRDeckTheme()) sgr_connectLook = SGRConnectAmp;
    else if (SGRAppleTheme()) sgr_connectLook = SGRConnectApple;
    else if (SGRPodTheme()) sgr_connectLook = SGRConnectPod;
    else if ([theme isEqualToString:@"Lucid"]) sgr_connectLook = SGRConnectLucid;
    if (sgr_connectLook == SGRConnectNone) return;
    void *ax = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
    axEnabled = ax ? (Boolean (*)(void))dlsym(ax, "_AXSApplicationAccessibilityEnabled") : NULL;
    axSetEnabled = ax ? (void (*)(Boolean))dlsym(ax, "_AXSApplicationAccessibilitySetEnabled") : NULL;
    if (!axSetEnabled) { SGLog(@"connect sheet: no _AXSApplicationAccessibilitySetEnabled, Spotify's sheet kept"); return; }
    ampChassis = sgrHex(0x1B1B24); ampButton = sgrHex(0x4A4A5E);
    ampLight = sgrHex(0x5C5C78); ampDark = sgrHex(0x08080C); ampLines = sgrHex(0x6A6A84); ampLedOff = sgrHex(0x1E4A22);
    %init;
    SGRequireClasses(@[@"_TtC26Connect_DevicePickerUIImpl26DevicePickerViewController"]);
}
