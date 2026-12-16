// Phase 6 (docs/style-engine-plan.md §10): the redesign's Appearance settings move into the user's own stylesheet,
// Documents/spoti.pw/user.css (Core/Style/SGStyle.h), once, at the first launch of a build with the style engine. Each
// key that is set becomes a line, then the key is removed: the look reads the same values back through the theme
// providers (Kit/SGRThemeSettings.m), which rank user.css below the theme and below a setting changed afterwards.
// Keys are read straight from the store (never through SGInt, whose providers come back here). Either look.
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "SGRTheme.h"
#import "SGRAccent.h"
#import "SGRTokens.h"
#import "SGRLayout.h"
#import "SGRWallpaper.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Lyrics/LyricsLook.h"
#import "Redesigned/Player/Player.h"
#import "Shared/HomeArrange/HomeArrange.h"

#define SGKeyMigratedCSS @"spotifyglass.migrated.userCSS"

static NSString *hexOf(NSInteger rgb) {
    return [NSString stringWithFormat:@"#%06lX", (long)(rgb & 0xFFFFFF)];
}

void SGStyleRunMigrations(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
        if ([store boolForKey:SGKeyMigratedCSS]) return;
        NSMutableArray<NSString *> *root = [NSMutableArray array], *palette = [NSMutableArray array], *rules = [NSMutableArray array];
        NSMutableArray<NSString *> *moved = [NSMutableArray array];
        id (^take)(NSString *) = ^id(NSString *key) {
            id v = [store objectForKey:key];
            if (v) [moved addObject:key];
            return v;
        };
        NSMutableDictionary<NSString *, NSMutableArray *> *decls = [NSMutableDictionary dictionary];
        void (^put)(NSString *, NSString *) = ^(NSString *element, NSString *decl) {
            if (!decls[element]) decls[element] = [NSMutableArray array];
            [decls[element] addObject:decl];
        };

        // colours: the theme's roles and the accent
        NSDictionary *colors = take(SGRKeyThemeColors);
        NSDictionary *roleNames = @{@"background" : @"base", @"surface" : @"surface", @"surfaceRaised" : @"surface-raised",
                                    @"textSecondary" : @"text-secondary", @"destructive" : @"destructive"};
        if ([colors isKindOfClass:NSDictionary.class]) {
            for (NSString *role in roleNames) {
                NSString *hex = colors[role];
                if ([hex isKindOfClass:NSString.class] && hex.length) [palette addObject:[NSString stringWithFormat:@"  %@: %@;", roleNames[role], hex]];
            }
        }
        take(SGRKeyThemeName);
        NSNumber *accent = take(SGRKeyAccent);
        if (accent && accent.integerValue >= 0) [palette addObject:[NSString stringWithFormat:@"  green: %@;", hexOf(accent.integerValue)]];

        // glass and shape (SGRTokens)
        NSNumber *n;
        if ((n = take(SGRKeyShapeRadius))) [root addObject:[NSString stringWithFormat:@"  --radius-card: %ldpt;", (long)n.integerValue]];
        if ((n = take(SGRKeyGlassOpacity))) [root addObject:[NSString stringWithFormat:@"  --glass-opacity: %ld%%;", (long)n.integerValue]];
        if ((n = take(SGRKeyGlassHairline))) [root addObject:[NSString stringWithFormat:@"  --hairline-opacity: %ld%%;", (long)n.integerValue]];
        if ((n = take(SGRKeyGlassBlur))) [root addObject:[NSString stringWithFormat:@"  --glass-blur: %ld;", (long)n.integerValue]];
        if ((n = take(SGRKeyGlassTint))) [root addObject:[NSString stringWithFormat:@"  --glass-tint: %ld;", (long)n.integerValue]];

        // Home's background and your photo
        NSArray *backgrounds = @[@"none", @"song-cover", @"top-pick-cover", @"photo", @"song-colors"];
        if ((n = take(SGRKeyHomeBackground)) && n.integerValue >= 0 && n.integerValue < (NSInteger)backgrounds.count) put(@"HomeView", [NSString stringWithFormat:@"background: %@;", backgrounds[n.integerValue]]);
        if ((n = take(SGRKeyHomeBackgroundBlur))) put(@"HomeView", [NSString stringWithFormat:@"-sg-background-blur: %ld;", (long)n.integerValue]);
        if ((n = take(SGRKeyWallpaperDim))) put(@"HomeView", [NSString stringWithFormat:@"-sg-dim: %ld%%;", (long)n.integerValue]);
        if ((n = take(SGRKeyWallpaperParallax))) put(@"HomeView", [NSString stringWithFormat:@"-sg-parallax: %ldpt;", (long)n.integerValue]);
        if ((n = take(SGRKeyWallpaperBlur))) [root addObject:[NSString stringWithFormat:@"  --wallpaper-blur: %ld;", (long)n.integerValue]];

        // layout (SGRLayout)
        if ((n = take(SGRKeyLayoutHomeColumns)) && n.integerValue > 0) put(@"ShortcutTile", [NSString stringWithFormat:@"grid-template-columns: repeat(%ld, 1fr);", (long)n.integerValue]);
        if ((n = take(SGRKeyLayoutLibraryColumns)) && n.integerValue > 0) put(@"LibraryList", [NSString stringWithFormat:@"grid-template-columns: repeat(%ld, 1fr);", (long)n.integerValue]);
        if ((n = take(SGRKeyLayoutDensity))) put(@"ShortcutTile", [NSString stringWithFormat:@"gap: %@;", @[@"8pt", @"6pt", @"12pt"][MAX(0, MIN(2, n.integerValue))]]);
        if ((n = take(SGRKeyLayoutShape))) {
            if (n.integerValue == SGRShapeWide) put(@"HomeCard", @"-sg-shelf-style: large;");
            else [root addObject:[NSString stringWithFormat:@"  --layout-shape: %@;", @[@"rounded", @"square", @"circle", @"wide"][MAX(0, MIN(3, n.integerValue))]]];
        }

        // lyrics
        if ((n = take(SGRKeyLyricsAlign))) put(@"LyricsLine", [NSString stringWithFormat:@"-sg-lyrics-align: %@;", @[@"left", @"center", @"right"][MAX(0, MIN(2, n.integerValue))]]);
        if ((n = take(SGRKeyLyricsBacking))) put(@"LyricsLine", [NSString stringWithFormat:@"-sg-lyrics-backing: %@;", @[@"source", @"small", @"side"][MAX(0, MIN(2, n.integerValue))]]);
        if ((n = take(SGRKeyLyricsInactiveDim))) put(@"LyricsLine", [NSString stringWithFormat:@"-sg-lyrics-unsung: %.2f;", n.integerValue / 100.0]);
        if ((n = take(SGRKeyLyricsActiveScale))) put(@"LyricsLine", [NSString stringWithFormat:@"-sg-lyrics-scale: %.2f;", n.integerValue / 100.0]);

        // the player
        NSArray *playerNames = @[@"still", @"colors", @"fluid", @"animated", @"visualiser", @"fill"];
        if ((n = take(SGRKeyPlayerBackground)) && n.integerValue >= 0 && n.integerValue < (NSInteger)playerNames.count) put(@"Player", [NSString stringWithFormat:@"-sg-player-background: %@;", playerNames[n.integerValue]]);
        if ((n = take(SGRKeyPlayerArtworkStyle))) put(@"PlayerCover", [NSString stringWithFormat:@"-sg-artwork: %@;", n.integerValue == 1 ? @"record" : @"square"]);

        // Arrange Home (Shared/HomeArrange)
        NSArray *order = take(SGKeyHomeOrder), *hidden = take(SGKeyHomeHidden);
        if ([order isKindOfClass:NSArray.class] && order.count) put(@"HomeView", [NSString stringWithFormat:@"-sg-shelf-order: %@;", [order componentsJoinedByString:@", "]]);
        if ([hidden isKindOfClass:NSArray.class] && hidden.count) put(@"HomeView", [NSString stringWithFormat:@"-sg-shelf-hidden: %@;", [hidden componentsJoinedByString:@", "]]);

        [store setBool:YES forKey:SGKeyMigratedCSS];
        if (!moved.count) return;
        NSMutableString *css = [NSMutableString stringWithString:@"/* Your settings, moved here from Appearance (Spotifried 0.90.0). A theme's own sheet comes first; a\n   setting you change in the app afterwards comes before these lines. */\n"];
        if (root.count) [css appendFormat:@"\n:root {\n%@\n}\n", [root componentsJoinedByString:@"\n"]];
        if (palette.count) [css appendFormat:@"\n@palette {\n%@\n}\n", [palette componentsJoinedByString:@"\n"]];
        for (NSString *element in [decls.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            [rules addObject:[NSString stringWithFormat:@"%@ { %@ }", element, [decls[element] componentsJoinedByString:@" "]]];
        }
        if (rules.count) [css appendFormat:@"\n%@\n", [rules componentsJoinedByString:@"\n"]];
        NSURL *file = SGStyleUserCSS();
        [NSFileManager.defaultManager createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *existing = [NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:nil];
        NSString *text = existing.length ? [existing stringByAppendingFormat:@"\n%@", css] : css;
        NSError *error = nil;
        if (![text writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
            // keep the keys: nothing is lost when the file cannot be written
            [store setBool:NO forKey:SGKeyMigratedCSS];
            SGLog(@"migration: user.css could not be written (%@); settings kept", error.localizedDescription);
            return;
        }
        for (NSString *key in moved) [store removeObjectForKey:key];
        SGLog(@"migration: %lu settings moved into user.css: %@", (unsigned long)moved.count, [moved componentsJoinedByString:@", "]);
    });
}
