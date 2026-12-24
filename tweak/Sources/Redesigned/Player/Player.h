#import <UIKit/UIKit.h>

@class SGRArtworkField;
@class SGModSection;

// The field behind the player.
#define SGRKeyPlayerBackground @"spotifyglass.redesign.player.background"
// The background the ⋯ menu was set to, by theme name: it wins over the theme's own -sg-player-background, which until
// 2026-12-15 overrode every choice there (Animated never ran under any theme).
#define SGRKeyPlayerBackgroundChosen @"spotifyglass.redesign.player.backgroundChosen"
// The player's artwork style: 0 the square cover, 1 a spinning record (PlayerArtwork.x). Read as the cover lays out.
#define SGRKeyPlayerArtworkStyle @"spotifyglass.redesign.player.artworkStyle"
#define SGRKeyPlayerAnimatedFallback @"spotifyglass.redesign.player.animatedFallback"
typedef NS_ENUM(NSInteger, SGRPlayerBackgroundKind) {
    SGRPlayerBackgroundStill,
    SGRPlayerBackgroundColours,
    SGRPlayerBackgroundFluid,
    SGRPlayerBackgroundAnimated,
    SGRPlayerBackgroundVisualiser,
    SGRPlayerBackgroundFill,
};
SGRPlayerBackgroundKind SGRPlayerBackground(void);
SGRPlayerBackgroundKind SGRPlayerAnimatedFallback(void);
NSArray<NSString *> *SGRPlayerBackgroundNames(void);

#define SGRKeyPlayerBackdropOpacity @"spotifyglass.redesign.player.backdropOpacity"
#define SGRKeyPlayerFillOpacity @"spotifyglass.redesign.player.fillOpacity"
#define SGRKeyPlayerFluidOpacity @"spotifyglass.redesign.player.fluidOpacity"
#define SGRKeyPlayerCanvasBlurOpacity @"spotifyglass.redesign.player.canvasBlurOpacity"
#define SGRKeyPlayerLyricsBlurOpacity @"spotifyglass.redesign.player.lyricsBlurOpacity"
#define SGRKeyPlayerVisualiserBlurOpacity @"spotifyglass.redesign.player.visualiserBlurOpacity"
extern NSNotificationName const SGRPlayerBlurOpacityDidChangeNotification;
void SGRPlayerApplyBackgroundToField(SGRArtworkField *field, SGRPlayerBackgroundKind kind);

#define SGRKeyPlayerMotion @"spotifyglass.redesign.player.movingBackground"
#pragma mark - the ⋯ menu (PlayerMenu.x)

void SGRPlayerMenuWatchMoreButton(UIView *button);
void SGRPlayerMenuComesFrom(UIView *button);   // the menu about to open belongs to `button`
// Whether the player's ⋯ menu takes Spotify's context menu `menu` over (asked without taking it): a theme's own restyle
// of that sheet (Menu/DeckMenus.x) then leaves it alone.
BOOL SGRPlayerMenuWillTake(UIViewController *menu);

// Apple Music's header (PlayerApple.x).
void SGRPlayerAppleHeader(UIView *host);
void SGRPlayerAppleEndsChanged(void);   // the queue came or went: its own shuffle takes the place of the row's

// The field behind the player, nil until the player has laid out once (PlayerField.x).
SGRArtworkField *SGRPlayerField(void);
void SGRPlayerHoldField(void);

#pragma mark - the cover (PlayerArtwork.x)

// The sideways list of covers behind the player, nil until one has laid out.
UIView *SGRPlayerCoverList(void);
CGRect SGRPlayerCoverFrameIn(UIView *host);
CGRect SGRPlayerArtworkAreaIn(UIView *host);
void SGRPlayerSetCoverHidden(BOOL hidden);
CGFloat SGRPlayerCoverScale(void);

#pragma mark - the player as a window (PlayerDeck.x)

// Whether a theme's window is over the player, and where its cover is drawn in `host`.
typedef struct { BOOL on; CGRect cover; __unsafe_unretained UIView *host; } SGRPlayerDeckPlace;
SGRPlayerDeckPlace SGRPlayerDeckNow(void);
void SGRPlayerDeckUpdate(void);
void SGRPlayerDeckHideCover(BOOL hidden);
// The whole song's lines in the cover's place, or the cover.
void SGRPlayerDeckShowWords(BOOL open);
// PlayerScroll.x: a scrub holds the swipe that closes the player.
void SGRPlayerScrubBegan(UIView *slider);
void SGRPlayerScrubEnded(void);

