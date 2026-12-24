// YouTube Music, for the songs the others have no timed lyrics for: a large catalog, timed by the line, with no account
// (tried from the Mac, 2026-12-20). Three asks of its own API: a search for songs, the song's "next" page for the id of
// its lyrics tab, and that tab as YouTube Music's Android app has it, the only client given the times (timedLyricsData,
// a line's start and end in milliseconds; the web client gets the text alone). A recording is only taken when its
// title is the track's, its artist is the track's and its length is about the track's.
#import "Core/SGCore.h"
#import "LyricsSources.h"

static NSString *const kAPI = @"https://music.youtube.com/youtubei/v1/";
static const NSInteger kLengthSlack = 6;
static NSString *const kSongsOnly = @"EgWKAQIIAWoKEAkQBRAKEAMQBA%3D%3D";   // the search's Songs filter

static void ask(NSString *path, NSDictionary *client, NSString *agent, NSDictionary *body, void (^done)(id root)) {
    NSMutableDictionary *full = [body mutableCopy];
    full[@"context"] = @{@"client": client};
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@%@?prettyPrint=false", kAPI, path]];
    SGLyricsPostJSON(url, @{@"User-Agent": agent, @"Accept": @"application/json"}, full, done);
}

static NSDictionary *web(void) { return @{@"clientName": @"WEB_REMIX", @"clientVersion": @"1.20241211.01.00", @"hl": @"en"}; }

// Every dictionary under `key`, anywhere in the reply.
static void every(id node, NSString *key, NSMutableArray *into) {
    if ([node isKindOfClass:NSDictionary.class]) {
        id found = node[key];
        if (found) [into addObject:found];
        for (id value in [node allValues]) every(value, key, into);
    } else if ([node isKindOfClass:NSArray.class]) {
        for (id value in node) every(value, key, into);
    }
}

static NSString *columnText(NSDictionary *row, NSUInteger column) {
    NSArray *columns = [row[@"flexColumns"] isKindOfClass:NSArray.class] ? row[@"flexColumns"] : nil;
    if (column >= columns.count) return nil;
    NSArray *runs = columns[column][@"musicResponsiveListItemFlexColumnRenderer"][@"text"][@"runs"];
    NSMutableString *text = [NSMutableString string];
    for (NSDictionary *run in [runs isKindOfClass:NSArray.class] ? runs : @[]) if ([run[@"text"] isKindOfClass:NSString.class]) [text appendString:run[@"text"]];
    return text;
}

// "Fancy (feat. T.I. & Swizz Beatz)" and "Fancy - Remastered" are both "fancy"
static NSString *bare(NSString *title) {
    for (NSString *cut in @[@" (", @" [", @" - "]) {
        NSRange at = [title rangeOfString:cut];
        if (at.location != NSNotFound && at.location > 0) title = [title substringToIndex:at.location];
    }
    return SGLyricsMatchKey(title);
}

static NSInteger lengthIn(NSString *text) {
    NSInteger seconds = -1;
    for (NSString *part in [text componentsSeparatedByString:@"•"]) {
        NSArray<NSString *> *pieces = [[part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] componentsSeparatedByString:@":"];
        if (pieces.count < 2 || pieces.count > 3) continue;
        NSInteger total = 0;
        BOOL digits = YES;
        for (NSString *piece in pieces) {
            digits = digits && piece.length && [piece rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound;
            total = total * 60 + piece.integerValue;
        }
        if (digits) seconds = total;
    }
    return seconds;
}

static NSString *songFor(id reply, SGLyricsQuery *query) {
    NSMutableArray *rows = [NSMutableArray array];
    every(reply, @"musicResponsiveListItemRenderer", rows);
    NSString *title = bare(query.title);
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class]) continue;
        NSString *video = row[@"playlistItemData"][@"videoId"], *name = columnText(row, 0), *line = columnText(row, 1);
        if (![video isKindOfClass:NSString.class] || ![bare(name) isEqualToString:title]) continue;
        if (!SGLyricsSameArtist([line componentsSeparatedByString:@"•"].firstObject, query.artist)) continue;
        NSInteger length = lengthIn(line);
        if (query.seconds > 0 && length > 0 && labs(length - query.seconds) > kLengthSlack) continue;
        return video;
    }
    return nil;
}

static NSString *stamp(long long ms) {
    return [NSString stringWithFormat:@"[%02lld:%02lld.%02lld]", ms / 60000, ms / 1000 % 60, ms / 10 % 100];
}

SGLyricsAsk SGYouTubeMusicAsk = ^(SGLyricsQuery *query, void (^done)(SGLyricsResult *result)) {
    NSString *lead = SGLyricsLeadArtist(query.artist);
    if (!bare(query.title).length || !SGLyricsMatchKey(lead).length) {
        done(nil);
        return;
    }
    ask(@"search", web(), SGLyricsBrowserAgent, @{@"query": [NSString stringWithFormat:@"%@ %@", query.title, lead], @"params": kSongsOnly}, ^(id found) {
        NSString *video = songFor(found, query);
        if (!video) {
            SGLog(@"youtube music: no recording of %@ by %@ near %lds", query.title, lead, (long)query.seconds);
            done(nil);
            return;
        }
        ask(@"next", web(), SGLyricsBrowserAgent, @{@"videoId": video}, ^(id next) {
            NSMutableArray *ids = [NSMutableArray array];
            every(next, @"browseId", ids);
            NSString *tab = nil;
            for (id each in ids) if ([each isKindOfClass:NSString.class] && [each hasPrefix:@"MPLY"]) { tab = each; break; }
            if (!tab) {
                SGLog(@"youtube music: %@ has no lyrics", video);
                done(nil);
                return;
            }
            NSDictionary *android = @{@"clientName": @"ANDROID_MUSIC", @"clientVersion": @"7.21.50", @"hl": @"en"};
            ask(@"browse", android, @"com.google.android.apps.youtube.music/7.21.50 (Linux; U; Android 14) gzip", @{@"browseId": tab}, ^(id lyrics) {
                NSMutableArray *timed = [NSMutableArray array];
                every(lyrics, @"timedLyricsData", timed);
                NSArray *lines = [timed.firstObject isKindOfClass:NSArray.class] ? timed.firstObject : nil;
                NSMutableString *lrc = [NSMutableString string];
                long long last = 0;
                for (NSDictionary *line in lines) {
                    if (![line isKindOfClass:NSDictionary.class]) continue;
                    NSString *text = [line[@"lyricLine"] isKindOfClass:NSString.class] ? line[@"lyricLine"] : @"";
                    long long start = [line[@"cueRange"][@"startTimeMilliseconds"] longLongValue], end = [line[@"cueRange"][@"endTimeMilliseconds"] longLongValue];
                    if ([text isEqualToString:@"♪"]) text = @"";   // a break: the page's own ♪ goes there
                    [lrc appendFormat:@"%@%@\n", stamp(start), text];
                    last = MAX(last, end);
                }
                if (lrc.length) [lrc appendFormat:@"%@\n", stamp(last)];   // where the singing ends
                SGLyricsResult *result = lines.count ? SGLyricsLRCResult(lrc) : nil;
                SGLog(@"youtube music: %@ gave %lu timed lines", video, (unsigned long)result.karaokeLines.count);
                done(result);
            });
        });
    });
};
