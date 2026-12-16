#import "SGMain.h"

BOOL SGRunOnMain(NSTimeInterval timeout, dispatch_block_t block) {
    if (NSThread.isMainThread) {
        block();
        return YES;
    }
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_main_queue(), ^{
        block();
        dispatch_semaphore_signal(done);
    });
    return dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC))) == 0;
}
