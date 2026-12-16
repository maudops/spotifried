// Each theme's own settings, as lists the pages are built from.
#import "Core/SGCore.h"
#import "Core/SGThemeOptions.h"
#import "Native/Appearance/Appearance.h"
#import "Native/Home/Home.h"
#import "Native/Player/NowPlaying.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Kit/SGRWallpaper.h"
#import "Redesigned/Player/Player.h"
#import "Shared/Player/PlayerSettings.h"
#import "Themes.h"

NSNotificationName const SGTOptionChanged = @"SGTOptionChanged";

@implementation SGTOption
@end
@implementation SGTGroup
@end
@implementation SGTTheme
@end

static SGTOption *option(SGTKind kind, NSString *title, NSString *name, NSInteger fallback) {
    SGTOption *option = [SGTOption new];
    option.kind = kind;
    option.title = title;
    option.name = name;
    option.fallback = fallback;
    return option;
}

static SGTOption *toggle(NSString *title, NSString *name) {
    return option(SGTSwitch, title, name, 1);
}

static SGTOption *segments(NSString *title, NSString *name, NSArray<NSString *> *choices) {
    SGTOption *made = option(SGTSegments, title, name, 0);
    made.choices = choices;
    return made;
}

static SGTOption *swatches(NSString *title, NSString *name, NSArray<NSString *> *colours, NSArray<NSDictionary *> *sets) {
    SGTOption *made = option(SGTSwatches, title, name, 0);
    made.choices = colours;
    made.sets = sets;
    return made;
}

static SGTGroup *group(NSString *title, NSArray<SGTOption *> *options) {
    SGTGroup *group = [SGTGroup new];
    group.title = title;
    group.options = options;
    return group;
}

static SGTTheme *theme(NSString *name, NSString *line, SGTLook look, NSString *note, NSArray<SGTGroup *> *groups) {
    SGTTheme *theme = [SGTTheme new];
    theme.name = name;
    theme.line = line;
    theme.look = look;
    theme.note = note;
    // every theme's opening as Spotify starts (Redesigned/Opening, Native/Opening), which it can be without
    SGTOption *opening = toggle(@"Opening", @"opening");
    opening.note = @"Plays as Spotify opens";
    theme.groups = [groups arrayByAddingObject:group(@"Launch", @[opening])];
    return theme;
}

static NSDictionary *metal(NSString *chassis, NSString *panel, NSString *raised, NSString *button, NSString *light, NSString *dark) {
    return @{@"--chassis": chassis, @"--panel": panel, @"--panel-raised": raised, @"--button": button, @"--bevel-light": light, @"--bevel-dark": dark};
}

static NSDictionary *display(NSString *text, NSString *dim) {
    return @{@"--lcd-text": text, @"--lcd-dim": dim};
}

static SGTTheme *amp(void) {
    return theme(@"Amp '97", @"A late 90s desktop player, all steel and pixels", SGTLookAmp,
                 @"Player options show the next time you open the player. Colours, Home and playlists change after a restart.", @[
        group(@"Case", @[
            // steel, brass, silver, blue, wine: the swatch is the key's face
            swatches(@"Metal", @"metal", @[@"#4A4A5E", @"#6F6238", @"#6E6A60", @"#2F4A6B", @"#5A2E38"], @[
                metal(@"#1B1B24", @"#2E2E3C", @"#3A3A4C", @"#4A4A5E", @"#5C5C78", @"#08080C"),
                metal(@"#1D190F", @"#3A3320", @"#544A2F", @"#6F6238", @"#9C8A54", @"#120F07"),
                metal(@"#262522", @"#45423B", @"#5A564E", @"#6E6A60", @"#B5B1A3", @"#141310"),
                metal(@"#0D1622", @"#1B2C42", @"#243A56", @"#2F4A6B", @"#4F709A", @"#070D15"),
                metal(@"#1A0C10", @"#351A21", @"#46242C", @"#5A2E38", @"#80495A", @"#0D0507"),
            ]),
            swatches(@"Display", @"display", @[@"#3CFF4A", @"#F7A21B", @"#5AD8FF", @"#FF5A5A", @"#F2F2F2"], @[
                display(@"#3CFF4A", @"#2FB23C"), display(@"#F7A21B", @"#B5761A"), display(@"#5AD8FF", @"#3F9ABF"),
                display(@"#FF5A5A", @"#C24A4A"), display(@"#F2F2F2", @"#A8A8A8"),
            ]),
        ]),
        group(@"Display", @[
            segments(@"Visualizer", @"visualizer", @[@"Bars", @"Scope", @"Off"]),
            toggle(@"Falling peaks", @"peaks"),
            segments(@"Clock", @"clock", @[@"Played", @"Left"]),
            toggle(@"Scan lines", @"scan"),
            toggle(@"Gliding title", @"glide"),
        ]),
        group(@"Player", @[
            toggle(@"Level meters", @"player.meters"),
            toggle(@"Lyrics display", @"player.lyrics"),
            toggle(@"Cover in a frame", @"player.frame"),
        ]),
        group(@"Home", @[
            toggle(@"Quick play display", @"home.display"),
            toggle(@"Numbered list", @"home.numbers"),
        ]),
    ]);
}

