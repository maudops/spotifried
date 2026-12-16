// Pod's list rows (PodRows.h), to the concept's row() and its CSS (.row, .row.hi, .chev): 36 pt with one line, 44 with
// two, a hairline under each, the cover 29 or 35 from the left edge's 6.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Pod.h"
#import "PodRows.h"

static UIColor *ink(void) { return SGRPodHex(0x000000, 1); }
static UIColor *dim(void) { return SGRPodHex(0x6B6B6B, 1); }

// The concept's speaker (G.spk) on its 16 pt grid, in `box`.
static UIBezierPath *speaker(CGRect box) {
    CGFloat k = box.size.width / 16, x = box.origin.x, y = box.origin.y;
    UIBezierPath *p = [UIBezierPath bezierPath];
    CGPoint pts[] = {{1,5},{4,5},{8,1},{8,15},{4,11},{1,11}};
    [p moveToPoint:CGPointMake(x + pts[0].x * k, y + pts[0].y * k)];
    for (int i = 1; i < 6; i++) [p addLineToPoint:CGPointMake(x + pts[i].x * k, y + pts[i].y * k)];
    [p closePath];
    UIBezierPath *wave = [UIBezierPath bezierPathWithArcCenter:CGPointMake(x + 10 * k, y + 8 * k) radius:4 * k startAngle:-M_PI / 2.6 endAngle:M_PI / 2.6 clockwise:YES];
    CGPathRef stroked = CGPathCreateCopyByStrokingPath(wave.CGPath, NULL, 1.6 * k, kCGLineCapButt, kCGLineJoinMiter, 4);
    [p appendPath:[UIBezierPath bezierPathWithCGPath:stroked]];
    CGPathRelease(stroked);
    return p;
}

static void likedTile(CGRect box) {
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    CGContextClipToRect(c, box);
    CGFloat parts[8] = {0x45 / 255.0, 0x0A / 255.0, 0xF5 / 255.0, 1, 0xC4 / 255.0, 0xEF / 255.0, 0xD9 / 255.0, 1};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColorComponents(space, parts, NULL, 2);
    CGContextDrawLinearGradient(c, g, box.origin, CGPointMake(CGRectGetMaxX(box), CGRectGetMaxY(box)), 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(space);
    // the heart (G.heart), white, half the tile
    CGFloat side = box.size.width * 0.5, k = side / 16, x = CGRectGetMidX(box) - side / 2, y = CGRectGetMidY(box) - side / 2;
    UIBezierPath *heart = [UIBezierPath bezierPath];
    [heart moveToPoint:CGPointMake(x + 8 * k, y + 15 * k)];
    [heart addLineToPoint:CGPointMake(x + 1.5 * k, y + 8.5 * k)];
    [heart addArcWithCenter:CGPointMake(x + 4.75 * k, y + 5.6 * k) radius:3.9 * k startAngle:M_PI * 0.78 endAngle:-M_PI * 0.2 clockwise:YES];
    [heart addArcWithCenter:CGPointMake(x + 11.25 * k, y + 5.6 * k) radius:3.9 * k startAngle:-M_PI * 0.8 endAngle:M_PI * 0.22 clockwise:YES];
    [heart closePath];
    [SGRPodHex(0xFFFFFF, 1) setFill];
    [heart fill];
    CGContextRestoreGState(c);
}

void SGRPodDrawCover(CGRect cover, UIImage *art, BOOL liked) {
    if (liked) {
        likedTile(cover);
        return;
    }
    if (!art) {
        [SGRPodHex(0xE3E3E3, 1) setFill];
        UIRectFill(cover);
        return;
    }
    CGContextRef c = UIGraphicsGetCurrentContext();
    CGContextSaveGState(c);
    UIRectClip(cover);
    CGFloat scale = MAX(cover.size.width / MAX(1, art.size.width), cover.size.height / MAX(1, art.size.height));
    CGSize size = CGSizeMake(art.size.width * scale, art.size.height * scale);
    [art drawInRect:CGRectMake(CGRectGetMidX(cover) - size.width / 2, CGRectGetMidY(cover) - size.height / 2, size.width, size.height)];
    CGContextRestoreGState(c);
}

@implementation SGRPodRow
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.opaque = YES;
    self.backgroundColor = SGRPodHex(0xFFFFFF, 1);
    self.contentMode = UIViewContentModeRedraw;
    self.isAccessibilityElement = YES;
    [self addTarget:self action:@selector(sgr_tapped) forControlEvents:UIControlEventTouchUpInside];
    return self;
}
- (void)sgr_tapped { if (self.onTap) self.onTap(); }
- (BOOL)accessibilityActivate { [self sgr_tapped]; return YES; }
- (NSString *)accessibilityLabel { return self.title; }
- (void)setHighlighted:(BOOL)highlighted {
    BOOL was = self.highlighted;
    [super setHighlighted:highlighted];
    if (was != highlighted) [self setNeedsDisplay];
}

