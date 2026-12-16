#import <CoreImage/CoreImage.h>
#import "Core/SGCore.h"
#import "Settings/SGPageStyle.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LocalFiles/LocalFiles.h"
#import "Headers/SPTPlayer.h"
#import "Redesigned/Kit/SGRBridges.h"
#import "SGRLyricsShareCard.h"
#import "LyricsLook.h"

static const CGSize kCard = {1080, 1350};
static const CGFloat kPaneInset = 72, kPad = 56, kCoverSide = 168, kPaneRadius = 56;

static UIImage *blurred(UIImage *image, CGFloat radius) {
    if (!image.CGImage) return nil;
    CIImage *input = [CIImage imageWithCGImage:image.CGImage];
    CIImage *output = [[[input imageByClampingToExtent] imageByApplyingGaussianBlurWithSigma:radius]
                       imageByApplyingFilter:@"CIColorControls" withInputParameters:@{kCIInputSaturationKey: @1.4}];
    output = [output imageByCroppingToRect:input.extent];
    CGImageRef cg = [[CIContext contextWithOptions:nil] createCGImage:output fromRect:input.extent];
    if (!cg) return image;
    UIImage *result = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return result;
}

static void drawFill(UIImage *image, CGRect rect) {
    if (!image) return;
    CGFloat scale = MAX(rect.size.width / image.size.width, rect.size.height / image.size.height);
    CGSize size = CGSizeMake(image.size.width * scale, image.size.height * scale);
    [image drawInRect:CGRectMake(CGRectGetMidX(rect) - size.width / 2, CGRectGetMidY(rect) - size.height / 2, size.width, size.height)];
}

// The lines at the largest size from 64 pt down that fits `height`.
static NSAttributedString *linesText(NSArray<NSString *> *lines, CGFloat width, CGFloat height, CGFloat *used) {
    NSString *text = [lines componentsJoinedByString:@"\n"];
    for (CGFloat size = 64; size >= 30; size -= 4) {
        NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
        paragraph.lineSpacing = round(size * 0.18);
        paragraph.paragraphSpacing = round(size * 0.35);
        NSAttributedString *made = [[NSAttributedString alloc] initWithString:text attributes:@{
            NSFontAttributeName: SGRLyricsFont(size, UIFontWeightBold), NSForegroundColorAttributeName: UIColor.whiteColor,
            NSParagraphStyleAttributeName: paragraph}];
        CGRect bounds = [made boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX) options:NSStringDrawingUsesLineFragmentOrigin context:nil];
        if (bounds.size.height <= height || size <= 30) {
            *used = ceil(bounds.size.height);
            return made;
        }
    }
    return nil;
}

