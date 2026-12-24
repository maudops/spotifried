// Spotify draws nearly every icon with one view, SPTEncoreIconView: it puts a finished picture in its layer's contents
// (runtime, 2026-12-19: no drawRect:, no sublayers), again whenever its icon, colour or size changes. Its layer is made one
// of this file's, which puts the Music app's symbol of the same meaning there instead: one place, nothing laid out, and no
// work but a look in a cache. An icon with no match keeps Spotify's drawing.
//
// What icon a view has is in a Swift ivar, an Encore.Icon; SPTEncoreIcon is the Objective-C wrapper round one and tells its
// name, so a wrapper is made round the view's to ask.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Headers/SPTEncoreIconView.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "SGRApple.h"
#import "SGRKit.h"
#import "SGRMusicIcons.h"

BOOL SGRMusicIcons(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = SGRedesignedUI() && ((SGRAppleTheme() && SGThemeChoice(@"icons", 0) == 0) || (SGRLucidTheme() && SGThemeChoice(@"icons", 0) == 0)); });
    return on;
}

NSString *SGRLikedSymbol(BOOL liked) {
    return SGRMusicIcons() ? (liked ? @"star.fill" : @"star") : liked ? @"heart.fill" : @"heart";
}

static NSString *symbolNamed(NSString *name) {
    static NSDictionary<NSString *, NSString *> *symbols;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        symbols = @{
            @"heart": @"star", @"heartActive": @"star.fill",
            @"more": @"ellipsis", @"moreAlt": @"ellipsis.circle", @"moreAltActive": @"ellipsis.circle.fill", @"moreAndroid": @"ellipsis",
            @"plus": @"plus", @"plusAlt": @"plus.circle", @"plusAltActive": @"plus.circle.fill", @"minus": @"minus", @"minusAlt": @"minus.circle", @"minusAltActive": @"minus.circle.fill",
            @"check": @"checkmark", @"checkAlt": @"checkmark.circle", @"checkAltFill": @"checkmark.circle.fill",
            @"x": @"xmark", @"xAlt": @"xmark.circle", @"xAltActive": @"xmark.circle.fill",
            @"search": @"magnifyingglass", @"searchActive": @"magnifyingglass", @"home": @"house", @"homeActive": @"house.fill",
            @"collection": @"square.stack", @"collectionActive": @"square.stack.fill", @"browse": @"square.grid.2x2", @"browseActive": @"square.grid.2x2.fill",
            @"play": @"play.fill", @"pause": @"pause.fill", @"playAlt": @"play.circle", @"playAltActive": @"play.circle.fill", @"pauseAlt": @"pause.circle", @"pauseAltActive": @"pause.circle.fill",
            @"skipBack": @"backward.fill", @"skipForward": @"forward.fill", @"skipBack15": @"gobackward.15", @"skipForward15": @"goforward.15",
            @"shuffle": @"shuffle", @"repeat": @"repeat", @"repeatOnce": @"repeat.1", @"queue": @"list.bullet", @"stopwatch": @"timer", @"stopwatchActive": @"timer",
            @"addToPlaylist": @"text.badge.plus", @"addToQueue": @"text.line.last.and.arrowtriangle.forward", @"addedToQueue": @"text.badge.checkmark", @"removeFromQueue": @"text.badge.minus",
            @"playlist": @"music.note.list", @"collaborativePlaylist": @"person.2", @"album": @"square.stack", @"albumActive": @"square.stack.fill",
            @"artist": @"music.mic", @"artistActive": @"music.mic", @"track": @"music.note", @"trackAlt": @"music.note", @"nowPlaying": @"waveform",
            @"radio": @"dot.radiowaves.left.and.right", @"radioActive": @"dot.radiowaves.left.and.right", @"newRadio": @"badge.plus.radiowaves.right", @"stations": @"dot.radiowaves.left.and.right",
            @"podcasts": @"antenna.radiowaves.left.and.right", @"podcastsActive": @"antenna.radiowaves.left.and.right", @"audiobook": @"book.closed", @"video": @"play.rectangle", @"videoActive": @"play.rectangle.fill",
            @"download": @"arrow.down.circle", @"downloaded": @"arrow.down.circle.fill", @"offline": @"icloud.slash",
            @"shareIos": @"square.and.arrow.up", @"shareAndroid": @"square.and.arrow.up", @"uploadAlt": @"square.and.arrow.up", @"uploadAltActive": @"square.and.arrow.up.fill", @"copyAlt": @"doc.on.doc", @"chain": @"link", @"externalLink": @"arrow.up.right.square", @"qrCode": @"qrcode",
            @"airPlay": @"airplay.audio", @"airplayAudio": @"airplay.audio", @"bluetooth": @"dot.radiowaves.right", @"headphones": @"headphones", @"connectToDevices": @"hifispeaker.and.homepod", @"devices": @"hifispeaker.and.homepod", @"devicesAlt": @"hifispeaker.and.homepod",
            @"deviceMobile": @"iphone", @"deviceTablet": @"ipad", @"deviceComputer": @"laptopcomputer", @"deviceSpeaker": @"hifispeaker", @"deviceMultispeaker": @"hifispeaker.2", @"deviceTv": @"tv", @"deviceCar": @"car", @"deviceArm": @"applewatch", @"gamesConsole": @"gamecontroller",
            @"volume": @"speaker.wave.2.fill", @"volumeUp": @"speaker.wave.3.fill", @"volumeDown": @"speaker.wave.1.fill", @"volumeOneWave": @"speaker.wave.1.fill", @"volumeTwoWave": @"speaker.wave.2.fill", @"volumeOff": @"speaker.slash.fill",
            @"mic": @"mic", @"micActive": @"mic.fill", @"microphone": @"mic", @"speechBubble": @"quote.bubble", @"subtitles": @"captions.bubble", @"subtitlesActive": @"captions.bubble.fill", @"quote": @"quote.bubble",
            @"chevronLeft": @"chevron.left", @"chevronLeftAlt": @"chevron.left", @"chevronRight": @"chevron.right", @"chevronRightAlt": @"chevron.right", @"chevronUp": @"chevron.up", @"chevronUpAlt": @"chevron.up", @"chevronDown": @"chevron.down", @"chevronDownAlt": @"chevron.down",
            @"arrowLeft": @"chevron.left", @"arrowUp": @"arrow.up", @"arrowDown": @"arrow.down", @"arrowRight": @"arrow.right", @"sort": @"arrow.up.arrow.down", @"sortBy": @"arrow.up.arrow.down", @"arrowUpDown": @"arrow.up.arrow.down", @"sortUp": @"arrow.up", @"sortDown": @"arrow.down",
            @"listView": @"list.bullet", @"gridView": @"square.grid.2x2", @"gridViewActive": @"square.grid.2x2.fill", @"filter": @"line.3.horizontal.decrease", @"filterActive": @"line.3.horizontal.decrease", @"menu": @"line.3.horizontal", @"gripHorizontal": @"line.3.horizontal",
            @"pin": @"pin", @"pinActive": @"pin.fill", @"user": @"person", @"userActive": @"person.fill", @"userCircle": @"person.crop.circle", @"userCircleActive": @"person.crop.circle.fill", @"follow": @"person.badge.plus", @"followActive": @"person.fill.checkmark", @"group": @"person.2", @"groupActive": @"person.2.fill", @"groupSession": @"shareplay", @"invite": @"person.badge.plus",
            @"gears": @"gear", @"gearsActive": @"gear", @"notifications": @"bell", @"notificationsActive": @"bell.fill", @"notificationsOff": @"bell.slash", @"inbox": @"tray", @"messages": @"bubble.left", @"messagesActive": @"bubble.left.fill",
            @"edit": @"pencil", @"delete": @"trash", @"ban": @"hand.thumbsdown", @"banActive": @"hand.thumbsdown.fill", @"thumbsUp": @"hand.thumbsup", @"thumbsUpActive": @"hand.thumbsup.fill", @"thumbsDown": @"hand.thumbsdown", @"thumbsDownActive": @"hand.thumbsdown.fill", @"hidden": @"eye.slash", @"preview": @"eye",
            @"informationAlt": @"info.circle", @"informationAltActive": @"info.circle.fill", @"helpCircle": @"questionmark.circle", @"exclamationCircle": @"exclamationmark.circle", @"reportAbuse": @"exclamationmark.bubble", @"songCredits": @"info.circle",
            @"time": @"clock", @"timeActive": @"clock.fill", @"history": @"clock.arrow.circlepath", @"recentlyPlayed": @"clock", @"moon": @"moon", @"moonActive": @"moon.fill", @"events": @"calendar", @"eventsActive": @"calendar", @"addCalendar": @"calendar.badge.plus",
            @"folder": @"folder", @"folderActive": @"folder.fill", @"folderPlus": @"folder.badge.plus", @"locked": @"lock", @"lockedActive": @"lock.fill", @"unlocked": @"lock.open", @"public": @"globe", @"camera": @"camera", @"image": @"photo",
            @"bookmark": @"bookmark", @"bookmarkActive": @"bookmark.fill", @"star": @"star", @"lightning": @"bolt", @"enhance": @"sparkles", @"enhanceActive": @"sparkles", @"email": @"envelope", @"refresh": @"arrow.clockwise", @"replay": @"arrow.counterclockwise", @"fullscreen": @"arrow.up.left.and.arrow.down.right", @"tune": @"slider.horizontal.3", @"chartBar": @"chart.bar", @"insights": @"chart.bar", @"blend": @"circle.lefthalf.filled", @"gift": @"gift",
        };
    });
    return symbols[name];
}

