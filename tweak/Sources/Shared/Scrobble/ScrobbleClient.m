#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>
#import "Core/SGCore.h"
#import "Scrobble.h"

NSNotificationName const SGScrobbleDidChangeNotification = @"SGScrobbleDidChangeNotification";

@implementation SGScrobbleTrack
@end

static NSString *const kService = @"spoti.pw.scrobble";

#pragma mark - Keychain

static NSDictionary *secretQuery(NSString *account) {
    return @{(__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService: kService, (__bridge id)kSecAttrAccount: account};
}

static NSString *secret(NSString *account) {
    NSMutableDictionary *query = [secretQuery(account) mutableCopy];
    query[(__bridge id)kSecReturnData] = @YES;
    query[(__bridge id)kSecMatchLimit] = (__bridge id)kSecMatchLimitOne;
    CFTypeRef data = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)query, &data) != errSecSuccess || !data) return nil;
    NSString *value = [[NSString alloc] initWithData:(__bridge_transfer NSData *)data encoding:NSUTF8StringEncoding];
    return value.length ? value : nil;
}

static void keepSecret(NSString *account, NSString *value) {
    SecItemDelete((__bridge CFDictionaryRef)secretQuery(account));
    if (!value.length) return;
    NSMutableDictionary *item = [secretQuery(account) mutableCopy];
    item[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
    item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    OSStatus status = SecItemAdd((__bridge CFDictionaryRef)item, NULL);
    if (status != errSecSuccess) SGLog(@"scrobble: %@ could not be kept (%d)", account, (int)status);
}

#pragma mark - state

static NSMutableDictionary<NSNumber *, NSString *> *sg_results;

static void report(SGScrobbleService service, NSString *result) {
    if (!sg_results) sg_results = [NSMutableDictionary dictionary];
    sg_results[@(service)] = result;
    [NSNotificationCenter.defaultCenter postNotificationName:SGScrobbleDidChangeNotification object:nil];
}

NSString *SGScrobbleLastResult(SGScrobbleService service) { return sg_results[@(service)]; }

BOOL SGScrobbleServiceOn(SGScrobbleService service) {
    if (service == SGScrobbleLastFM)
        return SGFlag(SGKeyScrobbleLastFM, NO) && secret(@"lastfm.session") && secret(@"lastfm.secret") && [NSUserDefaults.standardUserDefaults stringForKey:SGKeyScrobbleLastFMKey].length;
    return SGFlag(SGKeyScrobbleListenBrainz, NO) && secret(@"listenbrainz.token");
}

static NSString *stamp(void) {
    NSDateFormatter *format = [NSDateFormatter new];
    format.dateFormat = @"HH:mm";
    return [format stringFromDate:NSDate.date];
}

#pragma mark - requests

static NSString *escaped(NSString *value) {
    NSMutableCharacterSet *allowed = [NSCharacterSet.URLQueryAllowedCharacterSet mutableCopy];
    [allowed removeCharactersInString:@"&=+?/:;,"];
    return [value stringByAddingPercentEncodingWithAllowedCharacters:allowed];
}

static NSString *md5(NSString *text) {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CC_MD5(data.bytes, (CC_LONG)data.length, digest);   // what Last.fm's api_sig is, not a use for security
#pragma clang diagnostic pop
    NSMutableString *hex = [NSMutableString string];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

// A signed Last.fm call (POST, JSON answer): the parameters sorted, concatenated with their values and the secret, md5.
static void lastfm(NSDictionary<NSString *, NSString *> *params, NSString *apiSecret, void (^done)(NSDictionary *json, NSInteger status, NSError *error)) {
    NSMutableDictionary *all = [params mutableCopy];
    NSMutableString *signature = [NSMutableString string];
    for (NSString *key in [all.allKeys sortedArrayUsingSelector:@selector(compare:)]) [signature appendFormat:@"%@%@", key, all[key]];
    [signature appendString:apiSecret ?: @""];
    all[@"api_sig"] = md5(signature);
    all[@"format"] = @"json";
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *key in all) [pairs addObject:[NSString stringWithFormat:@"%@=%@", escaped(key), escaped(all[key])]];
    NSString *base = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyScrobbleLastFMBase] ?: @"https://ws.audioscrobbler.com/2.0/";
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:base]];
    request.HTTPMethod = @"POST";
    request.timeoutInterval = 20;
    [request setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    request.HTTPBody = [[pairs componentsJoinedByString:@"&"] dataUsingEncoding:NSUTF8StringEncoding];
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done([json isKindOfClass:NSDictionary.class] ? json : nil, status, error); });
    }] resume];
}

