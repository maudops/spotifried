// The Terminal theme's lyrics page (LyricsTerm.m): the song's lines as `less` shows a file.
#import <UIKit/UIKit.h>

@interface SGRTermLyricsView : UIView
@property (nonatomic, readonly) BOOL following;
@property (nonatomic, copy) void (^onQuit)(void);   // given, a `q quit` key closes it
@end
