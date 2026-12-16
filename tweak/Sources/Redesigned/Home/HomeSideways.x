// The cards of a sideways shelf (HomeTopPicks.x makes them 232 by 64): the cover on the left, the title and the
// subtitle beside it (the owner's ask for Lucid's Recents, 2026-11-29). Spotify's card is a square picture over two
// lines of text laid out by Auto Layout, which a 64 pt card cannot hold, so its parts are faded out and an overlay of
// ours shows the same picture and words. Taps go through it to Spotify's card. The card's own frame, fill and corners
// stay the theme's (HomeCard).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Home.h"
#import "HomeDeck.h"
#import "Redesigned/Pod/Pod.h"

static char kSideKey;

@interface SGRSidewaysCard : UIView
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *title, *subtitle;
// Spotify's parts this overlay faded out, to show again if the shelf stops being sideways.
@property (nonatomic, strong) NSHashTable<UIView *> *faded;
@end

@implementation SGRSidewaysCard
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = NO;
        _faded = [NSHashTable weakObjectsHashTable];
        _cover = [UIImageView new];
        _cover.contentMode = UIViewContentModeScaleAspectFill;
        _cover.clipsToBounds = YES;
        _cover.layer.cornerRadius = 10;
        _cover.layer.cornerCurve = kCACornerCurveContinuous;
        [self addSubview:_cover];
        _title = [UILabel new];
        _title.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
        _title.textColor = UIColor.whiteColor;
        [self addSubview:_title];
        _subtitle = [UILabel new];
        _subtitle.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        _subtitle.textColor = [UIColor colorWithWhite:1 alpha:0.62];
        [self addSubview:_subtitle];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    CGFloat inset = 8, side = MAX(0, b.size.height - inset * 2);
    _cover.frame = CGRectMake(inset, inset, side, side);
    // Cover art (Kit/SGRCovers.h): a record, or no picture and the words from the card's left edge
    SGRCoversMode covers = SGRCoversModeNow();
    _cover.hidden = covers == SGRCoversNone;
    if (covers == SGRCoversVinyl) SGRCoversDressVinyl(_cover, YES);
    if (SGRCoversDrawn()) SGRCoversDressArt(_cover, YES);
    CGFloat x = covers == SGRCoversNone ? 14 : CGRectGetMaxX(_cover.frame) + 10, w = MAX(0, b.size.width - x - 10);
    CGFloat th = ceil(_title.font.lineHeight), sh = _subtitle.text.length ? ceil(_subtitle.font.lineHeight) : 0;
    CGFloat top = (b.size.height - th - sh - (sh ? 2 : 0)) / 2;
    _title.frame = CGRectMake(x, top, w, th);
    _subtitle.frame = CGRectMake(x, top + th + 2, w, sh);
}
@end

// The same for Amp '97's Home (HomeDeck.x): a steel key with the cover in a sunken frame over an LCD with the card's
// words. It is 156 wide in a 146 wide cell, whose neighbours stand 16 pt off (Spotify's spacing), so keys stand 6 apart.
@interface SGRDeckCard : SGRSidewaysCard
@end

// Terminal's: the words and the picture only, drawn by HomeTerm.m over the same parts.
@interface SGRTermCard : SGRSidewaysCard
@end

@implementation SGRTermCard
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityElementsHidden = YES;
    for (UIView *part in self.subviews.copy) [part removeFromSuperview];
    return self;
}
- (void)layoutSubviews {
    SGRHomeTermCard(self, self.cover.image, self.title.text, self.subtitle.text);
}
@end