// The name of what `view` shows, kept per icon: Spotify has one object for each.
static NSString *nameOf(UIView *view) {
    static ptrdiff_t at, inside;
    static Class wrapper;
    static NSCache<id, NSString *> *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Ivar icon = class_getInstanceVariable(objc_getClass("SPTEncoreIconView"), "icon"), held = class_getInstanceVariable(objc_getClass("SPTEncoreIcon"), "icon");
        wrapper = objc_getClass("SPTEncoreIcon");
        if (icon && held) at = ivar_getOffset(icon), inside = ivar_getOffset(held);
        else SGLog(@"icons: Spotify's icon is not where it was, its own stay");
        names = [NSCache new];
    });
    if (!at) return nil;
    void *icon = *(void **)((char *)(__bridge void *)view + at);
    if (!icon) return nil;
    NSValue *key = [NSValue valueWithPointer:icon];
    NSString *name = [names objectForKey:key];
    if (name) return name;
    id made = class_createInstance(wrapper, 0);
    *(void **)((char *)(__bridge void *)made + inside) = (void *)CFRetain(icon);   // given back as `made` goes
    name = [[made name] copy] ?: @"";
    CFRetain(icon);   // one more for good: the key is its address, which must not become another's
    [names setObject:name forKey:key];
    return name;
}

