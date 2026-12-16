#import "Core/SGCore.h"
#import "SGRTheme.h"
#import "Core/Style/SGStyle.h"
#import "SGRAccent.h"
#import "Shared/Fonts/Fonts.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Lyrics/LyricsLook.h"
#import "Redesigned/Player/Player.h"
#import "SGRLayout.h"
#import "SGRTokens.h"
#import "SGRWallpaper.h"
#import "Redesigned/Lyrics/LyricsText.h"

// sRGB, the space a theme's #RRGGBB means: Generic RGB drew them shifted (Nocturne's #070814 base came out #050719,
// phone tree 2026-11-28).
static CGColorRef SGCreateSRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    const CGFloat c[4] = {r, g, b, a};
    return CGColorCreate(space, c);
}


static NSString *const kRoleKeys[SGRThemeRoleCount] = {@"background", @"surface", @"surfaceRaised", @"textSecondary", @"destructive"};
static NSString *const kRoleTitles[SGRThemeRoleCount] = {@"Background", @"Surface", @"Raised surface", @"Secondary text", @"Destructive"};
// The redesign's own: black where Spotify has #121212 (SGRAmoled.x), Spotify's own elsewhere.
static const uint32_t kDefaults[SGRThemeRoleCount] = {0x000000, 0x1F1F1F, 0x292929, 0xB3B3B3, 0xE91429};
// What each role replaces in Spotify's palette. The background is also every near-black (SGRAmoled.x).
static const uint32_t kSources[SGRThemeRoleCount] = {0x121212, 0x1F1F1F, 0x292929, 0xB3B3B3, 0xE91429};

// The names a stylesheet's @palette gives the roles (harness/style-engine/sss/css.py, PALETTE_ROLES).
static NSString *const kPaletteRoles[SGRThemeRoleCount] = {@"base", @"surface", @"surface-raised", @"text-secondary", @"destructive"};
static uint32_t sg_launch[SGRThemeRoleCount];   // the theme as of launch, what the swap uses
static BOOL sg_swaps;
static void loadLaunch(void);

NSString *SGRThemeRoleKey(SGRThemeRole role) { return kRoleKeys[role]; }
NSString *SGRThemeRoleTitle(SGRThemeRole role) { return kRoleTitles[role]; }
uint32_t SGRThemeRoleDefault(SGRThemeRole role) { return kDefaults[role]; }

static void unpack(uint32_t rgb, CGFloat *r, CGFloat *g, CGFloat *b) {
    *r = ((rgb >> 16) & 0xFF) / 255.0;
    *g = ((rgb >> 8) & 0xFF) / 255.0;
    *b = (rgb & 0xFF) / 255.0;
}

static NSString *hexOf(uint32_t rgb) {
    return [NSString stringWithFormat:@"#%06X", rgb & 0xFFFFFF];
}

// "#RRGGBB" or "RRGGBB"; -1 when it is neither.
static NSInteger parseHex(id value) {
    if (![value isKindOfClass:NSString.class]) return -1;
    NSString *hex = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if ([hex hasPrefix:@"#"]) hex = [hex substringFromIndex:1];
    if (hex.length != 6) return -1;
    unsigned int rgb = 0;
    NSScanner *scanner = [NSScanner scannerWithString:hex];
    if (![scanner scanHexInt:&rgb] || !scanner.isAtEnd) return -1;
    return rgb;
}

static NSDictionary *storedColors(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:SGRKeyThemeColors];
    return [stored isKindOfClass:NSDictionary.class] ? stored : @{};
}

uint32_t SGRThemeRGB(SGRThemeRole role) {
    NSInteger rgb = parseHex(storedColors()[kRoleKeys[role]]);
    return rgb >= 0 ? (uint32_t)rgb : kDefaults[role];
}

void SGRThemeSetRGB(SGRThemeRole role, uint32_t rgb) {
    NSMutableDictionary *colors = [storedColors() mutableCopy];
    colors[kRoleKeys[role]] = hexOf(rgb);
    [NSUserDefaults.standardUserDefaults setObject:colors forKey:SGRKeyThemeColors];
    [NSUserDefaults.standardUserDefaults setObject:@"Custom" forKey:SGRKeyThemeName];
}

// From a CGColor, past the swap (SGRAccent.x): a role set to another role's source colour must stay what was picked.
UIColor *SGRThemeUIColor(SGRThemeRole role) {
    CGFloat r, g, b;
    unpack(SGRThemeRGB(role), &r, &g, &b);
    CGColorRef cg = SGCreateSRGB(r, g, b, 1);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return color;
}

