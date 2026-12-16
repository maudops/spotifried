// The search fields Amp '97 and Terminal leave Spotify's: Search's own as you type (SearchBarSearch), and the toolbar
// field of Your Library's search and a playlist's "Find on this page" (Components.Header.UI.Toolbar.SearchField). Each
// becomes the theme's box: square, Terminal's raised paper in its line and its mono letters, Amp '97's LCD in its pixel
// letters; the Cancel beside it a key. The text stays Spotify's field, typed into as before (owner, 2026-12-11).
//
// Trees: out/map/05-search-recents (SearchBarSearch: a rounded 304x32 clip view holding a LiquidGlass SearchBarView and
// the TextView, a Placeholder text view over it, SearchBarSearch.CancelButton with a glass view of its own);
// out/phone-tools/a2-m7page (an EncoreTextField with the toolbar identifier).
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Redesigned/Kit/SGRKit.h"
#import "Redesigned/Kit/SGRDeck.h"
#import "Redesigned/Kit/SGRDeckDraw.h"
#import "Redesigned/Kit/SGRTerm.h"

static BOOL term(void) { return SGRTermTheme(); }

static UIFont *fieldFont(CGFloat size) {
    if (term()) return SGRTermFont(size, NO);
    return SGStyleLaunchFont(@"PlayerDeckText", [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium]) ?: [UIFont systemFontOfSize:size];
}
static UIColor *ink(void) { return term() ? SGRTermColor(SGRTermBright) : SGRDeckColor(SGRDeckLime); }
static UIColor *dim(void) { return term() ? SGRTermColor(SGRTermDim) : SGRDeckColor(SGRDeckFaint); }
static UIColor *ground(void) { return term() ? SGRTermColor(SGRTermRaised) : SGRDeckColor(SGRDeckScreen); }
static UIColor *line(void) { return term() ? SGRTermColor(SGRTermDim) : SGRDeckColor(SGRDeckPanel); }

static void box(UIView *view, BOOL key) {
    CALayer *layer = view.layer;
    UIColor *fill = key ? (term() ? SGRTermColor(SGRTermPaper) : SGRDeckColor(SGRDeckButton)) : ground();
    if (layer.cornerRadius != 0) layer.cornerRadius = 0;
    CGFloat width = term() ? (SGRTermEdge() > 1 ? 2 : 1) : 2;
    if (layer.borderWidth != width) layer.borderWidth = width;
    if (!CGColorEqualToColor(layer.borderColor, line().CGColor)) layer.borderColor = line().CGColor;
    if (!CGColorEqualToColor(layer.backgroundColor, fill.CGColor)) layer.backgroundColor = fill.CGColor;
}

// Liquid glass and other materials inside, which would draw the capsule again over the box
static void clearGlass(UIView *root) {
    for (UIView *sub in root.subviews) {
        NSString *name = NSStringFromClass(sub.class);
        if (([name containsString:@"LiquidGlass"] || [sub isKindOfClass:UIVisualEffectView.class]) && sub.alpha > 0) sub.alpha = 0;
    }
}

static void letters(UIView *view, CGFloat size, UIColor *color) {
    if ([view isKindOfClass:UITextView.class]) {
        UITextView *text = (UITextView *)view;
        UIFont *font = fieldFont(size);
        if (![text.font isEqual:font]) text.font = font;
        if (![text.textColor isEqual:color]) text.textColor = color;
        text.tintColor = term() ? SGRTermColor(SGRTermHot) : SGRDeckColor(SGRDeckAmber);
    } else if ([view isKindOfClass:UITextField.class]) {
        UITextField *field = (UITextField *)view;
        UIFont *font = fieldFont(size);
        if (![field.font isEqual:font]) field.font = font;
        if (![field.textColor isEqual:color]) field.textColor = color;
        field.tintColor = term() ? SGRTermColor(SGRTermHot) : SGRDeckColor(SGRDeckAmber);
        NSString *hint = field.attributedPlaceholder.string ?: field.placeholder;
        if (hint.length && ![field.attributedPlaceholder attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL])
            field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:SGStyleLaunchTransform(@"PageSearch", hint) ?: hint
                                                                          attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: dim()}];
    } else if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        UIFont *font = fieldFont(size);
        if (![label.font isEqual:font]) label.font = font;
        if (![label.textColor isEqual:color]) label.textColor = color;
    }
}

static void tintIcons(UIView *root) {
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:UIImageView.class]) {
            UIImageView *icon = (UIImageView *)sub;
            if (icon.image && icon.image.renderingMode != UIImageRenderingModeAlwaysTemplate) icon.image = [icon.image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
            icon.tintColor = dim();
        }
    }
}

static void dressCancel(UIView *cancel) {
    if (!cancel || cancel.hidden) return;
    clearGlass(cancel);
    box(cancel, YES);
    SGForEachView(cancel, ^(UIView *v) { if ([v isKindOfClass:UILabel.class]) letters(v, term() ? 13 : 9, term() ? SGRTermColor(SGRTermHot) : SGRDeckColor(SGRDeckWhite)); });
}

%hook _TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer
- (void)layoutSubviews {
    %orig;
    UIView *bar = (UIView *)self;
    UIView *text = SGRFindByIdentifier(bar, @"SearchBarSearch.TextField", NULL);
    UIView *hint = SGRFindByIdentifier(bar, @"SearchBarSearch.Placeholder", NULL);
    UIView *capsule = text.superview;
    if (capsule && capsule != bar) {
        clearGlass(capsule);
        box(capsule, NO);
    }
    if (text) letters(text, term() ? 15 : 11, ink());
    if (hint) letters(hint, term() ? 15 : 11, dim());
    dressCancel(SGRFindByIdentifier(bar, @"SearchBarSearch.CancelButton", NULL));
}
%end

%hook _TtC19LegacyUI_ECMCoreKitP33_4733E8CE781A85C942EBD456DF9DE01815EncoreTextField
- (void)layoutSubviews {
    %orig;
    UIView *field = (UIView *)self;
    if (![field.accessibilityIdentifier isEqualToString:@"Components.Header.UI.Toolbar.SearchField"]) return;
    clearGlass(field);
    for (UIView *sub in field.subviews) if ([sub.accessibilityIdentifier isEqualToString:@"SGR.Key"] && sub.alpha > 0) sub.alpha = 0;
    box(field, NO);
    letters(field, term() ? 15 : 11, ink());
    tintIcons(field);
    // Cancel sits beside the field in the toolbar
    UIView *toolbar = field.superview.superview ?: field.superview;
    dressCancel(SGRFindByIdentifier(toolbar, @"Components.Header.UI.Toolbar.ButtonContainer", NULL));
}
%end

%ctor {
    if (!SGRedesignedUI() || !SGRDeckTheme()) return;
    %init;
    SGRequireClasses(@[@"_TtC13Search_ECMKitP33_4AAD529A9116A2BD7185A1FC1B0C084527MultilineSearchBarContainer",
                       @"_TtC19LegacyUI_ECMCoreKitP33_4733E8CE781A85C942EBD456DF9DE01815EncoreTextField"]);
}
