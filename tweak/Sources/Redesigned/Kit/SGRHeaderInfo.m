#import "Redesigned/Kit/SGRMusicIcons.h"
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "SGRHeaderInfo.h"
#import "SGRActionRow.h"
#import "SGRCovers.h"
#import "SGRRestyle.h"
#import "SGRTerm.h"
#import "SGRTokens.h"
#import "Redesigned/Lucid/SGRLucid.h"

const CGFloat SGRHeaderInfoBottom = 14;
const CGFloat SGRHeaderInfoTitleRise = 56;

// The text kSide in from the edges; Play at least kPlayWidth wide, the Music app's; the gaps between.
static const CGFloat kSide = 20, kPlayWidth = 148, kRowSpacing = 16, kRowAbove = 16, kAboutAbove = 14;
static const CGFloat kLogoWidthShare = 0.8, kLogoMaxHeight = 64;
// The card under the row: the gap above it and the widest it goes.
static const CGFloat kCardAbove = 20, kCardMaxWidth = 440;

static BOOL deckOn(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ on = [SGStyleLaunchValue(@"PageCover", @"-sg-artwork").firstObject isEqualToString:@"square"]; });
    return on;
}

// The window's measures: its margin on the screen, the space inside it, the title bar and the row of keys; the cover is
// kDeckCover of the width, and gone where less than kDeckLeast is left for it (Liked Songs' short header).
static const CGFloat kDeckMargin = 8, kDeckPad = 8, kDeckBar = 20, kDeckKeys = 44, kDeckCover = 0.54, kDeckLeast = 96;
static const CGFloat kDeckShortDisplay = 60, kPageButtons = 44 + 8;   // under the page's back button and ⋯

@implementation SGRDeckBar {
    UILabel *_name;
    NSMutableArray<CALayer *> *_grooves;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = @"SGR.Header.Bar";
    self.accessibilityElementsHidden = YES;
    _name = [UILabel new];
    _name.text = @"SPOTIFRIED";
    [self addSubview:_name];
    _grooves = [NSMutableArray array];
    UIColor *ink = SGStyleLaunchColor(@"HeaderBar", @"border-color") ?: SGRTertiary();
    for (int i = 0; i < 6; i++) {
        CALayer *groove = [CALayer layer];
        groove.backgroundColor = ink.CGColor;
        [self.layer addSublayer:groove];
        [_grooves addObject:groove];
    }
    return self;
}
- (NSString *)name { return _name.text; }
- (void)setName:(NSString *)name {
    _name.text = name;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    CGSize word = [_name sizeThatFits:size];
    word.width = MIN(word.width, size.width - 12);   // a long name ends in "…"
    _name.frame = CGRectMake(round((size.width - word.width) / 2), round((size.height - word.height) / 2), ceil(word.width), ceil(word.height));
    CGFloat run = MAX(0, CGRectGetMinX(_name.frame) - 8 - 6);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (int i = 0; i < 6; i++) {
        _grooves[i].frame = CGRectMake(i < 3 ? 6 : size.width - 6 - run, round(size.height / 2) - 5 + 4 * (i % 3), run, 1);
    }
    [CATransaction commit];
}
@end

static UILabel *infoLabel(UIView *parent, UIFont *font, UIColor *color, NSInteger lines, NSTextAlignment alignment) {
    UILabel *label = [UILabel new];
    label.font = font;
    label.textColor = color;
    label.numberOfLines = lines;
    label.textAlignment = alignment;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.hidden = YES;
    [parent addSubview:label];
    return label;
}

static BOOL setText(UILabel *label, NSString *element, NSString *text) {
    text = SGStyleLaunchTransform(element, text);
    if ([label.text ?: @"" isEqualToString:text ?: @""]) return NO;
    label.text = text;
    label.hidden = text.length == 0;
    return YES;
}

