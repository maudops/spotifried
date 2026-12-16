// The stylesheet's say over the redesign's own settings (docs/style-engine-plan.md §4, phase 4): a theme that sets
// Home's background, its blur, dim or parallax overrides Appearance's values for every reader (Core/SGPrefs.h,
// SGRegisterThemeSetting), without touching what the user stored. Read at launch: a change needs a restart.
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Home/Home.h"
#import "SGRWallpaper.h"
#import "Redesigned/Lyrics/LyricsLook.h"
#import "Redesigned/Player/Player.h"
#import "SGRLayout.h"
#import "SGRAccent.h"
#import "SGRTokens.h"
#import "SGRApple.h"

static NSNumber *numberIn(NSArray<NSString *> *value, CGFloat low, CGFloat high, CGFloat scale) {
    if (value.count != 1) return nil;
    NSScanner *scanner = [NSScanner scannerWithString:value[0]];
    double v;
    if (![scanner scanDouble:&v]) return nil;
    return @((NSInteger)lround(MAX(low, MIN(high, v * scale))));
}

// blur(45pt), as a sheet writes it, or 45, as user.css does (SGRMigrateCSS.m)
static NSArray<NSString *> *blurIn(NSArray<NSString *> *value) {
    return value.count == 4 && [value[0] isEqualToString:@"blur"] ? @[value[2]] : value;
}

// repeat(N, 1fr) -> N, clamped
static NSNumber *columnsIn(NSArray<NSString *> *value, NSInteger low, NSInteger high) {
    if (value.count < 4 || ![value[0] isEqualToString:@"repeat"] || ![value[1] isEqualToString:@"("]) return nil;
    NSInteger n = value[2].integerValue;
    return n > 0 ? @(MAX(low, MIN(high, n))) : nil;
}

// Theme first, then a setting the user changed (the stored key), then user.css (Core/Style/SGStyle.h, phase 6).
static NSString *sg_asking;   // the key being answered, for LV()

static NSArray<NSString *> *LV(NSString *element, NSString *prop) {
    NSArray *theme = SGStyleLaunchValue(element, prop);
    if (theme) return theme;
    if (sg_asking && [NSUserDefaults.standardUserDefaults objectForKey:sg_asking]) return nil;
    return SGStyleUserValue(element, prop);
}

static NSArray<NSString *> *VAR(NSString *name) {
    NSArray *theme = SGStyleVariable(name, NO);
    if (theme) return theme;
    if (sg_asking && [NSUserDefaults.standardUserDefaults objectForKey:sg_asking]) return nil;
    return SGStyleVariable(name, YES);
}

