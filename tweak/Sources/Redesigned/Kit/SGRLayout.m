#import "Core/SGCore.h"
#import "SGRLayout.h"
#import "SGRCovers.h"
#import "Shared/HomeArrange/HomeArrange.h"

static NSArray<NSString *> *shapeNames(void) { return @[@"rounded", @"square", @"circle", @"wide"]; }
static NSArray<NSString *> *densityNames(void) { return @[@"comfortable", @"compact", @"roomy"]; }

static NSInteger sg_shape, sg_homeColumns, sg_libraryColumns, sg_density;

// Read on first use, not in a constructor: hook files' %ctors ask before this file's constructor would have run
// (link order is by path, and Home/ comes before Kit/; 0.76.0 left Home's grid alone that way).
static void loadLayout(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
    sg_shape = MAX(0, MIN(3, SGInt(SGRKeyLayoutShape, SGRShapeRounded)));
    NSInteger home = SGInt(SGRKeyLayoutHomeColumns, 0), library = SGInt(SGRKeyLayoutLibraryColumns, 0);
    sg_homeColumns = home >= 1 && home <= 3 ? home : 0;
    sg_libraryColumns = library >= 2 && library <= 5 ? library : 0;
    sg_density = MAX(0, MIN(2, SGInt(SGRKeyLayoutDensity, SGRDensityComfortable)));
    });
}

SGRLayoutShape SGRLayoutShapeNow(void) { loadLayout(); return sg_shape; }
NSInteger SGRLayoutHomeColumns(void) { loadLayout(); return sg_homeColumns; }
NSInteger SGRLayoutLibraryColumns(void) { loadLayout(); return sg_libraryColumns; }
SGRLayoutDensity SGRLayoutDensityNow(void) { loadLayout(); return sg_density; }

CGFloat SGRLayoutGap(CGFloat gap) {
    loadLayout();
    switch (sg_density) {
        case SGRDensityCompact: return round(gap * 0.5);
        case SGRDensityRoomy: return round(gap * 1.6);
        default: return gap;
    }
}

NSDictionary *SGRLayoutCurrent(void) {
    NSMutableDictionary *layout = [NSMutableDictionary dictionary];
    layout[@"shape"] = shapeNames()[(NSUInteger)MAX(0, MIN(3, SGInt(SGRKeyLayoutShape, 0)))];
    layout[@"density"] = densityNames()[(NSUInteger)MAX(0, MIN(2, SGInt(SGRKeyLayoutDensity, 0)))];
    layout[@"homeColumns"] = @(SGInt(SGRKeyLayoutHomeColumns, 0));
    layout[@"libraryColumns"] = @(SGInt(SGRKeyLayoutLibraryColumns, 0));
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSArray *order = [store arrayForKey:SGKeyHomeOrder], *hidden = [store arrayForKey:SGKeyHomeHidden];
    if (order.count) layout[@"homeOrder"] = order;
    if (hidden.count) layout[@"homeHidden"] = hidden;
    return layout;
}

static NSArray<NSString *> *strings(id value) {
    if (![value isKindOfClass:NSArray.class]) return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (id item in value) if ([item isKindOfClass:NSString.class] && [item length] < 200) [out addObject:item];
    return out;
}

void SGRLayoutApply(NSDictionary *layout) {
    if (![layout isKindOfClass:NSDictionary.class]) layout = @{};
    NSUInteger shape = [layout[@"shape"] isKindOfClass:NSString.class] ? [shapeNames() indexOfObject:layout[@"shape"]] : NSNotFound;
    SGSetInt(SGRKeyLayoutShape, shape == NSNotFound ? 0 : (NSInteger)shape);
    NSUInteger density = [layout[@"density"] isKindOfClass:NSString.class] ? [densityNames() indexOfObject:layout[@"density"]] : NSNotFound;
    SGSetInt(SGRKeyLayoutDensity, density == NSNotFound ? 0 : (NSInteger)density);
    NSInteger home = [layout[@"homeColumns"] isKindOfClass:NSNumber.class] ? [layout[@"homeColumns"] integerValue] : 0;
    NSInteger library = [layout[@"libraryColumns"] isKindOfClass:NSNumber.class] ? [layout[@"libraryColumns"] integerValue] : 0;
    SGSetInt(SGRKeyLayoutHomeColumns, home >= 1 && home <= 3 ? home : 0);
    SGSetInt(SGRKeyLayoutLibraryColumns, library >= 2 && library <= 5 ? library : 0);
    // A theme without shelves leaves the user's arrangement alone.
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    NSArray *order = strings(layout[@"homeOrder"]), *hidden = strings(layout[@"homeHidden"]);
    if (order) [store setObject:order forKey:SGKeyHomeOrder];
    if (hidden) [store setObject:hidden forKey:SGKeyHomeHidden];
}

NSArray<SGModRow *> *SGRLayoutRows(void) {
    NSArray *shapes = @[@"Rounded", @"Square", @"Circle", @"Wide"];
    SGModRow *shape = SGChoiceRow(@"Card shape", @"Covers, cards and tiles. Wide draws every Home shelf large", SGRKeyLayoutShape, shapes, 0);
    NSArray *home = @[@"Spotify's (2)", @"1", @"2", @"3"];
    SGModRow *homeColumns = SGChoiceRow(@"Home tile columns", @"The shortcuts at the top of Home", SGRKeyLayoutHomeColumns, home, 0);
    NSArray *library = @[@"Spotify's (3)", @"-", @"2", @"3", @"4", @"5"];
    SGModRow *libraryColumns = SGMenuRow(@"Library grid columns", @[@"Spotify's (3)", @"2", @"3", @"4", @"5"], ^NSString *{
        NSInteger value = SGInt(SGRKeyLayoutLibraryColumns, 0);
        return value >= 2 && value <= 5 ? library[(NSUInteger)value] : library[0];
    }, ^(NSInteger index) { SGSetInt(SGRKeyLayoutLibraryColumns, index == 0 ? 0 : index + 1); });
    libraryColumns.subtitle = @"In Your Library's grid view";
    SGModRow *density = SGChoiceRow(@"Density", @"The gaps in the grids and the tiles' height", SGRKeyLayoutDensity, @[@"Comfortable", @"Compact", @"Roomy"], 0);
    return @[shape, SGRCoversRow(), homeColumns, libraryColumns, density];
}