- (void)showTitle:(NSString *)title detail:(NSString *)detail art:(UIImage *)art {
    if ([title ?: @"" isEqualToString:_title ?: @""] && [detail ?: @"" isEqualToString:_detail ?: @""] && art == _art) return;
    _title = [title copy];
    _detail = [detail copy];
    _art = art;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    [self drawIn:self.bounds highlighted:self.highlighted];
}

- (void)drawIn:(CGRect)b highlighted:(BOOL)hi {
    CGFloat k = b.size.width / 348, H = b.size.height;
    BOOL two = _detail.length > 0;
    if (hi) SGRPodGradient(b, SGRPodHighlight(YES), SGRPodHighlight(NO));
    else {
        [SGRPodHex(0xFFFFFF, 1) setFill];
        UIRectFill(b);
    }
    [(hi ? SGRPodHighlight(NO) : SGRPodHex(0xD9D9D9, 1)) setFill];
    UIRectFill(CGRectMake(b.origin.x, CGRectGetMaxY(b) - 1, b.size.width, 1));
    UIColor *words = hi ? SGRPodHex(0xFFFFFF, 1) : ink(), *second = hi ? SGRPodHex(0xFFFFFF, 0.8) : dim();

    // the cover: 35 beside two lines, 29 beside one, centred in the row
    CGFloat x = 12 * k;
    if (_hasArt || _art || _likedArt) {
        CGFloat side = (two ? 35 : 29) * k;
        CGRect cover = CGRectMake(b.origin.x + 6 * k, b.origin.y + round((H - 1 - side) / 2), side, side);
        SGRPodDrawCover(cover, _art, _likedArt);
        x = (two ? 50 : 44) * k;
    } else if (_number.length) {
        UIFont *font = SGRPodFont(15 * k, NO);
        SGRPodWrite(_number, CGRectMake(b.origin.x + 6 * k, b.origin.y + (H - 1 - font.lineHeight) / 2, 24 * k, font.lineHeight), font, second, NSTextAlignmentRight);
        x = 40 * k;
    }

    // the arrow, the speaker, the count
    CGFloat end = b.size.width - 12 * k;
    UIFont *bold = SGRPodFont(15 * k, YES), *small = SGRPodFont(13 * k, NO);
    if (_chevron) {
        UIFont *arrow = SGRPodFont(16 * k, YES);
        SGRPodWrite(@"›", CGRectMake(b.origin.x + b.size.width - 22 * k, b.origin.y + (H - 1 - arrow.lineHeight) / 2, 12 * k, arrow.lineHeight), arrow, words, NSTextAlignmentRight);
        end = b.size.width - 26 * k;
    }
    if (_tick) {
        UIFont *check = SGRPodFont(16 * k, YES);
        SGRPodWrite(@"\u2713", CGRectMake(b.origin.x + b.size.width - 26 * k, b.origin.y + (H - 1 - check.lineHeight) / 2, 14 * k, check.lineHeight), check, words, NSTextAlignmentRight);
        end = b.size.width - 30 * k;
    }
    if (_playing) {
        [words setFill];
        [speaker(CGRectMake(b.origin.x + end - 14 * k, b.origin.y + (H - 1 - 14 * k) / 2, 14 * k, 14 * k)) fill];
        end -= 22 * k;
    }
    if (_right.length) {
        UIFont *count = SGRPodFont(15 * k, NO);
        CGFloat wide = ceil([_right sizeWithAttributes:@{NSFontAttributeName: count}].width);
        SGRPodWrite(_right, CGRectMake(b.origin.x + end - wide, b.origin.y + (H - 1 - count.lineHeight) / 2, wide, count.lineHeight), count, second, NSTextAlignmentRight);
        end -= wide + 8 * k;
    }
    CGFloat wide = MAX(0, end - x);
    if (two) {
        SGRPodWrite(_title, CGRectMake(b.origin.x + x, b.origin.y + 5 * k, wide, bold.lineHeight), bold, words, NSTextAlignmentLeft);
        SGRPodWrite(_detail, CGRectMake(b.origin.x + x, b.origin.y + 24 * k, wide, small.lineHeight), small, second, NSTextAlignmentLeft);
    } else SGRPodWrite(_title, CGRectMake(b.origin.x + x, b.origin.y + (H - 1 - bold.lineHeight) / 2, wide, bold.lineHeight), bold, words, NSTextAlignmentLeft);
}
@end

