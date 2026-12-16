#import "Core/Style/SGStyle.h"
#import <PhotosUI/PhotosUI.h>
#import <CoreImage/CoreImage.h>
#import "Core/SGThemeOptions.h"
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "SGRWallpaper.h"
#import "Redesigned/Home/Home.h"

// The same name as Home's background settings (HomeTopPicks.x), so Appearance's Background rows refresh on either.
NSNotificationName const SGRWallpaperDidChangeNotification = @"spotifyglass.redesign.home.gradientSettingsDidChange";

// The long side a stored photo is cut to: a full screen at 3x is 2556 px tall, and parallax overscans it a little.
static const CGFloat kLongSide = 2800;

// Where the user's own photo is stored: written and removed only here, never the theme's picture.
static NSURL *storedURL(void) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *dir = [support URLByAppendingPathComponent:@"spoti.pw" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir URLByAppendingPathComponent:@"Wallpaper.jpg"];
}

// The picture shown.
// Terminal's glass with other choices than it came with (its page: phosphor, scan lines, glow), drawn at launch as
// assets/crt.png was: a glow in the middle and lines of dark over it, three rows in four.
static NSURL *terminalGlass(void) {
    if (![SGThemeNow() isEqualToString:@"Terminal"]) return nil;
    NSString *phosphor = SGThemeOptionOf(@"Terminal", @"--phosphor");
    BOOL scan = SGThemeFlag(@"scan", YES), glow = SGThemeFlag(@"glow", YES);
    // Commander and Riced (its page: Look) have no glass: their paper, flat, or Home shows the blurred cover
    NSString *paper = SGThemeChoice(@"look", 0) ? [SGStyleVariable(@"--paper", NO) componentsJoinedByString:@""] : nil;
    if (paper.length == 7) scan = glow = NO;
    else if (!phosphor && scan && glow) return nil;
    uint32_t rgb = phosphor.length == 7 ? (uint32_t)strtoul(phosphor.UTF8String + 1, NULL, 16) : 0x33FF66;
    uint32_t ground = paper.length == 7 ? (uint32_t)strtoul(paper.UTF8String + 1, NULL, 16) : 0;
    CGSize size = CGSizeMake(590, 1280);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    NSData *png = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] PNGDataWithActions:^(UIGraphicsImageRendererContext *made) {
        CGContextRef context = made.CGContext;
        [[UIColor colorWithRed:((ground >> 16) & 0xFF) / 255.0 green:((ground >> 8) & 0xFF) / 255.0 blue:(ground & 0xFF) / 255.0 alpha:1] setFill];
        CGContextFillRect(context, (CGRect){CGPointZero, size});
        if (glow) {
            CGFloat r = ((rgb >> 16) & 0xFF) / 255.0, g = ((rgb >> 8) & 0xFF) / 255.0, b = (rgb & 0xFF) / 255.0;
            const CGFloat parts[8] = {r, g, b, 0.16, r, g, b, 0};
            CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            CGGradientRef light = CGGradientCreateWithColorComponents(space, parts, NULL, 2);
            CGContextSaveGState(context);
            CGContextTranslateCTM(context, size.width / 2, size.height * 0.45);
            CGContextScaleCTM(context, 0.6, 1);
            CGContextDrawRadialGradient(context, light, CGPointZero, 0, CGPointZero, size.height * 0.6, 0);
            CGContextRestoreGState(context);
            CGGradientRelease(light);
            CGColorSpaceRelease(space);
        }
        if (scan) for (int y = 0; y < (int)size.height; y++) {
            if (y % 4 == 0) continue;
            CGContextSetGrayFillColor(context, 0, y % 4 == 2 ? 0.4 : 0.2);
            CGContextFillRect(context, CGRectMake(0, y, size.width, 1));
        }
    }];
    NSURL *caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *file = [caches URLByAppendingPathComponent:@"spoti.pw-terminal.png"];
    return [png writeToURL:file atomically:YES] ? file : nil;
}

static NSURL *fileURL(void) {
    // a stylesheet's HomeView { background: url("assets/x.jpg") } is the picture, read from the theme's folder
    // (Kit/SGRThemeSettings.m); the user's own photo stays stored for when the theme goes
    static NSURL *themed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ themed = terminalGlass() ?: SGStyleAsset(SGStyleLaunchValue(@"HomeView", @"background")); });
    if (themed) return themed;
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *dir = [support URLByAppendingPathComponent:@"spoti.pw" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir URLByAppendingPathComponent:@"Wallpaper.jpg"];
}

static NSInteger sg_stored = -1;   // -1 unknown, else whether the file is there

BOOL SGRWallpaperStored(void) {
    if (sg_stored < 0) sg_stored = [NSFileManager.defaultManager fileExistsAtPath:fileURL().path];
    return sg_stored == 1;
}

BOOL SGRWallpaperChosen(void) {
    return SGInt(SGRKeyHomeBackground, 0) == SGRBackgroundWallpaper && SGRWallpaperStored();
}

