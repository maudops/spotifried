#import <objc/runtime.h>
#import "SGRLucid.h"
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Shared/Player/PlayerState.h"

NSNotificationName const SGRLucidLookChanged = @"SGRLucidLookChanged";
static NSString *const kOptionChanged = @"SGTOptionChanged";   // the themes' pages' (App/Themes/Themes.h, a higher layer)

BOOL SGRLucidTheme(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGRedesignedUI() && [SGThemeNow() isEqualToString:@"Lucid"]; });
    return on;
}

#pragma mark - what was chosen

static SGRLucidLook sg_look;
static NSCache<NSString *, id> *sg_kept;

static NSCache *kept(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_kept = [NSCache new];
        sg_kept.countLimit = 24;
    });
    return sg_kept;
}

static NSInteger clamped(NSString *name, NSInteger fallback, NSInteger least, NSInteger most) {
    return MAX(least, MIN(most, SGThemeChoice(name, fallback)));
}

// The page's sliders go from 0 to 100; here they become what they stand for.
static void readLook(void) {
    static const NSInteger colours[] = {0x3D6BFF, 0x8A4DFF, 0xFF3D5A, 0xFF8A3D, 0x17B890, 0xD9DDE6};
    sg_look = (SGRLucidLook){
        .glass = clamped(@"lucid.glass", 0, 0, 3), .edge = clamped(@"lucid.edge", 55, 0, 100) / 100.0,
        .corner = round(clamped(@"lucid.corner", 72, 0, 100) * 0.36), .light = clamped(@"lucid.light", 67, 0, 100) * 0.015,
        .oneColour = clamped(@"lucid.source", 0, 0, 1) == 1, .colour = colours[clamped(@"lucid.colour", 0, 0, 5)],
        .cover = clamped(@"lucid.cover", 0, 0, 2), .bar = clamped(@"lucid.bar", 3, 0, 4), .smokeLine = clamped(@"lucid.line", 0, 0, 1) == 0, .key = clamped(@"lucid.key", 0, 0, 2), .skip = clamped(@"lucid.skip", 1, 0, 5),
        .names = clamped(@"lucid.tabs", 0, 0, 1) == 1, .font = clamped(@"lucid.font", 0, 0, 4), .weight = clamped(@"lucid.weight", 1, 0, 2),
        .size = 0.85 + clamped(@"lucid.size", 43, 0, 100) * 0.0035, .pace = 11 + clamped(@"lucid.speed", 50, 0, 100) * 0.12,
        .drift = clamped(@"lucid.drift", 45, 0, 100) / 100.0,
    };
}

const SGRLucidLook *SGRLucidNow(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        readLook();
        [NSNotificationCenter.defaultCenter addObserverForName:kOptionChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            SGRLucidLook was = sg_look;
            readLook();
            if (memcmp(&was, &sg_look, sizeof was) == 0) return;
            if (was.light != sg_look.light || was.oneColour != sg_look.oneColour || was.colour != sg_look.colour) [kept() removeAllObjects];
            [NSNotificationCenter.defaultCenter postNotificationName:SGRLucidLookChanged object:nil];
        }];
    });
    return &sg_look;
}

UIFont *SGRLucidFont(CGFloat size, UIFontWeight weight) {
    NSInteger kind = SGRLucidNow()->font;
    UIFont *font = [UIFont systemFontOfSize:size weight:weight];
    if (kind == 2) return [UIFont systemFontOfSize:size weight:weight width:UIFontWidthExpanded];
    UIFontDescriptorSystemDesign design = kind == 1 ? UIFontDescriptorSystemDesignRounded : kind == 3 ? UIFontDescriptorSystemDesignSerif : kind == 4 ? UIFontDescriptorSystemDesignMonospaced : nil;
    UIFontDescriptor *made = design ? [font.fontDescriptor fontDescriptorWithDesign:design] : nil;
    return made ? [UIFont fontWithDescriptor:made size:size] : font;
}