static SGTOption *noted(SGTOption *option, NSString *note) {
    option.note = note;
    return option;
}

static SGTOption *off(SGTOption *option) {
    option.fallback = 0;
    return option;
}

static SGTOption *picked(SGTOption *option, NSInteger fallback, NSArray<NSDictionary *> *sets) {
    option.fallback = fallback;
    option.sets = sets;
    return option;
}

static SGTOption *slider(NSString *title, NSString *name, NSInteger fallback, NSDictionary *(^sets)(NSInteger)) {
    SGTOption *made = option(SGTSlider, title, name, fallback);
    made.setsFor = sets;
    return made;
}

static NSDictionary *accent(NSString *colour) {
    return @{@"--accent": colour};
}

static SGTTheme *apple(void) {
    return theme(@"Apple Music", @"Big covers, red accent, colours that move with the song", SGTLookApple,
                 @"Most of this changes after a restart.", @[
        group(@"Colour", @[
            swatches(@"Accent", @"accent", @[@"#FA2D48", @"#0A84FF", @"#30D158", @"#FF9F0A", @"song"],
                     @[accent(@"#FA2D48"), accent(@"#0A84FF"), accent(@"#30D158"), accent(@"#FF9F0A"), accent(@"song")]),
            picked(segments(@"Pages", @"pages", @[@"Black", @"Song\u2019s colours"]), 0, @[@{}, @{SGRKeyHomeBackground: @(SGRBackgroundColours)}]),
        ]),
        group(@"Player", @[
            picked(segments(@"Background", @"playerBackground", @[@"Moving", @"Blurred", @"Black"]), 0, @[@{},
                @{SGRKeyPlayerBackground: @(SGRPlayerBackgroundStill)},
                @{SGRKeyPlayerBackground: @(SGRPlayerBackgroundStill), SGRKeyPlayerBackdropOpacity: @0}]),
            toggle(@"Cover shrinks when paused", @"pausedShrink"),
            toggle(@"Volume slider", SGRKeyPlayerVolume),
        ]),
        group(@"Lyrics", @[
            toggle(@"Blur the lines not sung", @"lyricsBlur"),
            picked(segments(@"Text size", @"lyricsSize", @[@"S", @"M", @"L"]), 1, nil),
        ]),
        group(@"Pages", @[
            toggle(@"Big cards on Home", SGRKeyHomeTopPicks),
            toggle(@"Lists at the top of Library", @"libraryLists"),
            toggle(@"Search as a round button", @"roundSearch"),
        ]),
    ]);
}

static NSDictionary *phosphor(NSString *bright, NSString *dim, NSString *cursor) {
    return @{@"--phosphor": bright, @"--phosphor-dim": dim, @"--cursor": cursor};
}

