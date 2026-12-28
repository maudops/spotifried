#import "SGUIMode.h"
#import "SGLog.h"
#import "SGPrefs.h"
#import <sys/stat.h>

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
// Asked with every setting read, so the file is parsed again only when it was written since (a theme picked).
static NSString *readBase(NSURL *file) {
    NSData *data = [NSData dataWithContentsOfURL:file];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [json isKindOfClass:NSDictionary.class] && [json[@"base"] isKindOfClass:NSString.class] ? json[@"base"] : nil;
}

static NSString *themeBase(void) {
    static NSURL *file;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        file = [[NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"spoti.pw/Themes/current/theme.json"];
    });
    static NSString *base;
    static struct stat last;
    static BOOL read;
    struct stat now = {0};
    stat(file.fileSystemRepresentation, &now);   // all zero when there is no file
    @synchronized(file) {
        if (!read || now.st_ino != last.st_ino || now.st_size != last.st_size || now.st_mtimespec.tv_sec != last.st_mtimespec.tv_sec || now.st_mtimespec.tv_nsec != last.st_mtimespec.tv_nsec) {
            base = readBase(file);
            last = now;
            read = YES;
        }
        return base;
    }
}

BOOL SGRedesignedUIStored(void) {
    if (!SGRedesignAvailable()) return NO;
    NSString *base = themeBase();
    if ([base isEqualToString:@"classic"]) return NO;
    if ([base isEqualToString:@"liquid-glass"]) return YES;
    return SGFlag(SGKeyRedesign, YES);
}
