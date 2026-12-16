#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Artist.h"

// The redesign's artist row of the Pages page (App/Pages.m); only the artist's name is sent to Apple Music.
SGModRow *SGRArtistLogoRow(void) {
    return SGSwitchRow(@"Artist logos", @"From Apple Music, in place of the name when a logo is available", SGRKeyArtistLogo);
}