SGRAmbientMode SGRAmbientModeNow(void) {
    if (SGRWallpaperChosen()) return SGRAmbientWallpaper;
    return SGInt(SGRKeyHomeBackground, 0) == SGRBackgroundColours ? SGRAmbientBlobs : SGRAmbientBlurredCover;
}

BOOL SGRWallpaperShowsOn(SGRWallpaperPlace place) {
    if (!SGRWallpaperChosen()) return NO;
    switch (SGInt(SGRKeyWallpaperScope, SGRWallpaperEverywhere)) {
        case SGRWallpaperHomeOnly: return place == SGRWallpaperPlaceHome;
        case SGRWallpaperTabs: return place != SGRWallpaperPlaceOther;
        default: return YES;
    }
}

NSInteger SGRWallpaperBlur(void) { return MAX(0, MIN(100, SGInt(SGRKeyWallpaperBlur, 0))); }
CGFloat SGRWallpaperDim(void) { return MAX(0, MIN(90, SGInt(SGRKeyWallpaperDim, 35))) / 100.0; }
CGFloat SGRWallpaperParallax(void) { return MAX(0, MIN(40, SGInt(SGRKeyWallpaperParallax, 12))); }

#pragma mark - the image

static NSMutableDictionary<NSNumber *, UIImage *> *sg_images;
static NSMutableDictionary<NSNumber *, NSMutableArray *> *sg_waiting;

static void forget(void) {
    sg_stored = -1;
    [sg_images removeAllObjects];
}

// Blurred on a copy a third the size: a blur hides the detail the full one would add.
static UIImage *made(NSInteger blur) {
    UIImage *photo = [UIImage imageWithContentsOfFile:fileURL().path];
    if (!photo || blur <= 0) return photo;
    CGFloat scale = 900 / MAX(1, MAX(photo.size.width, photo.size.height));
    CGSize size = CGSizeMake(round(photo.size.width * scale), round(photo.size.height * scale));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    UIImage *small = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [photo drawInRect:(CGRect){CGPointZero, size}];
    }];
    CIImage *input = [CIImage imageWithCGImage:small.CGImage];
    CIImage *output = [[[input imageByClampingToExtent] imageByApplyingGaussianBlurWithSigma:blur * 0.4] imageByCroppingToRect:input.extent];
    static CIContext *context;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ context = [CIContext contextWithOptions:nil]; });
    CGImageRef cg = [context createCGImage:output fromRect:input.extent];
    if (!cg) return small;
    UIImage *result = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return result;
}

UIImage *SGRWallpaperImage(NSInteger blur, void (^done)(UIImage *image)) {
    if (!sg_images) sg_images = [NSMutableDictionary dictionary];
    if (!sg_waiting) sg_waiting = [NSMutableDictionary dictionary];
    UIImage *known = sg_images[@(blur)];
    if (known) return known;
    NSMutableArray *queue = sg_waiting[@(blur)];
    BOOL running = queue != nil;
    if (!queue) sg_waiting[@(blur)] = queue = [NSMutableArray array];
    if (done) [queue addObject:[done copy]];
    if (running) return nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *image = made(blur);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (image) sg_images[@(blur)] = image;
            NSArray *callers = sg_waiting[@(blur)];
            [sg_waiting removeObjectForKey:@(blur)];
            for (void (^caller)(UIImage *) in callers) caller(image);
        });
    });
    return nil;
}

static UIImage *fitted(UIImage *image) {
    CGFloat scale = MIN(1, kLongSide / MAX(1, MAX(image.size.width * image.scale, image.size.height * image.scale)));
    CGSize size = CGSizeMake(round(image.size.width * image.scale * scale), round(image.size.height * image.scale * scale));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:(CGRect){CGPointZero, size}];   // drawn upright, whatever its orientation
    }];
}

BOOL SGRWallpaperStoreJPEG(NSData *data) {
    UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
    if (!image) return NO;
    NSData *jpeg = UIImageJPEGRepresentation(fitted(image), 0.9);
    if (![jpeg writeToURL:storedURL() options:NSDataWritingAtomic error:NULL]) return NO;
    forget();
    SGLog(@"wallpaper: stored %.0fx%.0f, %lu bytes", image.size.width, image.size.height, (unsigned long)jpeg.length);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRWallpaperDidChangeNotification object:nil];
    return YES;
}

NSData *SGRWallpaperJPEG(NSUInteger maxBytes) {
    UIImage *photo = SGRWallpaperStored() ? [UIImage imageWithContentsOfFile:fileURL().path] : nil;
    if (!photo) return nil;
    // Smaller and softer until it fits.
    for (CGFloat side = 1600; side >= 400; side *= 0.75) {
        CGFloat scale = MIN(1, side / MAX(photo.size.width, photo.size.height));
        CGSize size = CGSizeMake(round(photo.size.width * scale), round(photo.size.height * scale));
        UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
        format.scale = 1;
        UIImage *small = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [photo drawInRect:(CGRect){CGPointZero, size}];
        }];
        for (CGFloat quality = 0.8; quality >= 0.45; quality -= 0.15) {
            NSData *jpeg = UIImageJPEGRepresentation(small, quality);
            if (jpeg.length <= maxBytes) return jpeg;
        }
    }
    return nil;
}

