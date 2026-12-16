#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Headers/SPTPlayer.h"
#import "Shared/Player/PlayerState.h"
#import "Shared/Lyrics/Lyrics.h"
#import "Trash.h"

NSNotificationName const SGTrashDidChangeNotification = @"SGTrashDidChangeNotification";

NSArray<NSDictionary *> *SGTrashItems(void) {
    NSArray *items = [NSUserDefaults.standardUserDefaults arrayForKey:SGKeyTrash];
    return [items isKindOfClass:NSArray.class] ? items : @[];
}

BOOL SGTrashContains(NSString *uri) {
    if (!uri.length) return NO;
    for (NSDictionary *item in SGTrashItems()) if ([item[@"uri"] isEqual:uri]) return YES;
    return NO;
}

static void store(NSArray *items) {
    [NSUserDefaults.standardUserDefaults setObject:items forKey:SGKeyTrash];
    [NSNotificationCenter.defaultCenter postNotificationName:SGTrashDidChangeNotification object:nil];
}

void SGTrashAdd(NSString *uri, SGTrashKind kind, NSString *title, NSString *subtitle) {
    if (!uri.length || SGTrashContains(uri)) return;
    NSMutableArray *items = [SGTrashItems() mutableCopy];
    [items insertObject:@{@"uri": uri, @"kind": @(kind), @"title": title ?: uri, @"subtitle": subtitle ?: @"",
                          @"added": @((int64_t)time(NULL))} atIndex:0];
    store(items);
    SGLog(@"trash: added %@ (%@)", uri, title);
}

void SGTrashRemove(NSString *uri) {
    NSMutableArray *items = [SGTrashItems() mutableCopy];
    [items filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *item, id b) { return ![item[@"uri"] isEqual:uri]; }]];
    store(items);
}

static NSString *stringIn(id value) { return [value isKindOfClass:NSString.class] && [value length] ? value : nil; }

NSDictionary<NSString *, NSString *> *SGTrashPlayingNow(void) {
    SPTPlayerState *state = SGPlayerState();
    SPTPlayerTrack *track = state.track;
    NSDictionary *metadata = [track respondsToSelector:@selector(metadata)] ? track.metadata : nil;
    NSString *context = SGURIString(state.contextURI);
    NSMutableDictionary *playing = [NSMutableDictionary dictionary];
    playing[@"track"] = SGURIString(track.URI);
    playing[@"album"] = stringIn(metadata[@"album_uri"]);
    playing[@"playlist"] = [context hasPrefix:@"spotify:playlist:"] ? context : nil;
    playing[@"title"] = stringIn(track.trackTitle) ?: stringIn(metadata[@"title"]);
    playing[@"artist"] = stringIn(metadata[@"artist_name"]) ?: stringIn(track.artistName);
    playing[@"albumTitle"] = stringIn(metadata[@"album_title"]);
    return playing;
}

#pragma mark - skipping

BOOL SGTrashSkipNow(void) {
    id player = SGKaraokePlayer();
    if ([player respondsToSelector:@selector(skipToNextTrackWithOptions:)]) {
        [(id<SPTPlayer>)player skipToNextTrackWithOptions:nil];
        return YES;
    }
    if ([player respondsToSelector:@selector(skipToNextTrack)]) {
        [(id<SPTPlayer>)player skipToNextTrack];
        return YES;
    }
    SGLog(@"trash: no player to skip (%@)", player ? NSStringFromClass([player class]) : @"nil");
    return NO;
}

@interface SGTrashWatcher : NSObject <SGPlayerStateObserver>
@end

@implementation SGTrashWatcher {
    NSString *_seen;
}
- (void)playerStateDidChange:(SPTPlayerState *)state {
    NSString *uri = SGURIString(state.track.URI);
    if (!uri.length || [uri isEqualToString:_seen]) return;
    _seen = uri;
    if (!SGTrashItems().count) return;
    NSDictionary *metadata = [state.track respondsToSelector:@selector(metadata)] ? state.track.metadata : nil;
    NSString *why = SGTrashContains(uri) ? @"the song" : SGTrashContains(stringIn(metadata[@"album_uri"])) ? @"its album"
                  : SGTrashContains(SGURIString(state.contextURI)) ? @"what it plays from" : nil;
    if (!why) return;
    SGLog(@"trash: skipping %@, %@ is in the bin", state.track.trackTitle, why);
    // Off the observer's call: the player is asked to move on from inside its own report otherwise.
    dispatch_async(dispatch_get_main_queue(), ^{ SGTrashSkipNow(); });
}
@end

#pragma mark - the page

UIViewController *SGTrashPage(void) {
    NSArray *kinds = @[@"Song", @"Album", @"Playlist"];
    NSMutableArray<SGModRow *> *rows = [NSMutableArray array];
    for (NSDictionary *item in SGTrashItems()) {
        NSString *uri = item[@"uri"];
        NSInteger kind = [item[@"kind"] integerValue];
        SGModRow *row = SGStatActionRow(item[@"title"], [NSString stringWithFormat:@"%@%@%@", kinds[(NSUInteger)MAX(0, MIN(2, kind))],
                                        [item[@"subtitle"] length] ? @" · " : @"", item[@"subtitle"] ?: @""], ^NSString *{ return @"Remove"; }, ^{
            SGTrashRemove(uri);
        });
        row.visible = ^BOOL { return SGTrashContains(uri); };
        row.refreshOn = SGTrashDidChangeNotification;
        [rows addObject:SGWithSymbol(row, kind == SGTrashTrack ? @"music.note" : kind == SGTrashAlbum ? @"square.stack" : @"music.note.list")];
    }
    SGModRow *empty = SGStatRow(@"Nothing in the bin", ^NSString *{ return nil; });
    empty.subtitle = @"Add the playing song, its album or playlist from the player's ⋯ menu";
    empty.visible = ^BOOL { return SGTrashItems().count == 0; };
    empty.refreshOn = SGTrashDidChangeNotification;
    [rows insertObject:empty atIndex:0];
    return [[SGModPage alloc] initWithTitle:@"Trash bin" intro:nil sections:@[
        SGNotedSection(nil, rows, @"A song in the bin, or from an album or playlist in it, is skipped as it starts."),
    ] footer:nil];
}

%ctor {
    static SGTrashWatcher *watcher;
    watcher = [SGTrashWatcher new];
    SGAddPlayerStateObserver(watcher);
}
