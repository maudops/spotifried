// The reading of a line's kanji in hiragana, as small type over them (Lyrics.h). The whole line is read at once, by Apple's
// tokenizer, so a word split into syllables by a source is still read as the word it is; each piece then gets its share.
#import "Lyrics.h"

static BOOL isKanji(unichar c) { return (c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF) || c == 0x3005; }
static unichar hiragana(unichar c) { return c >= 0x30A1 && c <= 0x30F6 ? c - 0x60 : c; }

NSRange SGLyricsKanjiIn(NSString *text) {
    NSUInteger from = 0, to = text.length;
    while (from < to && !isKanji([text characterAtIndex:from])) from++;
    while (to > from && !isKanji([text characterAtIndex:to - 1])) to--;
    return NSMakeRange(from, to - from);
}

// Where the tokenizer gives the formal reading and a song sings the everyday one.
static NSString *sung(NSString *text, NSUInteger from, NSUInteger to, NSString *reading) {
    static NSDictionary<NSString *, NSString *> *everyday, *family;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        everyday = @{@"私": @"わたし", @"明日": @"あした"};
        family = @{@"母": @"かあ", @"父": @"とう", @"兄": @"にい", @"姉": @"ねえ"};   // before さん, ちゃん and さま
    });
    NSString *kanji = [text substringWithRange:NSMakeRange(from, to - from)];
    unichar next = to < text.length ? [text characterAtIndex:to] : 0;
    if (family[kanji] && (next == 0x3055 || next == 0x3061)) return family[kanji];
    return everyday[kanji] ?: reading;
}

NSArray<NSString *> *SGLyricsFurigana(NSArray<SGKaraokeWord *> *words) {
    NSMutableString *text = [NSMutableString string];
    NSMutableArray<NSNumber *> *starts = [NSMutableArray array];
    BOOL any = NO;
    for (SGKaraokeWord *word in words) {
        if (text.length && !word.joined) [text appendString:@" "];
        [starts addObject:@(text.length)];
        [text appendString:word.text ?: @""];
    }
    for (NSUInteger i = 0; i < text.length && !any; i++) any = isKanji([text characterAtIndex:i]);
    if (!any) return nil;
    NSMutableArray<NSString *> *over = [NSMutableArray arrayWithCapacity:words.count];
    for (NSUInteger i = 0; i < words.count; i++) [over addObject:@""];
    BOOL found = NO;
    CFLocaleRef japanese = CFLocaleCreate(NULL, CFSTR("ja"));
    CFStringTokenizerRef tokens = CFStringTokenizerCreate(NULL, (__bridge CFStringRef)text, CFRangeMake(0, text.length), kCFStringTokenizerUnitWord, japanese);
    while (CFStringTokenizerAdvanceToNextToken(tokens) != kCFStringTokenizerTokenNone) {
        CFRange token = CFStringTokenizerGetCurrentTokenRange(tokens);
        NSUInteger from = token.location, to = from + token.length;
        NSString *latin = CFBridgingRelease(CFStringTokenizerCopyCurrentTokenAttribute(tokens, kCFStringTokenizerAttributeLatinTranscription));
        NSString *reading = [latin stringByApplyingTransform:NSStringTransformLatinToHiragana reverse:NO];
        if (!reading.length) continue;
        // the kana round the kanji are read already: 食べる is た over 食, not たべる
        while (to > from && !isKanji([text characterAtIndex:to - 1]) && reading.length && hiragana([text characterAtIndex:to - 1]) == [reading characterAtIndex:reading.length - 1]) {
            to--;
            reading = [reading substringToIndex:reading.length - 1];
        }
        while (to > from && !isKanji([text characterAtIndex:from]) && reading.length && hiragana([text characterAtIndex:from]) == [reading characterAtIndex:0]) {
            from++;
            reading = [reading substringFromIndex:1];
        }
        NSUInteger kanji = 0;
        for (NSUInteger i = from; i < to; i++) kanji += isKanji([text characterAtIndex:i]);
        if (!kanji || !reading.length) continue;
        reading = sung(text, from, to, reading);
        NSUInteger given = 0, seen = 0;   // the reading shared out among the pieces, by how much of the kanji each has
        for (NSUInteger w = 0; w < words.count; w++) {
            NSUInteger start = starts[w].unsignedIntegerValue, end = start + words[w].text.length, mine = 0;
            for (NSUInteger i = MAX(from, start); i < MIN(to, end); i++) mine += isKanji([text characterAtIndex:i]);
            if (!mine) continue;
            seen += mine;
            NSUInteger until = (NSUInteger)lround((double)reading.length * seen / kanji);
            over[w] = [over[w] stringByAppendingString:[reading substringWithRange:NSMakeRange(given, until - given)]];
            given = until;
            found = YES;
        }
    }
    CFRelease(tokens);
    CFRelease(japanese);
    return found ? over : nil;
}