static SGTTheme *terminal(void) {
    // The three looks of the concept of 2026-12-11 (docs/concepts/terminal/rebuild.html): tmux is the sheet's own variables, the
    // others replace them (themes-next/terminal/styles.css); the bar, tabs and covers read the choice natively.
    NSDictionary *commander = @{@"--paper": @"#0D0800", @"--raised": @"#1B1100", @"--ink": @"#FFB52E", @"--ink-dim": @"#B27A14",
        @"--ink-faint": @"#4D3405", @"--hot": @"#FFF0B8", @"--ontop": @"#170D00", @"--box": @"#B27A14", @"--key-bg": @"#46A3B5"};
    NSDictionary *riced = @{@"--paper": @"#1D2021", @"--raised": @"#282828", @"--ink": @"#EBDBB2", @"--ink-dim": @"#A89984",
        @"--ink-faint": @"#504945", @"--hot": @"#FABD2F", @"--ontop": @"#1D2021", @"--box": @"#A89984", @"--round": @"9pt",
        @"--key-bg": @"#B8BB26", @"--look-covers": @"blocks"};
    return theme(@"Terminal", @"Spotify in a terminal: tmux, Commander or Riced", SGTLookTerminal,
                 @"Changes are saved to this theme only, and show after a restart.", @[
        group(@"Look", @[
            picked(segments(@"Look", @"look", @[@"tmux", @"Commander", @"Riced"]), 0, @[@{}, commander, riced]),
        ]),
        group(@"Screen", @[
            noted(swatches(@"Phosphor", @"phosphor", @[@"#33FF66", @"#FFB000", @"#E8E8E8", @"#59B7FF"], @[
                phosphor(@"#33FF66", @"#1F9A42", @"#FFB000"), phosphor(@"#FFB000", @"#A87410", @"#FFE08A"),
                phosphor(@"#E8E8E8", @"#8E8E8E", @"#FFFFFF"), phosphor(@"#59B7FF", @"#377FB8", @"#FFB000"),
            ]), @"tmux's colour"),
            toggle(@"Scan lines", @"scan"),
            toggle(@"Glow", @"glow"),
        ]),
        group(@"Prompt", @[
            toggle(@"Blinking cursor", @"prompt.blink"),
            segments(@"Progress", @"prompt.progress", @[@"=>--", @"##--", @"\u2588\u2591\u2591"]),
        ]),
        group(@"Pages", @[
            picked(toggle(@"Covers", @"covers"), 1, @[@{@"--covers": @"none"}, @{}]),   // drawn in dots or blocks
            picked(toggle(@"Titles as folders", @"folders"), 1, @[@{@"--folder": @"none"}, @{}]),
        ]),
    ]);
}

static SGTTheme *lucid(void) {
    return theme(@"Lucid", @"Clear glass over the song's colours", SGTLookLucid,
                 @"Most of this changes after a restart.", @[
        group(@"Colours", @[
            slider(@"How strong", @"strength", 70, nil),
            slider(@"How fast they drift", @"drift", 35, ^NSDictionary *(NSInteger value) {
                // 25 to 300 % of the standard speed, which is the slider's 35
                return @{@"spotifyglass.redesign.fluid.speed": @(value <= 35 ? 25 + value * 75 / 35 : 100 + (value - 35) * 200 / 65)};
            }),
            segments(@"Taken from", @"oneColour", @[@"Song", @"One colour"]),
        ]),
        group(@"Glass", @[
            picked(segments(@"Kind", @"kind", @[@"Clear", @"Frosted"]), 0, @[@{}, @{@"--kind": @"glass"}]),
            slider(@"Roundness", @"roundness", 80, ^NSDictionary *(NSInteger value) {
                return @{@"--round": [NSString stringWithFormat:@"%ldpt", (long)lround(value * 18 / 80.0)]};
            }),
            picked(toggle(@"Bright edges", @"edges"), 1, @[@{@"--rim": @"alpha ( white , 0% )", @"--rim-big": @"alpha ( white , 0% )"}, @{}]),
        ]),
        group(@"Playing bar", @[
            picked(toggle(@"Fills as the song plays", @"fills"), 1, @[@{@"--progress": @"line"}, @{}]),
        ]),
    ]);
}

// Pod (docs/concepts/ipod): White is the sheet as it is; Black a black face and a red bar (Redesigned/Pod/ reads the look).
static SGTTheme *pod(void) {
    NSDictionary *black = @{@"--hi": @"#C8102E", @"--key": @"#C8102E"};
    return theme(@"Pod", @"A click-wheel music player of 2004", SGTLookPod, @"Changes show after a restart.", @[
        group(@"Look", @[
            picked(segments(@"Face", @"look", @[@"White", @"Black"]), 0, @[@{}, black]),
            noted(segments(@"Device", @"device", @[@"Wheel", @"Screen"]), @"Screen: no face or wheel, the player\u2019s screen over the whole display, with keys and tabs"),
        ]),
        group(@"Wheel", @[
            noted(toggle(@"Clicks", @"clicks"), @"a tick you feel as the ring turns"),
        ]),
    ]);
}

