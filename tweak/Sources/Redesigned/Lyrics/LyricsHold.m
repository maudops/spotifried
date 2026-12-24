// LyricsHold.h says what it is. A long press of its own, not a UIContextMenuInteraction: that one let the hold through as a
// tap, and the lyrics opened (on the Mac, 2026-12-19).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGSmooth.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Player/SGRPlayerMenu.h"
#import "Shared/AudioEffects/AudioEffects.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsSources/LyricsSources.h"
#import "LyricsHold.h"

static const NSInteger kStep = 50;   // ms
static NSString *const kSource = @"hold.source", *const kOffset = @"hold.offset", *const kSing = @"hold.sing";

static BOOL sings(void) { return SGDSPSwitch(SGKeyDSP) && SGDSPSwitch(SGKeyDSPVocals); }
static UIImage *symbol(NSString *name) { return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium]]; }
static NSString *offsetText(NSInteger ms) { return ms ? [NSString stringWithFormat:@"%+.2f s", ms / 1000.0] : @"In time"; }

@interface SGRLyricsHold : NSObject <UIGestureRecognizerDelegate>
@end

@implementation SGRLyricsHold {
    UIControl *_behind;
    SGRPlayerMenuCard *_card;
    __weak UIView *_button;
}

- (SGRPlayerMenuItem *)step:(NSInteger)by title:(NSString *)title symbol:(NSString *)name track:(NSString *)track {
    __weak SGRLyricsHold *weakSelf = self;
    return [SGRPlayerMenuItem itemWithTitle:title image:symbol(name) action:^{
        NSInteger now = SGKaraokeSongOffsetMs(track) + by;
        SGKaraokeSetSongOffsetMs(track, now);
        SGRLyricsHold *hold = weakSelf;
        if (hold) [hold->_card update:kOffset with:^(SGRPlayerMenuItem *item) { item.face = offsetText(now); item.on = now != 0; }];
    }];
}

- (NSArray<SGRPlayerMenuSection *> *)sectionsFor:(NSString *)track {
    __weak SGRLyricsHold *weakSelf = self;
    void (^say)(NSString *, NSString *) = ^(NSString *key, NSString *words) {
        SGRLyricsHold *hold = weakSelf;
        if (hold) [hold->_card setSubtitle:words forKey:key];
    };
    NSInteger offset = SGKaraokeSongOffsetMs(track);
    SGRPlayerMenuItem *middle = [SGRPlayerMenuItem itemWithTitle:@"Timing" image:nil action:^{
        SGKaraokeSetSongOffsetMs(track, 0);
        SGRLyricsHold *hold = weakSelf;
        if (hold) [hold->_card update:kOffset with:^(SGRPlayerMenuItem *item) { item.face = offsetText(0); item.on = NO; }];
    }];
    middle.key = kOffset;
    middle.face = offsetText(offset);
    middle.on = offset != 0;
    SGRPlayerMenuSection *timing = [SGRPlayerMenuSection sectionWithItems:@[[self step:-kStep title:@"Earlier" symbol:@"minus" track:track], middle,
                                                                            [self step:kStep title:@"Later" symbol:@"plus" track:track]] tiles:NO];
    timing.toggles = YES;

    SGRPlayerMenuItem *source = [SGRPlayerMenuItem itemWithTitle:@"Source" image:symbol(@"text.quote") action:nil];
    NSString *chosen = SGLyricsProviderForTrack(track);
    source.key = kSource;
    source.subtitle = SGLyricsProviderFor(chosen).name ?: @"Automatic";
    NSMutableArray<SGRPlayerMenuItem *> *choices = [NSMutableArray array];
    void (^offer)(NSString *, NSString *) = ^(NSString *name, NSString *key) {
        SGRPlayerMenuItem *choice = [SGRPlayerMenuItem itemWithTitle:name image:nil action:^{
            SGKaraokeSetProviderForTrack(track, key);
            SGRPlayerLyricsChanged();
            say(kSource, name);
        }];
        choice.key = [@"hold.source." stringByAppendingString:key ?: @"automatic"];
        choice.choice = YES;
        choice.on = key ? [key isEqualToString:chosen] : !chosen;
        [choices addObject:choice];
    };
    offer(@"Automatic", nil);
    for (SGLyricsProvider *provider in SGLyricsAllProviders()) offer(provider.name, provider.key);
    source.children = choices;

    SGRPlayerMenuItem *sing = [SGRPlayerMenuItem itemWithTitle:@"Sing Along" image:symbol(@"music.mic") action:^{
        BOOL on = !sings();
        if (on) SGDSPSetSwitch(SGKeyDSP, YES);
        SGDSPSetSwitch(SGKeyDSPVocals, on);
        say(kSing, on ? @"On" : @"Off");
    }];
    sing.key = kSing;
    sing.subtitle = sings() ? @"On" : @"Off";
    return @[timing, [SGRPlayerMenuSection sectionWithItems:@[source, sing] tiles:NO]];
}

