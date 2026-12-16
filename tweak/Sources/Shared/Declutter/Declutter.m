#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Shared/AdBlock/Protobuf.h"
#import "Shared/HomeArrange/HomeArrange.h"
#import "Declutter.h"

static NSString *keyOf(NSString *part) {
    return [@"spotifyglass.redesign.hide." stringByAppendingString:part];
}

BOOL SGDeclutter(NSString *part) {
    return SGRedesignedUI() && SGEnabled(keyOf(part));
}

#pragma mark - the feeds

BOOL SGDeclutterIsSearchFeed(NSString *path) {
    return [path containsString:@"/browsita/"];
}

static BOOL holds(NSData *data, NSArray<NSString *> *marks) {
    for (NSString *mark in marks) {
        if ([data rangeOfData:[mark dataUsingEncoding:NSUTF8StringEncoding] options:0 range:NSMakeRange(0, data.length)].location != NSNotFound) return YES;
    }
    return NO;
}

// The message without the tiles that hold a mark, or nil when none does. The tiles are the first field down that comes
// more than once: a section keeps them in a list of their own, under its title.
static NSData *without(NSData *message, NSArray<NSString *> *marks, NSUInteger depth) {
    NSMutableArray<SGPBField *> *fields = depth < 6 && holds(message, marks) ? SGPBParse(message) : nil;
    if (!fields) return nil;
    NSCountedSet<NSNumber *> *counts = [NSCountedSet set];
    for (SGPBField *field in fields) if (field.wire == 2) [counts addObject:@(field.number)];
    BOOL changed = NO;
    for (SGPBField *field in [fields copy]) {
        if (field.wire != 2 || !holds(field.payload, marks)) continue;
        if ([counts countForObject:@(field.number)] > 1) {
            [fields removeObject:field];
            changed = YES;
            continue;
        }
        NSData *inner = without(field.payload, marks, depth + 1);
        if (!inner) continue;
        field.payload = inner;
        changed = YES;
    }
    return changed ? SGPBSerialize(fields) : nil;
}

// What tells the clutter, read off the two feeds on 2026-12-10 (trace "feed"): the kind in a Home section's id, and for
// Search, whose sections name no kind, the page a tile or the section's "See all" opens.
NSData *SGDeclutterFeed(NSString *path, NSData *body) {
    BOOL home = SGIsHomeFeed(path);
    if (!home && !SGDeclutterIsSearchFeed(path)) return nil;
    NSMutableArray<NSString *> *gone = [NSMutableArray array], *tiles = [NSMutableArray array];
    if (home) {
        if (SGDeclutter(SGDeclutterHomePodcasts)) [gone addObject:@"|podcast"];
        // ponytail: the card's English title; it was not in the feed on the day the kinds were read.
        if (SGDeclutter(SGDeclutterHomeNewRelease)) [gone addObject:@"New release from"];
    } else {
        if (SGDeclutter(SGDeclutterSearchWrapped)) [gone addObject:@"facet=wrapped-chip"];
        if (SGDeclutter(SGDeclutterSearchOther)) {
            [gone addObjectsFromArray:@[@"spotify:genre:0JQ5DArNBzkmxXHCqFLx3j", @"spotify:genre:0JQ5DArNBzkmxXHCqFLx3q"]];   // Podcasts, Audiobooks
            [tiles addObjectsFromArray:@[@"spotify:page:0JQ5DArNBzkmxXHCqFLx2J", @"spotify:page:0JQ5DAqbMKFETqK4t8f1n3", @"spotify:concerts"]];
        }
        // The editorial pages (Best of the Year, Grand Theft Auto VI) and Happy Holidays.
        if (SGDeclutter(SGDeclutterSearchPromos)) [tiles addObjectsFromArray:@[@"spotify:webview:editorial-", @"spotify:page:0JQ5DAqbMKFDKyRxRDLIbk"]];
    }
    NSMutableArray<SGPBField *> *fields = SGPBParse(body);
    SGPBField *container = fields.firstObject;
    if (container.number != 1 || container.wire != 2) return nil;
    NSMutableArray<SGPBField *> *sections = SGPBParse(container.payload);
    NSUInteger dropped = 0, trimmed = 0;
    for (SGPBField *section in [sections copy]) {
        if (section.number != 1 || section.wire != 2) return nil;
        if (holds(section.payload, gone)) {
            [sections removeObject:section];
            dropped++;
            continue;
        }
        NSData *rest = without(section.payload, tiles, 0);
        if (!rest) continue;
        section.payload = rest;
        trimmed++;
    }
    SGTrace(@"feed", @"%@: %lu sections left, %lu dropped, %lu trimmed", path.lastPathComponent, (unsigned long)sections.count, (unsigned long)dropped, (unsigned long)trimmed);
    if (!dropped && !trimmed) return nil;
    container.payload = SGPBSerialize(sections);
    return SGPBSerialize(fields);
}

