#import "Core/Style/SGStyle.h"
#import "Core/SGCore.h"
#import "Settings/SGPage.h"
#import "Settings/SGPageStyle.h"
#import "Shared/AdBlock/Protobuf.h"
#import "HomeArrange.h"

BOOL SGIsHomeFeed(NSString *path) {
    return [path containsString:@"/casita/v1/home"];
}

#pragma mark - the feed

// The readable strings of a section in feed order, a few levels in: its id, then its title (and, for a title with
// {0}, the name that fills it).
static void collectStrings(NSData *message, NSUInteger depth, NSMutableArray<NSString *> *out) {
    if (depth > 4 || out.count >= 4) return;
    for (SGPBField *field in SGPBParse(message)) {
        if (field.wire != 2 || out.count >= 4) continue;
        NSString *text = SGPBText(field);
        BOOL readable = text.length >= 1 && text.length <= 120 && [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
        if (readable) [out addObject:text];
        else collectStrings(field.payload, depth + 1, out);
    }
}

static BOOL isLink(NSString *text) {
    return [text hasPrefix:@"spotify:"] || [text hasPrefix:@"http"];
}

// The section's kind and a title to show for it.
static void describe(NSData *section, NSString **kind, NSString **title) {
    NSMutableArray<NSString *> *strings = [NSMutableArray array];
    collectStrings(section, 0, strings);
    *kind = nil;
    *title = nil;
    for (NSUInteger i = 0; i < strings.count; i++) {
        NSString *text = strings[i];
        if (!*kind && [text hasPrefix:@"spotify:section:"]) {
            NSRange bar = [text rangeOfString:@"|"];
            *kind = bar.location != NSNotFound ? [text substringFromIndex:NSMaxRange(bar)] : text;
            continue;
        }
        if (*kind && !*title && !isLink(text)) {
            NSString *name = i + 1 < strings.count && !isLink(strings[i + 1]) ? strings[i + 1] : @"…";
            *title = [text stringByReplacingOccurrencesOfString:@"{0}" withString:name];
        }
    }
    if ([*kind isEqualToString:@"shortcuts"] && !*title) *title = @"Shortcuts";
}

static NSArray *storedArray(NSString *key) {
    id value = SGThemeSettingValue(key) ?: [NSUserDefaults.standardUserDefaults objectForKey:key];
    return [value isKindOfClass:NSArray.class] ? value : @[];
}

// Sort values for keys: a known key its place in `order`, an unknown one just after the key it followed.
static NSArray<NSString *> *arranged(NSArray<NSString *> *keys, NSArray<NSString *> *order) {
    NSMutableArray<NSDictionary *> *items = [NSMutableArray arrayWithCapacity:keys.count];
    double last = -1;
    for (NSUInteger i = 0; i < keys.count; i++) {
        NSUInteger at = [order indexOfObject:keys[i]];
        double value = at != NSNotFound ? (double)at : last + 0.001;
        last = value;
        [items addObject:@{@"key": keys[i], @"value": @(value), @"index": @(i)}];
    }
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult byValue = [a[@"value"] compare:b[@"value"]];
        return byValue != NSOrderedSame ? byValue : [a[@"index"] compare:b[@"index"]];
    }];
    return [items valueForKey:@"key"];
}

