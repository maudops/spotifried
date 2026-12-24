#import "SGStyle.h"
#import "Headers/SPTEncoreIconView.h"
#import <os/lock.h>
#import "Core/SGThemeOptions.h"
#import "Core/SGLog.h"
#import "Core/SGSelectedTab.h"
#import "Core/SGGlass.h"
#import "SGFlex.h"
#import "sgcss.h"
#import "sgmatch.h"
#import <QuartzCore/QuartzCore.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach/mach_time.h>

NSString *const SGStyleDidReloadNotification = @"SGStyleDidReloadNotification";

// The style engine (docs/style-engine-plan.md). 0.85.0: the whole sheet through the C parser (sgcss.m) and matcher
// (sgmatch.m), both held to the Python prototype by harness/style-engine/cparse_check.py and cmatch_check.py, with
// variables, @import, @supports and @media, and these properties: background-color, color, opacity, visibility,
// border-radius, border-width, border-color, font-family, font-size, font-weight, letter-spacing, text-transform.
// Others parse, show as warnings, and wait for their phase.
static NSSet<NSString *> *supportedProperties(void) {
    static NSSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        set = [NSSet setWithArray:@[@"background-color", @"color", @"opacity", @"visibility", @"border-radius",
                                    @"border-width", @"border-color", @"font-family", @"font-size", @"font-weight",
                                    @"letter-spacing", @"text-transform", @"box-shadow", @"transition", @"-sg-material", @"-sg-component", @"background", @"-sg-background-blur", @"-sg-dim", @"-sg-parallax", @"-sg-lyrics-align", @"-sg-lyrics-unsung", @"-sg-lyrics-scale", @"-sg-lyrics-backing", @"-sg-player-background", @"-sg-artwork", @"backdrop-filter", @"grid-template-columns", @"gap", @"height", @"-sg-shelf-order", @"-sg-shelf-hidden", @"-sg-shelf-style", @"display", @"flex-direction", @"align-items", @"justify-content", @"flex-grow", @"aspect-ratio", @"order", @"position", @"top", @"right", @"bottom", @"left", @"-sg-artwork", @"-sg-feature-rows", @"-sg-offset-y", @"-sg-scroll-edge", @"-sg-sideways-shelves", @"-sg-text-before", @"-sg-progress", @"-sg-bevel"]];
    });
    return set;
}

#pragma mark - Generations

// One compiled stylesheet, never changed once built: a reload builds a new one and swaps it in whole (atomic).
@interface SGStyleGeneration : NSObject {
@public
    sgcss_sheet *sheet;
    sgm_engine *engine;         // used on main only, once swapped in
    BOOL *ruleOn;               // per rule: its @supports and @media hold now (worked out on main at the swap)
    unsigned stateBits;         // the SGM_ states any selector asks for: no state work at all while 0
}
@property (nonatomic) NSUInteger number;
@property (nonatomic) NSUInteger rules;
@property (nonatomic) BOOL fileExists;
@property (nonatomic, copy) NSDictionary<NSString *, NSArray<NSString *> *> *variables;   // --name -> value tokens
@end

@implementation SGStyleGeneration
- (void)dealloc {
    sgm_free(engine);
    sgcss_free(sheet);
    free(ruleOn);
}
@end

static SGStyleGeneration *sg_generation;          // main thread only
static NSArray<NSString *> *sg_problems;          // errors and warnings of the last reload
static BOOL sg_lastSwapped = YES;
static NSUInteger sg_lastNumber;

// What the engine set, by layer: property -> {ours, Spotify's own}. Spotify's comes back when no rule wants that
// property any more. Weak keys: a view that goes away takes its entry with it.
@interface SGStyled : NSObject
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *ours;
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *original;   // NSNull for none
@end
@implementation SGStyled
- (instancetype)init {
    if ((self = [super init])) {
        _ours = [NSMutableDictionary dictionary];
        _original = [NSMutableDictionary dictionary];
    }
    return self;
}
@end

static NSMapTable<CALayer *, SGStyled *> *sg_styled;
static BOOL sg_writing;
static BOOL sg_animating;   // a state change is restyling: transition applies (SGStyleStateChanged)
static void apply(UIView *view);

#pragma mark - Views for the matcher

// The class's readable name (NSStringFromClass: "YourLibrary_YourLibraryXImpl.YourLibraryView", as the registry and the
// trees have it), not object_getClassName's mangled Swift one; cached per class, the strings live for the process.
static const char *view_cls(void *v) {
    static CFMutableDictionaryRef names;
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    Class cls = object_getClass((__bridge id)v);
    os_unfair_lock_lock(&lock);
    if (!names) names = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    const char *name = CFDictionaryGetValue(names, (__bridge const void *)cls);
    if (!name) {
        name = strdup(NSStringFromClass(cls).UTF8String ?: "");
        CFDictionarySetValue(names, (__bridge const void *)cls, name);
    }
    os_unfair_lock_unlock(&lock);
    return name;
}
static const char *view_ident(void *v) {
    NSString *ident = ((__bridge UIView *)v).accessibilityIdentifier;
    return ident.length ? ident.UTF8String : NULL;
}
static void *view_parent(void *v) {
    UIView *view = (__bridge UIView *)v;
    return [view isKindOfClass:UIWindow.class] ? NULL : (__bridge void *)view.superview;
}
static unsigned sg_stateBits;   // the swapped-in generation's stateBits (main thread)

// :pressed and :selected are the view's own isHighlighted and isSelected or, for a view with neither (LibraryRow is a
// plain UIView inside its cell), those of the nearest control or cell above it (docs/style-engine-plan.md §3).
static UIView *stateHost(UIView *view) {
    int depth = 0;
    for (UIView *v = view; v && depth < 8; v = v.superview, depth++) {
        if ([v isKindOfClass:UIControl.class] || [v isKindOfClass:UICollectionViewCell.class] || [v isKindOfClass:UITableViewCell.class]) return v;
        if ([v respondsToSelector:@selector(isHighlighted)]) return v;
    }
    return nil;
}

static BOOL boolOf(id object, SEL selector) {
    return [object respondsToSelector:selector] && ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
}

// :playing is a shown Components.UI.PlayIndicator inside the element: it and every view above it not hidden or transparent, with a size
// (01-home's shortcut tiles, 46-queue's track rows: the playing one is 16x12 and shown, the rest 0x12 and hidden).
static BOOL showsPlayIndicator(UIView *view) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:view];
    for (NSUInteger seen = 0; queue.count && seen < 120; seen++) {
        UIView *v = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if (v.hidden || v.alpha < 0.01) continue;
        if ([v.accessibilityIdentifier isEqualToString:@"Components.UI.PlayIndicator"]) {
            // on Home's shortcut tiles it is a 0x0 anchor whose 12x12 animation overflows it, and the tile hides its
            // whole Shortcut.Card.Home.Content.playback view unless playing (0.86.1, phone): shown with any size counts
            if (v.bounds.size.width > 0) return YES;
            for (UIView *sub in v.subviews) if (!sub.hidden && sub.alpha >= 0.01 && sub.bounds.size.width > 0) return YES;
            return NO;
        }
        [queue addObjectsFromArray:v.subviews];
    }
    return NO;
}

static unsigned view_states(void *v) {
    if (!sg_stateBits) return 0;
    UIView *view = (__bridge UIView *)v;
    unsigned bits = 0;
    // the tab items are not controls: Spotify marks the selected one only by its label colour, so it is read from the
    // tab container (Core/SGSelectedTab.h)
    NSString *ident = view.accessibilityIdentifier;
    if ((sg_stateBits & SGM_SELECTED) && [ident hasPrefix:@"TabBar.Item."]) {
        NSString *selected = SGSelectedTabItemID(view);
        if ([ident isEqualToString:selected]) bits |= SGM_SELECTED;
    }
    if (sg_stateBits & (SGM_PRESSED | SGM_SELECTED)) {
        UIView *host = stateHost(view);
        if (boolOf(host, @selector(isHighlighted))) bits |= SGM_PRESSED;
        if (boolOf(host, @selector(isSelected))) bits |= SGM_SELECTED;
    }
    if ((sg_stateBits & SGM_PLAYING) && showsPlayIndicator(view)) bits |= SGM_PLAYING;
    // :featured: marked on the element or its cell by the layout that made it the big one (SGStyleSetFeatured)
    if (sg_stateBits & SGM_FEATURED) {
        UIView *v = view;
        // up to the cell that holds it: the tile is 5 levels under its grid cell, its cover and title further
        for (int up = 0; v && up < 16; up++, v = v.superview) {
            if (objc_getAssociatedObject(v, @selector(SGStyleSetFeatured))) { bits |= SGM_FEATURED; break; }
            if ([v isKindOfClass:UICollectionViewCell.class]) break;
        }
    }
    return bits;
}
static const sgm_views kViews = {view_cls, view_ident, view_parent, view_states};

#pragma mark - Values

static NSArray<NSString *> *texts(const sgcss_decl *d) {
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:d->nvalue];
    for (int i = 0; i < d->nvalue; i++) [out addObject:@(d->value[i].text)];
    return out;
}

// var(--x[, fallback]) replaced, depth-limited; nil when a variable is missing with no fallback
static NSArray<NSString *> *resolve(NSArray<NSString *> *toks, NSDictionary *vars, int depth) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSUInteger i = 0; i < toks.count; i++) {
        if ([toks[i] isEqualToString:@"var"] && i + 1 < toks.count && [toks[i + 1] isEqualToString:@"("]) {
            NSUInteger j = i + 2, level = 1;
            while (j < toks.count && level) {
                if ([toks[j] isEqualToString:@"("]) level++;
                else if ([toks[j] isEqualToString:@")"]) level--;
                j++;
            }
            NSArray *inner = [toks subarrayWithRange:NSMakeRange(i + 2, j - 1 - (i + 2))];
            NSString *name = inner.firstObject;
            NSArray *fallback = inner.count > 2 && [inner[1] isEqualToString:@","] ? [inner subarrayWithRange:NSMakeRange(2, inner.count - 2)] : nil;
            NSArray *sub = vars[name] && depth < 8 ? resolve(vars[name], vars, depth + 1) : (fallback ? resolve(fallback, vars, depth + 1) : nil);
            if (!sub) return nil;
            [out addObjectsFromArray:sub];
            i = j - 1;
        } else {
            [out addObject:toks[i]];
        }
    }
    return out;
}

static BOOL number(NSString *t, CGFloat *value, NSString **unit) {
    NSScanner *scan = [NSScanner scannerWithString:t];
    double v;
    if (![scan scanDouble:&v]) return NO;
    *value = v;
    if (unit) *unit = [t substringFromIndex:scan.scanLocation];
    return YES;
}

// A colour as the sheet wrote it. Made from a CGColor because a light theme's ink turns near-white UIColors made from
// components, and UIColor.whiteColor, into the ink (Redesigned/Kit/SGRAccent.x): meant for Spotify's own white words, it
// made Pod's white search field black (2026-12-12).
static UIColor *exactColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGColorRef cg = CGColorCreateSRGB(r, g, b, a);
    UIColor *colour = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return colour;
}