BOOL SGRPodDrawRowHighlighted(UIView *row, CGRect bounds) {
    SGRPodRow *pod = [row isKindOfClass:SGRPodRow.class] ? (SGRPodRow *)row : nil;
    if (!pod) for (UIView *sub in row.subviews.reverseObjectEnumerator) if ([sub isKindOfClass:SGRPodRow.class] && !sub.hidden) { pod = (SGRPodRow *)sub; break; }
    if (!pod) return NO;
    [pod drawIn:bounds highlighted:YES];
    return YES;
}

UIView *SGRPodSkinOf(UIView *row) {
    if ([row isKindOfClass:SGRPodRow.class]) return row;
    for (UIView *sub in row.subviews.reverseObjectEnumerator) if ([sub isKindOfClass:SGRPodRow.class] && !sub.hidden) return sub;
    return row;
}

NSArray<UIView *> *SGRPodTapRowsIn(UIView *root) {
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    SGForEachView(root, ^(UIView *v) {
        if (![v isKindOfClass:SGRPodRow.class] || !v.userInteractionEnabled || !v.window || v.hidden || v.alpha < 0.05 || !((SGRPodRow *)v).onTap) return;
        for (UIView *up = v.superview; up; up = up.superview) if (up.hidden || up.alpha < 0.05) return;
        [rows addObject:v];
    });
    return rows;
}

void SGRPodDrawHeading(CGRect box, NSString *words) {
    CGFloat k = box.size.width / 348;
    [SGRPodHex(0xEEF1F4, 1) setFill];
    UIRectFill(box);
    [SGRPodHex(0xD9D9D9, 1) setFill];
    UIRectFill(CGRectMake(box.origin.x, CGRectGetMaxY(box) - 1, box.size.width, 1));
    UIFont *font = SGRPodFont(12 * k, YES);
    SGRPodWrite(words.uppercaseString, CGRectMake(box.origin.x + 10 * k, box.origin.y + (box.size.height - 1 - font.lineHeight) / 2, box.size.width - 20 * k, font.lineHeight), font, SGRPodHex(0x5A6470, 1), NSTextAlignmentLeft);
}

UIImage *SGRPodPictureIn(UIView *root, CGFloat least) {
    __block UIImageView *best = nil;
    SGForEachView(root, ^(UIView *v) {
        if (![v isKindOfClass:UIImageView.class] || !((UIImageView *)v).image || v.bounds.size.width < least) return;
        UIImage *image = ((UIImageView *)v).image;
        if (image.isSymbolImage || image.renderingMode == UIImageRenderingModeAlwaysTemplate) return;
        if (!best || v.bounds.size.width > best.bounds.size.width) best = (UIImageView *)v;
    });
    return best.image;
}
