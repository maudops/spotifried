#import <Foundation/Foundation.h>

// Runs `block` on the main thread and waits for it up to `timeout` seconds. NO when main did not get to it
// in time; the block still runs once main is free. Called on main, it runs the block at once. Never call it
// from a block main is waiting on.
BOOL SGRunOnMain(NSTimeInterval timeout, dispatch_block_t block);
