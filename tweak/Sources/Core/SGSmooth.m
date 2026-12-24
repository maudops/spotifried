#import <UIKit/UIKit.h>
#import "SGLog.h"
#import "SGSmooth.h"

@interface SGSmoothKeeper : NSObject
@end

@implementation SGSmoothKeeper {
    CADisplayLink *_link;
    CFTimeInterval _until, _last, _worst;
    NSUInteger _frames, _late;
    NSString *_what;
}

- (void)keep:(NSTimeInterval)seconds what:(NSString *)what {
    CFTimeInterval until = CACurrentMediaTime() + seconds;
    if (!_link) {
        _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
        _link.preferredFrameRateRange = CAFrameRateRangeMake(80, 120, 120);
        _link.paused = YES;
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    if (_link.paused) {
        _what = what;
        _last = _worst = 0;
        _frames = _late = 0;
        _until = until;
        _link.paused = NO;
        return;
    }
    _until = MAX(_until, until);
}

- (void)tick:(CADisplayLink *)link {
    CFTimeInterval now = link.timestamp, due = link.duration;
    if (_last > 0) {
        CFTimeInterval gap = now - _last;
        _frames++;
        _worst = MAX(_worst, gap);
        if (gap > due * 1.5) _late += (NSUInteger)lround(gap / MAX(0.004, due)) - 1;
    }
    _last = now;
    if (CACurrentMediaTime() < _until) return;
    link.paused = YES;
    SGTrace(@"motion", @"%@: %lu frames at %.0f Hz, %lu late, worst %.0f ms", _what, (unsigned long)_frames, due > 0 ? 1 / due : 0, (unsigned long)_late, _worst * 1000);
}
@end

void SGSmooth(NSTimeInterval seconds, NSString *what) {
    if (!NSThread.isMainThread || UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;
    static SGSmoothKeeper *keeper;
    if (!keeper) keeper = [SGSmoothKeeper new];
    [keeper keep:seconds what:what];
}
