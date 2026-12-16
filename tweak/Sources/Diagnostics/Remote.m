// The remote link: lets the computer test the app over the internet, with no cable (scripts/relay.py).
//
// The phone cannot be reached from outside its network, so the app does the calling. It asks the relay for the
// next request (a long poll: the relay holds the call up to 25 s), answers it through the tree server's own
// handler (SGServe, Diagnostics.x: the tree, a screenshot, any driver command) and posts the answer back.
// On the computer, scripts/relay.py turns those requests into a local port that scripts/phone.py talks to as
// if the phone were on USB.
//
// FLEX test builds only, and only those made with SG_RELAY_URL (tweak/Makefile, scripts/pipeline.sh). The
// relay hands the phone only what was asked on the computer's own loopback port; the token keeps strangers
// who find the address from posing as the phone.
#import "Diagnostics.h"
#import "Core/SGCore.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>

#ifndef SG_RELAY_URL
#define SG_RELAY_URL ""
#endif
#ifndef SG_RELAY_TOKEN
#define SG_RELAY_TOKEN ""
#endif

static _Atomic double sg_lastJob;   // CFAbsoluteTime of the last request answered (or of the launch)

static NSString *relayBase(void) {
    return @(SG_RELAY_URL);
}

// One synchronous HTTP call on the link's own queue (never main).
static NSData *call(NSURLSession *session, NSMutableURLRequest *request, NSHTTPURLResponse **response, NSError **error) {
    __block NSData *body = nil;
    __block NSURLResponse *got = nil;
    __block NSError *failed = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        body = data;
        got = r;
        failed = e;
        dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    if (response) *response = [got isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)got : nil;
    if (error) *error = failed;
    return body;
}

static NSMutableURLRequest *requestFor(NSString *path, NSDictionary<NSString *, NSString *> *query) {
    NSURLComponents *url = [NSURLComponents componentsWithString:[relayBase() stringByAppendingString:path]];
    NSMutableArray *items = [NSMutableArray arrayWithObject:[NSURLQueryItem queryItemWithName:@"token" value:@(SG_RELAY_TOKEN)]];
    [query enumerateKeysAndObjectsUsingBlock:^(NSString *k, NSString *v, BOOL *stop) {
        [items addObject:[NSURLQueryItem queryItemWithName:k value:v]];
    }];
    url.queryItems = items;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url.URL];
    request.timeoutInterval = 40;
    return request;
}

static void hello(NSURLSession *session) {
    NSMutableURLRequest *request = requestFor(@"/phone/hello", @{});
    request.HTTPMethod = @"POST";
    UIDevice *device = UIDevice.currentDevice;
    NSDictionary *info = @{@"version" : @(SG_VERSION), @"ios" : device.systemVersion ?: @"", @"model" : device.model ?: @""};
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:info options:0 error:nil];
    [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    call(session, request, NULL, NULL);
}

static void runLink(void) {
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForRequest = 40;
    config.waitsForConnectivity = NO;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    NSTimeInterval backoff = 2;
    BOOL greeted = NO, warned = NO;
    for (;;) {
        @autoreleasepool {
            if (!greeted) {
                hello(session);
                greeted = YES;
            }
            NSHTTPURLResponse *response = nil;
            NSError *error = nil;
            NSData *body = call(session, requestFor(@"/phone/next", @{}), &response, &error);
            if (error || !response || (response.statusCode != 200 && response.statusCode != 204)) {
                if (!warned) SGLog(@"remote link: relay unreachable (%@), retrying", error.localizedDescription ?: @(response.statusCode));
                warned = YES;
                greeted = NO;
                [NSThread sleepForTimeInterval:backoff];
                backoff = MIN(backoff * 2, 60);
                continue;
            }
            if (warned) SGLog(@"remote link: connected again");
            warned = NO;
            backoff = 2;
            if (response.statusCode == 204 || !body.length) continue;
            NSDictionary *job = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
            NSString *ident = [job[@"id"] isKindOfClass:NSString.class] ? job[@"id"] : nil;
            NSString *path = [job[@"path"] isKindOfClass:NSString.class] ? job[@"path"] : @"";
            NSDictionary *params = [job[@"params"] isKindOfClass:NSDictionary.class] ? job[@"params"] : @{};
            if (!ident) continue;
            sg_lastJob = CFAbsoluteTimeGetCurrent();
            NSString *status = nil, *type = nil;
            NSData *answer = SGServe(path, params, &status, &type);
            NSMutableURLRequest *post = requestFor(@"/phone/result", @{@"id" : ident});
            post.HTTPMethod = @"POST";
            post.HTTPBody = answer ?: [NSData data];
            post.timeoutInterval = 60;
            [post setValue:type ?: @"application/octet-stream" forHTTPHeaderField:@"Content-Type"];
            [post setValue:status ?: @"200 OK" forHTTPHeaderField:@"X-SG-Status"];
            call(session, post, NULL, NULL);
        }
    }
}

