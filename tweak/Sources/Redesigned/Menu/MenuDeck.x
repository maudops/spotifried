// Spotify's Settings drawn as Amp '97's windows and Terminal's panes, to the concept approved on 2026-12-11
// (docs/concepts/menus/index.html): a canvas over Spotify's cells, which keep every touch and the data. The sheets (sort,
// create, a song's and a page's ⋯) are the mod's own now: Menu/DeckMenus.x.
//
// Trees (out/phone-tools/amp-m3sort, amp-m4plus, amp-m9settings, 2026-12-11):
//   sort: SPTSortingFilteringPickerViewController in a UIKit page sheet; its view holds SPTSortingFilteringPicker.tableview
//         (a "Sort by" header, then SPTSortingFilteringRuleTableViewCell rows 38 high, the chosen one with a tick image) and
//         SPTSortingFilteringPicker.cancel. UIKit's _UIGrabber sits over it.
//   create: PlaylistCreation_SheetPageImpl.BICreatePlaylistSheetViewController in Spotify's sheet (sheet-view, a 24 high
//         GrabberView on top); rows are Components.UI.CreateMenuItemRow, 73 high, whose label says "Name, detail".
//   settings: SettingsListCollectionView, one Element_List.CollectionViewCell a row; the tiles are QuickSettingsButton
//         ("Data saver mode, Automatic"), a row an Encore.ListRow ("Account, Username, Email").
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "MenuDeck.h"
#import "DeckSheet.h"

BOOL SGRMenuDeckOn(void) { return SGRDeckTheme(); }
static BOOL amp(void) { return SGRDeckTheme() && !SGRTermTheme(); }

static char kCanvasKey, kSigKey;

#pragma mark - reading Spotify's views

static NSArray<NSString *> *wordsIn(UIView *view) {
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    SGForEachView(view, ^(UIView *sub) {
        if ([sub isKindOfClass:UILabel.class] && !sub.hidden && ((UILabel *)sub).text.length) [words addObject:((UILabel *)sub).text];
    });
    return words;
}

static void collect(UIView *root, BOOL (^match)(UIView *), NSMutableArray<UIView *> *into) {
    for (UIView *sub in root.subviews) {
        if (match(sub)) [into addObject:sub];
        else collect(sub, match, into);
    }
}

// "Name, detail, more" as the name and "detail · more".
static NSString *nameOf(NSString *said, NSString **detail) {
    NSRange comma = [said rangeOfString:@", "];
    if (comma.location == NSNotFound) {
        if (detail) *detail = nil;
        return said;
    }
    if (detail) *detail = [[said substringFromIndex:NSMaxRange(comma)] stringByReplacingOccurrencesOfString:@", " withString:@" · "];
    return [said substringToIndex:comma.location];
}