#pragma mark - the page

static SGModRow *row(NSString *part, NSString *title, NSString *subtitle) {
    return SGSwitchRow(title, subtitle, keyOf(part));
}

UIViewController *SGDeclutterPage(void) {
    return [[SGModPage alloc] initWithTitle:@"Hide clutter" intro:@"A part switched on here is hidden. Changes apply after you restart Spotify." sections:@[
        SGSection(@"Home", @[
            row(SGDeclutterHomePodcasts, @"Hide podcast shelves", @"“Your shows” and the like"),
            row(SGDeclutterHomeNewRelease, @"Hide new release card", @"The big “New release from…” card"),
        ]),
        SGSection(@"Search", @[
            row(SGDeclutterSearchOther, @"Hide podcasts, audiobooks and events", @"Their tiles and sections"),
            row(SGDeclutterSearchWrapped, @"Hide Wrapped", @"The yearly Wrapped section and tile"),
            row(SGDeclutterSearchPromos, @"Hide promotions", @"Holiday, game and best-of-the-year tiles"),
        ]),
        SGSection(@"Library and playlists", @[
            row(SGDeclutterLibraryDJ, @"Hide DJ", @"Its tile in Your Library"),
            row(SGDeclutterPlaylistVideo, @"Hide Video button", @"Over a playlist's songs"),
            row(SGDeclutterReactions, @"Hide song reactions", @"The emoji button in shared playlists"),
            row(SGDeclutterAddedBy, @"Hide added-by photos", @"On the covers in shared playlists"),
        ]),
        SGSection(@"Artists", @[
            row(SGDeclutterArtistPick, @"Hide Artist pick", nil),
            row(SGDeclutterArtistLists, @"Hide artist playlists", @"“Featuring…” and “Artist Playlists”"),
            row(SGDeclutterArtistAbout, @"Hide About", nil),
            row(SGDeclutterArtistRelated, @"Hide Fans Also Like", nil),
            row(SGDeclutterArtistAppears, @"Hide Appears On", nil),
        ]),
        SGSection(@"Player menu", @[
            row(SGDeclutterMenuJam, @"Hide Start a Jam", nil),
            row(SGDeclutterMenuConcerts, @"Hide Go to artists concerts", nil),
            row(SGDeclutterMenuCode, @"Hide Show Spotify Code", nil),
            row(SGDeclutterMenuSleep, @"Hide Spotify's sleep timer", @"Spotifried's own stays"),
            row(SGDeclutterMenuCredits, @"Hide song credits", nil),
            row(SGDeclutterMenuTaste, @"Hide taste profile", @"Include and exclude a song"),
        ]),
        SGSection(@"Side menu", @[
            row(SGDeclutterDrawerAccount, @"Hide Add account", nil),
            row(SGDeclutterDrawerUpdates, @"Hide Your Updates", nil),
            row(SGDeclutterDrawerActivity, @"Hide friend activity", nil),
            row(SGDeclutterDrawerMessages, @"Hide Messages", nil),
        ]),
    ] footer:nil];
}
