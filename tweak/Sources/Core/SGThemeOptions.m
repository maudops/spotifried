#import "SGThemeOptions.h"
#import "SGLog.h"

static NSString *keyFor(NSString *theme) {
    return [@"spotifyglass.themeOptions." stringByAppendingString:theme];
}

NSString *SGThemeInstalled(void) {
    NSURL *documents = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
    NSData *data = [NSData dataWithContentsOfURL:[documents URLByAppendingPathComponent:@"spoti.pw/Themes/current/theme.json"]];
    NSDictionary *json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    NSString *name = [json isKindOfClass:NSDictionary.class] ? json[@"name"] : nil;
    // Liquid Glass became Apple Music in 0.97.0: the package on the phone is swapped at launch (App/Pages.m)
    if ([name isEqual:@"Liquid Glass"]) return @"Apple Music";
    return [name isKindOfClass:NSString.class] && name.length ? name : nil;
}

NSString *SGThemeNow(void) {
    static NSString *name;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        name = SGThemeInstalled();
        if (name) SGLog(@"theme %@, changed: %@", name, SGThemeOptions(name));
    });
    return name;
}

static NSMutableDictionary<NSString *, NSDictionary *> *sg_read;   // theme -> its options, as stored

NSDictionary<NSString *, id> *SGThemeOptions(NSString *theme) {
    if (!theme.length) return @{};
    @synchronized(NSUserDefaults.class) {
        if (!sg_read) sg_read = [NSMutableDictionary dictionary];
        NSDictionary *options = sg_read[theme];
        if (!options) sg_read[theme] = options = [NSUserDefaults.standardUserDefaults dictionaryForKey:keyFor(theme)] ?: @{};
        return options;
    }
}

id SGThemeOptionOf(NSString *theme, NSString *name) {
    return SGThemeOptions(theme)[name];
}

void SGSetThemeOptionOf(NSString *theme, NSString *name, id value) {
    if (!theme.length) return;
    @synchronized(NSUserDefaults.class) {
        NSMutableDictionary *options = [SGThemeOptions(theme) mutableCopy];
        options[name] = value;
        sg_read[theme] = [options copy];
        [NSUserDefaults.standardUserDefaults setObject:options forKey:keyFor(theme)];
    }
}

void SGResetThemeOptions(NSString *theme) {
    if (!theme.length) return;
    @synchronized(NSUserDefaults.class) {
        [sg_read removeObjectForKey:theme];
        [NSUserDefaults.standardUserDefaults removeObjectForKey:keyFor(theme)];
    }
}

BOOL SGThemeFlag(NSString *name, BOOL fallback) {
    id value = SGThemeOptionOf(SGThemeNow(), name);
    return value ? [value boolValue] : fallback;
}

NSInteger SGThemeChoice(NSString *name, NSInteger fallback) {
    id value = SGThemeOptionOf(SGThemeNow(), name);
    return value ? [value integerValue] : fallback;
}