static SGTTheme *spotify(void) {
    return theme(@"Spotify", @"Spotify's own look, with the parts you choose hidden", SGTLookSpotify,
                 @"Changes show after a restart.", @[
        group(@"Colour", @[
            swatches(@"Accent", @"accent", @[@"#1ED760", @"#3D91F4", @"#E8115B", @"#FFC862", @"#FFFFFF"],
                     @[@{SGKeyAccent: @(-1)}, @{SGKeyAccent: @0x3D91F4}, @{SGKeyAccent: @0xE8115B}, @{SGKeyAccent: @0xFFC862}, @{SGKeyAccent: @0xFFFFFF}]),
            off(noted(toggle(@"Pure black", SGKeyAmoled), @"Black pages instead of dark grey")),
        ]),
        group(@"Home", @[
            off(noted(toggle(@"Colour at the top", SGKeyHomeGradient), @"The gradient behind the greeting")),
            off(noted(toggle(@"Hide the filter row", SGHideHomePills), @"All, Music and Podcasts")),
        ]),
        group(@"Player", @[
            off(noted(toggle(@"Glass buttons", SGKeyPlayer), @"At the top of the player")),
            off(noted(toggle(@"Hide the video switch", SGKeyHideVideoSwitch), @"The chip over a song\u2019s title")),
        ]),
    ]);
}

NSArray<SGTTheme *> *SGTThemes(void) {
    static NSArray *themes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        themes = @[apple(), amp(), terminal(), lucid(), pod(), spotify()];
    });
    return themes;
}

SGTTheme *SGTThemeNamed(NSString *name) {
    for (SGTTheme *theme in SGTThemes()) if ([theme.name isEqualToString:name]) return theme;
    return nil;
}

NSInteger SGTChoice(SGTTheme *theme, NSString *name) {
    for (SGTGroup *group in theme.groups) for (SGTOption *option in group.options) if ([option.name isEqualToString:name]) return SGTValue(theme, option);
    return 1;
}

NSString *SGTAccent(SGTTheme *theme) {
    for (SGTGroup *group in theme.groups) for (SGTOption *option in group.options)
        if ([option.name isEqualToString:@"accent"]) return option.choices[(NSUInteger)SGTValue(theme, option)];
    return nil;
}

static BOOL isSetting(SGTOption *option) {
    return [option.name hasPrefix:@"spotifyglass."];
}

NSInteger SGTValue(SGTTheme *theme, SGTOption *option) {
    id value = SGThemeOptionOf(theme.name, option.name);
    // a setting's key: what it is now, where the theme on screen is this one
    if (!value && isSetting(option) && [theme.name isEqualToString:SGThemeNow()]) return SGFlag(option.name, option.fallback != 0);
    NSInteger number = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : option.fallback;
    return option.choices ? MAX(0, MIN((NSInteger)option.choices.count - 1, number)) : number;
}

void SGTSetValue(SGTTheme *theme, SGTOption *option, NSInteger value) {
    BOOL own = value == option.fallback;
    SGSetThemeOptionOf(theme.name, option.name, own && !isSetting(option) ? nil : @(value));   // a setting may be stored the other way for every theme
    for (NSDictionary *each in option.sets) for (NSString *name in each) SGSetThemeOptionOf(theme.name, name, nil);
    if (option.setsFor) {
        NSDictionary *made = option.setsFor(value);
        for (NSString *name in made) SGSetThemeOptionOf(theme.name, name, own ? nil : made[name]);
    }
    NSDictionary *set = !own && value < (NSInteger)option.sets.count ? option.sets[(NSUInteger)value] : nil;
    for (NSString *name in set) SGSetThemeOptionOf(theme.name, name, set[name]);
    [NSNotificationCenter.defaultCenter postNotificationName:SGTOptionChanged object:theme];
}