@implementation SGRHeaderInfo {
    UILabel *_title, *_creator, *_length, *_about;
    UIView *_panel, *_display, *_meter;
    SGRDeckBar *_bar;
    UIImageView *_cover;
    CGFloat _room;
    UIImageView *_logo;
    UIImage *_titleImage;
    UIView *_card;
    SGRMirrorButton *_shuffle, *_trailing;
    SGRPlayCapsule *_play;
    UIScrollView *_albumControls;
    SGRMirrorButton *_albumDownload;
    __weak UIView *_creatorLink;
    NSUInteger _playerRefreshGeneration;
    SGRTermCanvas *_term;
    SGRTermArt *_termArt;
    CGRect _termPane;
    UIImageView *_beside;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    if (SGRTermTheme()) {
        _term = [SGRTermCanvas new];
        __weak SGRHeaderInfo *weakSelf = self;
        _term.draw = ^(CGSize size) { [weakSelf sgr_drawTerm]; };
        _termArt = [SGRTermArt new];
        [self addSubview:_term];
        [self addSubview:_termArt];
    } else if (deckOn()) {
        _panel = [UIView new];
        _panel.accessibilityIdentifier = @"SGR.Header.Panel";
        _bar = [SGRDeckBar new];
        _display = [UIView new];
        _display.accessibilityIdentifier = @"SGR.Header.Display";
        _meter = SGComponentsMeter(SGStyleLaunchColor(@"HeaderDisplay", @"color") ?: SGRPrimary(), 14);
        for (UIView *part in @[_panel, _bar, _display, _meter]) {
            part.userInteractionEnabled = NO;
            [self addSubview:part];
        }
    }
    _title = infoLabel(self, SGRFont(UIFontTextStyleTitle2, UIFontWeightBold, UIContentSizeCategoryExtraLarge),
                       SGRPrimary(), 2, NSTextAlignmentCenter);
    _title.accessibilityTraits = UIAccessibilityTraitHeader;
    _creator = infoLabel(self, SGRFont(UIFontTextStyleBody, UIFontWeightRegular, UIContentSizeCategoryExtraLarge),
                         SGRSecondary(), 1, NSTextAlignmentCenter);
    _length = infoLabel(self, SGRFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryExtraLarge),
                        SGRTertiary(), 1, NSTextAlignmentCenter);
    _about = infoLabel(self, SGRFont(UIFontTextStyleFootnote, UIFontWeightRegular, UIContentSizeCategoryExtraLarge),
                       SGRSecondary(), 2, NSTextAlignmentNatural);

    if (deckOn()) for (UILabel *label in @[_title, _creator, _length]) label.textAlignment = NSTextAlignmentNatural;
    _title.accessibilityIdentifier = @"SGR.Header.Title";
    for (UILabel *label in @[_creator, _length, _about]) label.accessibilityIdentifier = @"SGR.Header.Detail";

    _shuffle = [[SGRMirrorButton alloc] initWithFrame:CGRectZero];
    _shuffle.fallbackGlyph = [UIImage systemImageNamed:@"shuffle"];
    _shuffle.termGlyph = SGRTermShuffle;
    _shuffle.glyphColor = SGRPrimary();
    _shuffle.onGlyphColor = SGRAccent();
    _play = [[SGRPlayCapsule alloc] initWithFrame:CGRectZero];
    _play.fillColor = UIColor.whiteColor;
    _trailing = [[SGRMirrorButton alloc] initWithFrame:CGRectZero];
    for (UIView *button in @[_shuffle, _play, _trailing]) {
        button.hidden = YES;
        [self addSubview:button];
    }
    if (SGRLucidTheme()) {
        for (UILabel *label in @[_title, _creator, _length]) label.textAlignment = NSTextAlignmentNatural;
        _title.accessibilityIdentifier = nil;
        _title.adjustsFontSizeToFitWidth = YES;
        _title.minimumScaleFactor = 0.6;
        _shuffle.plain = _trailing.plain = YES;
        _play.round = YES;
        [self sgr_dressLucid];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sgr_dressLucid) name:SGRLucidLookChanged object:nil];
    }
    SGAddPlayerStateObserver(self);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(applicationDidBecomeActive:)
                                               name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

// Lucid's: the words from the left, large, and under them the keys bare with Play in a ring at the far end.
static const CGFloat kLucidSide = 16, kLucidPlay = 50;
- (void)sgr_dressLucid {
    BOOL solid = SGRLucidNow()->key == SGRLucidKeySolid;
    [self sgr_sizeLucid];
    _play.bare = SGRLucidNow()->key == SGRLucidKeyBare;
    _creator.font = SGRLucidFont(15, UIFontWeightMedium);
    _length.font = SGRLucidFont(14, UIFontWeightMedium);
    _length.textColor = SGRSecondary();
    _play.fillColor = solid ? UIColor.whiteColor : nil;
    _play.contentColor = solid ? [UIColor colorWithWhite:0.07 alpha:1] : UIColor.whiteColor;
    if (_play.source) [_play feedFrom:_play.source];
    [_play setNeedsLayout];
    [self setNeedsLayout];
}

static const CGFloat kBeside = 148;

// A short name is as large as a name can be, a long one still stands in two lines.
- (void)sgr_sizeLucid {
    NSUInteger said = _title.text.length;
    CGFloat size = _beside ? (said < 8 ? 46 : said < 18 ? 32 : 25) : self.heart ? 34 : said < 10 ? 62 : said < 20 ? 44 : 34;
    UIFont *font = SGRLucidTitleFont(size);
    if (![_title.font isEqual:font]) _title.font = font;
    NSInteger lines = _beside ? 3 : 2;
    if (_title.numberOfLines != lines) _title.numberOfLines = lines;
}

- (void)showBeside:(UIImage *)cover {
    if (!cover && !_beside) return;
    if (!cover) {
        [_beside removeFromSuperview];
        _beside = nil;
        [self sgr_sizeLucid];
        [self setNeedsLayout];
        return;
    }
    if (!_beside) {
        _beside = [UIImageView new];
        _beside.contentMode = UIViewContentModeScaleAspectFill;
        _beside.clipsToBounds = YES;
        _beside.layer.cornerRadius = 10;
        _beside.layer.cornerCurve = kCACornerCurveContinuous;
        [self insertSubview:_beside atIndex:0];
        [self sgr_sizeLucid];
        [self setNeedsLayout];
    }
    if (_beside.image != cover) _beside.image = cover;
}

