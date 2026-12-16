#import <Foundation/Foundation.h>
#import <os/log.h>

void SGLogMessage(NSString *message);
#define SGLog(fmt, ...) SGLogMessage([NSString stringWithFormat:(fmt), ##__VA_ARGS__])

// Long dumps, split into numbered parts under the unified log's size cap.
void SGLogLong(NSString *tag, NSString *text);
NSString *SGLogContents(void);
// The log's last lines in memory, numbered from 1 since launch, for the phone driver (Diagnostics/Driver.m).
// SGLogRecent answers the lines after `since`, oldest first: @{seq, time (Unix seconds), text}.
uint64_t SGLogLastSeq(void);
NSArray<NSDictionary *> *SGLogRecent(uint64_t since);

// Trace channels: every line about the feature under repair, uncapped, in a file of its own that the log's noise
// cannot rotate away, and only in a build whose trace.txt (repo root) names the channel. Device Logs shows it first.
BOOL SGTraceOn(NSString *channel);
void SGTraceMessage(NSString *channel, NSString *message);
#define SGTrace(channel, fmt, ...) do { if (SGTraceOn(channel)) SGTraceMessage(channel, [NSString stringWithFormat:(fmt), ##__VA_ARGS__]); } while (0)
// Nil when this build traces nothing.
NSString *SGTraceContents(void);
// Logs every class of the list that this Spotify does not have; a feature calls it from its %ctor.
void SGRequireClasses(NSArray<NSString *> *names);
