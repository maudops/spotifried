#import "LucidTabs.h"
#import "SGRLucid.h"
#import <QuartzCore/QuartzCore.h>
#import <mach/mach.h>
#import <malloc/malloc.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRBridges.h"

static char kPageKey;

static void still(dispatch_block_t work) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    work();
    [CATransaction commit];
}

#pragma mark - the page

@interface SGRLucidPage : NSObject
@property (nonatomic, weak) UIViewController *owner;
@property (nonatomic, weak) UIView *host;
@property (nonatomic) CGFloat side;          // how far the content is moved in by the safe area
@property (nonatomic) NSInteger order;       // among the tabs
@property (nonatomic) BOOL own;              // it has a light of its own
- (void)lay;
- (void)light:(UIImage *)picture;
- (CGRect)rect;
- (NSArray<UIView *> *)parts;
@end

static NSHashTable<SGRLucidPage *> *sg_pages;

@implementation SGRLucidPage {
    UIView *_back, *_card;
    UIView *_front;              // its top darker, under the clock
    CAGradientLayer *_top;
    CALayer *_light;
    CAGradientLayer *_dim;
    UIImage *_picture;
    NSUInteger _asked;
}

- (instancetype)init {
    if (!(self = [super init])) return nil;
    _back = [UIView new];
    _back.userInteractionEnabled = NO;
    _back.accessibilityElementsHidden = YES;
    _card = [UIView new];
    _card.clipsToBounds = YES;
    _light = [CALayer layer];
    _light.contentsGravity = kCAGravityResizeAspectFill;
    _dim = [CAGradientLayer layer];
    _dim.colors = @[(id)[UIColor colorWithRed:0.04 green:0.04 blue:0.047 alpha:0.40].CGColor, (id)[UIColor colorWithRed:0.04 green:0.04 blue:0.047 alpha:0.60].CGColor];
    [_card.layer addSublayer:_light];
    [_card.layer addSublayer:_dim];
    [_back addSubview:_card];
    _front = [UIView new];
    _front.userInteractionEnabled = NO;
    _front.accessibilityElementsHidden = YES;
    _top = [CAGradientLayer layer];
    _top.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.5].CGColor, (id)[UIColor colorWithWhite:0 alpha:0].CGColor];
    [_front.layer addSublayer:_top];
    [self dress];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(dress) name:SGRLucidLookChanged object:nil];
    [center addObserver:self selector:@selector(song) name:SGRNowPlayingArtworkDidChangeNotification object:nil];
    if (!sg_pages) sg_pages = [NSHashTable weakObjectsHashTable];
    [sg_pages addObject:self];
    return self;
}

- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }

- (void)dress {
    if (_picture) {
        UIImage *picture = _picture;
        _picture = nil;
        [self light:picture];
    }
    if (self.host) [self lay];
}

- (CGRect)rect { return self.host.bounds; }

- (NSArray<UIView *> *)parts {
    NSMutableArray *parts = [NSMutableArray array];
    for (UIView *sub in self.host.subviews) if (![sub isKindOfClass:SGRAmbientView.class] && sub != _back) [parts addObject:sub];
    [parts insertObject:_card atIndex:0];
    return parts;
}

- (void)lay {
    UIView *host = self.host;
    if (!host.window || host.bounds.size.height < 300) return;
    UIView *ambient = nil;
    for (UIView *sub in host.subviews) if ([sub isKindOfClass:SGRAmbientView.class]) ambient = sub;
    NSUInteger at = ambient ? [host.subviews indexOfObject:ambient] + 1 : 0;
    if (_back.superview != host) [host insertSubview:_back atIndex:at];
    else if ([host.subviews indexOfObject:_back] != at) ambient ? [host insertSubview:_back aboveSubview:ambient] : [host sendSubviewToBack:_back];
    if (_front.superview != host) [host addSubview:_front];
    else if (host.subviews.lastObject != _front) [host bringSubviewToFront:_front];
    CGRect rect = [self rect];
    _back.frame = host.bounds;
    _card.frame = _front.frame = rect;
    CGFloat w = rect.size.width, top = host.window.safeAreaInsets.top + 16;
    still(^{
        self->_light.frame = self->_dim.frame = self->_card.bounds;
        self->_top.frame = CGRectMake(0, 0, w, top);
    });
    if (!_picture) [self song];
}

- (void)inset {
    UIViewController *owner = self.owner;
    if (!owner.viewIfLoaded.window) return;
    UIEdgeInsets extra = owner.additionalSafeAreaInsets;
    if (fabs(extra.left - self.side) < 0.5) return;
    owner.additionalSafeAreaInsets = UIEdgeInsetsMake(extra.top, self.side, extra.bottom, self.side);
}

