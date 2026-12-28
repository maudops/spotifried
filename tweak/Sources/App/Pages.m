#import "Core/SGCore.h"
#import "Core/Style/SGStyle.h"
#import "Core/Style/SGThemePackage.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Core/SGThemeOptions.h"
#import "Themes/Themes.h"
#import "Pages.h"
#import "Shared/AlphaIndex/AlphaIndex.h"
#import "Shared/ArtistBlock/ArtistBlock.h"
#import "Shared/Concerts/Concerts.h"
#import "Shared/Gestures/Gestures.h"
#import "Shared/HomeArrange/HomeArrange.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/LyricsMeanings/Meanings.h"
#import "Shared/LyricsTranslation/LyricsTranslation.h"
#import "Shared/Fonts/Fonts.h"
#import "Shared/ListeningStats/ListeningStats.h"
#import "Shared/Player/PlayerSettings.h"
#import "Native/Appearance/Appearance.h"
#import "Native/Navbar/Navbar.h"
#import "Native/NowPlayingBar/NowPlayingBar.h"
#import "Native/Player/NowPlaying.h"
#import "Shared/Haptics/Haptics.h"
#import "Shared/LiveActivity/LiveActivity.h"
#import "Redesigned/Lyrics/LyricsText.h"
#import "Redesigned/Lyrics/LyricsLook.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/NowPlayingBar/NowPlayingBar.h"
#import "Redesigned/Player/Player.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Kit/SGRLayout.h"
#import "Redesigned/Album/Album.h"
#import "Redesigned/Artist/Artist.h"
#import "Native/Home/Home.h"

void SGSetRedesignedUI(BOOL on) {
    SGSetEnabled(SGKeyRedesign, on);
}

#include "SGBundledThemes.inc"

// An installed theme is a copy, and a build that changed its theme left the old copy running: the owner's 0.95.12 showed
// the page of 0.95.11. The copy is written again when this build's package for it is another one than it came from. In
// +load, before any constructor reads the sheet. A theme edited by hand keeps its edits until that theme changes in a build.
// The first launch of all starts on the Spotify theme (the owner, 2026-12-28): it started with none, on the redesign as it
// is without one. Told by the mod having stored nothing yet, so a phone that has run it keeps what it has, no theme too.
static BOOL firstLaunch(NSUserDefaults *defaults) {
#if SG_DRIVER
    if (getenv("SG_FIRST_LAUNCH")) return YES;   // to see it on the Mac without giving up what is stored there
#endif
    for (NSString *key in defaults.dictionaryRepresentation) if ([key hasPrefix:@"spotifyglass."]) return NO;
    return YES;
}

@interface SGThemeUpdate : NSObject
@end
@implementation SGThemeUpdate
+ (void)load {
    @autoreleasepool {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *name = SGThemeInstalled();
        if (!name && firstLaunch(defaults)) {
            const SGBundledTheme *first = NULL;
            for (NSUInteger i = 0; i < SG_BUNDLED_THEME_COUNT; i++) if (!strcmp(kBundledThemes[i].name, "Spotify")) first = &kBundledThemes[i];
            if (!first) return;
            NSData *package = [NSData dataWithBytes:first->package length:first->length];
            NSString *why = nil;
            if (SGStyleWritePackage(package, &why)) [defaults setObject:SGStyleDigest(package) forKey:SGKeyStyleBundled];
            SGLog(@"style: first launch, on Spotify%@", why ? [@", not written: " stringByAppendingString:why] : @"");
            return;
        }
        if (!name || [defaults stringForKey:SGKeyStyleDevURL].length) return;
        for (NSUInteger i = 0; i < SG_BUNDLED_THEME_COUNT; i++) {
            if (![name isEqualToString:@(kBundledThemes[i].name)]) continue;
            NSData *package = [NSData dataWithBytes:kBundledThemes[i].package length:kBundledThemes[i].length];
            NSString *digest = SGStyleDigest(package), *why = nil;
            if ([[defaults stringForKey:SGKeyStyleBundled] isEqualToString:digest]) return;
            if (SGStyleWritePackage(package, &why)) [defaults setObject:digest forKey:SGKeyStyleBundled];
            SGLog(@"style: %@ is this build's now%@", name, why ? [@", not written: " stringByAppendingString:why] : @"");
            return;
        }
    }
}
@end

