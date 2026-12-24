// Apple Music's queue, opening: Spotify puts the song's placeholder row in first and the rest a moment later with the
// table's own insert animation, so while the sheet was still coming up every row faded in on top of the next (filmed
// 2026-12-18). What changes in the table in its first moments is set in place instead; after that the list animates as ever.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRApple.h"

static const CFTimeInterval kOpening = 0.9;
static __weak UIView *sg_queue;
static CFTimeInterval sg_openedAt;

%hook _TtC14Queue_ViewImpl19QueueViewController
- (void)viewWillAppear:(BOOL)animated {
    sg_queue = ((UIViewController *)self).view;
    sg_openedAt = CACurrentMediaTime();
    %orig;
}
%end

%hook UITableView
// Every batch of changes to a table ends here, a diffable data source's too.
- (void)_endCellAnimationsWithContext:(id)context {
    UIView *queue = sg_queue;
    if (!queue || CACurrentMediaTime() - sg_openedAt > kOpening || ![(UIView *)self isDescendantOfView:queue]) {
        %orig;
        return;
    }
    SGTrace(@"morph", @"queue: rows set without their animation");
    [UIView performWithoutAnimation:^{ %orig; }];
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRAppleTheme()) return;
    if (![UITableView instancesRespondToSelector:@selector(_endCellAnimationsWithContext:)]) return;
    %init;
}