- (void)sgr_layLucid {
    [self sgr_sizeLucid];
    CGFloat width = self.bounds.size.width, text = MAX(0, width - 2 * kLucidSide);
    CGFloat y = round(self.bounds.size.height - SGRHeaderInfoBottom - [self contentHeightForWidth:width] - [self cardBlockForWidth:width]);
    UILabel *previous = nil;
    CGFloat left = kLucidSide, foot = 0;
    if (_beside) {   // the words stand at the cover's foot
        _beside.frame = CGRectMake(kLucidSide, y, kBeside, kBeside);
        left = CGRectGetMaxX(_beside.frame) + 16;
        text = MAX(0, width - left - kLucidSide);
        foot = y + kBeside;
        CGFloat tall = 0;
        for (UILabel *label in @[_title, _creator, _length]) if (!label.hidden) tall += ceil([self sgr_sizeOf:label width:text].height) + 2;
        y += MAX(0, kBeside - tall);
    }
    for (UILabel *label in @[_title, _creator, _length]) {
        if (label.hidden) continue;
        if (previous) y += _beside ? 2 : [self sgr_gapAfter:previous];
        CGSize size = [self sgr_sizeOf:label width:text];
        label.frame = CGRectMake(left, y, text, ceil(size.height));
        if (label == _title && _titleImage) {
            _logo.frame = CGRectMake(kLucidSide, y, size.width, ceil(size.height));
            _logo.accessibilityLabel = _title.text;
        }
        y += ceil(size.height);
        previous = label;
    }
    if (_beside) y = foot, text = MAX(0, width - 2 * kLucidSide);
    if (previous) y += kRowAbove;
    CGFloat side = SGRActionHeight, x = kLucidSide - 10;
    _albumControls.frame = CGRectMake(0, y, width - kLucidPlay - 2 * kLucidSide, side);
    _albumControls.scrollEnabled = NO;
    for (UIView *button in _albumControls ? @[_shuffle, _albumDownload, _trailing] : @[_shuffle, _trailing]) {
        if (button.hidden) continue;
        button.frame = CGRectMake(x, _albumControls ? 0 : y, 44, side);
        x += 50;
    }
    _play.frame = CGRectMake(width - kLucidSide - kLucidPlay, y + (side - kLucidPlay) / 2, kLucidPlay, kLucidPlay);
    y += side;
    if (!_about.hidden) {
        y += kAboutAbove;
        _about.frame = CGRectMake(kLucidSide, y, text, ceil([_about sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height));
        y = CGRectGetMaxY(_about.frame);
    }
    if (_card) {
        CGFloat cardWidth = [self cardWidthForWidth:width];
        _card.frame = CGRectMake(round((width - cardWidth) / 2), y + kCardAbove, cardWidth, ceil([_card sizeThatFits:CGSizeMake(cardWidth, CGFLOAT_MAX)].height));
    }
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == _creator) return [self sgr_creatorHit:point];
    return hit;
}

- (BOOL)showTitle:(NSString *)title creator:(NSString *)creator length:(NSString *)length about:(NSString *)about {
    BOOL changed = NO;
    changed |= setText(_title, @"HeaderTitle", title);
    changed |= setText(_creator, @"HeaderDetail", creator);
    changed |= setText(_length, @"HeaderDetail", length);
    changed |= setText(_about, @"HeaderDetail", about);
    if (changed) [self setNeedsLayout];
    return changed;
}

- (void)showTitleImage:(UIImage *)image {
    if (_titleImage == image || deckOn()) return;   // the LCD writes the name itself
    if (!_logo) {
        _logo = [UIImageView new];
        _logo.contentMode = UIViewContentModeScaleAspectFit;
        _logo.isAccessibilityElement = YES;
        _logo.accessibilityTraits = UIAccessibilityTraitHeader;
        _logo.alpha = 0;
        [self addSubview:_logo];
    }
    _titleImage = image;
    _title.accessibilityElementsHidden = image != nil;
    if (image) {
        if (!_logo.image) [UIView performWithoutAnimation:^{ self->_logo.frame = self->_title.frame; }];
        _logo.image = image;
        _logo.hidden = NO;
    }
    [self setNeedsLayout];
    void (^fade)(void) = ^{
        self->_logo.alpha = image ? 1 : 0;
        self->_title.alpha = image ? 0 : 1;
    };
    void (^faded)(BOOL) = ^(BOOL finished) {
        if (self->_titleImage) return;
        self->_logo.image = nil;
        self->_logo.hidden = YES;
    };
    if (!self.window) {
        fade();
        faded(YES);
        return;
    }
    SGRAnimate(SGRMotionFade, fade, faded);
    SGRAnimateLayout(self, ^{ [self layoutIfNeeded]; }, nil);
}

- (CGFloat)sgr_gapAfter:(UILabel *)label {
    return label == _title && _titleImage ? 8 : (label == _creator ? 4 : 2);
}

