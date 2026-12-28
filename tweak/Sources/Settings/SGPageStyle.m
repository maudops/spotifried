#import "Core/Style/SGStyle.h"
#import "SGPageStyle.h"
#import "Core/SGCore.h"

// sRGB, the space a theme's #RRGGBB means: Generic RGB drew them shifted (Nocturne's #070814 base came out #050719,
// phone tree 2026-11-28).
static CGColorRef SGCreateSRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    const CGFloat c[4] = {r, g, b, a};
    return CGColorCreate(space, c);
}


static UIFont *sg_titleFont, *sg_subtitleFont;

// The redesign's theme (Redesigned/Kit/SGRTheme.h), read by its key since Settings sits below the looks: a role's
// colour as picked, or -1 while it is the default. Read once, as the theme applies after a restart.
static NSString *const kThemeColorsKey = @"spotifyglass.redesign.theme.colors";
static NSInteger themeRole(NSString *role, uint32_t fallback) {
    static NSDictionary *colors;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        id stored = SGRedesignedUI() ? [NSUserDefaults.standardUserDefaults objectForKey:kThemeColorsKey] : nil;
        colors = [stored isKindOfClass:NSDictionary.class] ? stored : @{};
    });
    id hex = colors[role];
    if (![hex isKindOfClass:NSString.class] || [hex length] != 7 || ![hex hasPrefix:@"#"]) return -1;
    unsigned int rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:[hex substringFromIndex:1]];
    if (![scanner scanHexInt:&rgb] || !scanner.isAtEnd || rgb == fallback) return -1;
    return rgb;
}

// From a CGColor, past the redesign's swap of Spotify's palette (SGRAccent.x).
static UIColor *themeColor(NSInteger rgb) {
    CGColorRef cg = SGCreateSRGB(((rgb >> 16) & 0xFF) / 255.0, ((rgb >> 8) & 0xFF) / 255.0, (rgb & 0xFF) / 255.0, 1);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return color;
}

UIColor *SGGrey(void) {
    NSInteger rgb = themeRole(@"textSecondary", 0xB3B3B3);
    return rgb >= 0 ? themeColor(rgb) : [UIColor colorWithWhite:0xB3 / 255.0 alpha:1];
}
UIFont *SGTitleFont(void) { return sg_titleFont ?: [UIFont systemFontOfSize:13 weight:UIFontWeightBold]; }
UIFont *SGSubtitleFont(void) { return sg_subtitleFont ?: [UIFont systemFontOfSize:11]; }

UIFont *SGRowFont(void) { return [SGTitleFont() fontWithSize:16]; }
UIFont *SGRowNoteFont(void) { return [SGSubtitleFont() fontWithSize:13]; }

UIImageView *SGSymbolView(NSString *name, CGFloat size, UIImageSymbolWeight weight, CGFloat box) {
    UIImage *image = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
    UIImageView *view = [[UIImageView alloc] initWithImage:image];
    view.tintColor = UIColor.whiteColor;
    view.contentMode = UIViewContentModeCenter;
    view.frame = CGRectMake(0, 0, box, box);
    return view;
}

// A grey note in a wrapper view, for the table header and footer.
UIView *SGNote(NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGSubtitleFont();
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    UIView *wrapper = [UIView new];
    [wrapper addSubview:label];
    return wrapper;
}

void SGFitNote(UITableView *table, UIView *wrapper, CGFloat top, CGFloat bottom) {
    UILabel *label = wrapper.subviews.firstObject;
    CGFloat inset = table.layoutMargins.left;
    CGFloat width = table.bounds.size.width - 2 * inset;
    CGFloat height = ceil([label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height);
    label.frame = CGRectMake(inset, top, width, height);
    CGSize size = CGSizeMake(table.bounds.size.width, top + height + bottom);
    if (CGSizeEqualToSize(wrapper.bounds.size, size)) return;
    wrapper.frame = (CGRect){wrapper.frame.origin, size};
    if (wrapper == table.tableHeaderView) table.tableHeaderView = wrapper;
    else table.tableFooterView = wrapper;
}

CGFloat (*SGOwnBarHeight)(void);

static CGFloat barsHeight(UIView *view) {
    CGFloat own = SGOwnBarHeight ? SGOwnBarHeight() : 0;
    if (own > 0) return own + 10;
    UIWindow *window = view.window;
    __block CGFloat top = window.bounds.size.height;
    SGForEachView(window, ^(UIView *v) {
        NSString *name = NSStringFromClass(v.class);
        BOOL bar = [name containsString:@"NowPlaying_BarPageImpl"] || [name isEqualToString:@"_TtC23NavigationUI_TabBarImpl10TabBarView"];
        if (!bar || v.hidden || v.alpha == 0 || v.bounds.size.height == 0) return;
        top = MIN(top, SGFrameIn(v, window).origin.y);
    });
    return window.bounds.size.height - top;
}

void SGInsetForBars(UITableView *table) {
    CGFloat bottom = MAX(0, barsHeight(table) - table.safeAreaInsets.bottom);
    if (table.contentInset.bottom == bottom) return;
    UIEdgeInsets inset = table.contentInset;
    inset.bottom = bottom;
    table.contentInset = inset;
    table.verticalScrollIndicatorInsets = inset;
}

static NSString *const kAmoledKey = @"spotifyglass.amoled";
static NSString *const kAccentKey = @"spotifyglass.accent";
static NSString *const kRedesignAccentKey = @"spotifyglass.redesign.accent";

static UIColor *lookAccent(void) {
    NSInteger rgb = SGInt(SGRedesignedUI() ? kRedesignAccentKey : kAccentKey, -1);
    if (rgb < 0 || rgb > 0xFFFFFF) return nil;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0 green:((rgb >> 8) & 0xFF) / 255.0 blue:(rgb & 0xFF) / 255.0 alpha:1];
}

