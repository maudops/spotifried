// Pod's page: an iPod's own Settings menu (docs/concepts/pod-settings, approved 2026-12-13). Grey strips for the groups,
// a row for each setting with its value at the right; an on/off row flips in place, a row of choices opens its own list
// with a check on the chosen one. Pod's own rows (Redesigned/Pod/PodRows.h), so the wheel's bar draws them highlighted,
// and the same white screen whichever theme is on.
#import "Core/SGCore.h"
#import "Redesigned/Pod/Pod.h"
#import "Redesigned/Pod/PodRows.h"
#import "Settings/SGPage.h"
#import "Themes.h"

static const CGFloat kRow = 36, kStrip = 22;

// One row of a page: its words, what the centre or a finger does, and whether it changes where it is.
@interface SGTPodItem : NSObject
@property (nonatomic, copy) NSString *title, *(^value)(void);
@property (nonatomic) BOOL opens, inPlace;
@property (nonatomic, copy) BOOL (^ticked)(void);
@property (nonatomic, copy) void (^action)(UIViewController *page);
@end
@implementation SGTPodItem
@end

@interface SGTPodSection : NSObject
@property (nonatomic, copy) NSString *strip, *note;   // either may be nil
@property (nonatomic, copy) NSArray<SGTPodItem *> *items;
@end
@implementation SGTPodSection
@end

// A strip (the concept's .strip, Pod's section heading) or the note under a group.
@interface SGTPodBand : UIView
@property (nonatomic, copy) NSString *words;
@property (nonatomic) BOOL note;
@end
@implementation SGTPodBand
- (void)drawRect:(CGRect)rect {
    if (!self.note) {
        SGRPodDrawHeading(self.bounds, self.words);
        return;
    }
    [SGRPodHex(0xFFFFFF, 1) setFill];
    UIRectFill(self.bounds);
    CGFloat k = self.bounds.size.width / 348;
    UIFont *font = SGRPodFont(12 * k, NO);
    SGRPodWrite(self.words, CGRectMake(12 * k, 8 * k, self.bounds.size.width - 24 * k, font.lineHeight), font, SGRPodHex(0x6B6B6B, 1), NSTextAlignmentLeft);
}
@end

@interface SGTPodList : SGPage
@property (nonatomic, copy) NSArray<SGTPodSection *> *(^build)(void);
@end

@implementation SGTPodList {
    NSArray<SGTPodSection *> *_sections;
}

- (instancetype)initWithTitle:(NSString *)title build:(NSArray<SGTPodSection *> *(^)(void))build {
    if (!(self = [super initWithStyle:UITableViewStylePlain])) return nil;
    self.title = title;
    _build = [build copy];
    _sections = build();
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
    self.tableView.backgroundColor = SGRPodHex(0xFFFFFF, 1);
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = kRow;
    self.tableView.accessibilityIdentifier = @"Pod.List";   // the wheel turns it however short (Pod.x scrollsDown)
    self.tableView.sectionHeaderTopPadding = 0;
    // in Pod the list starts at the top of its screen: no room kept for Spotify's bar, which Pod hides (47 pt of white)
    if (SGRPodTheme()) self.tableView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
}

// back from a list of choices: the value shown here is the new one
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
}

- (void)refresh {
    _sections = self.build();
    for (UITableViewCell *cell in self.tableView.visibleCells) {
        NSIndexPath *path = [self.tableView indexPathForCell:cell];
        if (path) [self dress:cell at:path];
    }
}

- (SGTPodItem *)itemAt:(NSIndexPath *)path {
    return _sections[path.section].items[path.row];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return _sections.count; }
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section { return _sections[section].items.count; }

- (CGFloat)tableView:(UITableView *)table heightForHeaderInSection:(NSInteger)section { return _sections[section].strip ? kStrip : 0; }
- (CGFloat)tableView:(UITableView *)table heightForFooterInSection:(NSInteger)section { return _sections[section].note ? 40 : 0; }

- (UIView *)tableView:(UITableView *)table viewForHeaderInSection:(NSInteger)section {
    if (!_sections[section].strip) return nil;
    SGTPodBand *band = [SGTPodBand new];
    band.words = _sections[section].strip;
    return band;
}

- (UIView *)tableView:(UITableView *)table viewForFooterInSection:(NSInteger)section {
    if (!_sections[section].note) return nil;
    SGTPodBand *band = [SGTPodBand new];
    band.words = _sections[section].note;
    band.note = YES;
    return band;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:@"pod"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"pod"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        // straight in the cell, where the wheel's bar looks for Pod's row to draw it highlighted (PodRows.m)
        SGRPodRow *row = [[SGRPodRow alloc] initWithFrame:cell.bounds];
        row.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        row.tag = 0x90D;
        [cell addSubview:row];
    }
    [self dress:cell at:path];
    return cell;
}