static void listenbrainz(NSString *method, NSString *path, NSString *token, id body, void (^done)(NSDictionary *json, NSInteger status, NSError *error)) {
    NSString *base = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyScrobbleListenBrainzBase] ?: @"https://api.listenbrainz.org";
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[base stringByAppendingString:path]]];
    request.HTTPMethod = method;
    request.timeoutInterval = 20;
    [request setValue:[@"Token " stringByAppendingString:token ?: @""] forHTTPHeaderField:@"Authorization"];
    if (body) {
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    }
    [[NSURLSession.sharedSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{ done([json isKindOfClass:NSDictionary.class] ? json : nil, status, error); });
    }] resume];
}

static NSDictionary *listenPayload(NSDictionary *item, BOOL withTime) {
    NSMutableDictionary *meta = [@{@"artist_name": item[@"artist"] ?: @"", @"track_name": item[@"title"] ?: @""} mutableCopy];
    if ([item[@"album"] length]) meta[@"release_name"] = item[@"album"];
    NSMutableDictionary *info = [@{@"submission_client": @"Spotifried", @"media_player": @"Spotify"} mutableCopy];
    if ([item[@"duration"] doubleValue] > 0) info[@"duration_ms"] = @((int64_t)([item[@"duration"] doubleValue] * 1000));
    meta[@"additional_info"] = info;
    NSMutableDictionary *listen = [@{@"track_metadata": meta} mutableCopy];
    if (withTime) listen[@"listened_at"] = item[@"started"];
    return listen;
}

static NSDictionary *itemOf(SGScrobbleTrack *track) {
    return @{@"artist": track.artist ?: @"", @"title": track.title ?: @"", @"album": track.album ?: @"",
             @"duration": @(track.duration), @"started": @(track.started)};
}

#pragma mark - now playing

void SGScrobbleNowPlaying(SGScrobbleTrack *track) {
    if (!track.artist.length || !track.title.length) return;
    NSDictionary *item = itemOf(track);
    if (SGScrobbleServiceOn(SGScrobbleLastFM)) {
        NSMutableDictionary *params = [@{@"method": @"track.updateNowPlaying", @"artist": track.artist, @"track": track.title,
                                         @"api_key": [NSUserDefaults.standardUserDefaults stringForKey:SGKeyScrobbleLastFMKey],
                                         @"sk": secret(@"lastfm.session")} mutableCopy];
        if (track.album.length) params[@"album"] = track.album;
        if (track.duration > 0) params[@"duration"] = [NSString stringWithFormat:@"%.0f", track.duration];
        lastfm(params, secret(@"lastfm.secret"), ^(NSDictionary *json, NSInteger status, NSError *error) {
            SGLog(@"scrobble: last.fm now playing %@ -> %ld %@", track.title, (long)status, error.localizedDescription ?: json[@"error"] ?: @"");
        });
    }
    if (SGScrobbleServiceOn(SGScrobbleListenBrainz)) {
        listenbrainz(@"POST", @"/1/submit-listens", secret(@"listenbrainz.token"),
                     @{@"listen_type": @"playing_now", @"payload": @[listenPayload(item, NO)]}, ^(NSDictionary *json, NSInteger status, NSError *error) {
            SGLog(@"scrobble: listenbrainz now playing %@ -> %ld %@", track.title, (long)status, error.localizedDescription ?: @"");
        });
    }
}

#pragma mark - the queue

static NSString *queuePath(void) {
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    NSString *dir = [support stringByAppendingPathComponent:@"spoti.pw"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    return [dir stringByAppendingPathComponent:@"Scrobbles.json"];
}

// [{service, artist, title, album, duration, started, tries}]
static NSMutableArray<NSMutableDictionary *> *sg_queue;

static NSMutableArray<NSMutableDictionary *> *queue(void) {
    if (sg_queue) return sg_queue;
    sg_queue = [NSMutableArray array];
    NSData *data = [NSData dataWithContentsOfFile:queuePath()];
    NSArray *saved = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if ([saved isKindOfClass:NSArray.class]) for (id item in saved) if ([item isKindOfClass:NSDictionary.class]) [sg_queue addObject:[item mutableCopy]];
    return sg_queue;
}

static void saveQueue(void) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:queue() options:0 error:nil];
    [data writeToFile:queuePath() atomically:YES];
    [NSNotificationCenter.defaultCenter postNotificationName:SGScrobbleDidChangeNotification object:nil];
}