static BOOL lookBlack(void) {
    return SGRedesignedUI() || SGFlag(kAmoledKey, NO);
}

UIColor *SGGreen(void) { return lookAccent() ?: [UIColor colorWithRed:0x1E / 255.0 green:0xD7 / 255.0 blue:0x60 / 255.0 alpha:1]; }
UIColor *SGAccentMark(void) { return SGGreen(); }
UIColor *SGOnAccent(void) {
    CGFloat r, g, b, a;
    if (![SGGreen() getRed:&r green:&g blue:&b alpha:&a]) return UIColor.whiteColor;
    CGFloat luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return luma > 0.6 ? UIColor.blackColor : UIColor.whiteColor;
}
// A switch in the accent. A light accent (white, say) would hide the white knob on its track, so the knob goes dark.
void SGStyleSwitch(UISwitch *toggle) {
    toggle.onTintColor = SGGreen();
    toggle.thumbTintColor = [SGOnAccent() isEqual:UIColor.blackColor] ? [UIColor colorWithWhite:0.11 alpha:1] : nil;
}
UIColor *SGRed(void) {
    NSInteger rgb = themeRole(@"destructive", 0xE91429);
    return rgb >= 0 ? themeColor(rgb) : [UIColor colorWithRed:0xF1 / 255.0 green:0x5E / 255.0 blue:0x6B / 255.0 alpha:1];
}
// The mod's pages in the dark ambient look of the redesign (its Kit's SGRAmbientBase and glass, copied here since
// Settings sits below both looks): a near-black page, black with AMOLED, and rows of flat translucent glass on it.
// The rows are a touch lighter than Home's glass (white 5%), which has a blurred cover behind it to show through.
// A light theme (Pod) turns every white colour into its ink (Kit/SGRAccent.x): the pages go light with it, or their white
// words were black on black (owner's screenshot of Mod Settings under Pod, 2026-12-12).
BOOL SGPagesLight(void) {
    return [SGStyleLook() isEqualToString:@"light"];
}
UIColor *SGPageBackground(void) {
    NSNumber *base = SGPagesLight() ? SGStylePalette()[@"base"] : nil;
    if (base) {
        uint32_t v = base.unsignedIntValue;   // from a CGColor: a near-white UIColor is the swap's ink
        CGFloat parts[4] = {((v >> 16) & 0xFF) / 255.0, ((v >> 8) & 0xFF) / 255.0, (v & 0xFF) / 255.0, 1};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGColorRef cg = CGColorCreate(space, parts);
        UIColor *page = [UIColor colorWithCGColor:cg];
        CGColorRelease(cg);
        CGColorSpaceRelease(space);
        return page;
    }
    NSInteger rgb = themeRole(@"background", 0x000000);
    if (rgb >= 0) return themeColor(rgb);
    return lookBlack() ? UIColor.blackColor : [UIColor colorWithRed:5 / 255.0 green:7 / 255.0 blue:6 / 255.0 alpha:1];
}
// A theme's raised surface (its @palette, read at launch: Terminal's paper, Amp '97's steel), else glass's white film.
UIColor *SGCardBackground(void) {
    NSNumber *raised = SGStylePalette()[@"surface-raised"];
    if (!raised) return [UIColor colorWithWhite:1 alpha:0.08];
    uint32_t v = raised.unsignedIntValue;
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0 green:((v >> 8) & 0xFF) / 255.0 blue:(v & 0xFF) / 255.0 alpha:1];
}
UIColor *SGHairlineColor(void) { return [UIColor colorWithWhite:1 alpha:0.07]; }

UIImage *SGTileImage(NSString *symbol) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium];
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:config] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGRect box = CGRectMake(0, 0, 28, 28);
    UIImage *tile = [[[UIGraphicsImageRenderer alloc] initWithSize:box.size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        // A glass tile: a faint fill and a faint edge, the Kit's SGRIconTile drawn as an image for the cell.
        UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(box, 0.5, 0.5) cornerRadius:7.5];
        [[UIColor colorWithWhite:1 alpha:0.10] setFill];
        [shape fill];
        [[UIColor colorWithWhite:1 alpha:0.12] setStroke];
        shape.lineWidth = 1;
        [shape stroke];
        CGSize size = glyph.size;
        [glyph drawInRect:CGRectMake((box.size.width - size.width) / 2, (box.size.height - size.height) / 2, size.width, size.height)];
    }];
    return [tile imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

UIImage *SGColourTile(NSString *symbol, UIColor *color) {
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium]]
                      imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGRect box = CGRectMake(0, 0, 30, 30);
    return [[[[UIGraphicsImageRenderer alloc] initWithSize:box.size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:box cornerRadius:8] fill];
        [glyph drawInRect:CGRectMake((30 - glyph.size.width) / 2, (30 - glyph.size.height) / 2, glyph.size.width, glyph.size.height)];
    }] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