static UIColor *hexColor(NSString *text) {
    if (![text hasPrefix:@"#"]) return nil;
    NSString *hex = [text substringFromIndex:1];
    NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdefABCDEF"] invertedSet];
    if ([hex rangeOfCharacterFromSet:bad].location != NSNotFound) return nil;
    if (hex.length == 3 || hex.length == 4) {
        NSMutableString *wide = [NSMutableString string];
        for (NSUInteger k = 0; k < hex.length; k++) [wide appendFormat:@"%C%C", [hex characterAtIndex:k], [hex characterAtIndex:k]];
        hex = wide;
    }
    if (hex.length != 6 && hex.length != 8) return nil;
    unsigned long long v = strtoull(hex.UTF8String, NULL, 16);
    CGFloat a = 1;
    if (hex.length == 8) { a = (v & 0xFF) / 255.0; v >>= 8; }
    return exactColor(((v >> 16) & 0xFF) / 255.0, ((v >> 8) & 0xFF) / 255.0, (v & 0xFF) / 255.0, a);
}

// #hex, white, black, transparent, rgb()/rgba(), alpha(colour, n%)
static UIColor *colorOf(NSArray<NSString *> *t) {
    if (!t.count) return nil;
    if (t.count == 1) {
        if ([t[0] isEqualToString:@"white"]) return exactColor(1, 1, 1, 1);
        if ([t[0] isEqualToString:@"black"]) return UIColor.blackColor;
        if ([t[0] isEqualToString:@"transparent"]) return UIColor.clearColor;
        return hexColor(t[0]);
    }
    if (t.count >= 4 && [t[1] isEqualToString:@"("] && [t.lastObject isEqualToString:@")"]) {
        NSArray *args = [t subarrayWithRange:NSMakeRange(2, t.count - 3)];
        NSMutableArray<NSMutableArray *> *parts = [NSMutableArray arrayWithObject:[NSMutableArray array]];
        for (NSString *a in args) {
            if ([a isEqualToString:@","]) [parts addObject:[NSMutableArray array]];
            else [parts.lastObject addObject:a];
        }
        if ([t[0] isEqualToString:@"alpha"] && parts.count == 2 && [parts[1] count] == 1) {
            UIColor *base = colorOf(parts[0]);
            CGFloat v;
            NSString *unit;
            if (!base || !number(parts[1][0], &v, &unit)) return nil;
            if ([unit isEqualToString:@"%"]) v /= 100;
            CGFloat a;
            [base getRed:NULL green:NULL blue:NULL alpha:&a];
            return [base colorWithAlphaComponent:a * MAX(0, MIN(1, v))];
        }
        if (([t[0] isEqualToString:@"rgb"] || [t[0] isEqualToString:@"rgba"]) && (parts.count == 3 || parts.count == 4)) {
            CGFloat c[4] = {0, 0, 0, 1};
            for (NSUInteger k = 0; k < parts.count; k++) {
                NSString *unit;
                if ([parts[k] count] != 1 || !number(parts[k][0], &c[k], &unit)) return nil;
                if ([unit isEqualToString:@"%"]) c[k] /= 100;
                else if (k < 3) c[k] /= 255;
            }
            return exactColor(c[0], c[1], c[2], c[3]);
        }
    }
    return nil;
}

static BOOL lengthOf(NSArray<NSString *> *t, CGFloat *out) {
    NSString *unit;
    if (t.count != 1 || !number(t[0], out, &unit)) return NO;
    return unit.length == 0 || [unit isEqualToString:@"pt"] || [unit isEqualToString:@"px"];
}

static BOOL fractionOf(NSArray<NSString *> *t, CGFloat *out) {
    NSString *unit;
    if (t.count != 1 || !number(t[0], out, &unit)) return NO;
    if ([unit isEqualToString:@"%"]) *out /= 100;
    else if (unit.length) return NO;
    *out = MAX(0, MIN(1, *out));
    return YES;
}

#pragma mark - Text

// The properties that style a label's text, and inherit from a container to the labels inside it (CSS)
static NSSet<NSString *> *textProperties(void) {
    static NSSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [NSSet setWithArray:@[@"color", @"font-family", @"font-size", @"font-weight", @"letter-spacing", @"text-transform", @"-sg-text-before"]]; });
    return set;
}

static UIFontWeight weightOf(NSString *t) {
    if ([t isEqualToString:@"bold"]) return UIFontWeightBold;
    if ([t isEqualToString:@"normal"]) return UIFontWeightRegular;
    NSInteger n = t.integerValue;
    if (n <= 100) return UIFontWeightUltraLight;
    if (n <= 200) return UIFontWeightThin;
    if (n <= 300) return UIFontWeightLight;
    if (n <= 400) return UIFontWeightRegular;
    if (n <= 500) return UIFontWeightMedium;
    if (n <= 600) return UIFontWeightSemibold;
    if (n <= 700) return UIFontWeightBold;
    if (n <= 800) return UIFontWeightHeavy;
    return UIFontWeightBlack;
}

// Spotify's font restyled: the first family that exists (a registered name, or system / serif / rounded / monospace),
// the size scaled with Dynamic Type like Spotify's own text, the weight one step heavier under Bold Text.
// @font-face { font-family: "Name"; src: url("assets/f.ttf"); }: the file registered for this process (once per file)
// and the CSS family mapped to the font's PostScript name, which font-family then finds (styledFont).
static NSMutableDictionary<NSString *, NSString *> *sg_fontNames;   // CSS family -> PostScript name
static NSMutableSet<NSString *> *sg_fontFiles;

static NSString *unquoted(NSString *t) {
    return t.length >= 2 && ([t hasPrefix:@"\""] || [t hasPrefix:@"'"]) ? [t substringWithRange:NSMakeRange(1, t.length - 2)] : t;
}

static void registerFonts(NSURL *folder, const sgcss_sheet *sheet, NSMutableArray *problems) {
    @synchronized(SGStyleGeneration.class) {
        if (!sg_fontNames) {
            sg_fontNames = [NSMutableDictionary dictionary];
            sg_fontFiles = [NSMutableSet set];
        }
        for (int i = 0; i + 1 < sheet->nfonts; i += 2) {
            NSArray *family = texts(&sheet->fonts[i]), *src = texts(&sheet->fonts[i + 1]);
            if (family.count != 1 || src.count != 4 || ![src[0] isEqualToString:@"url"]) continue;
            NSString *path = unquoted(src[2]);
            if (!path.length || [path hasPrefix:@"/"] || [path containsString:@".."]) continue;
            NSURL *file = [folder URLByAppendingPathComponent:path];
            if (![NSFileManager.defaultManager fileExistsAtPath:file.path]) {
                [problems addObject:[NSString stringWithFormat:@"styles.css: warning: @font-face: %@ is not in the theme", path]];
                continue;
            }
            NSArray *descriptors = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)file));
            NSString *postscript = descriptors.count ? CFBridgingRelease(CTFontDescriptorCopyAttribute((__bridge CTFontDescriptorRef)descriptors[0], kCTFontNameAttribute)) : nil;
            if (!postscript) {
                [problems addObject:[NSString stringWithFormat:@"styles.css: warning: @font-face: %@ is not a font iOS can read", path]];
                continue;
            }
            if (![sg_fontFiles containsObject:file.path]) {
                CTFontManagerRegisterFontsForURL((__bridge CFURLRef)file, kCTFontManagerScopeProcess, NULL);
                [sg_fontFiles addObject:file.path];
            }
            sg_fontNames[unquoted(family[0])] = postscript;
        }
    }
}

static NSString *fontNameFor(NSString *family) {
    @synchronized(SGStyleGeneration.class) {
        return sg_fontNames[family] ?: family;
    }
}

static UIFont *styledFont(UIFont *font, NSDictionary *style) {
    CGFloat size = font.pointSize;
    if (style[@"font-size"]) size = [UIFontMetrics.defaultMetrics scaledValueForValue:[style[@"font-size"] doubleValue]];
    NSNumber *w = style[@"font-weight"];
    // without a font-weight the label keeps the weight it has (a heading stays bold in another family)
    NSNumber *had = [font.fontDescriptor objectForKey:UIFontDescriptorTraitsAttribute][UIFontWeightTrait];
    UIFontWeight weight = w ? w.doubleValue : had ? had.doubleValue : UIFontWeightRegular;
    if (w && UIAccessibilityIsBoldTextEnabled()) weight = MIN(UIFontWeightBlack, weight + 0.2);
    UIFont *out = nil;
    for (NSString *named in style[@"font-family"]) {
        // system-rounded, system-serif and system-mono are the language's names (sss/props.py); the short ones were the
        // only ones known here until 0.97.1, so Terminal and Lucid showed Spotify's font
        NSString *family = [named hasPrefix:@"system-"] ? [named substringFromIndex:7] : named;
        UIFontDescriptorSystemDesign design = nil;
        if ([family isEqualToString:@"serif"]) design = UIFontDescriptorSystemDesignSerif;
        else if ([family isEqualToString:@"rounded"]) design = UIFontDescriptorSystemDesignRounded;
        else if (([family isEqualToString:@"monospace"] || [family isEqualToString:@"mono"])) design = UIFontDescriptorSystemDesignMonospaced;
        if (design || [family isEqualToString:@"system"] || [family isEqualToString:@"-apple-system"]) {
            UIFont *system = [UIFont systemFontOfSize:size weight:weight];
            UIFontDescriptor *d = design ? [system.fontDescriptor fontDescriptorWithDesign:design] : system.fontDescriptor;
            out = d ? [UIFont fontWithDescriptor:d size:size] : system;
            break;
        }
        UIFont *file = [UIFont fontWithName:fontNameFor(family) size:size];
        // a family by name is its regular face: a bold label takes the family's bold where it has one (Pod's menus came
        // up regular in Helvetica Neue, 2026-12-15), as the comment above says a heading should
        if (file && weight >= UIFontWeightSemibold) {
            UIFontDescriptor *bold = [file.fontDescriptor fontDescriptorWithSymbolicTraits:file.fontDescriptor.symbolicTraits | UIFontDescriptorTraitBold];
            UIFont *heavy = bold ? [UIFont fontWithDescriptor:bold size:size] : nil;
            if (heavy && [heavy.familyName isEqualToString:file.familyName]) file = heavy;
        }
        if (file) { out = file; break; }
    }
    if (!out) out = size == font.pointSize ? font : [font fontWithSize:size];
    if (w && !style[@"font-family"]) {
        UIFontDescriptor *d = [out.fontDescriptor fontDescriptorByAddingAttributes:@{UIFontDescriptorTraitsAttribute : @{UIFontWeightTrait : @(weight)}}];
        out = [UIFont fontWithDescriptor:d size:size];
    }
    return out;
}

// -sg-text-before: "$ ls " put before the text once: a label that copies another's styled words has them already.
static NSString *beforeIn(NSArray<NSString *> *t) {
    if (t.count != 1) return nil;
    return [t[0] isEqualToString:@"none"] ? @"" : unquoted(t[0]);
}

