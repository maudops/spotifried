#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Scrobble.h"

static void alertError(NSString *title, NSString *message) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void signInLastFM(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Last.fm"
        message:@"Your API key and shared secret (last.fm/api/account/create), then your Last.fm username and password. The password is sent to Last.fm once for a session and not kept."
        preferredStyle:UIAlertControllerStyleAlert];
    NSArray *placeholders = @[@"API key", @"Shared secret", @"Username", @"Password"];
    for (NSUInteger i = 0; i < placeholders.count; i++) {
        [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
            field.placeholder = placeholders[i];
            field.autocapitalizationType = UITextAutocapitalizationTypeNone;
            field.autocorrectionType = UITextAutocorrectionTypeNo;
            field.secureTextEntry = i == 1 || i == 3;
            if (i == 0) field.text = [NSUserDefaults.standardUserDefaults stringForKey:SGKeyScrobbleLastFMKey];
        }];
    }
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Sign In" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSArray<UITextField *> *f = alert.textFields;
        SGScrobbleLastFMSignIn(f[0].text, f[1].text, f[2].text, f[3].text, ^(NSString *error) {
            if (error) alertError(@"Couldn't sign in to Last.fm", error);
        });
    }]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void signInListenBrainz(void) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"ListenBrainz"
        message:@"Your user token, from listenbrainz.org/settings." preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"User token";
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Sign In" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SGScrobbleListenBrainzSignIn(alert.textFields.firstObject.text, ^(NSString *error) {
            if (error) alertError(@"Couldn't sign in to ListenBrainz", error);
        });
    }]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static NSArray<SGModRow *> *serviceRows(SGScrobbleService service) {
    BOOL lastfm = service == SGScrobbleLastFM;
    NSString *userKey = lastfm ? SGKeyScrobbleLastFMUser : SGKeyScrobbleListenBrainzUser;
    BOOL (^signedIn)(void) = ^BOOL { return [NSUserDefaults.standardUserDefaults stringForKey:userKey].length > 0; };
    SGModRow *account = SGStatActionRow(lastfm ? @"Last.fm" : @"ListenBrainz", nil, ^NSString *{
        NSString *user = [NSUserDefaults.standardUserDefaults stringForKey:userKey];
        return user.length ? user : @"Sign in…";
    }, ^{
        if (!signedIn()) { lastfm ? signInLastFM() : signInListenBrainz(); return; }
        UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Sign Out" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { SGScrobbleSignOut(service); }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [SGTopController() presentViewController:sheet animated:YES completion:nil];
    });
    account.subtitle = lastfm ? @"Your API key and secret, then a mobile session" : @"Your user token";
    account.refreshOn = SGScrobbleDidChangeNotification;
    SGModRow *on = SGOptionRow(@"Scrobble", nil, lastfm ? SGKeyScrobbleLastFM : SGKeyScrobbleListenBrainz);
    on.visible = signedIn;
    on.refreshOn = SGScrobbleDidChangeNotification;
    SGModRow *status = SGStatRow(@"Last result", ^NSString *{ return SGScrobbleLastResult(service) ?: @"—"; });
    status.visible = signedIn;
    status.refreshOn = SGScrobbleDidChangeNotification;
    return @[SGWithSymbol(account, lastfm ? @"dot.radiowaves.left.and.right" : @"waveform"), on, status];
}

UIViewController *SGScrobblePage(void) {
    SGModRow *waiting = SGStatActionRow(@"Waiting to send", @"Plays made offline, sent when the network is back", ^NSString *{
        NSUInteger count = SGScrobbleWaiting();
        return count ? [NSString stringWithFormat:@"%lu · Send now", (unsigned long)count] : @"None";
    }, ^{ SGScrobbleFlush(); });
    waiting.refreshOn = SGScrobbleDidChangeNotification;
    return [[SGModPage alloc] initWithTitle:@"Scrobbling" intro:nil sections:@[
        SGNotedSection(@"Last.fm", serviceRows(SGScrobbleLastFM), nil),
        SGNotedSection(@"ListenBrainz", serviceRows(SGScrobbleListenBrainz), nil),
        SGNotedSection(nil, @[waiting], @"A song counts once it has played half its length or four minutes, songs over 30 seconds. Now playing is sent as it starts. Secrets are kept in Keychain, not in settings backups."),
    ] footer:nil];
}