- (void)song {
    if (self.own) return;
    UIImage *playing = SGRNowPlayingArtwork(NULL, NULL);
    if (playing) [self light:playing];
}

- (void)light:(UIImage *)picture {
    if (!picture || picture == _picture) return;
    BOOL first = !_light.contents;
    _picture = picture;
    NSUInteger asked = ++_asked;
    __weak SGRLucidPage *weakSelf = self;
    SGRLucidLight(picture, ^(UIImage *light) {
        SGRLucidPage *page = weakSelf;
        if (!page || asked != page->_asked) return;
        id was = page->_light.presentationLayer.contents ?: page->_light.contents;
        still(^{ page->_light.contents = (id)light.CGImage; });
        if (first || !was) return;
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"contents"];
        fade.fromValue = was;
        fade.toValue = (id)light.CGImage;
        fade.duration = 0.45;
        fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [page->_light addAnimation:fade forKey:@"light"];
    });
}
@end

static SGRLucidPage *pageAt(UIView *view) {
    for (SGRLucidPage *page in sg_pages) if (page.host && [view isDescendantOfView:page.host]) return page;
    return nil;
}

void SGRLucidPageLight(UIView *inside, UIImage *picture) {
    SGRLucidPage *page = pageAt(inside);
    if (!page || !picture) return;
    page.own = YES;
    [page light:picture];
}

static void arrived(SGRLucidPage *page);

static void card(UIViewController *owner, NSInteger order, NSString *hostClass, CGFloat side) {
    UIView *host = owner.viewIfLoaded;
    if (!host.window) return;
    SGRLucidPage *page = objc_getAssociatedObject(owner, &kPageKey);
    if (!page) {
        page = [SGRLucidPage new];
        page.owner = owner;
        page.order = order;
        page.side = side;
        objc_setAssociatedObject(owner, &kPageKey, page, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (hostClass) for (UIView *sub in host.subviews) if ([NSStringFromClass(sub.class) containsString:hostClass]) host = sub;
    page.host = host;
    [page inset];
    [page lay];
    arrived(page);
}

#pragma mark - another tab

@interface SGRLucidSlide : NSObject
@property (nonatomic, strong) UIView *still;
@property (nonatomic, weak) SGRLucidPage *from;
@end
@implementation SGRLucidSlide
@end

static SGRLucidSlide *sg_slide;
static CFTimeInterval sg_left;

// The first time a tab opens, Spotify lays a black page with three dots over it and fades that out. It is under the tabs'
// container, beside the page or above it.
static UIView *loader(UIView *page) {
    for (UIView *up = page; up && ![up isKindOfClass:UIWindow.class]; up = up.superview) {
        for (UIView *sub in up.subviews) if ([sub.accessibilityIdentifier isEqualToString:@"PageLoader.LoadingView"]) return sub;
    }
    return nil;
}

static UIView *loaderIn(UIView *view, int depth) {
    if (view.hidden) return nil;
    if ([view.accessibilityIdentifier isEqualToString:@"PageLoader.LoadingView"]) return view;
    if (depth) for (UIView *sub in view.subviews.reverseObjectEnumerator) {
        UIView *found = loaderIn(sub, depth - 1);
        if (found) return found;
    }
    return nil;
}

// Once, just ahead of Core Animation's own turn at the end of this pass.
static void beforeDrawn(void (^work)(void)) {
    CFRunLoopObserverRef last = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeWaiting | kCFRunLoopExit, NO, 1999000, ^(CFRunLoopObserverRef observer, CFRunLoopActivity activity) { work(); });
    CFRunLoopAddObserver(CFRunLoopGetMain(), last, kCFRunLoopCommonModes);
    CFRelease(last);
}

// The loaded page, without Spotify's fade from black: it slides in instead.
static void whole(UIView *host, UIView *black) {
    black.hidden = YES;
    for (UIView *up = host; up && ![up isKindOfClass:UIWindow.class]; up = up.superview) {
        [up.layer removeAnimationForKey:@"fadeIn"];   // Spotify's own name for it
        if (up.alpha < 1) up.alpha = 1;
    }
}

// Before this pass is drawn: where the next page is still loading, the one before stays in sight over the black.
static void cover(SGRLucidSlide *slide, UIView *window) {
    beforeDrawn(^{
        if (sg_slide != slide) return;
        UIView *black = loaderIn(window, 26);
        if (!black.superview) return;
        [black.superview addSubview:slide.still];
        SGTrace(@"lucid", @"tab: the next page loads, the one before stays");
        UIView *still = slide.still;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (sg_slide != slide) return;
            sg_slide = nil;
            [UIView animateWithDuration:0.2 animations:^{ still.alpha = 0; } completion:^(BOOL done) { [still removeFromSuperview]; }];
        });
    });
}