static CGImageRef pictureOf(NSString *symbol, CGSize pixels, CGFloat scale, UIColor *color) CF_RETURNS_NOT_RETAINED {
    static NSCache<NSString *, UIImage *> *made;
    if (!made) made = [NSCache new];
    CGFloat r = 1, g = 1, b = 1, a = 1;
    [color getRed:&r green:&g blue:&b alpha:&a];
    NSString *key = [NSString stringWithFormat:@"%@ %.0f %.0f %.1f %.3f %.3f %.3f %.3f", symbol, pixels.width, pixels.height, scale, r, g, b, a];
    UIImage *image = [made objectForKey:key];
    if (image) return image.CGImage;
    CGSize size = CGSizeMake(pixels.width / scale, pixels.height / scale);
    CGFloat side = MIN(size.width, size.height);
    UIImage *drawn = [UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:side * 0.76 weight:side < 18 ? UIImageSymbolWeightSemibold : UIImageSymbolWeightMedium]];
    if (!drawn) return NULL;
    CGFloat fit = MIN(1, MIN(size.width / drawn.size.width, size.height / drawn.size.height));
    CGRect into = CGRectMake((size.width - drawn.size.width * fit) / 2, (size.height - drawn.size.height * fit) / 2, drawn.size.width * fit, drawn.size.height * fit);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = scale;
    format.opaque = NO;
    UIImage *tinted = [drawn imageWithTintColor:[UIColor colorWithCGColor:color.CGColor] renderingMode:UIImageRenderingModeAlwaysOriginal];
    image = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) { [tinted drawInRect:into]; }];
    [made setObject:image forKey:key];
    return image.CGImage;
}