// Over the button when it is low on the page, under it when it is high; a drawn theme's as wide as its other menus.
- (void)place {
    UIView *host = _card.superview, *button = _button;
    if (!host) return;
    CGRect from = button.window ? [button convertRect:button.bounds toView:host] : CGRectMake(host.bounds.size.width / 2, host.bounds.size.height - 80, 0, 0);
    CGFloat wide = SGRDeckTheme() ? host.bounds.size.width - 24 : MIN(SGRPlayerMenuWidth, host.bounds.size.width - 2 * SGRSideMargin);
    CGFloat least = host.safeAreaInsets.top + 12, most = host.bounds.size.height - MAX(host.safeAreaInsets.bottom, 12);
    BOOL over = CGRectGetMidY(from) > host.bounds.size.height / 2;
    _card.maxHeight = MAX(120, over ? CGRectGetMinY(from) - 8 - least : most - CGRectGetMaxY(from) - 8);
    if (fabs(_card.bounds.size.width - wide) > 0.5) _card.bounds = CGRectMake(0, 0, wide, _card.bounds.size.height);
    CGFloat tall = MIN(_card.preferredHeight, _card.maxHeight), edge = (host.bounds.size.width - wide) / 2;
    CGFloat x = MAX(MIN(edge, SGRSideMargin), MIN(host.bounds.size.width - wide - MIN(edge, SGRSideMargin), CGRectGetMidX(from) - wide / 2));
    _card.bounds = CGRectMake(0, 0, wide, tall);
    _card.center = CGPointMake(x + wide / 2, over ? CGRectGetMinY(from) - 8 - tall / 2 : CGRectGetMaxY(from) + 8 + tall / 2);
}

- (void)open {
    UIView *button = _button;
    UIWindow *host = button.window;
    NSString *track = SGKaraokePlayingTrack();
    if (_card || !host || !track.length) return;
    _behind = [[UIControl alloc] initWithFrame:host.bounds];
    _behind.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _behind.backgroundColor = [UIColor colorWithWhite:0 alpha:0.28];
    _behind.alpha = 0;
    [_behind addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchDown];
    _card = [[SGRPlayerMenuCard alloc] initWithFrame:CGRectZero];
    _card.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _card.accessibilityViewIsModal = YES;
    __weak SGRLyricsHold *weakSelf = self;
    _card.sizeChanged = ^(SGRPlayerMenuCard *card) { [weakSelf place]; };
    _card.onEscape = ^{ [weakSelf close]; };
    [_card showSections:[self sectionsFor:track]];
    [host addSubview:_behind];
    [host addSubview:_card];
    [self place];
    [_card layoutIfNeeded];
    SGSmooth(0.6, @"lyrics hold");
    [UIView animateWithDuration:0.2 animations:^{ self->_behind.alpha = 1; }];
    [_card growFrom:[button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds)) toView:_card]];
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _card);
}

- (void)close {
    UIControl *behind = _behind;
    SGRPlayerMenuCard *card = _card;
    if (!card) return;
    _behind = nil;
    _card = nil;
    SGSmooth(0.4, @"lyrics hold away");
    behind.userInteractionEnabled = card.userInteractionEnabled = NO;
    [UIView animateWithDuration:0.22 animations:^{ behind.alpha = 0; } completion:^(BOOL finished) { [behind removeFromSuperview]; }];
    [card shrinkAway:^{ [card removeFromSuperview]; }];
}

- (void)held:(UILongPressGestureRecognizer *)press {
    if (press.state != UIGestureRecognizerStateBegan) return;
    UIImpactFeedbackGenerator *tick = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [tick impactOccurred];
    [self open];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)press shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }

- (instancetype)initOn:(UIView *)button {
    if (!(self = [super init])) return nil;
    _button = button;
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)];
    press.minimumPressDuration = 0.35;
    press.delegate = self;
    [button addGestureRecognizer:press];
    return self;
}
@end

void SGRLyricsHoldOn(UIView *button) {
    static char kKey;
    if (!button || objc_getAssociatedObject(button, &kKey)) return;
    objc_setAssociatedObject(button, &kKey, [[SGRLyricsHold alloc] initOn:button], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