// Every theme is a package baked into the build (SGBundledThemes.inc, from themes-next/). The themes' cards and pages are
// App/Themes/; picking one installs it into Themes/current and, its look (theme.json "base") and palette being read at
// launch, offers the restart.
static const SGBundledTheme *bundled(NSString *name) {
    for (NSUInteger i = 0; i < SG_BUNDLED_THEME_COUNT; i++) if ([name isEqualToString:@(kBundledThemes[i].name)]) return &kBundledThemes[i];
    return NULL;
}

static void tell(NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

void SGUseTheme(NSString *name) {
    const SGBundledTheme *theme = bundled(name);
    if (!theme) return;
    if (!SGRedesignAvailable() && strcmp(theme->base, "classic")) {
        tell(name, [NSString stringWithFormat:@"This theme is drawn with Liquid Glass, which needs iOS 26. This phone runs iOS %@.", UIDevice.currentDevice.systemVersion]);
        return;
    }
    NSString *why = nil;
    NSData *package = [NSData dataWithBytes:theme->package length:theme->length];
    if (!SGStyleInstallPackage(package, &why)) {
        tell(@"Not installed", why);
        return;
    }
    [NSUserDefaults.standardUserDefaults setObject:SGStyleDigest(package) forKey:SGKeyStyleBundled];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:name message:@"The theme applies when Spotify restarts." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Later" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Restart" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { SGRestartSpotify(); }]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

NSData *SGThemeFile(NSString *name, NSString *path) {
    const SGBundledTheme *theme = bundled(name);
    NSDictionary *root = theme ? [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytesNoCopy:(void *)theme->package length:theme->length freeWhenDone:NO] options:0 error:nil] : nil;
    id file = root[@"files"][path];
    if ([file isKindOfClass:NSString.class]) return [file dataUsingEncoding:NSUTF8StringEncoding];
    return [file isKindOfClass:NSDictionary.class] ? [[NSData alloc] initWithBase64EncodedString:file[@"base64"] ?: @"" options:0] : nil;
}

// The style engine's first slice (0.84.0, docs/style-engine-plan.md): a stylesheet in the Files app, read again on a
// tap. A sheet with problems is not applied; the last good one stays and the problems are listed.
// Every problem of the last reload, one row each: where it is, and what is wrong (phase 2's Problems page).
static UIViewController *problemsPage(void) {
    NSMutableArray<SGModRow *> *errors = [NSMutableArray array], *warnings = [NSMutableArray array];
    for (NSString *problem in SGStyleProblems()) {
        // "file:line:col: severity: message"
        NSRange sev = [problem rangeOfString:@": error: "];
        BOOL error = sev.location != NSNotFound;
        if (!error) sev = [problem rangeOfString:@": warning: "];
        NSString *where = sev.location != NSNotFound ? [problem substringToIndex:sev.location] : @"";
        NSString *what = sev.location != NSNotFound ? [problem substringFromIndex:NSMaxRange(sev)] : problem;
        SGModRow *row = SGActionRow(what, where, ^{});
        [(error ? errors : warnings) addObject:row];
    }
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    if (errors.count) [sections addObject:SGNotedSection(@"Errors", errors, @"A sheet with errors is not applied: the last good one stays on screen.")];
    if (warnings.count) [sections addObject:SGNotedSection(@"Warnings", warnings, @"Warnings do not stop the sheet: these parts wait for a later build or are ignored.")];
    if (!sections.count) [sections addObject:SGSection(nil, @[SGActionRow(@"No problems", @"The last reload was clean", ^{})])];
    return [[SGModPage alloc] initWithTitle:@"Problems" intro:nil sections:sections footer:nil];
}

