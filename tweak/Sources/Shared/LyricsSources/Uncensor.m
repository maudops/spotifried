// Uncensored lyrics. A source that writes "f***" or "n****" has its starred words filled in from an uncensored
// copy of the same song's text. LRCLIB's uploads mostly carry the words as sung, so every recording of the track
// it holds within a few seconds of its length is read, timed or not; where its copies blank the word too
// (Gyalchester's "word to my -", 2026-11-26), Genius's lyrics page is read next. A line is filled only where it
// lines up with one of theirs word for word: the same number of words, every plain word the same, and every
// starred word spelled the same around its stars ("f***" takes "fuck", never "fact"). Nothing is guessed: a line
// that does not line up keeps its stars, and the timing is always the source's own.
#import "Core/SGCore.h"
#import "LyricsSources.h"
#import "Shared/LyricsMeanings/Meanings.h"

static NSString *const kSearch = @"https://lrclib.net/api/search";
static const NSInteger kLengthSlack = 4;

#pragma mark - words

// A word without what sits around it: "(f***," is "f***". Stars, letters, digits and inner apostrophes stay.
static NSRange coreRange(NSString *token) {
    static NSCharacterSet *kept;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSMutableCharacterSet alphanumericCharacterSet];
        [set addCharactersInString:@"*"];
        kept = set;
    });
    NSUInteger start = 0, end = token.length;
    while (start < end && ![kept characterIsMember:[token characterAtIndex:start]]) start++;
    while (end > start && ![kept characterIsMember:[token characterAtIndex:end - 1]]) end--;
    return NSMakeRange(start, end - start);
}

static NSString *coreOf(NSString *token) {
    return [token substringWithRange:coreRange(token)];
}

// "f***", "n****", "s**t", "****": a star with a letter beside it, or three stars or more.
static BOOL starred(NSString *core) {
    NSUInteger stars = 0;
    BOOL letter = NO;
    for (NSUInteger i = 0; i < core.length; i++) {
        unichar c = [core characterAtIndex:i];
        if (c == '*') stars++;
        else if ([NSCharacterSet.letterCharacterSet characterIsMember:c]) letter = YES;
    }
    return stars && (letter || stars >= 3);
}

// Whether `plain` can be the word under `censored`: every letter shown the same, every run of stars one letter or
// more. The stars do not count the letters: Apple's lyrics (BiniLyrics) star a five letter word as "****" (owner's
// report, 2026-11-26), so a word of stars alone stands for any word, the line around it deciding which.
static BOOL fills(NSString *censored, NSString *plain) {
    if (!plain.length) return NO;
    NSMutableString *pattern = [NSMutableString stringWithString:@"^"];
    BOOL inStars = NO;
    for (NSUInteger i = 0; i < censored.length; i++) {
        unichar c = [censored characterAtIndex:i];
        if (c == '*') {
            if (!inStars) [pattern appendString:@"\\p{L}+"];
            inStars = YES;
            continue;
        }
        inStars = NO;
        [pattern appendString:[NSRegularExpression escapedPatternForString:[NSString stringWithCharacters:&c length:1]]];
    }
    [pattern appendString:@"$"];
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    return [regex numberOfMatchesInString:plain options:0 range:NSMakeRange(0, plain.length)] == 1;
}

// A plain word as two copies of a line are compared: letters and digits alone, and "whippin'" the same as "whipping".
static NSString *plainKey(NSString *core) {
    NSString *bare = SGLyricsBareText(core);
    return [bare hasSuffix:@"ing"] ? [bare substringToIndex:bare.length - 1] : bare;
}

static NSArray<NSString *> *tokensOf(NSString *line) {
    NSMutableArray<NSString *> *tokens = [NSMutableArray array];
    for (NSString *part in [line componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet]) {
        if (part.length) [tokens addObject:part];
    }
    return tokens;
}

static const NSUInteger kLeastPlainForRun = 3;