NSData *SGArrangeHome(NSData *body) {
    NSMutableArray<SGPBField *> *fields = SGPBParse(body);
    SGPBField *container = fields.firstObject;
    if (container.number != 1 || container.wire != 2) return nil;
    NSMutableArray<SGPBField *> *sections = SGPBParse(container.payload);
    if (!sections.count) return nil;

    NSMutableArray<NSString *> *keys = [NSMutableArray array];
    NSMutableArray<NSDictionary *> *seen = [NSMutableArray array];
    NSMutableDictionary<NSString *, SGPBField *> *byKey = [NSMutableDictionary dictionary];
    NSCountedSet<NSString *> *counts = [NSCountedSet set];
    for (SGPBField *section in sections) {
        if (section.number != 1 || section.wire != 2) return nil;
        NSString *kind = nil, *title = nil;
        describe(section.payload, &kind, &title);
        NSString *key = kind ?: @"section";
        [counts addObject:key];
        if ([counts countForObject:key] > 1) key = [key stringByAppendingFormat:@"#%lu", (unsigned long)[counts countForObject:key]];
        [keys addObject:key];
        byKey[key] = section;
        [seen addObject:@{@"key": key, @"title": title ?: key}];
    }
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![storedArray(SGKeyHomeSeen) isEqualToArray:seen]) [defaults setObject:seen forKey:SGKeyHomeSeen];

    NSArray<NSString *> *order = storedArray(SGKeyHomeOrder);
    NSSet<NSString *> *hidden = [NSSet setWithArray:storedArray(SGKeyHomeHidden)];
    // Trace "homearrange" (owner's report, 2026-11-26: switching sections off does nothing): the feed's keys against
    // the stored hidden ones, so a key that no longer matches can be told from a feed that never came through here.
    if (SGTraceOn(@"homearrange")) {
        NSMutableSet<NSString *> *matched = [hidden mutableCopy];
        [matched intersectSet:[NSSet setWithArray:keys]];
        SGTrace(@"homearrange", @"feed of %lu sections, %lu hidden stored, %lu of them in this feed; hidden %@; feed keys %@",
                (unsigned long)keys.count, (unsigned long)hidden.count, (unsigned long)matched.count,
                [hidden.allObjects componentsJoinedByString:@", "], [keys componentsJoinedByString:@", "]);
    }
    if (!order.count && !hidden.count) return nil;
    NSMutableArray<SGPBField *> *kept = [NSMutableArray array];
    for (NSString *key in arranged(keys, order)) {
        if (![hidden containsObject:key]) [kept addObject:byKey[key]];
    }
    if ([kept isEqualToArray:sections]) return nil;
    static NSUInteger logged;
    if (logged++ < 3) SGLog(@"home arrange: %lu sections shown of %lu, in the order chosen", (unsigned long)kept.count, (unsigned long)sections.count);
    container.payload = SGPBSerialize(kept);
    return SGPBSerialize(fields);
}

#pragma mark - the page

@interface SGHomeArrangeController : SGPage
@end

@implementation SGHomeArrangeController {
    NSMutableArray<NSDictionary *> *_items;
    NSMutableSet<NSString *> *_hidden;
}

- (instancetype)init {
    if (!(self = [super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title = @"Arrange Home";
    return self;
}

- (void)load {
    NSArray<NSDictionary *> *seen = storedArray(SGKeyHomeSeen);
    NSMutableDictionary<NSString *, NSDictionary *> *byKey = [NSMutableDictionary dictionary];
    for (NSDictionary *item in seen) if ([item isKindOfClass:NSDictionary.class] && item[@"key"]) byKey[item[@"key"]] = item;
    _items = [NSMutableArray array];
    for (NSString *key in arranged([seen valueForKey:@"key"], storedArray(SGKeyHomeOrder))) [_items addObject:byKey[key]];
    _hidden = [NSMutableSet setWithArray:storedArray(SGKeyHomeHidden)];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self load];
    self.tableView.editing = YES;
    self.tableView.allowsSelectionDuringEditing = NO;
    // Spotify's Home has no pull to refresh, and fetches its feed again only when it starts (owner's report
    // 2026-11-23: pulling down did nothing, so nothing changed): Apply restarts it.
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"Apply" style:UIBarButtonItemStyleDone target:self action:@selector(apply)],
        [[UIBarButtonItem alloc] initWithTitle:@"Reset" style:UIBarButtonItemStylePlain target:self action:@selector(reset)],
    ];
    self.tableView.tableHeaderView = SGNote(_items.count
        ? @"Drag to reorder Home, switch a section off to hide it. Spotify loads Home when it starts, so tap Apply to restart it with your changes."
        : @"Open Home once, then come back: its sections are listed here as Spotify sends them.");
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    SGFitNote(self.tableView, self.tableView.tableHeaderView, 12, 12);
    SGInsetForBars(self.tableView);
}

