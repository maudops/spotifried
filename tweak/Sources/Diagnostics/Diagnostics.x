#import "Core/SGCore.h"
#import "Diagnostics.h"
#import <sys/socket.h>
#import <netinet/in.h>
#import <unistd.h>

static const uint16_t kTreePort = 8085;

static NSString *hexColor(CGColorRef color) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [[UIColor colorWithCGColor:color] getRed:&r green:&g blue:&b alpha:&a];
    return [NSString stringWithFormat:@"#%02X%02X%02X@%.2f", (int)(r * 255), (int)(g * 255), (int)(b * 255), a];
}

static void appendTree(UIView *view, NSUInteger depth, NSMutableString *out, BOOL visibleOnly) {
    if (visibleOnly) {
        // what the eye sees: no hidden or clear branches, none wholly off screen (a zero-sized box can still hold
        // visible children, so only a box with an area is judged by its own frame)
        if (view.hidden || view.alpha < 0.01) return;
        CGRect onScreen = [view convertRect:view.bounds toView:nil];
        if (view.window && onScreen.size.width * onScreen.size.height > 0 && !CGRectIntersectsRect(onScreen, view.window.bounds)) return;
    }
    NSMutableString *line = [NSMutableString stringWithFormat:@"%*s%@ %@", (int)depth * 2, "", NSStringFromClass(view.class), NSStringFromCGRect(view.frame)];
    CGColorRef bg = view.layer.backgroundColor;
    if (bg && CGColorGetAlpha(bg) > 0) [line appendFormat:@" bg=%@", hexColor(bg)];
    if (view.layer.cornerRadius > 0) [line appendFormat:@" r=%.1f", view.layer.cornerRadius];
    if (view.alpha < 1) [line appendFormat:@" a=%.2f", view.alpha];
    if (view.hidden) [line appendString:@" hidden"];
    if (view.layer.mask) [line appendString:@" masked"];
    if (view.clipsToBounds) [line appendString:@" clips"];
    if (view.accessibilityIdentifier.length) [line appendFormat:@" id=%@", view.accessibilityIdentifier];
    if ([view isKindOfClass:UIControl.class] && view.accessibilityLabel.length) [line appendFormat:@" a11y=\"%@\"", view.accessibilityLabel];
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        [line appendFormat:@" \"%@\" %.0fpt %@", label.text, label.font.pointSize, hexColor(label.textColor.CGColor)];
    }
    if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image) {
        CGSize size = ((UIImageView *)view).image.size;
        [line appendFormat:@" img=%.0fx%.0f", size.width, size.height];
        // a symbol's name: which glyph is drawn twice
        NSString *about = ((UIImageView *)view).image.description;
        NSRange system = [about rangeOfString:@"system: "];
        if (system.location != NSNotFound) {
            NSString *rest = [about substringFromIndex:NSMaxRange(system)];
            [line appendFormat:@" sym=%@", [rest componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@")>, "]].firstObject];
        }
    }
    CGAffineTransform t = view.transform;
    if (!CGAffineTransformIsIdentity(t)) [line appendFormat:@" xf=[%.2f %.2f %.2f %.2f %.0f %.0f]", t.a, t.b, t.c, t.d, t.tx, t.ty];
    if (view.layer.shadowOpacity > 0) [line appendFormat:@" shadow=%.0f,%.0f@%.2f", view.layer.shadowOffset.width, view.layer.shadowOffset.height, view.layer.shadowOpacity];
    if (view.layer.borderWidth > 0) [line appendFormat:@" border=%.1f", view.layer.borderWidth];
    if (view.layer.sublayers.count > view.subviews.count) [line appendFormat:@" layers+%lu", (unsigned long)(view.layer.sublayers.count - view.subviews.count)];
    [out appendString:line];
    [out appendString:@"\n"];
    for (UIView *sub in view.subviews) appendTree(sub, depth + 1, out, visibleOnly);
}

BOOL SGIsDebugBuild(void) {
    return NSClassFromString(@"FLEXManager") != nil;
}

static NSString *describeValue(id value) {
    if ([value isKindOfClass:NSArray.class] || [value isKindOfClass:NSDictionary.class]) {
        return [NSString stringWithFormat:@"%@%lu", [value isKindOfClass:NSArray.class] ? @"list:" : @"map:", (unsigned long)[value count]];
    }
    if ([value isKindOfClass:NSString.class]) {
        NSString *text = value;
        return [NSString stringWithFormat:@"\"%@\"", text.length > 40 ? [[text substringToIndex:40] stringByAppendingString:@"…"] : text];
    }
    return [value description];
}

