// Apple Music's queue inside the player (PlayerQueue.m): five switches, "Continue Playing" and the songs to come. Shown in
// the lyrics' room with the cover small beside the title (PlayerLyrics.x), opened by the footer's list (PlayerFooter.x).
#import <UIKit/UIKit.h>

@interface SGRPlayerQueueView : UIView
// Read again now, and from here on whenever the player says something changed while it is on screen.
- (void)refresh;
@end

// The sleep timer as a menu, for a button that shows it on a tap.
UIMenu *SGRSleepTimerMenu(void (^changed)(void));