UIFont *SGRLucidTitleFont(CGFloat size) {
    const SGRLucidLook *look = SGRLucidNow();
    UIFontWeight weight = look->weight == 0 ? UIFontWeightRegular : look->weight == 2 ? UIFontWeightHeavy : UIFontWeightBold;
    return SGRLucidFont(round(size * look->size), weight);
}

#pragma mark - glass

static UIImage *drawn(NSString *key, CGSize size, void (^draw)(CGContextRef context)) {
    UIImage *had = [kept() objectForKey:key];
    if (had) return had;
    UIImage *image = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) { draw(context.CGContext); }];
    [kept() setObject:image forKey:key];
    return image;
}

static void gradient(CGContextRef context, const CGFloat *greys, const CGFloat *alphas, const CGFloat *stops, size_t count, CGPoint from, CGPoint to) {
    CGFloat parts[16];
    for (size_t i = 0; i < count; i++) parts[i * 2] = greys[i], parts[i * 2 + 1] = alphas[i];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceGray();
    CGGradientRef made = CGGradientCreateWithColorComponents(space, parts, stops, count);
    CGContextDrawLinearGradient(context, made, from, to, kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(made);
    CGColorSpaceRelease(space);
}

UIImage *SGRLucidPane(CGFloat radius) {
    const SGRLucidLook *look = SGRLucidNow();
    static const CGFloat grey[] = {1, 1, 0, 0}, top[] = {0.15, 0.24, 0.42, 0}, foot[] = {0.05, 0.14, 0.3, 0};
    SGRLucidGlass glass = look->glass;
    CGFloat side = 2 * radius + 8;
    return drawn([NSString stringWithFormat:@"pane %ld %.1f", (long)glass, radius], CGSizeMake(side, side), ^(CGContextRef context) {
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side) cornerRadius:radius] addClip];
        gradient(context, (CGFloat[]){grey[glass], grey[glass]}, (CGFloat[]){top[glass], foot[glass]}, (CGFloat[]){0, 1}, 2, CGPointZero, CGPointMake(side * 0.35, side));
    });
}

// Light caught at the top left and the bottom right, little between.
UIImage *SGRLucidRim(CGFloat radius) {
    CGFloat edge = SGRLucidNow()->edge, side = 2 * MAX(radius, 8) + 8;
    return drawn([NSString stringWithFormat:@"rim %.2f %.1f", edge, radius], CGSizeMake(side, side), ^(CGContextRef context) {
        if (edge <= 0) return;
        UIBezierPath *line = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side) cornerRadius:radius];
        [line appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(1, 1, side - 2, side - 2) cornerRadius:MAX(0, radius - 1)]];
        line.usesEvenOddFillRule = YES;
        [line addClip];
        gradient(context, (CGFloat[]){1, 1, 1, 1, 1}, (CGFloat[]){0.87 * edge, 0.28 * edge, 0.1 * edge, 0.22 * edge, 0.66 * edge}, (CGFloat[]){0, 0.22, 0.5, 0.78, 1}, 5,
                 CGPointZero, CGPointMake(side, side));
    });
}

#pragma mark - a song's pictures

@implementation SGRLucidArt
- (instancetype)initWithCover:(UIImage *)cover light:(UIImage *)light veil:(UIImage *)veil fade:(UIImage *)fade {
    if ((self = [super init])) _cover = cover, _light = light, _veil = veil, _fade = fade;
    return self;
}
@end

CGFloat SGRLucidCoverSide(CGSize screen) { return MAX(1, MIN(1.35, (screen.height - 354) / MAX(1, screen.width))); }

enum { kWide = 96, kTall = 160 };   // the light's own pixels, about a card's shape

static UIImage *imageOf(uint8_t *pixels, size_t rows, BOOL opaque) {
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixels, kWide, rows, 8, kWide * 4, space, (CGBitmapInfo)(opaque ? kCGImageAlphaNoneSkipLast : kCGImageAlphaPremultipliedLast));
    CGImageRef made = CGBitmapContextCreateImage(context);   // a copy
    UIImage *image = [UIImage imageWithCGImage:made];
    CGImageRelease(made);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return image;
}

