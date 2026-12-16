// Apple Music's player (Kit/SGRApple.h): a small handle at the top in place of the close button and the "Playing from"
// line, and a star and ⋯ as small round buttons beside the title. Shuffle and repeat leave the row of controls for the
// ⋯ menu (PlayerMenu.x), as that row is previous, play and next in the Music app.
//
// Nothing is taken out of Spotify's stacks: the star is drawn in its add button, which keeps its touch, and the ⋯ fires
// Spotify's own, gone from sight in the header. Tree of 2026-12-10: the header's row {12, 0, 366, 48} in a 48pt unit, the
// title row's add button 48x48 at its end.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Player.h"

static const CGFloat kRound = 32, kBetween = 12;
static char kHandleKey, kMoreKey, kTheirMoreKey, kCloseKey, kTitleKey, kAddKey, kShuffleKey, kRepeatKey, kBanKey;
const char SGRAppleStarKey;
static __weak UIView *sg_theirMore, *sg_titleHost;

// The view the row's stack arranges around `view`.
static UIView *arranged(UIView *view) {
    while (view && ![view.superview isKindOfClass:UIStackView.class]) view = view.superview;
    return view;
}

static void fadeOut(UIView *view) {   // out of sight, and nothing more: it is still fired
    if (view.alpha != 0) view.alpha = 0;
    if (view.userInteractionEnabled) view.userInteractionEnabled = NO;
    view.accessibilityElementsHidden = YES;
}

#pragma mark - the header

void SGRPlayerAppleHeader(UIView *host) {
    UIView *close = SGRFindByIdentifier(host, @"now-playing-minimize-button", &kCloseKey);
    UIView *more = SGRFindByIdentifier(host, @"Context menu", &kTheirMoreKey);
    if (!close) return;   // a handle that closes nothing is worse than Spotify's header
    fadeOut(close.superview);   // what each stands in: Spotify sets the buttons' own alpha again (a pause brought the ⋯ back)
    fadeOut(SGRFindByIdentifier(host, @"now-playing-navigation-unit-title-label", &kTitleKey));
    if (more) {
        fadeOut(more.superview);
        BOOL first = sg_theirMore != more;
        sg_theirMore = more;
        if (first) [sg_titleHost setNeedsLayout];   // laid out before this row, it had no ⋯ to fire
    }
    SGRGlyphButton *handle = objc_getAssociatedObject(host, &kHandleKey);
    if (!handle) {
        handle = [SGRGlyphButton buttonWithSymbol:@"minus" pointSize:1 title:close.accessibilityLabel ?: @"Close"];
        handle.glyph.hidden = YES;
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(42, 7, 36, 5)];
        bar.backgroundColor = [UIColor colorWithWhite:1 alpha:0.5];
        bar.layer.cornerRadius = 2.5;
        bar.userInteractionEnabled = NO;
        [handle addSubview:bar];
        __weak UIView *weakHost = host;
        handle.onTap = ^{ SGRActivate(SGRFindByIdentifier(weakHost, @"now-playing-minimize-button", &kCloseKey)); };
        objc_setAssociatedObject(host, &kHandleKey, handle, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (handle.superview != host) [host addSubview:handle];
    [host bringSubviewToFront:handle];
    handle.frame = CGRectMake(round(host.bounds.size.width / 2) - 60, 0, 120, 44);
}

#pragma mark - the title row

static UIView *plateIn(UIView *button) {
    UIView *plate = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRound, kRound)];
    plate.backgroundColor = [UIColor colorWithWhite:1 alpha:0.16];
    plate.layer.cornerRadius = kRound / 2;
    plate.userInteractionEnabled = NO;
    [button insertSubview:plate atIndex:0];
    return plate;
}

// The star over the add button's own drawing: filled in the accent once the song is saved somewhere.
static void star(UIButton *button) {
    SGRGlyphView *glyph = objc_getAssociatedObject(button, &SGRAppleStarKey);
    if (!glyph) return;
    for (UIView *sub in button.subviews) if (sub != glyph && sub != glyph.superview && sub.alpha != 0) sub.alpha = 0;
    UIView *plate = glyph.superview;
    plate.alpha = 1;
    if (plate.superview != button) [button addSubview:plate];
    plate.center = CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds));
    NSString *symbol = button.isSelected ? @"star.fill" : @"star";
    if (![glyph.symbol isEqualToString:symbol]) [glyph setSymbol:symbol animated:NO];
    UIColor *color = button.isSelected ? SGRAccent() : UIColor.whiteColor;
    if (![glyph.tintColor isEqual:color]) glyph.tintColor = color;
}