#pragma mark - the swap

// Read once, the first time anything asks (a %ctor of SGRAccent.x, at launch): the order the files' constructors
// run in is not defined, so none can count on another's having filled this in.
static void loadLaunch(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSInteger role = 0; role < SGRThemeRoleCount; role++) {
            sg_launch[role] = SGRedesignedUI() ? SGRThemeRGB(role) : kSources[role];
            // a stylesheet's @palette wins over the stored theme (Core/Style/SGStyle.h, docs/style-engine-plan.md §4)
            NSNumber *sheet = SGRedesignedUI() ? SGStylePalette()[kPaletteRoles[role]] : nil;
            // user.css's @palette (phase 6) where the stored theme has no colour for the role
            NSNumber *user = SGRedesignedUI() && ![storedColors()[kRoleKeys[role]] length] ? SGStyleUserPalette()[kPaletteRoles[role]] : nil;
            if (user) sg_launch[role] = user.unsignedIntValue;
            if (sheet) sg_launch[role] = sheet.unsignedIntValue;
            if (role != SGRThemeBackground && sg_launch[role] != kSources[role]) sg_swaps = YES;
        }
        // A coloured background is the page's base surface: cleared under covers and your photo as black is.
        if (SGRedesignedUI() && sg_launch[SGRThemeBackground] != kDefaults[SGRThemeBackground]) {
            CGFloat r, g, b;
            unpack(sg_launch[SGRThemeBackground], &r, &g, &b);
            SGSetThemeBaseSurface(r, g, b);
        }
    });
}

// The background is SGRAmoled.x's: a range of near-blacks, not one value, in grey and RGB colour spaces alike.
BOOL SGRThemeSwapRGB(CGFloat *r, CGFloat *g, CGFloat *b) {
    loadLaunch();
    if (!sg_swaps) return NO;
    for (NSInteger role = SGRThemeBackground + 1; role < SGRThemeRoleCount; role++) {
        if (sg_launch[role] == kSources[role]) continue;
        CGFloat sr, sg, sb;
        unpack(kSources[role], &sr, &sg, &sb);
        if (fabs(*r - sr) > 0.004 || fabs(*g - sg) > 0.004 || fabs(*b - sb) > 0.004) continue;
        unpack(sg_launch[role], r, g, b);
        return YES;
    }
    return NO;
}

BOOL SGRThemeSwapsAnything(void) {
    loadLaunch();
    return sg_swaps;
}

CGColorRef SGRThemeCopyBackgroundCG(CGFloat alpha) {
    loadLaunch();
    CGFloat r, g, b;
    unpack(sg_launch[SGRThemeBackground], &r, &g, &b);
    if (r == g && g == b) return SGCreateSRGB(r, r, r, alpha);
    return SGCreateSRGB(r, g, b, alpha);
}

UIColor *SGRThemeLaunchColor(SGRThemeRole role) {
    loadLaunch();
    if (!SGRedesignedUI() || sg_launch[role] == kDefaults[role]) return nil;
    CGFloat r, g, b;
    unpack(sg_launch[role], &r, &g, &b);
    CGColorRef cg = SGCreateSRGB(r, g, b, 1);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return color;
}

#pragma mark - files

NSArray<NSString *> *SGRThemeCarriedKeys(void) {
    return @[SGKeyAppFont, SGKeyAppFontFamily, SGRKeyLyricsFont, SGRKeyAccentFollowsSong,
             SGRKeyHomeBackground, SGRKeyHomeBackgroundBlur, SGRKeyHomeGradientMode, SGRKeyHomeGradientColor,
             SGRKeyPlayerBackground,
             SGRKeyShapeRadius, SGRKeyGlassBlur, SGRKeyGlassOpacity, SGRKeyGlassTint, SGRKeyGlassHairline,
             SGRKeyWallpaperBlur, SGRKeyWallpaperDim, SGRKeyWallpaperParallax, SGRKeyWallpaperScope];
}

// The lyrics' look: their font, look, animation, the order of their sizes, and every lyrics layout key (prefix).
static BOOL isLyricsKey(NSString *key) {
    return [@[SGRKeyLyricsFont, SGRKeyLyricsLook, SGRKeyLyricsAnimation, SGRKeyLyricsTextOrder] containsObject:key]
        || [key hasPrefix:SGRThemeLyricsLayoutPrefix];
}