static NSAttributedString *styledText(UILabel *label, NSAttributedString *base, NSDictionary *style) {
    NSMutableAttributedString *m = base.length ? [base mutableCopy] : [[NSMutableAttributedString alloc] initWithString:label.text ?: @""];
    NSString *transform = style[@"text-transform"];
    if ([transform isEqualToString:@"uppercase"] || [transform isEqualToString:@"lowercase"]) {
        BOOL upper = [transform isEqualToString:@"uppercase"];
        [m enumerateAttributesInRange:NSMakeRange(0, m.length) options:NSAttributedStringEnumerationReverse usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
            NSString *part = [m.string substringWithRange:range];
            [m replaceCharactersInRange:range withString:upper ? part.localizedUppercaseString : part.localizedLowercaseString];
        }];
    }
    NSString *before = style[@"-sg-text-before"];
    if (before.length && m.length && ![m.string hasPrefix:before]) [m replaceCharactersInRange:NSMakeRange(0, 0) withString:before];
    NSRange all = NSMakeRange(0, m.length);
    if (style[@"font-family"] || style[@"font-size"] || style[@"font-weight"]) {
        [m enumerateAttribute:NSFontAttributeName inRange:all options:0 usingBlock:^(UIFont *font, NSRange range, BOOL *stop) {
            [m addAttribute:NSFontAttributeName value:styledFont(font ?: label.font, style) range:range];
        }];
    }
    if (style[@"color"]) [m addAttribute:NSForegroundColorAttributeName value:style[@"color"] range:all];
    if (style[@"letter-spacing"]) [m addAttribute:NSKernAttributeName value:style[@"letter-spacing"] range:all];
    return m;
}

#pragma mark - Applying

// Spotify's icons take their colour through setters of their own, one for each state.
static char kIconColorKey, kIconActiveKey;

static BOOL isIcon(UIView *view) {
    static Class icon;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        icon = NSClassFromString(@"SPTEncoreIconView");
        if (![icon instancesRespondToSelector:@selector(setForegroundColor:)]) icon = nil;
    });
    return icon && [view isKindOfClass:icon];
}

static void writeIcon(SPTEncoreIconView *icon, UIColor *color) {
    UIColor *plain = color ?: objc_getAssociatedObject(icon, &kIconColorKey), *active = color ?: objc_getAssociatedObject(icon, &kIconActiveKey);
    if (plain) [icon setForegroundColor:plain];
    if (active && [icon respondsToSelector:@selector(setActiveForegroundColor:)]) [icon setActiveForegroundColor:active];
}

// Every property the engine can set, as what it reads back from a view and how it writes one.
static id current(UIView *view, NSString *prop) {
    CALayer *layer = view.layer;
    if ([prop isEqualToString:@"background-color"]) return layer.backgroundColor ? [UIColor colorWithCGColor:layer.backgroundColor] : NSNull.null;
    if ([prop isEqualToString:@"border-color"]) return layer.borderColor ? [UIColor colorWithCGColor:layer.borderColor] : NSNull.null;
    if ([prop isEqualToString:@"border-width"]) return @(layer.borderWidth);
    if ([prop isEqualToString:@"border-radius"]) return @(layer.cornerRadius);
    if ([prop isEqualToString:@"opacity"]) return @(view.alpha);
    if ([prop isEqualToString:@"visibility"]) return @[@(view.alpha), @(view.userInteractionEnabled)];
    if ([prop isEqualToString:@"color"]) return isIcon(view) ? NSNull.null : view.tintColor ?: NSNull.null;
    if ([prop isEqualToString:@"-sg-material"]) return @"none";
    if ([prop isEqualToString:@"-sg-bevel"]) return @"none";
    if ([prop isEqualToString:@"backdrop-filter"]) return @0;
    if ([prop isEqualToString:@"box-shadow"]) {
        return @[layer.shadowColor ? [UIColor colorWithCGColor:layer.shadowColor] : NSNull.null, @(layer.shadowOpacity),
                 @(layer.shadowRadius), [NSValue valueWithCGSize:layer.shadowOffset]];
    }
    // a label's text as Spotify last set it: the base every text style is built on
    if ([prop isEqualToString:@"text"]) return [((UILabel *)view).attributedText copy] ?: NSNull.null;
    return NSNull.null;
}

// backdrop-filter: blur(Npt), and -sg-material: blur: Core Animation's own backdrop with a gaussian filter, the way
// Redesigned/Kit/SGRSurface.m blurs (a UIVisualEffectView drew nothing inside Spotify's cells, 0.75.0). It sits in a
// view of its own whose layer is the backdrop, so it keeps the element's size by autoresizing. Private classes,
// looked up at run time: where they are missing nothing is drawn.
@interface SGBackdropView : UIView
@end
@implementation SGBackdropView
+ (Class)layerClass {
    return NSClassFromString(@"CABackdropLayer") ?: CALayer.class;
}
@end

static char kBackdropKey;

