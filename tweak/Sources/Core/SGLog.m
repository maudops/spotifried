#import "SGLog.h"

static const NSUInteger kLogLimit = 256 * 1024;
static dispatch_queue_t sg_logQueue;
static const void *sg_logQueueKey = &sg_logQueueKey;

static dispatch_queue_t logQueue(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sg_logQueue = dispatch_queue_create("spotifyglass.diagnostics.log", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(sg_logQueue, sg_logQueueKey, (void *)sg_logQueueKey, NULL);
    });
    return sg_logQueue;
}

static NSURL *logNamed(NSString *name) {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                          inDomains:NSUserDomainMask].firstObject;
    return [[support URLByAppendingPathComponent:@"spoti.pw" isDirectory:YES] URLByAppendingPathComponent:name];
}

static NSURL *logFile(void) {
    return logNamed(@"diagnostics.log");
}

static NSURL *traceFile(void) {
    return logNamed(@"trace.log");
}

// Appends one line. The file stays open between lines and its size is tracked here, so a line costs one write. Past
// kLogLimit the oldest half goes in one rewrite: the old rotation rewrote all 256 KB on every line once the log was
// full, and a burst of trace lines made iOS report 17 GB written in 8 minutes (diskwrites_resource, 2026-11-28). Log
// queue only.
@interface SGLogFileState : NSObject
@property (nonatomic, strong) NSFileHandle *handle;
@property (nonatomic) unsigned long long size;
@end
@implementation SGLogFileState
@end

static NSMutableDictionary<NSString *, SGLogFileState *> *sg_files;

static SGLogFileState *stateFor(NSURL *url) {
    if (!sg_files) sg_files = [NSMutableDictionary dictionary];
    SGLogFileState *state = sg_files[url.path];
    if (!state) sg_files[url.path] = state = [SGLogFileState new];
    return state;
}

static void closeLog(SGLogFileState *state) {
    [state.handle closeAndReturnError:nil];
    state.handle = nil;
}

static BOOL openLog(NSURL *url, SGLogFileState *state) {
    if (state.handle) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *error = nil;
    if (![fm createDirectoryAtURL:url.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&error]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotifyglass] cannot create diagnostics directory: %{public}s",
                         error.localizedDescription.UTF8String ?: "unknown error");
        return NO;
    }
    if (![fm fileExistsAtPath:url.path] && ![fm createFileAtPath:url.path contents:nil attributes:nil]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotifyglass] cannot create diagnostics log");
        return NO;
    }
    state.handle = [NSFileHandle fileHandleForWritingAtPath:url.path];
    if (!state.handle) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotifyglass] cannot open diagnostics log");
        return NO;
    }
    unsigned long long end = 0;
    if (![state.handle seekToEndReturningOffset:&end error:&error]) {
        closeLog(state);
        return NO;
    }
    state.size = end;
    return YES;
}

static void rotateLog(NSURL *url, SGLogFileState *state) {
    closeLog(state);
    NSError *error = nil;
    NSMutableData *data = [[NSData dataWithContentsOfURL:url options:0 error:&error] mutableCopy];
    if (!data) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotifyglass] cannot rotate diagnostics log: %{public}s",
                         error.localizedDescription.UTF8String ?: "unknown error");
        [NSFileManager.defaultManager removeItemAtURL:url error:nil];
        return;
    }
    NSUInteger keep = kLogLimit / 2;
    if (data.length > keep) {
        NSUInteger discard = data.length - keep;
        const uint8_t *bytes = data.bytes;
        while (discard < data.length && bytes[discard - 1] != '\n') discard++;
        [data replaceBytesInRange:NSMakeRange(0, discard) withBytes:NULL length:0];
    }
    if (![data writeToURL:url options:NSDataWritingAtomic error:&error]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotifyglass] cannot save diagnostics log: %{public}s",
                         error.localizedDescription.UTF8String ?: "unknown error");
    }
}

static void appendLog(NSURL *url, NSString *message) {
    static NSDateFormatter *formatter;
    if (!formatter) {
        formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS";
    }
    NSString *line = [NSString stringWithFormat:@"%@ [spotifyglass] %@\n", [formatter stringFromDate:NSDate.date], message];
    NSData *addition = [line dataUsingEncoding:NSUTF8StringEncoding];
    SGLogFileState *state = stateFor(url);
    if (!openLog(url, state)) return;
    if (state.size + addition.length > kLogLimit) {
        rotateLog(url, state);
        if (!openLog(url, state)) return;
    }
    NSError *error = nil;
    if (![state.handle writeData:addition error:&error]) {
        os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotifyglass] cannot append diagnostics log: %{public}s",
                         error.localizedDescription.UTF8String ?: "unknown error");
        closeLog(state);   // reopened on the next line (the file may have been removed or replaced)
        return;
    }
    state.size += addition.length;
}

// The last kRecentLimit lines, numbered, so the phone driver can answer "what was logged since". Log queue only.
static const NSUInteger kRecentLimit = 2000;
static NSMutableArray<NSDictionary *> *sg_recent;
static uint64_t sg_seq;

