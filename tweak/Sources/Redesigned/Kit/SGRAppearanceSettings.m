#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "SGRAccent.h"
#import "SGRTheme.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Navbar/Navbar.h"

static void chooseAccent(void) {
    NSInteger custom = SGInt(SGRKeyAccent, 0x37F200);
    if (custom < 0 || custom > 0xFFFFFF) {
        SGRPickAccent();
        return;
    }
    UIViewController *top = SGTopController();
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Accent colour" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Pick a colour" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) { SGRPickAccent(); }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Spotify's green" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        SGSetInt(SGRKeyAccent, -1);
        SGRAccentChanged();
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = top.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 0, 0);
    sheet.popoverPresentationController.permittedArrowDirections = 0;
    [top presentViewController:sheet animated:YES completion:nil];
}

// The redesign's rows of the Appearance page (App/Pages.m). AMOLED has no row: the redesign is always black. The
// tab bar's glass and gradient are on the Tab Bar page (Redesigned/Navbar/NavbarSettings.m).
//
// One accent for everything the mod paints in it (the selected tab, the selected Home filter pill, the now playing
// bar's progress, the side menu's plan badge, checkmarks, downloads, the lyrics' and concerts' buttons): a colour of
// your own, or the song's, which changes with each cover. The custom colour also replaces Spotify's own green, from the
// next launch, and stands in for a grey cover.
NSArray<SGModRow *> *SGRAppearanceRows(void) {
    static NSArray<NSString *> *sources;
    if (!sources) sources = @[@"Custom colour", @"Follow the song"];
    SGModRow *source = SGMenuRow(@"Accent colour", sources, ^NSString *{
        return sources[SGRAccentFollowsSong() ? 1 : 0];
    }, ^(NSInteger index) {
        SGRSetAccentFollowsSong(index == 1);
    });
    source.refreshOn = SGRAccentDidChangeNotification;
    SGModRow *custom = SGStatActionRow(@"Custom colour", nil, ^NSString *{
        NSInteger rgb = SGInt(SGRKeyAccent, 0x37F200);
        return rgb < 0 || rgb > 0xFFFFFF ? @"Spotify green" : [NSString stringWithFormat:@"#%06lX", (long)rgb];
    }, ^{ chooseAccent(); });
    custom.subtitle = @"Also replaces Spotify's green after a restart";
    custom.refreshOn = SGRAccentDidChangeNotification;
    SGModRow *theme = SGPageRow(@"Theme", ^UIViewController *{ return SGRThemePage(); });
    theme.subtitle = @"Presets, every colour, and themes to share";
    theme.value = ^NSString *{ return SGRThemeName(); };
    theme.refreshOn = SGRAccentDidChangeNotification;
    return @[SGWithSymbol(theme, @"swatchpalette"), SGWithSymbol(source, @"paintpalette"), custom];
}

SGModRow *SGRProfilePhotoRow(void) {
    SGModRow *profile = SGSwitchRow(@"Show profile photo", @"Show the profile photo at the top right",
                                    SGRKeyNavbarProfilePhoto);
    profile.changed = ^(BOOL on) { SGRHomeProfilePhotoPreferenceChanged(); };
    return profile;
}
