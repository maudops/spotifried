#import <Foundation/Foundation.h>

#define SGKeyStock @"spotifyglass.stock"

BOOL SGFlag(NSString *key, BOOL fallback);
BOOL SGEnabled(NSString *key);   // an unset switch is on
BOOL SGHidden(NSString *key);    // an unset switch is off
void SGSetEnabled(NSString *key, BOOL on);

NSInteger SGInt(NSString *key, NSInteger fallback);
// A theme's say over a setting: a provider returns the value a stylesheet sets for `key`, or nil to leave the stored
// one. SGFlag and SGInt ask the providers first (Redesigned/Kit/SGRThemeSettings.m maps the stylesheet's launch-time
// properties onto the redesign's keys). Register from a constructor; a provider is asked from any thread.
typedef id (^SGThemeSetting)(NSString *key);
void SGRegisterThemeSetting(SGThemeSetting provider);
// The theme's value for `key` (any type: an array for Arrange Home's order), or nil; for readers that do not go
// through SGFlag or SGInt.
id SGThemeSettingValue(NSString *key);
void SGSetInt(NSString *key, NSInteger value);

extern NSString *const SGFlagOverridePrefix;
id SGFlagOverride(NSString *key);
void SGSetFlagOverride(NSString *key, id value);

void SGMigrateKey(NSString *from, NSString *to);

// Quits Spotify so the hooks read the switches afresh on the next launch; the writes reach cfprefsd first.
void SGRestartSpotify(void);
