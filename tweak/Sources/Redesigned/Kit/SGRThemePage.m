#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "SGRTheme.h"
#import "SGRAccent.h"

// sRGB, the space a theme's #RRGGBB means: Generic RGB drew them shifted (Nocturne's #070814 base came out #050719,
// phone tree 2026-11-28).
static CGColorRef SGCreateSRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    static CGColorSpaceRef space;
    if (!space) space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    const CGFloat c[4] = {r, g, b, a};
    return CGColorCreate(space, c);
}


// Appearance > Theme: the presets, each colour of the one in use, and themes as files to share.

// Built from a CGColor: the UIColor initialisers swap Spotify's palette for the theme in use (SGRAccent.x), which would
// draw every preset in the current theme's colours.
static UIColor *rgbColor(uint32_t rgb) {
    CGColorRef cg = SGCreateSRGB(((rgb >> 16) & 0xFF) / 255.0, ((rgb >> 8) & 0xFF) / 255.0, (rgb & 0xFF) / 255.0, 1);
    UIColor *color = [UIColor colorWithCGColor:cg];
    CGColorRelease(cg);
    return color;
}

static UIColor *colorOf(id hex, UIColor *fallback) {
    if (![hex isKindOfClass:NSString.class] || [hex length] != 7) return fallback;
    unsigned int rgb = 0;
    [[NSScanner scannerWithString:[hex substringFromIndex:1]] scanHexInt:&rgb];
    return rgbColor(rgb);
}

// A theme at a glance: its background, a surface card on it, a line of secondary text and an accent dot.
static UIImage *swatch(NSDictionary *theme) {
    NSDictionary *c = theme[@"colors"];
    UIColor *spotify = rgbColor(0x1ED760);
    UIColor *background = colorOf(c[@"background"], UIColor.blackColor);
    UIColor *surface = colorOf(c[@"surface"], UIColor.darkGrayColor);
    UIColor *secondary = colorOf(c[@"textSecondary"], UIColor.grayColor);
    UIColor *accent = [c[@"accent"] isEqual:@"spotify"] ? spotify : colorOf(c[@"accent"], spotify);
    CGSize size = CGSizeMake(44, 30);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        UIBezierPath *frame = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0.5, 0.5, 43, 29) cornerRadius:8];
        [background setFill];
        [frame fill];
        [[UIColor colorWithWhite:1 alpha:0.25] setStroke];
        frame.lineWidth = 1;
        [frame stroke];
        [surface setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(5, 6, 22, 18) cornerRadius:4] fill];
        [secondary setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(8, 16, 14, 3) cornerRadius:1.5] fill];
        [accent setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(30, 10, 10, 10)] fill];
    }];
}

static void restartPrompt(NSString *title, NSString *message, void (^apply)(void)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    UIAlertAction *now = [UIAlertAction actionWithTitle:@"Apply and restart" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        apply();
        SGRestartSpotify();
    }];
    [alert addAction:now];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    alert.preferredAction = now;
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void showError(NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Theme" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

#pragma mark - colours

@interface SGRThemeColorPicker : NSObject <UIColorPickerViewControllerDelegate>
@property (nonatomic) SGRThemeRole role;
@end

@implementation SGRThemeColorPicker
- (void)colorPickerViewControllerDidFinish:(UIColorPickerViewController *)picker {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [picker.selectedColor getRed:&r green:&g blue:&b alpha:&a];
    uint32_t rgb = ((uint32_t)lround(MIN(1, MAX(0, r)) * 255) << 16) | ((uint32_t)lround(MIN(1, MAX(0, g)) * 255) << 8)
                 | (uint32_t)lround(MIN(1, MAX(0, b)) * 255);
    if (rgb == SGRThemeRGB(self.role)) return;
    SGRThemeSetRGB(self.role, rgb);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRAccentDidChangeNotification object:nil];
}
@end

static void pickColor(SGRThemeRole role) {
    static SGRThemeColorPicker *delegate;
    if (!delegate) delegate = [SGRThemeColorPicker new];
    delegate.role = role;
    UIColorPickerViewController *picker = [UIColorPickerViewController new];
    picker.title = SGRThemeRoleTitle(role);
    picker.supportsAlpha = NO;
    picker.selectedColor = SGRThemeUIColor(role);
    picker.delegate = delegate;
    [SGTopController() presentViewController:picker animated:YES completion:nil];
}

#pragma mark - files

@interface SGRThemeFilePicker : NSObject <UIDocumentPickerDelegate>
@end

@implementation SGRThemeFilePicker
- (void)documentPicker:(UIDocumentPickerViewController *)picker didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSData *data = urls.firstObject ? [NSData dataWithContentsOfURL:urls.firstObject] : nil;
    id theme = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![theme isKindOfClass:NSDictionary.class] || ![theme[@"spotifriedTheme"] isKindOfClass:NSNumber.class]) {
        showError(@"This file is not a Spotifried theme.");
        return;
    }
    NSString *name = [theme[@"name"] isKindOfClass:NSString.class] ? theme[@"name"] : @"this theme";
    restartPrompt([NSString stringWithFormat:@"Use %@?", name], @"Its colours, fonts and backgrounds replace yours, and Spotify restarts.", ^{
        NSString *error = nil;
        if (!SGRThemeApply(theme, &error)) showError(error);
    });
}
@end