static void writeBackdrop(UIView *view, NSNumber *radius) {
    SGBackdropView *blur = objc_getAssociatedObject(view, &kBackdropKey);
    Class filterClass = NSClassFromString(@"CAFilter");
    if (radius.doubleValue <= 0 || !filterClass || !NSClassFromString(@"CABackdropLayer") || UIAccessibilityIsReduceTransparencyEnabled()) {
        [blur removeFromSuperview];
        return;
    }
    if (!blur) {
        blur = [[SGBackdropView alloc] initWithFrame:view.bounds];
        blur.userInteractionEnabled = NO;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [blur.layer setValue:@0.5 forKey:@"scale"];
        objc_setAssociatedObject(view, &kBackdropKey, blur, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    id gaussian = ((id (*)(id, SEL, id))objc_msgSend)(filterClass, NSSelectorFromString(@"filterWithType:"), @"gaussianBlur");
    [gaussian setValue:radius forKey:@"inputRadius"];
    [gaussian setValue:@YES forKey:@"inputNormalizeEdges"];
    blur.layer.filters = @[gaussian];
    blur.frame = view.bounds;
    blur.layer.cornerRadius = view.layer.cornerRadius;
    blur.layer.cornerCurve = kCACornerCurveContinuous;
    blur.layer.masksToBounds = YES;
    if (blur.superview != view) [view insertSubview:blur atIndex:0];
}

// -sg-material: a pane behind the element's content (Core/SGGlass.h), sized and rounded with it. glass and glass-clear
// are UIGlassEffect from iOS 26 (a dark chrome blur before), glass-tinted takes the element's own colour as the tint
// (Search's cards), blur is a dark material blur, solid and none show no pane. Under Reduce Transparency every pane
// becomes an opaque fill of the element's colour, or #1C1C1E (plan §6, automatic).
static char kMaterialKey;

static void writeMaterial(UIView *view, NSString *material) {
    UIVisualEffectView *pane = objc_getAssociatedObject(view, &kMaterialKey);
    BOOL wantsPane = material && ![material isEqualToString:@"none"] && ![material isEqualToString:@"solid"];
    BOOL opaque = wantsPane && UIAccessibilityIsReduceTransparencyEnabled();
    if (!wantsPane || opaque) {
        pane.hidden = YES;
        writeBackdrop(view, nil);
        return;
    }
    if ([material isEqualToString:@"blur"]) {
        pane.hidden = YES;
        writeBackdrop(view, @24);
        return;
    }
    writeBackdrop(view, nil);
    pane = SGGlassFor(view, &kMaterialKey);
    pane.hidden = NO;
    pane.frame = view.bounds;
    pane.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    pane.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;   // glass outside Spotify's nav stacks goes light otherwise
    Class glassClass = NSClassFromString(@"UIGlassEffect");
    UIVisualEffect *effect = SGGlassEffect();
    if ([material isEqualToString:@"blur"]) {
        effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark];
    } else if ([glassClass respondsToSelector:@selector(effectWithStyle:)]) {
        id glass = [glassClass effectWithStyle:[material isEqualToString:@"glass-clear"] ? 1 : 0];
        if ([material isEqualToString:@"glass-tinted"] && view.layer.backgroundColor && [glass respondsToSelector:@selector(setTintColor:)]) {
            [glass setTintColor:[UIColor colorWithCGColor:view.layer.backgroundColor]];
        }
        effect = glass;
    }
    pane.effect = effect;
    SGShapeGlass(pane, view.layer.cornerRadius, NO);
}

// -sg-bevel: the two-tone edge of a 90s control, which one border colour cannot draw: raised has its light on the top
// and left and its shade on the bottom and right, sunken the other way round. White and black over the element's own
// colour, 2 pt wide, in a view of ours that keeps the element's size.
@interface SGBevelView : UIView
@property (nonatomic) BOOL sunken;
@end
@implementation SGBevelView {
    CAShapeLayer *_first, *_second;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.layer.zPosition = 900;
    _first = [CAShapeLayer layer];
    _second = [CAShapeLayer layer];
    [self.layer addSublayer:_first];
    [self.layer addSublayer:_second];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height, b = 2;
    UIBezierPath *first = [UIBezierPath bezierPath], *second = [UIBezierPath bezierPath];
    CGPoint a[] = {{0, 0}, {w, 0}, {w - b, b}, {b, b}, {b, h - b}, {0, h}};
    CGPoint z[] = {{w, h}, {0, h}, {b, h - b}, {w - b, h - b}, {w - b, b}, {w, 0}};
    [first moveToPoint:a[0]];
    [second moveToPoint:z[0]];
    for (int i = 1; i < 6; i++) {
        [first addLineToPoint:a[i]];
        [second addLineToPoint:z[i]];
    }
    UIColor *light = [UIColor colorWithWhite:1 alpha:0.3], *shade = [UIColor colorWithWhite:0 alpha:0.6];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _first.path = first.CGPath;
    _second.path = second.CGPath;
    _first.fillColor = (_sunken ? shade : light).CGColor;
    _second.fillColor = (_sunken ? light : shade).CGColor;
    [CATransaction commit];
}
@end

static void writeBevel(UIView *view, NSString *kind) {
    static char kBevelKey;
    SGBevelView *bevel = objc_getAssociatedObject(view, &kBevelKey);
    if (!kind || [kind isEqualToString:@"none"]) {
        [bevel removeFromSuperview];
        return;
    }
    if (!bevel) {
        bevel = [[SGBevelView alloc] initWithFrame:view.bounds];
        objc_setAssociatedObject(view, &kBevelKey, bevel, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    bevel.sunken = [kind isEqualToString:@"sunken"];
    bevel.frame = view.bounds;
    if (bevel.superview != view) [view addSubview:bevel];
    [bevel setNeedsLayout];
}

static void writeProp(UIView *view, NSString *prop, id value) {
    CALayer *layer = view.layer;
    id v = value == NSNull.null ? nil : value;
    sg_writing = YES;
    if ([prop isEqualToString:@"background-color"]) layer.backgroundColor = ((UIColor *)v).CGColor;
    else if ([prop isEqualToString:@"border-color"]) layer.borderColor = ((UIColor *)v).CGColor;
    else if ([prop isEqualToString:@"border-width"]) layer.borderWidth = [v doubleValue];
    else if ([prop isEqualToString:@"border-radius"]) {
        // a continuous radius over half the short side draws nothing (0.76.0): clamp
        CGFloat r = [v doubleValue], half = MIN(view.bounds.size.width, view.bounds.size.height) / 2;
        layer.cornerRadius = half > 0 ? MIN(r, half) : r;
        if (@available(iOS 13.0, *)) layer.cornerCurve = kCACornerCurveContinuous;
    } else if ([prop isEqualToString:@"opacity"]) view.alpha = [v doubleValue];
    else if ([prop isEqualToString:@"visibility"]) {
        // never `hidden`: inside Encore stacks it crashes (AGENTS.md); alpha 0 and no touches
        NSArray *pair = v;
        view.alpha = [pair[0] doubleValue];
        view.userInteractionEnabled = [pair[1] boolValue];
    } else if ([prop isEqualToString:@"color"]) {
        if (isIcon(view)) writeIcon((SPTEncoreIconView *)view, v);
        else view.tintColor = v;
    }
    else if ([prop isEqualToString:@"-sg-material"]) writeMaterial(view, v);
    else if ([prop isEqualToString:@"-sg-bevel"]) writeBevel(view, v);
    else if ([prop isEqualToString:@"backdrop-filter"]) writeBackdrop(view, v);
    else if ([prop isEqualToString:@"box-shadow"]) {
        // [colour, opacity, radius, offset]; a clipping view cuts its own shadow off (plan §4: a plate behind it comes later)
        NSArray *shadow = v;
        layer.shadowColor = shadow[0] == NSNull.null ? NULL : ((UIColor *)shadow[0]).CGColor;
        layer.shadowOpacity = [shadow[1] floatValue];
        layer.shadowRadius = [shadow[2] doubleValue];
        layer.shadowOffset = [shadow[3] CGSizeValue];
    }
    else if ([prop isEqualToString:@"text"]) {
        UILabel *label = (UILabel *)view;
        if ([v isKindOfClass:NSDictionary.class]) {
            id base = [sg_styled objectForKey:layer].original[@"text"];
            label.attributedText = styledText(label, base == NSNull.null ? nil : base, v);
            // Spotify sized a chip and the player's "playing from" for its own font: a wider one shrinks to fit there
            // rather than ending in "Play…". Short labels only, a long title still ends in its "…".
            // An Encore button's word is one line too, whatever its label says: Lucid's rounded "Continue" broke
            // into "Continu / e" on Spotify's local network page (Mac, 0.102.58).
            BOOL inButton = NO;
            for (UIView *up = label.superview; up && !inButton && up != label.window; up = up.superview)
                inButton = [up.accessibilityIdentifier hasPrefix:@"Encore.Button."];
            if (inButton && v[@"font-family"] && ![label.text containsString:@"\n"]) {
                if (label.numberOfLines != 1) label.numberOfLines = 1;
                // and measured again: the button takes its width from the word, measured in Spotify's font (68 pt for
                // "Continue", which Terminal's mono cut to "conti…")
                CGFloat wants = ceil([label sizeThatFits:CGSizeMake(CGFLOAT_MAX, CGFLOAT_MAX)].width);
                if (wants > label.bounds.size.width + 1) {
                    [label invalidateIntrinsicContentSize];
                    for (UIView *up = label.superview; up && up != label.window; up = up.superview) {
                        [up invalidateIntrinsicContentSize];
                        [up setNeedsLayout];
                        if ([up.accessibilityIdentifier hasPrefix:@"Encore.Button."]) break;
                    }
                }
            }
            if (v[@"font-family"] && label.numberOfLines == 1 && label.bounds.size.width > 0 && label.bounds.size.width < 100) {
                label.adjustsFontSizeToFitWidth = YES;
                label.minimumScaleFactor = 0.65;
            }
        } else {
            label.attributedText = v;   // Spotify's own back
        }
    }
    sg_writing = NO;
}

// box-shadow: none | x y [blur] [colour] (harness/style-engine/sss/props.py, shadow): the layer has one shadow.
// As [colour, opacity, radius, offset]; the colour's alpha becomes the opacity, CSS's blur is twice the layer's radius.
static NSArray *shadowOf(NSArray<NSString *> *t) {
    if (t.count == 1 && [t[0] isEqualToString:@"none"]) return @[NSNull.null, @0, @3, [NSValue valueWithCGSize:CGSizeMake(0, -3)]];
    NSUInteger k = 0;
    CGFloat len[3] = {0, 0, 0};
    while (k < t.count && k < 3 && lengthOf(@[t[k]], &len[k])) k++;
    if (k < 2) return nil;
    UIColor *color = k < t.count ? colorOf([t subarrayWithRange:NSMakeRange(k, t.count - k)]) : [UIColor colorWithWhite:0 alpha:0.5];
    if (!color) return nil;
    CGFloat alpha = 1;
    [color getRed:NULL green:NULL blue:NULL alpha:&alpha];
    return @[[color colorWithAlphaComponent:1], @(alpha), @(len[2] / 2), [NSValue valueWithCGSize:CGSizeMake(len[0], len[1])]];
}

// transition: property duration [easing], ... -> {property: seconds} ("all" for every property).
static NSDictionary *transitionOf(NSArray<NSString *> *t) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    NSMutableArray *part = [NSMutableArray array];
    for (NSString *tok in [t arrayByAddingObject:@","]) {
        if (![tok isEqualToString:@","]) {
            [part addObject:tok];
            continue;
        }
        if (part.count >= 2) {
            CGFloat d;
            NSString *unit;
            if (number(part[1], &d, &unit) && ([unit isEqualToString:@"s"] || [unit isEqualToString:@"ms"])) out[part[0]] = @([unit isEqualToString:@"ms"] ? d / 1000 : d);
        }
        [part removeAllObjects];
    }
    return out.count ? out : nil;
}

// The value a declaration asks for, in the form writeProp() takes; nil when it cannot be read
static id wanted(UIView *view, NSString *prop, NSArray<NSString *> *t) {
    CGFloat f;
    if ([prop isEqualToString:@"background-color"] || [prop isEqualToString:@"border-color"] || [prop isEqualToString:@"color"]) return colorOf(t);
    if ([prop isEqualToString:@"border-width"] || [prop isEqualToString:@"border-radius"]) return lengthOf(t, &f) ? @(f) : nil;
    if ([prop isEqualToString:@"opacity"]) return fractionOf(t, &f) ? @(f) : nil;
    if ([prop isEqualToString:@"font-size"] || [prop isEqualToString:@"letter-spacing"]) return lengthOf(t, &f) ? @(f) : nil;
    if ([prop isEqualToString:@"font-weight"] && t.count == 1) return @(weightOf(t[0]));
    if ([prop isEqualToString:@"text-transform"] && t.count == 1) return t[0];
    if ([prop isEqualToString:@"-sg-text-before"]) return beforeIn(t);
    if ([prop isEqualToString:@"box-shadow"]) return shadowOf(t);
    // the flex pass (SGFlex.h): idents as they are, numbers and lengths as NSNumbers
    if ([@[@"display", @"flex-direction", @"align-items", @"justify-content", @"position"] containsObject:prop] && t.count == 1) {
        NSString *v = [t[0] stringByReplacingOccurrencesOfString:@"flex-" withString:@""];   // flex-start -> start
        return [prop isEqualToString:@"display"] || [prop isEqualToString:@"position"] || [prop isEqualToString:@"flex-direction"] ? t[0] : v;
    }
    if ([@[@"top", @"right", @"bottom", @"left", @"gap"] containsObject:prop]) return lengthOf(t, &f) ? @(f) : nil;
    if ([prop isEqualToString:@"flex-grow"] || [prop isEqualToString:@"order"]) {
        NSString *unit;
        return t.count == 1 && number(t[0], &f, &unit) && !unit.length ? @(f) : nil;
    }
    if ([prop isEqualToString:@"aspect-ratio"]) {
        // 1, 16 / 9
        NSString *unit;
        CGFloat a, b;
        if (t.count == 1 && number(t[0], &a, &unit) && a > 0) return @(a);
        if (t.count == 3 && [t[1] isEqualToString:@"/"] && number(t[0], &a, &unit) && number(t[2], &b, &unit) && a > 0 && b > 0) return @(a / b);
        return nil;
    }
    if ([prop isEqualToString:@"backdrop-filter"]) {
        // blur(Npt) or none
        if (t.count == 1 && [t[0] isEqualToString:@"none"]) return @0;
        CGFloat r;
        if (t.count == 4 && [t[0] isEqualToString:@"blur"] && [t[1] isEqualToString:@"("] && lengthOf(@[t[2]], &r)) return @(r);
        return nil;
    }
    if ([prop isEqualToString:@"-sg-artwork"] && t.count == 1 && [@[@"square", @"rounded", @"circle", @"hidden", @"record", @"dot"] containsObject:t[0]]) return t[0];
    if ([prop isEqualToString:@"-sg-material"] && t.count == 1 && [@[@"none", @"glass", @"glass-clear", @"glass-tinted", @"blur", @"solid"] containsObject:t[0]]) return t[0];
    if ([prop isEqualToString:@"-sg-bevel"] && t.count == 1 && [@[@"none", @"raised", @"sunken"] containsObject:t[0]]) return t[0];
    if ([prop isEqualToString:@"transition"]) return transitionOf(t);
    if ([prop isEqualToString:@"font-family"]) {
        NSMutableArray *families = [NSMutableArray array];
        NSMutableString *current = [NSMutableString string];
        for (NSString *tok in [t arrayByAddingObject:@","]) {
            if ([tok isEqualToString:@","]) {
                if (current.length) [families addObject:[current copy]];
                [current setString:@""];
                continue;
            }
            NSString *bare = tok.length >= 2 && ([tok hasPrefix:@"\""] || [tok hasPrefix:@"'"]) ? [tok substringWithRange:NSMakeRange(1, tok.length - 2)] : tok;
            if (current.length) [current appendString:@" "];
            [current appendString:bare];
        }
        return families.count ? families : nil;
    }
    if ([prop isEqualToString:@"visibility"] && t.count == 1) {
        if ([t[0] isEqualToString:@"hidden"] || [t[0] isEqualToString:@"collapse"]) return @[@0, @NO];
        if ([t[0] isEqualToString:@"visible"]) return nil;   // visible: Spotify's own, so no entry
    }
    return nil;
}

// Sets `props` on the view (prop -> value), and gives back Spotify's own for any it set before and not now.
static void settle(UIView *view, NSDictionary<NSString *, id> *props) {
    CALayer *layer = view.layer;
    SGStyled *styled = [sg_styled objectForKey:layer];
    if (!styled && !props.count) return;
    if (!styled) {
        styled = [SGStyled new];
        [sg_styled setObject:styled forKey:layer];
    }
    for (NSString *prop in styled.ours.allKeys) {
        if (props[prop]) continue;
        writeProp(view, prop, styled.original[prop]);
        [styled.ours removeObjectForKey:prop];
        [styled.original removeObjectForKey:prop];
    }
    // transition: animated only for changes a state change makes (sg_animating), never for a view appearing; Reduce
    // Motion keeps it to a 0.15 s fade (plan §6)
    NSDictionary *transition = sg_animating ? props[@"transition"] : nil;
    [props enumerateKeysAndObjectsUsingBlock:^(NSString *prop, id value, BOOL *stop) {
        if ([prop isEqualToString:@"transition"]) return;
        if (!styled.original[prop]) styled.original[prop] = current(view, prop);
        BOOL changed = ![styled.ours[prop] isEqual:value];
        styled.ours[prop] = value;
        NSNumber *seconds = changed ? (transition[prop] ?: transition[@"all"]) : nil;
        if (seconds.doubleValue > 0) {
            NSTimeInterval d = UIAccessibilityIsReduceMotionEnabled() ? MIN(seconds.doubleValue, 0.15) : seconds.doubleValue;
            [UIView animateWithDuration:d delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
                writeProp(view, prop, value);
            } completion:nil];
        } else {
            writeProp(view, prop, value);
        }
    }];
    if (!styled.ours.count) [sg_styled removeObjectForKey:layer];
}

// The text properties set on a container are passed down to the labels inside it (CSS inheritance), kept on the
// container as "inherited-text" (writeProp() ignores that name). A label takes the nearest such style above it.
static NSDictionary *inheritedText(UIView *view) {
    for (UIView *up = view.superview; up; up = up.superview) {
        NSDictionary *t = [sg_styled objectForKey:up.layer].ours[@"inherited-text"];
        if (t) return t;
    }
    return nil;
}

static void restyleLabels(UIView *view) {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:UILabel.class]) apply(sub);
        restyleLabels(sub);
    }
}