- (CGSize)sgr_sizeOf:(UILabel *)label width:(CGFloat)text {
    if (label != _title || !_titleImage) return [label sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)];
    CGSize image = _titleImage.size;
    if (image.width <= 0 || image.height <= 0) return CGSizeZero;
    CGFloat scale = MIN(text * kLogoWidthShare / image.width, kLogoMaxHeight / image.height);
    return CGSizeMake(round(image.width * scale), round(image.height * scale));
}

- (void)showCreatorLink:(UIView *)control {
    _creatorLink = control;
    BOOL live = control != nil;
    if (_creator.userInteractionEnabled == live) return;
    _creator.userInteractionEnabled = live;
    _creator.accessibilityTraits = live ? UIAccessibilityTraitButton : UIAccessibilityTraitStaticText;
    if (!live || _creator.gestureRecognizers.count) return;
    [_creator addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(sgr_creatorTapped)]];
}

- (void)sgr_creatorTapped {
    SGRActivate(_creatorLink);
}

// The creator line takes a touch only where its text is; everything else of the view is the page's.
- (UIView *)sgr_creatorHit:(CGPoint)point {
    if (!_creator.userInteractionEnabled || _creator.hidden) return nil;
    CGSize text = [_creator sizeThatFits:CGSizeMake(_creator.bounds.size.width, CGFLOAT_MAX)];
    CGRect frame = _creator.frame;
    CGRect word = CGRectInset(CGRectMake(SGRLucidTheme() ? frame.origin.x : round(CGRectGetMidX(frame) - text.width / 2), frame.origin.y,
                                         MIN(text.width, frame.size.width), frame.size.height), -8, -6);
    return CGRectContainsPoint(word, point) ? _creator : nil;
}

- (void)showShuffle:(UIView *)shuffle play:(UIView *)play trailing:(UIView *)trailing
   trailingFallback:(UIImage *)trailingFallback playColor:(UIColor *)playColor {
    _trailing.fallbackGlyph = trailingFallback;
    if (_trailing.readState != self.trailingState) {
        _trailing.readState = self.trailingState;
        _trailing.stateOffSymbol = self.trailingOffSymbol;
        _trailing.stateOnSymbol = self.trailingOnSymbol;
    }
    if (shuffle) [_shuffle feedFrom:shuffle];
    if (play) {
        if (playColor && !SGRLucidTheme()) _play.contentColor = playColor;
        [_play feedFrom:play];
    }
    if (trailing) [_trailing feedFrom:trailing];

    BOOL changed = NO;
    NSArray<UIView *> *buttons = @[_shuffle, _play, _trailing];
    NSArray<NSNumber *> *shown = @[@(shuffle != nil), @(play != nil), @(trailing != nil)];
    for (NSUInteger i = 0; i < buttons.count; i++) {
        UIView *button = buttons[i];
        BOOL hide = !shown[i].boolValue;
        if (button.hidden == hide) continue;
        button.hidden = hide;
        changed = YES;
        if (!hide && self.window) {
            button.alpha = 0;
            SGRAnimate(SGRMotionFade, ^{ button.alpha = 1; }, nil);
        }
    }
    if (changed) [self setNeedsLayout];
}

- (void)trailingStateChanged {
    if (_trailing.source) [_trailing feedFrom:_trailing.source];
}

- (void)refreshButtons {
    if (_shuffle.source) [_shuffle feedFrom:_shuffle.source];
    if (_play.source) [_play feedFrom:_play.source];
    if (_trailing.source) [_trailing feedFrom:_trailing.source];
}

- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSUInteger generation = ++_playerRefreshGeneration;
    __weak SGRHeaderInfo *weakSelf = self;
    for (NSNumber *delay in @[@0, @0.25, @0.8]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            SGRHeaderInfo *strongSelf = weakSelf;
            if (strongSelf && generation == strongSelf->_playerRefreshGeneration) [strongSelf refreshButtons];
        });
    }
}

- (void)applicationDidBecomeActive:(NSNotification *)note {
    NSUInteger generation = ++_playerRefreshGeneration;
    [self refreshButtons];
    __weak SGRHeaderInfo *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRHeaderInfo *strongSelf = weakSelf;
        if (strongSelf && generation == strongSelf->_playerRefreshGeneration) [strongSelf refreshButtons];
    });
}

