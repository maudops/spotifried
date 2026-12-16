#import "SGThemePackage.h"
#import "SGStyle.h"
#import "Core/SGLog.h"
#import <objc/runtime.h>
#import <CommonCrypto/CommonDigest.h>

#pragma mark - Packages

static BOOL safePath(NSString *path) {
    if (!path.length || [path hasPrefix:@"/"] || [path containsString:@"\\"]) return NO;
    for (NSString *part in [path componentsSeparatedByString:@"/"]) {
        if (!part.length || [part isEqualToString:@".."] || [part isEqualToString:@"."] || [part hasPrefix:@"."]) return NO;
    }
    return path.length < 200;
}

NSString *SGStyleDigest(NSData *package) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(package.bytes, (CC_LONG)package.length, hash);
    NSMutableString *text = [NSMutableString string];
    for (int i = 0; i < 12; i++) [text appendFormat:@"%02x", hash[i]];
    return text;
}

BOOL SGStyleInstallPackage(NSData *package, NSString **error) {
    if (!SGStyleWritePackage(package, error)) return NO;
    SGStyleReload(nil);
    return YES;
}

BOOL SGStyleWritePackage(NSData *package, NSString **error) {
    NSDictionary *root = package.length ? [NSJSONSerialization JSONObjectWithData:package options:0 error:nil] : nil;
    NSDictionary *files = [root isKindOfClass:NSDictionary.class] ? root[@"files"] : nil;
    if (![root[@"spotifriedThemePackage"] isKindOfClass:NSNumber.class] || ![files isKindOfClass:NSDictionary.class] || !files[@"styles.css"]) {
        if (error) *error = @"not a Spotifried theme package (no styles.css)";
        return NO;
    }
    NSMutableDictionary<NSString *, NSData *> *contents = [NSMutableDictionary dictionary];
    for (NSString *path in files) {
        id value = files[path];
        NSData *data = nil;
        if ([value isKindOfClass:NSString.class]) data = [value dataUsingEncoding:NSUTF8StringEncoding];
        else if ([value isKindOfClass:NSDictionary.class] && [value[@"base64"] isKindOfClass:NSString.class]) data = [[NSData alloc] initWithBase64EncodedString:value[@"base64"] options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (!safePath(path) || !data) {
            if (error) *error = [NSString stringWithFormat:@"the package's file %@ cannot be installed", path];
            return NO;
        }
        contents[path] = data;
    }
    // written beside the folder first, then swapped in, so a failure leaves the theme as it was
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *folder = SGStyleFolder();
    NSURL *staging = [folder.URLByDeletingLastPathComponent URLByAppendingPathComponent:@".installing" isDirectory:YES];
    [fm removeItemAtURL:staging error:nil];
    for (NSString *path in contents) {
        NSURL *file = [staging URLByAppendingPathComponent:path];
        [fm createDirectoryAtURL:file.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        if (![contents[path] writeToURL:file atomically:YES]) {
            [fm removeItemAtURL:staging error:nil];
            if (error) *error = [NSString stringWithFormat:@"%@ could not be written", path];
            return NO;
        }
    }
    [fm removeItemAtURL:folder error:nil];
    if (![fm moveItemAtURL:staging toURL:folder error:nil]) {
        if (error) *error = @"the theme folder could not be replaced";
        return NO;
    }
    SGLog(@"style: installed the package %@ (%lu files)", root[@"name"] ?: @"(unnamed)", (unsigned long)contents.count);
    return YES;
}

NSURL *SGStyleExportPackage(NSString *name) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *folder = SGStyleFolder();
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    // relative paths straight from the file manager: the enumerator's URLs come back under /private/var while the
    // folder's own path is /var, so cutting one off the other garbled every name (0.91.0, phone)
    for (NSString *path in [fm subpathsOfDirectoryAtPath:folder.path error:nil]) {
        BOOL dir = NO;
        NSString *full = [folder.path stringByAppendingPathComponent:path];
        if (![fm fileExistsAtPath:full isDirectory:&dir] || dir || !safePath(path)) continue;
        NSData *data = [NSData dataWithContentsOfFile:full];
        if (!data) continue;
        NSString *text = [@[@"css", @"json", @"md", @"txt"] containsObject:path.pathExtension.lowercaseString] ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        files[path] = text ?: @{@"base64" : [data base64EncodedStringWithOptions:0]};
    }
    if (!files[@"styles.css"]) return nil;
    NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"spotifriedThemePackage" : @1, @"name" : name ?: @"My theme", @"files" : files} options:NSJSONWritingPrettyPrinted error:nil];
    NSString *safe = [[name ?: @"My theme" componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/\\\\:"]] componentsJoinedByString:@"-"];
    NSURL *out = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[safe stringByAppendingPathExtension:@"spotifriedtheme"]];
    return [json writeToURL:out atomically:YES] ? out : nil;
}

#pragma mark - The folder watcher

static dispatch_source_t sg_watcher;
static NSUInteger sg_changes;

static void watchFolder(void);

static void changed(void) {
    NSUInteger mine = ++sg_changes;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (mine != sg_changes) return;   // a burst of writes reloads once
        SGStyleReload(nil);
    });
}