// The cover at 5x5, then bicubic up to the light's size: nothing of the picture is left but where its colours are.
static void colours(UIImage *cover, float *out) {
    enum { N = 5 };
    uint8_t tiny[N * N * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(tiny, N, N, 8, N * 4, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    // through a middle size: straight down to 5 pixels samples the cover rather than averaging it
    UIImage *middle = [cover imageByPreparingThumbnailOfSize:CGSizeMake(40, 40)] ?: cover;
    CGContextDrawImage(context, CGRectMake(0, 0, N, N), middle.CGImage);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    float (^weight)(float) = ^float(float d) {   // a B-spline: no ringing, so no bright edge that is not there
        d = fabsf(d);
        return d < 1 ? (4 - 6 * d * d + 3 * d * d * d) / 6 : d < 2 ? (2 - d) * (2 - d) * (2 - d) / 6 : 0;
    };
    for (int y = 0; y < kTall; y++) for (int x = 0; x < kWide; x++) {
        float u = (float)x / (kWide - 1) * (N - 1), v = (float)y / (kTall - 1) * (N - 1), sum[3] = {0};
        for (int j = (int)floorf(v) - 1; j <= (int)floorf(v) + 2; j++) for (int i = (int)floorf(u) - 1; i <= (int)floorf(u) + 2; i++) {
            const uint8_t *p = tiny + (MAX(0, MIN(N - 1, j)) * N + MAX(0, MIN(N - 1, i))) * 4;
            float w = weight(u - i) * weight(v - j);
            for (int c = 0; c < 3; c++) sum[c] += p[c] * w;
        }
        for (int c = 0; c < 3; c++) out[(y * kWide + x) * 3 + c] = sum[c] / 255;
    }
}

static SGRLucidArt *bake(UIImage *cover, SGRLucidLook look) {
    size_t count = kWide * kTall;
    float *light = malloc(count * 3 * sizeof(float));
    if (look.oneColour || !cover) {
        float rgb[3] = {((look.colour >> 16) & 255) / 255.0f, ((look.colour >> 8) & 255) / 255.0f, (look.colour & 255) / 255.0f};
        for (int y = 0; y < kTall; y++) for (int x = 0; x < kWide; x++) {
            float dx = (x / (float)kWide - 0.85f) / 1.2f, dy = (y / (float)kTall - 0.3f) / 0.7f, near = MAX(0, 1 - sqrtf(dx * dx + dy * dy));
            for (int c = 0; c < 3; c++) light[(y * kWide + x) * 3 + c] = look.oneColour ? rgb[c] * near * 1.1f : 0.16f;
        }
    } else {
        colours(cover, light);
        float bright = 0;
        for (size_t i = 0; i < count; i++) {
            float *p = light + i * 3, grey = 0.3f * p[0] + 0.59f * p[1] + 0.11f * p[2];
            for (int c = 0; c < 3; c++) p[c] = MAX(0, grey + (p[c] - grey) * 1.6f) * 1.2f;
            bright += grey * 1.2f;
        }
        // a cover near black would leave the card black on black: lifted to where the glass can be told from the page
        bright /= count;
        // and a white one's light would be as bright as the words on it: held to where they can be read
        float most = 0.46f;
        if (bright > most) for (size_t i = 0; i < count * 3; i++) light[i] *= most / bright;
        for (size_t i = 0; i < count; i++) {
            float *p = light + i * 3, grey = 0.3f * p[0] + 0.59f * p[1] + 0.11f * p[2];
            if (grey > 0.6f) for (int c = 0; c < 3; c++) p[c] *= 0.6f / grey;
        }
        if (bright < 0.22f) {
            float lift = bright > 0.03f ? MIN(3, 0.22f / bright) : 1, add = bright > 0.03f ? 0 : 0.14f;
            for (size_t i = 0; i < count * 3; i++) light[i] = light[i] * lift + add;
        }
    }
    uint8_t *card = malloc(count * 4), *veil = malloc(count * 4), *fade = malloc(count * 4);
    static const float base[3] = {10, 10, 12};
    // the cover is the card's width; the fade is over its last 42 %
    float strong = (float)look.light;
    uint32_t noise = 0x9E3779B9;
    for (int y = 0; y < kTall; y++) {
        float t = y / (float)(kTall - 1), shade = 1 - (0.40f + 0.20f * t);
        for (int x = 0; x < kWide; x++) {
            size_t i = (size_t)(y * kWide + x);
            for (int c = 0; c < 3; c++) {
                noise ^= noise << 13, noise ^= noise >> 17, noise ^= noise << 5;
                float grain = (noise & 1023) / 1023.0f - 0.5f;   // against bands in the dark
                float lit = MIN(1, light[i * 3 + c]) * 255 * MIN(1.5f, strong);
                card[i * 4 + c] = (uint8_t)MAX(0, MIN(255, lit * shade + base[c] * (1 - shade) + grain + 0.5f));
                veil[i * 4 + c] = (uint8_t)MAX(0, MIN(255, lit * 0.45f + base[c] * 0.55f + grain + 0.5f));
            }
            card[i * 4 + 3] = veil[i * 4 + 3] = 255;
        }
    }
    // The fade: the card's own light from where the cover's foot is, clear at its top. Where that is goes by the screen,
    // which the player fills: a light taken from higher up stood out as a line over the title.
    CGSize screen = UIScreen.mainScreen.bounds.size;
    screen = CGSizeMake(MIN(screen.width, screen.height), MAX(screen.width, screen.height));
    float foot = SGRLucidCoverSide(screen) * screen.width / screen.height, top = foot * 0.58f;
    for (int y = 0; y < kTall; y++) {
        float t = y / (float)(kTall - 1), a = t * t * (3 - 2 * t);
        int from = (int)((top + (foot - top) * t) * (kTall - 1));
        for (int x = 0; x < kWide; x++) {
            uint8_t *p = fade + (y * kWide + x) * 4, *q = card + (from * kWide + x) * 4;
            for (int c = 0; c < 3; c++) p[c] = (uint8_t)(q[c] * a);
            p[3] = (uint8_t)(255 * a);
        }
    }
    SGRLucidArt *art = [[SGRLucidArt alloc] initWithCover:cover light:imageOf(card, kTall, YES) veil:imageOf(veil, kTall, YES) fade:imageOf(fade, kTall, NO)];
    free(light), free(card), free(veil), free(fade);
    return art;
}

SGRLucidArt *SGRLucidNoArt(void) {
    SGRLucidArt *none = [kept() objectForKey:@"none"];
    if (!none) [kept() setObject:none = bake(nil, *SGRLucidNow()) forKey:@"none"];
    return none;
}

void SGRLucidLight(UIImage *picture, void (^done)(UIImage *light)) {
    static char kLightKey, kLookKey;
    SGRLucidLook look = *SGRLucidNow();
    NSData *now = [NSData dataWithBytes:&look length:sizeof look];
    UIImage *had = objc_getAssociatedObject(picture, &kLightKey);
    if (had && [objc_getAssociatedObject(picture, &kLookKey) isEqualToData:now]) {
        done(had);
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *light = bake(picture, look).light;
        dispatch_async(dispatch_get_main_queue(), ^{
            objc_setAssociatedObject(picture, &kLightKey, light, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(picture, &kLookKey, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            done(light);
        });
    });
}

#pragma mark - covers

@interface SPTPlayerTrack (SGRLucid)
- (NSURL *)spt_coverArtURL;
@end

static NSDictionary *metadataOf(SPTPlayerTrack *track) {
    return [track.metadata isKindOfClass:NSDictionary.class] ? track.metadata : nil;
}

static NSURL *coverURL(SPTPlayerTrack *track, BOOL large) {
    NSDictionary *metadata = metadataOf(track);
    id found = large ? metadata[@"image_xlarge_url"] ?: metadata[@"image_large_url"] : nil;
    if (!found && [track respondsToSelector:@selector(spt_coverArtURL)]) found = track.spt_coverArtURL;
    NSString *text = [found isKindOfClass:NSURL.class] ? [found absoluteString] : [found isKindOfClass:NSString.class] ? found : nil;
    if ([text hasPrefix:@"spotify:image:"]) text = [@"https://i.scdn.co/image/" stringByAppendingString:[text substringFromIndex:14]];
    return [text hasPrefix:@"http"] || [text hasPrefix:@"file:"] ? [NSURL URLWithString:text] : nil;
}

static void fetch(NSURL *url, void (^done)(UIImage *image)) {   // called back off the main thread
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.defaultSessionConfiguration;
        configuration.requestCachePolicy = NSURLRequestReturnCacheDataElseLoad;
        session = [NSURLSession sessionWithConfiguration:configuration];
    });
    [[session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        done(data ? [UIImage imageWithData:data] : nil);
    }] resume];
}