// Staying awake in the background (the owner starts the app once and the computer tests on): iOS suspends an app
// about 30 s after it leaves the screen, which would cut the link. With nothing playing, a silent loop at volume 0 keeps
// the process running, through Spotify's own audio session (its category is untouched). Only in these test builds,
// only while the link has been used in the last two hours, and never in front: it stops when the app comes back.
// Spotify playing keeps the app awake by itself. The tree, themes and the driver's commands work in the background;
// iOS draws nothing then, so screenshots and taps want the app in front.
static const NSTimeInterval kAwakeFor = 2 * 60 * 60;
static AVAudioPlayer *sg_silence;
static NSTimer *sg_awakeCheck;

static NSData *silentWav(void) {
    const uint32_t rate = 8000, samples = rate;   // one second, mono, 16 bit
    const uint32_t bytes = samples * 2;
    NSMutableData *wav = [NSMutableData dataWithLength:44 + bytes];
    uint8_t *h = wav.mutableBytes;
    memcpy(h, "RIFF", 4); *(uint32_t *)(h + 4) = 36 + bytes; memcpy(h + 8, "WAVEfmt ", 8);
    *(uint32_t *)(h + 16) = 16; *(uint16_t *)(h + 20) = 1; *(uint16_t *)(h + 22) = 1;
    *(uint32_t *)(h + 24) = rate; *(uint32_t *)(h + 28) = rate * 2; *(uint16_t *)(h + 32) = 2; *(uint16_t *)(h + 34) = 16;
    memcpy(h + 36, "data", 4); *(uint32_t *)(h + 40) = bytes;
    return wav;
}

static void stopAwake(NSString *why) {
    [sg_awakeCheck invalidate];
    sg_awakeCheck = nil;
    if (!sg_silence) return;
    [sg_silence stop];
    sg_silence = nil;
    SGLog(@"remote link: background keep-alive off (%@)", why);
}

// Made at launch off main (making it on main stalled Home 204 ms, 0.86.2) and started as the app resigns active:
// iOS refuses to start audio for an app already in the background ("play failed", 0.86.2).
static AVAudioPlayer *sg_prepared;

static void prepareAwake(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithData:silentWav() error:nil];
        player.numberOfLoops = -1;
        player.volume = 0;
        [player prepareToPlay];
        dispatch_async(dispatch_get_main_queue(), ^{
            sg_prepared = player;
        });
    });
}

static void startAwake(void) {
    if (CFAbsoluteTimeGetCurrent() - sg_lastJob > kAwakeFor) return;
    if (!sg_silence) {
        NSError *error = nil;
        AVAudioSession *audio = AVAudioSession.sharedInstance;
        // Spotify's own session: logged, never changed; background audio needs a playback category
        SGLog(@"remote link: audio session %@, options %lu, other audio %d", audio.category, (unsigned long)audio.categoryOptions, audio.isOtherAudioPlaying);
        if (![audio.category isEqualToString:AVAudioSessionCategoryPlayback]) {
            SGLog(@"remote link: background keep-alive skipped (the session is not playback)");
            return;
        }
        [audio setActive:YES error:&error];
        sg_silence = sg_prepared ?: [[AVAudioPlayer alloc] initWithData:silentWav() error:&error];
        sg_prepared = nil;
        sg_silence.numberOfLoops = -1;
        sg_silence.volume = 0;
        if (![sg_silence play]) {
            SGLog(@"remote link: background keep-alive could not start (%@)", error.localizedDescription ?: @"play failed");
            sg_silence = nil;
            return;
        }
        SGLog(@"remote link: background keep-alive on (silent audio; off after 2 h without tests)");
    }
    [sg_awakeCheck invalidate];
    sg_awakeCheck = [NSTimer scheduledTimerWithTimeInterval:300 repeats:YES block:^(NSTimer *timer) {
        if (CFAbsoluteTimeGetCurrent() - sg_lastJob > kAwakeFor) stopAwake(@"no tests for 2 h");
    }];
}

void SGRemoteStart(void) {
    if (!relayBase().length || !SGIsDebugBuild()) return;
    NSThread *thread = [[NSThread alloc] initWithBlock:^{
        runLink();
    }];
    thread.name = @"spotifried.remote";
    thread.qualityOfService = NSQualityOfServiceUtility;
    [thread start];
    sg_lastJob = CFAbsoluteTimeGetCurrent();
    prepareAwake();
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        startAwake();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (sg_silence) {
            stopAwake(@"back in front");
            prepareAwake();
        }
    }];
    SGLog(@"remote link to %@", relayBase());
}