- (void)showAlbumShuffle:(UIView *)shuffle play:(UIView *)play download:(UIView *)download
                    add:(UIView *)add playColor:(UIColor *)playColor {
    if (!_albumControls) {
        _albumControls = [UIScrollView new];
        _albumControls.showsHorizontalScrollIndicator = NO;
        _albumControls.showsVerticalScrollIndicator = NO;
        _albumControls.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        _albumControls.delaysContentTouches = NO;
        _albumControls.directionalLockEnabled = YES;
        _albumControls.clipsToBounds = NO;
        _albumControls.accessibilityIdentifier = @"Spotifried.Album.Actions";
        [self addSubview:_albumControls];
        [_albumControls addSubview:_shuffle];
        _albumDownload = [[SGRMirrorButton alloc] initWithFrame:CGRectZero];
        _albumDownload.plain = SGRLucidTheme();
        _albumDownload.fallbackGlyph = [UIImage systemImageNamed:@"arrow.down"];
        _albumDownload.accessibilityIdentifier = @"Spotifried.Album.Download";
        [_albumControls addSubview:_albumDownload];
        [_albumControls addSubview:_trailing];
    }
    [self showShuffle:shuffle play:play trailing:add
     trailingFallback:[UIImage systemImageNamed:@"plus"] playColor:playColor];
    if (download) [_albumDownload feedFrom:download];
    BOOL hide = download == nil;
    if (_albumDownload.hidden != hide) {
        _albumDownload.hidden = hide;
        [self setNeedsLayout];
    }
}

- (void)showCard:(UIView *)card {
    if (_card == card) return;
    [_card removeFromSuperview];
    _card = card;
    if (card) {
        [self addSubview:card];
        if (self.window) {
            card.alpha = 0;
            SGRAnimate(SGRMotionFade, ^{ card.alpha = 1; }, nil);
        }
    }
    [self setNeedsLayout];
}

- (CGFloat)cardWidthForWidth:(CGFloat)width {
    return MIN(MAX(0, width - 2 * kSide), kCardMaxWidth);
}

// The card with the gap above it, or 0 with none.
- (CGFloat)cardBlockForWidth:(CGFloat)width {
    if (!_card) return 0;
    return kCardAbove + ceil([_card sizeThatFits:CGSizeMake([self cardWidthForWidth:width], CGFLOAT_MAX)].height);
}

