// Where the style engine meets Spotify's views (docs/style-engine-plan.md, "Reapplying"). Both looks: no gate.
// A view is styled as it enters a window and when it is given an accessibility identifier (Spotify names a reused
// cell's views on configure); a styled layer keeps its colour when anything else sets one. Each hook returns at
// once while the sheet has no rules and nothing is painted.
#import "SGStyle.h"
#import "Headers/SPTEncoreIconView.h"
#import "SGThemePackage.h"
#import "Core/SGLog.h"
#import <objc/runtime.h>

%hook UIView

- (void)didMoveToWindow {
    %orig;
    if (self.window) SGStyleApply(self);
}

- (void)setAlpha:(CGFloat)alpha {
    BOOL crosses = (self.alpha < 0.01) != (alpha < 0.01);
    %orig;
    if (crosses && SGStyleGuarding() && [self.accessibilityIdentifier isEqualToString:@"Components.UI.PlayIndicator"]) SGStyleIndicatorChanged(self);
}

- (void)setAccessibilityIdentifier:(NSString *)identifier {
    %orig;
    if (self.window) SGStyleApply(self);
}

%end

// A styled label keeps its style when Spotify sets its text, font or colour again (Encore labels take their colour
// through these setters, 0.72.0); each returns at once for a label the engine has not styled.
%hook UILabel

- (void)setText:(NSString *)text {
    %orig;
    SGStyleLabelChanged(self, SGLabelChangedText);
}

- (void)setAttributedText:(NSAttributedString *)text {
    %orig;
    SGStyleLabelChanged(self, SGLabelChangedText);
}

- (void)setFont:(UIFont *)font {
    %orig;
    SGStyleLabelChanged(self, SGLabelChangedFont);
}

- (void)setTextColor:(UIColor *)color {
    %orig;
    SGStyleLabelChanged(self, SGLabelChangedColor);
}

%end

%hook SPTEncoreIconView

- (void)setForegroundColor:(UIColor *)color {
    %orig(SGStyleIconColor((UIView *)self, color, NO));
}

- (void)setActiveForegroundColor:(UIColor *)color {
    %orig(SGStyleIconColor((UIView *)self, color, YES));
}

%end

%hook CALayer

- (void)setBackgroundColor:(CGColorRef)color {
    if (SGStyleGuarding()) {
        CGColorRef ours = SGStyleGuardedColor(self, color);
        if (ours) {
            %orig(ours);
            return;
        }
    }
    %orig;
}

- (void)setBorderColor:(CGColorRef)color {
    if (SGStyleGuarding()) {
        CGColorRef ours = SGStyleGuardedLayerColor(self, @"border-color", color);
        if (ours) {
            %orig(ours);
            return;
        }
    }
    %orig;
}

- (void)setCornerRadius:(CGFloat)radius {
    CGFloat ours;
    if (SGStyleGuarding() && SGStyleGuardedNumber(self, @"border-radius", radius, &ours)) {
        %orig(ours);
        return;
    }
    %orig;
}

- (void)setBorderWidth:(CGFloat)width {
    CGFloat ours;
    if (SGStyleGuarding() && SGStyleGuardedNumber(self, @"border-width", width, &ours)) {
        %orig(ours);
        return;
    }
    %orig;
}

%end

// Phase 3 states: a press or a selection changing restyles what is inside the control or cell, and returns at once
// while no rule names :pressed or :selected (SGStyleStateChanged).
#import "sgmatch.h"

%hook UIControl
- (void)setHighlighted:(BOOL)highlighted {
    BOOL was = self.highlighted;
    %orig;
    if (was != highlighted) SGStyleStateChanged(self, SGM_PRESSED);
}
- (void)setSelected:(BOOL)selected {
    BOOL was = self.selected;
    %orig;
    if (was != selected) SGStyleStateChanged(self, SGM_SELECTED);
}
%end

%hook UICollectionViewCell
- (void)setHighlighted:(BOOL)highlighted {
    BOOL was = self.highlighted;
    %orig;
    if (was != highlighted) SGStyleStateChanged(self, SGM_PRESSED);
}
- (void)setSelected:(BOOL)selected {
    BOOL was = self.selected;
    %orig;
    if (was != selected) SGStyleStateChanged(self, SGM_SELECTED);
}
%end

%hook UITableViewCell
- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    BOOL was = self.highlighted;
    %orig;
    if (was != highlighted) SGStyleStateChanged(self, SGM_PRESSED);
}
- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    BOOL was = self.selected;
    %orig;
    if (was != selected) SGStyleStateChanged(self, SGM_SELECTED);
}
%end

// The selected tab changed (either look): TabBarItem:selected follows it. The container keeps only the selected
// tab's controller (Core/SGSelectedTab.h); restyled a beat later, once the new controller is in place.
%hook _TtC23NavigationUI_TabBarImpl19TabBarContainerImpl
- (void)addChildViewController:(UIViewController *)child {   // 9.1.90 never calls setSelectedViewController: (the phone, 2026-12-10)
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        SGStyleTabChanged();
    });
}
%end

%ctor {
    // the identifier hook needs UIView's own setter; log it once so a UIKit that moved it shows in Device logs
    if (!class_getInstanceMethod(UIView.class, @selector(setAccessibilityIdentifier:))) SGLog(@"style: UIView has no setAccessibilityIdentifier:");
    SGStyleReload(nil);
    // the folder watcher, the development URL and opening .spotifriedtheme files, once the app is up (phase 7)
    dispatch_async(dispatch_get_main_queue(), ^{ SGStyleStartLive(); });
}