static void exportTheme(void) {
    NSDictionary *theme = SGRThemeCurrent();
    NSData *data = [NSJSONSerialization dataWithJSONObject:theme options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys error:nil];
    NSString *safe = [[theme[@"name"] componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet] componentsJoinedByString:@"-"];
    NSURL *url = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:
                                          [NSString stringWithFormat:@"%@.spotifried-theme.json", safe.length ? safe : @"theme"]]];
    [data writeToURL:url atomically:YES];
    UIViewController *top = SGTopController();
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = top.view;
    [top presentViewController:sheet animated:YES completion:nil];
}

static void importTheme(void) {
    static SGRThemeFilePicker *delegate;
    if (!delegate) delegate = [SGRThemeFilePicker new];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeJSON] asCopy:YES];
    picker.delegate = delegate;
    [SGTopController() presentViewController:picker animated:YES completion:nil];
}

#pragma mark - gallery

// Themes listed in a JSON index anyone can host: {"spotifriedThemes": 1, "themes": [{"name", "author", "description",
// "file", "colors"}]}, "file" relative to the index and "colors" for the swatch. By default the repo's themes/ folder,
// raw from GitHub; the address is editable for a fork or a server of one's own.
static NSURL *galleryURL(void) {
    NSString *stored = [NSUserDefaults.standardUserDefaults stringForKey:SGRKeyThemeGalleryURL];
    return [NSURL URLWithString:stored.length ? stored : SGRThemeGalleryDefaultURL];
}

static void fetchJSON(NSURL *url, void (^done)(id json, NSString *error)) {
    NSURLRequest *request = [NSURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:15];
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = data && status < 400 ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSString *why = json ? nil : error.localizedDescription ?: (status ? [NSString stringWithFormat:@"The server answered %ld.", (long)status] : @"Not JSON.");
        SGLog(@"theme gallery: %@ -> %ld, %@", url.absoluteString, (long)status, why ?: @"read");
        dispatch_async(dispatch_get_main_queue(), ^{ done(json, why); });
    }] resume];
}

static void applyFromGallery(NSDictionary *entry, NSURL *index) {
    NSString *file = [entry[@"file"] isKindOfClass:NSString.class] ? entry[@"file"] : nil;
    NSURL *url = file ? [NSURL URLWithString:file relativeToURL:index].absoluteURL : nil;
    if (!url) { showError(@"This theme has no file."); return; }
    fetchJSON(url, ^(id theme, NSString *error) {
        if (![theme isKindOfClass:NSDictionary.class]) { showError([NSString stringWithFormat:@"Couldn't download the theme. %@", error ?: @""]); return; }
        NSString *name = [theme[@"name"] isKindOfClass:NSString.class] ? theme[@"name"] : @"this theme";
        NSMutableArray *parts = [NSMutableArray arrayWithObject:@"colours"];
        if ([theme[@"layout"] isKindOfClass:NSDictionary.class]) [parts addObject:@"layout"];
        if ([theme[@"lyrics"] isKindOfClass:NSDictionary.class]) [parts addObject:@"lyrics style"];
        if ([theme[@"wallpaper"] isKindOfClass:NSString.class]) [parts addObject:@"wallpaper"];
        NSString *message = [NSString stringWithFormat:@"Its %@ replace yours, and Spotify restarts.", [parts componentsJoinedByString:@", "]];
        restartPrompt([NSString stringWithFormat:@"Use %@?", name], message, ^{
            NSString *problem = nil;
            if (!SGRThemeApply(theme, &problem)) showError(problem);
        });
    });
}

static NSArray<SGModSection *> *gallerySections(id index, NSString *error, NSURL *url) {
    NSArray *entries = [index isKindOfClass:NSDictionary.class] && [index[@"themes"] isKindOfClass:NSArray.class] ? index[@"themes"] : nil;
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (NSDictionary *entry in entries) {
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"name"] isKindOfClass:NSString.class]) continue;
        NSString *author = [entry[@"author"] isKindOfClass:NSString.class] ? entry[@"author"] : nil;
        SGModRow *row = SGStatActionRow(entry[@"name"], [entry[@"description"] isKindOfClass:NSString.class] ? entry[@"description"] : nil,
                                        ^NSString *{ return author; }, ^{ applyFromGallery(entry, url); });
        if ([entry[@"colors"] isKindOfClass:NSDictionary.class]) {
            row.image = swatch(entry);
            row.imageInColour = YES;
        }
        [rows addObject:row];
    }
    if (!rows.count) {
        NSString *why = error ?: @"The list is empty.";
        [rows addObject:SGStatRow(@"Couldn't load the gallery", ^NSString *{ return nil; })];
        rows.lastObject.subtitle = why;
    }
    return @[SGNotedSection(@"Themes", rows, [NSString stringWithFormat:@"From %@", url.host ?: url.absoluteString])];
}