// The canvas drawn over `host`, on top of everything in it; drawn again only when `sig` changes.
static SGRTermCanvas *canvasOver(UIView *host, CGRect frame, NSString *sig, void (^draw)(CGSize)) {
    SGRTermCanvas *canvas = objc_getAssociatedObject(host, &kCanvasKey);
    if (!canvas) {
        canvas = [SGRTermCanvas new];
        canvas.accessibilityIdentifier = @"SGR.Menu.Deck";
        objc_setAssociatedObject(host, &kCanvasKey, canvas, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (canvas.superview != host) [host addSubview:canvas];
    else if (host.subviews.lastObject != canvas) [host bringSubviewToFront:canvas];
    canvas.hidden = NO;
    if (!CGRectEqualToRect(canvas.frame, frame)) canvas.frame = frame;
    NSString *was = objc_getAssociatedObject(canvas, &kSigKey);
    if (![was isEqualToString:sig]) {
        objc_setAssociatedObject(canvas, &kSigKey, sig, OBJC_ASSOCIATION_COPY_NONATOMIC);
        canvas.draw = draw;
        [canvas setNeedsDisplay];
    }
    return canvas;
}

#pragma mark - Settings

static NSArray<NSString *> *tilesOf(UIView *cell, NSMutableArray<NSValue *> *frames) {
    NSMutableArray<UIView *> *tiles = [NSMutableArray array];
    collect(cell, ^BOOL(UIView *v) { return [v.accessibilityIdentifier isEqualToString:@"QuickSettingsButton"]; }, tiles);
    [tiles sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return [@([a convertPoint:CGPointZero toView:cell].x) compare:@([b convertPoint:CGPointZero toView:cell].x)];
    }];
    NSMutableArray<NSString *> *said = [NSMutableArray array];
    for (UIView *tile in tiles) {
        [frames addObject:[NSValue valueWithCGRect:[tile convertRect:tile.bounds toView:cell]]];
        [said addObject:tile.accessibilityLabel ?: @""];
    }
    return said;
}

void SGRMenuDeckSettingsClear(UICollectionViewCell *cell) {
    UIView *canvas = objc_getAssociatedObject(cell, &kCanvasKey);
    canvas.hidden = YES;
}

void SGRMenuDeckSettingsCell(UICollectionViewCell *cell, BOOL quick, BOOL alone, BOOL first, BOOL last, NSInteger number) {
    if (cell.bounds.size.height < 1) {
        SGRMenuDeckSettingsClear(cell);
        return;
    }
    BOOL isAmp = amp();
    if (quick) {
        NSMutableArray<NSValue *> *frames = [NSMutableArray array];
        NSArray<NSString *> *said = tilesOf(cell, frames);
        NSString *sig = [NSString stringWithFormat:@"q%@%@%@", NSStringFromCGSize(cell.bounds.size), [said componentsJoinedByString:@"|"], frames];
        canvasOver(cell, cell.bounds, sig, ^(CGSize size) {
            CGRect all = CGRectMake(0, 0, size.width, size.height);
            if (isAmp) {
                SGRDeckFill(all, SGRDeckChassis);
                SGRDeckWindow(CGRectMake(0, 0, size.width, size.height - 4));
                SGRDeckCaption(CGRectMake(0, 2, size.width, 20), @"Modes");
            } else {
                SGRTermFill(all, SGRTermPaper);
                SGRTermPane(CGRectMake(0, 8, size.width, size.height - 12), @"1", @"modes", nil);
            }
            CGFloat gap = 6, wide = (size.width - 16 - gap * (said.count - 1)) / MAX(1, said.count);
            for (NSUInteger i = 0; i < said.count; i++) {
                NSString *value = nil, *name = nameOf(said[i], &value);
                name = [name stringByReplacingOccurrencesOfString:@" mode" withString:@""];
                BOOL on = value.length && ![value.lowercaseString isEqualToString:@"off"];
                CGRect key = CGRectMake(8 + i * (wide + gap), 24, wide, size.height - 34);
                if (isAmp) {
                    SGRDeckKeyFace(key, NO);
                    SGRDeckLight(CGPointMake(key.origin.x + 6, key.origin.y + 6), on);
                    SGRDeckDrawGlyph(SGRMenuGlyph(said[i]), CGRectMake(key.origin.x + 16, key.origin.y, 20, key.size.height), 16, 2, SGRDeckAmber);
                    SGRDeckWrite(name, CGRectMake(key.origin.x + 42, CGRectGetMidY(key) - 13, key.size.width - 48, 14), 9, 1.5, SGRDeckWhite, NSTextAlignmentLeft);
                    SGRDeckWrite(value, CGRectMake(key.origin.x + 42, CGRectGetMidY(key) + 1, key.size.width - 48, 12), 8, 1.5, SGRDeckGrey, NSTextAlignmentLeft);
                } else {
                    SGRTermWrite(name.lowercaseString, CGRectMake(key.origin.x + 6, key.origin.y, key.size.width - 12, 18), 13, NO, SGRTermBright, NSTextAlignmentLeft);
                    NSString *shown = on ? value.lowercaseString : [NSString stringWithFormat:@"[ %@ ]", value.lowercaseString ?: @"off"];
                    CGFloat w = SGRTermWidth(shown, 13, NO) + (on ? 10 : 0);
                    CGRect v = CGRectMake(key.origin.x + 6, key.origin.y + 22, MIN(w, key.size.width - 12), 18);
                    if (on) SGRTermFill(v, SGRTermBright);
                    SGRTermWrite(shown, on ? CGRectInset(v, 5, 0) : v, 13, NO, on ? SGRTermOnTop : SGRTermDim, NSTextAlignmentLeft);
                }
            }
        });
        return;
    }
    NSString *said = nil;
    NSMutableArray<UIView *> *rows = [NSMutableArray array];
    collect(cell, ^BOOL(UIView *v) { return v.accessibilityLabel.length > 0; }, rows);
    said = rows.firstObject.accessibilityLabel ?: wordsIn(cell).firstObject ?: @"";
    NSString *detail = nil, *name = nameOf(said, &detail);
    NSString *sig = [NSString stringWithFormat:@"r%@%@%d%d%d%ld", NSStringFromCGSize(cell.bounds.size), said, alone, first, last, (long)number];
    canvasOver(cell, cell.bounds, sig, ^(CGSize size) {
        CGRect all = CGRectMake(0, 0, size.width, size.height);
        if (alone) {
            CGRect key = CGRectMake(0, 12, size.width, size.height - 16);
            if (isAmp) {
                SGRDeckFill(all, SGRDeckChassis);
                SGRDeckKeyFace(key, NO);
                SGRDeckWrite(name, key, 11, 2, SGRDeckWhite, NSTextAlignmentCenter);
            } else {
                SGRTermFill(all, SGRTermPaper);
                SGRTermBox(key);
                SGRTermWrite(name.lowercaseString, key, 13, YES, SGRTermHot, NSTextAlignmentCenter);
            }
            return;
        }
        CGFloat top = first ? 26 : 0, bottom = last ? size.height - 8 : size.height, mid = round((top + bottom) / 2);
        if (isAmp) {
            SGRDeckFill(all, SGRDeckChassis);
            SGRDeckWindow(CGRectMake(0, first ? 0 : -40, size.width, (last ? size.height : size.height + 40) - (first ? 0 : -40)));
            SGRDeckLCD(CGRectMake(8, first ? 24 : -40, size.width - 16, (last ? size.height - 6 : size.height + 40) - (first ? 24 : -40)));
            if (first) SGRDeckCaption(CGRectMake(0, 2, size.width, 20), @"Options");
            if (!last) SGRDeckFill(CGRectMake(10, size.height - 1, size.width - 20, 1), SGRDeckPanel);
            if (number > 0) SGRDeckWrite([NSString stringWithFormat:@"%02ld.", (long)number], CGRectMake(18, top, 34, bottom - top), 10, 1.5, SGRDeckGrey, NSTextAlignmentLeft);
            SGRDeckDrawGlyph(SGRMenuGlyph(name), CGRectMake(52, top, 20, bottom - top), 18, 2, SGRDeckAmber);
            if (detail.length) {
                SGRDeckWrite(name, CGRectMake(82, mid - 15, size.width - 82 - 30, 16), 11, 2, SGRDeckWhite, NSTextAlignmentLeft);
                SGRDeckWrite(detail, CGRectMake(82, mid + 2, size.width - 82 - 30, 13), 8, 1.5, SGRDeckGrey, NSTextAlignmentLeft);
            } else {
                SGRDeckWrite(name, CGRectMake(82, top, size.width - 82 - 30, bottom - top), 11, 2, SGRDeckWhite, NSTextAlignmentLeft);
            }
            SGRDeckWrite(@"›", CGRectMake(size.width - 28, top, 14, bottom - top), 12, 0, SGRDeckGrey, NSTextAlignmentCenter);
        } else {
            SGRTermFill(all, SGRTermPaper);
            SGRTermPane(CGRectMake(0, first ? 10 : -60, size.width, (last ? size.height - 4 : size.height + 60) - (first ? 10 : -60)), first ? @"2" : nil, first ? @"tree" : nil, nil);
            if (first) SGRTermWrite(@".", CGRectMake(14, 16, 12, 12), 13, NO, SGRTermDim, NSTextAlignmentLeft);
            SGRTermWrite(last ? @"└──" : @"├──", CGRectMake(14, mid - 9, 36, 18), 13, NO, SGRTermDim, NSTextAlignmentLeft);
            if (!last) SGRTermWrite(@"│", CGRectMake(14, mid + 9, 12, size.height - mid - 9), 13, NO, SGRTermDim, NSTextAlignmentLeft);
            if (!first) SGRTermWrite(@"│", CGRectMake(14, 0, 12, mid - 9), 13, NO, SGRTermDim, NSTextAlignmentLeft);
            NSString *folder = [name.lowercaseString componentsSeparatedByString:@" "].firstObject;
            folder = [[folder stringByTrimmingCharactersInSet:NSCharacterSet.punctuationCharacterSet] stringByAppendingString:@"/"];
            if (detail.length) {
                SGRTermWrite(folder, CGRectMake(52, mid - 17, size.width - 52 - 30, 18), 13, YES, SGRTermBright, NSTextAlignmentLeft);
                SGRTermWrite(detail.lowercaseString, CGRectMake(52, mid + 1, size.width - 52 - 30, 16), 11, NO, SGRTermDim, NSTextAlignmentLeft);
            } else {
                SGRTermWrite(folder, CGRectMake(52, mid - 9, size.width - 52 - 30, 18), 13, YES, SGRTermBright, NSTextAlignmentLeft);
            }
            SGRTermWrite(@">", CGRectMake(size.width - 26, mid - 9, 12, 18), 13, NO, SGRTermDim, NSTextAlignmentLeft);
        }
    });
}

// The Create tab's sheet, the same rows in another page of Spotify's
%ctor {
    if (!SGRedesignedUI() || !SGRDeckTheme()) return;
    %init;
}