- (CGFloat)contentHeightForWidth:(CGFloat)width {
    CGFloat text = MAX(0, width - 2 * kSide), height = 0;
    UILabel *previous = nil;
    for (UILabel *label in @[_title, _creator, _length]) {
        if (label.hidden) continue;
        if (previous) height += [self sgr_gapAfter:previous];
        height += ceil([self sgr_sizeOf:label width:text].height);
        previous = label;
    }
    if (_beside) height = kBeside;
    if (previous) height += kRowAbove;
    height += SGRActionHeight;
    if (!_about.hidden) height += kAboutAbove + ceil([_about sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height);
    return height;
}

- (void)deckCover:(UIImageView *)cover over:(UIView *)hero room:(CGFloat)room {
    if (!deckOn()) return;
    if (hero && !hero.hidden) hero.hidden = YES;
    if (cover && cover.superview != self) {
        cover.autoresizingMask = UIViewAutoresizingNone;
        if (_display) [self insertSubview:cover aboveSubview:_display];
        else [self insertSubview:cover atIndex:0];
        _cover = cover;
        [self setNeedsLayout];
    }
    if (fabs(room - _room) < 0.5) return;
    _room = room;
    [self setNeedsLayout];
}

- (CGFloat)deckSpare {
    if (!deckOn() || _room <= 0 || !self.window) return 0;
    if (_term) return MAX(0, floor([self sgr_termRoom] - kTermPane));
    CGFloat width = self.bounds.size.width, inner = MAX(0, width - 2 * (kDeckMargin + kDeckPad));
    CGFloat about = _about.hidden ? 0 : kDeckPad + ceil([_about sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height);
    CGFloat side = _room - SGRHeaderInfoBottom - [self cardBlockForWidth:width] - about - self.window.safeAreaInsets.top
                 - kPageButtons - kDeckPad - kDeckBar - kDeckKeys - 2 * kDeckPad;
    return side < kDeckLeast ? 0 : floor(side - inner * kDeckCover);
}

#pragma mark - Terminal's

// A pane with the cover in dots, the words and the keys beside it, to the concept of 2026-12-11
// (docs/concepts/terminal/rebuild.html). It is kTermPane high, higher where Spotify's header is (an album's).
static const CGFloat kTermPane = 132, kTermMost = 236, kTermFoot = 8, kTermAbout = 34;

// From 53 pt under the page's top, below its bar, to the pane's foot.
- (CGFloat)sgr_termRoom {
    return (_room > 0 ? _room : self.bounds.size.height) - kTermFoot - [self cardBlockForWidth:self.bounds.size.width]
         - (_about.hidden ? 0 : kTermAbout) - self.window.safeAreaInsets.top - 53;
}

// Liked Songs' cover: a heart on a fade, for the dots to draw.
static UIImage *heartCover(void) {
    static UIImage *image;
    if (image) return image;
    CGSize size = CGSizeMake(120, 120);
    image = [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceGray();
        CGGradientRef fade = CGGradientCreateWithColorComponents(space, (CGFloat[]){0.04, 1, 0.5, 1}, NULL, 2);
        CGContextDrawLinearGradient(context.CGContext, fade, CGPointZero, CGPointMake(120, 120), 0);
        CGGradientRelease(fade);
        CGColorSpaceRelease(space);
        UIImage *heart = [[UIImage systemImageNamed:SGRLikedSymbol(YES)] imageWithTintColor:UIColor.whiteColor renderingMode:UIImageRenderingModeAlwaysOriginal];
        [heart drawInRect:CGRectMake(38, 42, 44, 38)];
    }];
    return image;
}

- (void)sgr_layTerm {
    CGFloat width = self.bounds.size.width, edge = SGRTermEdge(), card = [self cardBlockForWidth:width];
    CGFloat foot = self.bounds.size.height - kTermFoot - card - (_about.hidden ? 0 : kTermAbout);
    CGFloat tall = MAX(116, MIN(kTermMost, [self sgr_termRoom]));
    _termPane = CGRectMake(12, round(foot - tall), width - 24, tall);
    // the pane reaches above the block, over Spotify's cover
    CGFloat above = MIN(0, CGRectGetMinY(_termPane) - 12);
    _term.frame = CGRectMake(0, above, width, self.bounds.size.height - above);
    UIImage *picture = _cover.image ?: self.heart ? heartCover() : nil;
    BOOL high = [self sgr_termHigh];   // an album's: the keys get a row of their own
    CGFloat side = SGRCoversModeNow() == SGRCoversNone || !picture ? 0 : high ? tall - 2 * edge - 86 : MIN(118, tall - 2 * edge - 26);
    _termArt.frame = CGRectMake(12 + edge + 12, CGRectGetMinY(_termPane) + edge + 14, side, side);
    _termArt.hidden = side <= 0;
    _termArt.picture = picture;
    _cover.alpha = 0;
    CGFloat x = [self sgr_termText], y = CGRectGetMaxY(_termPane) - edge - 58, keys = high ? 24 + edge : x, end = CGRectGetMaxX(_termPane) - edge - 12;
    for (UILabel *label in @[_title, _creator, _length, _about]) label.alpha = 0;
    // the creator's line takes a tap where its name is drawn
    _creator.frame = CGRectMake(x, CGRectGetMinY(_termPane) + edge + 40, MIN(end - x, SGRTermWidth([@"by " stringByAppendingString:_creator.text ?: @""], 13, NO)), 20);
    x = keys;
    for (UIView *button in _albumControls ? @[_shuffle, _albumDownload, _trailing] : @[_shuffle, _trailing]) {
        if (button.hidden) continue;
        button.frame = _albumControls ? CGRectMake(x - keys, 0, 44, 46) : CGRectMake(x, y, 44, 46);
        x += 52;
    }
    _albumControls.frame = CGRectMake(keys, y, x - keys, 46);
    _albumControls.scrollEnabled = NO;
    _play.frame = CGRectMake(x, y, MAX(0, end - x), 46);
    if (_card) {
        CGFloat cardWidth = [self cardWidthForWidth:width];
        _card.frame = CGRectMake(round((width - cardWidth) / 2), self.bounds.size.height - kTermFoot - card + kCardAbove, cardWidth, card - kCardAbove);
    }
    [_term setNeedsDisplay];
}
- (BOOL)sgr_termHigh {
    return _termPane.size.height >= 190;
}
- (CGFloat)sgr_termText {
    return 12 + SGRTermEdge() + 12 + (_termArt.hidden ? 0 : _termArt.bounds.size.width + 14);
}

- (void)sgr_drawTerm {
    CGFloat edge = SGRTermEdge(), x = [self sgr_termText], y = CGRectGetMinY(_termPane) + edge, wide = CGRectGetMaxX(_termPane) - edge - 12 - x;
    if (_termPane.size.width < 1) return;
    CGContextTranslateCTM(UIGraphicsGetCurrentContext(), 0, -_term.frame.origin.y);
    if ([self.kind isEqualToString:@"artist"]) {
        // neofetch (docs/concepts/terminal/pages.html): the name, a rule as long, then "listeners: 14.2M/mo"
        SGRTermPane(_termPane, @"1", @"neofetch", nil);
        NSString *name = _title.text.lowercaseString ?: @"";
        SGRTermWrite(name, CGRectMake(x, y + 10, wide, 20), 15, YES, SGRTermHot, NSTextAlignmentLeft);
        NSUInteger dashes = MIN(MAX(name.length, 8), 24);
        SGRTermWrite([@"" stringByPaddingToLength:dashes withString:@"-" startingAtIndex:0], CGRectMake(x, y + 28, wide, 16), 13, NO, SGRTermDim, NSTextAlignmentLeft);
        if (!_length.hidden && _length.text.length) {
            NSString *listeners = [_length.text.lowercaseString stringByReplacingOccurrencesOfString:@" monthly listeners" withString:@"/mo"];
            CGFloat key = SGRTermWrite(@"listeners: ", CGRectMake(x, y + 44, wide, 16), 13, YES, SGRTermHot, NSTextAlignmentLeft);
            SGRTermWrite(listeners, CGRectMake(x + key, y + 44, MAX(0, wide - key), 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
        }
        return;
    }
    SGRTermPane(_termPane, @"1", _title.text, _length.hidden ? nil : _length.text);
    BOOL small = SGRTermWidth(_title.text, 20, YES) > wide;
    SGRTermWrite(_title.text, CGRectMake(x, y + 14, wide, 24), small ? 15 : 20, YES, SGRTermHot, NSTextAlignmentLeft);
    CGFloat line = y + 42, by = SGRTermWidth(@"by ", 13, NO), at = x;
    if (!_creator.hidden && _creator.text.length) {
        SGRTermWrite(@"by ", CGRectMake(x, line, by + 2, 16), 13, NO, SGRTermDim, NSTextAlignmentLeft);
        at += by + SGRTermWrite(_creator.text, CGRectMake(x + by, line, wide - by, 16), 13, NO, SGRTermBright, NSTextAlignmentLeft);
    }
    NSString *kind = at > x && self.kind ? [@" \u00B7 " stringByAppendingString:self.kind] : self.kind;
    SGRTermWrite(kind, CGRectMake(at, line, x + wide - at, 16), 13, NO, SGRTermDim, NSTextAlignmentLeft);
    if (!_about.hidden) {
        NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
        style.lineBreakMode = NSLineBreakByWordWrapping;
        [_about.text.lowercaseString drawWithRect:CGRectMake(16, CGRectGetMaxY(_termPane) + 5, self.bounds.size.width - 32, 30)
                                          options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
                                       attributes:@{NSFontAttributeName: SGRTermFont(11, NO), NSForegroundColorAttributeName: SGRTermColor(SGRTermDim), NSParagraphStyleAttributeName: style} context:nil];
    }
}

#pragma mark - Amp's

- (void)sgr_layDeck {
    CGFloat width = self.bounds.size.width, left = kDeckMargin + kDeckPad, inner = MAX(0, width - 2 * left);
    CGFloat card = [self cardBlockForWidth:width], foot = self.bounds.size.height - SGRHeaderInfoBottom - card;
    CGFloat about = _about.hidden ? 0 : kDeckPad + ceil([_about sizeThatFits:CGSizeMake(inner, CGFLOAT_MAX)].height);
    CGFloat room = (_room > 0 ? _room : self.bounds.size.height) - SGRHeaderInfoBottom - card - about
                 - self.window.safeAreaInsets.top - kPageButtons - kDeckPad;
    CGFloat side = floor(MIN(inner * kDeckCover, room - kDeckBar - kDeckKeys - 2 * kDeckPad));
    BOOL wide = !_cover || side < kDeckLeast;   // the LCD alone, over the whole width
    CGFloat tall = wide ? kDeckShortDisplay : side;
    CGFloat bar = wide ? 0 : kDeckBar + kDeckPad;   // a short header has no room for the title bar under the page's buttons
    CGFloat y = round(foot - about - kDeckKeys - kDeckPad - tall - bar), top = y;

    _panel.frame = CGRectMake(kDeckMargin, top - kDeckPad, width - 2 * kDeckMargin, foot - top + 2 * kDeckPad);
    _bar.frame = CGRectMake(left, y, inner, kDeckBar);
    [_bar setNeedsLayout];   // its name takes the theme's font after the first pass
    _bar.hidden = wide;
    y += bar;
    _cover.hidden = wide;
    if (!wide) _cover.frame = CGRectMake(left, y, side, side);
    CGFloat from = wide ? left : left + side + kDeckPad;
    _display.frame = CGRectMake(from, y, left + inner - from, tall);

    CGRect lcd = CGRectInset(_display.frame, 8, 8);
    CGFloat text = wide ? floor(lcd.size.width * 0.6) : lcd.size.width, line = CGRectGetMinY(lcd);
    _title.numberOfLines = wide ? 1 : 3;
    for (UILabel *label in @[_title, _creator]) {
        if (label.hidden) continue;
        CGSize size = [label sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)];
        label.frame = CGRectMake(lcd.origin.x, line, MIN(text, ceil(size.width)), ceil(size.height));
        line += ceil(size.height) + 4;
    }
    _length.numberOfLines = wide ? 1 : 2;
    CGFloat end = CGRectGetMaxY(lcd);
    if (!_length.hidden) {
        CGFloat height = ceil([_length sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height);
        end -= height;
        _length.frame = CGRectMake(lcd.origin.x, MAX(line, end), text, height);
        end -= 8;
    }
    // The analyser in what the text leaves: beside it on a wide LCD, between its lines on a narrow one.
    CGRect meter = wide ? CGRectMake(lcd.origin.x + text + 8, lcd.origin.y, lcd.size.width - text - 8, lcd.size.height)
                        : CGRectMake(lcd.origin.x, MAX(line + 4, end - 64), lcd.size.width, MIN(64, end - line - 4));
    _meter.hidden = meter.size.height < 14;
    if (!_meter.hidden && !CGRectEqualToRect(_meter.frame, meter)) _meter.frame = meter;
    y += tall + kDeckPad;

    // The keys from the left, Play over what is left of the row.
    CGFloat x = 0;
    for (UIView *button in _albumControls ? @[_shuffle, _albumDownload, _trailing] : @[_shuffle, _trailing]) {
        if (button.hidden) continue;
        button.frame = CGRectMake((_albumControls ? 0 : left) + x, _albumControls ? 0 : y, kDeckKeys, kDeckKeys);
        x += kDeckKeys + 6;
    }
    _albumControls.frame = CGRectMake(left, y, x, kDeckKeys);
    _albumControls.scrollEnabled = NO;
    _play.frame = CGRectMake(left + x, y, MAX(0, inner - x), kDeckKeys);
    y += kDeckKeys;
    if (about > 0) _about.frame = CGRectMake(left, y + kDeckPad, inner, about - kDeckPad);
    if (_card) {
        CGFloat cardWidth = [self cardWidthForWidth:width];
        _card.frame = CGRectMake(round((width - cardWidth) / 2), foot + kCardAbove, cardWidth, card - kCardAbove);
    }
    static NSUInteger traced;
    if (self.window && traced++ < 12)
        SGTrace(@"amphead", @"deck: info %@ on screen, panel %@ on screen, room %.0f, card %.0f, about %.0f, side %.0f%@, safe top %.0f",
                NSStringFromCGRect([self convertRect:self.bounds toView:nil]), NSStringFromCGRect([self convertRect:_panel.frame toView:nil]),
                _room, card, about, side, wide ? @" (wide)" : @"", self.window.safeAreaInsets.top);
    static BOOL logged;
    if (!logged && self.window && _cover) {
        logged = YES;
        SGLog(@"redesign kit: the page's window, %.0f of room, %@", _room, wide ? @"no cover" : [NSString stringWithFormat:@"cover %.0f", side]);
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (_term) {
        [self sgr_layTerm];
        return;
    }
    if (SGRLucidTheme()) {
        [self sgr_layLucid];
        return;
    }
    if (deckOn()) {
        [self sgr_layDeck];
        return;
    }
    CGFloat width = self.bounds.size.width, text = MAX(0, width - 2 * kSide);
    CGFloat y = round(self.bounds.size.height - SGRHeaderInfoBottom - [self contentHeightForWidth:width] - [self cardBlockForWidth:width]);

    UILabel *previous = nil;
    for (UILabel *label in @[_title, _creator, _length]) {
        if (label.hidden) continue;
        if (previous) y += [self sgr_gapAfter:previous];
        CGSize size = [self sgr_sizeOf:label width:text];
        CGFloat height = ceil(size.height);
        label.frame = CGRectMake(kSide, y, text, height);
        if (label == _title && _titleImage) {
            _logo.frame = CGRectMake(round((width - size.width) / 2), y, size.width, height);
            _logo.accessibilityLabel = _title.text;
        }
        y += height;
        previous = label;
    }
    if (previous) y += kRowAbove;

    CGFloat side = SGRActionHeight;
    if (_albumControls) {
        CGFloat playWidth = MIN(MAX(kPlayWidth, [_play sgr_width]), MAX(0, text - side - kRowSpacing));
        BOOL rtl = self.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGFloat playX = rtl ? kSide : width - kSide - playWidth;
        _play.frame = CGRectMake(playX, y, playWidth, side);
        CGFloat groupWidth = MAX(0, text - playWidth - kRowSpacing);
        _albumControls.frame = CGRectMake(rtl ? CGRectGetMaxX(_play.frame) + kRowSpacing : kSide,
                                          y, groupWidth, side);
        CGFloat x = 0;
        for (UIView *button in @[_shuffle, _albumDownload, _trailing]) {
            if (button.hidden) continue;
            button.frame = CGRectMake(x, 0, side, side);
            x += side + 12;
        }
        CGSize size = CGSizeMake(MAX(0, x - 12), side);
        if (!CGSizeEqualToSize(_albumControls.contentSize, size)) _albumControls.contentSize = size;
        _albumControls.scrollEnabled = size.width > groupWidth + 0.5;
        CGFloat limit = MAX(0, size.width - groupWidth);
        if (_albumControls.contentOffset.x > limit) _albumControls.contentOffset = CGPointMake(limit, 0);
    } else {
        CGFloat playWidth = MAX(kPlayWidth, [_play sgr_width]);
        CGRect play = CGRectMake(round((width - playWidth) / 2), y, playWidth, side);
        _play.frame = play;
        _shuffle.frame = CGRectMake(CGRectGetMinX(play) - kRowSpacing - side, y, side, side);
        _trailing.frame = CGRectMake(CGRectGetMaxX(play) + kRowSpacing, y, side, side);
    }
    y += side;

    if (!_about.hidden) {
        y += kAboutAbove;
        _about.frame = CGRectMake(kSide, y, text, ceil([_about sizeThatFits:CGSizeMake(text, CGFLOAT_MAX)].height));
    }

    if (_card) {
        CGFloat cardWidth = [self cardWidthForWidth:width];
        CGFloat cardHeight = ceil([_card sizeThatFits:CGSizeMake(cardWidth, CGFLOAT_MAX)].height);
        y += kCardAbove;
        _card.frame = CGRectMake(round((width - cardWidth) / 2), y, cardWidth, cardHeight);
        y += cardHeight;
    }
}

@end
