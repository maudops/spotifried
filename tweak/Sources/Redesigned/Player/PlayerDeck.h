// The player drawn by the mod, for a theme with Kit/SGRDeck.h's windows: what it does (PlayerDeck.x), and the two looks it
// has, Amp '97's in the same file and Terminal's (PlayerTerm.m), which overrides what is marked here. Main thread only.
#import <UIKit/UIKit.h>
#import "Shared/Lyrics/Lyrics.h"
#import "Shared/Player/PlayerState.h"

// The seek bar: it follows the finger and seeks as that lifts.
@interface SGRDeckSeek : UIControl
@property (nonatomic) CGFloat share;
@property (nonatomic, copy) void (^onSeek)(CGFloat share);
@end

@interface SGRPlayerDeck : UIView <SGPlayerStateObserver> {
    UIView *_cover;
    SGRDeckSeek *_seek;
}
@property (nonatomic, readonly) UIView *cover;
@property (nonatomic) BOOL wordsOpen;
- (void)refresh;
- (BOOL)playing;
- (void)togglePlay;
- (void)skip:(BOOL)next;
- (void)swiped:(UISwipeGestureRecognizer *)swipe;
- (void)linesTapped;
- (void)pressState:(NSString *)identifier;   // fires Spotify's control and looks at its state again

// A look's: makes the parts, with _cover and _seek, and shows what it is told.
- (void)build;
- (UIView *)wordsHost;                       // made for the words when they first open
- (void)showPlaying;
- (void)showTitle:(NSString *)title artist:(NSString *)artist album:(NSString *)album;
- (void)showArt:(UIImage *)art;
- (void)showFrom:(NSString *)from kind:(NSString *)kind;
- (void)showShuffle:(BOOL)shuffling repeat:(BOOL)repeating one:(BOOL)one saved:(NSString *)saved device:(NSString *)device words:(BOOL)words;
- (void)showBefore:(NSString *)before now:(NSString *)now after:(NSString *)after line:(NSInteger)at of:(NSArray<SGKaraokeLine *> *)lines;
- (void)drawMs:(NSInteger)ms of:(double)length;
- (void)showLevels:(const float *)level left:(float)left right:(float)right;   // 20 of them, 0 to 1, thirty times a second
@end

@interface SGRTermDeck : SGRPlayerDeck
@end

void SGRDeckPress(UIView *root, NSString *identifier);   // a key's tap handed to Spotify's control
NSString *SGRDeckClock(NSInteger ms);                    // "3:07"
