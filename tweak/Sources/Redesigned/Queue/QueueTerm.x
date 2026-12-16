// The queue in the Terminal theme, to the concept of 2026-12-13 (docs/concepts/terminal/pages.html, "queue: jobs"): the
// song that plays a pane of its own, "1 fg", filled in the hot ink with the time it has left; the songs after it the "2 jobs"
// pane, "[n]", a cover in dots, the name and artist and "waiting" (added by the owner) or "stopped" (the rest of the
// context); shuffle, repeat and the timer as keys. Each is a canvas over Spotify's view that lets every touch through, so
// the play button, dragging to reorder and the keys stay Spotify's own. Recorded tree: out/map/46-queue.tree.
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Kit/SGRTermPage.h"
#import "Shared/Player/PlayerState.h"

static char kCanvasKey, kArtKey, kStateKey;

static UIView *withId(UIView *root, NSString *identifier) {
    if ([root.accessibilityIdentifier isEqualToString:identifier]) return root;
    for (UIView *sub in root.subviews) {
        UIView *found = withId(sub, identifier);
        if (found) return found;
    }
    return nil;
}

static SGRTermCanvas *canvasOver(UIView *host) {
    SGRTermCanvas *canvas = objc_getAssociatedObject(host, &kCanvasKey);
    if (!canvas) {
        canvas = [SGRTermCanvas new];
        objc_setAssociatedObject(host, &kCanvasKey, canvas, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    SGRTermOver(canvas, host);
    return canvas;
}

static SGRTermArt *artIn(SGRTermCanvas *canvas, UIView *row, CGRect frame) {
    SGRTermArt *art = objc_getAssociatedObject(canvas, &kArtKey);
    if (!art) {
        art = [SGRTermArt new];
        objc_setAssociatedObject(canvas, &kArtKey, art, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [canvas addSubview:art];
    }
    if (!CGRectEqualToRect(art.frame, frame)) art.frame = frame;
    UIView *cover = withId(row, @"Encore.ImageView");
    art.hidden = !cover;
    if (cover) [art showPictureOf:cover];
    return art;
}

static NSString *left(void) {
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position, length = state.duration;
    if (!isfinite(at) || !isfinite(length) || length <= 0) return nil;
    long rest = MAX(0, (long)(length - at));
    return [NSString stringWithFormat:@"%ld:%02ld left", rest / 60, rest % 60];
}

// Spotify's pills and plates (the edit button, its toolbar's, the plates under the keys) take the look's corners: square
// unless riced. The mod's own canvases draw their own.
static void squareIn(UIView *root, CGFloat radius) {
    if ([root isKindOfClass:SGRTermCanvas.class]) return;
    if (root.layer.cornerRadius > radius) root.layer.cornerRadius = radius;
    for (UIView *sub in root.subviews) squareIn(sub, radius);
}

#pragma mark - the song that plays

%hook _TtC14Queue_ViewImpl19QueueViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (view.window) {
        squareIn(view, SGRTermRadius());
        if (SGRTermRadius() == 0) SGRSquareSheet((UIViewController *)self, view);
    }
    UIView *row = withId(view, @"TrackRowQueue.Header");
    UIView *host = row.superview;   // the row and the play button beside it, 390 wide (46-queue.tree)
    if (!host || host.bounds.size.width < 200) return;
    SGRTermCanvas *canvas = canvasOver(host);
    __weak UIView *weakRow = row;
    if (!canvas.draw) {
        canvas.draw = ^(CGSize size) {
            UIView *source = weakRow;
            CGRect pane = CGRectMake(12, 8, size.width - 24, size.height - 8);
            SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
            SGRTermPane(pane, @"1", @"fg", SGPlayerState().isPaused ? @"stopped" : @"running");
            CGFloat edge = SGRTermEdge();
            CGRect fill = CGRectInset(pane, edge + 4, edge + 4);
            SGRTermFill(fill, SGRTermHot);
            SGRTermWrite(@"[1]", CGRectMake(fill.origin.x + 8, fill.origin.y, 30, fill.size.height), 13, NO, SGRTermOnTop, NSTextAlignmentLeft);
            CGFloat x = fill.origin.x + 88, wide = CGRectGetMaxX(fill) - 90 - x;
            UIView *title = withId(source, @"Track.Row.Content.Title"), *artist = withId(source, @"Track.Row.Content.Subtitle");
            SGRTermWrite(SGRTermTextIn(title), CGRectMake(x, CGRectGetMidY(fill) - 17, wide, 16), 13, YES, SGRTermOnTop, NSTextAlignmentLeft);
            SGRTermWrite(SGRTermTextIn(artist), CGRectMake(x, CGRectGetMidY(fill) + 1, wide, 16), 12, NO, SGRTermOnTop, NSTextAlignmentLeft);
            SGRTermWrite(left(), CGRectMake(CGRectGetMaxX(fill) - 92, fill.origin.y, 84, fill.size.height), 12, NO, SGRTermOnTop, NSTextAlignmentRight);
        };
        // the time left, once a second
        __weak SGRTermCanvas *weakCanvas = canvas;
        NSTimer *timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) {
            SGRTermCanvas *me = weakCanvas;
            if (!me) [t invalidate];
            else if (me.window) [me setNeedsDisplay];
        }];
        [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    }
    CGFloat edge = SGRTermEdge();
    artIn(canvas, row, CGRectMake(12 + edge + 4 + 40, 8 + edge + 4 + 2, 40, 40));
    [canvas setNeedsDisplay];
}
%end

#pragma mark - the songs after it

static UITableView *tableOf(UIView *cell) {
    for (UIView *up = cell.superview; up; up = up.superview) if ([up isKindOfClass:UITableView.class]) return (UITableView *)up;
    return nil;
}

%hook _TtC14Queue_ViewImpl9QueueCell
- (void)layoutSubviews {
    %orig;
    UITableViewCell *cell = (UITableViewCell *)self;
    UITableView *table = tableOf(cell);
    NSIndexPath *path = [table indexPathForCell:cell];
    UIView *row = withId(cell, @"TrackRowQueue.Cell");
    if (!table || !path || !row) return;
    NSInteger sections = table.numberOfSections, before = 0, total = 0;
    for (NSInteger s = 0; s < sections; s++) {
        NSInteger rows = [table numberOfRowsInSection:s];
        if (s < path.section) before += rows;
        total += rows;
    }
    BOOL top = before + path.row == 0, last = before + path.row == total - 1;
    // Added by the owner while the context has its own after: taken from the sections, which the trace shows on the phone.
    BOOL waiting = sections > 1 && path.section < sections - 1;
    NSString *state = [NSString stringWithFormat:@"%ld|%d|%d|%d", (long)(before + path.row + 2), top, last, waiting];
    if (![objc_getAssociatedObject(cell, &kStateKey) isEqualToString:state]) {
        objc_setAssociatedObject(cell, &kStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGTrace(@"termqueue", @"row %@: section %ld of %ld, row %ld", state, (long)path.section, (long)sections, (long)path.row);
    }
    SGRTermCanvas *canvas = canvasOver(cell);
    __weak UIView *weakRow = row;
    NSInteger number = before + path.row + 2;
    canvas.draw = ^(CGSize size) {
        UIView *source = weakRow;
        CGFloat edge = SGRTermEdge(), y = top ? 14 : 0, l = 16 + edge, r = size.width - l;
        SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
        SGRTermSides(size, y, size.height + (last ? 0 : 60));
        if (top) {
            CGContextSaveGState(UIGraphicsGetCurrentContext());
            UIRectClip(CGRectMake(0, 0, size.width, y + 4));
            SGRTermPane(CGRectMake(12, 8, size.width - 24, 200), @"2", @"jobs", [NSString stringWithFormat:@"%ld", (long)total]);
            CGContextRestoreGState(UIGraphicsGetCurrentContext());
        }
        if (last) SGRTermFoot(size);
        else SGRTermDots(l, size.height - 1, r - l);
        CGFloat mid = y + (size.height - y - (last ? 12 : 0)) / 2;
        SGRTermWrite([NSString stringWithFormat:@"[%ld]", (long)number], CGRectMake(l + 6, mid - 8, 34, 16), 12, NO, SGRTermDim, NSTextAlignmentLeft);
        CGFloat x = l + 92, wide = r - 100 - x;
        SGRTermWrite(SGRTermTextIn(withId(source, @"Track.Row.Content.Title")), CGRectMake(x, mid - 17, wide, 16), 13, YES, SGRTermBright, NSTextAlignmentLeft);
        SGRTermWrite(SGRTermTextIn(withId(source, @"Track.Row.Content.Subtitle")), CGRectMake(x, mid + 1, wide, 16), 12, NO, SGRTermDim, NSTextAlignmentLeft);
        SGRTermWrite(waiting ? @"waiting" : @"stopped", CGRectMake(r - 96, mid - 8, 60, 16), 12, NO, waiting ? SGRTermBright : SGRTermDim, NSTextAlignmentRight);
        SGRTermWrite(@"≡", CGRectMake(r - 26, mid - 8, 18, 16), 14, NO, SGRTermDim, NSTextAlignmentCenter);
    };
    CGFloat y = top ? 14 : 0, mid = y + (cell.bounds.size.height - y - (last ? 12 : 0)) / 2;
    artIn(canvas, row, CGRectMake(16 + SGRTermEdge() + 44, round(mid - 20), 40, 40));
    [canvas setNeedsDisplay];
}
%end

#pragma mark - shuffle, repeat, the timer

%hook _TtC14Queue_ViewImpl20SessionModifiersView
- (void)layoutSubviews {
    %orig;
    UIView *bar = (UIView *)self;
    for (NSString *identifier in @[@"Queue.SessionModifier.Shuffle", @"Queue.SessionModifier.Repeat", @"Queue.SessionModifier.SleepTimer"]) {
        UIView *button = withId(bar, identifier), *plate = button.superview;   // the button and its plate of 10% white
        if (!plate) continue;
        SGRTermCanvas *canvas = canvasOver(plate);
        NSString *name = [identifier hasSuffix:@"Shuffle"] ? @"shuf" : [identifier hasSuffix:@"Repeat"] ? @"rep" : @"timer";
        NSString *glyph = [identifier hasSuffix:@"Shuffle"] ? SGRTermShuffle : [identifier hasSuffix:@"Repeat"] ? SGRTermRepeat : nil;
        canvas.draw = ^(CGSize size) {
            SGRTermFill(CGRectMake(0, 0, size.width, size.height), SGRTermPaper);
            CGRect box = CGRectMake(0, 0, size.width, size.height);
            SGRTermBox(box);
            CGFloat word = SGRTermWidth(name, 13, YES), x = round((size.width - (glyph ? 24 : 0) - word) / 2);
            if (glyph) SGRTermGlyph(glyph, CGRectMake(x, 0, 16, size.height), 16, SGRTermBright);
            SGRTermWrite(name, CGRectMake(x + (glyph ? 24 : 0), 0, word + 2, size.height), 13, YES, SGRTermBright, NSTextAlignmentLeft);
        };
        if (plate.layer.cornerRadius != SGRTermRadius()) plate.layer.cornerRadius = SGRTermRadius();
        [canvas setNeedsDisplay];
    }
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRTermTheme()) return;
    %init;
    SGRequireClasses(@[@"_TtC14Queue_ViewImpl19QueueViewController", @"_TtC14Queue_ViewImpl9QueueCell", @"_TtC14Queue_ViewImpl20SessionModifiersView"]);
}