static NSDictionary *lyricsStyle(void) {
    NSMutableDictionary *style = [NSMutableDictionary dictionary];
    [NSUserDefaults.standardUserDefaults.dictionaryRepresentation enumerateKeysAndObjectsUsingBlock:^(NSString *key, id value, BOOL *stop) {
        if (isLyricsKey(key) && [NSJSONSerialization isValidJSONObject:@[value]]) style[key] = value;
    }];
    return style;
}

NSString *SGRThemeName(void) {
    NSString *name = [NSUserDefaults.standardUserDefaults stringForKey:SGRKeyThemeName];
    return name.length ? name : @"Spotifried";
}

NSDictionary *SGRThemeCurrent(void) {
    NSMutableDictionary *colors = [NSMutableDictionary dictionary];
    for (NSInteger role = 0; role < SGRThemeRoleCount; role++) colors[kRoleKeys[role]] = hexOf(SGRThemeRGB(role));
    NSInteger accent = SGInt(SGRKeyAccent, 0x37F200);
    colors[@"accent"] = accent >= 0 && accent <= 0xFFFFFF ? hexOf((uint32_t)accent) : @"spotify";
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    for (NSString *key in SGRThemeCarriedKeys()) {
        id value = [store objectForKey:key];
        if (value && [NSJSONSerialization isValidJSONObject:@[value]]) settings[key] = value;
    }
    // An imported font file stays on this phone: the theme names Spotify's own instead.
    if ([settings[SGKeyAppFont] integerValue] == SGAppFontCustom) settings[SGKeyAppFont] = @(SGAppFontSpotify);
    NSMutableDictionary *theme = [@{@"spotifriedTheme": @2, @"name": SGRThemeName(), @"colors": colors, @"settings": settings,
                                    @"layout": SGRLayoutCurrent(), @"lyrics": lyricsStyle()} mutableCopy];
    // Your photo travels with the theme while it is the background, as a JPEG small enough to send.
    if (SGRWallpaperChosen()) {
        NSData *jpeg = SGRWallpaperJPEG(SGRThemeWallpaperBytes);
        if (jpeg) theme[@"wallpaper"] = [jpeg base64EncodedStringWithOptions:0];
    }
    return theme;
}

BOOL SGRThemeApply(NSDictionary *theme, NSString **error) {
    if (![theme isKindOfClass:NSDictionary.class] || ![theme[@"spotifriedTheme"] isKindOfClass:NSNumber.class]) {
        if (error) *error = @"This file is not a Spotifried theme.";
        return NO;
    }
    if ([theme[@"spotifriedTheme"] integerValue] > 2) {
        if (error) *error = @"This theme was made by a newer Spotifried. Update to use it.";
        return NO;
    }
    NSDictionary *colors = [theme[@"colors"] isKindOfClass:NSDictionary.class] ? theme[@"colors"] : @{};
    NSMutableDictionary *stored = [NSMutableDictionary dictionary];
    for (NSInteger role = 0; role < SGRThemeRoleCount; role++) {
        NSInteger rgb = parseHex(colors[kRoleKeys[role]]);
        stored[kRoleKeys[role]] = hexOf(rgb >= 0 ? (uint32_t)rgb : kDefaults[role]);
    }
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    [store setObject:stored forKey:SGRKeyThemeColors];
    id accent = colors[@"accent"];
    NSInteger rgb = parseHex(accent);
    if (rgb >= 0) SGSetInt(SGRKeyAccent, rgb);
    else if ([accent isEqual:@"spotify"]) SGSetInt(SGRKeyAccent, -1);

    NSDictionary *settings = [theme[@"settings"] isKindOfClass:NSDictionary.class] ? theme[@"settings"] : @{};
    // A theme's accent is part of the theme: following the song would hide it, unless the theme says to follow.
    if ((rgb >= 0 || [accent isEqual:@"spotify"]) && !settings[SGRKeyAccentFollowsSong]) SGSetEnabled(SGRKeyAccentFollowsSong, NO);
    for (NSString *key in SGRThemeCarriedKeys()) {
        id value = settings[key];
        if ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class]) [store setObject:value forKey:key];
    }
    // A theme with lyrics replaces the lyrics' look: its keys, and the rest of them back to their defaults.
    NSDictionary *lyrics = [theme[@"lyrics"] isKindOfClass:NSDictionary.class] ? theme[@"lyrics"] : nil;
    if (lyrics) {
        for (NSString *key in lyricsStyle()) [store removeObjectForKey:key];
        [lyrics enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL *stop) {
            if ([key isKindOfClass:NSString.class] && isLyricsKey(key)
                && ([value isKindOfClass:NSNumber.class] || [value isKindOfClass:NSString.class] || [value isKindOfClass:NSDictionary.class]))
                [store setObject:value forKey:key];
        }];
    }
    // The photo, decoded and stored as the background's; one too large is not taken.
    if ([theme[@"wallpaper"] isKindOfClass:NSString.class] && [theme[@"wallpaper"] length] < SGRThemeWallpaperBytes * 4 / 3 + 16) {
        NSData *jpeg = [[NSData alloc] initWithBase64EncodedString:theme[@"wallpaper"] options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (SGRWallpaperStoreJPEG(jpeg)) SGSetInt(SGRKeyHomeBackground, SGRBackgroundWallpaper);
    }
    // Format 2's layout block (SGRLayout.h); a theme without one, format 1's, leaves the layout as it is.
    if ([theme[@"layout"] isKindOfClass:NSDictionary.class]) SGRLayoutApply(theme[@"layout"]);
    NSString *name = [theme[@"name"] isKindOfClass:NSString.class] && [theme[@"name"] length] ? theme[@"name"] : @"Imported";
    [store setObject:[name substringToIndex:MIN(name.length, (NSUInteger)40)] forKey:SGRKeyThemeName];
    return YES;
}