NSUInteger SGScrobbleWaiting(void) { return queue().count; }

void SGScrobbleSubmit(SGScrobbleTrack *track) {
    if (!track.artist.length || !track.title.length) return;
    for (NSNumber *service in @[@(SGScrobbleLastFM), @(SGScrobbleListenBrainz)]) {
        if (!SGScrobbleServiceOn(service.integerValue)) continue;
        NSMutableDictionary *item = [itemOf(track) mutableCopy];
        item[@"service"] = service;
        item[@"tries"] = @0;
        [queue() addObject:item];
    }
    // Last.fm keeps two weeks of scrobbles; older ones would be refused forever, so the queue is held to that.
    int64_t oldest = (int64_t)time(NULL) - 14 * 86400;
    [queue() filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *item, id bindings) { return [item[@"started"] longLongValue] > oldest; }]];
    while (queue().count > 2000) [queue() removeObjectAtIndex:0];
    saveQueue();
    SGScrobbleFlush();
}

static BOOL sg_flushing;
static NSTimeInterval sg_backoff = 30;

static void retryLater(void) {
    NSTimeInterval wait = sg_backoff;
    sg_backoff = MIN(sg_backoff * 2, 3600);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ SGScrobbleFlush(); });
}

// One at a time, oldest first. A refusal that will never pass (a bad request) drops the item; a network failure or a
// server error keeps it and tries again later, longer each time.
void SGScrobbleFlush(void) {
    if (sg_flushing) return;
    NSMutableDictionary *item = nil;
    for (NSMutableDictionary *candidate in queue()) {
        if (SGScrobbleServiceOn([candidate[@"service"] integerValue])) { item = candidate; break; }
    }
    if (!item) return;
    sg_flushing = YES;
    SGScrobbleService service = [item[@"service"] integerValue];
    void (^finished)(BOOL, BOOL, NSString *) = ^(BOOL sent, BOOL drop, NSString *why) {
        sg_flushing = NO;
        if (sent || drop) {
            [queue() removeObject:item];
            sg_backoff = 30;
            saveQueue();
            report(service, sent ? [NSString stringWithFormat:@"Sent %@", stamp()] : [NSString stringWithFormat:@"Refused: %@", why]);
            SGLog(@"scrobble: %@ %@ %@", service == SGScrobbleLastFM ? @"last.fm" : @"listenbrainz", item[@"title"], sent ? @"sent" : why);
            SGScrobbleFlush();
        } else {
            item[@"tries"] = @([item[@"tries"] integerValue] + 1);
            saveQueue();
            report(service, [NSString stringWithFormat:@"Waiting: %@", why]);
            SGLog(@"scrobble: %@ kept for later (%@), %lu waiting", item[@"title"], why, (unsigned long)queue().count);
            retryLater();
        }
    };
    if (service == SGScrobbleLastFM) {
        NSMutableDictionary *params = [@{@"method": @"track.scrobble", @"artist": item[@"artist"], @"track": item[@"title"],
                                         @"timestamp": [item[@"started"] stringValue],
                                         @"api_key": [NSUserDefaults.standardUserDefaults stringForKey:SGKeyScrobbleLastFMKey],
                                         @"sk": secret(@"lastfm.session")} mutableCopy];
        if ([item[@"album"] length]) params[@"album"] = item[@"album"];
        if ([item[@"duration"] doubleValue] > 0) params[@"duration"] = [NSString stringWithFormat:@"%.0f", [item[@"duration"] doubleValue]];
        lastfm(params, secret(@"lastfm.secret"), ^(NSDictionary *json, NSInteger status, NSError *error) {
            if (error || status == 0) { finished(NO, NO, @"offline"); return; }
            NSInteger code = [json[@"error"] integerValue];
            // 11 and 16: the service is down for now; 9: the session is gone (sign in again), kept until then.
            if (json[@"scrobbles"] && !code) finished(YES, NO, nil);
            else if (status >= 500 || code == 11 || code == 16 || code == 29) finished(NO, NO, [NSString stringWithFormat:@"server %ld", (long)(code ?: status)]);
            else if (code == 9) finished(NO, NO, @"sign in again");
            else finished(NO, YES, json[@"message"] ?: [NSString stringWithFormat:@"error %ld", (long)(code ?: status)]);
        });
    } else {
        listenbrainz(@"POST", @"/1/submit-listens", secret(@"listenbrainz.token"),
                     @{@"listen_type": @"single", @"payload": @[listenPayload(item, YES)]}, ^(NSDictionary *json, NSInteger status, NSError *error) {
            if (error || status == 0) finished(NO, NO, @"offline");
            else if (status == 200) finished(YES, NO, nil);
            else if (status >= 500 || status == 429) finished(NO, NO, [NSString stringWithFormat:@"server %ld", (long)status]);
            else if (status == 401) finished(NO, NO, @"token refused");
            else finished(NO, YES, json[@"error"] ?: [NSString stringWithFormat:@"error %ld", (long)status]);
        });
    }
}