// The style engine (docs/style-engine-plan.md): a stylesheet in the Files app, read again on a tap. A sheet with
// errors is not applied; the last good one stays and the Problems page says what is wrong.
static SGModSection *stylesheetSection(void) {
    SGModRow *reload = SGStatActionRow(@"Reload theme", @"Files › Spotify › spoti.pw › Themes › current › styles.css",
                                       ^NSString *{ return SGStyleStatus(); }, ^{ SGStyleReload(nil); });
    reload.refreshOn = SGStyleDidReloadNotification;
    SGModRow *problems = SGPageRow(@"Problems", ^UIViewController *{ return problemsPage(); });
    problems.value = ^NSString *{
        NSUInteger n = SGStyleProblems().count;
        return n ? [NSString stringWithFormat:@"%lu", (unsigned long)n] : @"None";
    };
    problems.refreshOn = SGStyleDidReloadNotification;
    // the current theme as a .spotifriedtheme for AirDrop, Files or Messages; opening one installs it (phase 7)
    SGModRow *export = SGStatActionRow(@"Export theme", @"Share the current theme as a .spotifriedtheme file", ^NSString *{ return @""; }, ^{
        NSURL *file = SGStyleExportPackage(@"My theme");
        UIViewController *top = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) if (window.isKeyWindow) top = window.rootViewController;
        }
        while (top.presentedViewController) top = top.presentedViewController;
        if (!file) {
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"No theme to export" message:@"Themes › current has no styles.css." preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [top presentViewController:alert animated:YES completion:nil];
            return;
        }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[file] applicationActivities:nil];
        share.popoverPresentationController.sourceView = top.view;
        [top presentViewController:share animated:YES completion:nil];
    });
    return SGNotedSection(@"Stylesheet", @[SGWithSymbol(reload, @"paintbrush"), SGWithSymbol(problems, @"exclamationmark.triangle"), SGWithSymbol(export, @"square.and.arrow.up")],
                          @"Changes to the theme's files apply by themselves. Open a .spotifriedtheme file from Files to install a theme.");
}

UIViewController *SGAppearanceSettingsPage(void) {
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    [rows addObjectsFromArray:SGRedesignedUIStored() ? SGRAppearanceRows() : SGNativeAppearanceRows()];
    // The app font works on every version the mod runs on, not only where the redesign does.
    [rows addObjectsFromArray:SGAppFontRows()];
    NSMutableArray<SGModSection *> *sections = [NSMutableArray arrayWithObjects:SGNotedSection(nil, rows, @"Some changes apply after you restart Spotify."), stylesheetSection(), nil];
    // The cover or gradient behind Home also lies behind Search, Library, the side menu, Settings and the mod's pages,
    // so it sits with the look as a whole rather than under Home (owner's request 2026-11-24).
    if (SGRedesignAvailable() && SGRedesignedUIStored()) {
        [sections addObject:SGSection(@"Background", SGRHomeGradientRows())];
        [sections addObject:SGNotedSection(@"Glass and shape", SGRGlassShapeRows(), @"Applies after you restart Spotify.")];
        [sections addObject:SGNotedSection(@"Layout", SGRLayoutRows(), @"Applies after you restart Spotify. Hide and reorder Home's shelves in Home > Arrange Home.")];
    }
    return [[SGModPage alloc] initWithTitle:@"Appearance" intro:nil sections:sections footer:nil];
}

UIViewController *SGNavbarPage(void) {
    return SGRedesignedUIStored() ? SGRNavbarSettingsPage() : SGNavbarSettingsPage();
}

// Home's look: the redesign's style (its background is on Appearance, being every main page's), or the native look's
// gradient, pull to refresh and hidden parts (Home & Library had them).
UIViewController *SGHomeLookSettingsPage(void) {
    NSArray<SGModSection *> *sections = SGRedesignedUIStored() ? @[
        SGSection(@"Style", @[SGRHomeStyleRow(), SGRHomeTitleRow(), SGRHomeTopPicksRow(), SGRProfilePhotoRow()]),
    ] : SGNativeHomeSections();
    // Arrange Home works on the feed, so either look has it, first.
    SGModRow *arrange = SGWithSymbol(SGPageRow(@"Arrange Home", ^UIViewController *{ return SGHomeArrangePage(); }), @"square.stack.3d.up");
    arrange.subtitle = @"Reorder and hide Home's sections";
    sections = [@[SGSection(nil, @[arrange])] arrayByAddingObjectsFromArray:sections];
    return [[SGModPage alloc] initWithTitle:@"Home" intro:nil sections:sections footer:nil];
}

UIViewController *SGNowPlayingBarPage(void) {
    return SGRedesignedUIStored() ? SGRNowPlayingBarSettingsPage() : SGNowPlayingBarSettingsPage();
}