#pragma mark - the lyrics in the player (PlayerLyrics.x)

// The Landscape lyrics switch (SGRKeyLyricsLandscape) changed: the lyrics screen rotates into its two-column layout or not.
void SGRPlayerLyricsOrientationChanged(void);
void SGRPlayerForceLandscapeLyrics(void);

// Whether the playing track has lyrics the player can show.
BOOL SGRPlayerLyricsAvailable(void);
// Whether the player is showing them.
BOOL SGRPlayerLyricsOpen(void);
// Shows them, or puts the cover back; does nothing when there are none to show.
void SGRPlayerToggleLyrics(void);
void SGRPlayerLyricsChanged(void);
// Apple Music: the songs to come in the same room the lyrics take (PlayerQueue.h). One of the two shows at a time.
BOOL SGRPlayerQueueOpen(void);
void SGRPlayerToggleQueue(void);
// The small cover beside the title while either is open, as drawn in `host`; CGRectNull otherwise. Hidden, another stands
// in for it on its way to the bar (PlayerPull.x).
CGRect SGRPlayerSmallCoverIn(UIView *host);
void SGRPlayerSmallCoverHidden(BOOL hidden);
#define SGRKeyLyricsAutoHide @"spotifyglass.redesign.lyrics.autoHide"
#define SGRKeyLyricsLandscapeAutoHide @"spotifyglass.redesign.lyrics.landscapeAutoHide"
#define SGRKeyPlayerAllowAutoLock @"spotifyglass.redesign.player.allowAutoLock"
#define SGRKeyPlayerVolumeMatchSlider @"spotifyglass.redesign.player.volume.matchSlider"
#define SGRKeyPlayerTranslateButton @"spotifyglass.redesign.player.translateButton"

// The system volume slider below the player controls.
#define SGRKeyPlayerVolume @"spotifyglass.redesign.player.volume"
#define SGRKeyHidePlayerVolume @"spotifyglass.redesign.player.hideVolume"
#define SGRKeyHidePlayerVolumeThumb @"spotifyglass.redesign.player.hideVolumeThumb"
BOOL SGRPlayerVolumeOn(void);
BOOL SGRPlayerPlaceVolume(UIView *stack, UIView *controls, UIView *row, CGFloat margin);
// PlayerLyrics.x: whether the lyrics fade holds the given bottom-stack view; while it does,
// the lyrics own that view's alpha and the player's own layout passes leave it be.
BOOL SGRLyricsFadedView(UIView *view);

// The cover's color may tint the player's controls.
#define SGRKeyPlayerFollowsCover @"spotifyglass.redesign.player.followsCover"
BOOL SGRPlayerFollowsCover(void);
void SGRPlayerSetCoverAccent(UIColor *cover);
void SGRPlayerPaintCover(UIView *stack);

// Landscape lyrics take over the player when enabled.
#define SGRKeyLyricsLandscape @"spotifyglass.redesign.lyrics.landscape"
void SGRPlayerShowLandscape(BOOL show);

void SGRPlayerMotionLyricsChanged(void);
BOOL SGRPlayerMotionLyricsBlurEnabled(void);
void SGRPlayerMotionSetLyricsBlurEnabled(BOOL enabled);
void SGRPlayerMotionFieldLaidOut(void);
void SGRPlayerMotionCoverLaidOut(void);
BOOL SGRPlayerMotionShowing(void);
// The player has no cover standing on it: a clip or the cover itself (Fill) covers the screen.
BOOL SGRPlayerPictureFills(void);
// A still copy of that picture as the player draws it at `size`, for the transitions, or nil.
UIView *SGRPlayerPictureCopy(CGSize size);
UIView *SGRPlayerMotionPreview(void (^arrived)(void));
CGFloat SGRPlayerClipDim(CGFloat luminance, BOOL contrast, BOOL lyrics);

BOOL SGRPlayerVisualiserShowing(void);
void SGRPlayerVisualiserUpdate(void);
UIView *SGRPlayerVisualiserPreview(void);
void SGRPlayerMenuSetBackground(SGRPlayerBackgroundKind kind);

void SGRPlayerVanish(UIView *view);

UIViewController *SGRPlayerSettingsPage(NSArray<SGModSection *> *more);

// Terminal's spectrum under the player's cover, tmux and Riced (PlayerTermSpectrum.m); does nothing in other themes.
void SGRPlayerTermSpectrum(UIView *tilt, CGFloat scale);
// Whether it shows: the cover then keeps its paused size while playing, so the spectrum keeps its place.
BOOL SGRPlayerTermSpectrumOn(void);