#pragma mark - accounts

void SGScrobbleLastFMSignIn(NSString *apiKey, NSString *apiSecret, NSString *user, NSString *password, void (^done)(NSString *error)) {
    if (!apiKey.length || !apiSecret.length || !user.length || !password.length) { done(@"Fill in all four."); return; }
    lastfm(@{@"method": @"auth.getMobileSession", @"username": user, @"password": password, @"api_key": apiKey}, apiSecret,
           ^(NSDictionary *json, NSInteger status, NSError *error) {
        NSString *key = [json[@"session"] isKindOfClass:NSDictionary.class] ? json[@"session"][@"key"] : nil;
        if (![key isKindOfClass:NSString.class] || !key.length) {
            done(error.localizedDescription ?: json[@"message"] ?: [NSString stringWithFormat:@"Last.fm answered %ld.", (long)status]);
            return;
        }
        NSString *name = [json[@"session"][@"name"] isKindOfClass:NSString.class] ? json[@"session"][@"name"] : user;
        [NSUserDefaults.standardUserDefaults setObject:apiKey forKey:SGKeyScrobbleLastFMKey];
        [NSUserDefaults.standardUserDefaults setObject:name forKey:SGKeyScrobbleLastFMUser];
        keepSecret(@"lastfm.secret", apiSecret);
        keepSecret(@"lastfm.session", key);
        SGSetEnabled(SGKeyScrobbleLastFM, YES);
        report(SGScrobbleLastFM, [NSString stringWithFormat:@"Signed in %@", stamp()]);
        SGLog(@"scrobble: last.fm signed in as %@", name);
        done(nil);
        SGScrobbleFlush();
    });
}

void SGScrobbleListenBrainzSignIn(NSString *token, void (^done)(NSString *error)) {
    token = [token stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!token.length) { done(@"Paste your user token."); return; }
    listenbrainz(@"GET", @"/1/validate-token", token, nil, ^(NSDictionary *json, NSInteger status, NSError *error) {
        if (![json[@"valid"] boolValue]) {
            done(error.localizedDescription ?: json[@"message"] ?: [NSString stringWithFormat:@"ListenBrainz answered %ld.", (long)status]);
            return;
        }
        NSString *name = [json[@"user_name"] isKindOfClass:NSString.class] ? json[@"user_name"] : @"you";
        [NSUserDefaults.standardUserDefaults setObject:name forKey:SGKeyScrobbleListenBrainzUser];
        keepSecret(@"listenbrainz.token", token);
        SGSetEnabled(SGKeyScrobbleListenBrainz, YES);
        report(SGScrobbleListenBrainz, [NSString stringWithFormat:@"Signed in %@", stamp()]);
        SGLog(@"scrobble: listenbrainz signed in as %@", name);
        done(nil);
        SGScrobbleFlush();
    });
}

void SGScrobbleSignOut(SGScrobbleService service) {
    NSUserDefaults *store = NSUserDefaults.standardUserDefaults;
    if (service == SGScrobbleLastFM) {
        keepSecret(@"lastfm.session", nil);
        keepSecret(@"lastfm.secret", nil);
        [store removeObjectForKey:SGKeyScrobbleLastFMUser];
        [store removeObjectForKey:SGKeyScrobbleLastFM];
    } else {
        keepSecret(@"listenbrainz.token", nil);
        [store removeObjectForKey:SGKeyScrobbleListenBrainzUser];
        [store removeObjectForKey:SGKeyScrobbleListenBrainz];
    }
    [queue() filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *item, id bindings) { return [item[@"service"] integerValue] != service; }]];
    saveQueue();
    report(service, nil);
}