// The view controller classes above a view (the screen it is on, docs/style-engine-plan.md "Selectors": page headers
// sit outside the views that carry the page ids, so screens are scoped by controller, not by an anchor view).
static NSSet<NSString *> *controllersAbove(UIView *view) {
    NSMutableSet *out = [NSMutableSet set];
    for (UIView *v = view; v; v = v.superview) {
        UIResponder *next = v.nextResponder;
        if ([next isKindOfClass:UIViewController.class]) [out addObject:NSStringFromClass([next class])];   // the readable Swift name, as the registry has it
    }
    return out;
}

static BOOL inScreens(const sgcss_rule *rule, UIView *view, NSSet<NSString *> *__strong *above) {
    for (int i = 0; i < rule->nscreens; i++) {
        const char *const *ctrls = sgm_screen_controllers(rule->screens[i]);
        if (!ctrls) continue;
        if (!ctrls[0]) return YES;   // a screen with no controllers (the app's chrome): everywhere
        if (!*above) *above = controllersAbove(view);
        for (; *ctrls; ctrls++) if ([*above containsObject:@(*ctrls)]) return YES;
    }
    return NO;
}

static unsigned long sg_costViews;
static uint64_t sg_costTicks;

void SGStyleCost(unsigned long *views, double *seconds) {
    static mach_timebase_info_data_t base;
    if (!base.denom) mach_timebase_info(&base);
    if (views) *views = sg_costViews;
    if (seconds) *seconds = (double)sg_costTicks * base.numer / base.denom / 1e9;
}

void SGStyleApply(UIView *view) {
    if (!sg_generation.rules && !sg_styled.count) return;
    uint64_t start = mach_absolute_time();
    apply(view);
    sg_costTicks += mach_absolute_time() - start;
    sg_costViews++;
}

static char kDotKey;   // the fill of `-sg-artwork: dot`

static void apply(UIView *view) {
    SGStyleGeneration *g = sg_generation;
    NSMutableDictionary<NSString *, id> *props = nil;
    if (g.rules) {
        // the last hits win, so none may be cut off: a view matching more than this is logged and keeps the first ones
        enum { kMaxHits = 256 };
        sgm_hit hits[kMaxHits];
        int n = sgm_match(g->engine, (__bridge void *)view, hits, kMaxHits);
        if (n > kMaxHits) {
            static BOOL warned;
            if (!warned) SGLog(@"style: a %s matches %d selectors, over %d; the rest are ignored", object_getClassName(view), n, kMaxHits);
            warned = YES;
            n = kMaxHits;
        }
        // Most views: no rule is about them, nothing was set on them, and they are no label under a styled container.
        // Every view entering a window comes through here, so a menu's few hundred must cost nothing.
        if (!n && ![sg_styled objectForKey:view.layer] && !SGFlexAnyContainer() && !objc_getAssociatedObject(view, &kDotKey)
            && !([view isKindOfClass:UILabel.class] && sg_styled.count && inheritedText(view))
            && ![view.accessibilityIdentifier isEqualToString:@"SPTNowPlayingBar"]) return;
        props = [NSMutableDictionary dictionary];
        NSMutableDictionary<NSString *, NSArray *> *decls = [NSMutableDictionary dictionary];
        NSSet<NSString *> *above = nil;   // worked out only when a matched rule is inside @screen
        for (int i = 0; i < n; i++) {
            if (!g->ruleOn[hits[i].rule]) continue;
            const sgcss_rule *rule = &g->sheet->rules[hits[i].rule];
            if (rule->nscreens && !inScreens(rule, view, &above)) continue;
            for (int d = 0; d < rule->ndecls; d++) decls[@(rule->decls[d].prop)] = texts(&rule->decls[d]);   // the last one wins
        }
        [decls enumerateKeysAndObjectsUsingBlock:^(NSString *prop, NSArray *raw, BOOL *stop) {
            if (![supportedProperties() containsObject:prop]) return;
            NSArray *t = resolve(raw, g.variables, 0);
            id value = t ? wanted(view, prop, t) : nil;
            if (value) props[prop] = value;
        }];
        // Reduce Transparency: a material or backdrop blur gives way to an opaque fill, the element's colour laid over the
        // palette's surface (plan §6), so a 7 % frost stays a dark surface (0.87.0's Nocturne tiles went pale lavender
        // when the frost was raised to full strength). Set as the element's background, which the engine restores.
        NSString *material = props[@"-sg-material"];
        BOOL blurs = (material && ![material isEqualToString:@"none"] && ![material isEqualToString:@"solid"]) || [props[@"backdrop-filter"] doubleValue] > 0;
        if (blurs && UIAccessibilityIsReduceTransparencyEnabled()) {
            NSNumber *surfaceRGB = SGStylePalette()[@"surface"];
            uint32_t sv = surfaceRGB ? surfaceRGB.unsignedIntValue : 0x1C1C1E;
            CGFloat sr = ((sv >> 16) & 0xFF) / 255.0, sg = ((sv >> 8) & 0xFF) / 255.0, sb = (sv & 0xFF) / 255.0;
            CGFloat fr = 0, fg = 0, fb = 0, fa = 0;
            [(UIColor *)props[@"background-color"] getRed:&fr green:&fg blue:&fb alpha:&fa];
            props[@"background-color"] = [UIColor colorWithRed:fr * fa + sr * (1 - fa) green:fg * fa + sg * (1 - fa) blue:fb * fa + sb * (1 - fa) alpha:1];
        }
    }
    if (!props) props = [NSMutableDictionary dictionary];
    // -sg-artwork at run time (phase 8): square and circle as a radius, hidden as visibility; record is the player's
    // own (a launch-time setting, Kit/SGRThemeSettings.m)
    NSString *artwork = [props[@"-sg-artwork"] isKindOfClass:NSString.class] ? props[@"-sg-artwork"] : nil;
    if ([artwork isEqualToString:@"square"]) props[@"border-radius"] = @0;
    else if ([artwork isEqualToString:@"circle"]) props[@"border-radius"] = @9999;
    else if ([artwork isEqualToString:@"hidden"]) props[@"visibility"] = @[@0, @NO];
    // dot: the picture covered by a solid fill of the element's background-color, inside whatever round slot clips it
    // (Amp '97's LEDs on the shortcut rows: dark, lit when that playlist plays). The fill is a layer of ours over
    // Spotify's image, so its own fades and reloads cannot uncover it.
    CALayer *dot = objc_getAssociatedObject(view, &kDotKey);
    if ([artwork isEqualToString:@"dot"]) {
        UIColor *fill = [props[@"background-color"] isKindOfClass:UIColor.class] ? props[@"background-color"] : UIColor.blackColor;
        if (!dot) {
            dot = [CALayer layer];
            dot.zPosition = 1000;
            objc_setAssociatedObject(view, &kDotKey, dot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (dot.superlayer != view.layer) [view.layer addSublayer:dot];
        [CATransaction begin];
        [CATransaction setDisableActions:!sg_animating];
        dot.frame = view.layer.bounds;
        dot.backgroundColor = fill.CGColor;
        [CATransaction commit];
        [props removeObjectForKey:@"background-color"];
        props[@"visibility"] = @[@1, @YES];
        if (view.alpha < 0.99) view.alpha = 1;
    } else if (dot) {
        [dot removeFromSuperlayer];
        objc_setAssociatedObject(view, &kDotKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [props removeObjectForKey:@"-sg-artwork"];
    // the engine's components on Spotify's now playing bar (SGComponents.m)
    if ([view.accessibilityIdentifier isEqualToString:@"SPTNowPlayingBar"]) SGComponentsStyleBar(view, props[@"color"]);
    // the flex pass: container properties to the element, item properties to the part (SGFlex.h); a registry-named view
    // inside a flex element takes part even with no properties of its own
    NSMutableDictionary *container = nil, *item = [NSMutableDictionary dictionary];
    if ([props[@"display"] isEqualToString:@"flex"]) {
        container = [NSMutableDictionary dictionary];
        for (NSString *k in @[@"display", @"flex-direction", @"align-items", @"justify-content", @"gap"]) if (props[k]) container[k] = props[k];
    }
    SGFlexSetContainer(view, container);
    for (NSString *k in @[@"flex-grow", @"aspect-ratio", @"order", @"position", @"top", @"right", @"bottom", @"left"]) if (props[k]) item[k] = props[k];
    if (item.count) {
        SGFlexSetItem(view, item);
    } else if (SGFlexAnyContainer() && g.rules) {
        sgm_names names = sgm_names_of(g->engine, (__bridge void *)view);
        if ((names.w[0] || names.w[1]) && SGFlexContainerAbove(view)) SGFlexSetItem(view, @{});
    }
    [props removeObjectsForKeys:@[@"display", @"flex-direction", @"align-items", @"justify-content", @"flex-grow", @"aspect-ratio", @"order",
                                  @"position", @"top", @"right", @"bottom", @"left", @"gap", @"grid-template-columns", @"height",
                                  @"-sg-shelf-order", @"-sg-shelf-hidden", @"-sg-shelf-style", @"-sg-feature-rows", @"-sg-offset-y", @"-sg-scroll-edge", @"-sg-sideways-shelves"]];
    BOOL isLabel = [view isKindOfClass:UILabel.class];
    id before = [sg_styled objectForKey:view.layer].ours[@"inherited-text"];
    NSMutableDictionary *textStyle = [NSMutableDictionary dictionary];
    for (NSString *key in textProperties()) if (props[key]) textStyle[key] = props[key];
    if (isLabel) {
        // its own text properties over the ones it inherits, built into one attributed text
        NSDictionary *inherited = sg_styled.count ? inheritedText(view) : nil;
        NSMutableDictionary *merged = inherited ? [inherited mutableCopy] : [NSMutableDictionary dictionary];
        [merged addEntriesFromDictionary:textStyle];
        [props removeObjectsForKeys:textProperties().allObjects];
        if (merged.count) props[@"text"] = merged;
    } else if (textStyle.count) {
        props[@"inherited-text"] = textStyle;
        BOOL glyph = [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UIButton.class] || isIcon(view);
        for (NSString *key in textProperties()) if (!(glyph && [key isEqualToString:@"color"])) [props removeObjectForKey:key];
    }
    settle(view, props);
    id after = props[@"inherited-text"];
    if (!isLabel && (before || after) && ![before isEqual:after]) restyleLabels(view);
}

void SGStyleLabelChanged(UILabel *label, SGLabelChange change) {
    if (sg_writing || !sg_styled.count) return;
    SGStyled *styled = [sg_styled objectForKey:label.layer];
    NSDictionary *style = styled.ours[@"text"];
    if (!style) return;
    id base = styled.original[@"text"];
    if (change == SGLabelChangedText || ![base isKindOfClass:NSAttributedString.class] || ![base length]) {
        // Spotify set new text (a reused cell, a new song): it becomes the base, and the style goes back on top
        styled.original[@"text"] = [label.attributedText copy] ?: NSNull.null;
    } else {
        // only a new font or colour: the label's text is still ours (upper-cased, say), so keep Spotify's own
        // text as the base and give it the new attribute, which is what UIKit did to the whole label
        NSMutableAttributedString *m = [base mutableCopy];
        NSRange all = NSMakeRange(0, m.length);
        if (change == SGLabelChangedFont && label.font) [m addAttribute:NSFontAttributeName value:label.font range:all];
        if (change == SGLabelChangedColor && label.textColor) [m addAttribute:NSForegroundColorAttributeName value:label.textColor range:all];
        styled.original[@"text"] = m;
    }
    writeProp(label, @"text", style);
}

BOOL SGStyleGuarding(void) {
    return !sg_writing && sg_styled.count > 0;
}

UIColor *SGStyleIconColor(UIView *icon, UIColor *color, BOOL active) {
    if (sg_writing || !sg_styled) return color;
    objc_setAssociatedObject(icon, active ? &kIconActiveKey : &kIconColorKey, color, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    id ours = sg_styled.count ? [sg_styled objectForKey:icon.layer].ours[@"color"] : nil;
    return [ours isKindOfClass:UIColor.class] ? ours : color;
}

UIColor *SGStyleLabelOwnColor(UILabel *label) {
    SGStyled *styled = sg_styled.count ? [sg_styled objectForKey:label.layer] : nil;
    NSAttributedString *base = styled.ours[@"text"] ? styled.original[@"text"] : nil;
    UIColor *own = [base isKindOfClass:NSAttributedString.class] && base.length
        ? [base attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] : nil;
    return own ?: label.textColor;
}

BOOL SGStyleOwnsColor(CALayer *layer, CGColorRef color) {
    if (!color || !NSThread.isMainThread || !sg_styled.count) return NO;
    id ours = [sg_styled objectForKey:layer].ours[@"background-color"];
    if (![ours isKindOfClass:UIColor.class] || !CGColorEqualToColor(((UIColor *)ours).CGColor, color)) return NO;
    CGFloat r, g, b, a;
    if (![(UIColor *)ours getRed:&r green:&g blue:&b alpha:&a]) return NO;
    uint32_t rgb = ((uint32_t)lround(r * 255) << 16) | ((uint32_t)lround(g * 255) << 8) | (uint32_t)lround(b * 255);
    return rgb != SGStylePalette()[@"base"].unsignedIntValue;   // no palette: black, the redesign's own base
}

CGColorRef SGStyleGuardedColor(CALayer *layer, CGColorRef color) {
    return SGStyleGuardedLayerColor(layer, @"background-color", color);
}

CGColorRef SGStyleGuardedLayerColor(CALayer *layer, NSString *prop, CGColorRef color) {
    SGStyled *styled = [sg_styled objectForKey:layer];
    UIColor *ours = styled.ours[prop];
    if (!ours || (id)ours == NSNull.null) return NULL;
    // Spotify (or the look) set a colour of its own: remember it for when the rule goes, keep drawing ours
    styled.original[prop] = color ? [UIColor colorWithCGColor:color] : NSNull.null;
    return ours.CGColor;
}

BOOL SGStyleGuardedNumber(CALayer *layer, NSString *prop, CGFloat value, CGFloat *ours) {
    SGStyled *styled = [sg_styled objectForKey:layer];
    NSNumber *mine = styled.ours[prop];
    if (![mine isKindOfClass:NSNumber.class]) return NO;
    // the redesign's own rounding (Redesigned/Home/HomeCards.x) re-sets the radius on every layout: keep ours,
    // remembering theirs for when the rule goes
    styled.original[prop] = @(value);
    CGFloat v = mine.doubleValue;
    if ([prop isEqualToString:@"border-radius"]) {
        CGFloat half = MIN(layer.bounds.size.width, layer.bounds.size.height) / 2;
        if (half > 0) v = MIN(v, half);
    }
    *ours = v;
    return YES;
}

static NSArray<UIWindow *> *windows(void) {
    NSMutableArray<UIWindow *> *all = [NSMutableArray array];
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:UIWindowScene.class]) [all addObjectsFromArray:((UIWindowScene *)scene).windows];
    }
    return all;
}

static NSUInteger restyleAll(void) {
    NSUInteger views = 0;
    for (UIWindow *window in windows()) {
        NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
        while (stack.count) {
            UIView *view = stack.lastObject;
            [stack removeLastObject];
            views++;
            SGStyleApply(view);
            [stack addObjectsFromArray:view.subviews];
        }
    }
    return views;
}

// A control or cell was pressed, let go, selected or deselected: restyle what is inside it, when a rule asks for
// that state (Core/Style/SGStyleHooks.x). A few dozen views; nothing at all while no rule names a state.
void SGStyleStateChanged(UIView *host, unsigned state) {
    if (!(sg_stateBits & state) || !host.window) return;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:host];
    for (NSUInteger seen = 0; stack.count && seen < 400; seen++) {
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        sg_animating = YES;
        SGStyleApply(view);
        sg_animating = NO;
        [stack addObjectsFromArray:view.subviews];
    }
}

// The selected tab changed: restyle the tab items, when a rule asks for :selected.
// Once more after a moment: Spotify paints the tab's icon itself after the change, white over the theme's colour (0.95.14).
static void restyleTabs(void);
void SGStyleTabChanged(void) {
    if (!(sg_stateBits & SGM_SELECTED)) return;
    restyleTabs();
    for (NSNumber *delay in @[@0.15, @0.6]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ restyleTabs(); });
    }
}