@implementation SGRDeckCard {
    UIView *_frame, *_words;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = @"SGR.Deck.Key";
    self.accessibilityElementsHidden = YES;
    _frame = SGRDeckPart(self, @"SGR.Deck.Frame");
    [self bringSubviewToFront:self.cover];
    self.cover.layer.cornerRadius = 0;
    _words = SGRDeckPart(self, @"SGR.Deck.LCD");
    [self.title removeFromSuperview];
    [self.subtitle removeFromSuperview];
    self.title = SGRDeckLabel(_words, @"SGR.Deck.Detail", 11);
    self.subtitle = SGRDeckLabel(_words, @"SGR.Deck.Text", 11);
    self.subtitle.numberOfLines = 2;
    return self;
}
- (void)layoutSubviews {
    CGFloat inner = self.bounds.size.width - 16;
    _frame.frame = CGRectMake(8, 8, inner, inner);
    self.cover.frame = CGRectInset(_frame.frame, 2, 2);
    SGRCoversMode covers = SGRCoversModeNow();
    self.cover.hidden = covers == SGRCoversNone;
    if (covers == SGRCoversVinyl) SGRCoversDressVinyl(self.cover, YES);
    if (SGRCoversDrawn()) SGRCoversDressArt(self.cover, YES);
    CGFloat top = inner + 16;
    _words.frame = CGRectMake(8, top, inner, MAX(0, self.bounds.size.height - top - 8));
    self.title.frame = CGRectMake(7, 6, inner - 14, 15);
    CGFloat room = MAX(0, _words.bounds.size.height - 28);
    self.subtitle.frame = CGRectMake(7, 23, inner - 14, MIN(room, [self.subtitle sizeThatFits:CGSizeMake(inner - 14, room)].height));
}
@end

// The largest picture shown in the card (an image view's, or what an Encore image view drew into its layer).
static UIImage *pictureIn(UIView *view, CGFloat *best) {
    if ([view isKindOfClass:SGRSidewaysCard.class]) return nil;
    UIImage *found = nil, *mine = nil;
    if ([view isKindOfClass:UIImageView.class]) mine = ((UIImageView *)view).image;
    else if ([view.accessibilityIdentifier isEqualToString:@"Encore.ImageView"]) {
        id contents = view.layer.contents;
        if (contents && CFGetTypeID((__bridge CFTypeRef)contents) == CGImageGetTypeID()) mine = [UIImage imageWithCGImage:(__bridge CGImageRef)contents];
    }
    CGFloat area = mine.size.width * mine.size.height;
    if (mine && area > *best) { *best = area; found = mine; }
    for (UIView *sub in view.subviews) {
        UIImage *deeper = pictureIn(sub, best);
        if (deeper) found = deeper;
    }
    return found;
}

// The card's words in reading order, each once (Encore labels hold an internal copy of their text).
static void wordsIn(UIView *view, NSMutableArray<NSString *> *out) {
    if (view.hidden || [view isKindOfClass:SGRSidewaysCard.class]) return;
    if ([view isKindOfClass:UILabel.class]) {
        NSString *text = ((UILabel *)view).text;
        if (text.length && ![out containsObject:text]) [out addObject:text];
    }
    for (UIView *sub in view.subviews) wordsIn(sub, out);
}