static void appendModState(NSMutableString *out) {
    NSDictionary *stored = [NSUserDefaults.standardUserDefaults persistentDomainForName:NSBundle.mainBundle.bundleIdentifier] ?: @{};
    [out appendFormat:@"== mod\nstock %@\n", [stored[SGKeyStock] boolValue] ? @"yes" : @"no"];
    NSArray<NSString *> *local = @[@"spotifyglass.adblock.counts", @"spotifyglass.privacy.counts", @"spotifyglass.update.",
                                   @"spotifyglass.signing.", @"spotifyglass.onboarding.", @"spotifyglass.navbar.stock", @"spotifyglass.redesign.navbar.stock",
                                   @"spotifyglass.musixmatch.token"];
    for (NSString *key in [stored.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (![key hasPrefix:@"spotifyglass."] || [key isEqualToString:SGKeyStock]) continue;
        BOOL skip = NO;
        for (NSString *prefix in local) skip |= [key hasPrefix:prefix];
        if (!skip) [out appendFormat:@"%@ = %@\n", key, describeValue(stored[key])];
    }
}

static NSString *screenTree(BOOL visibleOnly) {
    NSMutableString *out = [NSMutableString string];
    UIViewController *root = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.hidden || [NSStringFromClass(window.class) containsString:@"FLEX"]) continue;
            if (!root || window.isKeyWindow) root = window.rootViewController;
            [out appendFormat:@"== window %@ level %.0f\n", window.class, window.windowLevel];
            appendTree(window, 0, out, visibleOnly);
        }
    }
    if ([root respondsToSelector:@selector(_printHierarchy)]) {
        [out appendFormat:@"== view controllers\n%@\n", [root _printHierarchy]];
    }
    appendModState(out);
    return out;
}

NSString *SGScreenTree(void) {
    return screenTree(NO);
}

void SGDumpScreen(NSString *reason) {
    SGLogLong([@"screen dump " stringByAppendingString:reason], SGScreenTree());
}

// The tree server, on 127.0.0.1:kTreePort only (never Wi-Fi), in FLEX builds only:
//   GET / or /tree      the current screen's tree, text/plain
//   GET /screenshot.png the screen as a PNG (driver builds)
//   GET /<command>?k=v  a phone driver command (Driver.m, builds made with SG_DRIVER=1), JSON
// scripts/phone.py is the client; docs/tweaks.md, "Phone driver", has the commands.
static void sendAll(int client, NSData *data) {
    const uint8_t *p = data.bytes;
    size_t left = data.length;
    while (left > 0) {
        ssize_t n = send(client, p, left, 0);
        if (n <= 0) return;
        p += n;
        left -= (size_t)n;
    }
}

static void respond(int client, NSString *status, NSString *type, NSData *body) {
    NSString *head = [NSString stringWithFormat:@"HTTP/1.0 %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
                      status, type, (unsigned long)body.length];
    sendAll(client, [head dataUsingEncoding:NSUTF8StringEncoding]);
    sendAll(client, body);
}

// "GET /tap?text=Home HTTP/1.1" -> path "tap", params {text: Home}. A bare key reads as "1" (menu, gone).
static NSString *parseRequest(NSData *request, NSDictionary<NSString *, NSString *> **params) {
    NSString *text = [[NSString alloc] initWithData:request encoding:NSUTF8StringEncoding] ?: @"";
    NSArray<NSString *> *words = [[text componentsSeparatedByString:@"\r\n"].firstObject componentsSeparatedByString:@" "];
    NSURLComponents *url = words.count > 1 ? [NSURLComponents componentsWithString:[@"http://phone" stringByAppendingString:words[1]]] : nil;
    NSMutableDictionary<NSString *, NSString *> *found = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in url.queryItems) found[item.name] = item.value ?: @"1";
    *params = found;
    NSString *path = url.path ?: @"";
    while ([path hasPrefix:@"/"]) path = [path substringFromIndex:1];
    return path;
}