- (void)dress:(UITableViewCell *)cell at:(NSIndexPath *)path {
    SGTPodItem *item = [self itemAt:path];
    SGRPodRow *row = [cell viewWithTag:0x90D];
    row.title = item.title;
    row.right = item.value ? item.value() : nil;
    row.chevron = item.opens;
    row.tick = item.ticked && item.ticked();
    __weak typeof(self) weakSelf = self;
    row.onTap = item.action ? ^{ [weakSelf choose:path]; } : nil;
    row.userInteractionEnabled = item.action != nil;
    cell.accessibilityIdentifier = item.inPlace ? @"Pod.InPlace" : nil;
    [row setNeedsDisplay];
}

- (void)choose:(NSIndexPath *)path {
    SGTPodItem *item = [self itemAt:path];
    if (!item.action) return;
    item.action(self);
    if (item.inPlace) [self refresh];
}

// the wheel's centre (Redesigned/Pod/Pod.x openRow)
- (void)tableView:(UITableView *)table didSelectRowAtIndexPath:(NSIndexPath *)path {
    [self choose:path];
}
@end

static SGTPodItem *item(NSString *title, NSString *(^value)(void), void (^action)(UIViewController *page)) {
    SGTPodItem *it = [SGTPodItem new];
    it.title = title;
    it.value = value;
    it.action = action;
    return it;
}

static SGTPodSection *section(NSString *strip, NSString *note, NSArray<SGTPodItem *> *items) {
    SGTPodSection *s = [SGTPodSection new];
    s.strip = strip;
    s.note = note;
    s.items = items;
    return s;
}

// A row of choices' own list: a check on the chosen one.
static UIViewController *choices(SGTTheme *theme, SGTOption *option) {
    return [[SGTPodList alloc] initWithTitle:option.title build:^NSArray<SGTPodSection *> *{
        NSMutableArray *rows = [NSMutableArray array];
        [option.choices enumerateObjectsUsingBlock:^(NSString *name, NSUInteger i, BOOL *stop) {
            SGTPodItem *it = item(name, nil, ^(UIViewController *page) { SGTSetValue(theme, option, i); });
            it.inPlace = YES;
            it.ticked = ^BOOL { return SGTValue(theme, option) == (NSInteger)i; };
            [rows addObject:it];
        }];
        return @[section(nil, nil, rows)];
    }];
}

static UIViewController *about(SGTTheme *theme) {
    return [[SGTPodList alloc] initWithTitle:[@"About " stringByAppendingString:theme.name] build:^NSArray<SGTPodSection *> *{
        NSMutableArray *rows = [NSMutableArray arrayWithObjects:item(theme.name, ^{ return @"Theme"; }, nil), item(@"Made for", ^{ return @"Spotifried"; }, nil), nil];
        for (SGTGroup *group in theme.groups)
            for (SGTOption *option in group.options)
                if (option.kind == SGTSegments) [rows addObject:item([option.title stringByAppendingString:@"s"], ^{ return [option.choices componentsJoinedByString:@", "]; }, nil)];
        return @[section(nil, theme.line, rows)];
    }];
}

UIViewController *SGTPodPage(SGTTheme *theme) {
    return [[SGTPodList alloc] initWithTitle:theme.name build:^NSArray<SGTPodSection *> *{
        NSMutableArray<SGTPodSection *> *sections = [NSMutableArray array];
        for (SGTGroup *group in theme.groups) {
            NSMutableArray *rows = [NSMutableArray array];
            for (SGTOption *option in group.options) {
                SGTPodItem *it;
                if (option.kind == SGTSwitch) {   // flips in place, as an iPod's Shuffle and Repeat did
                    it = item(option.title, ^{ return SGTValue(theme, option) ? @"On" : @"Off"; }, ^(UIViewController *page) { SGTSetValue(theme, option, !SGTValue(theme, option)); });
                    it.inPlace = YES;
                } else if (option.kind == SGTSegments) {
                    it = item(option.title, ^{ NSInteger v = SGTValue(theme, option); return v >= 0 && v < (NSInteger)option.choices.count ? option.choices[v] : @""; },
                              ^(UIViewController *page) { SGShowPage(page, choices(theme, option)); });
                    it.opens = YES;
                } else continue;   // ponytail: Pod has no swatches or sliders; add their rows when it gets one
                [rows addObject:it];
            }
            BOOL last = group == theme.groups.lastObject;
            if (rows.count) [sections addObject:section(group.title.localizedUppercaseString, last ? theme.note : nil, rows)];
        }
        SGTPodItem *aboutRow = item([@"About " stringByAppendingString:theme.name], nil, ^(UIViewController *page) { SGShowPage(page, about(theme)); });
        SGTPodItem *change = item(@"Change Theme", nil, ^(UIViewController *page) { SGShowPage(page, SGTGallery()); });
        aboutRow.opens = change.opens = YES;
        [sections addObject:section(@"THEME", nil, @[aboutRow, change])];
        return sections;
    }];
}