void SGRLucidLoadArt(SPTPlayerTrack *track, void (^done)(SGRLucidArt *art)) {
    NSString *uri = SGURIString(track.URI);
    if (!uri) return;
    NSString *key = [@"art " stringByAppendingString:uri];
    SGRLucidArt *had = [kept() objectForKey:key];
    if (had) {
        done(had);
        return;
    }
    SGRLucidLook look = *SGRLucidNow();
    CGFloat side = MIN(UIScreen.mainScreen.bounds.size.width, 440) * UIScreen.mainScreen.scale;
    void (^finish)(UIImage *) = ^(UIImage *image) {
        if (!image) return;
        CGFloat most = MAX(image.size.width, image.size.height) * image.scale, scale = MIN(1, side / MAX(1, most));
        CGSize size = CGSizeMake(round(image.size.width * image.scale * scale), round(image.size.height * image.scale * scale));
        UIImage *ready = [image imageByPreparingThumbnailOfSize:size] ?: [image imageByPreparingForDisplay] ?: image;   // decoded here, not on a frame
        SGRLucidArt *art = bake(ready, look);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (memcmp(&look, SGRLucidNow(), sizeof look) == 0) [kept() setObject:art forKey:key];
            done(art);
        });
    };
    // The playing song's picture is Spotify's own, with the owner's edits and a local file's; the others come from the address
    NSString *of = nil;
    UIImage *playing = SGRNowPlayingArtwork(&of, NULL);
    NSURL *url = coverURL(track, YES);
    if (playing && [of isEqualToString:uri] && (!url || playing.size.width * playing.scale >= 600 || [uri hasPrefix:@"spotify:local:"])) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ finish(playing); });
    } else if (url) fetch(url, finish);
}