static void restyleTabs(void) {
    for (UIWindow *window in windows()) {
        NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:window];
        while (stack.count) {
            UIView *view = stack.lastObject;
            [stack removeLastObject];
            if ([view.accessibilityIdentifier hasPrefix:@"TabBar.Item."]) SGStyleStateChanged(view, SGM_SELECTED);
            else [stack addObjectsFromArray:view.subviews];
        }
    }
}

// Spotify shows a row's indicator by its alpha some time after the row is on screen, which no other hook hears about: the
// playing row of a playlist just opened stayed plain (0.95.14).
void SGStyleIndicatorChanged(UIView *indicator) {
    if (!(sg_stateBits & SGM_PLAYING) || !indicator.window) return;
    UIView *host = nil;
    for (UIView *up = indicator.superview; up && !host; up = up.superview) if ([up isKindOfClass:UICollectionViewCell.class] || [up isKindOfClass:UITableViewCell.class]) host = up;
    __weak UIView *weakHost = host;
    if (host) dispatch_async(dispatch_get_main_queue(), ^{ if (weakHost) SGStyleStateChanged(weakHost, SGM_PLAYING); });
}

// The song changed (Shared/Player/StylePlaying.m): rows and tiles move their play indicator as they reconfigure,
// a moment later, so restyle the screen then, when a rule asks for :playing.
void SGStylePlayingChanged(void) {
    if (!(sg_stateBits & SGM_PLAYING)) return;
    for (NSNumber *delay in @[@0.3, @1.2]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (sg_stateBits & SGM_PLAYING) restyleAll();
        });
    }
}

#pragma mark - Conditions

static BOOL conditionHolds(const char *cond) {
    NSString *c = @(cond);
    if ([c isEqualToString:@"glass"]) {
        if (@available(iOS 26.0, *)) return YES;
        return NO;
    }
    if ([c isEqualToString:@"backdrop"]) return YES;
    if ([c hasPrefix:@"ios("]) return NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= [[c substringFromIndex:4] integerValue];
    if ([c isEqualToString:@"media:prefers-reduced-motion"]) return UIAccessibilityIsReduceMotionEnabled();
    if ([c isEqualToString:@"media:prefers-reduced-transparency"]) return UIAccessibilityIsReduceTransparencyEnabled();
    if ([c isEqualToString:@"media:prefers-contrast:more"]) return UIAccessibilityDarkerSystemColorsEnabled();
    if ([c isEqualToString:@"media:bold-text"]) return UIAccessibilityIsBoldTextEnabled();
    return NO;
}

static void decideRules(SGStyleGeneration *g) {
    for (int r = 0; r < g->sheet->nrules; r++) {
        const sgcss_rule *rule = &g->sheet->rules[r];
        BOOL on = YES;   // @screen is decided per view (inScreens)
        for (int c = 0; on && c < rule->nconditions; c++) on = conditionHolds(rule->conditions[c]);
        g->ruleOn[r] = on;
    }
}

#pragma mark - Loading

NSURL *SGStyleFolder(void) {
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return [documents URLByAppendingPathComponent:@"spoti.pw/Themes/current" isDirectory:YES];
}

// The last sheet that compiled clean, kept so a launch with a broken styles.css still starts from it
// (Application Support, not Documents: it is the engine's, not the author's).
static NSURL *lastGoodFolder(void) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"spoti.pw/Themes/last-good" isDirectory:YES];
}

static dispatch_queue_t compileQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("pw.spoti.style", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

// Parses `rel` in `folder` and, imports first (where the @import stands), absorbs it into `into`. Problems are
// collected as "file:line:col: severity: message"; `errors` counts the errors.
static void visit(NSURL *folder, NSString *rel, sgcss_sheet *into, NSMutableSet *seen, NSMutableArray *problems,
                  NSUInteger *errors, NSMutableArray<NSString *> *files) {
    if ([seen containsObject:rel]) return;
    [seen addObject:rel];
    NSData *data = [NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:rel]];
    if (!data) {
        [problems addObject:[NSString stringWithFormat:@"%@: error: cannot be read", rel]];
        (*errors)++;
        return;
    }
    [files addObject:rel];
    sgcss_sheet *sheet = sgcss_parse(data.bytes, data.length, sgm_element_names(), sgm_screen_names());
    for (int i = 0; i < sheet->nproblems; i++) {
        sgcss_problem *p = &sheet->problems[i];
        [problems addObject:[NSString stringWithFormat:@"%@:%d:%d: %@: %s", rel, p->line, p->col, p->warning ? @"warning" : @"error", p->message]];
        if (!p->warning) (*errors)++;
    }
    for (int i = 0; i < sheet->nimports; i++) visit(folder, @(sheet->imports[i].path), into, seen, problems, errors, files);
    for (int r = 0; r < sheet->nrules; r++) {
        // a state the element never takes would never match: say so (the linter's check, plan §6)
        for (int i = 0; i < sheet->rules[r].nselectors; i++) {
            const sgcss_selector *sel = &sheet->rules[r].selectors[i];
            for (int c = 0; c < sel->ncompounds; c++) {
                const sgcss_compound *comp = &sel->compounds[c];
                if (!comp->name) continue;
                unsigned allowed = sgm_element_states(comp->name);
                for (int k = 0; k < comp->nstates; k++) {
                    const char *st = comp->states[k];
                    unsigned bit = !strcmp(st, "playing") ? SGM_PLAYING : !strcmp(st, "selected") ? SGM_SELECTED : !strcmp(st, "pressed") ? SGM_PRESSED : !strcmp(st, "featured") ? SGM_FEATURED : 0;
                    if (!bit || (allowed & bit)) continue;
                    NSMutableArray *has = [NSMutableArray array];
                    if (allowed & SGM_PLAYING) [has addObject:@":playing"];
                    if (allowed & SGM_SELECTED) [has addObject:@":selected"];
                    if (allowed & SGM_PRESSED) [has addObject:@":pressed"];
                    if (allowed & SGM_FEATURED) [has addObject:@":featured"];
                    NSString *which = has.count ? [NSString stringWithFormat:@"it has %@", [has componentsJoinedByString:@", "]] : @"it has none";
                    [problems addObject:[NSString stringWithFormat:@"%@:%d:%d: error: %s has no :%s state (%@)", rel, sel->line, sel->col, comp->name, st, which]];
                    (*errors)++;
                }
            }
        }
        for (int d = 0; d < sheet->rules[r].ndecls; d++) {
            sgcss_decl *decl = &sheet->rules[r].decls[d];
            if (![supportedProperties() containsObject:@(decl->prop)]) {
                [problems addObject:[NSString stringWithFormat:@"%@:%d:%d: warning: %s is not read by this build yet", rel, decl->line, decl->col, decl->prop]];
            }
        }
    }
    sgcss_absorb(into, sheet);
}

