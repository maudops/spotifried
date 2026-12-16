// SGRHoldSquare (SGRDeckDraw.h): the views a square sheet was squared on keep a corner configuration of 0 whenever the
// system sets one again.
#import "Core/SGUIMode.h"
#import "SGRDeckDraw.h"

static NSHashTable<UIView *> *held(void) {
    static NSHashTable *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ table = [NSHashTable weakObjectsHashTable]; });
    return table;
}

void SGRHoldSquare(UIView *view) {
    if (view) [held() addObject:view];
}

%hook UIView
- (void)setCornerConfiguration:(id)configuration {
    if (@available(iOS 26.0, *)) {
        if ([held() containsObject:(UIView *)self]) configuration = [UICornerConfiguration configurationWithRadius:[UICornerRadius fixedRadius:0]];
    }
    %orig(configuration);
}
%end

%ctor {
    if (!SGRedesignedUI()) return;
    if (@available(iOS 26.0, *)) %init;
}
