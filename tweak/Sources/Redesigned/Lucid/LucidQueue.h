// The songs to come, dealt out of the stack under the playing card (LucidQueue.m).
#import "SGRLucid.h"
#import "LucidCard.h"

@interface SGRLucidQueue : UIView
@property (nonatomic, readonly) UITableView *table;
- (void)refresh;
// `fan` 0 in the stack to 1 dealt out; `top` the playing card's foot, where the stack is.
- (void)poseAt:(CGFloat)fan top:(CGFloat)top put:(SGRLucidPut)put;
- (void)dress;
@end