static void watchFolder(void) {
    if (sg_watcher) dispatch_source_cancel(sg_watcher);
    sg_watcher = nil;
    NSURL *folder = SGStyleFolder();
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    int fd = open(folder.fileSystemRepresentation, O_EVTONLY);
    if (fd < 0) return;
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, (uintptr_t)fd,
        DISPATCH_VNODE_WRITE | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME | DISPATCH_VNODE_EXTEND | DISPATCH_VNODE_ATTRIB, dispatch_get_main_queue());
    dispatch_source_set_event_handler(source, ^{
        unsigned long flags = dispatch_source_get_data(source);
        changed();
        // the folder itself replaced (a package installed): watch the new one
        if (flags & (DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME)) dispatch_async(dispatch_get_main_queue(), ^{ watchFolder(); });
    });
    dispatch_source_set_cancel_handler(source, ^{ close(fd); });
    dispatch_resume(source);
    sg_watcher = source;
}

#pragma mark - The development URL

static NSString *sg_devDigest;

// Polls only while a development URL is set: with none (every personal install) it stops, and a URL set later in
// settings starts it again (UserDefaults' change notice), instead of waking the app every 2 s for nothing.
static BOOL sg_polling;

static void pollDevURL(void) {
    NSString *address = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyStyleDevURL];
    NSURL *url = address.length ? [NSURL URLWithString:address] : nil;
    if (!url) {
        sg_polling = NO;
        return;
    }
    sg_polling = YES;
    if (url && UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:5];
        [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (!data.length || [(NSHTTPURLResponse *)response statusCode] != 200) return;
            unsigned char digest[CC_SHA256_DIGEST_LENGTH];
            CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
            NSString *hex = [[NSData dataWithBytes:digest length:sizeof(digest)] base64EncodedStringWithOptions:0];
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([hex isEqualToString:sg_devDigest]) return;
                sg_devDigest = hex;
                NSString *why = nil;
                if (!SGStyleInstallPackage(data, &why)) SGLog(@"style: development URL: %@", why);
            });
        }] resume];
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ pollDevURL(); });
}

#pragma mark - Opening a .spotifriedtheme

static void openContexts(NSSet<UIOpenURLContext *> *contexts) {
    for (UIOpenURLContext *context in contexts) {
        NSURL *url = context.URL;
        if (![url.pathExtension.lowercaseString isEqualToString:@"spotifriedtheme"]) continue;
        BOOL scoped = [url startAccessingSecurityScopedResource];
        NSData *data = [NSData dataWithContentsOfURL:url];
        if (scoped) [url stopAccessingSecurityScopedResource];
        NSString *why = nil;
        BOOL ok = SGStyleInstallPackage(data, &why);
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:ok ? @"Theme installed" : @"Not installed"
                                                                       message:ok ? @"The theme is on. Palette and layout changes show after a restart." : why
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        UIViewController *top = nil;
        for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
            if (![s isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *w in ((UIWindowScene *)s).windows) if (w.isKeyWindow) top = w.rootViewController;
        }
        while (top.presentedViewController) top = top.presentedViewController;
        [top presentViewController:alert animated:YES completion:nil];
    }
}

// Spotify's scene delegate gets scene:openURLContexts: added or wrapped at run time, so a package opened while the
// app runs comes here first; anything else goes on to Spotify.
static void (*sg_originalOpen)(id, SEL, UIScene *, NSSet *);

static void wrappedOpen(id self, SEL _cmd, UIScene *scene, NSSet<UIOpenURLContext *> *contexts) {
    NSMutableSet *rest = [NSMutableSet set];
    NSMutableSet *ours = [NSMutableSet set];
    for (UIOpenURLContext *c in contexts) [[c.URL.pathExtension.lowercaseString isEqualToString:@"spotifriedtheme"] ? ours : rest addObject:c];
    if (ours.count) openContexts(ours);
    if (rest.count && sg_originalOpen) sg_originalOpen(self, _cmd, scene, rest);
}

static void routeOpens(UIScene *scene) {
    id delegate = scene.delegate;
    if (!delegate) return;
    Class cls = object_getClass(delegate);
    static NSMutableSet *done;
    if (!done) done = [NSMutableSet set];
    if ([done containsObject:NSStringFromClass(cls)]) return;
    [done addObject:NSStringFromClass(cls)];
    SEL sel = @selector(scene:openURLContexts:);
    Method m = class_getInstanceMethod(cls, sel);
    if (m) sg_originalOpen = (void (*)(id, SEL, UIScene *, NSSet *))method_setImplementation(m, (IMP)wrappedOpen);
    else class_addMethod(cls, sel, (IMP)wrappedOpen, "v@:@@");
}

void SGStyleStartLive(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        watchFolder();
        pollDevURL();
        [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (!sg_polling && [NSUserDefaults.standardUserDefaults stringForKey:SGKeyStyleDevURL].length) pollDevURL();
        }];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) routeOpens(scene);
        [NSNotificationCenter.defaultCenter addObserverForName:UISceneWillConnectNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            routeOpens(note.object);
        }];
    });
}
