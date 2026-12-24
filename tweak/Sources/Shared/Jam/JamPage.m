#import "Core/SGCore.h"
#import "Settings/SGModPage.h"
#import "Settings/SGPageStyle.h"
#import "Jam.h"

static const NSUInteger kRows = 20;   // the relay's most people in a room

static NSString *name(void) { return [NSUserDefaults.standardUserDefaults stringForKey:SGKeyJamName]; }

static void askText(NSString *title, NSString *message, NSString *placeholder, NSString *text, NSString *button, BOOL code, void (^done)(NSString *)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = placeholder;
        field.text = text;
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = code ? UITextAutocapitalizationTypeAllCharacters : UITextAutocapitalizationTypeWords;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:button style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { done(alert.textFields.firstObject.text); }]];
    [SGTopController() presentViewController:alert animated:YES completion:nil];
}

static void askName(void (^then)(void)) {
    askText(@"Your name", @"What the others see. Only people in the jam get it.", @"Name", name(), @"Save", NO, ^(NSString *text) {
        NSString *clean = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (clean.length) [NSUserDefaults.standardUserDefaults setObject:[clean substringToIndex:MIN(24, clean.length)] forKey:SGKeyJamName];
        [NSNotificationCenter.defaultCenter postNotificationName:SGJamDidChangeNotification object:nil];
        if (clean.length && then) then();
    });
}

static void withName(void (^then)(void)) { name().length ? then() : askName(then); }

static void askCode(NSString *problem) {
    askText(@"Join a jam", problem ?: @"The six letters and numbers the host sent you.", @"ABC-234", nil, @"Join", YES, ^(NSString *text) {
        if (SGJamCodeIn(text)) SGJamJoin(text);
        else askCode(@"That isn't a jam code. It is six letters and numbers, like ABC-234.");
    });
}

void SGJamShare(void) {
    if (!SGJamInvite()) return;
    UIViewController *top = SGTopController();
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[SGJamInvite()] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = top.view;
    sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(top.view.bounds), CGRectGetMidY(top.view.bounds), 1, 1);
    [top presentViewController:sheet animated:YES completion:nil];
}

static SGModRow *live(SGModRow *row, BOOL (^visible)(void)) {
    row.visible = visible;
    row.refreshOn = SGJamDidChangeNotification;
    return row;
}

static NSDictionary *memberAt(NSUInteger index) {
    NSArray *members = SGJamMembers();
    return index < members.count && [members[index] isKindOfClass:NSDictionary.class] ? members[index] : nil;
}

UIViewController *SGJamPage(void) {
    BOOL (^off)(void) = ^BOOL { return SGJamCurrentPhase() == SGJamOff; };
    BOOL (^in)(void) = ^BOOL { return SGJamCurrentPhase() != SGJamOff; };
    BOOL (^hosting)(void) = ^BOOL { return SGJamHosting(); };

    SGModRow *none = live(SGStatRow(@"Not set up in this build", ^NSString *{ return @"No server"; }), ^BOOL { return off() && !SGJamHasServer(); });
    SGModRow *start = live(SGActionRow(@"Start a jam", @"Your music, for everyone who joins", ^{ withName(^{ SGJamStart(); }); }), ^BOOL { return off() && SGJamHasServer(); });
    SGModRow *join = live(SGActionRow(@"Join a jam", @"With the host's code", ^{ withName(^{ askCode(nil); }); }), ^BOOL { return off() && SGJamHasServer(); });
    SGModRow *last = live(SGStatRow(@"Last jam", ^NSString *{ return SGJamStatus(); }), ^BOOL { return off() && SGJamStatus().length; });
    SGModRow *who = live(SGStatActionRow(@"Your name", nil, ^NSString *{ return name() ?: @"Choose…"; }, ^{ askName(nil); }), off);

    SGModRow *code = live(SGStatActionRow(@"Code", @"Tap to share", ^NSString *{
        NSString *c = SGJamCode();
        return c ? [NSString stringWithFormat:@"%@-%@", [c substringToIndex:3], [c substringFromIndex:3]] : nil;
    }, ^{ SGJamShare(); }), in);
    SGModRow *status = live(SGStatRow(@"Now", ^NSString *{ return SGJamStatus(); }), in);
    SGModRow *open = live(SGMenuRow(@"Who controls the music", @[@"Everyone", @"Only me"], ^NSString *{ return SGJamOpen() ? @"Everyone" : @"Only me"; }, ^(NSInteger i) { SGJamSetOpen(i == 0); }), hosting);
    SGModRow *control = live(SGStatRow(@"Who controls the music", ^NSString *{ return SGJamOpen() ? @"Everyone" : @"The host"; }), ^BOOL { return in() && !hosting(); });
    SGModRow *end = live(SGActionRow(@"End the jam", @"For everyone", ^{ SGJamLeave(); }), hosting);
    SGModRow *leave = live(SGActionRow(@"Leave the jam", nil, ^{ SGJamLeave(); }), ^BOOL { return in() && !hosting(); });

    NSMutableArray<SGModRow *> *people = [NSMutableArray array];
    for (NSUInteger i = 0; i < kRows; i++) {
        SGModRow *row = SGStatRow(@"", ^NSString *{
            NSDictionary *m = memberAt(i);
            NSString *you = [m[@"id"] isEqual:SGJamMe()] ? @"You" : nil;
            return ![m[@"host"] boolValue] ? you : you ? @"You, host" : @"Host";
        });
        __weak SGModRow *weak = row;
        [people addObject:live(SGWithSymbol(row, @"person"), ^BOOL {   // asked before the row is drawn: its name goes with it
            weak.title = memberAt(i)[@"name"] ?: @"";
            return memberAt(i) != nil;
        })];
    }
    return [[SGModPage alloc] initWithTitle:@"Web Jam" intro:@"Listen to the same song at the same moment with other people who have Spotifried." sections:@[
        SGSection(nil, @[none, SGWithSymbol(start, @"person.2.wave.2"), SGWithSymbol(join, @"arrow.right.circle"), who, last,
                         SGWithSymbol(code, @"square.and.arrow.up"), status, open, control]),
        SGSection(nil, people),
        SGSection(nil, @[SGWithSymbol(end, @"xmark.circle"), SGWithSymbol(leave, @"rectangle.portrait.and.arrow.right")]),
    ] footer:@"Everyone plays from their own Spotify account. The jam server passes on which song is playing, where it is and your names. It never gets audio or your account, and forgets the room when it ends."];
}
