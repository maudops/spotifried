#import "SGPrefs.h"
#import "SGLog.h"
#import "SGThemeOptions.h"

// A theme's say over a setting (SGPrefs.h, SGRegisterThemeSetting): consulted before the stored value.
static NSMutableArray<SGThemeSetting> *sg_themeSettings;

void SGRegisterThemeSetting(SGThemeSetting provider) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ sg_themeSettings = [NSMutableArray array]; });
    @synchronized(sg_themeSettings) {
        [sg_themeSettings addObject:[provider copy]];
    }
}

// Declared here, defined higher (AGENTS.md): Shared/HomeArrange and Redesigned/Kit/SGRThemeSettings.m register their
// providers. Called on the first read, not from constructors: Mach-O runs constructors in link order, priorities
// aside, and Home/'s %ctors read the layout before Kit/'s constructor ran (0.88.0: Lucid's columns were lost).
void SGSharedThemeSettingsInstall(void);
void SGRedesignThemeSettingsInstall(void);

id SGThemeSettingValue(NSString *key) {
    id own = SGThemeOptionOf(SGThemeNow(), key);   // chosen for this theme
    if (own) return own;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        SGSharedThemeSettingsInstall();
        SGRedesignThemeSettingsInstall();
    });
    if (!sg_themeSettings) return nil;
    @synchronized(sg_themeSettings) {
        for (SGThemeSetting provider in sg_themeSettings) {
            id value = provider(key);
            if (!value) continue;
            // each override once in Device logs, so what a theme changed can be read off the phone
            static NSMutableSet *logged;
            if (!logged) logged = [NSMutableSet set];
            if (![logged containsObject:key]) {
                [logged addObject:key];
                SGLog(@"theme sets %@ = %@", key, [value isKindOfClass:NSArray.class] ? [value componentsJoinedByString:@", "] : value);
            }
            return value;
        }
    }
    return nil;
}

// A setting the theme on screen sets is changed for that theme: the stored value alone would lose to the theme's.
static void keepForTheme(NSString *key, id value) {
    if (SGThemeSettingValue(key)) SGSetThemeOptionOf(SGThemeNow(), key, value);
}

BOOL SGFlag(NSString *key, BOOL fallback) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id value = SGThemeSettingValue(key) ?: [store objectForKey:key];
    if (value) return [value boolValue];
    return fallback && ![store boolForKey:SGKeyStock];
}

BOOL SGEnabled(NSString *key) {
    return SGFlag(key, YES);
}

BOOL SGHidden(NSString *key) {
    return SGFlag(key, NO);
}

void SGSetEnabled(NSString *key, BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:on forKey:key];
    keepForTheme(key, @(on));
}

NSInteger SGInt(NSString *key, NSInteger fallback) {
    id value = SGThemeSettingValue(key) ?: [NSUserDefaults.standardUserDefaults objectForKey:key];
    return value ? [value integerValue] : fallback;
}

void SGSetInt(NSString *key, NSInteger value) {
    [NSUserDefaults.standardUserDefaults setInteger:value forKey:key];
    keepForTheme(key, @(value));
}

NSString *const SGFlagOverridePrefix = @"spotifyglass.flag.";

id SGFlagOverride(NSString *key) {
    return [NSUserDefaults.standardUserDefaults objectForKey:[SGFlagOverridePrefix stringByAppendingString:key]];
}

void SGSetFlagOverride(NSString *key, id value) {
    key = [SGFlagOverridePrefix stringByAppendingString:key];
    if (value) [NSUserDefaults.standardUserDefaults setObject:value forKey:key];
    else [NSUserDefaults.standardUserDefaults removeObjectForKey:key];
}

void SGMigrateKey(NSString *from, NSString *to) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    id value = [store objectForKey:from];
    if (!value || [store objectForKey:to]) return;
    [store setObject:value forKey:to];
    [store removeObjectForKey:from];
}

void SGRestartSpotify(void) {
    [NSUserDefaults.standardUserDefaults synchronize];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ exit(0); });
}