// One request to the tree server, answered as a status line, a content type and a body: the socket server below
// and the remote link (Diagnostics/Remote.m) both answer through it.
NSData *SGServe(NSString *path, NSDictionary<NSString *, NSString *> *params, NSString **status, NSString **type) {
    *status = @"200 OK";
    *type = @"text/plain; charset=utf-8";
    if (path.length == 0 || [path isEqualToString:@"tree"]) {
        __block NSString *body = nil;
        if (!SGRunOnMain(5, ^{ body = SGScreenTree(); }) || !body) {
            *status = @"503 Service Unavailable";
            return [@"the main thread did not answer in 5 s\n" dataUsingEncoding:NSUTF8StringEncoding];
        }
        return [body dataUsingEncoding:NSUTF8StringEncoding];
    }
#if SG_DRIVER
    if ([path isEqualToString:@"capture"]) {
        __block NSData *body = nil;
        *type = @"application/json";
        if (!SGRunOnMain(30, ^{ @autoreleasepool { body = SGScreenCapture(params); } }) || !body) {
            *status = @"503 Service Unavailable";
            return [@"{\"ok\":false,\"error\":\"the main thread did not answer in 30 s\"}" dataUsingEncoding:NSUTF8StringEncoding];
        }
        return body;
    }
    if ([path isEqualToString:@"screenshot.png"]) {
        NSData *json = SGDriverRun(@"screenshot", params);
        NSDictionary *answer = [NSJSONSerialization JSONObjectWithData:json options:0 error:nil];
        NSData *png = [answer[@"ok"] boolValue] ? [[NSData alloc] initWithBase64EncodedString:answer[@"png"] options:0] : nil;
        if (png) {
            *type = @"image/png";
            return png;
        }
        *status = @"500 Internal Server Error";
        *type = @"application/json";
        return json;
    }
    if (SGDriverHandles(path)) {
        *type = @"application/json";
        return SGDriverRun(path, params);
    }
    *status = @"404 Not Found";
    return [[NSString stringWithFormat:@"no command %@; try /tree, /state, /screenshot.png, /tap?text=...\n", path] dataUsingEncoding:NSUTF8StringEncoding];
#else
    *status = @"404 Not Found";
    return [@"this build serves only /tree; the phone driver comes with SG_DRIVER=1 (make build)\n" dataUsingEncoding:NSUTF8StringEncoding];
#endif
}

static void serve(int client, NSString *path, NSDictionary<NSString *, NSString *> *params) {
    NSString *status = nil, *type = nil;
    NSData *body = SGServe(path, params, &status, &type);
    respond(client, status, type, body);
}

static void startTreeServer(void) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in addr = {0};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(kTreePort);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0 || listen(fd, 4) != 0) {
        SGLog(@"tree server: could not listen on %u", kTreePort);
        close(fd);
        return;
    }
    static dispatch_source_t source;
    source = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)fd, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    dispatch_source_set_event_handler(source, ^{
        int client = accept(fd, NULL, NULL);
        if (client < 0) return;
        struct timeval timeout = {2, 0};
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
        int on = 1;
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof(on));
        char request[8192];
        ssize_t got = recv(client, request, sizeof(request), 0);
        NSDictionary<NSString *, NSString *> *params = nil;
        NSString *path = parseRequest([NSData dataWithBytes:request length:got > 0 ? (NSUInteger)got : 0], &params);
        @autoreleasepool {
            serve(client, path, params);
        }
        close(client);
    });
    dispatch_resume(source);
    SGLog(@"tree server on 127.0.0.1:%u%@; on the computer: iproxy %u:%u, then python3 scripts/phone.py tree", kTreePort,
          SG_DRIVER ? @" with the phone driver" : @"", kTreePort, kTreePort);
}

%ctor {
    // No automatic tree dumps: every backgrounding dumped the whole screen (hundreds of lines) and the player once
    // per launch, which with the old log rotation made iOS report 17 GB written in 8 minutes (2026-11-28). The
    // driver's `tree` command and Mod > Device logs give a tree on demand.
    SGLog(@"loaded, UIGlassEffect %@", NSClassFromString(@"UIGlassEffect") ? @"available" : @"missing");
    // Trace channel "screenshot": a screenshot of a visual bug also records what is on screen (visible views only, a
    // whole tree outgrows the trace file), so the picture and the views behind it reach Device logs together.
    if (SGTraceOn(@"screenshot")) {
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationUserDidTakeScreenshotNotification object:nil
                                                         queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            SGTrace(@"screenshot", @"visible tree\n%@", screenTree(YES));
        }];
    }
    if (SGIsDebugBuild()) {
        startTreeServer();
        SGRemoteStart();
    }
}