// The page a tab leaves, as it stands. Spotify's tab container tells its pages they go and come within one pass.
static void leaves(SGRLucidPage *page) {
    UIView *host = page.host;
    [sg_slide.still removeFromSuperview];
    sg_slide = nil;
    if (!host.window || UIAccessibilityIsReduceMotionEnabled()) return;
    if (page.owner.transitionCoordinator || page.owner.navigationController.transitionCoordinator) return;   // pushed or closed, not a tab
    UIViewController *front = page.owner.navigationController.topViewController;   // another page laid over it without moving
    if (front && front != page.owner && ![page.owner.view isDescendantOfView:front.viewIfLoaded]) return;
    CFTimeInterval began = CACurrentMediaTime();
    UIView *picture = [host snapshotViewAfterScreenUpdates:NO];
    if (!picture) return;
    CGRect rect = [page rect];
    SGRLucidSlide *slide = [SGRLucidSlide new];
    UIView *card = [[UIView alloc] initWithFrame:rect];
    card.clipsToBounds = YES;
    card.userInteractionEnabled = NO;
    picture.frame = CGRectMake(-rect.origin.x, -rect.origin.y, host.bounds.size.width, host.bounds.size.height);
    [card addSubview:picture];
    slide.still = card;
    slide.from = page;
    sg_slide = slide;
    sg_left = began;
    cover(slide, host.window);
    SGTrace(@"lucid", @"tab: the card kept in %.1f ms", (CACurrentMediaTime() - began) * 1000);
}

static CASpringAnimation *spring(CATransform3D from, CATransform3D to) {
    CASpringAnimation *move = [CASpringAnimation animationWithKeyPath:@"transform"];
    move.mass = 1;
    move.stiffness = 377;
    move.damping = 32;
    move.fromValue = [NSValue valueWithCATransform3D:from];
    move.toValue = [NSValue valueWithCATransform3D:to];
    move.duration = move.settlingDuration;
    return move;
}

static void arrived(SGRLucidPage *page) {
    SGRLucidSlide *slide = sg_slide;
    UIView *host = page.host;
    if (!slide || !page.owner || slide.from == page || !host.window || host.bounds.size.height < 300) return;
    sg_slide = nil;
    CFTimeInterval late = CACurrentMediaTime() - sg_left;
    SGTrace(@"lucid", @"tab: the next card %.0f ms after", late * 1000);
    if (late > 0.7) {
        [slide.still removeFromSuperview];
        return;
    }
    UIView *black = loader(host);
    if (black) {
        whole(host, black);
        beforeDrawn(^{ whole(host, black); });
        dispatch_async(dispatch_get_main_queue(), ^{ whole(host, black); });
    }
    NSInteger way = page.order > slide.from.order ? 1 : -1;
    CGRect rect = [page rect];
    CGPoint middle = CGPointMake(CGRectGetMidX(rect), CGRectGetMidY(rect));
    CGFloat far = rect.size.width * way;
    for (UIView *part in [page parts]) {
        if (!CATransform3DIsIdentity(part.layer.transform)) continue;
        [part.layer addAnimation:spring(CATransform3DMakeTranslation(far, 0, 0), CATransform3DIdentity) forKey:@"sgr.tab"];
    }
    UIView *old = slide.still;
    [host addSubview:old];
    old.center = middle;
    CATransform3D gone = CATransform3DMakeTranslation(-far, 0, 0);
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{ [old removeFromSuperview]; }];
    [old.layer addAnimation:spring(CATransform3DIdentity, gone) forKey:@"sgr.tab"];
    still(^{ old.layer.transform = gone; });
    [CATransaction commit];
}

#pragma mark - what a tile opens

// A tile's view holds what it was made with, its address among it, a few boxes in (read 2026-12-19 on 9.1.90: +408 +16 +16
// +24). Copied by the kernel, so an address that is none is a refusal and not a crash.
static BOOL peek(uintptr_t at, void *into, size_t size) {
    vm_size_t got = 0;
    return vm_read_overwrite(mach_task_self(), at, size, (vm_address_t)into, &got) == KERN_SUCCESS && got == size;
}

static BOOL playable(const char *text) {
    for (NSString *kind in @[@"spotify:playlist:", @"spotify:album:", @"spotify:artist:", @"spotify:show:", @"spotify:station:"]) if (!strncmp(text, kind.UTF8String, kind.length)) return YES;
    return !strncmp(text, "spotify:user:", 13) && strstr(text, ":collection");
}

