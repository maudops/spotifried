// Apple Music's large card (Kit/SGRApple.h): the cover over the card's own colour, the two running into each other, with
// the name and a line about it centred at the foot. Drawn whole over Spotify's card, which keeps the touch and the menu.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Home.h"

static const CGFloat kRadius = 14, kFade = 84, kInset = 14;
static char kCardKey;

@interface SGRAppleCard : UIView
@property (nonatomic, weak) UIImageView *source;
- (void)showTitle:(NSString *)title line:(NSString *)line;
- (void)takeCover;
@end

@implementation SGRAppleCard {
    UIImageView *_cover;
    CAGradientLayer *_fade;
    UILabel *_title, *_line;
    UIImage *_shown;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.clipsToBounds = YES;
    self.layer.cornerRadius = kRadius;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _cover = [UIImageView new];
    _cover.contentMode = UIViewContentModeScaleAspectFill;
    _cover.clipsToBounds = YES;
    [self addSubview:_cover];
    _fade = [CAGradientLayer layer];
    _fade.locations = @[@0, @0.55, @1];
    [self.layer addSublayer:_fade];
    _title = [UILabel new];
    _line = [UILabel new];
    for (UILabel *label in @[_title, _line]) {
        label.textAlignment = NSTextAlignmentCenter;
        [self addSubview:label];
    }
    _title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    _title.textColor = UIColor.whiteColor;
    _line.font = [UIFont systemFontOfSize:14];
    _line.textColor = [UIColor colorWithWhite:1 alpha:0.75];
    _line.numberOfLines = 2;
    [self paint:[UIColor colorWithWhite:0.16 alpha:1]];
    return self;
}

- (void)paint:(UIColor *)color {
    self.backgroundColor = color;
    _fade.colors = @[(id)[color colorWithAlphaComponent:0].CGColor, (id)[color colorWithAlphaComponent:0.72].CGColor, (id)color.CGColor];
}

- (void)takeCover {
    UIImage *image = _source.image;
    if (!image.CGImage || image == _shown) return;
    _shown = image;
    _cover.image = image;
    __weak SGRAppleCard *weakSelf = self;
    [SGRPalette paletteForImage:image request:(SGRPaletteRequest){0} completion:^(SGRPalette *palette) {
        SGRAppleCard *card = weakSelf;
        if (card && card->_shown == image && palette.fieldColor) [card paint:palette.fieldColor];
    }];
}

- (void)showTitle:(NSString *)title line:(NSString *)line {
    if ((_title.text == title || [_title.text isEqualToString:title]) && (_line.text == line || [_line.text isEqualToString:line])) return;
    _title.text = title;
    _line.text = line;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    CGFloat wide = size.width - 2 * kInset;
    _cover.frame = CGRectMake(0, 0, size.width, size.width);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _fade.frame = CGRectMake(0, size.width - kFade, size.width, kFade);
    [CATransaction commit];
    CGFloat line = _line.text.length ? ceil([_line sizeThatFits:CGSizeMake(wide, 40)].height) : 0, title = ceil(_title.font.lineHeight);
    CGFloat y = size.height - 16 - MIN(line, 36);
    _line.frame = CGRectMake(kInset, y, wide, MIN(line, 36));
    _title.frame = CGRectMake(kInset, y - 3 - title, wide, title);
}
@end

// Spotify leaves the title empty when the cover carries the name (the mixes); its spoken name starts with it:
// "Daily Mix 6. Don Toliver, ..." (device log of 2026-12-09).
static NSString *spokenName(UIView *card) {
    NSString *spoken = card.accessibilityLabel;
    NSRange stop = [spoken rangeOfString:@". "];
    return stop.location == NSNotFound ? spoken : [spoken substringToIndex:stop.location];
}

void SGRAppleHomeCard(UIView *card, UIView *holder, NSArray<UILabel *> *labels, BOOL large) {
    SGRAppleCard *over = objc_getAssociatedObject(card, &kCardKey);
    UIImageView *image = nil;
    for (UIView *sub in holder.subviews) if (!image && [sub isKindOfClass:UIImageView.class]) image = (UIImageView *)sub;
    if (!large || !image) {
        over.hidden = YES;
        return;
    }
    if (!over) {
        over = [[SGRAppleCard alloc] initWithFrame:card.bounds];
        objc_setAssociatedObject(card, &kCardKey, over, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (over.superview != card || card.subviews.lastObject != over) [card addSubview:over];
    over.hidden = NO;
    if (!CGRectEqualToRect(over.frame, card.bounds)) over.frame = card.bounds;
    if (over.source != image) {
        over.source = image;
        __weak SGRAppleCard *weakOver = over;
        SGRObserveImage(image, ^(UIImageView *view) { [weakOver takeCover]; });
    }
    [over takeCover];
    NSString *title = labels.count > 1 ? labels.firstObject.text : nil, *line = labels.lastObject.text;
    [over showTitle:title.length ? title : spokenName(card) line:line];
}