UIImage *SGRLyricsShareCardImage(NSArray<NSString *> *lines, UIImage *cover, NSString *title, NSString *artist) {
    UIImage *field = blurred(cover, 40);
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
    format.scale = 1;
    format.opaque = YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:kCard format:format] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        CGRect card = (CGRect){CGPointZero, kCard};
        [UIColor.blackColor setFill];
        UIRectFill(card);
        drawFill(field, card);
        [[UIColor colorWithWhite:0 alpha:0.3] setFill];
        UIRectFillUsingBlendMode(card, kCGBlendModeNormal);

        // Measure the pane's content first: the header, then the lines in what room is left.
        CGFloat inner = kCard.width - 2 * kPaneInset - 2 * kPad;
        CGFloat maxPane = kCard.height - 2 * kPaneInset - 80;
        CGFloat used = 0;
        NSAttributedString *body = linesText(lines, inner, maxPane - 2 * kPad - kCoverSide - kPad, &used);
        CGFloat paneHeight = kPad + kCoverSide + kPad + used + kPad;
        CGRect pane = CGRectMake(kPaneInset, round((kCard.height - 60 - paneHeight) / 2), kCard.width - 2 * kPaneInset, paneHeight);
        UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:pane cornerRadius:kPaneRadius];

        // The glass: the field again, blurred further and lifted, inside the pane; a soft sheen from the top and an edge.
        CGContextSaveGState(c);
        CGContextSetShadowWithColor(c, CGSizeMake(0, 24), 60, [UIColor colorWithWhite:0 alpha:0.35].CGColor);
        [[UIColor colorWithWhite:0 alpha:0.01] setFill];
        [shape fill];
        CGContextRestoreGState(c);
        CGContextSaveGState(c);
        [shape addClip];
        drawFill(blurred(field, 30) ?: field, card);
        [[UIColor colorWithWhite:1 alpha:0.12] setFill];
        [shape fill];
        NSArray *sheen = @[(id)[UIColor colorWithWhite:1 alpha:0.22].CGColor, (id)[UIColor colorWithWhite:1 alpha:0].CGColor];
        CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)sheen, (CGFloat[]){0, 1});
        CGContextDrawLinearGradient(c, gradient, pane.origin, CGPointMake(pane.origin.x, pane.origin.y + pane.size.height * 0.45), 0);
        CGGradientRelease(gradient);
        CGContextRestoreGState(c);
        [[UIColor colorWithWhite:1 alpha:0.32] setStroke];
        shape.lineWidth = 2;
        [shape stroke];

        // The header: the cover, then the title over the artist beside it.
        CGRect coverRect = CGRectMake(CGRectGetMinX(pane) + kPad, CGRectGetMinY(pane) + kPad, kCoverSide, kCoverSide);
        CGContextSaveGState(c);
        [[UIBezierPath bezierPathWithRoundedRect:coverRect cornerRadius:24] addClip];
        if (cover) drawFill(cover, coverRect);
        else { [[UIColor colorWithWhite:1 alpha:0.2] setFill]; UIRectFill(coverRect); }
        CGContextRestoreGState(c);
        CGFloat textX = CGRectGetMaxX(coverRect) + 36, textWidth = CGRectGetMaxX(pane) - kPad - textX;
        NSMutableParagraphStyle *clip = [NSMutableParagraphStyle new];
        clip.lineBreakMode = NSLineBreakByTruncatingTail;
        NSDictionary *titleStyle = @{NSFontAttributeName: [UIFont systemFontOfSize:46 weight:UIFontWeightBold],
                                     NSForegroundColorAttributeName: UIColor.whiteColor, NSParagraphStyleAttributeName: clip};
        NSDictionary *artistStyle = @{NSFontAttributeName: [UIFont systemFontOfSize:36 weight:UIFontWeightMedium],
                                      NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.72], NSParagraphStyleAttributeName: clip};
        CGFloat middle = CGRectGetMidY(coverRect);
        [(title ?: @"") drawWithRect:CGRectMake(textX, middle - 60, textWidth, 58) options:NSStringDrawingUsesLineFragmentOrigin attributes:titleStyle context:nil];
        [(artist ?: @"") drawWithRect:CGRectMake(textX, middle + 6, textWidth, 46) options:NSStringDrawingUsesLineFragmentOrigin attributes:artistStyle context:nil];

        [body drawWithRect:CGRectMake(CGRectGetMinX(pane) + kPad, CGRectGetMaxY(coverRect) + kPad, inner, used + 4)
                   options:NSStringDrawingUsesLineFragmentOrigin context:nil];

        NSDictionary *footStyle = @{NSFontAttributeName: [UIFont systemFontOfSize:30 weight:UIFontWeightSemibold],
                                    NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.6]};
        NSString *foot = @"Spotifried";
        CGSize footSize = [foot sizeWithAttributes:footStyle];
        [foot drawAtPoint:CGPointMake((kCard.width - footSize.width) / 2, CGRectGetMaxY(pane) + 40) withAttributes:footStyle];
    }];
}

void SGRShareLyricLines(NSArray<NSString *> *lines, NSString *trackID, UIView *from) {
    if (!lines.count) return;
    NSDictionary *local = trackID ? SGLocalFileInfo(trackID) : nil;
    SPTPlayerTrack *track = trackID && !local ? SGKaraokeTrackFor(trackID) : nil;
    NSString *title = local ? local[@"title"] : track.trackTitle, *artist = local ? local[@"artist"] : track.artistName;
    UIImage *cover = SGRNowPlayingArtwork(NULL, NULL);
    UIImage *card = SGRLyricsShareCardImage(lines, cover, [title isKindOfClass:NSString.class] ? title : nil,
                                            [artist isKindOfClass:NSString.class] ? artist : nil);
    SGLog(@"lyrics card: %lu lines of %@, %.0fx%.0f", (unsigned long)lines.count, trackID, card.size.width, card.size.height);
    // As a named PNG in the app's temporary folder (cleared by iOS), so what is sent has a name.
    NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"Lyrics.png"]];
    BOOL written = [UIImagePNGRepresentation(card) writeToURL:file atomically:YES];
    UIViewController *top = SGTopController();
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[written ? file : card] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = from ?: top.view;
    [top presentViewController:sheet animated:YES completion:nil];
}