void SGRLucidThumb(SPTPlayerTrack *track, void (^done)(UIImage *image)) {
    static NSCache<NSURL *, UIImage *> *thumbs;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ thumbs = [NSCache new]; });
    NSURL *url = coverURL(track, NO);
    UIImage *had = url ? [thumbs objectForKey:url] : nil;
    if (had || !url) {
        if (had) done(had);
        return;
    }
    CGFloat side = 46 * UIScreen.mainScreen.scale;
    fetch(url, ^(UIImage *image) {
        image = [image imageByPreparingThumbnailOfSize:CGSizeMake(side, side)] ?: image;
        if (!image) return;
        [thumbs setObject:image forKey:url];
        dispatch_async(dispatch_get_main_queue(), ^{ done(image); });
    });
}

NSString *SGRLucidTitle(SPTPlayerTrack *track) {
    NSDictionary *edit = track ? SGTrackEditFor(SGURIString(track.URI), metadataOf(track)[@"album_uri"]) : nil;
    return [edit[@"title"] length] ? edit[@"title"] : track.trackTitle;
}

NSString *SGRLucidArtist(SPTPlayerTrack *track) {
    NSDictionary *metadata = metadataOf(track), *edit = track ? SGTrackEditFor(SGURIString(track.URI), metadata[@"album_uri"]) : nil;
    if ([edit[@"artist"] length]) return edit[@"artist"];
    NSMutableArray *names = [NSMutableArray array];
    for (int i = 0; i < 8; i++) {
        NSString *name = metadata[i ? [NSString stringWithFormat:@"artist_name:%d", i] : @"artist_name"];
        if ([name isKindOfClass:NSString.class] && name.length) [names addObject:name];
    }
    return names.count ? [names componentsJoinedByString:@", "] : track.artistName;
}