// The words of a line found as an unbroken run anywhere in the candidates' text, across their line breaks:
// Genius splits "Bury me now and I only get bigger, that's word to my ****" in two (0.71.0 trace, Gyalchester).
// Only for a line with three plain words or more, so a short line cannot land on any run of words at all.
static NSArray *runFor(NSArray<NSString *> *tokens, NSArray<NSArray<NSString *> *> *candidates) {
    NSUInteger plain = 0;
    for (NSString *token in tokens) plain += !starred(coreOf(token)) && plainKey(coreOf(token)).length;
    if (plain < kLeastPlainForRun) return nil;
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSArray<NSString *> *line in candidates) [words addObjectsFromArray:line];
    if (words.count < tokens.count) return nil;
    for (NSUInteger start = 0; start + tokens.count <= words.count; start++) {
        NSMutableArray *found = [NSMutableArray arrayWithCapacity:tokens.count];
        BOOL fits = YES;
        for (NSUInteger i = 0; i < tokens.count && fits; i++) {
            NSString *ours = coreOf(tokens[i]), *theirs = coreOf(words[start + i]);
            if (starred(ours)) {
                fits = fills(ours, theirs);
                [found addObject:theirs];
            } else {
                fits = [plainKey(ours) isEqualToString:plainKey(theirs)];
                [found addObject:NSNull.null];
            }
        }
        if (fits) return found;
    }
    return nil;
}

// For a line's words, the uncensored word for each starred one (NSNull where a word is not starred), from the
// first candidate line that lines up; nil when none does.
static NSArray *fillsFor(NSArray<NSString *> *tokens, NSArray<NSArray<NSString *> *> *candidates) {
    for (NSArray<NSString *> *candidate in candidates) {
        if (candidate.count != tokens.count) continue;
        NSMutableArray *found = [NSMutableArray arrayWithCapacity:tokens.count];
        BOOL fits = YES;
        for (NSUInteger i = 0; i < tokens.count && fits; i++) {
            NSString *ours = coreOf(tokens[i]), *theirs = coreOf(candidate[i]);
            if (starred(ours)) {
                fits = fills(ours, theirs);
                [found addObject:theirs];
            } else {
                fits = [plainKey(ours) isEqualToString:plainKey(theirs)];
                [found addObject:NSNull.null];
            }
        }
        if (fits) return found;
    }
    return runFor(tokens, candidates);
}

static NSString *withCore(NSString *token, NSString *core) {
    return [token stringByReplacingCharactersInRange:coreRange(token) withString:core];
}

#pragma mark - lines

static BOOL lineStarred(NSArray<NSString *> *tokens) {
    for (NSString *token in tokens) {
        if (starred(coreOf(token))) return YES;
    }
    return NO;
}

// A timed line's words as the words of its text: syllables joined to the one before make one word.
static NSArray<NSArray<SGKaraokeWord *> *> *wordGroups(SGKaraokeLine *line) {
    NSMutableArray<NSMutableArray<SGKaraokeWord *> *> *groups = [NSMutableArray array];
    for (SGKaraokeWord *word in line.words) {
        NSString *text = [word.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!text.length) continue;
        if (!groups.count || !word.joined) [groups addObject:[NSMutableArray array]];
        [groups.lastObject addObject:word];
    }
    return groups;
}

// The starred words of a line (and its backing line) that the candidates fill, as [word, its new text] pairs.
// Reads only: the lines may be on screen already, so the words are written on the main queue (commit).
static NSUInteger fillLine(SGKaraokeLine *line, NSArray<NSArray<NSString *> *> *candidates, NSMutableArray<NSArray *> *edits) {
    if (!line) return 0;
    NSUInteger filled = fillLine(line.backing, candidates, edits);
    NSArray<NSArray<SGKaraokeWord *> *> *groups = wordGroups(line);
    NSMutableArray<NSString *> *tokens = [NSMutableArray arrayWithCapacity:groups.count];
    for (NSArray<SGKaraokeWord *> *group in groups) {
        NSMutableString *text = [NSMutableString string];
        for (SGKaraokeWord *word in group) [text appendString:[word.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]];
        [tokens addObject:text];
    }
    if (!lineStarred(tokens)) return filled;
    NSArray *found = fillsFor(tokens, candidates);
    for (NSUInteger i = 0; i < found.count; i++) {
        // A starred word sung as one piece takes its word; one split into syllables keeps its stars.
        if (found[i] == NSNull.null || groups[i].count != 1) continue;
        SGKaraokeWord *word = groups[i].firstObject;
        [edits addObject:@[word, withCore(word.text, found[i])]];
        filled++;
    }
    return filled;
}