static UIView *cardIn(UIView *view, int depth) {
    if ([view.accessibilityIdentifier isEqualToString:@"Components.UI.HomeCard"]) return view;
    if (depth > 6) return nil;
    for (UIView *sub in view.subviews) {
        UIView *found = cardIn(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

// Spotify crops a cover to the box it has in the card, a strip 38 pt high in a card this low. Its parts are hidden here,
// so they are laid out `extra` taller than the card, and the cover comes out about square.
static void pinParts(UIView *card, CGFloat extra) {
    for (NSLayoutConstraint *pin in card.constraints) {
        if (pin.firstAttribute != NSLayoutAttributeBottom || pin.secondItem != card || pin.constant == extra) continue;
        if ([[(UIView *)pin.firstItem accessibilityIdentifier] isEqualToString:@"Encore.Card"]) pin.constant = extra;
    }
}

static void showPicture(SGRSidewaysCard *side, UIView *card) {
    CGFloat best = 0;
    UIImage *picture = pictureIn(card, &best);
    if (picture && (picture.CGImage ? picture.CGImage != side.cover.image.CGImage : picture != side.cover.image)) { side.cover.image = picture; [side setNeedsLayout]; }   // by pixels: Encore covers come back as new UIImages; one with no bitmap by object
}

static void drawDeckCard(UICollectionViewCell *cell) {
    UIView *card = cardIn(cell.contentView, 0);
    if (!card) return;
    BOOL term = SGRTermTheme();
    SGRSidewaysCard *key = objc_getAssociatedObject(cell, &kSideKey);
    if (!key) {
        key = term ? [SGRTermCard new] : [SGRDeckCard new];
        objc_setAssociatedObject(cell, &kSideKey, key, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (key.superview != cell.contentView) [cell.contentView addSubview:key];
    else if (cell.contentView.subviews.lastObject != key) [cell.contentView bringSubviewToFront:key];
    CGRect frame = CGRectMake(0, 0, SGRHomeDeckCardWidth + 10, cell.bounds.size.height);
    // 9 pt into the pane; 12 pt apart, the small ones 10, in cells 16 pt apart
    if (term) frame = CGRectMake(SGRTermEdge() + 4, 0, cell.bounds.size.width + (cell.bounds.size.width < 120 ? 6 : 4), cell.bounds.size.height);
    if (!CGRectEqualToRect(key.frame, frame)) key.frame = frame;
    if (card.alpha > 0.03) card.alpha = 0.02;   // Spotify's card still takes the tap
    showPicture(key, card);
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    wordsIn(card, words);
    // "Playlist" over what is in it; a mix has no such line, and its name is the first of what it says aloud.
    NSString *first = words.firstObject, *rest = words.count > 1 ? [[words subarrayWithRange:NSMakeRange(1, words.count - 1)] componentsJoinedByString:@" "] : first;
    if (words.count == 1) {
        NSString *spoken = card.accessibilityLabel;
        NSRange at = [spoken rangeOfString:@". "];
        if (at.location != NSNotFound) first = [spoken substringToIndex:at.location];
        if ([first isEqualToString:rest]) first = @"Playlist";
    }
    SGRDeckSay(key.title, first);
    SGRDeckSay(key.subtitle, rest);
    [key setNeedsLayout];
}

static void drawSideways(UICollectionViewCell *cell) {
    UIView *card = cardIn(cell.contentView, 0);
    SGRSidewaysCard *side = objc_getAssociatedObject(cell, &kSideKey);
    if (!card) return;
    if (!side) {
        side = [SGRSidewaysCard new];
        objc_setAssociatedObject(cell, &kSideKey, side, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (side.superview != card) [card addSubview:side];
    else if (card.subviews.lastObject != side) [card bringSubviewToFront:side];
    side.frame = card.bounds;
    pinParts(card, MAX(0, card.bounds.size.width + 30 - card.bounds.size.height));
    for (UIView *sub in card.subviews) {
        if (sub == side || sub.alpha == 0) continue;
        sub.alpha = 0;
        [side.faded addObject:sub];
    }
    showPicture(side, card);
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    wordsIn(card, words);
    NSString *title = words.count ? words[0] : nil, *subtitle = words.count > 1 ? words[1] : nil;
    if (title && ![side.title.text isEqualToString:title]) { side.title.text = title; [side setNeedsLayout]; }
    if (![side.subtitle.text ?: @"" isEqualToString:subtitle ?: @""]) { side.subtitle.text = subtitle; [side setNeedsLayout]; }
}

// Home reuses a shelf's cell for another shelf as it scrolls: a card that was sideways and now sits in a normal
// shelf gets Spotify's parts back.
static void undoSideways(UICollectionViewCell *cell) {
    SGRSidewaysCard *side = objc_getAssociatedObject(cell, &kSideKey);
    if (!side.superview) return;
    pinParts(side.superview, 0);
    for (UIView *sub in side.faded) sub.alpha = 1;
    [side.faded removeAllObjects];
    [side removeFromSuperview];
}

%hook _TtC16Home_CarouselKit29TouchCancellingCollectionView
- (void)layoutSubviews {
    %orig;
    UICollectionView *shelf = (UICollectionView *)self;
    NSArray<UICollectionViewCell *> *cells = shelf.visibleCells;
    if (!cells.count) return;
    BOOL sideways = SGRHomeShelfIsSideways(cells.firstObject);
    for (UICollectionViewCell *cell in cells) {
        if (sideways && SGRDeckTheme()) drawDeckCard(cell);
        else if (sideways && SGRPodTheme()) continue;   // Pod draws its own cover flow (Pod/PodPages.x)
        else if (sideways) drawSideways(cell);
        else undoSideways(cell);
    }
    if (sideways && SGRDeckTheme()) SGRHomeDeckDress(shelf, SGRHomeDeckCards, 0);
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRHomeSidewaysShelves()) return;
    %init;
}
