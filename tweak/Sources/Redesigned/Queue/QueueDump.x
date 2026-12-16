// Queue, before its redesign: the sheet's tree and one row's, logged once each (Mod > Device logs, "tree" lines), so the
// glass rows and Clear Queue are built on what 9.2.2 draws rather than on guesses. Nothing is changed on screen.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"

%hook _TtC14Queue_ViewImpl19QueueViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    UIView *view = ((UIViewController *)self).viewIfLoaded;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        SGRDumpTreeOnce(@"queue page", view, 9);
    });
}
%end

%hook _TtC14Queue_ViewImpl9QueueCell
- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    if (cell.window && cell.bounds.size.width > 300) SGRDumpTreeOnce(@"queue row", cell, 8);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    %init;
    SGRequireClasses(@[@"_TtC14Queue_ViewImpl19QueueViewController", @"_TtC14Queue_ViewImpl9QueueCell"]);
}