static NSArray<NSString *> *fillTexts(NSArray<NSString *> *texts, NSArray<NSArray<NSString *> *> *candidates) {
    NSMutableArray<NSString *> *out = [NSMutableArray arrayWithCapacity:texts.count];
    for (NSString *text in texts) {
        NSArray<NSString *> *tokens = tokensOf(text);
        NSArray *found = lineStarred(tokens) ? fillsFor(tokens, candidates) : nil;
        if (!found) {
            [out addObject:text];
            continue;
        }
        NSMutableArray<NSString *> *filled = [NSMutableArray arrayWithCapacity:tokens.count];
        for (NSUInteger i = 0; i < tokens.count; i++) {
            [filled addObject:found[i] == NSNull.null ? tokens[i] : withCore(tokens[i], found[i])];
        }
        [out addObject:[filled componentsJoinedByString:@" "]];
    }
    return out;
}

BOOL SGLyricsCensored(SGLyricsResult *result) {
    for (SGKaraokeLine *line in result.karaokeLines) {
        if (lineStarred(tokensOf(SGKaraokeLineText(line)))) return YES;
        if (line.backing && lineStarred(tokensOf(SGKaraokeLineText(line.backing)))) return YES;
    }
    for (NSString *text in result.texts) {
        if (lineStarred(tokensOf(text))) return YES;
    }
    return NO;
}

#pragma mark - the uncensored text

// A text's lines as candidates, trimmed, starred ones and [Chorus] headings left out, each once.
static void addLines(NSMutableOrderedSet<NSString *> *lines, NSString *text) {
    for (NSString *row in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [row stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (!line.length || [line containsString:@"*"] || ([line hasPrefix:@"["] && [line hasSuffix:@"]"])) continue;
        [lines addObject:line];
    }
}

static NSArray<NSArray<NSString *> *> *tokenized(NSOrderedSet<NSString *> *lines) {
    NSMutableArray<NSArray<NSString *> *> *out = [NSMutableArray arrayWithCapacity:lines.count];
    for (NSString *line in lines) [out addObject:tokensOf(line)];
    return out;
}

// Every line of every recording close enough to the track's length, without its timestamps, starred ones left
// out, each once.
static NSArray<NSArray<NSString *> *> *candidateLines(id found, NSInteger seconds) {
    static NSRegularExpression *stamps;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        stamps = [NSRegularExpression regularExpressionWithPattern:@"^\\s*(\\[[^\\]]*\\]\\s*)+" options:0 error:nil];
    });
    NSMutableOrderedSet<NSString *> *lines = [NSMutableOrderedSet orderedSet];
    for (NSDictionary *record in [found isKindOfClass:NSArray.class] ? found : @[]) {
        if (![record isKindOfClass:NSDictionary.class]) continue;
        NSInteger length = SGLyricsNumber(record[@"duration"]);
        if (seconds > 0 && length > 0 && labs(length - seconds) > kLengthSlack) continue;
        for (NSString *field in @[@"plainLyrics", @"syncedLyrics"]) {
            NSString *text = record[field];
            if (![text isKindOfClass:NSString.class]) continue;
            for (NSString *row in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
                addLines(lines, [stamps stringByReplacingMatchesInString:row options:0 range:NSMakeRange(0, row.length) withTemplate:@""]);
            }
        }
    }
    return tokenized(lines);
}

// Runs once a launch and logs what fails: the matching is the whole feature, and a mistake in it shows a wrong word.
static void selfCheck(void) {
    NSArray<NSArray<NSString *> *> *candidates = @[tokensOf(@"I don't give a fuck, fact"), tokensOf(@"Shit, nigga, we up"),
                                                   tokensOf(@"You wouldn't want a young nigga if I wasn't whipping this foreign"),
                                                   tokensOf(@"Bury me now and I only get bigger"), tokensOf(@"That's word to my nigga (Woo)")];
    struct { NSString *line, *expected; } cases[] = {
        {@"I don't give a f***, fact", @"I don't give a fuck, fact"},
        {@"S**t, n****, we up", @"Shit, nigga, we up"},
        {@"S*t, ****, we up", @"Shit, nigga, we up"},                // stars do not count the letters
        {@"You wouldn't want a young **** if I wasn't whippin' this foreign",
         @"You wouldn't want a young nigga if I wasn't whippin' this foreign"},
        {@"I don't give a f***", @"I don't give a fuck"},          // a run inside a longer line
        {@"Bury me now and I only get bigger, that's word to my ****",
         @"Bury me now and I only get bigger, that's word to my nigga"}, // across the source's line break
        {@"Give a f***", @"Give a f***"},                          // two plain words: too short for a run
        {@"I do not give a f***, fact", @"I do not give a f***, fact"},
        {@"I don't give a s***, fact", @"I don't give a s***, fact"}, // "s***" is not "fuck"
    };
    int failed = 0;
    for (size_t i = 0; i < sizeof cases / sizeof cases[0]; i++) {
        NSString *got = fillTexts(@[cases[i].line], candidates).firstObject;
        if (![got isEqualToString:cases[i].expected]) {
            failed++;
            SGLog(@"uncensored lyrics: check failed, \"%@\" gave \"%@\"", cases[i].line, got);
        }
    }
    if (failed) SGLog(@"uncensored lyrics: %d checks failed", failed);
}

