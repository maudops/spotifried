#import <UIKit/UIKit.h>

@class SGModSection;

// A search field for the top of Spotifried settings: a tap opens a page that finds any row on any page under `root`,
// the root's sections, built afresh when the search page first needs them.
UIView *SGSettingsSearchField(NSArray<SGModSection *> *(^root)(void));
