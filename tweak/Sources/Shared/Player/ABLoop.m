#import "Core/SGCore.h"
#import "Shared/Lyrics/Lyrics.h"
#import "ABLoop.h"

NSNotificationName const SGABLoopDidChangeNotification = @"SGABLoopDidChangeNotification";

static NSInteger sg_a = -1, sg_b = -1;
static NSString *sg_track;
static NSTimer *sg_check;
static CFAbsoluteTime sg_lastJump;

static void changed(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:SGABLoopDidChangeNotification object:nil];
}

static void check(void) {
    NSString *track = SGKaraokePlayingTrack();
    if (sg_track && track && ![track isEqualToString:sg_track]) {
        SGLog(@"ab loop: another song, cleared");
        SGABLoopClear();
        return;
    }
    if (sg_a < 0 || sg_b < 0) return;
    NSInteger now = SGKaraokePositionMs();
    // A seek takes a moment to show in the position: one jump per half second.
    if (now >= sg_b && CFAbsoluteTimeGetCurrent() - sg_lastJump > 0.5) {
        sg_lastJump = CFAbsoluteTimeGetCurrent();
        SGKaraokeSeek(sg_a);
    }
}

static void watch(void) {
    if (sg_check) return;
    sg_check = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) { check(); }];
}

void SGABLoopSetA(void) {
    NSInteger now = SGKaraokePositionMs();
    if (now < 0) return;
    sg_track = SGKaraokePlayingTrack();
    sg_a = now;
    if (sg_b >= 0 && sg_b <= sg_a + 500) sg_b = -1;
    SGLog(@"ab loop: A at %ld ms", (long)sg_a);
    watch();
    changed();
}

void SGABLoopSetB(void) {
    NSInteger now = SGKaraokePositionMs();
    if (now < 0) return;
    sg_track = SGKaraokePlayingTrack();
    if (sg_a < 0 || sg_a >= now - 500) sg_a = MAX(0, MIN(sg_a < 0 ? 0 : sg_a, now - 500));
    sg_b = now;
    SGLog(@"ab loop: B at %ld ms, looping from %ld", (long)sg_b, (long)sg_a);
    watch();
    SGKaraokeSeek(sg_a);
    sg_lastJump = CFAbsoluteTimeGetCurrent();
    changed();
}

void SGABLoopClear(void) {
    [sg_check invalidate];
    sg_check = nil;
    sg_a = sg_b = -1;
    sg_track = nil;
    changed();
}

NSInteger SGABLoopA(void) { return sg_a; }
NSInteger SGABLoopB(void) { return sg_b; }
BOOL SGABLoopActive(void) { return sg_a >= 0 && sg_b >= 0; }

static NSString *mmss(NSInteger ms) {
    NSInteger s = ms / 1000;
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(s / 60), (long)(s % 60)];
}

NSString *SGABLoopSummary(void) {
    if (SGABLoopActive()) return [NSString stringWithFormat:@"%@ – %@", mmss(sg_a), mmss(sg_b)];
    if (sg_a >= 0) return [NSString stringWithFormat:@"From %@", mmss(sg_a)];
    return nil;
}
