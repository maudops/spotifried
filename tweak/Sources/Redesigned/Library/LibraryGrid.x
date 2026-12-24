// Your Library's grid view in the layout theme's columns and density (Kit/SGRLayout.h): its cells are 108.7 wide,
// 16 apart, in three columns of the list's 358 (tree of 2026-11-27, YourLibrarySwipeableCollectionViewCellContainer),
// reflowed by Kit/SGRRegrid.h, which leaves the list view's full-width rows as they are.
#import "Core/SGCore.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRRegrid.h"
#import "Redesigned/Kit/SGRLayout.h"
#import "Redesigned/Kit/SGRApple.h"
#import "Redesigned/Kit/SGRTerm.h"
#import "Shared/Declutter/Declutter.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Pod/Pod.h"
#import "Library.h"
#import "Redesigned/Lucid/SGRLucid.h"
#import "Redesigned/Lucid/LucidPages.h"

// The DJ's tile or row, left out by Hide clutter. Its cell stays in the list unseen, so a list in another order, or
// filtered, is caught: the cell at the place left out is no longer the DJ's and the place goes back.
static NSIndexPath *djIn(UICollectionView *list) {
    for (UICollectionViewCell *cell in list.visibleCells) {
        __block BOOL dj = NO;
        SGForEachView(cell, ^(UIView *v) { if (!dj && [v.accessibilityLabel hasPrefix:@"DJ. "]) dj = YES; });
        if (dj) return [list indexPathForCell:cell];
    }
    return nil;
}

%hook _TtC21YourLibrary_CommonKit25YourLibraryCollectionView
- (void)layoutSubviews {
    %orig;
    if (SGRTermTheme()) SGRTermLibraryList((UICollectionView *)self);
    else if (SGRDeckTheme()) SGRDeckLibraryList((UICollectionView *)self);
    else if (SGRPodTheme()) SGRPodLibraryList((UICollectionView *)self);
    else if (SGRLucidTheme()) SGRLucidLibrary((UICollectionView *)self);
    else SGRRegrid((UICollectionView *)self, SGRLayoutLibraryColumns() ?: SGRAppleTheme() ? 2 : 3, SGRLayoutGap(16), 0);
    SGRAppleLibrary((UICollectionView *)self);
    if (!SGDeclutter(SGDeclutterLibraryDJ)) return;
    UICollectionView *list = (UICollectionView *)self;
    NSIndexPath *dj = djIn(list), *skipped = SGRRegridSkipped(list);
    // Scrolled out of sight it has no cell to look at, and keeps its place.
    if (dj || (skipped && [list cellForItemAtIndexPath:skipped])) SGRRegridSkip(list, dj);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (!SGRAppleTheme() && !SGRDeckTheme() && !SGRPodTheme() && !SGRLucidTheme() && !SGDeclutter(SGDeclutterLibraryDJ) && !SGRLayoutLibraryColumns() && SGRLayoutDensityNow() == SGRDensityComfortable) return;
    %init;
    SGRequireClasses(@[@"_TtC21YourLibrary_CommonKit25YourLibraryCollectionView"]);
}
