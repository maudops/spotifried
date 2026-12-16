// The player's settings that do not depend on the look: the Lock Screen page and its flags.
#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "PlayerSettings.h"
#import "Shared/AnimatedArtwork/AnimatedArtwork.h"
#import "Shared/LockScreenArtwork/LockScreenArtwork.h"
#import "Shared/Lyrics/Lyrics.h"

// Lyrics first (the current line in place of the artist, which was on the Lyrics page, and the full-screen Lyrics
// view), then the full-screen artwork, then Spotify's like and dislike buttons.
UIViewController *SGLockScreenSettingsPage(void) {
    NSMutableArray *lyrics = [NSMutableArray arrayWithObject:SGLockScreenLyricsRow()];
    [lyrics addObjectsFromArray:SGLockScreenLyricsViewRows()];
    return [[SGModPage alloc] initWithTitle:@"Lock Screen" intro:SGRestartNote sections:@[
        SGSection(@"Lyrics", lyrics),
        SGSection(@"Full-screen artwork", SGLockScreenMotionRows()),
        SGSection(@"Controls", @[
            SGFlagRow(@"Like and dislike buttons", @"ios-feature-lockscreen.like_dislike_enabled"),
        ]),
    ] footer:nil];
}
