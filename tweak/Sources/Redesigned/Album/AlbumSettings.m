#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Album.h"

// The redesign's album sections of the Pages page (App/Pages.m).
NSArray<SGModSection *> *SGRAlbumSettingsSections(void) {
    return @[
        SGNotedSection(@"Album header", @[
            SGSwitchRow(@"Animated cover", @"Apple Music's, where the album has one", SGRKeyAnimatedCovers),
        ], @"Apple Music gets only the artist and album name. Nothing is downloaded in Low Data or Low Power Mode."),
        SGNotedSection(@"Album tracks", @[
            SGHideRow(@"Hide album artists", @"Featured artists stay visible", SGRKeyHideAlbumArtists),
            SGHideRow(@"Hide all track artists", @"Including featured artists", SGRKeyHideAllAlbumArtists),
            SGHideRow(@"Hide explicit tags", @"Next to track artists", SGRKeyHideExplicitAlbumTags),
        ], nil),
    ];
}