static id themeSettingFor(NSString *key) {
    // Glass and shape (SGRTokens.h), from :root variables
    if ([key isEqualToString:SGRKeyShapeRadius]) return numberIn(VAR(@"--radius-card"), 0, 32, 1);
    if ([key isEqualToString:SGRKeyGlassOpacity]) return numberIn(VAR(@"--glass-opacity"), 0, 40, 1);
    if ([key isEqualToString:SGRKeyGlassHairline]) return numberIn(VAR(@"--hairline-opacity"), 0, 30, 1);
    if ([key isEqualToString:SGRKeyGlassBlur]) return numberIn(VAR(@"--glass-blur"), 0, 100, 1);
    if ([key isEqualToString:SGRKeyGlassTint]) return numberIn(VAR(@"--glass-tint"), 0, 10, 1);
    if ([key isEqualToString:SGRKeyWallpaperBlur]) return numberIn(VAR(@"--wallpaper-blur"), 0, 100, 1);
    if ([key isEqualToString:SGRKeyHomeBackground]) {
        NSArray *v = LV(@"HomeView", @"background");
        if (v.count != 1 && !SGStyleAsset(v)) return nil;
        if (SGStyleAsset(v)) return @(SGRBackgroundWallpaper);   // the theme's own picture (SGRWallpaper.m reads it)
        NSDictionary *modes = @{@"gradient" : @0, @"none" : @0, @"song-cover" : @1, @"top-pick-cover" : @2, @"photo" : @(SGRBackgroundWallpaper), @"song-colors" : @(SGRBackgroundColours)};
        return modes[v[0]];
    }
    if ([key isEqualToString:SGRKeyHomeBackgroundBlur])
        return numberIn(blurIn(LV(@"HomeView", @"-sg-background-blur")), 0, 100, 1);
    if ([key isEqualToString:SGRKeyWallpaperDim]) {
        NSArray *v = LV(@"HomeView", @"-sg-dim");
        BOOL percent = [v.firstObject hasSuffix:@"%"];
        return numberIn(v, 0, 90, percent ? 1 : 100);   // 0.35 or 35%
    }
    if ([key isEqualToString:SGRKeyWallpaperParallax]) return numberIn(LV(@"HomeView", @"-sg-parallax"), 0, 40, 1);
    // the lyrics (LyricsLook.h): alignment and backing vocals by name, the unsung words' alpha and the sung line's scale
    // as numbers (0.25 -> 25 %, 1.08 -> 108 %), clamped to what the Lyrics Style page offers
    // the player: its background style (Player.h, SGRPlayerBackgroundKind) and the cover as a spinning record; a
    // rounded or square cover is the engine's border-radius on PlayerCover
    if ([key isEqualToString:SGRKeyPlayerBackground]) {
        NSArray *v = LV(@"Player", @"-sg-player-background");
        return v.count == 1 ? @{@"still" : @(SGRPlayerBackgroundStill), @"colors" : @(SGRPlayerBackgroundColours), @"fluid" : @(SGRPlayerBackgroundFluid),
                                @"animated" : @(SGRPlayerBackgroundAnimated), @"visualiser" : @(SGRPlayerBackgroundVisualiser), @"fill" : @(SGRPlayerBackgroundFill), @"black" : @(SGRPlayerBackgroundStill)}[v[0]] : nil;
    }
    if ([key isEqualToString:SGRKeyPlayerBackdropOpacity]) {   // black: the still cover at nothing
        return [LV(@"Player", @"-sg-player-background").firstObject isEqualToString:@"black"] ? @0 : nil;
    }
    if ([key isEqualToString:SGRKeyPlayerArtworkStyle]) {
        NSArray *v = LV(@"PlayerCover", @"-sg-artwork");
        return v.count == 1 ? @([v[0] isEqualToString:@"record"] ? 1 : 0) : nil;
    }
    // layout (SGRLayout.h): grid columns from grid-template-columns: repeat(N, 1fr) on ShortcutTile or LibraryList, the
    // density from the grids' gap (Spotify's 8 pt is Comfortable), and HomeCard { -sg-shelf-style: large } as the Wide shape
    // :root { --accent: song } makes the accent follow the playing song's cover (Appearance's own switch)
    if ([key isEqualToString:SGRKeyAccentFollowsSong]) {
        NSArray *v = VAR(@"--accent");
        if (SGRAppleTheme() && v.count == 1) return @([v[0] isEqualToString:@"song"]);   // its page picks one or the other
        return v.count == 1 && [v[0] isEqualToString:@"song"] ? @YES : nil;
    }
    if ([key isEqualToString:SGRKeyLayoutHomeColumns]) return columnsIn(LV(@"ShortcutTile", @"grid-template-columns"), 1, 3);
    if ([key isEqualToString:SGRKeyLayoutLibraryColumns]) return columnsIn(LV(@"LibraryList", @"grid-template-columns"), 2, 5);
    if ([key isEqualToString:SGRKeyLayoutDensity]) {
        NSNumber *gap = numberIn(LV(@"ShortcutTile", @"gap") ?: LV(@"LibraryList", @"gap"), 0, 40, 1);
        if (!gap) return nil;
        return @(gap.integerValue < 8 ? SGRDensityCompact : gap.integerValue >= 12 ? SGRDensityRoomy : SGRDensityComfortable);
    }
    if ([key isEqualToString:SGRKeyLayoutShape]) {
        NSArray *v = LV(@"HomeCard", @"-sg-shelf-style");
        if (v.count == 1 && [v[0] isEqualToString:@"large"]) return @(SGRShapeWide);
        NSArray *shape = VAR(@"--layout-shape");
        return shape.count == 1 ? @{@"rounded" : @(SGRShapeRounded), @"square" : @(SGRShapeSquare), @"circle" : @(SGRShapeCircle), @"wide" : @(SGRShapeWide)}[shape[0]] : nil;
    }
    if ([key isEqualToString:SGRKeyLyricsAlign]) {
        NSArray *v = LV(@"LyricsLine", @"-sg-lyrics-align");
        return v.count == 1 ? @{@"left" : @0, @"center" : @1, @"right" : @2}[v[0]] : nil;
    }
    if ([key isEqualToString:SGRKeyLyricsBacking]) {
        NSArray *v = LV(@"LyricsLine", @"-sg-lyrics-backing");
        return v.count == 1 ? @{@"source" : @0, @"small" : @1, @"side" : @2}[v[0]] : nil;
    }
    if ([key isEqualToString:SGRKeyLyricsInactiveDim]) return numberIn(LV(@"LyricsLine", @"-sg-lyrics-unsung"), 10, 60, 100);
    if ([key isEqualToString:SGRKeyLyricsActiveScale]) return numberIn(LV(@"LyricsLine", @"-sg-lyrics-scale"), 100, 120, 100);
    return nil;
}

void SGRedesignThemeSettingsInstall(void) {
    static NSSet *keys;
    keys = [NSSet setWithArray:@[SGRKeyHomeBackground, SGRKeyHomeBackgroundBlur, SGRKeyWallpaperBlur, SGRKeyWallpaperDim, SGRKeyWallpaperParallax, SGRKeyLyricsAlign, SGRKeyLyricsBacking, SGRKeyLyricsInactiveDim, SGRKeyLyricsActiveScale, SGRKeyPlayerBackground, SGRKeyPlayerBackdropOpacity, SGRKeyPlayerArtworkStyle, SGRKeyLayoutHomeColumns, SGRKeyLayoutLibraryColumns, SGRKeyLayoutDensity, SGRKeyLayoutShape, SGRKeyAccentFollowsSong, SGRKeyShapeRadius, SGRKeyGlassOpacity, SGRKeyGlassHairline, SGRKeyGlassBlur, SGRKeyGlassTint]];
    SGRegisterThemeSetting(^id(NSString *key) {
        NSNumber *apple = SGRAppleSetting(key);
        if (apple) return SGRedesignedUIStored() ? apple : nil;
        // the key first: SGRedesignedUIStored reads a setting of its own, which comes back here
        if (![keys containsObject:key]) return nil;
        if (!SGRedesignedUIStored()) return nil;
        NSString *was = sg_asking;
        sg_asking = key;
        id value = themeSettingFor(key);
        sg_asking = was;
        return value;
    });
}