#pragma mark - presets

static NSDictionary *preset(NSString *name, NSString *accent, NSString *background, NSString *surface, NSString *raised,
                            NSString *secondary, NSString *destructive) {
    return @{@"spotifriedTheme": @1, @"name": name, @"colors": @{
        @"accent": accent, @"background": background, @"surface": surface, @"surfaceRaised": raised,
        @"textSecondary": secondary, @"destructive": destructive}};
}

static NSDictionary *layoutPreset(NSDictionary *theme, NSDictionary *layout) {
    NSMutableDictionary *made = [theme mutableCopy];
    made[@"spotifriedTheme"] = @2;
    made[@"layout"] = layout;
    return made;
}

NSArray<NSDictionary *> *SGRThemePresets(void) {
    static NSArray *presets;
    if (!presets) presets = @[
        preset(@"Spotifried", @"#37F200", @"#000000", @"#1F1F1F", @"#292929", @"#B3B3B3", @"#E91429"),
        preset(@"Spotify", @"spotify", @"#000000", @"#1F1F1F", @"#292929", @"#B3B3B3", @"#E91429"),
        preset(@"Midnight", @"#5B8CFF", @"#05070F", @"#141A2B", @"#1E2740", @"#9AA6C7", @"#FF5C6C"),
        preset(@"Sakura", @"#FF8FB1", @"#0E0709", @"#261419", @"#331C22", @"#D4AEB8", @"#FF4D6D"),
        preset(@"Forest", @"#7BD389", @"#050B07", @"#13201A", @"#1B2C23", @"#A3BFAE", @"#F2545B"),
        preset(@"Amber", @"#FFB020", @"#0A0702", @"#211A0E", @"#2E2414", @"#C9B48F", @"#F05D4B"),
        preset(@"Mono", @"#FFFFFF", @"#000000", @"#1A1A1A", @"#262626", @"#9E9E9E", @"#E5484D"),
        // Layout presets (format 2): they rebuild the pages, not only their colours.
        layoutPreset(preset(@"Mosaic", @"#F5F5F5", @"#000000", @"#161616", @"#222222", @"#A0A0A0", @"#E5484D"),
                     @{@"shape": @"square", @"homeColumns": @3, @"libraryColumns": @4, @"density": @"compact"}),
        layoutPreset(preset(@"Bubble", @"#FF8FB1", @"#0E0709", @"#261419", @"#331C22", @"#D4AEB8", @"#FF4D6D"),
                     @{@"shape": @"circle", @"homeColumns": @1, @"libraryColumns": @2, @"density": @"roomy"}),
        layoutPreset(preset(@"Cinema", @"#FFB020", @"#0A0702", @"#211A0E", @"#2E2414", @"#C9B48F", @"#F05D4B"),
                     @{@"shape": @"wide", @"homeColumns": @2, @"libraryColumns": @2, @"density": @"comfortable"}),
    ];
    return presets;
}