void SGRWallpaperRemove(void) {
    [NSFileManager.defaultManager removeItemAtURL:storedURL() error:NULL];
    forget();
    if (SGInt(SGRKeyHomeBackground, 0) == SGRBackgroundWallpaper) SGSetInt(SGRKeyHomeBackground, 0);
    [NSNotificationCenter.defaultCenter postNotificationName:SGRWallpaperDidChangeNotification object:nil];
}

#pragma mark - the picker

@interface SGRWallpaperPicker : NSObject <PHPickerViewControllerDelegate>
@end

@implementation SGRWallpaperPicker
- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *provider = results.firstObject.itemProvider;
    if (![provider canLoadObjectOfClass:UIImage.class]) return;
    [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
        UIImage *image = [(NSObject *)object isKindOfClass:UIImage.class] ? (UIImage *)object : nil;
        NSData *jpeg = image ? UIImageJPEGRepresentation(fitted(image), 0.92) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!jpeg || !SGRWallpaperStoreJPEG(jpeg)) {
                SGLog(@"wallpaper: the picked photo could not be read (%@)", error.localizedDescription ?: @"no image");
                return;
            }
            SGSetInt(SGRKeyHomeBackground, SGRBackgroundWallpaper);
            SGRHomeGradientRefresh();
            [NSNotificationCenter.defaultCenter postNotificationName:SGRWallpaperDidChangeNotification object:nil];
        });
    }];
}
@end

void SGRWallpaperPick(void) {
    static SGRWallpaperPicker *delegate;
    if (!delegate) delegate = [SGRWallpaperPicker new];
    PHPickerConfiguration *config = [[PHPickerConfiguration alloc] init];
    config.filter = [PHPickerFilter imagesFilter];
    config.selectionLimit = 1;
    config.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
    picker.delegate = delegate;
    picker.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [SGTopController() presentViewController:picker animated:YES completion:nil];
}

#pragma mark - settings

static void changed(void) {
    SGRHomeGradientRefresh();
    [NSNotificationCenter.defaultCenter postNotificationName:SGRWallpaperDidChangeNotification object:nil];
}

NSArray<SGModRow *> *SGRWallpaperRows(BOOL (^shown)(void)) {
    BOOL (^visible)(void) = ^BOOL { return shown() && SGInt(SGRKeyHomeBackground, 0) == SGRBackgroundWallpaper; };
    SGModRow *photo = SGStatActionRow(@"Photo", nil, ^NSString *{ return SGRWallpaperStored() ? @"Change…" : @"Choose…"; }, ^{ SGRWallpaperPick(); });
    SGModRow *blur = SGSliderRow(@"Photo blur", nil, 0, 100, 5, ^double { return SGRWallpaperBlur(); },
        ^(double value) { SGSetInt(SGRKeyWallpaperBlur, (NSInteger)value); changed(); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f%%", value]; });
    SGModRow *dim = SGSliderRow(@"Photo dim", nil, 0, 90, 5, ^double { return SGRWallpaperDim() * 100; },
        ^(double value) { SGSetInt(SGRKeyWallpaperDim, (NSInteger)value); changed(); },
        ^NSString *(double value) { return [NSString stringWithFormat:@"%.0f%%", value]; });
    SGModRow *parallax = SGSliderRow(@"Parallax", nil, 0, 40, 2, ^double { return SGRWallpaperParallax(); },
        ^(double value) { SGSetInt(SGRKeyWallpaperParallax, (NSInteger)value); changed(); },
        ^NSString *(double value) { return value < 1 ? @"Off" : [NSString stringWithFormat:@"%.0f pt", value]; });
    NSArray<NSString *> *scopes = @[@"Every page", @"Home, Search and Library", @"Home only"];
    SGModRow *scope = SGMenuRow(@"Show on", scopes, ^NSString *{
        NSInteger value = SGInt(SGRKeyWallpaperScope, SGRWallpaperEverywhere);
        return scopes[(NSUInteger)MAX(0, MIN(2, value))];
    }, ^(NSInteger index) { SGSetInt(SGRKeyWallpaperScope, index); changed(); });
    SGModRow *remove = SGActionRow(@"Remove photo", nil, ^{ SGRWallpaperRemove(); changed(); });
    remove.color = UIColor.systemRedColor;
    for (SGModRow *row in @[photo, blur, dim, parallax, scope]) {
        row.visible = visible;
        row.refreshOn = SGRWallpaperDidChangeNotification;
    }
    remove.visible = ^BOOL { return visible() && SGRWallpaperStored(); };
    remove.refreshOn = SGRWallpaperDidChangeNotification;
    return @[photo, blur, dim, parallax, scope, remove];
}