static SGStyleGeneration *compileEntry(NSURL *folder, NSString *entry, NSMutableArray *problems, NSUInteger *errors, NSMutableArray *files);

static SGStyleGeneration *compileFolder(NSURL *folder, NSMutableArray *problems, NSUInteger *errors, NSMutableArray *files) {
    return compileEntry(folder, @"styles.css", problems, errors, files);
}

static SGStyleGeneration *compileEntry(NSURL *folder, NSString *entry, NSMutableArray *problems, NSUInteger *errors, NSMutableArray *files) {
    SGStyleGeneration *g = [SGStyleGeneration new];
    g->sheet = calloc(1, sizeof(sgcss_sheet));
    visit(folder, entry, g->sheet, [NSMutableSet set], problems, errors, files);
    registerFonts(folder, g->sheet, problems);
    NSMutableDictionary *vars = [NSMutableDictionary dictionary];
    for (int i = 0; i < g->sheet->nvariables; i++) vars[@(g->sheet->variables[i].prop)] = texts(&g->sheet->variables[i]);
    // what the owner chose for this theme, over the sheet's own (user.css has none)
    if ([entry isEqualToString:@"styles.css"]) {
        [SGThemeOptions(SGThemeInstalled()) enumerateKeysAndObjectsUsingBlock:^(NSString *name, id value, BOOL *stop) {
            if ([name hasPrefix:@"--"] && vars[name] && [value isKindOfClass:NSString.class]) vars[name] = [value componentsSeparatedByString:@" "];
        }];
    }
    g.variables = vars;
    g.rules = g->sheet->nrules;
    g->engine = sgm_new(g->sheet, &kViews);
    g->ruleOn = calloc(g->sheet->nrules ? g->sheet->nrules : 1, sizeof(BOOL));
    for (int r = 0; r < g->sheet->nrules; r++) {
        for (int i = 0; i < g->sheet->rules[r].nselectors; i++) {
            const sgcss_selector *sel = &g->sheet->rules[r].selectors[i];
            for (int c = 0; c < sel->ncompounds; c++) {
                for (int k = 0; k < sel->compounds[c].nstates; k++) {
                    const char *st = sel->compounds[c].states[k];
                    g->stateBits |= !strcmp(st, "playing") ? SGM_PLAYING : !strcmp(st, "selected") ? SGM_SELECTED : !strcmp(st, "pressed") ? SGM_PRESSED : !strcmp(st, "featured") ? SGM_FEATURED : 0;
                }
            }
        }
    }
    return g;
}

static void copyFolder(NSURL *from, NSURL *to, NSArray<NSString *> *files) {
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm removeItemAtURL:to error:nil];
    for (NSString *rel in files) {
        NSURL *dest = [to URLByAppendingPathComponent:rel];
        [fm createDirectoryAtURL:dest.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        [fm copyItemAtURL:[from URLByAppendingPathComponent:rel] toURL:dest error:nil];
    }
}

void SGStyleReload(void (^done)(BOOL swapped)) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_styled = [NSMapTable weakToStrongObjectsMapTable];
        // @media follows the settings: a change in Control Center or Settings re-reads the sheet
        for (NSString *name in @[UIAccessibilityReduceMotionStatusDidChangeNotification, UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                                 UIAccessibilityDarkerSystemColorsStatusDidChangeNotification, UIAccessibilityBoldTextStatusDidChangeNotification]) {
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                SGStyleReload(nil);
            }];
        }
    });
    dispatch_async(compileQueue(), ^{
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        NSURL *folder = SGStyleFolder();
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
        NSMutableArray<NSString *> *problems = [NSMutableArray array];
        NSUInteger errors = 0;
        SGStyleGeneration *next;
        BOOL exists = [fm fileExistsAtPath:[folder URLByAppendingPathComponent:@"styles.css"].path];
        if (exists) {
            NSMutableArray *files = [NSMutableArray array];
            next = compileFolder(folder, problems, &errors, files);
            next.fileExists = YES;
            if (!errors) copyFolder(folder, lastGoodFolder(), files);
        } else {
            next = [SGStyleGeneration new];   // no file: an empty sheet, which takes every rule away
            [fm removeItemAtURL:lastGoodFolder() error:nil];
        }
        // nothing on screen yet (a launch) and the sheet is broken: start from the last good one, problems still shown
        __block BOOL nothingLoaded = NO;
        // The wait for the main thread (busy for seconds at launch) is not the compile's, so it is left out of the time.
        CFAbsoluteTime waitStart = CFAbsoluteTimeGetCurrent();
        dispatch_sync(dispatch_get_main_queue(), ^{ nothingLoaded = sg_generation == nil; });
        start += CFAbsoluteTimeGetCurrent() - waitStart;
        SGStyleGeneration *fallback;
        if (errors && nothingLoaded && [fm fileExistsAtPath:[lastGoodFolder() URLByAppendingPathComponent:@"styles.css"].path]) {
            NSUInteger fallbackErrors = 0;
            fallback = compileFolder(lastGoodFolder(), [NSMutableArray array], &fallbackErrors, [NSMutableArray array]);
            fallback.fileExists = YES;
            if (fallbackErrors) fallback = nil;
        }
        double compileMs = (CFAbsoluteTimeGetCurrent() - start) * 1000;
        dispatch_async(dispatch_get_main_queue(), ^{
            SGStyleGeneration *chosen = errors ? fallback : next;
            sg_problems = [problems copy];
            sg_lastSwapped = chosen == next;
            for (NSString *problem in problems) SGLog(@"style: %@", problem);
            if (chosen) {
                if (chosen == fallback) SGLog(@"style: styles.css has errors; started from the last good sheet");
                chosen.number = ++sg_lastNumber;
                if (chosen->sheet) decideRules(chosen);
                sg_generation = chosen;
                sg_stateBits = chosen->stateBits;
                CFAbsoluteTime applyStart = CFAbsoluteTimeGetCurrent();
                NSUInteger views = restyleAll();
                long lookups = 0, tests = 0;
                if (chosen->engine) sgm_counters(chosen->engine, &lookups, &tests);
                SGLog(@"style: generation %lu, %@: %lu rules, compiled in %.2f ms, %lu views restyled in %.2f ms (%ld name lookups, %ld selector tests), %lu styled",
                      (unsigned long)chosen.number, chosen.fileExists ? @"styles.css" : @"no stylesheet", (unsigned long)chosen.rules,
                      compileMs, (unsigned long)views, (CFAbsoluteTimeGetCurrent() - applyStart) * 1000, lookups, tests,
                      (unsigned long)sg_styled.count);
            } else {
                SGLog(@"style: %lu errors, kept generation %lu", (unsigned long)errors, (unsigned long)sg_generation.number);
            }
            [NSNotificationCenter.defaultCenter postNotificationName:SGStyleDidReloadNotification object:nil];
            if (done) done(chosen == next);
        });
    });
}

NSString *SGStyleStatus(void) {
    NSUInteger errors = 0, warnings = 0;
    for (NSString *p in sg_problems) {
        if ([p containsString:@": error: "]) errors++;
        else warnings++;
    }
    if (errors) {
        return [NSString stringWithFormat:@"%lu problem%@, kept the last good sheet", (unsigned long)errors, errors == 1 ? @"" : @"s"];
    }
    if (!sg_generation.fileExists) return @"No stylesheet";
    NSString *rules = [NSString stringWithFormat:@"%lu rule%@", (unsigned long)sg_generation.rules, sg_generation.rules == 1 ? @"" : @"s"];
    return warnings ? [NSString stringWithFormat:@"%@, %lu warning%@", rules, (unsigned long)warnings, warnings == 1 ? @"" : @"s"] : rules;
}

NSArray<NSString *> *SGStyleProblems(void) {
    return sg_problems ?: @[];
}

#pragma mark - Components

// -sg-component: which of the mod's components draws an element (TabBar { -sg-component: spotify } keeps Spotify's own
// tab bar under Liquid Glass). Components install hooks in their %ctor, so the choice is read once, synchronously, at
// launch, from rules that name the element alone (no state, no @screen) and whose @supports/@media hold then; the last
// one wins. A sheet with errors gives way to the last good copy, as a reload would. A change needs a restart (plan §8).
// The sheet as of launch, compiled once for what is read before the first reload: components and the palette. A
// sheet with errors gives way to the last good copy; nil when neither compiles.
static _Atomic(BOOL) sg_readingAtLaunch;
// Declared here, defined higher (AGENTS.md): Redesigned/Kit/SGRMigrateCSS.m moves the old Appearance settings into
// user.css (phase 6), once, before anything reads the sheet at launch.
void SGStyleRunMigrations(void);   // a setting read inside the launch read must not start it again

static SGStyleGeneration *launchSheet(void) {
    static SGStyleGeneration *sheet;
    static dispatch_once_t once;
    if (sg_readingAtLaunch) return nil;
    SGStyleRunMigrations();
    dispatch_once(&once, ^{
        sg_readingAtLaunch = YES;
        // compiled on main at launch, so only when a sheet sets something read then (a plain text check first)
        BOOL needed = NO;
        for (NSURL *folder in @[SGStyleFolder(), lastGoodFolder()]) {
            for (NSURL *file in [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil]) {
                if (![file.pathExtension isEqualToString:@"css"]) continue;
                NSString *text = [NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:nil];
                for (NSString *word in @[@"-sg-component", @"@palette", @"background", @"-sg-dim", @"-sg-parallax", @"@font-face", @"-sg-lyrics", @"-sg-artwork", @"-sg-player-background", @"grid-template-columns", @"-sg-shelf", @"gap"]) {
                    if ([text containsString:word]) needed = YES;
                }
            }
        }
        if (!needed) {
            sg_readingAtLaunch = NO;
            return;
        }
        CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
        NSUInteger errors = 0;
        SGStyleGeneration *g = compileFolder(SGStyleFolder(), [NSMutableArray array], &errors, [NSMutableArray array]);
        if (errors) {
            errors = 0;
            g = compileFolder(lastGoodFolder(), [NSMutableArray array], &errors, [NSMutableArray array]);
        }
        sheet = errors ? nil : g;
        sg_readingAtLaunch = NO;
        SGLog(@"style: launch-time read of the sheet in %.1f ms", (CFAbsoluteTimeGetCurrent() - started) * 1000);
    });
    return sheet;
}

