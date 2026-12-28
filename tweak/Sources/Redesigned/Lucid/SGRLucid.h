// Lucid, to the concept of 2026-12-19 the owner approved (docs/concepts/lucid/pocket.html, 390x844): one object, a card.
// The now playing bar is the playing song's card standing in a clear pocket (the tab bar); pulled up it is the player,
// thrown sideways the next song, pushed up again the queue, turned over the lyrics.
//
//   SGRLucid.m     what the theme's page chose, the fonts, and the pictures baked once per song or per choice
//   LucidCard.m    the card: two faces, drawn once and then only moved
//   LucidStage.x   where the cards stand, the finger and the springs, and Spotify's own player behind them
//   LucidQueue.m   the songs to come, dealt out
//
// Main thread only, but for the baking.
#import <UIKit/UIKit.h>

@class SPTPlayerTrack;

BOOL SGRLucidTheme(void);
// How wide the open player's full cover is, in screen widths, on a screen of this size: down to 14 points over the title.
CGFloat SGRLucidCoverSide(CGSize screen);
// Set while Lucid builds Spotify's Connect sheet ahead, out of sight (LucidStage.x): Connect/ConnectSheet.x hides it and puts it away.
extern BOOL SGRConnectWarming;

typedef NS_ENUM(NSInteger, SGRLucidGlass) { SGRLucidClear, SGRLucidFrosted, SGRLucidSmoke, SGRLucidNoGlass };
typedef NS_ENUM(NSInteger, SGRLucidCover) { SGRLucidCoverFull, SGRLucidCoverFramed, SGRLucidCoverDisc };
typedef NS_ENUM(NSInteger, SGRLucidBar) { SGRLucidBarLine, SGRLucidBarThick, SGRLucidBarWave, SGRLucidBarFuse, SGRLucidBarSmoke };
typedef NS_ENUM(NSInteger, SGRLucidKey) { SGRLucidKeyBare, SGRLucidKeyRing, SGRLucidKeySolid };

typedef NS_ENUM(NSInteger, SGRLucidSkip) { SGRLucidSkipPages, SGRLucidSkipSlide, SGRLucidSkipMelt, SGRLucidSkipZoom, SGRLucidSkipCube, SGRLucidSkipWheel };

typedef struct {
    SGRLucidGlass glass;
    CGFloat edge, corner, light;   // 0-1, points, 0-1.5
    BOOL oneColour;
    NSInteger colour;              // 0xRRGGBB, for oneColour
    SGRLucidCover cover;
    SGRLucidBar bar;
    BOOL smokeLine;                // the now playing bar's line: smoke (default) or plain
    SGRLucidKey key;
    SGRLucidSkip skip;             // how one song gives way to the next
    BOOL names;
    NSInteger font, weight;        // the page's order: sans round wide serif mono; light bold heavy
    CGFloat size, pace;            // 0.85-1.2; the springs' w, 11-23
    CGFloat drift;                 // 0-1, how fast the light on the playing card wanders; 0 holds it still
} SGRLucidLook;

// What the theme's page says now. SGRLucidLookChanged is posted when it says something else.
extern NSNotificationName const SGRLucidLookChanged;
const SGRLucidLook *SGRLucidNow(void);

UIFont *SGRLucidFont(CGFloat size, UIFontWeight weight);   // the chosen family
UIFont *SGRLucidTitleFont(CGFloat size);                   // and the chosen weight and size

// A pane of the chosen glass, and the light on its edge: both stretch from their middle.
UIImage *SGRLucidPane(CGFloat radius);
UIImage *SGRLucidRim(CGFloat radius);

// One song's pictures. The light is its cover shrunk to a few points of colour and grown again: a blur that is a small
// picture, so moving it costs nothing.
@interface SGRLucidArt : NSObject
@property (nonatomic, strong, readonly) UIImage *cover, *light, *veil, *fade;   // fade: the light over the cover's foot
@end

// `done` at once when it is there already, else when it is. nil for a track with no cover to find.
void SGRLucidLoadArt(SPTPlayerTrack *track, void (^done)(SGRLucidArt *art));
SGRLucidArt *SGRLucidNoArt(void);
// The light of any picture, for a page that is lit by its own.
void SGRLucidLight(UIImage *picture, void (^done)(UIImage *light));

NSString *SGRLucidTitle(SPTPlayerTrack *track);    // with the owner's edits
NSString *SGRLucidArtist(SPTPlayerTrack *track);
void SGRLucidThumb(SPTPlayerTrack *track, void (^done)(UIImage *image));   // 44 pt