// Spotify's other pages: the redesign's album and artist settings, or the native look's sub-pages for playlists,
// Your Library, albums and artists; the alphabet index of long lists in either look.
UIViewController *SGPagesSettingsPage(void) {
    NSMutableArray<SGModSection *> *sections = [NSMutableArray array];
    if (SGRedesignedUIStored()) {
        [sections addObjectsFromArray:SGRAlbumSettingsSections()];
        [sections addObject:SGNotedSection(@"Artists", @[
            SGRArtistLogoRow(),
            SGHideRow(@"Upcoming concerts", @"An artist's tour dates under their name. Applies after you restart Spotify", SGKeyConcerts),
        ], @"Only the artist's name is sent to Apple Music.")];
    } else {
        [sections addObject:SGSection(nil, SGNativePageRows())];
    }
    [sections addObject:SGNotedSection(@"Lists", @[SGWithSymbol(SGAlphaIndexRow(), @"textformat.abc")],
                                       @"Applies after you restart Spotify.")];
    return [[SGModPage alloc] initWithTitle:@"Pages" intro:nil sections:sections footer:nil];
}

SGModRow *SGBlockedArtistsRow(void) {
    SGModRow *blocked = SGPageRow(@"Blocked artists", ^UIViewController *{ return SGArtistBlockSettingsPage(); });
    blocked.value = ^NSString *{
        return SGFlag(SGKeyArtistBlock, NO) ? @(SGBlockedArtists().count).stringValue : @"Off";
    };
    return blocked;
}

// Pronunciation, translation, word sweeping and line meanings exist only in the redesign's lyrics.
UIViewController *SGLyricsSettingsPage(void) {
    BOOL redesigned = SGRedesignedUIStored();
    NSMutableArray<SGModSection *> *sections = [NSMutableArray arrayWithObject:SGLyricsSourcesSection(redesigned)];
    if (redesigned) {
        SGModRow *landscape = SGSwitchRow(@"Landscape lyrics", @"Show lyrics beside the player controls", SGRKeyLyricsLandscape);
        landscape.changed = ^(BOOL on) { SGRPlayerLyricsOrientationChanged(); };
        [sections addObject:SGSection(@"Display", @[landscape,
            SGLyricsWordTimingRow(), SGLyricsRomanisedRow(), SGLyricsFuriganaRow(), SGLyricsDelayRow(),
            SGRLyricsTextSizesRow(), SGLyricsTranslationLanguageRow(), SGLyricsMeaningsRow(), SGLyricsMeaningMarkersRow(),
            SGSwitchRow(@"Auto-hide portrait controls", @"Bring them back with a tap after a few seconds", SGRKeyLyricsAutoHide),
            SGSwitchRow(@"Auto-hide landscape controls", @"Bring them back with a tap after a few seconds", SGRKeyLyricsLandscapeAutoHide),
            SGSwitchRow(@"Show Translate button", @"Pronunciation and translation in the player lyrics", SGRKeyPlayerTranslateButton)])];
        [sections addObject:SGSection(@"Translation", @[SGTranslateEverySongRow(), SGGeminiKeyRow(), SGSavedTranslationsRow()])];
    } else {
        // Lock screen lyrics moved to the Lock Screen page; the glass card is the native look's own.
        [sections addObject:SGSection(nil, @[SGGlassLyricsRow()])];
    }
    // The redesign's page leads with a live preview of the lyrics, a glass pill to search the song it plays,
    // the presets and the sliders and font behind the Adjust button; every change applies to the app's lyrics at once.
    if (redesigned) return SGRLyricsSettingsPage(@"Lyrics", nil, sections);
    return [[SGModPage alloc] initWithTitle:@"Lyrics" intro:nil sections:sections footer:nil];
}

// What the full-screen player shows. Gestures and blocked artists are in Features, the now playing bar and Spotify's
// other pages have pages of their own, and the lyrics' controls are on the Lyrics page.
UIViewController *SGPlayerSettingsPage(void) {
    SGModSection *video = SGSection(nil, @[
        SGHideRow(@"Hide \u201cSwitch to video\u201d", @"The chip over a song's title when it has a music video", SGKeyHideVideoSwitch),
    ]);
    if (SGRedesignedUIStored()) return SGRPlayerSettingsPage(@[video]);
    NSMutableArray<SGModSection *> *sections = [NSMutableArray arrayWithObject:SGSection(nil, @[
        SGWithSymbol(SGPageRow(@"Queue & devices", ^UIViewController *{ return SGQueueSettingsPage(); }), @"text.line.first.and.arrowtriangle.forward"),
    ])];
    [sections addObjectsFromArray:SGNativePlayerScreenSections()];
    [sections addObject:video];
    return [[SGModPage alloc] initWithTitle:@"Player" intro:SGRestartNote sections:sections footer:nil];
}