static void remember(NSString *text, NSDate *date) {
    if (!sg_recent) sg_recent = [NSMutableArray array];
    [sg_recent addObject:@{@"seq" : @(++sg_seq), @"time" : @(date.timeIntervalSince1970), @"text" : text}];
    if (sg_recent.count > kRecentLimit) [sg_recent removeObjectsInRange:NSMakeRange(0, sg_recent.count - kRecentLimit)];
}

static void onLogQueue(dispatch_block_t block) {
    dispatch_queue_t queue = logQueue();
    if (dispatch_get_specific(sg_logQueueKey)) block();
    else dispatch_sync(queue, block);
}

uint64_t SGLogLastSeq(void) {
    __block uint64_t seq = 0;
    onLogQueue(^{ seq = sg_seq; });
    return seq;
}

NSArray<NSDictionary *> *SGLogRecent(uint64_t since) {
    __block NSArray<NSDictionary *> *lines = @[];
    onLogQueue(^{
        NSUInteger first = sg_recent.count;
        while (first > 0 && [sg_recent[first - 1][@"seq"] unsignedLongLongValue] > since) first--;
        if (first < sg_recent.count) lines = [sg_recent subarrayWithRange:NSMakeRange(first, sg_recent.count - first)];
    });
    return lines;
}

void SGLogMessage(NSString *message) {
    NSString *text = message ?: @"(empty log message)";
    NSDate *date = NSDate.date;
    os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT, "[spotifyglass] %{public}s", text.UTF8String);
    dispatch_async(logQueue(), ^{
        remember(text, date);
        appendLog(logFile(), text);
    });
}

static NSString *readLog(NSURL *url) {
    __block NSString *contents;
    dispatch_block_t read = ^{
        NSError *error = nil;
        contents = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:&error];
        if (!contents && error && error.code != NSFileReadNoSuchFileError) {
            os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_ERROR, "[spotifyglass] cannot read diagnostics log: %{public}s",
                             error.localizedDescription.UTF8String ?: "unknown error");
            contents = [NSString stringWithFormat:@"Could not read the diagnostics log: %@", error.localizedDescription];
        }
        if (!contents) contents = @"No diagnostics have been recorded yet.";
    };
    dispatch_queue_t queue = logQueue();
    if (dispatch_get_specific(sg_logQueueKey)) read();
    else dispatch_sync(queue, read);
    return contents;
}

NSString *SGLogContents(void) {
    return readLog(logFile());
}

#ifndef SG_TRACE
#define SG_TRACE ""
#endif

static NSSet<NSString *> *traceChannels(void) {
    static NSSet<NSString *> *channels;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableSet<NSString *> *set = [NSMutableSet set];
        for (NSString *name in [@SG_TRACE componentsSeparatedByString:@","]) {
            if (name.length) [set addObject:name];
        }
        channels = set;
    });
    return channels;
}

BOOL SGTraceOn(NSString *channel) {
    return channel && [traceChannels() containsObject:channel];
}

void SGTraceMessage(NSString *channel, NSString *message) {
    NSString *text = [NSString stringWithFormat:@"trace %@: %@", channel, message ?: @"(empty)"];
    NSDate *date = NSDate.date;
    os_log_with_type(OS_LOG_DEFAULT, OS_LOG_TYPE_DEFAULT, "[spotifyglass] %{public}s", text.UTF8String);
    dispatch_async(logQueue(), ^{
        remember(text, date);
        appendLog(traceFile(), text);
    });
}

NSString *SGTraceContents(void) {
    if (!traceChannels().count) return nil;
    return readLog(traceFile());
}

// Each launch of a tracing build marks the trace, so one launch's lines read apart from the last's.
__attribute__((constructor)) static void traceLaunch(void) {
    NSSet<NSString *> *channels = traceChannels();
    if (!channels.count) return;
    NSString *text = [NSString stringWithFormat:@"== launch, %s, tracing %@", SG_VERSION,
                      [channels.allObjects componentsJoinedByString:@", "]];
    dispatch_async(logQueue(), ^{ appendLog(traceFile(), text); });
}

// The unified log cuts a message at about 1 KB, so long dumps go out as numbered parts.
void SGLogLong(NSString *tag, NSString *text) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSMutableString *current = [NSMutableString string];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        if (current.length && [current lengthOfBytesUsingEncoding:NSUTF8StringEncoding] + [line lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 900) {
            [parts addObject:[current copy]];
            [current setString:@""];
        }
        [current appendFormat:@"%@\n", line];
    }
    if (current.length) [parts addObject:current];
    [parts enumerateObjectsUsingBlock:^(NSString *part, NSUInteger i, BOOL *stop) {
        SGLog(@"%@ %lu/%lu\n%@", tag, (unsigned long)i + 1, (unsigned long)parts.count, part);
    }];
}

void SGRequireClasses(NSArray<NSString *> *names) {
    for (NSString *name in names) {
        if (!NSClassFromString(name)) SGLog(@"class %@ not found, its hooks are inactive", name);
    }
}
