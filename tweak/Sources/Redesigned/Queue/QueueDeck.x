// The queue in Amp '97, to the concept of 2026-12-13 (docs/concepts/amp/pages.html, "queue: the enqueue list"): the sheet a
// steel window with square corners, its title row the "enqueue" caption between gold grooves and the edit key; the song
// that plays a "now playing" heading over a blue row; the songs after it numbered LCD rows in lime, the first under an
// "up next" heading with the count; shuffle, repeat and the timer steel keys with their lights. Each is a canvas over
// Spotify's view that lets every touch through, so the play button, the edit key, dragging to reorder and the keys stay
// Spotify's own. Recorded tree: out/map/46-queue.tree, and the phone's of 2026-12-13 (0.102.33's trace, termqueue).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Redesigned/Kit/SGRTermPage.h"
#import "Shared/Player/PlayerState.h"

static char kCanvasKey;
static const CGFloat kSide = 8;   // the window's steel either side of the LCD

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

static NSString *textIn(UIView *view) {
    if ([view isKindOfClass:UILabel.class]) return ((UILabel *)view).text;
    for (UIView *sub in view.subviews) {
        NSString *text = textIn(sub);
        if (text.length) return text;
    }
    return nil;
}

static NSString *songOf(UIView *row) {
    NSString *title = textIn(withId(row, @"Track.Row.Content.Title")), *artist = textIn(withId(row, @"Track.Row.Content.Subtitle"));
    return artist.length ? [NSString stringWithFormat:@"%@ · %@", title ?: @"", artist] : title;
}

static NSString *left(void) {
    SPTPlayerState *state = SGPlayerState();
    double at = state.isPaused ? state.positionAsOfTimestamp : state.position, length = state.duration;
    if (!isfinite(at) || !isfinite(length) || length <= 0) return nil;
    long rest = MAX(0, (long)(length - at));
    return [NSString stringWithFormat:@"%ld:%02ld", rest / 60, rest % 60];
}

// A heading on the LCD: amber words on the chassis, as the concept's "now playing".
static void heading(CGRect rect, NSString *words) {
    SGRDeckFill(rect, SGRDeckChassis);
    SGRDeckWrite(words, CGRectInset(rect, 10, 0), 9, 2, SGRDeckAmber, NSTextAlignmentLeft);
}

// The playlist editor's row: number, the song, the time at the right; the playing one on the blue bar.
static void row(CGRect rect, NSInteger number, NSString *song, NSString *time, BOOL on) {
    SGRDeckFill(rect, on ? SGRDeckBlue : SGRDeckScreen);
    SGRDeckFill(CGRectMake(rect.origin.x, CGRectGetMaxY(rect) - 2, rect.size.width, 2), SGRDeckChassis);
    CGRect line = CGRectMake(rect.origin.x, rect.origin.y, rect.size.width, rect.size.height - 2);
    SGRDeckWrite([NSString stringWithFormat:@"%02ld.", (long)number], CGRectMake(line.origin.x + 10, line.origin.y, 34, line.size.height), 11, 1.5, on ? SGRDeckWhite : SGRDeckGrey, NSTextAlignmentLeft);
    CGFloat x = line.origin.x + 48, end = CGRectGetMaxX(line) - 10 - (time.length ? SGRDeckWidth(time, 11, 1.5) + 12 : 0);
    SGRDeckWrite([NSString stringWithFormat:@"%@%@", on ? @"▶ " : @"", song ?: @""], CGRectMake(x, line.origin.y, end - x, line.size.height), 11, 1.5, on ? SGRDeckWhite : SGRDeckLime, NSTextAlignmentLeft);
    if (time.length) SGRDeckWrite(time, CGRectMake(end, line.origin.y, CGRectGetMaxX(line) - 10 - end, line.size.height), 11, 1.5, on ? SGRDeckWhite : SGRDeckAmber, NSTextAlignmentRight);
}

#pragma mark - the window, its title row, the song that plays

static void paintSteel(UIView *root) {
    UIColor *steel = SGRDeckColor(SGRDeckChassis);
    root.backgroundColor = steel;
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:UITableView.class]) sub.backgroundColor = steel;
        if ([sub isKindOfClass:SGRTermCanvas.class]) continue;
        if (sub.layer.cornerRadius > 0) sub.layer.cornerRadius = 0;
        paintSteel(sub);
    }
}