const CGFloat SGSectionHeaderHeight = 48;
const CGFloat SGSectionGap = 20;

void SGFillCell(UITableViewCell *cell, NSString *title, NSString *subtitle, UIColor *color, NSString *symbolName) {
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.text = title;
    content.secondaryText = subtitle;
    content.textProperties.font = SGRowFont();
    content.textProperties.color = color ?: UIColor.whiteColor;
    content.secondaryTextProperties.font = SGRowNoteFont();
    content.secondaryTextProperties.color = SGGrey();
    content.textToSecondaryTextVerticalPadding = 1;
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, 16, 10, 16);
    if (symbolName) {
        content.image = [UIImage systemImageNamed:symbolName withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightRegular]];
        content.imageProperties.tintColor = color ?: UIColor.whiteColor;
        content.imageToTextPadding = 14;
    }
    cell.contentConfiguration = content;
    cell.backgroundColor = SGCardBackground();
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    // A tapped row lightens its glass a touch instead of taking the system's flat grey (owner's report, 2026-11-26).
    if (!cell.selectedBackgroundView.tag) {
        UIView *pressed = [UIView new];
        pressed.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
        pressed.tag = 1;
        cell.selectedBackgroundView = pressed;
    }
}

UIView *SGSectionHeader(UITableView *table, NSString *title) {
    UILabel *label = [UILabel new];
    label.text = title;
    label.font = [SGTitleFont() fontWithSize:19];
    label.textColor = UIColor.whiteColor;
    label.frame = CGRectMake(4, 16, table.bounds.size.width - 8, 24);
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSectionHeaderHeight)];
    [header addSubview:label];
    return header;
}

static const CGFloat kFooterTop = 8, kFooterBottom = 4;

static CGFloat footerTextHeight(UITableView *table, NSString *text) {
    // An inset grouped table narrows its footers by its side margins, and the label wraps at that width.
    CGFloat inset = table.style == UITableViewStyleInsetGrouped ? table.layoutMargins.left + table.layoutMargins.right : 0;
    CGFloat width = MAX(table.bounds.size.width - inset - 32, 100);
    return ceil([text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                   options:NSStringDrawingUsesLineFragmentOrigin
                                attributes:@{NSFontAttributeName: SGSubtitleFont()}
                                   context:nil].size.height);
}

UIView *SGSectionFooter(UITableView *table, NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = SGSubtitleFont();
    label.textColor = SGGrey();
    label.numberOfLines = 0;
    label.frame = CGRectMake(16, kFooterTop, table.bounds.size.width - 32, footerTextHeight(table, text));
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, table.bounds.size.width, SGSectionFooterHeight(table, text))];
    [footer addSubview:label];
    return footer;
}

CGFloat SGSectionFooterHeight(UITableView *table, NSString *text) {
    return kFooterTop + footerTextHeight(table, text) + kFooterBottom;
}

UITableViewCell *SGDequeueCell(UITableView *table, NSString *identifier) {
    return [table dequeueReusableCellWithIdentifier:identifier]
        ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
}

static CGFloat brightness(UIColor *color) {
    CGFloat white = 0;
    [color getWhite:&white alpha:NULL];
    return white;
}

// Spotify's list labels carry its typeface: 13pt titles and 11pt grey subtitles.
void SGAdoptFonts(UIView *list, UIView *row) {
    if (sg_titleFont && sg_subtitleFont) return;
    SGForEachView(list, ^(UIView *v) {
        if (![v isKindOfClass:UILabel.class] || SGIsInside(v, row)) return;
        UILabel *label = (UILabel *)v;
        if (label.text.length < 2) return;
        CGFloat size = label.font.pointSize, white = brightness(label.textColor);
        if (size == 13 && !sg_titleFont) sg_titleFont = label.font;
        if (size == 11 && !sg_subtitleFont && white > 0.3 && white < 0.95) sg_subtitleFont = label.font;
    });
}

UIViewController *SGTopController(void) {
    UIViewController *top = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden) continue;
            if (!top || window.isKeyWindow) top = window.rootViewController;
        }
    }
    while (top.presentedViewController) top = top.presentedViewController;
    return top;
}

NSString *const SGRepoURL = @"https://github.com/samj-exe/taurus";

void SGOpenURL(NSString *url) {
    NSURL *target = url ? [NSURL URLWithString:url] : nil;
    if (!target) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [UIApplication.sharedApplication openURL:target options:@{} completionHandler:nil];
    });
}

void SGPresentDark(UIViewController *vc) {
    if (vc) vc.overrideUserInterfaceStyle = SGPagesLight() ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
}