static UIViewController *galleryPage(void);

static void editGalleryURL(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Gallery address"
        message:@"The URL of a theme index (index.json). Empty for Spotifried's own." preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = [NSUserDefaults.standardUserDefaults stringForKey:SGRKeyThemeGalleryURL];
        field.placeholder = SGRThemeGalleryDefaultURL;
        field.keyboardType = UIKeyboardTypeURL;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *text = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (text.length) [NSUserDefaults.standardUserDefaults setObject:text forKey:SGRKeyThemeGalleryURL];
        else [NSUserDefaults.standardUserDefaults removeObjectForKey:SGRKeyThemeGalleryURL];
    }]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static UIViewController *galleryPage(void) {
    NSURL *url = galleryURL();
    SGModRow *loading = SGStatRow(@"Loading themes…", ^NSString *{ return nil; });
    SGModPage *page = [[SGModPage alloc] initWithTitle:@"Gallery" intro:nil sections:@[SGSection(@"Themes", @[loading])] footer:nil];
    __weak SGModPage *weakPage = page;
    fetchJSON(url, ^(id index, NSString *error) {
        NSMutableArray *sections = [gallerySections(index, error, url) mutableCopy];
        [sections addObject:SGSection(nil, @[SGWithSymbol(SGActionRow(@"Gallery address", url.absoluteString, ^{ editGalleryURL(); }), @"link")])];
        [weakPage showSections:sections];
    });
    return page;
}

#pragma mark - the page

UIViewController *SGRThemePage(void) {
    NSMutableArray<SGModRow *> *presets = [NSMutableArray array];
    for (NSDictionary *theme in SGRThemePresets()) {
        NSString *name = theme[@"name"];
        BOOL rebuilds = [theme[@"layout"] isKindOfClass:NSDictionary.class];
        SGModRow *row = SGStatActionRow(name, rebuilds ? @"Rebuilds the layout too" : nil, ^NSString *{
            return [SGRThemeName() isEqualToString:name] ? @"In use" : nil;
        }, ^{
            NSString *message = rebuilds ? @"Its colours and layout (card shape, columns, density) replace yours, and Spotify restarts. Fonts and backgrounds stay yours."
                                         : @"Its colours replace the ones in use, and Spotify restarts. Fonts and backgrounds stay yours.";
            restartPrompt([NSString stringWithFormat:@"Use %@?", name], message, ^{
                SGRThemeApply(theme, NULL);
            });
        });
        row.image = swatch(theme);
        row.imageInColour = YES;
        row.refreshOn = SGRAccentDidChangeNotification;
        [presets addObject:row];
    }

    NSMutableArray<SGModRow *> *colors = [NSMutableArray array];
    SGModRow *accent = SGStatActionRow(@"Accent", nil, ^NSString *{ return SGRAccentLabel(); }, ^{ SGRPickAccent(); });
    accent.refreshOn = SGRAccentDidChangeNotification;
    [colors addObject:accent];
    for (NSInteger role = 0; role < SGRThemeRoleCount; role++) {
        SGModRow *row = SGStatActionRow(SGRThemeRoleTitle(role), nil, ^NSString *{
            return [NSString stringWithFormat:@"#%06X", SGRThemeRGB(role)];
        }, ^{ pickColor(role); });
        row.refreshOn = SGRAccentDidChangeNotification;
        [colors addObject:row];
    }
    [colors addObject:SGWithSymbol(SGActionRow(@"Restart to apply", nil, ^{ SGRestartSpotify(); }), @"arrow.clockwise")];

    NSArray *share = @[
        SGWithSymbol(SGActionRow(@"Export theme", @"Colours, layout, lyrics style and wallpaper, as a file to send", ^{ exportTheme(); }), @"square.and.arrow.up"),
        SGWithSymbol(SGActionRow(@"Import theme", @"A .json theme from Files", ^{ importTheme(); }), @"square.and.arrow.down"),
        SGWithSymbol(SGActionRow(@"Reset", @"Spotifried's own colours", ^{
            restartPrompt(@"Reset the theme?", @"The colours go back to Spotifried's own, and Spotify restarts.", ^{
                SGRThemeApply(SGRThemePresets().firstObject, NULL);
            });
        }), @"arrow.uturn.backward"),
    ];

    SGModRow *gallery = SGWithSymbol(SGPageRow(@"Gallery", ^UIViewController *{ return galleryPage(); }), @"square.grid.2x2");
    gallery.subtitle = @"Themes others made: colours, layout, lyrics and wallpaper";
    NSArray *sections = @[
        SGSection(nil, @[gallery]),
        SGSection(@"Themes", presets),
        SGNotedSection(@"Colours", colors, @"Each colour stands in for one of Spotify's wherever it paints it. Colours apply after a restart; the accent's choice of following the song is on Appearance."),
        SGNotedSection(@"Share", share, @"A theme file carries the colours, the layout, the lyrics style, the fonts and backgrounds, and your photo while it is the background. A font imported from Files stays on this iPhone."),
    ];
    return [[SGModPage alloc] initWithTitle:@"Theme" intro:nil sections:sections footer:nil];
}