%hook _TtC14Queue_ViewImpl19QueueViewController
- (void)viewDidLayoutSubviews {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    if (!view.window) return;
    paintSteel(view);
    SGRSquareSheet((UIViewController *)self, view);

    // the title row: the row that holds the edit key, the whole sheet wide
    UIView *edit = withId(view, @"queue-edit-button"), *title = edit;
    while (title && !(title.superview && [title.superview isKindOfClass:UIStackView.class] && title.bounds.size.width >= view.bounds.size.width - 1)) title = title.superview;
    if (title) {
        SGRTermCanvas *canvas = canvasOver(title);
        __weak UIView *weakEdit = edit, *weakTitle = title;
        canvas.draw = ^(CGSize size) {
            UIView *key = weakEdit, *pill = key.superview, *host = weakTitle;
            SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
            BOOL shown = key && !pill.hidden && key.window && pill.bounds.size.width > 0;
            CGRect face = shown ? [pill convertRect:pill.bounds toView:host] : CGRectZero;
            CGFloat end = shown ? CGRectGetMinX(face) - 8 : size.width - kSide;
            SGRDeckCaption(CGRectMake(kSide, 0, end - kSide, size.height), @"enqueue");
            if (shown) {
                SGRDeckKeyFace(face, NO);
                SGRDeckWrite(@"edit", face, 9, 2, SGRDeckWhite, NSTextAlignmentCenter);
            }
        };
        [canvas setNeedsDisplay];
    }

    // the song that plays: its heading over the blue row, the time it has left at the right
    UIView *playing = withId(view, @"TrackRowQueue.Header"), *host = playing.superview;
    if (host && host.bounds.size.width >= 200) {
        SGRTermCanvas *canvas = canvasOver(host);
        __weak UIView *weakRow = playing;
        if (!canvas.draw) {
            __weak SGRTermCanvas *weakCanvas = canvas;
            NSTimer *timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) {
                SGRTermCanvas *me = weakCanvas;
                if (!me) [t invalidate];
                else if (me.window) [me setNeedsDisplay];
            }];
            [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
        }
        canvas.draw = ^(CGSize size) {
            SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
            CGRect lcd = CGRectMake(kSide, 0, size.width - 2 * kSide, size.height);
            heading(CGRectMake(lcd.origin.x, 0, lcd.size.width, 22), @"now playing");
            row(CGRectMake(lcd.origin.x, 22, lcd.size.width, size.height - 22), 1, songOf(weakRow), left(), YES);
        };
        [canvas setNeedsDisplay];
    }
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
    UIView *song = withId(cell, @"TrackRowQueue.Cell");
    if (!table || !path || !song) return;
    NSInteger sections = table.numberOfSections, before = 0, total = 0;
    for (NSInteger s = 0; s < sections; s++) {
        NSInteger rows = [table numberOfRowsInSection:s];
        if (s < path.section) before += rows;
        total += rows;
    }
    NSInteger at = before + path.row;
    BOOL top = at == 0;
    SGRTermCanvas *canvas = canvasOver(cell);
    __weak UIView *weakSong = song;
    canvas.draw = ^(CGSize size) {
        SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
        CGRect lcd = CGRectMake(kSide, 0, size.width - 2 * kSide, size.height);
        CGFloat y = 0;
        if (top) {
            heading(CGRectMake(lcd.origin.x, 0, lcd.size.width, 22), [NSString stringWithFormat:@"up next  [%ld]", (long)total]);
            y = 22;
        }
        row(CGRectMake(lcd.origin.x, y, lcd.size.width - 30, size.height - y), at + 2, songOf(weakSong), nil, NO);
        // the grip Spotify's reorder control answers under
        CGRect grip = CGRectMake(CGRectGetMaxX(lcd) - 30, y, 30, size.height - y);
        SGRDeckFill(grip, SGRDeckScreen);
        SGRDeckFill(CGRectMake(grip.origin.x, CGRectGetMaxY(grip) - 2, grip.size.width, 2), SGRDeckChassis);
        SGRDeckWrite(@"≡", CGRectMake(grip.origin.x, grip.origin.y, grip.size.width, grip.size.height - 2), 12, 0, SGRDeckGrey, NSTextAlignmentCenter);
    };
    [canvas setNeedsDisplay];
}
%end

#pragma mark - shuffle, repeat, the timer

%hook _TtC14Queue_ViewImpl20SessionModifiersView
- (void)layoutSubviews {
    %orig;
    UIView *bar = (UIView *)self;
    for (NSString *identifier in @[@"Queue.SessionModifier.Shuffle", @"Queue.SessionModifier.Repeat", @"Queue.SessionModifier.SleepTimer"]) {
        UIControl *button = (UIControl *)withId(bar, identifier);
        UIView *plate = button.superview;   // the button and its plate of 10% white
        if (!plate) continue;
        SGRTermCanvas *canvas = canvasOver(plate);
        NSString *name = [identifier hasSuffix:@"Shuffle"] ? @"shuffle" : [identifier hasSuffix:@"Repeat"] ? @"repeat" : @"timer";
        BOOL lit = [button isKindOfClass:UIControl.class] && (button.selected || (button.accessibilityTraits & UIAccessibilityTraitSelected));
        SGTrace(@"ampqueue", @"%@: selected %d, value %@", name, lit, button.accessibilityValue);
        canvas.draw = ^(CGSize size) {
            SGRDeckFill(CGRectMake(0, 0, size.width, size.height), SGRDeckChassis);
            CGRect face = CGRectMake(0, 0, size.width, size.height);
            SGRDeckKeyFace(face, lit);
            SGRDeckLight(CGPointMake(6, 6), lit);
            SGRDeckWrite(name, face, 9, 2, lit ? SGRDeckAmber : SGRDeckWhite, NSTextAlignmentCenter);
        };
        if (plate.layer.cornerRadius != 0) plate.layer.cornerRadius = 0;
        [canvas setNeedsDisplay];
    }
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRDeckTheme() || SGRTermTheme()) return;
    %init;
    SGRequireClasses(@[@"_TtC14Queue_ViewImpl19QueueViewController", @"_TtC14Queue_ViewImpl9QueueCell", @"_TtC14Queue_ViewImpl20SessionModifiersView"]);
}