- (void)save {
    [NSUserDefaults.standardUserDefaults setObject:[_items valueForKey:@"key"] forKey:SGKeyHomeOrder];
    [NSUserDefaults.standardUserDefaults setObject:_hidden.allObjects forKey:SGKeyHomeHidden];
}

- (void)apply {
    [self save];
    SGRestartSpotify();
}

- (void)reset {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyHomeOrder];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:SGKeyHomeHidden];
    [self load];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
    return _items.count;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = SGDequeueCell(table, @"section");
    NSDictionary *item = _items[path.row];
    BOOL shown = ![_hidden containsObject:item[@"key"]];
    SGFillCell(cell, item[@"title"], item[@"key"], shown ? nil : SGGrey(), nil);
    cell.backgroundColor = SGCardBackground();
    cell.showsReorderControl = YES;
    UISwitch *toggle = [cell.editingAccessoryView isKindOfClass:UISwitch.class] ? (UISwitch *)cell.editingAccessoryView : nil;
    if (!toggle) {
        toggle = [UISwitch new];
        [toggle addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
        cell.editingAccessoryView = toggle;
    }
    SGStyleSwitch(toggle);
    toggle.on = shown;
    toggle.tag = path.row;
    return cell;
}

- (void)toggled:(UISwitch *)toggle {
    if (toggle.tag < 0 || toggle.tag >= (NSInteger)_items.count) return;
    NSString *key = _items[toggle.tag][@"key"];
    if (toggle.on) [_hidden removeObject:key];
    else [_hidden addObject:key];
    [self save];
    SGTrace(@"homearrange", @"switch %@ %@, %lu hidden stored", key, toggle.on ? @"on" : @"off", (unsigned long)_hidden.count);
    [self.tableView reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:toggle.tag inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path {
    return UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)table shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path {
    return NO;
}

- (BOOL)tableView:(UITableView *)table canMoveRowAtIndexPath:(NSIndexPath *)path {
    return YES;
}

- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    NSDictionary *item = _items[from.row];
    [_items removeObjectAtIndex:from.row];
    [_items insertObject:item atIndex:to.row];
    [self save];
    // The switches carry their row in their tag.
    dispatch_async(dispatch_get_main_queue(), ^{ [table reloadData]; });
}

@end

UIViewController *SGHomeArrangePage(void) {
    return [SGHomeArrangeController new];
}

// A stylesheet's HomeView { -sg-shelf-order: shortcuts, made-for-x, ...; -sg-shelf-hidden: ...; } over the arranged
// order (docs/style-engine-plan.md, phase 5), section kinds as above. Read at launch; the user's own order stays stored.
static NSArray<NSString *> *kindsIn(NSArray<NSString *> *value) {
    NSMutableArray *kinds = [NSMutableArray array];
    for (NSString *t in value) if (![t isEqualToString:@","]) [kinds addObject:t];
    return kinds.count ? kinds : nil;
}

void SGSharedThemeSettingsInstall(void) {
    SGRegisterThemeSetting(^id(NSString *key) {
        // the theme first, then the user's own arrangement (stored), then user.css (phase 6)
        NSString *prop = [key isEqualToString:SGKeyHomeOrder] ? @"-sg-shelf-order" : [key isEqualToString:SGKeyHomeHidden] ? @"-sg-shelf-hidden" : nil;
        if (!prop) return nil;
        NSArray *theme = kindsIn(SGStyleLaunchValue(@"HomeView", prop));
        if (theme) return theme;
        if ([NSUserDefaults.standardUserDefaults objectForKey:key]) return nil;
        return kindsIn(SGStyleUserValue(@"HomeView", prop));
        return nil;
    });
}