static void titleRow(UIView *host) {
    UIButton *add = (UIButton *)SGRFindByIdentifier(host, @"Components.UI.AddToButton", &kAddKey);
    sg_titleHost = host;
    if (!sg_theirMore) return;
    SGRPlayerVanish(SGRFindByIdentifier(host, @"feedback_headunit_right_ban_button_accessibility_identifier", &kBanKey).superview);
    SGRGlyphButton *more = objc_getAssociatedObject(host, &kMoreKey);
    if (!more) {
        more = [SGRGlyphButton buttonWithSymbol:@"ellipsis" pointSize:14 title:sg_theirMore.accessibilityLabel ?: @"More"];
        plateIn(more);
        __weak SGRGlyphButton *weakMore = more;
        more.onTap = ^{
            SGRPlayerMenuComesFrom(weakMore);
            SGRActivate(sg_theirMore);
            SGRPlayerMenuComesFrom(weakMore);   // firing Spotify's may have said it was from there
        };
        objc_setAssociatedObject(host, &kMoreKey, more, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (more.superview != host) [host addSubview:more];
    CGFloat right = host.bounds.size.width - 24, middle = CGRectGetMidY(host.bounds);
    more.frame = CGRectMake(right - kRound, round(middle - kRound / 2), kRound, kRound);
    UIView *holder = [add isKindOfClass:UIButton.class] ? arranged(add) : nil;
    if (!holder) return;
    if (!objc_getAssociatedObject(add, &SGRAppleStarKey)) {
        SGRGlyphView *glyph = [[SGRGlyphView alloc] initWithSymbol:@"star" pointSize:14 weight:UIImageSymbolWeightSemibold];
        glyph.contentMode = UIViewContentModeCenter;
        glyph.frame = CGRectMake(0, 0, kRound, kRound);
        [plateIn(add) addSubview:glyph];
        objc_setAssociatedObject(add, &SGRAppleStarKey, glyph, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    star(add);
    CGFloat at = [holder.superview convertPoint:holder.center toView:host].x;   // the centre is free of the transform
    CGAffineTransform beside = CGAffineTransformMakeTranslation(round(right - kRound * 1.5 - kBetween - at), 0);
    if (!CGAffineTransformEqualToTransform(holder.transform, beside)) holder.transform = beside;
}

%hook _TtC20NowPlaying_ModesImpl23InformationElementsUnit
- (void)viewDidLayoutSubviews {
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (host) {
        [SGRowIn(host) layoutIfNeeded];
        titleRow(host);
    }
    %orig;   // PlayerLyrics.x measures the title against the star
    // The row can be laid out again after this without the unit hearing of it; the star stood 60 pt too far left.
    __weak UIView *weakHost = host;
    dispatch_async(dispatch_get_main_queue(), ^{ if (weakHost) titleRow(weakHost); });
}
%end

// An empty mask with the alpha: Spotify sets the alpha again with the button's state (the phone, 2026-12-10).
static void drop(UIView *host, NSString *identifier, const void *key) {
    UIView *button = SGRFindByIdentifier(host, identifier, key);
    if (!button) return;
    SGRPlayerVanish(button);
    if (!button.layer.mask) button.layer.mask = [CALayer layer];
    button.superview.userInteractionEnabled = NO;
}

%hook _TtC20NowPlaying_ModesImpl28PlaybackControlsElementsUnit
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *host = ((UIViewController *)self).viewIfLoaded;
    if (!host) return;
    __weak UIView *weakHost = host;
    void (^both)(void) = ^{
        drop(weakHost, @"Components.UI.ShuffleButton", &kShuffleKey);
        drop(weakHost, @"Nowplaying-RepeatButton", &kRepeatKey);
    };
    both();
    dispatch_async(dispatch_get_main_queue(), both);   // the buttons may come into the row after the unit's pass
}
%end

%hook UIButton
- (void)layoutSubviews {
    %orig;
    star((UIButton *)self);
}
- (void)setSelected:(BOOL)selected {
    %orig;
    star((UIButton *)self);
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRAppleTheme()) return;
    %init;
}
