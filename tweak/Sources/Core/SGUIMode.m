#import "SGUIMode.h"
#import "SGLog.h"
#import "SGPrefs.h"

BOOL SGRedesignAvailable(void) {
    if (@available(iOS 26.0, *)) return YES;
    return NO;
}

BOOL SGRedesignedUI(void) {
    static BOOL on;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        on = SGRedesignedUIStored();
        SGLog(@"ui: %@%@", on ? @"redesigned" : @"native", SGRedesignAvailable() ? @"" : @" (the redesign needs iOS 26)");
    });
    return on;
}

BOOL SGNativeUI(void) {
    return !SGRedesignedUI();
}

// The installed theme's base (theme.json "base": "liquid-glass" or "classic", phase 10: the theme is the look, Look is
// the theme picker); a theme without one, or no theme, leaves the old Look switch to decide.
static NSString *themeBase(void) {
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSData *data = [NSData dataWithContentsOfURL:[documents URLByAppendingPathComponent:@"spoti.pw/Themes/current/theme.json"]];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [json isKindOfClass:NSDictionary.class] && [json[@"base"] isKindOfClass:NSString.class] ? json[@"base"] : nil;
}

BOOL SGRedesignedUIStored(void) {
    if (!SGRedesignAvailable()) return NO;
    NSString *base = themeBase();
    if ([base isEqualToString:@"classic"]) return NO;
    if ([base isEqualToString:@"liquid-glass"]) return YES;
    return SGFlag(SGKeyRedesign, YES);
}