// What these candidates fill, worked out off the main queue: the words' new texts and the untimed text's new lines.
// Untimed text counts a line, not its words.
@interface SGUncensorPlan : NSObject
@property (nonatomic) NSMutableArray<NSArray *> *edits;
@property (nonatomic) NSArray<NSString *> *texts;
@property (nonatomic) NSUInteger filled;
@end
@implementation SGUncensorPlan
@end

static SGUncensorPlan *plan(SGLyricsResult *result, NSArray<NSArray<NSString *> *> *candidates) {
    SGUncensorPlan *plan = [SGUncensorPlan new];
    plan.edits = [NSMutableArray array];
    for (SGKaraokeLine *line in result.karaokeLines) plan.filled += fillLine(line, candidates, plan.edits);
    NSArray<NSString *> *before = result.texts;
    if (before.count) {
        NSArray<NSString *> *after = fillTexts(before, candidates);
        for (NSUInteger i = 0; i < before.count; i++) plan.filled += ![after[i] isEqualToString:before[i]];
        if (![after isEqualToArray:before]) plan.texts = after;
    }
    return plan;
}

// On the main queue, where the lyrics are read.
static void commit(SGLyricsResult *result, SGUncensorPlan *plan) {
    for (NSArray *edit in plan.edits) ((SGKaraokeWord *)edit[0]).text = edit[1];
    if (plan.texts) result.texts = plan.texts;
}

#pragma mark - Genius

// The words of a Genius lyrics page: what its data-lyrics-container blocks hold, a line per <br>, tags and
// entities gone. Not yet seen on a page the phone fetched (the PC is answered 403): the "uncensor" trace channel
// logs what came back.
static NSString *geniusText(NSString *html) {
    NSArray<NSString *> *parts = [html componentsSeparatedByString:@"data-lyrics-container=\"true\""];
    if (parts.count < 2) return nil;
    NSMutableString *text = [NSMutableString string];
    for (NSUInteger i = 1; i < parts.count; i++) {
        NSString *part = parts[i];
        NSRange footer = [part rangeOfString:@"LyricsFooter"];
        if (footer.location != NSNotFound) part = [part substringToIndex:footer.location];
        NSRange open = [part rangeOfString:@">"];
        if (open.location != NSNotFound) part = [part substringFromIndex:NSMaxRange(open)];
        [text appendString:part];
        [text appendString:@"\n"];
    }
    static NSRegularExpression *breaks, *tags, *numeric;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        breaks = [NSRegularExpression regularExpressionWithPattern:@"<br\\s*/?>|</div>" options:NSRegularExpressionCaseInsensitive error:nil];
        tags = [NSRegularExpression regularExpressionWithPattern:@"<[^>]*>" options:0 error:nil];
        numeric = [NSRegularExpression regularExpressionWithPattern:@"&#(x?)([0-9a-fA-F]+);" options:0 error:nil];
    });
    [breaks replaceMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@"\n"];
    [tags replaceMatchesInString:text options:0 range:NSMakeRange(0, text.length) withTemplate:@""];
    for (NSTextCheckingResult *match in [numeric matchesInString:text options:0 range:NSMakeRange(0, text.length)].reverseObjectEnumerator) {
        NSString *digits = [text substringWithRange:[match rangeAtIndex:2]];
        unsigned value = 0;
        if ([match rangeAtIndex:1].length) [[NSScanner scannerWithString:digits] scanHexInt:&value];
        else value = (unsigned)digits.integerValue;
        unichar c = value && value < 0x10000 ? (unichar)value : '?';
        [text replaceCharactersInRange:match.range withString:[NSString stringWithCharacters:&c length:1]];
    }
    for (NSArray<NSString *> *pair in @[@[@"&quot;", @"\""], @[@"&lt;", @"<"], @[@"&gt;", @">"], @[@"&nbsp;", @" "], @[@"&amp;", @"&"]]) {
        [text replaceOccurrencesOfString:pair[0] withString:pair[1] options:0 range:NSMakeRange(0, text.length)];
    }
    return text;
}