@interface SGRIconLayer : CALayer
@end

@implementation SGRIconLayer
- (void)setContents:(id)contents {
    SPTEncoreIconView *view = (SPTEncoreIconView *)self.delegate;
    if (contents && NSThread.isMainThread && [view isKindOfClass:objc_getClass("SPTEncoreIconView")] && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID()) {
        NSString *symbol = symbolNamed(nameOf(view));
        CGImageRef theirs = (__bridge CGImageRef)contents;
        if (symbol && self.bounds.size.width > 1) {
            BOOL active = [view isActive];
            UIColor *color = [view valueForKey:active ? @"activeForegroundColor" : @"foregroundColor"];
            CGSize pixels = CGSizeMake(CGImageGetWidth(theirs), CGImageGetHeight(theirs));
            CGImageRef ours = color ? pictureOf(symbol, pixels, MAX(1, pixels.width / self.bounds.size.width), [color resolvedColorWithTraitCollection:view.traitCollection]) : NULL;
            if (ours) contents = (__bridge id)ours;
        }
    }
    [super setContents:contents];
}
@end

%hook SPTEncoreIconView
%new(#@:)
+ (Class)layerClass { return SGRIconLayer.class; }
%end

#pragma mark - the star in lists

// A row's add button, a circled tick once the song is saved: the star the Music app has beside a favourite. Only in rows:
// an album's own button, in its header, stays a plus and a tick, as the Music app's is.
static const CGFloat kRow = 96;
static char kStarKey;

static void rowStar(UIButton *button) {
    if (objc_getAssociatedObject(button, &SGRAppleStarKey)) return;   // the player's (Player/PlayerApple.x)
    UIView *cell = button.superview;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class] && ![cell isKindOfClass:UITableViewCell.class]) cell = cell.superview;
    UIImageView *star = objc_getAssociatedObject(button, &kStarKey);
    if (!cell || cell.bounds.size.height > kRow) {
        star.alpha = 0;
        return;
    }
    if (!star) {
        star = [[UIImageView alloc] initWithFrame:button.bounds];
        star.contentMode = UIViewContentModeCenter;
        star.isAccessibilityElement = NO;
        objc_setAssociatedObject(button, &kStarKey, star, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (star.superview != button) [button addSubview:star];
    star.frame = button.bounds;
    star.alpha = 1;
    BOOL saved = button.isSelected;
    if (!star.image || star.tag != saved + 1) {
        star.tag = saved + 1;
        star.image = [UIImage systemImageNamed:SGRLikedSymbol(saved) withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightMedium]];
        star.tintColor = saved ? SGRAccent() : [UIColor colorWithWhite:1 alpha:0.5];
    }
    for (UIView *sub in button.subviews) if (sub != star && sub.alpha != 0) sub.alpha = 0;
}

%hook UIButton
- (void)layoutSubviews {
    %orig;
    if ([self.accessibilityIdentifier isEqualToString:@"Components.UI.AddToButton"]) rowStar(self);
}
- (void)setSelected:(BOOL)selected {
    %orig;
    if ([self.accessibilityIdentifier isEqualToString:@"Components.UI.AddToButton"]) rowStar(self);
}
%end

%ctor {
    if (!SGRMusicIcons()) return;
    %init;
    SGRequireClasses(@[@"SPTEncoreIconView", @"SPTEncoreIcon"]);
}