static NSString *seek(uintptr_t object, int depth, NSMutableSet *seen) {
    size_t size = MIN(malloc_size((void *)object), 2048);
    if (!size || seen.count > 1500 || [seen containsObject:@(object)]) return nil;
    [seen addObject:@(object)];
    uint8_t bytes[2048];
    if (!peek(object, bytes, size)) return nil;
    for (size_t o = 0; o + 8 <= size; o += 8) {
        uintptr_t word = *(uintptr_t *)(bytes + o) & 0x00FFFFFFFFFFFFFF;
        if (word < 0x100000000 || (word & 7)) continue;
        char text[128] = {0};
        if (peek(word + 32, text, 127) && !strncmp(text, "spotify:", 8)) {
            if (playable(text)) return @(text);
            continue;
        }
        NSString *found = depth && malloc_size((void *)word) ? seek(word, depth - 1, seen) : nil;
        if (found) return found;
    }
    return nil;
}

NSString *SGRLucidAddress(UIView *tile) {
    UIView *up = tile;
    for (int i = 0; i < 8 && up && ![up isKindOfClass:UICollectionView.class]; i++, up = up.superview) {
        NSString *name = NSStringFromClass(object_getClass(up));
        BOOL cell = [name containsString:@"YourLibrarySwipeableCollectionViewCellContainer"];
        if (!cell && ![name containsString:@"ElementView"]) continue;
        NSString *found = seek((uintptr_t)(__bridge void *)up, cell ? 5 : 3, [NSMutableSet set]);
        if (found) return found;
    }
    return nil;
}

@interface SPTPlayerContext : NSObject
+ (instancetype)contextForURI:(NSURL *)uri;
@end

static NSString *lastPart(NSString *uri) { return [uri componentsSeparatedByString:@":"].lastObject; }

BOOL SGRLucidPlays(NSString *address) {
    SPTPlayerState *state = SGPlayerState();
    NSString *from = SGURIString([(id)state contextURI]);
    return address.length && state.isPlaying && !state.isPaused && [lastPart(from) isEqualToString:lastPart(address)];
}

void SGRLucidPlay(NSString *address) {
    if (!address.length) return;
    id player = SGKaraokePlayer();
    Class contexts = NSClassFromString(@"SPTPlayerContext");
    BOOL dry = [NSUserDefaults.standardUserDefaults boolForKey:@"sgr.lucid.dry"];
    SGTrace(@"lucid", @"tab play: %@%@, player %@", address, dry ? @" (dry)" : @"", [player class]);
    BOOL here = [lastPart(SGURIString([(id)SGPlayerState() contextURI])) isEqualToString:lastPart(address)];
    SEL play = NSSelectorFromString(@"playContext:options:"), pause = NSSelectorFromString(@"pause:"), resume = NSSelectorFromString(@"resume:");
    if (here && [player respondsToSelector:pause] && [player respondsToSelector:resume]) {
        if (!dry) ((id (*)(id, SEL, id))objc_msgSend)(player, SGRLucidPlays(address) ? pause : resume, nil);
        return;
    }
    id context = [contexts respondsToSelector:@selector(contextForURI:)] ? [contexts contextForURI:[NSURL URLWithString:address]] : nil;
    if (!context || ![player respondsToSelector:play]) {
        SGLog(@"lucid: cannot play %@ (context %@, player %@)", address, context, [player class]);
        return;
    }
    if (!dry) ((id (*)(id, SEL, id, id))objc_msgSend)(player, play, context, nil);
}

#pragma mark - the pages

static void goes(UIViewController *owner) {
    SGRLucidPage *page = objc_getAssociatedObject(owner, &kPageKey);
    if (page) leaves(page);
}
static void comes(UIViewController *owner) {
    SGRLucidPage *page = objc_getAssociatedObject(owner, &kPageKey);
    if (page) arrived(page);
}

%hook _TtC16Home_EvoPageImpl33EvoLoadableResourceViewController
- (void)viewDidLayoutSubviews {
    %orig;
    card((UIViewController *)self, 0, nil, 8);
}
- (void)viewWillDisappear:(BOOL)animated {
    goes((UIViewController *)self);
    %orig;
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    comes((UIViewController *)self);
}
%end

%hook _TtC21Browse_BrowsePageImpl24BrowsePageViewController
- (void)viewDidLayoutSubviews {
    %orig;
    card((UIViewController *)self, 1, nil, 8);
}
- (void)viewWillDisappear:(BOOL)animated {
    goes((UIViewController *)self);
    %orig;
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    comes((UIViewController *)self);
}
%end

%hook _TtC28YourLibrary_YourLibraryXImpl25YourLibraryViewController
- (void)viewDidLayoutSubviews {
    %orig;
    card((UIViewController *)self, 2, @"YourLibraryView", 8);
}
- (void)viewWillDisappear:(BOOL)animated {
    goes((UIViewController *)self);
    %orig;
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    comes((UIViewController *)self);
}
%end

%ctor {
    if (!SGRLucidTheme()) return;
    %init;
}
