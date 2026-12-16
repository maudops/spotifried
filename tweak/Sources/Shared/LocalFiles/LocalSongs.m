#import "Core/SGCore.h"
#import "LocalSongs.h"

NSNotificationName const SGLocalSongsDidChangeNotification = @"SGLocalSongsDidChangeNotification";

NSArray<NSString *> *SGLocalSongExtensions(void) {
    return @[@"mp3", @"m4a", @"aac", @"flac", @"wav", @"aif", @"aiff"];
}

static NSURL *documents(void) {
    return [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
}

NSString *SGLocalSongsDirectory(void) {
    NSString *path = [documents().path stringByAppendingPathComponent:@"Imported"];
    [NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil];
    return path;
}

static BOOL isSong(NSString *path) {
    return [SGLocalSongExtensions() containsObject:path.pathExtension.lowercaseString];
}

NSArray<NSString *> *SGLocalSongFiles(void) {
    NSMutableArray<NSString *> *files = [NSMutableArray array];
    NSDirectoryEnumerator<NSString *> *walk = [NSFileManager.defaultManager enumeratorAtPath:documents().path];
    for (NSString *relative in walk) {
        // The mod's own files (Documents/spoti.pw: imported lyrics) are no songs.
        if ([relative hasPrefix:@"spoti.pw"]) { [walk skipDescendants]; continue; }
        if (isSong(relative)) [files addObject:relative];
    }
    return [files sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}

unsigned long long SGLocalSongSize(NSString *relativePath) {
    NSString *path = [documents().path stringByAppendingPathComponent:relativePath];
    return [[NSFileManager.defaultManager attributesOfItemAtPath:path error:nil] fileSize];
}

// "name.mp3", or "name 2.mp3" and so on when it is taken.
static NSString *freePath(NSString *folder, NSString *name) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    NSString *base = name.stringByDeletingPathExtension, *ext = name.pathExtension;
    for (NSInteger n = 2; [NSFileManager.defaultManager fileExistsAtPath:path]; n++) {
        NSString *numbered = [NSString stringWithFormat:@"%@ %ld", base, (long)n];
        path = [folder stringByAppendingPathComponent:ext.length ? [numbered stringByAppendingPathExtension:ext] : numbered];
    }
    return path;
}

static void collect(NSURL *url, NSMutableArray<NSURL *> *songs, NSInteger *skipped) {
    NSNumber *folder = nil;
    [url getResourceValue:&folder forKey:NSURLIsDirectoryKey error:nil];
    if (!folder.boolValue) {
        if (isSong(url.path)) [songs addObject:url];
        else (*skipped)++;
        return;
    }
    NSDirectoryEnumerator<NSURL *> *walk = [NSFileManager.defaultManager enumeratorAtURL:url
        includingPropertiesForKeys:@[NSURLIsDirectoryKey] options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
    for (NSURL *inner in walk) {
        NSNumber *isFolder = nil;
        [inner getResourceValue:&isFolder forKey:NSURLIsDirectoryKey error:nil];
        if (isFolder.boolValue) continue;
        if (isSong(inner.path)) [songs addObject:inner];
        else (*skipped)++;
    }
}

NSArray<NSString *> *SGImportLocalSongs(NSArray<NSURL *> *urls, NSInteger *skipped, NSError **error) {
    NSInteger skip = 0;
    NSMutableArray<NSURL *> *songs = [NSMutableArray array];
    NSMutableArray<NSURL *> *scoped = [NSMutableArray array];
    for (NSURL *url in urls) {
        // A folder picked in Files comes as a security-scoped URL: its files are readable only inside this.
        if ([url startAccessingSecurityScopedResource]) [scoped addObject:url];
        collect(url, songs, &skip);
    }
    NSString *folder = SGLocalSongsDirectory();
    NSMutableArray<NSString *> *copied = [NSMutableArray array];
    for (NSURL *song in songs) {
        NSString *target = freePath(folder, song.lastPathComponent);
        NSError *failure = nil;
        if ([NSFileManager.defaultManager copyItemAtPath:song.path toPath:target error:&failure]) {
            [copied addObject:target.lastPathComponent];
        } else {
            SGLog(@"local songs: could not copy %@: %@", song.lastPathComponent, failure.localizedDescription);
            if (error && !*error) *error = failure;
            skip++;
        }
    }
    for (NSURL *url in scoped) [url stopAccessingSecurityScopedResource];
    if (skipped) *skipped = skip;
    SGLog(@"local songs: %lu imported, %ld skipped", (unsigned long)copied.count, (long)skip);
    if (copied.count) [NSNotificationCenter.defaultCenter postNotificationName:SGLocalSongsDidChangeNotification object:nil];
    return copied;
}

BOOL SGDeleteLocalSong(NSString *relativePath) {
    if ([relativePath containsString:@".."]) return NO;
    NSString *path = [documents().path stringByAppendingPathComponent:relativePath];
    BOOL removed = [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    if (removed) [NSNotificationCenter.defaultCenter postNotificationName:SGLocalSongsDidChangeNotification object:nil];
    return removed;
}
