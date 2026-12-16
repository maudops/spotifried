// Appearance > Glass and shape: the Kit's radii and flat glass (SGRTokens.m, SGRSurface.m), read at launch.
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Settings/SGModPage.h"
#import "SGRTokens.h"

static SGModRow *percent(NSString *title, NSString *key, double maximum, double step, NSInteger fallback) {
    return SGSliderRow(title, nil, 0, maximum, step, ^double { return SGInt(key, fallback); },
        ^(double value) { SGSetInt(key, (NSInteger)value); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f%%", value]; });
}

NSArray *SGRGlassShapeRows(void) {
    SGModRow *radius = SGSliderRow(@"Corner radius", @"Cards, covers, tiles and pills, in proportion", 0, 32, 2,
        ^double { return SGInt(SGRKeyShapeRadius, 16); }, ^(double value) { SGSetInt(SGRKeyShapeRadius, (NSInteger)value); },
        ^NSString *(double value) { return value < 1 ? @"Square" : [NSString stringWithFormat:@"%.0f pt", value]; });
    SGModRow *blur = percent(@"Glass blur", SGRKeyGlassBlur, 100, 5, 0);
    blur.subtitle = @"Blurs what is behind each card and tile";
    SGModRow *opacity = percent(@"Glass opacity", SGRKeyGlassOpacity, 40, 1, 5);
    NSArray<NSString *> *tints = @[@"White", @"Accent", @"Black"];
    SGModRow *tint = SGMenuRow(@"Glass tint", tints, ^NSString *{
        return tints[(NSUInteger)MAX(0, MIN(2, SGInt(SGRKeyGlassTint, 0)))];
    }, ^(NSInteger index) { SGSetInt(SGRKeyGlassTint, index); });
    tint.refreshOn = @"spotifyglass.redesign.glass.changed";
    SGModRow *hairline = percent(@"Hairlines", SGRKeyGlassHairline, 30, 1, 7);
    hairline.subtitle = @"The edge of each glass shape and the lines between rows";
    SGModRow *reset = SGActionRow(@"Use the defaults", nil, ^{
        for (NSString *key in @[SGRKeyShapeRadius, SGRKeyGlassBlur, SGRKeyGlassOpacity, SGRKeyGlassTint, SGRKeyGlassHairline]) {
            [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
            SGSetThemeOptionOf(SGThemeNow(), key, nil);
        }
        [NSNotificationCenter.defaultCenter postNotificationName:@"spotifyglass.redesign.glass.changed" object:nil];
    });
    for (SGModRow *row in @[radius, blur, opacity, hairline]) row.refreshOn = @"spotifyglass.redesign.glass.changed";
    return @[radius, blur, opacity, tint, hairline, reset];
}