// @palette { role: colour; ... } as of launch: role -> 0xRRGGBB (NSNumber). The redesign's colour swap reads it in
// place of the stored theme (Redesigned/Kit/SGRTheme.m, SGRAccent.x): a palette is a restart-only change (plan §7).
NSDictionary<NSString *, NSNumber *> *SGStylePalette(void) {
    static NSDictionary *palette;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        SGStyleGeneration *g = launchSheet();
        for (int i = 0; g && g->sheet && i < g->sheet->npalette; i++) {
            NSArray *t = resolve(texts(&g->sheet->palette[i]), g.variables, 0);
            UIColor *color = t ? colorOf(t) : nil;
            CGFloat r, gr, b, a;
            if (![color getRed:&r green:&gr blue:&b alpha:&a]) continue;
            found[@(g->sheet->palette[i].prop)] = @(((uint32_t)lround(r * 255) << 16) | ((uint32_t)lround(gr * 255) << 8) | (uint32_t)lround(b * 255));
        }
        palette = found;
        if (found.count) SGLog(@"style: palette %@", found);
    });
    return palette;
}

NSString *SGStyleComponent(NSString *element) {
    static NSDictionary<NSString *, NSString *> *chosen;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        NSUInteger errors = 0;
        SGStyleGeneration *g = launchSheet();
        if (!g) errors = 1;
        for (int r = 0; !errors && g->sheet && r < g->sheet->nrules; r++) {
            const sgcss_rule *rule = &g->sheet->rules[r];
            if (rule->nscreens) continue;
            BOOL on = YES;
            for (int c = 0; on && c < rule->nconditions; c++) on = conditionHolds(rule->conditions[c]);
            if (!on) continue;
            for (int d = 0; d < rule->ndecls; d++) {
                if (strcmp(rule->decls[d].prop, "-sg-component") || rule->decls[d].nvalue != 1) continue;
                for (int i = 0; i < rule->nselectors; i++) {
                    const sgcss_selector *sel = &rule->selectors[i];
                    if (sel->ncompounds != 1 || !sel->compounds[0].name || sel->compounds[0].nstates || sel->compounds[0].nattrs) continue;
                    found[@(sel->compounds[0].name)] = @(rule->decls[d].value[0].text);
                }
            }
        }
        chosen = found;
        if (found.count) SGLog(@"style: components %@", found);
    });
    return chosen[element];
}

// A launch-time property of a registry element, for what the look reads once (Home's background, its blur...):
// the tokens of the last rule that names the element alone (no state, no @screen, conditions holding at launch), with
// variables resolved; nil when no rule sets it. The look falls back to its own setting.
NSArray<NSString *> *SGStyleLaunchValue(NSString *element, NSString *prop) {
    SGStyleGeneration *g = launchSheet();
    if (!g || !g->sheet) return nil;
    NSArray *found = nil;
    for (int r = 0; r < g->sheet->nrules; r++) {
        const sgcss_rule *rule = &g->sheet->rules[r];
        // @screen is allowed here: a launch-time element is on one screen anyway (LyricsLine inside @screen player)
        BOOL on = YES;
        for (int c = 0; on && c < rule->nconditions; c++) on = conditionHolds(rule->conditions[c]);
        if (!on) continue;
        BOOL names = NO;
        for (int i = 0; i < rule->nselectors && !names; i++) {
            const sgcss_selector *sel = &rule->selectors[i];
            names = sel->ncompounds == 1 && sel->compounds[0].name && !strcmp(sel->compounds[0].name, element.UTF8String)
                    && !sel->compounds[0].nstates && !sel->compounds[0].nattrs;
        }
        if (!names) continue;
        for (int d = 0; d < rule->ndecls; d++) {
            if (!strcmp(rule->decls[d].prop, prop.UTF8String)) found = resolve(texts(&rule->decls[d]), g.variables, 0) ?: found;
        }
    }
    return found;
}

UIColor *SGStyleLaunchColor(NSString *element, NSString *prop) {
    NSArray *value = SGStyleLaunchValue(element, prop);
    return value ? colorOf(value) : nil;
}

// The theme folder's file for a url("assets/x.png") value, kept inside the folder; nil otherwise.
NSURL *SGStyleAsset(NSArray<NSString *> *value) {
    if (value.count != 4 || ![value[0] isEqualToString:@"url"] || ![value[1] isEqualToString:@"("]) return nil;
    NSString *path = value[2];
    if (path.length >= 2 && ([path hasPrefix:@"\""] || [path hasPrefix:@"'"])) path = [path substringWithRange:NSMakeRange(1, path.length - 2)];
    if (!path.length || [path hasPrefix:@"/"] || [path containsString:@".."] || [path containsString:@"://"]) return nil;
    NSURL *file = [SGStyleFolder() URLByAppendingPathComponent:path];
    return [NSFileManager.defaultManager fileExistsAtPath:file.path] ? file : nil;
}

// Whether the registry names `view` (any element), for the flex pass marking an element's parts (SGFlex.m).
BOOL SGStyleIsNamed(UIView *view) {
    SGStyleGeneration *g = sg_generation;
    if (!g.rules || !g->engine) return NO;
    sgm_names names = sgm_names_of(g->engine, (__bridge void *)view);
    return names.w[0] || names.w[1];
}

#pragma mark - user.css

// The user's own settings as CSS (docs/style-engine-plan.md, phase 6): Documents/spoti.pw/user.css, outside the theme's
// folder so a new theme never takes them. It ranks below the theme's sheet and below a setting the user changes later
// (the look's providers ask: theme, then the stored key, then user.css). Read once at launch.
NSURL *SGStyleUserCSS(void) {
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    return [documents URLByAppendingPathComponent:@"spoti.pw/user.css"];
}

static SGStyleGeneration *userSheet(void) {
    static SGStyleGeneration *sheet;
    static dispatch_once_t once;
    if (sg_readingAtLaunch) return nil;
    SGStyleRunMigrations();
    dispatch_once(&once, ^{
        NSURL *file = SGStyleUserCSS();
        if (![NSFileManager.defaultManager fileExistsAtPath:file.path]) return;
        sg_readingAtLaunch = YES;
        NSUInteger errors = 0;
        NSMutableArray *problems = [NSMutableArray array];
        SGStyleGeneration *g = compileEntry(file.URLByDeletingLastPathComponent, @"user.css", problems, &errors, [NSMutableArray array]);
        sg_readingAtLaunch = NO;
        for (NSString *problem in problems) SGLog(@"style: user.css: %@", problem);
        sheet = errors ? nil : g;
    });
    return sheet;
}

static NSArray<NSString *> *valueIn(SGStyleGeneration *g, NSString *element, NSString *prop) {
    if (!g || !g->sheet) return nil;
    NSArray *found = nil;
    for (int r = 0; r < g->sheet->nrules; r++) {
        const sgcss_rule *rule = &g->sheet->rules[r];
        BOOL on = YES;
        for (int c = 0; on && c < rule->nconditions; c++) on = conditionHolds(rule->conditions[c]);
        if (!on) continue;
        BOOL names = NO;
        for (int i = 0; i < rule->nselectors && !names; i++) {
            const sgcss_selector *sel = &rule->selectors[i];
            names = sel->ncompounds == 1 && sel->compounds[0].name && !strcmp(sel->compounds[0].name, element.UTF8String)
                    && !sel->compounds[0].nstates && !sel->compounds[0].nattrs;
        }
        if (!names) continue;
        for (int d = 0; d < rule->ndecls; d++) {
            if (!strcmp(rule->decls[d].prop, prop.UTF8String)) found = resolve(texts(&rule->decls[d]), g.variables, 0) ?: found;
        }
    }
    return found;
}

NSArray<NSString *> *SGStyleUserValue(NSString *element, NSString *prop) {
    return valueIn(userSheet(), element, prop);
}

// A :root variable of the theme's sheet, else of user.css ("--radius-card" -> @[@"24pt"]); nil when neither sets it.
NSArray<NSString *> *SGStyleVariable(NSString *name, BOOL user) {
    SGStyleGeneration *g = user ? userSheet() : launchSheet();
    NSArray *raw = g.variables[name];
    return raw ? resolve(raw, g.variables, 0) : nil;
}

NSDictionary<NSString *, NSNumber *> *SGStyleUserPalette(void) {
    static NSDictionary *palette;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *found = [NSMutableDictionary dictionary];
        SGStyleGeneration *g = userSheet();
        for (int i = 0; g && g->sheet && i < g->sheet->npalette; i++) {
            NSArray *t = resolve(texts(&g->sheet->palette[i]), g.variables, 0);
            UIColor *color = t ? colorOf(t) : nil;
            CGFloat r, gr, b, a;
            if (![color getRed:&r green:&gr blue:&b alpha:&a]) continue;
            found[@(g->sheet->palette[i].prop)] = @(((uint32_t)lround(r * 255) << 16) | ((uint32_t)lround(gr * 255) << 8) | (uint32_t)lround(b * 255));
        }
        palette = found;
    });
    return palette;
}

// The theme's look, from its theme.json ("look": "light" or "dark"), as of launch; nil without one (phase 9).
NSString *SGStyleLook(void) {
    static NSString *look;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSData *data = [NSData dataWithContentsOfURL:[SGStyleFolder() URLByAppendingPathComponent:@"theme.json"]];
        NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        look = [json isKindOfClass:NSDictionary.class] && [json[@"look"] isKindOfClass:NSString.class] ? json[@"look"] : nil;
        if (look) SGLog(@"style: look %@", look);
    });
    return look;
}


// A layout marks the cell it made the big one (Redesigned/Home/HomeLayout.x, a featured grid), so `:featured` rules
// match inside it. Restyles it when the mark changes (cells are reused).
void SGStyleSetFeatured(UIView *cell, BOOL featured) {
    BOOL was = objc_getAssociatedObject(cell, @selector(SGStyleSetFeatured)) != nil;
    if (was == featured) return;
    objc_setAssociatedObject(cell, @selector(SGStyleSetFeatured), featured ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (sg_stateBits & SGM_FEATURED) SGStyleStateChanged(cell, SGM_FEATURED);
}

// A page title the redesign draws itself (Home, Search, Library: Redesigned/Kit/SGRTokens.h, SGRPageTitleFont) in the
// theme's PageTitle { font-family; font-size; text-transform }, read from the sheet at launch. The redesign sets the
// font on every layout pass, so the engine's own pass on the same label (id SGR.PageTitle) lands on the same font.
UIFont *SGStyleLaunchFont(NSString *element, UIFont *fallback) {
    NSArray *family = SGStyleLaunchValue(element, @"font-family"), *size = SGStyleLaunchValue(element, @"font-size");
    if (!family.count && !size.count) return fallback;
    NSMutableDictionary *style = [NSMutableDictionary dictionary];
    if (family.count) {
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *f in family) if (![f isEqualToString:@","]) [names addObject:unquoted(f)];
        style[@"font-family"] = names;
    }
    if (size.count == 1 && [size[0] doubleValue] > 0) style[@"font-size"] = @([size[0] doubleValue]);
    return styledFont(fallback, style);
}

NSString *SGStyleLaunchTransform(NSString *element, NSString *text) {
    NSArray *v = SGStyleLaunchValue(element, @"text-transform");
    NSString *before = beforeIn(SGStyleLaunchValue(element, @"-sg-text-before"));
    if (!text) return text;
    if (v.count == 1 && [v[0] isEqualToString:@"uppercase"]) text = text.localizedUppercaseString;
    if (v.count == 1 && [v[0] isEqualToString:@"lowercase"]) text = text.localizedLowercaseString;
    return before.length && text.length && ![text hasPrefix:before] ? [before stringByAppendingString:text] : text;
}