// The lines of the track's Genius lyrics page, on the main queue; none when there is no page or no lyrics in it.
static void geniusLines(SGLyricsQuery *query, void (^done)(NSArray<NSArray<NSString *> *> *candidates)) {
    SGGeniusSongFor(query.title, query.artist, ^(NSDictionary *song, BOOL answered) {
        NSString *page = [song[@"url"] isKindOfClass:NSString.class] ? song[@"url"] : nil;
        NSURL *url = page ? [NSURL URLWithString:page] : nil;
        if (!url) {
            SGTrace(@"uncensor", @"genius: no song for %@ by %@, search %@", query.title, query.artist, answered ? @"answered" : @"failed");
            done(@[]);
            return;
        }
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                           timeoutInterval:10];
        [SGGeniusHeaders() enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) {
            [request setValue:value forHTTPHeaderField:name];
        }];
        [request setValue:@"text/html" forHTTPHeaderField:@"Accept"];
        [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *reply, NSError *error) {
            NSInteger status = [reply isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)reply).statusCode : 0;
            NSString *html = status < 400 && data.length ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            NSString *text = html ? geniusText(html) : nil;
            NSMutableOrderedSet<NSString *> *lines = [NSMutableOrderedSet orderedSet];
            if (text) addLines(lines, text);
            SGTrace(@"uncensor", @"genius: %@ answered %ld, %lu bytes, %@, %lu lines, error %@", page, (long)status,
                    (unsigned long)data.length, text ? @"lyrics blocks found" : @"no lyrics blocks", (unsigned long)lines.count, error);
            NSUInteger shown = 0;
            for (NSString *line in lines) {
                if (shown++ < 12) SGTrace(@"uncensor", @"genius line: %@", line);
            }
            NSArray<NSArray<NSString *> *> *candidates = tokenized(lines);
            dispatch_async(dispatch_get_main_queue(), ^{ done(candidates); });
        }] resume];
    });
}

static dispatch_queue_t uncensorQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = dispatch_queue_create("spotifried.uncensor", DISPATCH_QUEUE_SERIAL); });
    return queue;
}

void SGLyricsUncensor(SGLyricsQuery *query, SGLyricsResult *result, void (^done)(void)) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ selfCheck(); });
    if (!query.title.length || !query.artist.length) {
        done();
        return;
    }
    NSDictionary *search = @{@"track_name": query.title, @"artist_name": query.artist};
    SGLyricsGetJSON(SGLyricsURL(kSearch, search), @{@"User-Agent": @"Spotifried " @SG_VERSION}, ^(id found) {
        // The matching is string work, and it held the main thread at every song's lyrics (58 of 72 ms of this
        // block in a Mac launch, 0.102.56). It is worked out on its own queue; the words are written back on the
        // main queue, where the lines may already be on screen.
        dispatch_async(uncensorQueue(), ^{
            NSArray<NSArray<NSString *> *> *candidates = candidateLines(found, query.seconds);
            SGUncensorPlan *first = plan(result, candidates);
            dispatch_async(dispatch_get_main_queue(), ^{
                commit(result, first);
                void (^report)(NSUInteger, NSUInteger) = ^(NSUInteger fromGenius, NSUInteger geniusCount) {
                    SGLog(@"uncensored lyrics: %@ by %@, %lu starred words filled from %lu LRCLIB lines, %lu from %lu Genius lines%@",
                          query.title, query.artist, (unsigned long)first.filled, (unsigned long)candidates.count, (unsigned long)fromGenius,
                          (unsigned long)geniusCount, SGLyricsCensored(result) ? @", some left as they were" : @"");
                    done();
                };
                if (!SGLyricsCensored(result)) {
                    report(0, 0);
                    return;
                }
                geniusLines(query, ^(NSArray<NSArray<NSString *> *> *genius) {
                    dispatch_async(uncensorQueue(), ^{
                        SGUncensorPlan *second = plan(result, genius);
                        dispatch_async(dispatch_get_main_queue(), ^{
                            commit(result, second);
                            report(second.filled, genius.count);
                        });
                    });
                });
            });
        });
    });
}
